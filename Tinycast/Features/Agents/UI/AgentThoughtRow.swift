import SwiftUI

/// The agent's thinking, folded into one quiet line; the reader opens it when they want it.
struct AgentThoughtRow: View {
    let thought: ACPTranscript.Thought
    /// Set the moment the stream ends, so the line can say how long the thinking took.
    @State private var startedAt: Date?
    @State private var duration: TimeInterval?
    @State private var isExpanded: Bool

    init(thought: ACPTranscript.Thought, isExpanded: Bool = false) {
        self.thought = thought
        _isExpanded = State(initialValue: isExpanded)
    }

    private var title: String {
        if thought.isStreaming { return String(localized: "Thinking…") }
        if let duration {
            let seconds = Duration.seconds(max(1, Int(duration.rounded())))
            return String(
                localized: "Thought for \(seconds.formatted(.units(allowed: [.seconds], width: .narrow)))")
        }
        return String(localized: "Thought")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            Button {
                withAnimation(.easeOut(duration: Theme.Duration.chatFooter)) { isExpanded.toggle() }
            } label: {
                HStack(spacing: Theme.Spacing.xs) {
                    if thought.isStreaming {
                        ProgressView().controlSize(.mini)
                    } else {
                        SymbolImage(name: "brain", size: Theme.Size.transcriptGlyph)
                            .symbolRenderingMode(.hierarchical)
                    }
                    Text(title)
                    Image(systemName: "chevron.right")
                        .font(Theme.Typography.keyCap)
                        .rotationEffect(.degrees(isExpanded ? 90 : 0))
                }
                .font(.callout)
                .foregroundStyle(Theme.Colors.textSecondary)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isExpanded ? "Hide thinking" : "Show thinking")
            if isExpanded {
                Text(verbatim: thought.text)
                    .font(Theme.Typography.code)
                    .foregroundStyle(Theme.Colors.textSecondary)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(Theme.Spacing.md)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                            .fill(Theme.Colors.cardFill)
                    )
                    .transition(.opacity)
            }
        }
        .onAppear {
            if thought.isStreaming, startedAt == nil { startedAt = Date() }
        }
        .onChange(of: thought.isStreaming) { _, streaming in
            guard !streaming, let startedAt else { return }
            duration = Date().timeIntervalSince(startedAt)
        }
    }
}
