import Foundation

/// The probe serial queue: at most one handshake runs, later requests wait their turn, and
/// preflights supersede each other while Settings checks never cancel anything. Pure, so tests
/// pin every path the window and Settings can drive.
struct AgentProbeQueue: Equatable, Sendable {
    struct Request: Equatable, Sendable, Identifiable {
        let harnessID: String
        let isPreflight: Bool
        let id: UUID
    }

    private(set) var running: Request?
    private(set) var pending: [Request] = []

    /// One request per harness id; a preflight supersedes other preflights (pending ones removed,
    /// a running one reported so its transport can be closed), a Check waits and cancels nothing.
    @discardableResult
    mutating func enqueue(_ request: Request) -> [Request] {
        if running?.harnessID == request.harnessID
            || pending.contains(where: { $0.harnessID == request.harnessID })
        {
            return []
        }
        var cancelled: [Request] = []
        if request.isPreflight {
            pending.removeAll(where: \.isPreflight)
            if let runningRequest = running, runningRequest.isPreflight {
                cancelled.append(runningRequest)
                running = nil
            }
        }
        pending.append(request)
        return cancelled
    }

    /// Nil while anything is running — a second handshake can never be handed out — otherwise the
    /// head, which becomes the running request.
    mutating func dequeue() -> Request? {
        guard running == nil, let head = pending.first else { return nil }
        pending.removeFirst()
        running = head
        return head
    }

    mutating func finishRunning() {
        running = nil
    }

    /// Removes matching pending requests and the running one when it matches, returning what was
    /// cancelled so the caller can close the right transport.
    @discardableResult
    mutating func cancel(where belongs: (Request) -> Bool) -> [Request] {
        var cancelled: [Request] = []
        pending = pending.filter { request in
            if belongs(request) {
                cancelled.append(request)
                return false
            }
            return true
        }
        if let runningRequest = running, belongs(runningRequest) {
            cancelled.append(runningRequest)
            running = nil
        }
        return cancelled
    }

    @discardableResult
    mutating func cancelAll() -> [Request] {
        cancel(where: { _ in true })
    }

    /// Running + pending harness ids; the coordinator mirrors this into the observable set.
    var ids: Set<String> {
        var ids = pending.map(\.harnessID)
        if let running { ids.append(running.harnessID) }
        return Set(ids)
    }
}
