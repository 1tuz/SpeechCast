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
                let rows = AgentWidgetModel.usageRows(
                    sessions: agents.summaries, plans: agents.usageEntries, at: timeline.date)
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

    private func usageRow(_ row: AgentWidgetModel.UsageRow) -> some View {
        Button {
            if let sessionID = row.sessionID { agents.show(id: sessionID) } else { agents.show() }
        } label: {
            AgentUsageCardRow(title: row.title, caption: row.caption, fraction: row.fraction)
        }
        .buttonStyle(WidgetActionStyle())
    }
}
