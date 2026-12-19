import Foundation

/// Whether the new-task screen runs its one handshake for a pick: a day-fresh report is skipped, a
/// stale one is re-asked on the next open, and a failure this pick is never retried on its own.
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

    enum QueueDecision: Equatable {
        case run
        case enqueue
        case drop
    }

    /// The slot decision at entry: run now when nothing is in flight, queue latest-wins otherwise,
    /// and never start a second handshake for an id whose first one is still running.
    static func queue(id: String, running: String?, pending: String?) -> QueueDecision {
        if let running, running == id { return .drop }
        return running == nil && pending == nil ? .run : .enqueue
    }
}
