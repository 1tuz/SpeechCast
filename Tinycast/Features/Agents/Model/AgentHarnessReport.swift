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

    /// A cached answer is trusted this long, counted per harness id and executable path.
    static let freshFor: TimeInterval = 24 * 60 * 60

    /// A report answers for one harness at one path; a failure never counts as fresh.
    static func isFresh(
        _ report: AgentHarnessReport?, for harnessID: String, executable: String, now: Date
    ) -> Bool {
        guard let report, report.harnessID == harnessID, report.executable == executable,
            report.failure == nil
        else { return false }
        return now.timeIntervalSince(report.checkedAt) < freshFor
    }
}
