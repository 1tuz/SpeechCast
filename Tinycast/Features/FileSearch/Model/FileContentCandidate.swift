import Foundation

enum FileContentKind: Sendable {
    case text, document, pdf, image

    static func classify(_ name: String) -> Self? {
        let ext = (name as NSString).pathExtension.lowercased()
        switch ext {
        case "pdf": return .pdf
        case "docx", "odt", "rtf": return .document
        case "png", "jpg", "jpeg", "heic", "heif", "tif", "tiff", "webp": return .image
        case "txt", "md", "markdown", "text", "csv", "tsv", "json", "jsonl", "xml", "html", "htm",
             "yaml", "yml", "toml", "ini", "log", "swift", "c", "h", "cpp", "hpp", "m", "mm",
             "js", "ts", "tsx", "jsx", "py", "sh", "zsh", "bash", "go", "rs", "java", "kt",
             "sql", "css", "scss", "tex", "rst": return .text
        default: return nil
        }
    }
}

struct FileContentHit: Equatable, Sendable {
    let path: String
    let fingerprint: FileContentFingerprint
}

struct FileContentFingerprint: Equatable, Sendable {
    let modified: Int64
    let changed: Int64
    let size: Int64
    let device: Int64
    let inode: Int64
}

struct FileContentCandidate: Sendable {
    let path: String
    let kind: FileContentKind
}

struct FileContentScanStamp: Equatable, Sendable {
    let epoch: UUID
    let revision: Int
}

struct FileContentBatch: Sendable {
    let candidates: [FileContentCandidate]
    let nextOffset: Int
    let isFinished: Bool
}

struct FileContentChange: Sendable {
    let revision: Int
    let removed: [String]
    let added: [FileContentCandidate]
}

struct FileContentChanges: Sendable {
    let stamp: FileContentScanStamp
    let changes: [FileContentChange]
}
