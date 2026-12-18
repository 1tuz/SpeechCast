import Foundation

struct AgentActivity: Equatable, Sendable {
    let title: String
    let detail: String?
    let isComputerUse: Bool

    /// Nil for the states that carry no activity line; a running tool call titles the activity.
    static func make(state: AgentSessionState, running: ACPToolCall?, computerUse: String?,
                     planProgress: (done: Int, total: Int)?) -> AgentActivity? {
        switch state {
        case .idle, .ready, .failed:
            return nil
        case .connecting, .running, .awaitingApproval, .controllingComputer, .needsSignIn:
            break
        }
        if let running {
            let isComputerUse = computerUse.map { ComputerUsePolicy.isComputerUse(running, server: $0) } == true
            if isComputerUse, ComputerUsePolicy.action(of: running) == .actuate {
                return AgentActivity(title: running.title, detail: String(localized: "Mac control"),
                                     isComputerUse: true)
            }
            return AgentActivity(title: running.title, detail: nil, isComputerUse: false)
        }
        let detail = planProgress.map { String(localized: "Step \($0.done) of \($0.total)") }
        return AgentActivity(title: String(localized: "Working"), detail: detail, isComputerUse: false)
    }
}
