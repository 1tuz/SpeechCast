import AppKit
import Observation
import UniformTypeIdentifiers

/// Owns the Agents window: the session list, the new-task state and every action on a session.
@MainActor
@Observable
final class AgentCoordinator {
    private unowned let core: AppCore
    private let window: AppWindowController
    private let store = AgentSessionStore()
    private let activity = AgentActivityController()

    /// Active first, then by recency; the sidebar and the widgets read it in this order.
    private(set) var sessions: [AgentSession] = []
    var selection: UUID?
    private(set) var installations: [AgentInstallation] = []
    private(set) var scanning = false
    private(set) var harnessReports: [String: AgentHarnessReport] = [:]
    private(set) var probesInFlight: Set<String> = []
    private(set) var historyError: String?

    var drafts: [UUID: String] = [:]
    /// Staged pictures per session; the new task's ride along until it starts.
    var draftImages: [UUID: [ChatAttachment]] = [:]

    // MARK: New-task state

    var selectedHarnessID: String? {
        didSet {
            failedPicks.removeAll()
            pruneNewTaskChoices()
        }
    }
    /// Nil means the default project; the worktree switch appears only for a Git repository.
    var folder: URL? {
        didSet {
            // A switch away from Git hides the switch, so the flag must not survive it unseen.
            if worktree, !isGitRepository { worktree = false }
        }
    }
    var worktree = false
    var chosenModel: String?
    var chosenMode: String?
    var selectedServers: Set<UUID> = []
    var newTaskImages: [ChatAttachment] = []
    var draft = ""
    private(set) var voiceUnavailable = false
    private var voiceStartedInNewTask = false
    /// While the Computer Use confirmation is up, so Send cannot stack a second start.
    private(set) var isConfirming = false
    var recordingTask: Bool { core.speechVoice.recordingTask }

    /// The interim transcript while the composer's dictation records; the final text lands later.
    var voiceTranscript: String { core.speechVoice.transcript }

    var computerServerID: UUID? {
        get { computerServers.first { $0.name == core.settings.agentComputerUse }?.id }
        set {
            if let newValue { selectedServers.remove(newValue) }
            core.settings.agentComputerUse = computerServers.first { $0.id == newValue }?.name ?? ""
        }
    }

    @ObservationIgnored private var scan: Task<Void, Never>?
    @ObservationIgnored private var history: Task<Void, Never>?
    @ObservationIgnored private var loaded = false
    @ObservationIgnored private var reportsLoaded = false
    @ObservationIgnored private var pendingScan = false
    @ObservationIgnored private var retainedRecords: [AgentSessionRecord] = []
    @ObservationIgnored private var retainedTranscripts: [UUID: ACPTranscriptSnapshot] = [:]
    @ObservationIgnored private var indexSave: Task<Void, Never>?
    /// Kept until the write returns, so Forget's await covers the save itself, not just the wait.
    @ObservationIgnored private var transcriptSaves: [UUID: (token: UUID, task: Task<Void, Never>)] = [:]
    /// Harnesses whose handshake failed this pick; never retried on its own.
    @ObservationIgnored private var failedPicks: Set<String> = []
    /// The pure probe queue plus its one worker task; `probesInFlight` mirrors the queue's ids.
    @ObservationIgnored private var queue = AgentProbeQueue()
    @ObservationIgnored private var probeWorker: Task<Void, Never>?
    @ObservationIgnored private var probesStopped = false
    @ObservationIgnored private var probeTransport: ACPTransport?
    @ObservationIgnored private var gitCheck: (path: String, isRepository: Bool)?
    @ObservationIgnored private var detected: [AgentMCPServer] = []
    /// One owned task per session: a newer choice cancels the older request.
    @ObservationIgnored private var selectionTasks: [UUID: (token: UUID, task: Task<Void, Never>)] = [:]
    @ObservationIgnored private static let saveDelay = Duration.milliseconds(500)

    init(core: AppCore) {
        self.core = core
        window = AppWindowController(
            title: String(localized: "SpeechCast Agents"), contentSize: Theme.Size.aiChatWindow,
            minimumSize: Theme.Size.aiChatWindowMinimum, resizable: true,
            autosaveName: "SpeechCastAgents", activation: core.activationPolicy)
        observeHarnesses()
        observeComputerUseChoice()
    }

    private static let liveHarness = AgentHarness(
        id: "speechcast-live", title: "SpeechCast Live", command: "", arguments: [],
        baseCommand: nil, installHint: nil, isBuiltIn: false)

    func makeLiveSession() -> AgentSession {
        loadHistory()
        let id = UUID()
        let folder = FileManager.default.homeDirectoryForCurrentUser
        let now = Date()
        let record = AgentSessionRecord(id: id, harness: Self.liveHarness.id, folder: folder,
                                        sessionID: nil, canReconnect: false, title: "SpeechCast Live",
                                        createdAt: now, updatedAt: now, harnessTitle: "SpeechCast Live")
        let session = AgentSession(id: id, harness: Self.liveHarness, folder: folder, record: record)
        observe(session)
        sessions.append(session)
        session.liveState(.ready)
        return session
    }

    func stageLiveDraft(_ text: String) {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        draft += (draft.isEmpty ? "" : "\n\n") + text
        selection = nil
        show()
    }

    /// Sessions Live drives: its panel reports them, so the activity panel stays out of the way.
    @ObservationIgnored private var liveDriven: Set<UUID> = []

    /// A Live session opens like a new task from the Live picks, minus the composer's own state.
    func startLiveAgent(_ preferences: LivePreferences, computerUseName: String?) async -> AgentSession? {
        guard ProcessRole.current == .main,
              let harness = harnesses.first(where: { $0.id == preferences.agent }) else { return nil }
        if installations.isEmpty { await scanAdapters() }
        guard !Task.isCancelled, preferences == core.settings.livePreferences,
              !preferences.grantsComputerUse || (computerUseName ?? "") == core.settings.agentComputerUse,
              let executable = enabledExecutable(harness) else { return nil }
        let folder = preferences.folder.isEmpty
            ? FileManager.default.homeDirectoryForCurrentUser
            : URL(fileURLWithPath: preferences.folder, isDirectory: true)
        let granted = Set(preferences.toolServerIDs)
        var computerUse: AgentMCPServer?
        if preferences.grantsComputerUse, let computerUseName {
            guard let server = computerServers.first(where: { $0.name == computerUseName }) else { return nil }
            computerUse = server
        }
        let session = AgentSession(harness: harness, folder: folder)
        observe(session)
        sessions.insert(session, at: 0)
        liveDriven.insert(session.id)
        _ = await session.start(
            executable: executable, servers: servers.filter { granted.contains($0.id.uuidString) },
            computerUse: computerUse, worktree: false, prompt: nil, model: nil, mode: nil)
        return session
    }

