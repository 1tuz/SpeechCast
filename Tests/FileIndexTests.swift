import Foundation

@main
struct FileIndexTests {
    nonisolated(unsafe) static var failures = 0

    static func expect(_ condition: @autoclosure () -> Bool, _ message: String) {
        if !condition() {
            failures += 1
            print("FAIL: \(message)")
        }
    }

    static func main() throws {
        let fm = FileManager.default
        let scratch = fm.temporaryDirectory.appending(path: "file-index-test-\(UUID().uuidString)")
        try fm.createDirectory(at: scratch, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: scratch) }
        let root = URL(fileURLWithPath: realPath(scratch.path)).appending(path: "home")
        for file in [
            "Documents/Annual Report.pdf", "Documents/notes.txt", "Documents/Résumé.pdf",
            "Developer/app/src/main.swift", "Developer/app/node_modules/pkg/index.js",
            "Developer/app/.git/config", "Movies/clip.mov", "Pictures/beach.png",
            "Documents/Archive/todo.md", "Pictures/todo.md"
        ] {
            try write(root.appending(path: file))
        }

        let policy = FileSearchPolicy(
            scopes: [root.path], ignorePatterns: ["node_modules", "~/Movies"], includesHiddenFiles: true,
            homeDirectory: root)
        let index = FileIndex()
        let snapshot = try build(policy, at: scratch.appending(path: "index.bin"))
        index.replace(with: snapshot, policy: policy)

        layout(snapshot, root: root.path)
        search(index, root: root.path)
        contentCandidates(index, root: root)
        try exactPaths(index, policy: policy, in: scratch)
        try live(index, root: root, policy: policy)
        try folders(in: scratch)

