import AppKit
import Observation

@MainActor
@Observable
final class AgentCoordinator {
    private unowned let core: AppCore
    private let window: AppWindowController
    private(set) var sessions: [AgentSession] = []
    private(set) var installations: [AgentInstallation] = []
    private(set) var scanning = false
    private(set) var historyError: String?
    var selection: UUID?
    var harness: AgentHarness?
    var folder: URL?
    var worktree = false
    var selectedServers: Set<UUID> = []
    @ObservationIgnored private var scan: Task<Void, Never>?
    @ObservationIgnored private var history: Task<Void, Never>?
    @ObservationIgnored private var loaded = false
    private let persistence = DispatchQueue(label: "speechcast.agent-bookmarks", qos: .utility)

    init(core: AppCore) {
        self.core = core
        window = AppWindowController(
            title: String(localized: "SpeechCast Agents"), contentSize: Theme.Size.aiChatWindow,
            minimumSize: Theme.Size.aiChatWindowMinimum, resizable: true,
            autosaveName: "SpeechCastAgents", activation: core.activationPolicy)
    }

    var selected: AgentSession? { sessions.first { $0.id == selection } }
    var usageEntries: [PlanUsage.Provider: PlanUsageEntry] { core.planUsage.entries }

    // Only explicitly trusted local servers without credentials can leave the chat permission flow.
    var servers: [AgentSession.Server] {
        core.mcpCoordinator.servers.compactMap { server in
            guard server.trust == .always, server.isEnabled,
                  case .stdio(let command, let arguments, let keys) = server.transport, keys.isEmpty
            else { return nil }
            return .init(id: server.id, name: server.slug, command: command, arguments: arguments)
        }
    }

    func revokeServers(excluding withdrawn: UUID?) {
        guard !selectedServers.isEmpty || sessions.contains(where: { !$0.servers.isEmpty }) else { return }
        let current = servers.filter { $0.id != withdrawn }
        selectedServers.formIntersection(current.map(\.id))
        for session in sessions where !session.servers.allSatisfy(current.contains) { session.stop() }
    }

    func show(_ session: AgentSession? = nil) {
        guard ProcessRole.current == .main else { return }
        if core.paletteCoordinator.isVisible { core.paletteCoordinator.hidePalette(restoreFocus: false) }
        if let session { selection = session.id }
        loadHistory()
        rescan()
        window.show { AgentWindowView().environment(self) }
    }

    func rescan() {
        guard !scanning else { return }
        scanning = true
        scan = Task { [weak self] in
            let results = await AgentDiscovery.scan()
            guard let self, !Task.isCancelled else { return }
            installations = results
            if executable(harness) == nil { harness = results.first { $0.executable != nil }?.harness }
            scanning = false
            scan = nil
        }
    }

    func executable(_ harness: AgentHarness?) -> URL? {
        installations.first { $0.harness == harness }?.executable
    }

    func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.directoryURL = folder
        if panel.runModal() == .OK { folder = panel.url }
    }

    func run(_ prompt: String) {
        guard ProcessRole.current == .main, let harness, let executable = executable(harness), let folder else { return }
        let session = AgentSession(harness: harness, folder: folder)
        session.onBookmark = { [weak self] in self?.saveHistory() }
        sessions.insert(session, at: 0)
        selection = session.id
        session.start(executable: executable, servers: servers.filter { selectedServers.contains($0.id) },
                      worktree: worktree, prompt: prompt)
        selectedServers.removeAll()
        worktree = false
    }

    func resume(_ session: AgentSession) {
        guard ProcessRole.current == .main, session.bookmark != nil,
              let executable = executable(session.harness) else { return }
        session.start(executable: executable, servers: [], worktree: false)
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
        saveHistory()
    }

    func stop() {
        scan?.cancel()
        history?.cancel()
        for session in sessions { session.stop() }
    }

    private var file: URL { AppPaths.applicationSupport().appending(path: "agent-sessions.json") }

    func loadHistory() {
        guard !loaded, history == nil else { return }
        let url = file
        history = Task { [weak self] in
            do {
                let saved = try await Self.bookmarks(at: url)
                guard let self, !Task.isCancelled else { return }
                for item in saved where item.folder.isFileURL && !sessions.contains(where: { $0.id == item.id }) {
                    sessions.append(AgentSession(id: item.id, harness: item.harness, folder: item.folder, bookmark: item))
                }
                loaded = true
                if sessions.count > saved.count { saveHistory() }
            } catch {
                self?.historyError = error.localizedDescription
            }
            self?.history = nil
        }
    }

    @concurrent private static func bookmarks(at url: URL) async throws -> [AgentSession.Bookmark] {
        guard FileManager.default.fileExists(atPath: url.path) else { return [] }
        return try JSONDecoder().decode([AgentSession.Bookmark].self, from: Data(contentsOf: url))
    }

    private func saveHistory() {
        guard loaded else { return }
        let saved = Array(sessions.compactMap(\.bookmark).prefix(100))
        let url = file
        persistence.async { [weak self] in
            do {
                try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                try JSONEncoder().encode(saved).write(to: url, options: .atomic)
            } catch {
                let message = error.localizedDescription
                Task { @MainActor in self?.historyError = message }
            }
        }
    }
}
