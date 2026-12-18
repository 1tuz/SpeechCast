import SwiftUI

/// The session's current plan, pinned above the transcript so it stays visible while the agent works.
struct AgentPlanCard: View {
    let plan: ACPPlan

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            HStack(spacing: Theme.Spacing.sm) {
                Image(systemName: "list.bullet.rectangle")
                    .font(.callout)
                    .foregroundStyle(Theme.Colors.textSecondary)
                Text("Plan")
                    .font(.callout.weight(.medium))
                Spacer(minLength: 0)
                if let progress {
                    Text(verbatim: progress)
                        .font(Theme.Typography.badge)
                        .monospacedDigit()
                        .foregroundStyle(Theme.Colors.textTertiary)
                }
            }
            content
        }
        .padding(Theme.Spacing.lg)
        .background(
            RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                .fill(Theme.Colors.cardFill)
        )
        .overlay(
            RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                .strokeBorder(Theme.Colors.cardStroke, lineWidth: Theme.Size.hairline)
        )
    }

    private var progress: String? {
        guard let entries = plan.entries, !entries.isEmpty else { return nil }
        return String(localized: "\(plan.completedCount) of \(entries.count)")
    }

    @ViewBuilder private var content: some View {
        if let entries = plan.entries {
            VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                ForEach(Array(entries.enumerated()), id: \.offset) { _, entry in
                    HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.sm) {
                        marker(entry.status)
                            .frame(width: Theme.Size.transcriptGlyph)
                        priority(entry.priority)
                        Text(verbatim: entry.content)
                            .strikethrough(entry.status == .completed)
                            .foregroundStyle(
                                entry.status == .completed
                                    ? Theme.Colors.textTertiary : Theme.Colors.textPrimary)
                            .font(.callout)
                    }
                }
            }
        } else if case .markdown(let content, _) = plan.source {
            MarkdownView(blocks: MarkdownBlock.parse(content))
                .font(.callout)
        }
    }

    @ViewBuilder private func marker(_ status: ACPPlan.Entry.Status) -> some View {
        switch status {
        case .completed:
            Image(systemName: "checkmark.circle.fill")
                .font(.callout)
                .foregroundStyle(Theme.Colors.success)
        case .inProgress:
            ProgressView().controlSize(.mini)
        case .pending:
            Image(systemName: "circle")
                .font(.callout)
                .foregroundStyle(Theme.Colors.textTertiary)
        }
    }

    @ViewBuilder private func priority(_ priority: ACPPlan.Entry.Priority) -> some View {
        switch priority {
        case .high:
            Image(systemName: "exclamationmark.2")
                .font(.caption)
                .foregroundStyle(Theme.Widget.statusPending)
                .accessibilityLabel("High priority")
        case .medium:
            Image(systemName: "exclamationmark")
                .font(.caption)
                .foregroundStyle(Theme.Colors.textTertiary)
                .accessibilityLabel("Medium priority")
        case .low:
            Image(systemName: "minus")
                .font(.caption)
                .foregroundStyle(Theme.Colors.textTertiary)
                .accessibilityLabel("Low priority")
        }
    }
}
