import Foundation

/// The one session an AI Sessions card draws. The pick order is the card's point: a session
/// that needs the user outranks one that merely works, and Mac control outranks plain running.
struct AgentWidgetModel: Equatable {
    let id: UUID
    let title: String
    let project: String
    let harness: String
    let status: String
    let activity: AgentActivity?
    let state: AgentSessionState
    let fraction: Double?

    init(
        id: UUID, title: String, project: String, harness: String, status: String,
        activity: AgentActivity?, state: AgentSessionState, fraction: Double?
    ) {
        self.id = id
        self.title = title
        self.project = project
        self.harness = harness
        self.status = status
        self.activity = activity
        self.state = state
        self.fraction = fraction
    }

    init(summary: AgentSessionSummary) {
        id = summary.id
        title = summary.title
        project = summary.project
        harness = summary.harness
        status = summary.state.title
        activity = summary.activity
        state = summary.state
        guard let usage = summary.usage, let fraction = usage.fraction, usage.used >= 0 else {
            self.fraction = nil
            return
        }
        self.fraction = min(1, fraction)
    }

    /// The compact card's pick: approval, then Mac control, then any working turn, then the
    /// first of what the caller gave — the coordinator's active-first, most-recent order.
    static func compact(sessions: [AgentWidgetModel]) -> AgentWidgetModel? {
        sessions.first { $0.state == .awaitingApproval }
            ?? sessions.first { $0.state == .controllingComputer }
            ?? sessions.first { $0.state.isBusy }
            ?? sessions.first
    }

    /// The expanded card's rows: active sessions first, then recent ones, capped at the count
    /// the card can show.
    static func rows(from sessions: [AgentSessionSummary], limit: Int) -> [AgentWidgetModel] {
        let entries = sessions.map {
            AgentSessionList.Entry(id: $0.id, state: $0.state, updatedAt: $0.updatedAt)
        }
        let ordered = Dictionary(uniqueKeysWithValues: AgentSessionList.activeFirst(entries).enumerated().map {
            ($1.id, $0)
        })
        return sessions.sorted { ordered[$0.id] ?? 0 < ordered[$1.id] ?? 0 }
            .prefix(max(0, limit))
            .map(AgentWidgetModel.init)
    }
}
