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
                    .frame(maxWidth: Theme.Size.aiChatReadingWidth)
                    .frame(maxWidth: .infinity)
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
                .frame(maxWidth: Theme.Size.aiChatReadingWidth)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, Theme.Spacing.xxl)
                .padding(.bottom, Theme.Spacing.sm)
            }
            if let offer = coordinator.reconnectOffer(for: session) {
                AgentReconnectBar(offer: offer) { servers, computerUse in
                    Task { await coordinator.resume(session, servers: servers, computerUse: computerUse) }
                }
                .frame(maxWidth: Theme.Size.aiChatReadingWidth)
                .padding(.horizontal, Theme.Spacing.xxl)
                .padding(.bottom, Theme.Spacing.sm)
            }
            composer
                .frame(maxWidth: Theme.Size.aiChatReadingWidth)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, Theme.Spacing.xxl)
                .padding(.vertical, Theme.Spacing.sm)
        }
    }

    private var composer: some View {
        let state = coordinator.composerState(in: session)
        return AgentComposer(
            session: session,
            state: state,
            draft: Binding(
                get: { coordinator.drafts[session.id] ?? "" },
                set: { coordinator.drafts[session.id] = $0 }),
            images: coordinator.images(in: session),
            maximumTextHeight: composerHeight,
            tools: coordinator.toolsFacts(state, in: session),
            computerUse: coordinator.computerUseFacts(state, in: session),
            model: coordinator.modelFacts(state, in: session),
            mode: coordinator.modeFacts(state, in: session),
            usage: session.usage,
            onAttachImages: { coordinator.chooseImages(in: session) },
            onRemoveImage: { coordinator.removeImage($0, in: session) },
            isRecording: coordinator.recordingTask,
            listeningTranscript: coordinator.voiceTranscript,
            onDictate: { coordinator.startDictation() },
            onSend: { coordinator.send(in: session) })
    }

    // MARK: Header

    private var header: some View {
        let state = coordinator.composerState(in: session)
        return VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            // The composer row's staging: the project menu drops to its glyph before anything clips.
            ViewThatFits(in: .horizontal) {
                headerRow(state: state, showsProjectTitle: true)
                headerRow(state: state, showsProjectTitle: false)
            }
            statusLine
        }
        .padding(.horizontal, Theme.Spacing.xxl)
        .padding(.top, Theme.Spacing.sm)
        .padding(.bottom, Theme.Spacing.sm)
    }

    private func headerRow(state: AgentComposerState, showsProjectTitle: Bool) -> some View {
        HStack(spacing: Theme.Spacing.sm) {
            AgentSessionTitle(session: session)
            Spacer(minLength: Theme.Spacing.md)
            if let model = coordinator.modelFacts(state, in: session) {
                AgentOptionMenu(facts: model)
            }
            if let mode = coordinator.modeFacts(state, in: session) {
                AgentOptionMenu(facts: mode)
            }
            AgentProjectMenu(facts: coordinator.projectFacts(in: session), showsTitle: showsProjectTitle)
            actionsMenu
        }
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
            if session.hasControlledComputer {
                Text("Used Mac control")
                    .font(Theme.Typography.badge)
                    .foregroundStyle(Theme.Widget.statusPending)
                    .padding(.horizontal, Theme.Spacing.sm)
                    .padding(.vertical, Theme.Spacing.xxs)
                    .background(Capsule().fill(Theme.Colors.controlSurface))
            }
            if let facts {
                // Read-only words, so they are a caption here rather than a menu of their own.
                Text(verbatim: facts)
                    .font(.caption)
                    .foregroundStyle(Theme.Colors.textTertiary)
                    .lineLimit(1)
                    .truncationMode(.tail)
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

    /// Harness facts this session's own handshake learned: the agent's title and version, the account.
    private var facts: String? {
        var parts: [String] = []
        if let agent = sessionReport?.agent {
            parts = [agent.title ?? agent.name, agent.version].compactMap { $0 }
        } else {
            parts = [session.harness.title]
        }
        if let account = accountLabel { parts.append(account) }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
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
