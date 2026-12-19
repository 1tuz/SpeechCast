import Foundation

/// Whether the new-task screen runs its one handshake for a pick: a day-fresh report is skipped, a
/// stale one is re-asked on the next open, and a failure this pick is never retried on its own.
/// (The queueing rules themselves live in `AgentProbeQueue`.)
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
