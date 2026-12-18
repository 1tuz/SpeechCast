import SwiftUI

/// How a turn ended: a stop reason, a cancellation, or a failure in the destructive colour.
struct AgentStatusRow: View {
    let status: ACPTranscript.Status

    var body: some View {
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
        .padding(Theme.Spacing.md)
        .background(
            RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                .fill(Theme.Colors.cardFill)
        )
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

    private var message: String {
        switch status {
        case .stopReason(let reason): String(localized: "Stopped: \(reason)")
        case .cancelled: String(localized: "Cancelled")
        case .failure(let message): message
        case .info(let message): message
        }
    }
}