    /// The first Live start may precede the Agents window, so discovery runs on demand.
    private func scanAdapters() async {
        rescan()
        for _ in 0..<200 where scanning {
            try? await Task.sleep(for: .milliseconds(50))
        }
    }

    // MARK: - Derived

    var selected: AgentSession? { sessions.first { $0.id == selection } }
    var activeSessions: [AgentSession] { sessions.filter { $0.state.isActive } }
    var usageEntries: [PlanUsage.Provider: PlanUsageEntry] { core.planUsage.entries }

    /// The widget cards' view of the sessions: plain values, read in the list's own order.
    var summaries: [AgentSessionSummary] {
        sessions.map {
            AgentSessionSummary(
                id: $0.id, title: $0.title, project: $0.folder.lastPathComponent,
                harness: $0.harness.title, state: $0.state, activity: $0.activity,
                usage: $0.usage, quota: $0.quota, updatedAt: $0.record?.updatedAt,
                isConnected: $0.isConnected)
        }
    }

    var harnesses: [AgentHarness] { core.agentSettings.configuration.all }
    var enabledInstallations: [AgentInstallation] {
        let enabled = Set(core.agentSettings.configuration.resolved().map(\.id))
        return installations.filter { enabled.contains($0.harness.id) }
    }

    func executable(_ harness: AgentHarness) -> URL? {
        installations.first { $0.harness == harness }?.executable
    }

    /// The one "enabled and installed" fact: nothing starts or resumes a disabled adapter.
    func enabledExecutable(_ harness: AgentHarness) -> URL? {
        enabledInstallations.first { $0.harness == harness }?.executable
    }

    var selectedHarness: AgentHarness? {
        selectedHarnessID.flatMap { id in harnesses.first { $0.id == id } }
    }

    var selectedReport: AgentHarnessReport? {
        selectedHarnessID.flatMap { harnessReports[$0] }
    }

    /// Send on the new-task screen stays dark until a pick can actually start a task.
    var canStartNewTask: Bool {
        selectedHarness.map { enabledExecutable($0) != nil } == true
    }

    /// The Tools control exists while a server can be toggled or the feature is off to explain.
    var offersServerToggles: Bool {
        !servers.isEmpty || !core.mcpCoordinator.isActive
    }

    /// The capability facts behind one composer; the pure state decides what may show.
    func composerState(in session: AgentSession?) -> AgentComposerState {
        if let session {
            // A stored session's live grants were emptied by stop(); the record still holds them.
            let hasComputerUse = session.computerUseServer != nil
                || session.record?.latestComputerUseServer != nil
            return AgentComposerState.make(
                report: nil, state: session.state, options: session.options,
                capabilities: session.capabilities, hasComputerServers: hasComputerUse,
                isGitRepository: false, draft: drafts[session.id] ?? "",
                isRecording: recordingTask, isConfirming: false)
        }
        return AgentComposerState.make(
            report: selectedReport, state: nil, options: nil, capabilities: nil,
            hasComputerServers: !computerServers.isEmpty, isGitRepository: isGitRepository,
            draft: draft, isRecording: recordingTask, isConfirming: isConfirming)
    }

    // MARK: The controls' facts

    /// The harness menu's facts; nil while no installed adapter can be listed.
    func harnessFacts() -> AgentHarnessMenu.Facts? {
        let choices = enabledInstallations.compactMap { installation -> AgentHarnessMenu.Choice? in
            guard installation.executable != nil else { return nil }
            return AgentHarnessMenu.Choice(id: installation.harness.id, title: installation.harness.title)
        }
        guard !choices.isEmpty else { return nil }
        return AgentHarnessMenu.Facts(
            selectedID: selectedHarnessID, choices: choices,
            onSelect: { [weak self] in self?.selectedHarnessID = $0 })
    }

    /// The model menu's facts: the session's option, or the pick's report's, pre-gated.
    func modelFacts(
        _ composer: AgentComposerState, in session: AgentSession?
    ) -> AgentOptionMenu.Facts? {
        guard composer.showsModelMenu else { return nil }
        let option = session?.options?.model ?? selectedReport?.options?.model
        guard let option else { return nil }
        let current = session == nil ? (chosenModel ?? option.currentValue) : option.currentValue
        return AgentOptionMenu.Facts(
            symbol: "cpu",
            title: Self.choiceTitle(of: option, current: current),
            choices: option.choices.map {
                AgentOptionMenu.Choice(
                    id: $0.value, name: $0.name, group: $0.group, isCurrent: $0.value == current)
            },
            onSelect: { [weak self] value in
                guard let self else { return }
                if let session {
                    select(option: option.id, value: value, in: session)
                } else {
                    chosenModel = value
                }
            },
            help: session == nil
                ? String(localized: "Choose the model this task runs on")
                : String(localized: "Switch this session's model"))
    }

