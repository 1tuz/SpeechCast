import Foundation

@main
struct FileContentIndexerTests {
    @MainActor static func main() async throws {
        let parent = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let directory = parent.appendingPathComponent("root")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let root = directory.resolvingSymlinksInPath()
        defer { try? FileManager.default.removeItem(at: parent) }
        let file = root.appendingPathComponent("document.txt")
        try Data("firstterm".utf8).write(to: file)
        let policy = FileSearchPolicy(scopes: [root.path], ignorePatterns: [], includesHiddenFiles: false,
                                      homeDirectory: root)
        let roots = FileIndexCrawler.roots(of: policy)
        let listings = FileIndexCrawler.Crawl(roots: roots, policy: policy).run(workers: 1)
        let indexURL = parent.appendingPathComponent("index.bin")
        try FileIndexSnapshot.write(listings, roots: roots, eventID: 1, fingerprint: policy.fingerprint, to: indexURL)
        let index = FileIndex()
        index.replace(with: FileIndexSnapshot(contentsOf: indexURL), policy: policy)
        let databaseURL = parent.appendingPathComponent("content.sqlite")
        let task = Task {
            do {
                try await FileContentIndexer.run(
                    index: index, databaseURL: databaseURL, fingerprint: policy.fingerprint,
                    isIdle: { true }, extract: { FileContentText.read(URL(fileURLWithPath: $0.path)) },
                    onChange: {}, throttle: .zero)
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                try? FileHandle.standardError.write(contentsOf: Data("worker error: \(error)\n".utf8))
                throw error
            }
        }
        func results(_ query: String) -> [FileContentHit] {
            guard let db = try? FileContentDatabase(url: databaseURL, fingerprint: policy.fingerprint, writable: false)
            else { return [] }
            return (try? db.search(query)) ?? []
        }
        func waitFor(_ label: String, _ predicate: () -> Bool) async throws {
            for _ in 0..<100 {
                if predicate() { return }
                try await Task.sleep(for: .milliseconds(100))
            }
            preconditionFailure("Content index did not update: \(label)")
        }
        try await waitFor("initial") { results("firstterm").count == 1 }
        let session = FileSearchSession(index: index, contentURL: databaseURL)
        session.search("firstterm")
        try await waitFor("search") { session.state == .ready && session.results.count == 1 }
        precondition(session.results[0].name == "document.txt")
        try Data("secondterm".utf8).write(to: file, options: .atomic)
        index.apply(folder: roots[0].path)
        try await waitFor("changed") { results("secondterm").count == 1 }
        precondition(results("firstterm").isEmpty)
        session.search("secondterm")
        try await waitFor("updated search") { session.state == .ready && session.results.count == 1 }
        try FileManager.default.removeItem(at: file)
        index.apply(folder: roots[0].path)
        try await waitFor("deleted") { results("secondterm").isEmpty }
        session.refreshContent()
        try await waitFor("deleted search") { session.state == .ready && session.results.isEmpty }
        task.cancel()
        _ = await task.result
    }
}
