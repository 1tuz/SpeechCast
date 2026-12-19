import AppKit
import Foundation

private final class LiveDocumentGate: @unchecked Sendable {
    private let lock = NSLock()
    private var generation = 0

    func token() -> Int { lock.withLock { generation } }
    func stop() { lock.withLock { generation += 1 } }

    func write(_ text: String, previous: URL?, expected: String?, directory: URL, token: Int) throws -> URL {
        try lock.withLock {
            guard generation == token else { throw CancellationError() }
            if let previous, let expected {
                guard try String(contentsOf: previous, encoding: .utf8) == expected else {
                    throw LiveDocument.Failure.modified
                }
            }
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let url = directory.appending(path: "\(UUID().uuidString).txt")
            try Data(text.utf8).write(to: url, options: .withoutOverwriting)
            guard try String(contentsOf: url, encoding: .utf8) == text else { throw LiveDocument.Failure.verification }
            return url
        }
    }
}

@MainActor
final class LiveDocument {
    enum Failure: Error { case noDocument, modified, verification, busy, textEditUnavailable }
    private let gate = LiveDocumentGate()
    private let directory = AppPaths.applicationSupport().appending(path: "Live Drafts", directoryHint: .isDirectory)
    private var versions: [String] = []
    private var running = false
    private(set) var currentURL: URL?

    init() {}

    func create(_ text: String) async throws {
        try await save(text, previous: nil, expected: nil, replacingHistory: true)
    }

    func append(_ text: String) async throws {
        guard let currentURL, let current = versions.last else { throw Failure.noDocument }
        try await save(current + text, previous: currentURL, expected: current, replacingHistory: false)
    }

    func undo() async throws {
        guard let currentURL, versions.count > 1, let current = versions.last else { throw Failure.noDocument }
        let earlier = versions[versions.count - 2]
        try await save(earlier, previous: currentURL, expected: current, replacingHistory: false)
        versions.removeLast(2)
    }

    func stop() { gate.stop() }

    private func save(_ text: String, previous: URL?, expected: String?, replacingHistory: Bool) async throws {
        guard !running else { throw Failure.busy }
        guard let editor = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.TextEdit") else {
            throw Failure.textEditUnavailable
        }
        running = true
        defer { running = false }
        let token = gate.token()
        let gate = gate
        let directory = directory
        let url = try await Task.detached {
            try gate.write(text, previous: previous, expected: expected, directory: directory, token: token)
        }.value
        guard gate.token() == token, !Task.isCancelled else { throw CancellationError() }
        let config = NSWorkspace.OpenConfiguration()
        _ = try await NSWorkspace.shared.open([url], withApplicationAt: editor, configuration: config)
        guard gate.token() == token, !Task.isCancelled else { throw CancellationError() }
        currentURL = url
        if replacingHistory { versions = [text] } else { versions.append(text) }
    }
}
