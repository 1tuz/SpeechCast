import AppKit
import Observation

@MainActor
@Observable
final class AgentCoordinator {
    private unowned let core: AppCore
    private let window: AppWindowController
    private let store = AgentSessionStore()
    private(set) var sessions: [AgentSession] = []
    private(set) var installations: [AgentInstallation] = []
    private(set) var scanning = false
    private(set) var harnessReports: [String: AgentHarnessReport] = [:]
    private(set) var probesInFlight: Set<String> = []
    private(set) var historyError: String?
    var selection: UUID?
    var harness: AgentHarness?
    var folder: URL?
    var worktree = false
    var selectedServers: Set<UUID> = []
    var draft = ""
    private(set) var confirming = false
    var computerServerID: UUID? {
        get { computerServers.first { $0.name == core.settings.agentComputerUse }?.id }
        set { core.settings.agentComputerUse = computerServers.first { $0.id == newValue }?.name ?? "" }
    }
    private var detected: [AgentMCPServer] = []
    private let activity = AgentActivityPanel()
    private(set) var voiceUnavailable = false
    var recordingTask: Bool { core.speechVoice.recordingTask }
    var mcpEnabled: Bool { core.mcpCoordinator.isActive }

    @ObservationIgnored private var scan: Task<Void, Never>?
    @ObservationIgnored private var history: Task<Void, Never>?
    @ObservationIgnored private var loaded = false
    @ObservationIgnored private var pendingScan = false
    @ObservationIgnored private var retainedRecords: [AgentSessionRecord] = []
    @ObservationIgnored private var retainedTranscripts: [UUID: ACPTranscriptSnapshot] = [:]

    init(core: AppCore) {
        self.core = core
        window = AppWindowController(
            title: String(localized: "SpeechCast Agents"), contentSize: Theme.Size.aiChatWindow,
            minimumSize: Theme.Size.aiChatWindowMinimum, resizable: true,
            autosaveName: "SpeechCastAgents", activation: core.activationPolicy)
        observeHarnesses()
    }

    var selected: AgentSession? { sessions.first { $0.id == selection } }
    var usageEntries: [PlanUsage.Provider: PlanUsageEntry] { core.planUsage.entries }

    func toggleVoiceTask() {
        guard ProcessRole.current == .main else { return }
        selection = nil
        if !window.focus() { show() }
        voiceUnavailable = !core.speechVoice.toggleTaskDraft { [weak self] text in
            guard let self else { return }
            draft += (draft.isEmpty ? "" : " ") + text
        }
    }

    func closeSetup() {
        if recordingTask { core.speechVoice.cancel() }
    }

