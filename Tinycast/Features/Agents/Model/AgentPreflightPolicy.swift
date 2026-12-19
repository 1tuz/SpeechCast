import Foundation

/// When the new-task screen re-runs its one handshake for a pick.
enum AgentPreflightPolicy {
    enum Decision: Equatable {
        case probe
        case skip
    }

    static func decision(isFresh: Bool, failedThisPick: Bool, isProbing: Bool) -> Decision {
        if isProbing { return .skip }
        if failedThisPick { return .skip }
        return isFresh ? .skip : .probe
    }
}