    /// The mode menu's facts: `modes` first, else the `mode` config option.
    func modeFacts(
        _ composer: AgentComposerState, in session: AgentSession?
    ) -> AgentOptionMenu.Facts? {
        guard composer.showsModeMenu else { return nil }
        if let session {
            let options = session.options
            if let modes = options?.modes, !modes.isEmpty {
                return AgentOptionMenu.Facts(
                    symbol: "switch.2", title: options?.mode?.name,
                    choices: modes.map {
                        AgentOptionMenu.Choice(
                            id: $0.id, name: $0.name, isCurrent: $0.id == options?.currentModeID)
                    },
                    onSelect: { [weak self] in self?.select(mode: $0, in: session) },
                    help: String(localized: "Switch this session's mode"))
            }
            guard let option = options?.modeOption else { return nil }
            let onSelect: (String) -> Void = { [weak self] value in
                self?.select(option: option.id, value: value, in: session)
            }
            return optionFacts(option, help: String(localized: "Switch this session's mode"),
                               onSelect: onSelect)
        }
        guard let options = selectedReport?.options else { return nil }
        if !options.modes.isEmpty {
            let current = chosenMode ?? options.currentModeID
            return AgentOptionMenu.Facts(
                symbol: "switch.2",
                title: options.modes.first { $0.id == current }?.name,
                choices: options.modes.map {
                    AgentOptionMenu.Choice(id: $0.id, name: $0.name, isCurrent: $0.id == current)
                },
                onSelect: { [weak self] in self?.chosenMode = $0 },
                help: String(localized: "Choose the mode this task starts in"))
        }
        guard let option = options.modeOption else { return nil }
        let current = chosenMode ?? option.currentValue
        return AgentOptionMenu.Facts(
            symbol: "switch.2", title: Self.choiceTitle(of: option, current: current),
            choices: option.choices.map {
                AgentOptionMenu.Choice(
                    id: $0.value, name: $0.name, group: $0.group, isCurrent: $0.value == current)
            },
            onSelect: { [weak self] in self?.chosenMode = $0 },
            help: String(localized: "Choose the mode this task starts in"))
    }

    private func optionFacts(
        _ option: ACPConfigOption, help: String, onSelect: @escaping (String) -> Void
    ) -> AgentOptionMenu.Facts {
        AgentOptionMenu.Facts(
            symbol: "switch.2", title: Self.choiceTitle(of: option, current: option.currentValue),
            choices: option.choices.map {
                AgentOptionMenu.Choice(
                    id: $0.value, name: $0.name, group: $0.group,
                    isCurrent: $0.value == option.currentValue)
            },
            onSelect: onSelect, help: help)
    }

    /// The Tools menu's facts: a new task's toggles, or a session's stated grants.
    func toolsFacts(
        _ composer: AgentComposerState, in session: AgentSession?
    ) -> AgentToolsMenu.Facts? {
        guard composer.grantsAreEditable else {
            // A stored session's live list was emptied by stop(); its record holds the truth.
            let granted: [AgentMCPServer]
            if let session {
                granted = session.isConnected
                    ? session.servers
                    : session.record?.latestServers ?? session.servers
            } else {
                granted = []
            }
            return AgentToolsMenu.Facts(
                rows: granted.map(Self.toolRow(isOn: true, onToggle: nil)),
                notice: granted.isEmpty
                    ? String(localized: "This session runs without extra MCP servers.") : nil)
        }
        guard offersServerToggles else { return nil }
        if !core.mcpCoordinator.isActive {
            return AgentToolsMenu.Facts(
                rows: [],
                notice: String(localized: "Enable AI and MCP to share servers with a task."))
        }
        return AgentToolsMenu.Facts(
            rows: servers.map { server in
                AgentToolsMenu.Row(
                    server: .init(id: server.id, name: server.name, command: server.command),
                    isOn: selectedServers.contains(server.id),
                    onToggle: { [weak self] added in self?.toggleServer(server.id, added) })
            },
            notice: nil)
    }

    /// The Computer Use menu's facts: this session's backend, or the new task's choice.
    func computerUseFacts(
        _ composer: AgentComposerState, in session: AgentSession?
    ) -> AgentComputerUseMenu.Facts? {
        guard composer.showsComputerUse else { return nil }
        guard composer.grantsAreEditable else {
            // A stored session states its latest run's backend; a live one states its own grants.
            guard let session,
                let name = session.computerUseServer ?? session.record?.latestComputerUseServer,
                let granted = session.servers.first(where: { $0.name == name })
                    ?? session.record?.latestServers.first(where: { $0.name == name })
            else { return nil }
            return AgentComputerUseMenu.Facts(rows: [
                .init(server: .init(id: granted.id, name: granted.name, command: granted.command),
                      isOn: true, onSelect: nil)
            ], screenRecording: Permissions.hasScreenRecording(),
               accessibility: Permissions.isAccessibilityTrusted())
        }
        return AgentComputerUseMenu.Facts(
            rows: computerServers.map { server in
                .init(
                    server: .init(id: server.id, name: server.name, command: server.command),
                    isOn: computerServerID == server.id,
                    onSelect: { [weak self] _, added in self?.toggleComputerServer(server.id, added) })
            },
            screenRecording: Permissions.hasScreenRecording(),
            accessibility: Permissions.isAccessibilityTrusted())
    }

    private static func toolRow(
        isOn: Bool, onToggle: ((Bool) -> Void)?
    ) -> (AgentMCPServer) -> AgentToolsMenu.Row {
        { AgentToolsMenu.Row(
            server: .init(id: $0.id, name: $0.name, command: $0.command),
            isOn: isOn, onToggle: onToggle) }
    }

    private func toggleServer(_ id: UUID, _ added: Bool) {
        if added { selectedServers.insert(id) } else { selectedServers.remove(id) }
    }

    private func toggleComputerServer(_ id: UUID, _ added: Bool) {
        computerServerID = added ? id : nil
    }

    /// The project menu's facts: the new task picks and switches, a session's header states.
    func projectFacts(in session: AgentSession?) -> AgentProjectMenu.Facts {
        let folder = session?.folder ?? effectiveFolder
        guard session == nil else {
            return AgentProjectMenu.Facts(folderName: folder.lastPathComponent, folderPath: folder.path)
        }
        return AgentProjectMenu.Facts(
            folderName: folder.lastPathComponent, folderPath: folder.path,
            projects: projects,
            onSelect: { [weak self] in self?.folder = $0 },
            onChooseFolder: { [weak self] in self?.chooseFolder() },
            showsWorktree: isGitRepository, isWorktree: worktree,
            onSetWorktree: { [weak self] in self?.worktree = $0 })
    }

    private static func choiceTitle(of option: ACPConfigOption, current: String?) -> String {
        option.choices.first { $0.value == current }?.name ?? current ?? option.name
    }

    // Only explicitly trusted local servers without credentials can leave the chat permission flow.
    private var configured: [AgentMCPServer] {
        core.mcpCoordinator.servers.compactMap { server in
            guard server.trust == .always, server.isEnabled,
                  case .stdio(let command, let arguments, let keys) = server.transport, keys.isEmpty
            else { return nil }
            return .init(id: server.id, name: server.slug, command: command, arguments: arguments)
        }
    }

