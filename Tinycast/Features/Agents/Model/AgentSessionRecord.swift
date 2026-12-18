import Foundation

/// One row of the session history: everything a resumed session and its panel need, and nothing the
/// agent holds secret — no approval, stderr, server environment or credential is ever carried here.
struct AgentSessionRecord: Identifiable, Codable, Equatable, Sendable {
    let id: UUID

    /// The harness id, so a prototype bookmark file (`id`, `harness`, `folder`, `sessionID`) decodes as-is.
    let harness: String
    var folder: URL
    var sessionID: String?
    var title: String?
    var createdAt: Date?
    var updatedAt: Date?
    var harnessTitle: String?

    /// The full launch line used at start, so history can show and restart the exact command.
    var launchCommand: String?

    /// Servers granted at start: names, commands and arguments only — never an environment.
    var servers: [AgentMCPServer]?
    var computerUseServer: String?
    var isWorktree: Bool?

    /// Adapter state never deletes history: records resolve against every adapter id that exists
    /// today, enabled or not, and the rest are kept and written back until their adapter returns.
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
