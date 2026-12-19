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

    /// One AI Usage row: a session's context, one of the agent's quota meters, or a plan window.
    struct UsageRow: Equatable, Identifiable {
        enum Caption: Equatable {
            /// A fixed label for plan windows and session contexts.
            case label(String)
            /// A quota meter's reset, ticking on its own.
            case reset(Date)
        }

        let id: String
        let title: String
        let caption: Caption
        let fraction: Double
        var sessionID: UUID?
    }

    /// The usage card's rows: the live sessions first — contexts, then the agents' quota meters —
    /// then the plan windows. Only a connected session reports context or meters.
    static func usageRows(
        sessions: [AgentSessionSummary], plans: [PlanUsage.Provider: PlanUsageEntry], at now: Date
    ) -> [UsageRow] {
        let contexts: [UsageRow] = sessions.compactMap { summary in
            guard summary.isConnected, let usage = summary.usage, usage.size > 0,
                  let fraction = usage.fraction else { return nil }
            return UsageRow(
                id: summary.id.uuidString, title: summary.harness + " · " + summary.title,
                caption: .label(String(localized: "Session context")),
                fraction: min(1, fraction), sessionID: summary.id)
        }
        let meters: [UsageRow] = sessions.flatMap { summary in
            guard summary.isConnected else { return [UsageRow]() }
            return summary.quota.flatMap { pool in
                pool.meters.compactMap { meter in
                    guard let percent = meter.usedPercent else { return nil }
                return UsageRow(
                    id: summary.id.uuidString + "/" + pool.id + "/" + meter.id,
                    title: meter.label ?? pool.label ?? meter.id,
                    caption: meter.resetsAt.map(UsageRow.Caption.reset)
                        ?? .label(String(localized: "Quota")),
                    fraction: percent / 100, sessionID: summary.id)
                }
            }
        }
        let windows: [UsageRow] = PlanUsage.Provider.allCases.flatMap { provider in
            guard let entry = plans[provider], !entry.failed,
                  let updated = entry.updatedAt,
                  now.timeIntervalSince(updated) < PlanUsageEntry.staleAfter,
                  let usage = entry.usage else { return [UsageRow]() }
            return usage.windows.compactMap { window in
                if let reset = window.resetsAt, reset <= now { return nil }
                return UsageRow(
                    id: provider.rawValue + ":" + window.id,
                    title: provider.title + " · " + window.title,
                    caption: .label(String(localized: "Plan quota used")), fraction: window.fraction)
            }
        }
        return contexts + meters + windows
    }
}