    private func matchingBackend(_ command: String) -> ComputerUseBackend? {
        ComputerUseBackend.builtIns.first { $0.matches(command: command) }
    }

    var servers: [AgentMCPServer] {
        configured.filter { matchingBackend($0.command) == nil && $0.name != core.settings.agentComputerUse }
    }

    var computerServerChoices: [AgentMCPServer] {
        guard core.mcpCoordinator.isActive else { return [] }
        let reserved = Set(core.mcpSettings.servers.compactMap { server -> String? in
            guard case .stdio(let command, _, _) = server.transport else { return nil }
            return matchingBackend(command)?.id
        })
        let trusted = configured
        return trusted + detected.filter { candidate in
            guard let backend = matchingBackend(candidate.command) else { return false }
            return !reserved.contains(backend.id) && !core.mcpCoordinator.slugs.contains(candidate.name)
        }
    }

    var computerServers: [AgentMCPServer] {
        computerServerChoices.filter { matchingBackend($0.command) != nil || $0.name == core.settings.agentComputerUse }
    }

    /// The folders a new task can name: the records' own folders, newest first, worktrees left out.
    var projects: [URL] {
        let records = sessions.compactMap(\.record) + retainedRecords
        let root = AgentWorkspace.root().standardizedFileURL.path
        var seen: Set<String> = []
        var projects: [URL] = []
        for record in records.sorted(by: {
            ($0.updatedAt ?? $0.createdAt ?? .distantPast) > ($1.updatedAt ?? $1.createdAt ?? .distantPast)
        }) {
            let path = record.folder.standardizedFileURL.path
            guard !path.hasPrefix(root), seen.insert(path).inserted else { continue }
            projects.append(record.folder)
        }
        return projects
    }

    /// What a new task without an explicit folder runs in: the latest project, else home.
    var effectiveFolder: URL {
        folder ?? projects.first ?? FileManager.default.homeDirectoryForCurrentUser
    }

    var isGitRepository: Bool {
        let path = effectiveFolder.path
        if let gitCheck, gitCheck.path == path { return gitCheck.isRepository }
        let isRepository = AgentWorkspace.isGitRepository(effectiveFolder)
        gitCheck = (path, isRepository)
        return isRepository
    }

    /// The one resume fact: the menu, header button and blocker all ask this policy.
    func canResume(_ session: AgentSession) -> Bool {
        let enabled = core.agentSettings.configuration.resolved().contains { $0.id == session.harness.id }
        return AgentResumePolicy.canResume(
            canReconnect: reconnectFact(session),
            hasSessionID: session.record?.sessionID != nil,
            isConnected: session.isConnected, isRunning: session.isRunning,
            enabled: enabled, installed: enabledExecutable(session.harness) != nil)
    }

    /// The record's fact first; a record without one falls to the cached report, else unknown.
    private func reconnectFact(_ session: AgentSession) -> Bool? {
        if let recorded = session.record?.canReconnect { return recorded }
        return harnessReports[session.harness.id]?.capabilities?.canReconnect
    }

    /// Why a stored, stopped session cannot reconnect; a missing offer needs no reason line.
    func resumeBlocker(for session: AgentSession) -> LocalizedStringResource? {
        let enabled = core.agentSettings.configuration.resolved().contains { $0.id == session.harness.id }
        guard session.record?.sessionID != nil, !session.isConnected, !session.isRunning,
            !canResume(session), !enabled || enabledExecutable(session.harness) == nil
        else { return nil }
        return enabled ? "Adapter not installed" : "Adapter off"
    }

    /// The recorded grants still eligible today; nil leaves Resume with no tools to offer.
    func reconnectOffer(for session: AgentSession) -> AgentReconnectOffer? {
        guard canResume(session) else { return nil }
        return AgentReconnectPolicy.offer(
            for: session.record, availableServers: servers, availableComputerUse: computerServers)
    }

    // MARK: - The window

    func show(_ session: AgentSession? = nil) {
        guard ProcessRole.current == .main else { return }
        if core.paletteCoordinator.isVisible { core.paletteCoordinator.hidePalette(restoreFocus: false) }
        if let session { selection = session.id }
        loadReportsIfNeeded()
        loadHistory()
        rescan()
        window.show(chrome: AgentWindowChrome(coordinator: self)) {
            SidebarSplitViewController(
                autosaveName: "SpeechCastAgentsSplitView",
                sidebar: AgentSidebarView().environment(self),
                detail: AgentDetailView().environment(self))
        }
    }

    /// ⌘Q's target while the window is key; false leaves the chord to the other windows.
    func closeWindowIfKey() -> Bool {
        guard NSApp.keyWindow?.identifier == AgentWindowChrome.windowIdentifier else { return false }
        window.close()
        return true
    }

    func toggleLive() {
        core.live.toggle()
    }

    func showSettings() {
        core.settingsCoordinator.showSettings(tab: .agents)
    }

    /// Discovery locates executables without launching, so it covers disabled adapters.
    func rescan() {
        guard ProcessRole.current == .main else { return }
        guard !scanning else {
            pendingScan = true
            return
        }
        scanning = true
        pendingScan = false
        let harnesses = core.agentSettings.configuration.all
        scan = Task { [weak self] in
            async let tools = AgentDiscovery.computerTools()
            let results = await AgentDiscovery.scan(harnesses)
            let paths = await tools
            guard let self else { return }
            let cancelled = Task.isCancelled
            if !cancelled {
                detected = ComputerUseBackend.builtIns.compactMap { backend in
                    guard let url = paths[backend] else { return nil }
                    return detected.first { $0.command == url.path } ??
                        .init(id: UUID(), name: backend.id, command: url.path, arguments: backend.arguments)
                }
                installations = results
                revokeServers(excluding: nil)
                refreshNewTaskSelection()
            }
            scanning = false
            scan = nil
            guard !cancelled else { return }
            if pendingScan {
                pendingScan = false
                rescan()
            }
        }
    }

    /// A lost adapter clears the pick; never a substitute.
    private func refreshNewTaskSelection() {
        guard let id = selectedHarnessID else { return }
        let usable = enabledInstallations.contains { $0.harness.id == id && $0.executable != nil }
        if !usable { selectedHarnessID = nil }
    }

