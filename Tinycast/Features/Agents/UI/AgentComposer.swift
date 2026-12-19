import AppKit
import SwiftUI

/// The glass composer under the transcript; for a session it sends, for the new task it starts one.
/// The actions are handed in, so the field stays a pure input surface its parents wire up.
struct AgentComposer: View {
    /// Nil on the new-task screen, where Send starts the session instead of a turn.
    let session: AgentSession?
    @Binding var draft: String
    let isRecording: Bool
    let maximumTextHeight: CGFloat
    /// New task only: Send stays dark until the pick can actually start a task.
    var canStart = false
    /// New task only: Send hands the prompt here instead of `session.send`.
    var onStart: ((String) -> Void)?
    var onDictate: (() -> Void)?
    /// A stable key for the new-task screen, whose text view has no session id to focus by.
    @State private var newTaskKey = UUID()

    private var canSend: Bool {
        !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            ZStack(alignment: .topLeading) {
                if draft.isEmpty {
                    Text("Give the agent a task…")
                        .foregroundStyle(.tertiary)
                        .allowsHitTesting(false)
                }
                ChatComposerTextView(
                    text: $draft, focusKey: session?.id ?? newTaskKey,
                    maximumTextHeight: maximumTextHeight,
                    isFileDragTargeted: .constant(false),
                    onDropFiles: { _ in },
                    onSubmit: submit)
            }
            // The text's edge is the mic glyph's, which sits centred in its own hover square.
            .padding(.horizontal, Theme.Spacing.sm)
            .padding(.top, Theme.Spacing.xs)
            HStack(spacing: Theme.Spacing.xs) {
                if onDictate != nil {
                    micButton
                }
                Spacer(minLength: Theme.Spacing.md)
                ComposerSendButton(isBusy: session?.isRunning == true, isEnabled: ready) {
                    submit()
                }
            }
        }
        .padding(Theme.Spacing.md)
        .background {
            Color.clear.glassEffect(
                .regular, in: RoundedRectangle(cornerRadius: Theme.Radius.dialog, style: .continuous))
        }
    }

    private var ready: Bool {
        if let session { return session.isRunning || canSend && session.isConnected }
        return canStart && canSend && !isRecording
    }

    private var micButton: some View {
        Button {
            onDictate?()
        } label: {
            Image(systemName: isRecording ? "stop.circle.fill" : "mic")
                .font(Theme.Typography.composerSymbol)
                .foregroundStyle(isRecording ? Theme.Widget.statusPending : Theme.Colors.textSecondary)
                .frame(width: Theme.Size.aiChatComposerControl, height: Theme.Size.aiChatComposerControl)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .composerControl()
        .help("Dictate Agent Task")
        .accessibilityLabel("Dictate Agent Task")
    }

    private func submit() {
        if let session {
            if session.isRunning {
                session.cancel()
            } else {
                session.send(draft)
                draft = ""
            }
        } else {
            onStart?(draft)
        }
    }
}
