import SwiftUI

struct AgentSessionsWidget: View {
    @Environment(AgentCoordinator.self) private var agents
    var isExpanded = false

    var body: some View {
        WidgetCardChrome(title: WidgetKind.aiSessions.title, symbol: WidgetKind.aiSessions.symbol) {
            if agents.sessions.isEmpty {
                Button { agents.show() } label: {
                    WidgetState(message: String(localized: "No AI sessions"))
                }
                .buttonStyle(WidgetActionStyle())
            } else if isExpanded {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                        ForEach(agents.sessions) { session in sessionRow(session) }
                    }
                }
            } else if let session = agents.sessions.first(where: { !$0.permissions.isEmpty })
                ?? agents.sessions.first(where: { $0.isBusy }) ?? agents.sessions.first {
                sessionRow(session)
            }
        }
    }

    private func sessionRow(_ session: AgentSession) -> some View {
        Button { agents.show(session) } label: {
            VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                HStack {
                    Text(verbatim: session.title).lineLimit(1)
                    Spacer(minLength: 0)
                    if !session.permissions.isEmpty && !isExpanded {
                        Image(systemName: "hand.raised.fill")
                            .foregroundStyle(Theme.Widget.statusPending)
                            .accessibilityLabel(session.state.title)
                            .help(session.state.title)
                    } else {
                        Text(verbatim: session.state.title)
                            .foregroundStyle(Theme.Colors.widgetSecondary).lineLimit(1)
                    }
                }
                Text(verbatim: "\(session.harness.title) · \(session.folder.lastPathComponent)")
                    .foregroundStyle(Theme.Colors.widgetSecondary).lineLimit(1)
                if let usage = session.usage, usage.size > 0, usage.used >= 0 {
                    let fraction = min(1, Double(usage.used) / Double(usage.size))
                    HStack {
                        Text("Session context")
                        Spacer(minLength: 0)
                        Text(verbatim: fraction
                            .formatted(.percent.precision(.fractionLength(0))))
                    }
                    .foregroundStyle(Theme.Colors.widgetSecondary)
                    WidgetProgress(value: fraction)
                }
            }
            .font(.caption2)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(WidgetActionStyle())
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
        let fraction: Double
        var session: AgentSession?
    }

    private func usageRows(at now: Date) -> [UsageRow] {
        let plans: [UsageRow] = PlanUsage.Provider.allCases.flatMap { provider in
            guard let entry = agents.usageEntries[provider], !entry.failed,
                  let updated = entry.updatedAt, now.timeIntervalSince(updated) < PlanUsageEntry.staleAfter,
                  let usage = entry.usage else { return [UsageRow]() }
            return usage.windows.compactMap { window in
                if let reset = window.resetsAt, reset <= now { return nil }
                return UsageRow(id: provider.rawValue + ":" + window.id,
                                title: provider.title + " · " + window.title, fraction: window.fraction)
            }
        }
        let contexts: [UsageRow] = agents.sessions.compactMap { session in
            guard session.isConnected, let usage = session.usage, usage.size > 0 else { return nil }
            return UsageRow(id: session.id.uuidString, title: session.harness.title + " · " + session.title,
                            fraction: min(1, Double(usage.used) / Double(usage.size)), session: session)
        }
        return plans + contexts
    }

    private func usageRow(_ row: UsageRow) -> some View {
        Button { agents.show(row.session) } label: {
            VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                Text(verbatim: row.title).lineLimit(1)
                HStack {
                    if row.session == nil { Text("Plan quota used") } else { Text("Session context") }
                    Spacer(minLength: 0)
                    Text(verbatim: row.fraction.formatted(.percent.precision(.fractionLength(0))))
                }
                .foregroundStyle(Theme.Colors.widgetSecondary)
                WidgetProgress(value: row.fraction)
            }
            .font(.caption2)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(WidgetActionStyle())
    }
}
