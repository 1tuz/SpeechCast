import AppKit
import Observation

/// Owns the Agents window: the session list, the new-task state and every action on a session.
@MainActor
@Observable
final class AgentCoordinator {
    private unowned let core: AppCore
    private let window: AppWindowController
    private let store = AgentSessionStore()
    private let activity = AgentActivityPanel()

    /// Active first, then by recency; the sidebar and the widgets read it in this order.
    private(set) var sessions: [AgentSession] = []
    var selection: UUID?
    private(set) var installations: [AgentInstallation] = []
    private(set) var scanning = false
    private(set) var harnessReports: [String: AgentHarnessReport] = [:]
    private(set) var probesInFlight: Set<String> = []
    private(set) var historyError: String?

    var drafts: [UUID: String] = [:]

    // MARK: New-task state

    var selectedHarnessID: String? {
        didSet { failedPicks.removeAll() }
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
    var draft = ""
    private(set) var voiceUnavailable = false
    var recordingTask: Bool { core.speechVoice.recordingTask }

    var computerServerID: UUID? {
        get { computerServers.first { $0.name == core.settings.agentComputerUse }?.id }
        set { core.settings.agentComputerUse = computerServers.first { $0.id == newValue }?.name ?? "" }
    }

    @ObservationIgnored private var scan: Task<Void, Never>?
    @ObservationIgnored private var history: Task<Void, Never>?
    @ObservationIgnored private var loaded = false
    @ObservationIgnored private var reportsLoaded = false
    @ObservationIgnored private var pendingScan = false
    @ObservationIgnored private var retainedRecords: [AgentSessionRecord] = []
    @ObservationIgnored private var retainedTranscripts: [UUID: ACPTranscriptSnapshot] = [:]
    @ObservationIgnored private var indexSave: Task<Void, Never>?
    @ObservationIgnored private var transcriptSaves: [UUID: Task<Void, Never>] = [:]
    /// Harnesses whose handshake failed since this pick, so the failure is never retried on its own.
    @ObservationIgnored private var failedPicks: Set<String> = []
    /// The one handshake in flight; later requests queue behind it instead of racing it.
    @ObservationIgnored private var probeRun: (token: UUID, task: Task<AgentHarnessReport, Never>)?
    @ObservationIgnored private var gitCheck: (path: String, isRepository: Bool)?
    @ObservationIgnored private var detected: [AgentMCPServer] = []
    @ObservationIgnored private static let saveDelay = Duration.milliseconds(500)

    init(core: AppCore) {
        self.core = core
        window = AppWindowController(
            title: String(localized: "SpeechCast Agents"), contentSize: Theme.Size.aiChatWindow,
            minimumSize: Theme.Size.aiChatWindowMinimum, resizable: true,
            autosaveName: "SpeechCastAgents", activation: core.activationPolicy)
        observeHarnesses()
    }

    // MARK: - Derived

    var selected: AgentSession? { sessions.first { $0.id == selection } }
    var activeSessions: [AgentSession] { sessions.filter { $0.state != .idle } }
    var usageEntries: [PlanUsage.Provider: PlanUsageEntry] { core.planUsage.entries }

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
        configured.filter { matchingBackend($0.command) == nil }
    }

