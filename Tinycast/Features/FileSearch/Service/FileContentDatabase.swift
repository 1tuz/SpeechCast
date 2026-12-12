import Darwin
import Foundation
import SQLite3

private let contentTransient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

final class FileContentDatabase {
    enum Failure: Error { case database(Int32, String), wrongPolicy }
    private let database: OpaquePointer

    init(url: URL, fingerprint: UInt64, writable: Bool) throws {
        if writable {
            var info = stat()
            if lstat(url.path, &info) == 0 {
                guard info.st_mode & S_IFMT == S_IFREG else { throw Failure.database(EINVAL, "file type") }
            } else if errno != ENOENT {
                throw Failure.database(errno, "file access")
            }
        }
        var handle: OpaquePointer?
        // Mixed read-only and read-write handles can invalidate SQLite locks on macOS.
        let flags = SQLITE_OPEN_READWRITE | (writable ? SQLITE_OPEN_CREATE : 0)
        guard sqlite3_open_v2(url.path, &handle, flags | SQLITE_OPEN_FULLMUTEX, nil) == SQLITE_OK,
            let handle else {
            if let handle { sqlite3_close(handle) }
            throw Failure.database(SQLITE_CANTOPEN, "open database")
        }
        database = handle
        sqlite3_busy_timeout(handle, 1_000)
        if writable {
            guard fchmodat(AT_FDCWD, url.path, S_IRUSR | S_IWUSR, AT_SYMLINK_NOFOLLOW) == 0 else {
                throw Failure.database(errno, "file permissions")
            }
            try execute("""
                    PRAGMA secure_delete=ON;
                    CREATE TABLE IF NOT EXISTS metadata (key TEXT PRIMARY KEY, value TEXT NOT NULL);
                    CREATE TABLE IF NOT EXISTS files (
                        id INTEGER PRIMARY KEY, path TEXT UNIQUE NOT NULL, modified INTEGER NOT NULL,
                        changed INTEGER NOT NULL, size INTEGER NOT NULL, device INTEGER NOT NULL,
                        inode INTEGER NOT NULL, seen TEXT NOT NULL, body TEXT NOT NULL
                    );
                    CREATE VIRTUAL TABLE IF NOT EXISTS content USING fts5(
                        body, content='files', content_rowid='id', tokenize='unicode61 remove_diacritics 2'
                    );
                    CREATE TRIGGER IF NOT EXISTS files_insert AFTER INSERT ON files BEGIN
                        INSERT INTO content(rowid, body) VALUES (new.id, new.body);
                    END;
                    CREATE TRIGGER IF NOT EXISTS files_delete AFTER DELETE ON files BEGIN
                        INSERT INTO content(content, rowid, body) VALUES ('delete', old.id, old.body);
                    END;
                    CREATE TRIGGER IF NOT EXISTS files_update AFTER UPDATE OF body ON files BEGIN
                        INSERT INTO content(content, rowid, body) VALUES ('delete', old.id, old.body);
                        INSERT INTO content(rowid, body) VALUES (new.id, new.body);
                    END;
                    INSERT INTO content(content, rank) VALUES('secure-delete', 1);
                """)
            try setFingerprint(fingerprint)
        } else {
            try execute("PRAGMA query_only=ON")
            if try readFingerprint() != String(fingerprint) { throw Failure.wrongPolicy }
        }
    }

    deinit { sqlite3_close(database) }

    func isUnchanged(path: String, fingerprint: FileContentFingerprint) throws -> Bool {
        let statement = try prepare("""
            SELECT 1 FROM files WHERE path=? AND modified=? AND changed=? AND size=? AND device=? AND inode=?
            """)
        defer { sqlite3_finalize(statement) }
        bind(path, at: 1, to: statement)
        bind(fingerprint, startingAt: 2, to: statement)
        let result = sqlite3_step(statement)
        guard result == SQLITE_ROW || result == SQLITE_DONE else { throw failure("lookup") }
        return result == SQLITE_ROW
    }

    func markSeen(paths: [String], scan: String) throws {
        guard !paths.isEmpty else { return }
        try execute("BEGIN IMMEDIATE")
        do {
            let statement = try prepare("UPDATE files SET seen=? WHERE path=?")
            defer { sqlite3_finalize(statement) }
            for path in paths {
                sqlite3_reset(statement)
                sqlite3_clear_bindings(statement)
                bind(scan, at: 1, to: statement)
                bind(path, at: 2, to: statement)
                guard sqlite3_step(statement) == SQLITE_DONE else { throw failure("mark") }
            }
            try execute("COMMIT")
        } catch {
            try? execute("ROLLBACK")
            throw error
        }
    }

    func upsert(path: String, fingerprint: FileContentFingerprint, text: String, scan: String) throws {
        let statement = try prepare("""
            INSERT INTO files(path, modified, changed, size, device, inode, seen, body) VALUES(?, ?, ?, ?, ?, ?, ?, ?)
            ON CONFLICT(path) DO UPDATE SET
                modified=excluded.modified, changed=excluded.changed, size=excluded.size,
                device=excluded.device, inode=excluded.inode, seen=excluded.seen, body=excluded.body
            """)
        defer { sqlite3_finalize(statement) }
        bind(path, at: 1, to: statement)
        bind(fingerprint, startingAt: 2, to: statement)
        bind(scan, at: 7, to: statement)
        bind(text, at: 8, to: statement)
        guard sqlite3_step(statement) == SQLITE_DONE else { throw failure("upsert") }
    }

