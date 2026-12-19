import Foundation

/// Whether a stored session can reconnect right now; the sidebar menu, header and blocker all ask
/// this one question, so a row that says "Resume" never silently no-ops.
enum AgentResumePolicy {
    static func canResume(
        hasSessionID: Bool, isConnected: Bool, isRunning: Bool, enabled: Bool, installed: Bool
    ) -> Bool {
        hasSessionID && !isConnected && !isRunning && enabled && installed
    }

    /// A resume sends no prompt, so `start`'s answer says nothing; the connection is what tells
    /// the resume went through, and a connected session with no granted tools owes the sentence.
    static func notesMissingServers(isConnected: Bool, grantedServers: Int) -> Bool {
        isConnected && grantedServers == 0
    }
}
