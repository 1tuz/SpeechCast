import Foundation

@main
struct FileContentTextTests {
    static func main() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("document.txt")
        try Data("Résumé и текст".utf8).write(to: file)
        precondition(FileContentText.read(file) == "Résumé и текст")
        let utf16 = Data([0xff, 0xfe]) + "hello".data(using: .utf16LittleEndian)!
        try utf16.write(to: file)
        precondition(FileContentText.read(file) == "hello")
        try Data([0x61, 0, 0x62]).write(to: file)
        precondition(FileContentText.read(file) == nil)
        let link = root.appendingPathComponent("link")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: file)
        precondition(FileContentText.read(link) == nil)
        let canonical = file.resolvingSymlinksInPath().path
        let real = realpath(canonical, nil)!
        let realPath = String(cString: real)
        free(real)
        precondition(FileContentText.fingerprint(realPath) != nil)
        precondition(FileContentText.fingerprint(link.path) == nil)
        let partial = Data(repeating: 0x61, count: FileContentText.maximumTextBytes - 1) + Data("ю".utf8)
        try partial.write(to: file)
        precondition(FileContentText.read(file)?.utf8.count == FileContentText.maximumTextBytes - 1)
    }
}