    private func observeComputerUseChoice() {
        withObservationTracking {
            _ = core.settings.agentComputerUse
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if let id = computerServerID { selectedServers.remove(id) }
                observeComputerUseChoice()
            }
        }
    }

    /// Re-resolves on a store edit, so a new adapter is scannable at once.
    private func observeHarnesses() {
        withObservationTracking { [weak self] in
            _ = self?.core.agentSettings.configuration
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self else { return }
                observeHarnesses()
                rescan()
                refreshNewTaskSelection()
                relinkRetainedRecords()
            }
        }
    }

    /// A removed adapter's records wait in `retainedRecords`; re-adding relinks.
    private func relinkRetainedRecords() {
        guard loaded, !retainedRecords.isEmpty else { return }
        let adapters = core.agentSettings.configuration.all + [Self.liveHarness]
        let plan = AgentSessionRecord.restorePlan(
            records: retainedRecords, adapterIDs: Set(adapters.map(\.id)))
        guard !plan.restorable.isEmpty else { return }
        retainedRecords = plan.retained
        for item in plan.restorable {
            guard let harness = adapters.first(where: { $0.id == item.harness }) else { continue }
            let session = AgentSession(id: item.id, harness: harness, folder: item.folder,
                                       record: item, restored: retainedTranscripts[item.id])
            observe(session)
            sessions.append(session)
        }
        reorderSessions()
    }

    // MARK: - Preflight

    private func loadReportsIfNeeded() {
        guard !reportsLoaded else { return }
        reportsLoaded = true
        for (id, report) in store.loadReports() where harnessReports[id] == nil {
            harnessReports[id] = report
        }
    }

    /// The new-task screen's one handshake; a later pick supersedes, leaving cancels.
    func preflight() {
        guard ProcessRole.current == .main, let harness = selectedHarness,
            let executable = enabledExecutable(harness)
        else { return }
        loadReportsIfNeeded()
        let decision = AgentPreflightPolicy.decision(
            isFresh: AgentHarnessReport.isFresh(
                harnessReports[harness.id], for: harness.id, executable: executable.path, now: Date()),
            failedThisPick: failedPicks.contains(harness.id),
            isProbing: probesInFlight.contains(harness.id))
        guard decision == .probe else { return }
        enqueue(AgentProbeQueue.Request(harnessID: harness.id, isPreflight: true, id: UUID()))
    }

    /// The whole new-task screen went away: no preflight of it can matter any more.
    func cancelPreflight() {
        cancel(where: \.isPreflight)
    }

    /// One bounded handshake for the Settings pane; it waits its turn and cancels nothing.
    func probe(_ harnessID: String) {
        guard ProcessRole.current == .main else { return }
        enqueue(AgentProbeQueue.Request(harnessID: harnessID, isPreflight: false, id: UUID()))
    }

    // MARK: - The probe queue

    private func enqueue(_ request: AgentProbeQueue.Request) {
        // stop() is terminal: a late enqueue must not start a worker over the cancelled one.
        guard !probesStopped else { return }
        // A preflight superseding a RUNNING preflight is reported cancelled: close its process.
        let superseded = queue.enqueue(request)
        syncProbesInFlight()
        if !superseded.isEmpty {
            probeTransport?.close()
            probeTransport = nil
        }
        startProbeWorkerIfNeeded()
    }

    private func cancel(where belongs: (AgentProbeQueue.Request) -> Bool) {
        let running = queue.running
        let cancelled = queue.cancel(where: belongs)
        syncProbesInFlight()
        // The transport is the running handshake's, so it closes only when that one was cancelled.
        if let running, cancelled.contains(running) {
            probeTransport?.close()
            probeTransport = nil
        }
    }

    /// The queue's one worker: it drains the queue and exits; the next enqueue starts another.
    private func startProbeWorkerIfNeeded() {
        guard probeWorker == nil else { return }
        probeWorker = Task { [weak self] in
            await self?.workQueue()
        }
    }

    private func workQueue() async {
        while let request = queue.dequeue() {
            syncProbesInFlight()
            await run(request)
        }
        probeWorker = nil
    }

    /// One handshake's life, revalidated after every suspension.
    private func run(_ request: AgentProbeQueue.Request) async {
        defer {
            queue.finishRunning()
            probeTransport = nil
            syncProbesInFlight()
        }
        if !installations.contains(where: { $0.harness.id == request.harnessID }) { rescan() }
        while let scan = scan { await scan.value }
        guard queue.running == request,
            let harness = core.agentSettings.configuration.all.first(where: { $0.id == request.harnessID })
        else { return }
        guard let executable = installations.first(where: { $0.harness.id == request.harnessID })?
            .executable
        else {
            record(Self.report(harnessID: request.harnessID, failure: String(localized: "Not installed")),
                   for: request.harnessID)
            return
        }
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("agent-probe-\(UUID().uuidString)", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        } catch {
            record(Self.report(harnessID: request.harnessID, failure: error.localizedDescription),
                   for: request.harnessID)
            return
        }
        defer { try? FileManager.default.removeItem(at: folder) }
        // Awaited directly so this worker's cancellation reaches the handshake's own close handler.
        let report = await AgentHarnessProbe.inspect(
            harnessID: request.harnessID, executable: executable, arguments: harness.arguments,
            folder: folder, onStart: { [weak self] in self?.probeTransport = $0 })
        // Revalidated after the handshake: a superseded or stopped request discards its answer.
        guard queue.running == request else { return }
        record(report, for: request.harnessID)
    }

    private func syncProbesInFlight() {
        probesInFlight = queue.ids
    }

    /// One landing place for handshake outcomes: the cache, the disk and the retry rule agree.
    private func record(_ report: AgentHarnessReport, for harnessID: String) {
        harnessReports[harnessID] = report
        if report.failure != nil {
            failedPicks.insert(harnessID)
        } else {
            failedPicks.remove(harnessID)
        }
        pruneNewTaskChoices()
        saveReports()
    }

    /// A kept choice lives only while the pick's report can still apply it when the session opens.
    private func pruneNewTaskChoices() {
        guard let report = selectedReport, report.isReachable,
            report.capabilities?.sessionOptions == true, let options = report.options
        else {
            chosenModel = nil
            chosenMode = nil
            return
        }
        if let model = chosenModel,
            options.model?.choices.contains(where: { $0.value == model }) != true {
            chosenModel = nil
        }
        if let mode = chosenMode, !options.modes.contains(where: { $0.id == mode }),
            options.modeOption?.choices.contains(where: { $0.value == mode }) != true {
            chosenMode = nil
        }
    }

    private static func report(harnessID: String, failure: String) -> AgentHarnessReport {
        AgentHarnessReport(
            harnessID: harnessID, executable: "", checkedAt: Date(), agent: nil, capabilities: nil,
            auth: nil, options: nil, failure: failure)
    }

    private func saveReports() {
        let ids = Set(core.agentSettings.configuration.resolved().map(\.id))
        Task { [store, reports = harnessReports] in
            await store.saveReports(reports, keeping: ids)
        }
    }

    // MARK: - New task

    func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.directoryURL = folder
        if panel.runModal() == .OK {
            // Cleared before the assignment, so the worktree walk runs once, not twice per pick.
            gitCheck = nil
            folder = panel.url
        }
    }

    func start(_ blocks: [ACPContentBlock]) async {
        guard ProcessRole.current == .main, selection == nil, !recordingTask, blocks.isEmpty == false,
            let harness = selectedHarness, let executable = enabledExecutable(harness),
            !worktree || isGitRepository
        else { return }
        let promptText = blocks.compactMap(\.text).joined()
        let folder = effectiveFolder
        let stagedImages = newTaskImages
        let granted = servers.filter { selectedServers.contains($0.id) }
        var computerUse: AgentMCPServer?
        if let computerServerID {
            guard let server = computerServers.first(where: { $0.id == computerServerID }) else { return }
            isConfirming = true
            let confirmed = await core.confirm(
                title: String(localized: "This session can see and control your Mac."),
                message: AgentComputerUseConsent.message(
                    harness: harness.title, folder: folder.path, server: server,
                    screenRecording: Permissions.hasScreenRecording(),
                    accessibility: Permissions.isAccessibilityTrusted()),
                symbol: "desktopcomputer", confirmTitle: String(localized: "Allow once"),
                tone: .neutral, confirmRole: .standard)
            isConfirming = false
            guard confirmed else { return }
            // Everything the user could have touched while the dialog was up is asked for again.
            guard !Task.isCancelled, selectedHarness == harness, effectiveFolder == folder,
                selection == nil, enabledExecutable(harness) == executable,
                computerServerID == self.computerServerID, computerServers.contains(server),
                granted == servers.filter({ selectedServers.contains($0.id) }), !recordingTask,
                draft.trimmingCharacters(in: .whitespacesAndNewlines)
                    == promptText.trimmingCharacters(in: .whitespacesAndNewlines),
                stagedImages == newTaskImages
            else { return }
            computerUse = server
        }
        let session = AgentSession(harness: harness, folder: folder)
        observe(session)
        sessions.insert(session, at: 0)
        selection = session.id
        let promptWentOut = await session.start(
            executable: executable, servers: granted, computerUse: computerUse,
            worktree: worktree, prompt: blocks, model: chosenModel, mode: chosenMode)
        // Only what went out is cleared; a refused precondition keeps the draft for the retry.
        guard promptWentOut else {
            drafts[session.id] = draft
            if newTaskImages.isEmpty == false { draftImages[session.id] = newTaskImages }
            return
        }
        draft = ""
        newTaskImages = []
        selectedServers.removeAll()
        worktree = false
        chosenModel = nil
        chosenMode = nil
    }

    /// The composer's contents as the session's next turn; the pictures ride as image blocks.
    func send(in session: AgentSession) {
        guard !recordingTask else { return }
        let text = drafts[session.id] ?? ""
        let blocks = promptBlocks(text: text, images: images(in: session))
        guard blocks.isEmpty == false else { return }
        session.send(blocks)
        drafts[session.id] = ""
        draftImages[session.id] = nil
    }

    /// A model or mode change is applied by the agent; a refusal is told in-transcript.
    func select(option id: String, value: String, in session: AgentSession) {
        runSelection(for: session) {
            try await session.select(option: id, value: value)
        }
    }

    func select(mode id: String, in session: AgentSession) {
        runSelection(for: session) {
            try await session.select(mode: id)
        }
    }

    /// One owned task per session, so rapid choices never arrive out of order.
    private func runSelection(
        for session: AgentSession, _ request: @escaping () async throws -> Void
    ) {
        let id = session.id
        selectionTasks[id]?.task.cancel()
        let token = UUID()
        selectionTasks[id] = (token, Task { [weak self] in
            defer {
                if self?.selectionTasks[id]?.token == token { self?.selectionTasks[id] = nil }
            }
            do {
                try await request()
            } catch is CancellationError {
                return
            } catch {
                guard let self, !Task.isCancelled,
                    self.sessions.contains(where: { $0.id == id })
                else { return }
                session.noteSelectionFailure(error.localizedDescription)
            }
        })
    }

    // MARK: Staged images

    /// The pictures staged for one composer target; nil is the new task.
    func images(in session: AgentSession?) -> [ChatAttachment] {
        guard let session else { return newTaskImages }
        return draftImages[session.id] ?? []
    }

    func removeImage(_ attachment: ChatAttachment, in session: AgentSession?) {
        if let session {
            draftImages[session.id]?.removeAll { $0.id == attachment.id }
        } else {
            newTaskImages.removeAll { $0.id == attachment.id }
        }
    }

    /// The open panel lists pictures only; reading, resizing and refusals ride the chat's reader.
    func chooseImages(in session: AgentSession?) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = [.image]
        panel.prompt = String(localized: "Attach")
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, !panel.urls.isEmpty else { return }
        let urls = panel.urls
        let id = session?.id
        Task { [weak self] in
            let outcomes = await Task.detached(priority: .userInitiated) {
                urls.map { ChatAttachmentReader.read($0) }
            }.value
            guard let self else { return }
            applyStaging(outcomes, in: id)
        }
    }

    /// Text first, then each staged picture as an ACP image block; empty means nothing to send.
    func promptBlocks(text: String, images attachments: [ChatAttachment]) -> [ACPContentBlock] {
        var blocks: [ACPContentBlock] = text.isEmpty ? [] : [.text(text)]
        for attachment in attachments {
            guard let image = attachment.image else { continue }
            blocks.append(.image(data: image.data.base64EncodedString(), mimeType: image.mimeType))
        }
        return blocks
    }

    /// Valid files stage even when a later one failed; the refusals aggregate into one report.
    private func applyStaging(_ outcomes: [ChatAttachmentReader.Outcome], in id: UUID?) {
        var staged = imagesFor(id)
        var refusals: [String] = []
        for outcome in outcomes {
            switch outcome {
            case .staged(let item):
                guard staged.count < AIAttachmentBudget.maxCount else {
                    refusals.append(ChatAttachmentRefusal.count.message)
                    continue
                }
                guard AIAttachmentBudget.admits(
                    images: staged.compactMap(\.image), documents: [],
                    addingBytes: item.payload.byteCount)
                else {
                    refusals.append(ChatAttachmentRefusal.size.message)
                    continue
                }
                staged.append(
                    ChatAttachment(payload: item.payload, name: item.name, preview: item.preview))
            case .failed(let refusal):
                refusals.append(refusal.message)
            }
        }
        if let id {
            draftImages[id] = staged
        } else {
            newTaskImages = staged
        }
        if let message = Self.refusalReport(refusals) {
            core.showMessage(message, tone: .neutral)
        }
    }

    /// One specific reason when there is one; otherwise how much of the pick did not stage.
    private static func refusalReport(_ refusals: [String]) -> String? {
        guard refusals.isEmpty == false else { return nil }
        let distinct = Array(Set(refusals))
        return distinct.count == 1
            ? distinct[0]
            : String(localized: "\(refusals.count) files could not be attached.")
    }

    private func imagesFor(_ id: UUID?) -> [ChatAttachment] {
        guard let id else { return newTaskImages }
        return draftImages[id] ?? []
    }

    /// A resume never re-grants silently; a Computer Use choice confirms like a new task.
    func resume(_ session: AgentSession, servers granted: [AgentMCPServer] = [],
                computerUse: AgentMCPServer? = nil) async {
        guard ProcessRole.current == .main, session.record?.sessionID != nil,
            !session.isConnected, !session.isRunning,
            let executable = enabledExecutable(session.harness)
        else { return }
        if let computerUse {
            isConfirming = true
            let confirmed = await core.confirm(
                title: String(localized: "This session can see and control your Mac."),
                message: AgentComputerUseConsent.message(
                    harness: session.harness.title, folder: session.folder.path, server: computerUse,
                    screenRecording: Permissions.hasScreenRecording(),
                    accessibility: Permissions.isAccessibilityTrusted()),
                symbol: "desktopcomputer", confirmTitle: String(localized: "Allow once"),
                tone: .neutral, confirmRole: .standard)
            isConfirming = false
            // Everything the dialog could have outlived is asked for again before granting.
            guard confirmed, !Task.isCancelled, enabledExecutable(session.harness) == executable,
                session.record?.sessionID != nil, !session.isConnected, !session.isRunning,
                granted.allSatisfy({ servers.contains($0) }),
                computerServers.contains(computerUse)
            else { return }
        }
        let resumed = granted + (computerUse.map { [$0] } ?? [])
        // A resume sends no prompt, so the connection is what tells the resume went through.
        _ = await session.start(
            executable: executable, servers: granted, computerUse: computerUse, worktree: false,
            prompt: nil, model: nil, mode: nil)
        if AgentResumePolicy.notesMissingServers(
            isConnected: session.isConnected, grantedServers: resumed.count) {
            session.note(.info(String(localized: "This session runs without extra MCP servers.")))
        }
    }

    func cancel(_ session: AgentSession) {
        if session.isLive { core.live.stop(); return }
        session.cancel()
    }

    /// Widget actions arrive by id: their cards hold summaries, never a session.
    func cancel(id: UUID) {
        guard let session = sessions.first(where: { $0.id == id }) else { return }
        cancel(session)
    }

    func close(_ session: AgentSession) async {
        if session.isLive { core.live.stop(); return }
        await session.close()
    }

    func close(id: UUID) async {
        guard let session = sessions.first(where: { $0.id == id }) else { return }
        await close(session)
    }

    func show(id: UUID) {
        show(sessions.first { $0.id == id })
    }

    func rename(_ session: AgentSession, to title: String) async {
        await session.rename(title)
    }

    /// Forgetting deletes the transcript, so it asks first like every irreversible action.
    func forget(_ session: AgentSession) async {
        guard !session.isLive || !session.liveActive else { return }
        guard await core.confirm(
            title: String(localized: "Forget this session?"),
            message: String(
                localized: "Its transcript is deleted from this Mac and cannot be recovered."),
            symbol: "trash", confirmTitle: String(localized: "Forget")) else { return }
        await forgetConfirmed(session)
    }

    /// Forget wins over a scheduled or in-save transcript write, so no orphan file returns.
    func forgetConfirmed(_ session: AgentSession) async {
        guard !session.isLive || !session.liveActive else { return }
        session.stop()
        selectionTasks[session.id]?.task.cancel()
        selectionTasks[session.id] = nil
        sessions.removeAll { $0.id == session.id }
        drafts.removeValue(forKey: session.id)
        draftImages.removeValue(forKey: session.id)
        if selection == session.id { selection = nil }
        let id = session.id
        transcriptSaves[id]?.task.cancel()
        // The dictionary keeps the write until it returns, so this await really covers it.
        await transcriptSaves[id]?.task.value
        transcriptSaves[id] = nil
        try? await store.removeTranscript(for: id)
        writeIndex()
    }

    func removeWorktree(_ session: AgentSession) {
        guard !session.state.isBusy, !session.isConnected, !session.removingWorktree else { return }
        session.removingWorktree = true
        Task {
            defer { session.removingWorktree = false }
            guard await core.confirm(
                title: String(localized: "Remove worktree?"),
                message: String(
                    localized: "Git will remove this worktree only if it has no changes, ignored files, or new commits."),
                symbol: "folder.badge.minus", confirmTitle: String(localized: "Remove Worktree")) else { return }
            guard !session.state.isBusy, !session.isConnected, sessions.contains(where: { $0 === session }) else { return }
            do {
                try await AgentWorkspace.remove(folder: session.folder, id: session.id)
                await forgetConfirmed(session)
            } catch {
                historyError = error.localizedDescription
            }
        }
    }

    // MARK: - Voice, servers, teardown

    func startDictation() {
        toggleVoiceTask()
    }

    func toggleVoiceTask() {
        guard ProcessRole.current == .main else { return }
        if !window.focus() { show() }
        let destination = selection
        if !recordingTask { voiceStartedInNewTask = destination == nil }
        voiceUnavailable = !core.speechVoice.toggleTaskDraft { [weak self] text in
            guard let self else { return }
            if let id = destination {
                guard sessions.contains(where: { $0.id == id }) else { return }
                drafts[id, default: ""] += (drafts[id]?.isEmpty == false ? " " : "") + text
            } else {
                draft += (draft.isEmpty ? "" : " ") + text
            }
        }
    }

    func cancelNewTaskDictation() {
        guard voiceStartedInNewTask else { return }
        cancelDictation()
    }

    func cancelDictation() {
        guard recordingTask else { return }
        core.speechVoice.cancel()
    }

    func revokeServers(excluding withdrawn: UUID?) {
        let current = (servers + computerServers).filter { $0.id != withdrawn }
        if let withdrawn, computerServerID == withdrawn { computerServerID = nil }
        selectedServers.formIntersection(servers.filter { $0.id != withdrawn }.map(\.id))
        for session in sessions where !session.servers.allSatisfy(current.contains) { session.stop() }
    }

    func stop() {
        scan?.cancel()
        history?.cancel()
        for selection in selectionTasks.values { selection.task.cancel() }
        selectionTasks.removeAll()
        // Nothing recorded afterwards: a cancelled handshake's report lands nowhere.
        probesStopped = true
        let cancelled = queue.cancelAll()
        syncProbesInFlight()
        if !cancelled.isEmpty {
            probeTransport?.close()
            probeTransport = nil
        }
        probeWorker?.cancel()
        probeWorker = nil
        activity.stop()
        indexSave?.cancel()
        for save in transcriptSaves.values { save.task.cancel() }
        transcriptSaves.removeAll()
        // Nothing was read yet, so nothing here may overwrite the file the records still live in.
        guard loaded else { return }
        store.saveNow(historyRecords())
        for session in sessions where session.record != nil {
            store.saveNow(snapshot(of: session), for: session.id)
        }
        for session in sessions { session.stop() }
    }

    // MARK: - Session lifecycle plumbing

    private func observe(_ session: AgentSession) {
        session.onChange = { [weak self, weak session] in
            guard let self, let session else { return }
            reorderSessions()
            scheduleSave(of: session)
            // Connecting counts: a session is out of the user's hands from the first handshake.
            activity.update(
                sessions.filter {
                    !$0.isLive && !liveDriven.contains($0.id) && ($0.state.isBusy || $0.isConnecting)
                },
                open: { [weak self] in self?.show($0) },
                cancel: { [weak self] in self?.cancel($0) })
        }
    }

    /// The pure order rules, applied to the live list after every lifecycle event.
    private func reorderSessions() {
        let entries = sessions.map {
            AgentSessionList.Entry(id: $0.id, state: $0.state, updatedAt: $0.record?.updatedAt)
        }
        let ordered = Dictionary(uniqueKeysWithValues: AgentSessionList.activeFirst(entries).enumerated().map {
            ($1.id, $0)
        })
        sessions.sort { ordered[$0.id] ?? 0 < ordered[$1.id] ?? 0 }
    }

    /// One debounced write per burst of events; the transcript snapshot rides the same schedule.
    private func scheduleSave(of session: AgentSession) {
        guard loaded else { return }
        indexSave?.cancel()
        indexSave = Task { [weak self] in
            try? await Task.sleep(for: Self.saveDelay)
            guard let self, !Task.isCancelled else { return }
            indexSave = nil
            writeIndex()
        }
        let id = session.id
        let token = UUID()
        transcriptSaves[id]?.task.cancel()
        transcriptSaves[id] = (token: token, task: Task { [weak self] in
            try? await Task.sleep(for: Self.saveDelay)
            guard let self, !Task.isCancelled else { return }
            // A newer schedule for this session owns the dictionary entry now.
            guard self.transcriptSaves[id]?.token == token,
                let session = self.sessions.first(where: { $0.id == id }), session.record != nil
            else { return }
            // Kept registered until the write returns, so Forget's await covers the save itself.
            try? await self.store.save(self.snapshot(of: session), for: id)
        })
    }

    private func snapshot(of session: AgentSession) -> ACPTranscriptSnapshot {
        ACPTranscriptSnapshot(
            transcript: session.transcript, plans: session.plans, usage: session.usage,
            options: session.options, savedAt: Date())
    }

    private func writeIndex() {
        guard loaded else { return }
        let records = historyRecords()
        Task { [weak self] in await self?.save(records) }
    }

    private func save(_ records: [AgentSessionRecord]) async {
        do {
            try await store.save(records)
        } catch {
            historyError = error.localizedDescription
        }
    }

    func loadHistory() {
        guard !loaded, history == nil else { return }
        history = Task { [weak self, store] in
            do {
                let snapshot = try await store.load()
                guard let self, !Task.isCancelled else { return }
                // Read after the await: a store edit mid-load must not plan on a stale set.
                let adapters = core.agentSettings.configuration.all + [Self.liveHarness]
                let plan = AgentSessionRecord.restorePlan(
                    records: snapshot.records, adapterIDs: Set(adapters.map(\.id)))
                retainedRecords = plan.retained
                retainedTranscripts = snapshot.transcripts.filter { id, _ in
                    plan.retained.contains { $0.id == id }
                }
                for item in plan.restorable where !sessions.contains(where: { $0.id == item.id }) {
                    guard let harness = adapters.first(where: { $0.id == item.harness }) else { continue }
                    let session = AgentSession(id: item.id, harness: harness, folder: item.folder,
                                               record: item, restored: snapshot.transcripts[item.id])
                    observe(session)
                    sessions.append(session)
                }
                reorderSessions()
                loaded = true
                for session in sessions where session.isLive { scheduleSave(of: session) }
            } catch {
                self?.historyError = error.localizedDescription
            }
            self?.history = nil
        }
    }

    /// Retained records ride every write, so a removed adapter's sessions survive until it returns.
    private func historyRecords() -> [AgentSessionRecord] {
        sessions.compactMap(\.record) + retainedRecords
    }
}
