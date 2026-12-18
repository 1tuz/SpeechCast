import Foundation
import Observation

@MainActor
@Observable
final class AgentSessionStore {
    enum StoreError: LocalizedError {
        case corruptIndex

        var errorDescription: String? {
            switch self {
            case .corruptIndex: String(localized: "The agent session history is unreadable.")
            }
        }
    }

    static let maximumRecords = 100

    struct Snapshot {
        var records: [AgentSessionRecord] = []
        var transcripts: [UUID: ACPTranscriptSnapshot] = [:]
    }

    private let directory: URL
    private let indexURL: URL

    init(directory: URL = AppPaths.applicationSupport().appending(path: "Agents", directoryHint: .isDirectory),
         indexURL: URL = AppPaths.applicationSupport().appending(path: "agent-sessions.json")) {
        self.directory = directory
        self.indexURL = indexURL
    }

    func load() async throws -> Snapshot {
        guard FileManager.default.fileExists(atPath: indexURL.path) else { return Snapshot() }
        let data = try await Self.read(indexURL)
        guard let records = try? JSONDecoder().decode([AgentSessionRecord].self, from: data) else {
            throw StoreError.corruptIndex
        }
        var transcripts: [UUID: ACPTranscriptSnapshot] = [:]
        for record in records {
            if let data = try? await Self.read(transcriptURL(record.id)),
               let snapshot = try? JSONDecoder().decode(ACPTranscriptSnapshot.self, from: data) {
                transcripts[record.id] = snapshot
            }
        }
        return Snapshot(records: records, transcripts: transcripts)
    }

    func save(_ records: [AgentSessionRecord]) async throws {
        try await Self.write(Self.bounded(records), to: indexURL)
    }

    func save(_ snapshot: ACPTranscriptSnapshot, for id: UUID) async throws {
        var trimmed = snapshot
        trimmed.trimmed()
        try await Self.write(trimmed, to: transcriptURL(id))
    }

    func removeTranscript(for id: UUID) async throws {
        let url = transcriptURL(id)
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        try await Self.remove(url)
    }

    // MARK: Probe reports

    /// The preflight handshake cache, keyed by harness id; missing or corrupt reads as empty.
    func loadReports() -> [String: AgentHarnessReport] {
        guard let data = try? Data(contentsOf: reportsURL) else { return [:] }
        guard let reports = try? JSONDecoder().decode([String: AgentHarnessReport].self, from: data)
        else { return [:] }
        return reports
    }

    /// Bounded to the adapters that exist: ids outside `keeping` are dropped from the file.
    func saveReports(_ reports: [String: AgentHarnessReport], keeping harnessIDs: Set<String>) async {
        let bounded = reports.filter { harnessIDs.contains($0.key) }
        guard !bounded.isEmpty || FileManager.default.fileExists(atPath: reportsURL.path) else { return }
        // A diagnostics cache; losing one write is not something to report.
        try? await Self.write(bounded, to: reportsURL)
    }

    private var reportsURL: URL {
        directory.appending(path: "harness-reports.json")
    }

    /// Only for termination, where an async write cannot be awaited.
    func saveNow(_ records: [AgentSessionRecord]) {
        guard let data = try? JSONEncoder().encode(Self.bounded(records)) else { return }
        try? FileManager.default.createDirectory(at: indexURL.deletingLastPathComponent(),
                                                 withIntermediateDirectories: true)
        try? data.write(to: indexURL, options: .atomic)
    }

    func saveNow(_ snapshot: ACPTranscriptSnapshot, for id: UUID) {
        var trimmed = snapshot
        trimmed.trimmed()
        guard let data = try? JSONEncoder().encode(trimmed) else { return }
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? data.write(to: transcriptURL(id), options: .atomic)
    }

    private func transcriptURL(_ id: UUID) -> URL {
        directory.appending(path: id.uuidString + ".json")
    }

    /// The record bound is by recency, so the oldest records overall are dropped — never the
    /// retained records that only ride the write because their adapter is gone.
    private static func bounded(_ records: [AgentSessionRecord]) -> [AgentSessionRecord] {
        guard records.count > maximumRecords else { return records }
        let ranked = records.enumerated().sorted { lhs, rhs in
            let lhsDate = lhs.element.updatedAt ?? lhs.element.createdAt ?? .distantPast
            let rhsDate = rhs.element.updatedAt ?? rhs.element.createdAt ?? .distantPast
            return lhsDate == rhsDate ? lhs.offset < rhs.offset : lhsDate > rhsDate
        }
        return ranked.prefix(maximumRecords).map(\.element)
    }

    @concurrent private static func read(_ url: URL) async throws -> Data {
        try Data(contentsOf: url)
    }

    @concurrent private static func write(_ value: some Encodable, to url: URL) async throws {
        let data = try JSONEncoder().encode(value)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
    }

    @concurrent private static func remove(_ url: URL) async throws {
        try FileManager.default.removeItem(at: url)
    }
}
