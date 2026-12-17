import Foundation
import Observation

struct FileShelfItem: Identifiable, Equatable {
    let id: UUID
    let url: URL
    fileprivate let bookmark: Data?
}

@MainActor
@Observable
final class FileShelfStore {
    private(set) var items: [FileShelfItem] = []
    private(set) var savesContents: Bool
    private let fileURL: URL
    private var loaded = false

    private struct Record: Codable {
        let id: UUID
        let url: URL
        let bookmark: Data?
    }

    init(fileURL: URL, savesContents: Bool) {
        self.fileURL = fileURL
        self.savesContents = savesContents
    }

    func load() throws {
        guard !loaded else { return }
        guard savesContents else {
            if FileManager.default.fileExists(atPath: fileURL.path) {
                try FileManager.default.removeItem(at: fileURL)
            }
            loaded = true
            return
        }
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            loaded = true
            return
        }
        let size = try fileURL.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        guard size <= 4_194_304 else { throw CocoaError(.fileReadCorruptFile) }
        let records = try JSONDecoder().decode([Record].self, from: Data(contentsOf: fileURL))
        guard records.count <= 1_000, Set(records.map(\.id)).count == records.count,
            records.allSatisfy({ $0.url.isFileURL })
        else { throw CocoaError(.fileReadCorruptFile) }
        items = records.map { record in
            var stale = false
            let resolved = record.bookmark.flatMap {
                try? URL(resolvingBookmarkData: $0, options: [.withoutUI, .withoutMounting],
                         relativeTo: nil, bookmarkDataIsStale: &stale)
            }
            let url = resolved ?? record.url
            let bookmark = stale ? (try? url.bookmarkData(options: .minimalBookmark)) : record.bookmark
            return FileShelfItem(id: record.id, url: url, bookmark: bookmark)
        }
        loaded = true
    }

    func add(_ urls: [URL]) throws {
        try load()
        var next = items
        var paths = Set(next.map { $0.url.resolvingSymlinksInPath().path })
        for url in urls where url.isFileURL {
            let url = url.standardizedFileURL
            guard paths.insert(url.resolvingSymlinksInPath().path).inserted else { continue }
            guard next.count < 1_000 else { throw CocoaError(.fileWriteOutOfSpace) }
            next.append(FileShelfItem(
                id: UUID(), url: url, bookmark: try? url.bookmarkData(options: .minimalBookmark)))
        }
        if next != items { try commit(next) }
    }

    func remove(id: UUID) throws {
        try load()
        let next = items.filter { $0.id != id }
        if next.count != items.count { try commit(next) }
    }

    func clear() throws {
        try load()
        if !items.isEmpty { try commit([]) }
    }

    func setSavesContents(_ enabled: Bool) throws {
        try load()
        guard enabled != savesContents else { return }
        if enabled {
            try write(items)
        } else if FileManager.default.fileExists(atPath: fileURL.path) {
            try FileManager.default.removeItem(at: fileURL)
        }
        savesContents = enabled
    }

    private func commit(_ next: [FileShelfItem]) throws {
        if savesContents { try write(next) }
        items = next
    }

    private func write(_ snapshot: [FileShelfItem]) throws {
        let records = snapshot.map { Record(id: $0.id, url: $0.url, bookmark: $0.bookmark) }
        let data = try JSONEncoder().encode(records)
        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: fileURL, options: .atomic)
    }
}
