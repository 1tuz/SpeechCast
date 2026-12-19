import SwiftUI

/// How a turn ended: a failure keeps its card; a stop reason, a cancellation or an informational
/// note reads as a quiet glyph and line, at the weight of a tool row.
struct AgentStatusRow: View {
    let status: ACPTranscript.Status

    @ViewBuilder var body: some View {
        switch AgentStatusPresentation(status: status) {
        case .hidden:
            EmptyView()
        case .quiet(let message):
            line(message)
        case .card(let message):
            line(message)
                .padding(Theme.Spacing.md)
                .background(
                    RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                        .fill(Theme.Colors.cardFill)
                )
        }
    }

    private func line(_ message: String) -> some View {
        HStack(alignment: .top, spacing: Theme.Spacing.md) {
            Image(systemName: glyph)
                .font(.callout)
                .foregroundStyle(tint)
                .frame(width: Theme.Size.transcriptGlyph)
            Text(verbatim: message)
                .font(.callout)
                .foregroundStyle(tint)
                .textSelection(.enabled)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var glyph: String {
        switch status {
        case .stopReason: "stop.circle"
        case .cancelled: "xmark.circle"
        case .failure: "exclamationmark.triangle"
        case .info: "info.circle"
        }
    }

    private var tint: Color {
        switch status {
        case .failure: Theme.Colors.destructive
        case .info: Theme.Colors.textSecondary
        default: Theme.Colors.textTertiary
        }
    }
}