    var computerServers: [AgentMCPServer] {
        guard core.mcpCoordinator.isActive else { return [] }
        let reserved = Set(core.mcpSettings.servers.compactMap { server -> String? in
            guard case .stdio(let command, _, _) = server.transport else { return nil }
            return matchingBackend(command)?.id
        })
        let trusted = configured.filter { matchingBackend($0.command) != nil }
        return trusted + detected.filter { candidate in
            guard let backend = matchingBackend(candidate.command) else { return false }
            return !reserved.contains(backend.id) && !core.mcpCoordinator.slugs.contains(candidate.name)
        }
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
            hasSessionID: session.record?.sessionID != nil,
            isConnected: session.isConnected, isRunning: session.isRunning,
            enabled: enabled, installed: enabledExecutable(session.harness) != nil)
    }

    /// Why a stored, stopped session cannot reconnect; nil when it can or has nothing to resume.
    func resumeBlocker(for session: AgentSession) -> LocalizedStringResource? {
        guard session.record?.sessionID != nil, !session.isConnected, !session.isRunning,
            !canResume(session)
        else { return nil }
        let enabled = core.agentSettings.configuration.resolved().contains { $0.id == session.harness.id }
        return enabled ? "Adapter not installed" : "Adapter off"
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

    func showSettings() {
        core.settingsCoordinator.showSettings(tab: .agents)
    }

    /// Discovery locates executables and launches nothing, so it covers disabled adapters too;
    /// only a new task's choices are filtered to the enabled ones.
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

    /// A picker lists installed enabled adapters, so a lost one clears the pick; never a substitute.
    private func refreshNewTaskSelection() {
        guard let id = selectedHarnessID else { return }
        let usable = enabledInstallations.contains { $0.harness.id == id && $0.executable != nil }
        if !usable { selectedHarnessID = nil }
    }

    /// Re-resolves on a store edit, so an adapter added in Settings is scannable before its window opens.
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

    /// A removed adapter's records wait in `retainedRecords`; re-adding it relinks them without a relaunch.
    private func relinkRetainedRecords() {
        guard loaded, !retainedRecords.isEmpty else { return }
        let adapters = core.agentSettings.configuration.all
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

    /// One handshake for the new-task screen: a day-fresh report skips, a stale one re-asks on the
    /// next open, and a failure this pick is never retried on its own.
    func preflight() async {
        guard ProcessRole.current == .main, let harness = selectedHarness,
            let executable = enabledExecutable(harness)
        else { return }
        loadReportsIfNeeded()
        let id = harness.id
        let decision = AgentPreflightPolicy.decision(
            isFresh: AgentHarnessReport.isFresh(
                harnessReports[id], for: id, executable: executable.path, now: Date()),
            failedThisPick: failedPicks.contains(id),
            isProbing: probesInFlight.contains(id) || probeRun != nil)
        guard decision == .probe else { return }
        await probe(id)
    }

    /// One bounded handshake for the Settings pane; the executable and a scratch folder stay ours.
    func probe(_ harnessID: String) async {
        guard ProcessRole.current == .main else { return }
        // Whoever asked first runs alone; a second request queues instead of racing the first.
        if let run = probeRun { _ = await run.task.value }
        guard !probesInFlight.contains(harnessID) else { return }
        probesInFlight.insert(harnessID)
        defer { probesInFlight.remove(harnessID) }
        if !installations.contains(where: { $0.harness.id == harnessID }) { rescan() }
        while let scan = scan { await scan.value }
        guard !Task.isCancelled,
            let harness = core.agentSettings.configuration.all.first(where: { $0.id == harnessID })
        else { return }
        guard let executable = installations.first(where: { $0.harness.id == harnessID })?.executable else {
            record(Self.report(harnessID: harnessID, failure: String(localized: "Not installed")), for: harnessID)
            return
        }
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("agent-probe-\(UUID().uuidString)", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        } catch {
            record(Self.report(harnessID: harnessID, failure: error.localizedDescription), for: harnessID)
            return
        }
        defer { try? FileManager.default.removeItem(at: folder) }
        let token = UUID()
        let run: Task<AgentHarnessReport, Never> = Task { [harness] in
            await AgentHarnessProbe.inspect(
                harnessID: harnessID, executable: executable, arguments: harness.arguments, folder: folder)
        }
        probeRun = (token: token, task: run)
        // An abandoned pick cancels the handshake, which closes the harness process with it.
        await withTaskCancellationHandler {
            let report = await run.value
            // A cancelled handshake produced a report of its own demise; it is never recorded.
            guard !Task.isCancelled else { return }
            record(report, for: harnessID)
        } onCancel: {
            run.cancel()
        }
        if probeRun?.token == token { probeRun = nil }
    }

    /// One landing place for handshake outcomes: the cache, the disk and the retry rule agree.
    private func record(_ report: AgentHarnessReport, for harnessID: String) {
        harnessReports[harnessID] = report
        if report.failure != nil {
            failedPicks.insert(harnessID)
        } else {
            failedPicks.remove(harnessID)
        }
        saveReports()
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
            folder = panel.url
            gitCheck = nil
        }
    }

    func start(_ prompt: String) async {
        guard ProcessRole.current == .main, selection == nil, !recordingTask,
            let harness = selectedHarness, let executable = enabledExecutable(harness),
            !worktree || isGitRepository
        else { return }
        let folder = effectiveFolder
        var granted = servers.filter { selectedServers.contains($0.id) }
        var computerUse: AgentMCPServer?
        if let computerServerID {
            guard let server = computerServers.first(where: { $0.id == computerServerID }) else { return }
            let command = ([server.command] + server.arguments).joined(separator: " ")
            guard await core.confirm(
                title: String(localized: "This session can see and control your Mac."),
                message: [harness.title, folder.path, command].joined(separator: "\n"),
                symbol: "desktopcomputer", confirmTitle: String(localized: "Allow once"),
                tone: .neutral, confirmRole: .standard)
            else { return }
            // Everything the user could have touched while the dialog was up is asked for again.
            guard !Task.isCancelled, selectedHarness == harness, effectiveFolder == folder,
                selection == nil, enabledExecutable(harness) == executable,
                computerServerID == self.computerServerID, computerServers.contains(server),
                granted == servers.filter({ selectedServers.contains($0.id) }), !recordingTask,
                draft.trimmingCharacters(in: .whitespacesAndNewlines) == prompt
            else { return }
            computerUse = server
            granted.append(server)
        }
        let session = AgentSession(harness: harness, folder: folder)
        observe(session)
        sessions.insert(session, at: 0)
        selection = session.id
        await session.start(executable: executable, servers: granted, computerUse: computerUse,
                            worktree: worktree, prompt: prompt, model: chosenModel, mode: chosenMode)
        draft = ""
        selectedServers.removeAll()
        worktree = false
        chosenModel = nil
        chosenMode = nil
    }

    func resume(_ session: AgentSession, servers granted: [AgentMCPServer] = [],
                computerUse: AgentMCPServer? = nil) async {
        guard ProcessRole.current == .main, session.record?.sessionID != nil,
            let executable = enabledExecutable(session.harness)
        else { return }
        if let computerUse {
            let command = ([computerUse.command] + computerUse.arguments).joined(separator: " ")
            guard await core.confirm(
                title: String(localized: "This session can see and control your Mac."),
                message: [session.harness.title, session.folder.path, command].joined(separator: "\n"),
                symbol: "desktopcomputer", confirmTitle: String(localized: "Allow once"),
                tone: .neutral, confirmRole: .standard),
                !Task.isCancelled, enabledExecutable(session.harness) == executable
            else { return }
        }
        await session.start(executable: executable, servers: granted + (computerUse.map { [$0] } ?? []),
                            computerUse: computerUse, worktree: false, prompt: nil, model: nil, mode: nil)
    }

    func cancel(_ session: AgentSession) {
        session.cancel()
    }

    func stop(_ session: AgentSession) {
        session.stop()
    }

    func close(_ session: AgentSession) async {
        await session.close()
    }

    func rename(_ session: AgentSession, to title: String) async {
        await session.rename(title)
    }

    /// Forget wins over a scheduled or in-flight transcript write, so no orphan file returns.
    func forget(_ session: AgentSession) async {
        session.stop()
        sessions.removeAll { $0.id == session.id }
        drafts.removeValue(forKey: session.id)
        if selection == session.id { selection = nil }
        let id = session.id
        transcriptSaves[id]?.cancel()
        await transcriptSaves[id]?.value
        transcriptSaves[id] = nil
        try? await store.removeTranscript(for: id)
        writeIndex()
    }

    func removeWorktree(_ session: AgentSession) {
        guard !session.isBusy, !session.isConnected, !session.removingWorktree else { return }
        session.removingWorktree = true
        Task {
            defer { session.removingWorktree = false }
            guard await core.confirm(
                title: String(localized: "Remove worktree?"),
                message: String(
                    localized: "Git will remove this worktree only if it has no changes, ignored files, or new commits."),
                symbol: "folder.badge.minus", confirmTitle: String(localized: "Remove Worktree")) else { return }
            guard !session.isBusy, !session.isConnected, sessions.contains(where: { $0 === session }) else { return }
            do {
                try await AgentWorkspace.remove(folder: session.folder, id: session.id)
                await forget(session)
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
        voiceUnavailable = !core.speechVoice.toggleTaskDraft { [weak self] text in
            guard let self else { return }
            if let id = selection {
                drafts[id, default: ""] += (drafts[id]?.isEmpty == false ? " " : "") + text
            } else {
                draft += (draft.isEmpty ? "" : " ") + text
            }
        }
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
        indexSave?.cancel()
        for task in transcriptSaves.values { task.cancel() }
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
            activity.update(sessions.filter { $0.isBusy }) { [weak self] in self?.show($0) }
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
        transcriptSaves[id]?.cancel()
        transcriptSaves[id] = Task { [weak self] in
            try? await Task.sleep(for: Self.saveDelay)
            guard let self, !Task.isCancelled else { return }
            transcriptSaves[id] = nil
            guard let session = sessions.first(where: { $0.id == id }), session.record != nil else { return }
            try? await store.save(snapshot(of: session), for: id)
        }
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
                // Read after the await: a store edit during the load must not plan against a stale set.
                let adapters = core.agentSettings.configuration.all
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
