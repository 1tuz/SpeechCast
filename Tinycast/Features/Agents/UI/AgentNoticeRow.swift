import SwiftUI

/// A notice the agent raised mid-turn: warnings and errors keep the card, informational ones
/// read as a quiet glyph and line, at the weight of a tool row.
struct AgentNoticeRow: View {
    let notice: ACPNotice

    var body: some View {
        if keepsCard {
            content
                .padding(Theme.Spacing.md)
                .background(
                    RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                        .fill(Theme.Colors.cardFill)
                )
        } else {
            content
        }
    }

    private var content: some View {
        HStack(alignment: .top, spacing: Theme.Spacing.md) {
            Image(systemName: glyph)
                .font(.callout)
                .foregroundStyle(tint)
                .frame(width: Theme.Size.transcriptGlyph)
            VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                Text(verbatim: notice.title)
                    .font(.callout.weight(keepsCard ? .medium : .regular))
                if let description = notice.description {
                    Text(verbatim: description)
                        .font(.callout)
                        .foregroundStyle(Theme.Colors.textSecondary)
                        .textSelection(.enabled)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var keepsCard: Bool {
        switch notice.severity {
        case .warning, .error: true
        case .info, .other: false
        }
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