    func showSettings() {
        core.settingsCoordinator.showSettings(tab: .agents)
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
        guard mcpEnabled else { return [] }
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

    func revokeServers(excluding withdrawn: UUID?) {
        let current = (servers + computerServers).filter { $0.id != withdrawn }
        if let withdrawn, computerServerID == withdrawn { computerServerID = nil }
        selectedServers.formIntersection(servers.filter { $0.id != withdrawn }.map(\.id))
        for session in sessions where !session.servers.allSatisfy(current.contains) { session.stop() }
    }

    func show(_ session: AgentSession? = nil) {
        guard ProcessRole.current == .main else { return }
        if core.paletteCoordinator.isVisible { core.paletteCoordinator.hidePalette(restoreFocus: false) }
        if let session { selection = session.id }
        loadHistory()
        rescan()
        window.show { AgentWindowView().environment(self).environment(core.hotKeys) }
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
                refreshSelection()
                relinkRetainedRecords()
            }
        }
    }

    /// Discovery locates executables and launches nothing, so it covers disabled adapters too;
    /// only a new task's choices are filtered to the enabled ones.
    var enabledInstallations: [AgentInstallation] {
        let enabled = Set(core.agentSettings.configuration.resolved().map(\.id))
        return installations.filter { enabled.contains($0.harness.id) }
    }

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
                revokeServers(excluding: nil)
                installations = results
                if enabledExecutable(harness) == nil {
                    harness = enabledInstallations.first { $0.executable != nil }?.harness
                }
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
    }

    /// One bounded handshake for the Settings pane; the executable and a scratch folder stay ours.
    func probe(_ harnessID: String) async {
        guard ProcessRole.current == .main, !probesInFlight.contains(harnessID) else { return }
        probesInFlight.insert(harnessID)
        defer { probesInFlight.remove(harnessID) }
        if !installations.contains(where: { $0.harness.id == harnessID }) { rescan() }
        while let scan = scan { await scan.value }
        guard !Task.isCancelled,
            let harness = core.agentSettings.configuration.all.first(where: { $0.id == harnessID })
        else { return }
        guard let executable = installations.first(where: { $0.harness.id == harnessID })?.executable else {
            harnessReports[harnessID] = Self.report(harnessID: harnessID, failure: String(localized: "Not installed"))
            return
        }
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("agent-probe-\(UUID().uuidString)", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        } catch {
            harnessReports[harnessID] = Self.report(harnessID: harnessID, failure: error.localizedDescription)
            return
        }
        defer { try? FileManager.default.removeItem(at: folder) }
        let report = await AgentHarnessProbe.inspect(
            harnessID: harnessID, executable: executable, arguments: harness.arguments, folder: folder)
        guard !Task.isCancelled else { return }
        harnessReports[harnessID] = report
    }

    private static func report(harnessID: String, failure: String) -> AgentHarnessReport {
        AgentHarnessReport(
            harnessID: harnessID, executable: "", checkedAt: Date(), agent: nil, capabilities: nil,
            auth: nil, options: nil, failure: failure)
    }

    func executable(_ harness: AgentHarness?) -> URL? {
        installations.first { $0.harness == harness }?.executable
    }

    /// The one "enabled and installed" fact: nothing starts or resumes a disabled adapter.
    func enabledExecutable(_ harness: AgentHarness?) -> URL? {
        enabledInstallations.first { $0.harness == harness }?.executable
    }

    /// A disabled or uninstalled selection must never leave a live composer pointed at nothing.
    private func refreshSelection() {
        guard let harness, enabledExecutable(harness) == nil else { return }
        self.harness = enabledInstallations.first { $0.executable != nil }?.harness
    }

    func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.directoryURL = folder
        if panel.runModal() == .OK { folder = panel.url }
    }

    func run(_ prompt: String) async {
        guard ProcessRole.current == .main, !confirming, selection == nil, !recordingTask,
              let harness, let executable = enabledExecutable(harness), let folder else { return }
        var granted = servers.filter { selectedServers.contains($0.id) }
        var computerUse: AgentMCPServer?
        if let computerServerID {
            guard let server = computerServers.first(where: { $0.id == computerServerID }) else { return }
            confirming = true
            defer { confirming = false }
            let command = ([server.command] + server.arguments).joined(separator: " ")
            guard await core.confirm(
                title: String(localized: "This session can see and control your Mac."),
                message: [harness.title, folder.path, command].joined(separator: "\n"),
                symbol: "desktopcomputer", confirmTitle: String(localized: "Allow once"),
                tone: .neutral, confirmRole: .standard),
                !Task.isCancelled, self.harness == harness, self.folder == folder, selection == nil,
                self.enabledExecutable(harness) == executable, self.computerServerID == computerServerID,
                computerServers.contains(server), granted == servers.filter({ selectedServers.contains($0.id) }),
                !recordingTask, draft.trimmingCharacters(in: .whitespacesAndNewlines) == prompt else { return }
            computerUse = server
            granted.append(server)
        }
        let session = AgentSession(harness: harness, folder: folder)
        observe(session)
        sessions.insert(session, at: 0)
        selection = session.id
        await session.start(executable: executable, servers: granted, computerUse: computerUse,
                            worktree: worktree, prompt: prompt, model: nil, mode: nil)
        draft = ""
        selectedServers.removeAll()
        worktree = false
    }

    func resume(_ session: AgentSession) {
        guard ProcessRole.current == .main, session.record?.sessionID != nil,
              let executable = enabledExecutable(session.harness) else { return }
        Task {
            await session.start(executable: executable, servers: [], computerUse: nil,
                                worktree: false, prompt: nil, model: nil, mode: nil)
        }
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
                forget(session)
            } catch {
                historyError = error.localizedDescription
            }
        }
    }

    func forget(_ session: AgentSession) {
        session.stop()
        sessions.removeAll { $0.id == session.id }
        if selection == session.id { selection = nil }
        let id = session.id
        Task { [store] in try? await store.removeTranscript(for: id) }
        saveHistory()
    }

    func stop() {
        scan?.cancel()
        history?.cancel()
        for session in sessions { session.stop() }
        // Nothing was read yet, so nothing here may overwrite the file the records still live in.
        guard loaded else { return }
        store.saveNow(historyRecords())
    }

    private func observe(_ session: AgentSession) {
        session.onChange = { [weak self, weak session] in
            guard let self, let session else { return }
            saveHistory()
            if session.record != nil {
                let snapshot = ACPTranscriptSnapshot(transcript: session.transcript, plans: session.plans,
                                                     usage: session.usage, options: session.options,
                                                     savedAt: Date())
                let id = session.id
                Task { [store] in try? await store.save(snapshot, for: id) }
            }
            activity.update(sessions.filter { $0.computerUseServer != nil && $0.isBusy }) { [weak self] in self?.show($0) }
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

    private func saveHistory() {
        guard loaded else { return }
        let records = historyRecords()
        Task { [weak self] in
            do { try await self?.store.save(records) }
            catch { self?.historyError = error.localizedDescription }
        }
    }
}
