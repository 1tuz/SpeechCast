import Foundation

/// The one resume question the menu, header and blocker ask, so "Resume" never no-ops.
enum AgentResumePolicy {
    /// `canReconnect` is the recorded fact; nil reads unknown, and unknown is offered.
    static func canResume(
        canReconnect: Bool?, hasSessionID: Bool, isConnected: Bool, isRunning: Bool, enabled: Bool,
        installed: Bool
    ) -> Bool {
        canReconnect != false && hasSessionID && !isConnected && !isRunning && enabled && installed
    }

    /// The connection, not `start`'s answer, proves a resume; no granted tools owe the sentence.
    static func notesMissingServers(isConnected: Bool, grantedServers: Int) -> Bool {
        isConnected && grantedServers == 0
    }
}
