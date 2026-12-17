import Foundation

@main
struct FileShelfTests {
    @MainActor static func main() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let original = root.appendingPathComponent("original.txt")
        try Data("original".utf8).write(to: original)
        let storage = root.appendingPathComponent("shelf.json")
        let shelf = FileShelfStore(fileURL: storage, savesContents: true)
        try shelf.add([original, original, URL(string: "https://example.com")!])
        precondition(shelf.items.count == 1)

        let restored = FileShelfStore(fileURL: storage, savesContents: true)
        try restored.load()
        precondition(restored.items.count == 1)
        precondition(restored.items[0].url.resolvingSymlinksInPath() == original.resolvingSymlinksInPath())
        try restored.remove(id: restored.items[0].id)
        precondition(FileManager.default.fileExists(atPath: original.path))
        try restored.add([original])
        try restored.setSavesContents(false)
        precondition(!FileManager.default.fileExists(atPath: storage.path))
        try restored.clear()
        precondition(FileManager.default.fileExists(atPath: original.path))
        try restored.setSavesContents(true)
        let empty = FileShelfStore(fileURL: storage, savesContents: true)
        try empty.load()
        precondition(empty.items.isEmpty)
        try empty.add([original])
        let unsaved = FileShelfStore(fileURL: storage, savesContents: false)
        try unsaved.load()
        precondition(unsaved.items.isEmpty && !FileManager.default.fileExists(atPath: storage.path))
        precondition(FileManager.default.fileExists(atPath: original.path))
    }
}
