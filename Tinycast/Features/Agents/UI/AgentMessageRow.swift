import SwiftUI

/// The agent's reply as Markdown, with a copy button that fades in while the pointer is on it.
struct AgentMessageRow: View {
    let message: ACPTranscript.Message
    @State private var hovered = false

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
            let blocks = MarkdownBlock.parse(message.text, midStream: message.isStreaming)
            ChatMarkdownText(blocks: blocks)
                .font(.body)
                .foregroundStyle(.primary)
                .textSelection(.enabled)
            if !message.isStreaming {
                ChatCopyButton(text: message.text)
                    .opacity(hovered ? 1 : 0)
            }
        }
        .contentShape(Rectangle())
        .onHover { hovered = $0 }
    }
}
