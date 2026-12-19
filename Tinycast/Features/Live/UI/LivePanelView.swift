import SwiftUI

struct LivePanelView: View {
    @Bindable var model: LivePanelState
    var onHeightChange: (CGFloat) -> Void
    var onRequestTextInput: () -> Void
    @State private var input = ""
    @FocusState private var inputFocused: Bool
    @State private var hovered = false

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            header
            if model.isExpanded {
                VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                    if !model.transcription.isEmpty {
                        Text(verbatim: model.transcription)
                            .font(Theme.Typography.rowTrailing)
                            .foregroundStyle(Theme.Colors.textSecondary)
                            .lineLimit(3)
                    }
                    if !model.action.isEmpty {
                        Text(verbatim: model.action)
                            .font(Theme.Typography.rowTrailing)
                            .foregroundStyle(Theme.Colors.textPrimary)
                            .lineLimit(2)
                    }
                    if let progress = model.progress {
                        ProgressView(value: progress).accessibilityLabel("Task progress")
                    }
                    facts
                    inputRow
                    footer
                }
            }
        }
        .padding(Theme.Spacing.lg)
        .frame(width: 370, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { onHeightChange($0) }
        .background(Theme.Colors.panelScrim)
        .background(GlassEffectView())
        .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.dialog, style: .continuous))
        .panelEntrance()
        .motionScope()
    }

    private var header: some View {
        HStack(spacing: Theme.Spacing.md) {
            statusMark
            Text(model.status.title)
                .font(Theme.Typography.panelTitle)
                .foregroundStyle(Theme.Colors.textPrimary)
                .lineLimit(1)
            Spacer(minLength: Theme.Spacing.xs)
            microphoneIndicator
            HeaderIconButton(
                symbol: model.isMuted ? "mic.slash.fill" : "mic.fill",
                label: model.isMuted ? "Unmute" : "Mute", action: model.onMute)
            HeaderIconButton(
                symbol: model.isPaused ? "play.fill" : "pause.fill",
                label: model.isPaused ? "Resume" : "Pause", action: model.onPause)
            HeaderIconButton(
                symbol: "stop.fill", label: "Stop", tint: Theme.Colors.destructive,
                action: model.onStop)
            HeaderIconButton(
                symbol: model.isExpanded ? "chevron.down" : "chevron.up",
                label: model.isExpanded ? "Collapse" : "Expand"
            ) { model.isExpanded.toggle() }
        }
        .padding(.horizontal, Theme.Spacing.xs)
        .padding(.vertical, Theme.Spacing.xxs)
        .background(
            RoundedRectangle(cornerRadius: Theme.Radius.row, style: .continuous)
                .fill(hovered ? Theme.Colors.rowHover : Color.clear)
        )
        .onHover { hovered in
            withAnimation(.easeOut(duration: Theme.Duration.hover)) { self.hovered = hovered }
        }
    }

    private var statusMark: some View {
        SymbolImage(name: symbol, size: Theme.Size.transcriptGlyph)
            .foregroundStyle(tint)
            .symbolEffect(
                .variableColor.iterative.dimInactiveLayers.nonReversing,
                isActive: model.status == .thinking || model.status == .working
                    || model.status == .reconnecting)
            .scaleEffect(model.isMicrophoneActive ? 0.85 + CGFloat(max(0, min(1, model.level))) * 0.3 : 1)
            .accessibilityHidden(true)
    }

    private var microphoneIndicator: some View {
        HStack(spacing: Theme.Spacing.xs) {
            Circle()
                .fill(model.isMicrophoneActive ? Theme.Colors.destructive : Theme.Colors.textSecondary)
                .frame(width: 7, height: 7)
            Text(model.isMicrophoneActive ? "Mic active" : "Mic off")
                .font(Theme.Typography.compactKeyCap)
                .foregroundStyle(Theme.Colors.textSecondary)
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var facts: some View {
        let facts = [model.agent, model.backend, model.model, model.mode]
            .filter { !$0.isEmpty }.joined(separator: " · ")
        if !facts.isEmpty {
            Text(verbatim: facts)
                .font(Theme.Typography.compactKeyCap)
                .foregroundStyle(Theme.Colors.textSecondary)
                .lineLimit(1)
        }
    }

    private var inputRow: some View {
        HStack(spacing: Theme.Spacing.sm) {
            TextField("Message", text: $input)
                .textFieldStyle(.plain)
                .focused($inputFocused)
                .onSubmit(submit)
                .accessibilityLabel("Message")
            Button {
                onRequestTextInput()
                inputFocused = true
            } label: {
                Image(systemName: "arrow.up.circle.fill")
            }
            .buttonStyle(.plain)
            .tooltip("Send")
            .accessibilityLabel("Send")
        }
        .padding(Theme.Spacing.sm)
        .background(
            RoundedRectangle(cornerRadius: Theme.Radius.barControl, style: .continuous)
                .fill(Theme.Colors.controlSurface))
    }

    private var footer: some View {
        HStack {
            Spacer()
            Button("Open Agents") { model.onOpenAgents() }
            Button("Live Settings") { model.onOpenSettings() }
            if model.agent.isEmpty {
                Button("Draft in Agents") { model.onDelegate() }
            }
        }
        .controlSize(.small)
    }

    private var symbol: String {
        switch model.status {
        case .listening: "waveform"
        case .thinking: "sparkles"
        case .working: "gearshape"
        case .speaking: "speaker.wave.2.fill"
        case .observing: "eye"
        case .controlling: "cursorarrow.motionlines"
        case .approval: "hand.raised"
        case .paused: "pause.circle"
        case .reconnecting: "progress.indicator"
        case .error: "exclamationmark.triangle.fill"
        }
    }

    private var tint: Color {
        switch model.status {
        case .controlling, .approval: Theme.Widget.statusPending
        case .paused: Theme.Colors.textSecondary
        case .error: Theme.Colors.destructive
        case .listening, .thinking, .speaking, .observing, .working, .reconnecting: Theme.Colors.progress
        }
    }

    private func submit() {
        let message = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !message.isEmpty else { return }
        input = ""
        model.onSubmit(message)
    }
}

private struct HeaderIconButton: View {
    let symbol: String
    let label: LocalizedStringResource
    var tint: Color = Theme.Colors.textPrimary
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .foregroundStyle(tint)
                .frame(width: 28, height: 22)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .tooltip(label.resolved())
        .accessibilityLabel(label)
    }
}
