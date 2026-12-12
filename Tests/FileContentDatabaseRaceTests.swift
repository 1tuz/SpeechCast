import Foundation

@main
struct FileContentDatabaseRaceTests {
    static func main() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appendingPathComponent("index.sqlite")
        let initial = try FileContentDatabase(url: url, fingerprint: 1, writable: true)
        let fingerprint = FileContentFingerprint(modified: 1, changed: 1, size: 1, device: 1, inode: 1)
        try initial.upsert(path: "/a", fingerprint: fingerprint, text: "initial", scan: "1")
        try await withThrowingTaskGroup(of: Void.self) { group in
            group.addTask {
                let writer = try FileContentDatabase(url: url, fingerprint: 1, writable: true)
                for number in 0..<200 {
                    try writer.upsert(path: "/a", fingerprint: fingerprint, text: "value \(number)", scan: "1")
                    try await Task.sleep(for: .milliseconds(1))
                }
            }
            group.addTask {
                for _ in 0..<300 {
                    if let reader = try? FileContentDatabase(url: url, fingerprint: 1, writable: false) {
                        _ = try? reader.search("value")
                    }
                    try await Task.sleep(for: .milliseconds(1))
                }
            }
            try await group.waitForAll()
        }
    }
}
