import SwiftUI

/// A notice the agent raised mid-turn, in the severity's own colour on a quiet card.
struct AgentNoticeRow: View {
    let notice: ACPNotice

    var body: some View {
        HStack(alignment: .top, spacing: Theme.Spacing.md) {
            Image(systemName: glyph)
                .font(.callout)
                .foregroundStyle(tint)
                .frame(width: Theme.Size.transcriptGlyph)
            VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                Text(verbatim: notice.title)
                    .font(.callout.weight(.medium))
                if let description = notice.description {
                    Text(verbatim: description)
                        .font(.callout)
                        .foregroundStyle(Theme.Colors.textSecondary)
                        .textSelection(.enabled)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Theme.Spacing.md)
        .background(
            RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                .fill(Theme.Colors.cardFill)
        )
    }

    private var glyph: String {
        switch notice.severity {
        case .info: "info.circle"
        case .warning: "exclamationmark.triangle"
        case .error: "exclamationmark.octagon"
        case .other: "info.circle"
        }
    }

    private var tint: Color {
        switch notice.severity {
        case .info, .other: Theme.Colors.textSecondary
        case .warning: Theme.Colors.warning
        case .error: Theme.Colors.destructive
        }
    }
}
