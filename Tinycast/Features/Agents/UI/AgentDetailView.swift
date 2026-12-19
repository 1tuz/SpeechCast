import SwiftUI

/// The right-hand pane: the selected session's header, transcript and composer, or the new-task screen.
struct AgentDetailView: View {
    @Environment(AgentCoordinator.self) private var coordinator

    var body: some View {
        GeometryReader { geometry in
            if let session = coordinator.selected {
                AgentSessionDetailView(session: session, composerHeight: composerHeight(geometry))
            } else {
                AgentNewTaskView(composerHeight: composerHeight(geometry))
            }
        }
    }

    private func composerHeight(_ geometry: GeometryProxy) -> CGFloat {
        ChatComposerTextView.maximumHeight(in: geometry.size.height)
    }
}

private struct AgentSessionDetailView: View {
    @Environment(AgentCoordinator.self) private var coordinator
    let session: AgentSession
    let composerHeight: CGFloat

    var body: some View {
        VStack(spacing: 0) {
            header
            if let plan = session.plans.primary {
                AgentPlanCard(plan: plan)
                    .padding(.horizontal, Theme.Spacing.xxl)
                    .padding(.bottom, Theme.Spacing.md)
            }
            AgentTranscriptView(session: session)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .id(session.id)
            if let request = session.permissions.first {
                AgentApprovalCard(
                    request: request, tool: session.transcript.toolCall(withID: request.toolCallID),
                    onAnswer: { session.answer(request, option: $0) }
                )
                .padding(.horizontal, Theme.Spacing.xxl)
                .padding(.bottom, Theme.Spacing.sm)
            }
            AgentComposer(
                session: session,
                draft: Binding(
                    get: { coordinator.drafts[session.id] ?? "" },
                    set: { coordinator.drafts[session.id] = $0 }),
                isRecording: false, maximumTextHeight: composerHeight
            )
            .frame(maxWidth: Theme.Size.aiChatReadingWidth)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, Theme.Spacing.xxl)
            .padding(.vertical, Theme.Spacing.sm)
        }
    }

    // MARK: Header

    private var header: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            HStack(spacing: Theme.Spacing.sm) {
                AgentSessionTitle(session: session)
                Spacer(minLength: Theme.Spacing.md)
                usage
                if session.options?.model != nil { modelMenu }
                if session.options?.modes.isEmpty == false { modeMenu }
                factsMenu
                actionsMenu
            }
            statusLine
        }
        .padding(.horizontal, Theme.Spacing.xxl)
        .padding(.top, Theme.Spacing.sm)
        .padding(.bottom, Theme.Spacing.sm)
    }

    private var statusLine: some View {
        HStack(spacing: Theme.Spacing.sm) {
            SymbolImage(name: session.state.symbol, size: Theme.Size.transcriptGlyph)
                .foregroundStyle(session.state.tone.color)
            Text(session.state.title)
                .font(.caption)
                .foregroundStyle(.secondary)
            if let activity = session.activity {
                Text(verbatim: "· \(activity.title)\(activity.detail.map { " · \($0)" } ?? "")")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            if session.isRunning {
                TimelineView(.periodic(from: .now, by: 1)) { timeline in
                    Text(verbatim: elapsed(at: timeline.date))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
            if let blocker = coordinator.resumeBlocker(for: session) {
                Text(blocker)
                    .font(.caption)
                    .foregroundStyle(Theme.Widget.statusPending)
            }
            Spacer(minLength: 0)
            if coordinator.canResume(session) {
                Button("Resume") {
                    Task { await coordinator.resume(session, servers: [], computerUse: nil) }
                }
                .controlSize(.small)
            }
        }
    }

    private func elapsed(at now: Date) -> String {
        guard let started = session.turnStartedAt else { return "" }
        let seconds = max(0, now.timeIntervalSince(started))
        return Duration.seconds(seconds).formatted(.time(pattern: .minuteSecond))
    }

    @ViewBuilder private var usage: some View {
        if let usage = session.usage, usage.size > 0 {
            let fraction = usage.fraction ?? 0
            Text(verbatim: "\(usage.used.formatted()) / \(usage.size.formatted())")
                .font(.caption.monospacedDigit())
                .foregroundStyle(Theme.Colors.textTertiary)
                .help("Session context")
                .accessibilityLabel(fraction.formatted(.percent.precision(.fractionLength(0))))
        }
    }

    /// Model and mode come only from what the session's own options advertised.
    private var modelMenu: some View {
        let option = session.options?.model
        return Menu {
            ForEach(Array((option?.choices ?? []).enumerated()), id: \.offset) { _, choice in
                Toggle(
                    isOn: Binding(
                        get: { option?.currentValue == choice.value },
                        set: { if $0 { select(option: option, value: choice.value) } })
                ) {
                    Text(verbatim: choice.name)
                }
            }
        } label: {
            ComposerControlLabel(title: option.map { Self.currentTitle(of: $0) }) {
                ComposerSymbol(name: "cpu")
            }
        }
        .composerMenu()
        .help("Switch this session's model")
    }

    private var modeMenu: some View {
        let modes = session.options?.modes ?? []
        let current = session.options?.mode
        return Menu {
            ForEach(modes) { mode in
                Toggle(
                    isOn: Binding(
                        get: { current?.id == mode.id },
                        set: { if $0 { select(mode: mode) } })
                ) {
                    Text(verbatim: mode.name)
                }
            }
        } label: {
            ComposerControlLabel(title: current?.name) {
                ComposerSymbol(name: "switch.2")
            }
        }
        .composerMenu()
        .help("Switch this session's mode")
    }

    /// Harness facts this session's own handshake learned: the agent's title and version, the account.
    private var factsMenu: some View {
        Menu {
            if let agent = sessionReport?.agent {
                Text(verbatim: [agent.title ?? agent.name, agent.version].compactMap { $0 }.joined(separator: " · "))
            } else {
                Text(verbatim: session.harness.title)
            }
            if let account = accountLabel {
                Text(verbatim: account)
            }
        } label: {
            ComposerControlLabel(title: session.harness.title, showsChevron: true) {
                ComposerSymbol(name: "sparkles")
            }
        }
        .composerMenu()
        .help("This agent")
    }

    /// The report of the session's own harness — never the new-task picker's `selectedReport`.
    private var sessionReport: AgentHarnessReport? {
        coordinator.harnessReports[session.harness.id]
    }

    private var accountLabel: String? {
        let status = session.auth ?? sessionReport?.auth
        let accounts = status?.accounts ?? []
        return accounts.first { $0.isActive == true }?.label ?? accounts.first?.label
    }

    private var actionsMenu: some View {
        Menu {
            AgentSessionActions(session: session)
        } label: {
            ComposerControlLabel(showsChevron: false) { ComposerSymbol(name: "ellipsis.circle") }
        }
        .composerMenu()
        .help("Actions")
        .accessibilityLabel("Actions")
    }

    private func select(option: ACPConfigOption?, value: String) {
        guard let id = option?.id else { return }
        Task {
            try? await session.select(option: id, value: value)
        }
    }

    private func select(mode: ACPSessionOptions.ACPMode) {
        Task {
            try? await session.select(mode: mode.id)
        }
    }

    private static func currentTitle(of option: ACPConfigOption) -> String {
        option.choices.first { $0.value == option.currentValue }?.name ?? option.currentValue ?? option.name
    }
}

/// The session's title, edited in place; committing renames it here and at the agent.
private struct AgentSessionTitle: View {
    @Environment(AgentCoordinator.self) private var coordinator
    let session: AgentSession
    @State private var isEditing = false
    @State private var draft = ""
    @FocusState private var focused: Bool

    var body: some View {
        Group {
            if isEditing {
                TextField("Session name", text: $draft)
                    .textFieldStyle(.plain)
                    .font(.headline)
                    .focused($focused)
                    .onSubmit { commit() }
                    .onExitCommand { isEditing = false }
                    .onChange(of: focused) { _, isFocused in
                        if !isFocused { commit() }
                    }
            } else {
                Text(verbatim: session.title)
                    .font(.headline)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .contentShape(Rectangle())
                    .onTapGesture(count: 2) { begin() }
            }
        }
        .help("Double-click to rename")
    }

    private func begin() {
        draft = session.title
        isEditing = true
        Task { @MainActor in focused = true }
    }

    private func commit() {
        guard isEditing else { return }
        isEditing = false
        let title = draft
        Task { await coordinator.rename(session, to: title) }
    }
}
