import Foundation

/// What one handshake probe learned about an installed harness: the agent that answered, what it
/// can do, how it signs in and which options a session would start with — or the first failure.
struct AgentHarnessReport: Codable, Equatable, Sendable {
    let harnessID: String
    let executable: String
    let checkedAt: Date
    var agent: ACPInitializeResponse.Implementation?
    var capabilities: ACPCapabilities?
    var auth: ACPAuthStatus?
    var options: ACPSessionOptions?
    var failure: String?

    var isReachable: Bool {
        failure == nil && capabilities != nil
    }
}
