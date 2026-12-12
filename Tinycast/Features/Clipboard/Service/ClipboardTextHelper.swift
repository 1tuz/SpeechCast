import AppKit
import Darwin
import Foundation
import ImageIO
import UniformTypeIdentifiers

@main
nonisolated enum ClipboardTextHelper {
    static func main() async {
        if CommandLine.arguments.count == 5, CommandLine.arguments[1] == "thumbnail" {
            exit(writeThumbnail() ? 0 : 1)
        }
        guard CommandLine.arguments.count == 3 ||
                (CommandLine.arguments.count == 4 && CommandLine.arguments[3] == "--no-materialize"),
            ["image", "pdf", "document"].contains(CommandLine.arguments[1])
        else { exit(2) }
        if CommandLine.arguments.count == 4 {
            guard setiopolicy_np(
                IOPOL_TYPE_VFS_MATERIALIZE_DATALESS_FILES, IOPOL_SCOPE_PROCESS,
                IOPOL_MATERIALIZE_DATALESS_FILES_OFF) == 0 else { exit(1) }
        }
        do {
            let url = URL(fileURLWithPath: CommandLine.arguments[2])
            let text: String
            if CommandLine.arguments[1] == "document" {
                text = try extractDocument(url)
            } else {
                text = try await ClipboardTextExtractor.extract(at: url, isPDF: CommandLine.arguments[1] == "pdf")
            }
            try FileHandle.standardOutput.write(contentsOf: Data(text.utf8))
        } catch {
            exit(1)
        }
    }

    private static func extractDocument(_ url: URL) throws -> String {
        let types: [String: NSAttributedString.DocumentType] = [
            "docx": .officeOpenXML, "odt": .openDocument, "rtf": .rtf
        ]
        var attributes = stat()
        guard let type = types[url.pathExtension.lowercased()], lstat(url.path, &attributes) == 0,
            attributes.st_mode & S_IFMT == S_IFREG, attributes.st_flags & UInt32(SF_DATALESS) == 0,
            attributes.st_size >= 0, attributes.st_size <= 32_000_000 else { return "" }
        let content = try NSAttributedString(
            url: url, options: [.documentType: type], documentAttributes: nil).string
        let bytes = Data(content.utf8.prefix(ClipboardTextExtractor.maximumTextBytes))
        for removed in 0...min(3, bytes.count) {
            if let text = String(data: bytes.dropLast(removed), encoding: .utf8) { return text }
        }
        return ""
    }

    /// `thumbnail <source> <copy> <edge>`: the full-size decode's memory leaves with this process.
    private static func writeThumbnail() -> Bool {
        let source = URL(fileURLWithPath: CommandLine.arguments[2])
        let copy = URL(fileURLWithPath: CommandLine.arguments[3])
        guard let edge = Int(CommandLine.arguments[4]),
            let image = CGImageSourceCreateWithURL(source as CFURL, nil),
            let decoded = CGImageSourceCreateThumbnailAtIndex(
                image, 0,
                [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: edge
                ] as CFDictionary)
        else { return false }
        let data = NSMutableData()
        guard
            let destination = CGImageDestinationCreateWithData(
                data, UTType.png.identifier as CFString, 1, nil)
        else { return false }
        CGImageDestinationAddImage(destination, decoded, nil)
        guard CGImageDestinationFinalize(destination) else { return false }
        var folder = copy.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? folder.setResourceValues(values)
        return (try? (data as Data).write(to: copy, options: .atomic)) != nil
    }
}
