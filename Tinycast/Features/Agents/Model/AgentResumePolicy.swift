import Foundation

/// Whether a stored session can reconnect right now; the sidebar menu, header and blocker all ask
/// this one question, so a row that says "Resume" never silently no-ops.
enum AgentResumePolicy {
    static func canResume(
        hasSessionID: Bool, isConnected: Bool, isRunning: Bool, enabled: Bool, installed: Bool
    ) -> Bool {
        hasSessionID && !isConnected && !isRunning && enabled && installed
    }
}
