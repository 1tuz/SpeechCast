import SwiftUI

/// The glass composer under the transcript; for a session it sends, for the new task it starts one.
/// The actions are handed in, so the field stays a pure input surface its parents wire up, and
/// `AgentComposerState` decides which controls the row holds at all.
struct AgentComposer: View {
    /// Nil on the new-task screen, where Send starts the session instead of a turn.
    let session: AgentSession?
    let state: AgentComposerState
    @Binding var draft: String
    let images: [ChatAttachment]
    let maximumTextHeight: CGFloat
    /// New task only: Send stays dark until the pick can actually start a task.
    var canStart = false
    /// New task only: the adapter menu's facts; nil leaves the control out.
    var harness: AgentHarnessMenu.Facts?
    var project: AgentProjectMenu.Facts?
    var tools: AgentToolsMenu.Facts?
    var computerUse: AgentComputerUseMenu.Facts?
    var model: AgentOptionMenu.Facts?
    var mode: AgentOptionMenu.Facts?
    /// A session's context readout; the new task has none to report.
    var usage: ACPUsage?
    var onAttachImages: (() -> Void)?
    var onRemoveImage: ((ChatAttachment) -> Void)?
    var isRecording = false
    /// The interim transcript while recording; never sent, staged or committed to the draft.
    var listeningTranscript = ""
    var onDictate: (() -> Void)?
    var onSend: (() -> Void)?
    /// A stable key for the new-task screen, whose text view has no session id to focus by.
    @State private var newTaskKey = UUID()

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            if isRecording {
                listeningStrip
            }
            if !images.isEmpty {
                chips
            }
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
            // The text's edge is the leading glyph's, which sits centred in its own hover square.
            .padding(.horizontal, Theme.Spacing.sm)
            .padding(.top, Theme.Spacing.xs)
            controlsRow
        }
        .padding(Theme.Spacing.md)
        .background {
            Color.clear.glassEffect(
                .regular, in: RoundedRectangle(cornerRadius: Theme.Radius.dialog, style: .continuous))
        }
    }

    private var sendEnabled: Bool {
        state.isStopEnabled || state.isSendEnabled && (session != nil || canStart)
    }

    /// Recognition lives in the strip while it runs; the draft only ever receives the finished text.
    private var listeningStrip: some View {
        HStack(spacing: Theme.Spacing.sm) {
            SymbolImage(name: "waveform", size: Theme.Size.transcriptGlyph)
                .foregroundStyle(Theme.Colors.progress)
            if listeningTranscript.isEmpty {
                Text("Listening…")
                    .foregroundStyle(.tertiary)
            } else {
                Text(verbatim: listeningTranscript)
                    .foregroundStyle(Theme.Colors.textSecondary)
            }
            Spacer(minLength: 0)
        }
        .font(.caption)
        .lineLimit(2)
        .padding(.horizontal, Theme.Spacing.sm)
        .padding(.vertical, Theme.Spacing.xs)
        .background(
            RoundedRectangle(cornerRadius: Theme.Radius.row, style: .continuous)
                .fill(Theme.Colors.cardFill)
        )
    }

    @ViewBuilder private var chips: some View {
        ScrollView(.horizontal) {
            HStack(spacing: Theme.Spacing.sm) {
                ForEach(images) { attachment in
                    AttachmentChip(attachment: attachment) {
                        onRemoveImage?(attachment)
                    }
                }
            }
        }
        .scrollIndicators(.never)
    }

    /// The chat row's staging: full labels, then the wordy menus drop to glyphs, then the
    /// context figures give way to the bare ring. No stage drops a control.
    @ViewBuilder private var controlsRow: some View {
        ViewThatFits(in: .horizontal) {
            controlRow(isCompact: false, bareContext: false)
            controlRow(isCompact: true, bareContext: false)
            controlRow(isCompact: true, bareContext: true)
        }
    }

    private func controlRow(isCompact: Bool, bareContext: Bool) -> some View {
        HStack(spacing: Theme.Spacing.xxs) {
            if let harness {
                AgentHarnessMenu(facts: harness)
            }
            if state.canAttachImages, let onAttachImages {
                AgentAttachmentMenu(onAttach: onAttachImages)
            }
            if let tools {
                AgentToolsMenu(facts: tools, showsTitle: !isCompact)
            }
            if state.showsComputerUse, let computerUse {
                AgentComputerUseMenu(facts: computerUse, showsTitle: !isCompact)
            }
            if let project {
                AgentProjectMenu(facts: project, showsTitle: !isCompact)
            }
            Spacer(minLength: Theme.Spacing.md)
            if state.showsModelMenu, let model {
                AgentOptionMenu(facts: model)
            }
            if state.showsModeMenu, let mode {
                AgentOptionMenu(facts: mode)
            }
            if let usage, usage.size > 0 {
                AgentContextReadout(usage: usage, showsFigures: !bareContext)
            }
            if onDictate != nil {
                micButton
            }
            ComposerSendButton(isBusy: state.isStopEnabled, isEnabled: sendEnabled, busyLabel: "Stop") {
                submit()
            }
            .padding(.leading, Theme.Spacing.xs)
        }
    }

    private var micButton: some View {
        Button {
            onDictate?()
        } label: {
            // A square stop in the destructive tone: a circled one reads as "record".
            Image(systemName: isRecording ? "stop.fill" : "mic")
                .font(Theme.Typography.composerSymbol)
                .foregroundStyle(isRecording ? Theme.Colors.destructive : Theme.Colors.textSecondary)
                .frame(width: Theme.Size.aiChatComposerControl, height: Theme.Size.aiChatComposerControl)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .composerControl()
        .help(isRecording ? "Stop Recording" : "Dictate Agent Task")
        .accessibilityLabel(isRecording ? "Stop Recording" : "Dictate Agent Task")
    }

    private func submit() {
        if state.isStopEnabled {
            session?.cancel()
        } else if sendEnabled {
            onSend?()
        }
    }
}

/// The session's context: the chat gauge's ring beside the used and size figures, which the
/// narrow stage of the row drops to the bare ring.
struct AgentContextReadout: View {
    let usage: ACPUsage
    var showsFigures = true

    var body: some View {
        HStack(spacing: Theme.Spacing.xs) {
            ContextRing(fill: usage.fraction ?? 0)
            if showsFigures {
                Text(verbatim: "\(usage.used.formatted()) / \(usage.size.formatted())")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(Theme.Colors.textTertiary)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, Theme.Spacing.sm)
        .frame(height: Theme.Size.aiChatComposerControl)
        .contentShape(Rectangle())
        .composerControl()
        .help("Session context")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            (usage.fraction ?? 0).formatted(.percent.precision(.fractionLength(0))))
    }
}
