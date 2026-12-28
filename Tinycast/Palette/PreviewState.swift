import SwiftUI
import UniformTypeIdentifiers

@MainActor @Observable
final class PreviewState {
    var zoom = 1.0
    var fontSize = 13.0
    var fontName = ""
    var lineNumbers = true
    var wrap = false
    var theme = "auto"
    var query = ""
    var line = 0
    var selectedText = ""
    var info = ""
    var search = false
    var jump = false
    var index = 0
    var files: [URL] = []
    var url: URL { files[index] }
    var status = true
    var ai: ((String) -> Void)?
    var system: ((URL) -> Void)?
    var dismiss: (() -> Void)?

    func move(_ step: Int) {
        guard files.indices.contains(index + step) else { return }
        selectedText = ""
        info = ""
        line = 0
        index += step
    }

    func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    func open() {
        NSWorkspace.shared.open(url)
        dismiss?()
    }
}

enum PreviewFormat {
    case media, table, text

    static func resolve(_ url: URL, folder: Bool = false) -> Self? {
        let ext = url.pathExtension.lowercased()
        if folder || url.hasDirectoryPath
            || ["csv", "tsv", "zip", "tar", "tgz", "gz", "bz2", "xz"].contains(ext)
        {
            return .table
        }
        if [
            "ts", "tsx", "jsx", "md", "markdown", "yaml", "yml", "toml", "env", "ini", "conf", "log", "sql",
            "rs", "go", "kt", "lua", "vue", "jsonl", "sh", "swift", "py", "js", "css", "xml", "json", "txt"
        ].contains(ext)
            || ["makefile", "dockerfile", ".gitignore", ".env", "readme", "license"].contains(
                url.lastPathComponent.lowercased())
        {
            return .text
        }
        guard let type = UTType(filenameExtension: ext) else { return nil }
        if [.pdf, .image, .audio, .movie].contains(where: { type.conforms(to: $0) }) { return .media }
        return type.conforms(to: .text) && !type.conforms(to: .rtf) ? .text : nil
    }
}
