import Foundation

/// The sidebar's order: sessions still doing something first, then by recency; pure so tests pin it.
enum AgentSessionList {
    struct Entry: Equatable, Sendable {
        let id: UUID
        let state: AgentSessionState
        let updatedAt: Date?
    }

    /// Active first (`AgentSessionState.isActive`), then `updatedAt` descending, undated last.
    static func activeFirst(_ entries: [Entry]) -> [Entry] {
        entries.enumerated().sorted { lhs, rhs in
            let lhsActive = lhs.element.state.isActive
            let rhsActive = rhs.element.state.isActive
            if lhsActive != rhsActive { return lhsActive }
            switch (lhs.element.updatedAt, rhs.element.updatedAt) {
            case (let lhsDate?, let rhsDate?) where lhsDate != rhsDate:
                return lhsDate > rhsDate
            case (.some, nil):
                return true
            case (nil, .some):
                return false
            default:
                return lhs.offset < rhs.offset
            }
        }
        .map(\.element)
    }
}
