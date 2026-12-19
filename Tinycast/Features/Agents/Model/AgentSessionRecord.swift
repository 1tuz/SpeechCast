import Foundation

/// One history row: what a resumed session needs, and no secret the agent holds.
struct AgentSessionRecord: Identifiable, Codable, Equatable, Sendable {
    let id: UUID

    /// The harness id, so a prototype bookmark file decodes as-is.
    let harness: String
    var folder: URL
    var sessionID: String?
    /// Whether the last handshake could reconnect; nil on older records reads unknown.
    var canReconnect: Bool?
    var title: String?
    var createdAt: Date?
    var updatedAt: Date?
    var harnessTitle: String?

    /// The full launch line used at start, so history can show and restart the exact command.
    var launchCommand: String?

    /// Servers granted at start, names and commands only: the ever-growing offer basis.
    var servers: [AgentMCPServer]?
    var computerUseServer: String?
    var isWorktree: Bool?

    /// This run's grants, `[]` for none; missing reads as the basis (pre-split records).
    var lastRunServers: [AgentMCPServer]?
    var lastRunComputerUseServer: String?

    /// The latest run's server grants, for a stored session's read-only Tools menu.
    var latestServers: [AgentMCPServer] {
        lastRunServers ?? servers ?? []
    }

    /// The latest run's Computer Use backend, for a stored session's read-only menu.
    var latestComputerUseServer: String? {
        // Only records carrying the split have a truthful per-run backend fact.
        guard lastRunServers != nil else { return computerUseServer }
        return lastRunComputerUseServer
    }

    /// Records resolve against every adapter id today; the rest are kept until it returns.
    static func restorePlan(
        records: [AgentSessionRecord], adapterIDs: Set<String>
    ) -> (restorable: [AgentSessionRecord], retained: [AgentSessionRecord]) {
        var restorable: [AgentSessionRecord] = []
        var retained: [AgentSessionRecord] = []
        for record in records {
            if adapterIDs.contains(record.harness), record.folder.isFileURL {
                restorable.append(record)
            } else {
                retained.append(record)
            }
        }
        return (restorable, retained)
    }
}
