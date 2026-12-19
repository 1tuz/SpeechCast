import Foundation

/// At most one handshake runs; preflights supersede each other, checks wait. Pure.
struct AgentProbeQueue: Equatable, Sendable {
    struct Request: Equatable, Sendable, Identifiable {
        let harnessID: String
        let isPreflight: Bool
        let id: UUID
    }

    private(set) var running: Request?
    private(set) var pending: [Request] = []

    /// One request per harness id; a superseded preflight reports the running one.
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

    /// Nil while anything runs; otherwise the head, which becomes the running request.
    mutating func dequeue() -> Request? {
        guard running == nil, let head = pending.first else { return nil }
        pending.removeFirst()
        running = head
        return head
    }

    mutating func finishRunning() {
        running = nil
    }

    /// Removes matching requests; returns the cancelled ones so the caller closes their transport.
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