    func finishScan(_ scan: String) throws {
        let statement = try prepare("DELETE FROM files WHERE seen<>?")
        defer { sqlite3_finalize(statement) }
        bind(scan, at: 1, to: statement)
        guard sqlite3_step(statement) == SQLITE_DONE else { throw failure("finish") }
    }

    func remove(paths: [String]) throws {
        guard !paths.isEmpty else { return }
        try execute("BEGIN IMMEDIATE")
        do {
            let statement = try prepare("DELETE FROM files WHERE path=? OR (path>=? AND path<?)")
            defer { sqlite3_finalize(statement) }
            for path in Set(paths) where path.hasPrefix("/") && path != "/" {
                sqlite3_reset(statement)
                sqlite3_clear_bindings(statement)
                bind(path, at: 1, to: statement)
                bind(path + "/", at: 2, to: statement)
                bind(path + "0", at: 3, to: statement)
                guard sqlite3_step(statement) == SQLITE_DONE else { throw failure("remove") }
            }
            try execute("COMMIT")
        } catch {
            try? execute("ROLLBACK")
            throw error
        }
    }

    func search(_ query: String, limit: Int = 200) throws -> [FileContentHit] {
        let words = query.split(whereSeparator: \.isWhitespace).prefix(8)
        guard !words.isEmpty, query.utf8.count <= 1_024, limit > 0 else { return [] }
        let match = words.map { "\"" + $0.replacingOccurrences(of: "\"", with: "\"\"") + "\"*" }
            .joined(separator: " AND ")
        let statement = try prepare("""
            SELECT files.path, files.modified, files.changed, files.size, files.device, files.inode FROM content
            JOIN files ON files.id=content.rowid WHERE content MATCH ? ORDER BY rank LIMIT ?
            """)
        defer { sqlite3_finalize(statement) }
        bind(match, at: 1, to: statement)
        sqlite3_bind_int(statement, 2, Int32(min(limit, 200)))
        var hits: [FileContentHit] = []
        while true {
            let result = sqlite3_step(statement)
            if result == SQLITE_DONE { return hits }
            guard result == SQLITE_ROW, let path = sqlite3_column_text(statement, 0) else { throw failure() }
            hits.append(FileContentHit(path: String(cString: path), fingerprint: FileContentFingerprint(
                modified: sqlite3_column_int64(statement, 1), changed: sqlite3_column_int64(statement, 2),
                size: sqlite3_column_int64(statement, 3), device: sqlite3_column_int64(statement, 4),
                inode: sqlite3_column_int64(statement, 5))))
        }
    }

    private func setFingerprint(_ fingerprint: UInt64) throws {
        let value = String(fingerprint)
        try execute("BEGIN IMMEDIATE")
        do {
            if let existing = try readFingerprint(), existing != value {
                try execute("DELETE FROM files; DELETE FROM metadata;")
            }
            let statement = try prepare("INSERT OR REPLACE INTO metadata(key, value) VALUES ('fingerprint', ?)")
            bind(value, at: 1, to: statement)
            let result = sqlite3_step(statement)
            sqlite3_finalize(statement)
            guard result == SQLITE_DONE else { throw failure() }
            try execute("COMMIT")
        } catch {
            try? execute("ROLLBACK")
            throw error
        }
    }

    private func readFingerprint() throws -> String? {
        let statement = try prepare("SELECT value FROM metadata WHERE key='fingerprint'")
        defer { sqlite3_finalize(statement) }
        let status = sqlite3_step(statement)
        if status == SQLITE_DONE { return nil }
        guard status == SQLITE_ROW, let value = sqlite3_column_text(statement, 0) else { throw failure() }
        return String(cString: value)
    }

    private func execute(_ sql: String) throws {
        guard sqlite3_exec(database, sql, nil, nil, nil) == SQLITE_OK else { throw failure("execute") }
    }

    private func prepare(_ sql: String) throws -> OpaquePointer {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK, let statement
        else { throw failure() }
        return statement
    }

    private func bind(_ text: String, at index: Int32, to statement: OpaquePointer) {
        sqlite3_bind_text(statement, index, text, -1, contentTransient)
    }

    private func failure(_ operation: String = "query") -> Failure {
        Failure.database(sqlite3_extended_errcode(database),
                         "\(operation): \(String(cString: sqlite3_errmsg(database))) (errno \(sqlite3_system_errno(database)))")
    }

    private func bind(_ fingerprint: FileContentFingerprint, startingAt index: Int32, to statement: OpaquePointer) {
        sqlite3_bind_int64(statement, index, fingerprint.modified)
        sqlite3_bind_int64(statement, index + 1, fingerprint.changed)
        sqlite3_bind_int64(statement, index + 2, fingerprint.size)
        sqlite3_bind_int64(statement, index + 3, fingerprint.device)
        sqlite3_bind_int64(statement, index + 4, fingerprint.inode)
    }
}
