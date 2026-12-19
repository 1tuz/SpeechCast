import SwiftUI

/// The AI cards read the coordinator's summaries; the faces they compose take plain values.
struct AgentSessionsWidget: View {
    @Environment(AgentCoordinator.self) private var agents
    @Environment(\.widgetSpan) private var span
    var isExpanded = false

    var body: some View {
        WidgetCardChrome(title: WidgetKind.aiSessions.title, symbol: WidgetKind.aiSessions.symbol) {
            if agents.summaries.isEmpty {
                Button { agents.show() } label: {
                    WidgetState(message: String(localized: "No AI sessions"))
                }
                .buttonStyle(WidgetActionStyle())
            } else if isExpanded {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                        ForEach(AgentWidgetModel.rows(from: agents.summaries, limit: visibleCount), id: \.id) { model in
                            row(model)
                        }
                    }
                }
            } else if let model = AgentWidgetModel.compact(sessions: agents.summaries.map(AgentWidgetModel.init(summary:))) {
                row(model)
            }
        }
    }

    /// The rows the expanded card shows before it scrolls.
    private var visibleCount: Int { span == .wide ? 4 : 2 }

    private func row(_ model: AgentWidgetModel) -> some View {
        Button { agents.show(id: model.id) } label: {
            AgentSessionCardRow(model: model)
        }
        .buttonStyle(WidgetActionStyle())
        .contextMenu {
            if model.state.isBusy {
                Button("Cancel") { agents.cancel(id: model.id) }
            }
            if model.state.isBusy || agents.summaries.contains(where: { $0.id == model.id && $0.isConnected }) {
                Button("Close Session") { Task { await agents.close(id: model.id) } }
            }
        }
    }
}

struct AgentUsageWidget: View {
    @Environment(AgentCoordinator.self) private var agents
    var isExpanded = false

    var body: some View {
        WidgetCardChrome(title: WidgetKind.aiUsage.title, symbol: WidgetKind.aiUsage.symbol) {
            TimelineView(.periodic(from: .now, by: 30)) { timeline in
                let rows = usageRows(at: timeline.date)
                if rows.isEmpty {
                    Button { agents.show() } label: {
                        WidgetState(message: String(localized: "No current plan usage"))
                    }
                    .buttonStyle(WidgetActionStyle())
                } else if isExpanded {
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                            ForEach(rows) { row in usageRow(row) }
                        }
                    }
                } else if let row = rows.first {
                    usageRow(row)
                }
            }
        }
    }

    private struct UsageRow: Identifiable {
        let id: String
        let title: String
        let caption: AgentUsageCardRow.Caption
        let fraction: Double
        var sessionID: UUID?
    }

    private func usageRows(at now: Date) -> [UsageRow] {
        let contexts: [UsageRow] = agents.summaries.compactMap { summary in
            guard summary.isConnected, let usage = summary.usage, usage.size > 0,
                  let fraction = usage.fraction else { return nil }
            return UsageRow(
                id: summary.id.uuidString, title: summary.harness + " · " + summary.title,
                caption: .label(String(localized: "Session context")),
                fraction: min(1, fraction), sessionID: summary.id)
        }
        let meters: [UsageRow] = agents.summaries.flatMap { summary in
            summary.quota.flatMap { pool in
                pool.meters.compactMap { meter in
                    guard let percent = meter.usedPercent else { return nil }
                    let title = meter.label ?? pool.label ?? meter.id
                    let caption = meter.resetsAt.map(AgentUsageCardRow.Caption.reset)
                        ?? .label(String(localized: "Quota"))
                    return UsageRow(
                        id: meter.id, title: title, caption: caption, fraction: percent / 100)
                }
            }
        }
        let plans: [UsageRow] = PlanUsage.Provider.allCases.flatMap { provider in
            guard let entry = agents.usageEntries[provider], !entry.failed,
                  let updated = entry.updatedAt, now.timeIntervalSince(updated) < PlanUsageEntry.staleAfter,
                  let usage = entry.usage else { return [UsageRow]() }
            return usage.windows.compactMap { window in
                if let reset = window.resetsAt, reset <= now { return nil }
                return UsageRow(
                    id: provider.rawValue + ":" + window.id,
                    title: provider.title + " · " + window.title,
                    caption: .label(String(localized: "Plan quota used")), fraction: window.fraction)
            }
        }
        return contexts + meters + plans
    }

    private func usageRow(_ row: UsageRow) -> some View {
        Button {
            if let sessionID = row.sessionID { agents.show(id: sessionID) } else { agents.show() }
        } label: {
            AgentUsageCardRow(title: row.title, caption: row.caption, fraction: row.fraction)
        }
        .buttonStyle(WidgetActionStyle())
    }
}
