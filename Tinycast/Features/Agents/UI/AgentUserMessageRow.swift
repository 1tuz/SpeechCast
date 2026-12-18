import SwiftUI

/// What the user asked, shown back exactly as they typed it, against the other messages' fill.
struct AgentUserMessageRow: View {
    let message: ACPTranscript.Message

    var body: some View {
        HStack {
            Spacer(minLength: Theme.Spacing.xxl)
            Text(verbatim: message.text)
                .textSelection(.enabled)
                .padding(.horizontal, Theme.Spacing.xl)
                .padding(.vertical, Theme.Spacing.md)
                .background(
                    RoundedRectangle(cornerRadius: Theme.Radius.row, style: .continuous)
                        .fill(Theme.Colors.controlSurface)
                )
        }
    }
}