        print(failures == 0 ? "File index tests passed" : "\(failures) file index tests failed")
        exit(failures == 0 ? 0 : 1)
    }

    static func contentCandidates(_ index: FileIndex, root: URL) {
        guard let stamp = index.contentScanStamp else { return expect(false, "content scan has a stamp") }
        var offset = 0
        var paths: [String] = []
        while let batch = index.contentBatch(stamp: stamp, offset: offset, limit: 2) {
            paths += batch.candidates.map(\.path)
            offset = batch.nextOffset
            if batch.isFinished { break }
        }
        expect(paths.contains(root.appending(path: "Documents/notes.txt").path), "content scan sees indexed text")
        expect(paths.contains(root.appending(path: "Pictures/beach.png").path), "content scan sees indexed images")
        expect(!paths.contains { $0.contains("node_modules") }, "content scan respects ignored folders")
    }

    static func build(_ policy: FileSearchPolicy, at url: URL) throws -> FileIndexSnapshot {
        let roots = FileIndexCrawler.roots(of: policy)
        let listings = FileIndexCrawler.Crawl(roots: roots, policy: policy).run(workers: 4)
        try FileIndexSnapshot.write(
            listings, roots: roots, eventID: 42, fingerprint: policy.fingerprint, to: url)
        guard let snapshot = FileIndexSnapshot(contentsOf: url) else {
            expect(false, "the written index maps back")
            exit(1)
        }
        return snapshot
    }

    static func layout(_ snapshot: FileIndexSnapshot, root: String) {
        expect(snapshot.eventID == 42, "the header keeps the event id")
        expect(snapshot.roots == [root], "the root is stored as its full path")
        let main = snapshot.lookup(root + "/Developer/app/src/main.swift")
        expect(main != nil, "lookup walks the blocks")
        expect(
            main.map(snapshot.path(of:)) == root + "/Developer/app/src/main.swift",
            "a path round-trips")
        expect(snapshot.lookup(root + "/Developer/app/.git/config") != nil, "hidden files are indexed")
        expect(snapshot.lookup(root + "/Developer/app/node_modules") == nil, "a name rule skips")
        expect(snapshot.lookup(root + "/Movies") == nil, "a tilde path skips that folder")
        if let developer = snapshot.lookup(root + "/Developer"), let main {
            expect(snapshot.subtree(of: developer).contains(main), "a subtree is one range")
        }
        expect(snapshot.entryCount - snapshot.rootCount == 15, "every kept entry is written once")
        expect(snapshot.nameCount == snapshot.entryCount - 1, "a repeated name is stored once")
        let todo = snapshot.lookup(root + "/Pictures/todo.md")
        expect(todo.map(snapshot.path(of:)) == root + "/Pictures/todo.md", "a shared name keeps its path")
        expect(
            snapshot.children(of: snapshot.lookup(root + "/Documents/notes.txt")!).isEmpty,
            "a file has no children")
    }

    static func search(_ index: FileIndex, root: String) {
        expect(names(index, "main").first == "main.swift", "a name search finds the file")
        expect(names(index, "resume") == ["Résumé.pdf"], "accents fold")
        expect(names(index, "todo") == ["todo.md", "todo.md"], "every entry with a shared name is found")
        expect(names(index, "annual report") == ["Annual Report.pdf"], "terms combine")
        expect(names(index, "report", filter: .images).isEmpty, "the filter narrows")
        expect(names(index, "beach", filter: .images) == ["beach.png"], "an image is an image")
        expect(names(index, "app", filter: .folders) == ["app"], "Folders keeps folders only")
        expect(names(index, root + "/Documents/") == ["Archive", "Annual Report.pdf", "notes.txt", "Résumé.pdf"],
               "a trailing slash lists indexed children")
        expect(names(index, "~/Documents/not") == ["notes.txt"], "a partial path filters immediate children")
        expect(
            paths(index, "~/Documents/notes.txt") == ["~/Documents/notes.txt"],
            "a tilde path is home, listed once though the index finds it too")
        expect(
            paths(index, "file://" + root + "/Movies") == ["~/Movies"],
            "a typed path opens even where the index never looks")
        expect(paths(index, root + "/Missing").isEmpty, "a path that is not there lists nothing")
        expect(
            names(index, root + "/Pictures/beach.png", filter: .documents).isEmpty,
            "the filter applies to a typed path too")
        expect(
            paths(index, "Documents/Archive/todo") == ["~/Documents/Archive/todo.md"],
            "part of a path searches through folders")
        let recent = index.recent(filter: .all).map(\.name)
        expect(recent.contains("notes.txt"), "recent lists files under home")
        expect(!recent.contains("config"), "recent leaves hidden files out")
        expect(index.itemCount == 15, "the count matches the snapshot")
    }

    static func exactPaths(_ index: FileIndex, policy: FileSearchPolicy, in scratch: URL) throws {
        let fm = FileManager.default
        let directory = URL(filePath: realPath(scratch.path), directoryHint: .isDirectory)
        let alternate = policy.homeDirectory.appending(path: "documents/NOTES.TXT").path
        if fm.fileExists(atPath: alternate) {
            expect(
                paths(index, "~/documents/NOTES.TXT") == ["~/Documents/notes.txt"],
                "the spelling on disk deduplicates a case-insensitive match")
        }

        let nested = directory.appending(path: "Actual/Nested")
        let report = directory.appending(path: "Actual/Report.txt")
        let otherReport = directory.appending(path: "Report.txt")
        let link = directory.appending(path: "Link")
        try fm.createDirectory(at: nested, withIntermediateDirectories: true)
        try write(report)
        try write(otherReport)
        try fm.createSymbolicLink(at: link, withDestinationURL: nested)

        func ids(_ index: FileIndex, _ query: String) -> [String] {
            guard let prepared = FileSearchQuery.prepare(query) else { return [] }
            return index.search(prepared, filter: .all).map(\.id)
        }
        expect(ids(index, "/") == ["/"], "the root is itself a result")
        expect(names(index, "~/").contains("Documents"), "home navigation lists indexed children")
        expect(
            ids(index, link.path + "/../Report.txt") == [report.path],
            "the filesystem follows the symlink before taking its parent")
        expect(ids(index, link.path) == [link.path], "an action on a symlink keeps the link as its target")
        expect(
            ids(index, directory.path + "/Missing/../Report.txt").isEmpty,
            "a nonexistent intermediate folder cannot produce an exact result")
        expect(ids(index, otherReport.path + "/").isEmpty, "a trailing slash requires a directory")
        expect(
            ids(index, otherReport.absoluteString + "%00extra").isEmpty,
            "a decoded NUL cannot turn a URL into another file")
        expect(
            ids(index, "file://other-mac.example" + otherReport.path).isEmpty,
            "a remote file URL cannot return the local path")

        let unmapped = FileIndex()
        unmapped.replace(with: nil, policy: policy)
        expect(ids(unmapped, otherReport.path) == [otherReport.path], "exact lookup works before a crawl")
        expect(ids(unmapped, "Report").isEmpty, "name search still requires a snapshot")
        unmapped.replace(with: nil, policy: nil)
        expect(ids(unmapped, otherReport.path).isEmpty, "resetting access also clears exact lookup")
    }

    static func live(_ index: FileIndex, root: URL, policy: FileSearchPolicy) throws {
        let documents = root.appending(path: "Documents")
        let revision = index.recentRevision
        let contentStamp = index.contentScanStamp!
        let captured = index.beginContentScan()!
        try write(documents.appending(path: "new-plan.md"))
        index.apply(folder: documents.path)
        expect(names(index, "new-plan") == ["new-plan.md"], "a new file appears")
        expect(index.contentBatch(stamp: contentStamp, offset: 0) == nil,
               "a live change invalidates an in-progress content scan")
        expect(captured.batch(offset: 0, limit: 4_096) != nil, "a captured scan stays consistent across changes")
        let contentChanges = index.contentChanges(after: captured.stamp)!
        expect(contentChanges.changes.flatMap(\.added).contains { $0.path.hasSuffix("/new-plan.md") },
               "content changes include a live addition")
        let freshStamp = index.contentScanStamp!
        let fresh = index.contentBatch(stamp: freshStamp, offset: 0, limit: 4_096)!
        expect(fresh.candidates.contains { $0.path.hasSuffix("/new-plan.md") },
               "content scan includes live additions")
        expect(names(index, "~/Documents/new") == ["new-plan.md"], "navigation includes live additions")
        let added = index.recentRevision
        expect(added != revision, "a new home file moves Recent")
        index.apply(folder: documents.path)
        expect(index.itemCount == 16 && index.recentRevision == added, "applying twice changes nothing")

        let notesPath = documents.appending(path: "notes.txt").path
        let hit = FileContentHit(path: notesPath, fingerprint: FileContentText.fingerprint(notesPath)!)
        expect(index.contentResults([hit], filter: .all).map(\.id) == [notesPath],
               "a current content hit is admitted by the filename index")
        expect(index.contentResults([hit], filter: .images).isEmpty, "content hits respect the type filter")
        try Data("replacement".utf8).write(to: URL(fileURLWithPath: notesPath), options: .atomic)
        expect(index.contentResults([hit], filter: .all).isEmpty,
               "a replaced file cannot expose its previous indexed contents")
        try FileManager.default.removeItem(at: documents.appending(path: "notes.txt"))
        index.apply(folder: documents.path)
        expect(names(index, "notes").isEmpty, "a deleted file goes")
        expect(index.contentChanges(after: contentChanges.stamp)!.changes.flatMap(\.removed).contains(notesPath),
               "content changes include a live deletion")
        expect(index.contentResults([hit], filter: .all).isEmpty, "a deleted content hit cannot appear")
        expect(names(index, "~/Documents/not").isEmpty, "navigation omits live deletions")

        let developer = root.appending(path: "Developer")
        try FileManager.default.moveItem(
            at: developer.appending(path: "app"), to: developer.appending(path: "application"))
        index.apply(folder: developer.path)
        let main = index.search(FileSearchQuery.prepare("main.swift")!, filter: .all)
        expect(
            main.map(\.parentPath) == ["~/Developer/application/src"],
            "a renamed folder moves its whole subtree")

        let report = documents.appending(path: "Annual Report.pdf")
        try FileManager.default.setAttributes(
            [.modificationDate: Date().addingTimeInterval(3_600)], ofItemAtPath: report.path)
        let undated = index.recentRevision
        index.apply(folder: documents.path)
        expect(index.recent(filter: .all).first?.name == "Annual Report.pdf", "an edit dates a file")
        expect(index.recentRevision != undated, "and moves Recent")

        let git = root.appending(path: "Developer/application/.git")
        try FileManager.default.setAttributes(
            [.modificationDate: Date().addingTimeInterval(7_200)],
            ofItemAtPath: git.appending(path: "config").path)
        let churn = index.itemCount
        let dated = index.recentRevision
        expect(
            !index.apply(folder: git.path) && index.itemCount == churn && index.recentRevision == dated,
            "a new date outside Recent's reach changes nothing")
        try write(git.appending(path: "HEAD"))
        index.apply(folder: git.path)
        expect(
            index.itemCount == churn + 1 && index.recentRevision == dated,
            "a hidden file counts but leaves Recent alone")

        try write(documents.appending(path: "Trip/Photos/sunset.jpg"))
        index.apply(folder: documents.path)
        expect(names(index, "sunset") == ["sunset.jpg"], "a new folder is crawled whole")
        try FileManager.default.removeItem(at: documents.appending(path: "Trip"))
        index.apply(folder: documents.path)
        expect(names(index, "sunset").isEmpty && names(index, "trip").isEmpty, "and removed whole")

        let before = index.itemCount
        index.apply(folder: developer.path, recursive: true)
        expect(index.itemCount == before, "a recursive rescan of an unchanged tree changes nothing")
        expect(
            !index.apply(folder: developer.path + "/application/node_modules"),
            "an event in a skipped folder is ignored")
    }

    static func folders(in scratch: URL) throws {
        let root = URL(fileURLWithPath: realPath(scratch.path)).appending(path: "agents")
        for file in [
            ".claude/skills/surge/SKILL.md", ".claude/skills/review/SKILL.md",
            ".codex/skills/surge/SKILL.md", "Projects/surge-skill.md",
            "Projects/app/.claude/worktrees/copy/skills/surge/SKILL.md", ".zshrc"
        ] {
            try write(root.appending(path: file))
        }
        func policy(includesHiddenFiles: Bool) -> FileSearchPolicy {
            FileSearchPolicy(
                scopes: [root.path], ignorePatterns: FileSearchIgnoreList.defaults,
                includesHiddenFiles: includesHiddenFiles, homeDirectory: root)
        }
        let index = FileIndex()

        let visible = policy(includesHiddenFiles: false)
        index.replace(with: try build(visible, at: scratch.appending(path: "visible.bin")), policy: visible)
        expect(index.itemCount == 3, "hidden files stay out by default")
        expect(paths(index, "claude surge skill").isEmpty, "and so do the folders that hold them")
        try write(root.appending(path: ".bashrc"))
        index.apply(folder: root.path)
        try write(root.appending(path: ".claude/skills/surge/notes.md"))
        expect(
            !index.apply(folder: root.appending(path: ".claude/skills/surge").path) && index.itemCount == 3,
            "neither a new dotfile nor an event inside a hidden folder adds anything")

        let hidden = policy(includesHiddenFiles: true)
        index.replace(with: try build(hidden, at: scratch.appending(path: "hidden.bin")), policy: hidden)
        expect(
            paths(index, "claude surge skill")
                == ["~/.claude/skills/surge", "~/.claude/skills/surge/SKILL.md"],
            "folders above an entry stand in for the terms its name lacks")
        expect(paths(index, "laude surge skill").isEmpty, "a folder term must start a word")
        expect(paths(index, "worktrees skill").isEmpty, "agent worktrees are skipped")
        let surge = paths(index, "surge skill")
        expect(surge.first == "~/Projects/surge-skill.md", "a name holding every term comes first")
        expect(
            Set(surge.dropFirst()) == [
                "~/.claude/skills/surge", "~/.codex/skills/surge", "~/.claude/skills/surge/SKILL.md",
                "~/.codex/skills/surge/SKILL.md"
            ],
            "then every entry its folders complete")
        expect(
            !paths(index, "skill").contains { !$0.lowercased().contains("skill") },
            "a single term still matches names only")

        try write(root.appending(path: ".claude/skills/forge/SKILL.md"))
        index.apply(folder: root.appending(path: ".claude/skills").path)
        expect(
            paths(index, "claude forge skill")
                == ["~/.claude/skills/forge", "~/.claude/skills/forge/SKILL.md"],
            "an entry added since the snapshot is matched through its folders too")
    }

    static func paths(_ index: FileIndex, _ query: String) -> [String] {
        index.search(FileSearchQuery.prepare(query)!, filter: .all).map { "\($0.parentPath)/\($0.name)" }
    }

    static func names(
        _ index: FileIndex, _ query: String, filter: FileSearchFilter = .all
    ) -> [String] {
        index.search(FileSearchQuery.prepare(query)!, filter: filter).map(\.name)
    }

    static func write(_ url: URL) throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("x".utf8).write(to: url)
    }

    static func realPath(_ path: String) -> String {
        guard let resolved = realpath(path, nil) else { return path }
        defer { free(resolved) }
        return String(cString: resolved)
    }
}
