import Darwin
import Foundation

@main
struct FileContentDatabaseTests {
    static func main() throws {
        func check(_ condition: Bool) { precondition(condition) }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appendingPathComponent("content.sqlite")
        let first = FileContentFingerprint(modified: 10, changed: 10, size: 20, device: 1, inode: 1)
        let second = FileContentFingerprint(modified: 11, changed: 11, size: 21, device: 1, inode: 2)
        let updated = FileContentFingerprint(modified: 12, changed: 12, size: 21, device: 1, inode: 2)
        let writer = try FileContentDatabase(url: url, fingerprint: 42, writable: true)
        try writer.upsert(path: "/a.txt", fingerprint: first, text: "Résumé план deployment", scan: "one")
        try writer.upsert(path: "/b.pdf", fingerprint: second, text: "other deployment notes", scan: "one")
        let reader = try FileContentDatabase(url: url, fingerprint: 42, writable: false)
        try check(reader.search("resume").map(\.path) == ["/a.txt"])
        try check(reader.search("план deploy").map(\.path) == ["/a.txt"])
        try check(reader.search("unmatched OR injection").isEmpty)
        try check(writer.isUnchanged(path: "/a.txt", fingerprint: first))
        try check(!writer.isUnchanged(path: "/b.pdf", fingerprint: updated))
        try writer.markSeen(paths: ["/a.txt"], scan: "two")
        try writer.upsert(path: "/b.pdf", fingerprint: updated, text: "replaced text", scan: "two")
        try check(reader.search("notes").isEmpty)
        try check(reader.search("replaced").map(\.path) == ["/b.pdf"])
        try writer.finishScan("three")
        try check(reader.search("deploy").isEmpty)
        do {
            _ = try FileContentDatabase(url: url, fingerprint: 43, writable: false)
            preconditionFailure("A different scope must not read the index")
        } catch FileContentDatabase.Failure.wrongPolicy { }
        try writer.upsert(path: "/a.txt", fingerprint: first, text: "private scope", scan: "four")
        let changedScope = try FileContentDatabase(url: url, fingerprint: 43, writable: true)
        try check(changedScope.search("private").isEmpty)
        try changedScope.upsert(path: "/folder/a", fingerprint: first, text: "needle", scan: "five")
        try changedScope.upsert(path: "/folder/sub/b", fingerprint: first, text: "needle", scan: "five")
        try changedScope.upsert(path: "/folder2/c", fingerprint: first, text: "needle", scan: "five")
        try changedScope.remove(paths: ["/folder"])
        try check(changedScope.search("needle").map(\.path) == ["/folder2/c"])
        var attributes = stat()
        precondition(stat(url.path, &attributes) == 0 && attributes.st_mode & 0o077 == 0)
    }
}
