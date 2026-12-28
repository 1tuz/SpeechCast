import AppKit
import Carbon.HIToolbox
import Foundation
import Observation

struct WidgetCache: Codable, Equatable, Sendable {
    var cpu: Double = 0
    var cpuHistory: [Double] = []
    var memoryHistory: [Double]?
    var memoryUsed: Double = 0
    var memoryTotal: Double = 0
    var volumes: [VolumeSnapshot] = []
    var weather: WeatherSnapshot?
    var git: [GitRepoSnapshot] = []
    var gitBySlot: [String: [GitRepoSnapshot]]?
    var weatherBySlot: [String: WeatherSnapshot]?
    var nowPlaying: NowPlayingSnapshot?
    var documents: [String: JSONWidgetDocument] = [:]
    var documentErrors: [String: String] = [:]
}

/// Owns the strip's saved layout and the cached samples the cards draw before a refresh lands.
@MainActor
@Observable
final class WidgetCoordinator {
    private(set) var board: WidgetBoard
    var sourceApplication: String?

    var displayedSlots: [WidgetSlot] {
        let hidden = board.profile(for: sourceApplication)?.hidden ?? []
        return board.slots.filter { !hidden.contains($0.id) }
    }

    func editLayout(_ change: (inout WidgetBoard) -> Void) {
        guard let lock = beginBoardUpdate() else { return }
        defer { WidgetBoardFileLock.release(lock) }
        let previous = board
        change(&board)
        if previous != board { commitBoard(revertingTo: previous) }
    }

    func selectProfile(at number: Int) {
        let profiles = board.profiles ?? []
        guard (0...profiles.count).contains(number) else { return }
        sourceApplication = nil
        temporaryExpandedID = nil
        let id = number == 0 ? nil : profiles[number - 1].id
        editLayout { $0.selectedProfile = id }
    }

    private(set) var cache: WidgetCache
    private(set) var swap: Double?
    private(set) var battery: Double?
    private(set) var networkDown: Double?
    private(set) var networkUp: Double?
    private(set) var networkHistory: [Double] = []
    private(set) var isLive = false
    private(set) var visible: Set<String> = []
    var expandedIDs: Set<String> {
        board.savedExpandedIDs ?? temporaryExpandedID.map { [$0] } ?? []
    }

    func toggleExpansion(_ id: String) {
        if board.savedExpandedIDs != nil {
            editLayout { $0.toggleSavedExpansion(id) }
            if !expandedIDs.contains(id) { closeKubernetesLogs(id) }
        } else {
            temporaryExpandedID = temporaryExpandedID == id ? nil : id
        }
    }

    var temporaryExpandedID: String? {
        didSet {
            if oldValue != temporaryExpandedID, let oldValue { closeKubernetesLogs(oldValue) }
        }
    }
    private(set) var endpoints: [String: EndpointSnapshot] = [:]
    private(set) var ci: [String: WidgetCISnapshot] = [:]
    private(set) var ciCredentialErrors: [String: String] = [:]
    private(set) var kubernetes: [String: KubernetesWidgetSnapshot] = [:]
    private(set) var docker: [String: DockerWidgetSnapshot] = [:]
    private(set) var localPorts: [LocalPortEntry]?
    private(set) var localPortsUnavailable = false
    private(set) var cleanerCandidates: [ProjectCleanerCandidate] = []
    private(set) var cleanerSelection: Set<String> = []
    private(set) var cleanerScanning = false
    private(set) var cleanerHasScanned = false
    private(set) var cleanerTrashing = false
    private(set) var cleanerConfirming = false
    private(set) var sshHosts: [String] = []
    private(set) var browserTabs: [BrowserTab]?
    private(set) var browserTabFailures = 0
    private(set) var browserTabActivationFailed = false
    private(set) var browserTabsLoading = false
    private(set) var browserFavicons: [String: Data] = [:]
    private(set) var translationLanguages: [String] = []
    private(set) var translations: [String: String] = [:]
    private(set) var translationErrors: [String: String] = [:]
    private(set) var translating: Set<String> = []
    private(set) var kubernetesContexts: [String: KubernetesChoiceSnapshot] = [:]
    private(set) var kubernetesNamespaces: [String: KubernetesChoiceSnapshot] = [:]
    private(set) var kubernetesLogs: [String: KubernetesLogSnapshot] = [:]
    private(set) var kubernetesLogLoading: Set<String> = []
    private(set) var stripOffset: CGFloat = 0
    private(set) var stripViewport: CGFloat = 1
    private(set) var stripContent: CGFloat = 1

    @ObservationIgnored private var nowPlayingGeneration = 0
    @ObservationIgnored private var nowPlayingControl: Task<Void, Never>?
    @ObservationIgnored private var previousTicks: CPUTicks?
    @ObservationIgnored private var previousNetwork: NetworkCounters?
    @ObservationIgnored private var poll: Task<Void, Never>?
    @ObservationIgnored private var ticking = false
    @ObservationIgnored private var dockerTasks: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private var dockerAttempts: [String: Date] = [:]
    @ObservationIgnored private var kubernetesChoiceTasks: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private var kubernetesLogTasks: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private var kubernetesTasks: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private var kubernetesAttempts: [String: Date] = [:]
    @ObservationIgnored private var ciTasks: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private var ciAttempts: [String: Date] = [:]
    @ObservationIgnored private var ciGenerations: [String: UUID] = [:]
    @ObservationIgnored private var endpointTasks: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private var endpointAttempts: [String: Date] = [:]
    @ObservationIgnored private var removalConfirmations: Set<String> = []
    @ObservationIgnored private var weatherTasks: [String: Task<Void, Never>] = [:]
    private(set) var weatherFailures: [String: Date] = [:]
    @ObservationIgnored private var gitTasks: [String: Task<[GitRepoSnapshot], Never>] = [:]
    @ObservationIgnored private var portsTask: Task<Void, Never>?
    @ObservationIgnored private var lastPorts = Date.distantPast
    @ObservationIgnored private var cleanerTask: Task<Void, Never>?
    @ObservationIgnored private var sshTask: Task<Void, Never>?
    @ObservationIgnored private var browserTabsTask: Task<Void, Never>?
    @ObservationIgnored private var browserFaviconTask: Task<Void, Never>?
    @ObservationIgnored private var browserActivationTask: Task<Void, Never>?
    @ObservationIgnored private var browserTabsGeneration = UUID()
    @ObservationIgnored private var sshLoaded = false
    @ObservationIgnored private var languageTask: Task<Void, Never>?
    @ObservationIgnored private var translationLanguagesLoaded = false
    @ObservationIgnored private var translationTasks: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private var lastGit = Date.distantPast
    @ObservationIgnored private var lastStorage = Date.distantPast
    @ObservationIgnored private var documentsWatcher: DispatchSourceFileSystemObject?
    @ObservationIgnored private var documentReloadTask: Task<Void, Never>?
    @ObservationIgnored private var documentGeneration = 0
    @ObservationIgnored private let boardURL: URL
    @ObservationIgnored private let boardNotification: Notification.Name
    @ObservationIgnored private var boardObserver: NSObjectProtocol?
    @ObservationIgnored private let cacheURL: URL
    @ObservationIgnored private let widgetsDirectory: URL

    init() {
        let support = AppPaths.applicationSupport()
        boardURL = support.appendingPathComponent("widgets-board.json")
        boardNotification = Notification.Name("\(Bundle.main.bundleIdentifier ?? "com.tinycast.app").widgets.board.changed")
        cacheURL = support.appendingPathComponent("widgets-cache.json")
        widgetsDirectory = support.appendingPathComponent("widgets", isDirectory: true)
        board = Self.read(WidgetBoard.self, from: boardURL) ?? .standard
        cache = Self.read(WidgetCache.self, from: cacheURL) ?? WidgetCache()
        boardObserver = DistributedNotificationCenter.default().addObserver(
            forName: boardNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.reloadBoard() }
        }
    }

    func setLive(_ live: Bool) {
        guard live != isLive else { return }
        isLive = live
        poll?.cancel()
        if !live {
            cancelNowPlaying()
            previousTicks = nil
            previousNetwork = nil
            networkDown = nil
            networkUp = nil
            networkHistory.removeAll()
            languageTask?.cancel()
            languageTask = nil
            translationTasks.values.forEach { $0.cancel() }
            translationTasks.removeAll()
            translating.removeAll()
            clearBrowserTabs()
            sshTask?.cancel()
            sshTask = nil
            sshLoaded = false
            cleanerTask?.cancel()
            cleanerTask = nil
            cleanerScanning = false
            portsTask?.cancel()
            portsTask = nil
            lastPorts = .distantPast
            temporaryExpandedID = nil
            for id in dockerTasks.keys { dockerAttempts.removeValue(forKey: id) }
            dockerTasks.values.forEach { $0.cancel() }
            dockerTasks.removeAll()
            kubernetesChoiceTasks.values.forEach { $0.cancel() }
            kubernetesChoiceTasks.removeAll()
            kubernetesLogTasks.values.forEach { $0.cancel() }
            kubernetesLogTasks.removeAll()
            kubernetesLogs.removeAll()
            kubernetesLogLoading.removeAll()
            for id in kubernetesTasks.keys { kubernetesAttempts.removeValue(forKey: id) }
            kubernetesTasks.values.forEach { $0.cancel() }
            kubernetesTasks.removeAll()
            for id in ciTasks.keys { ciAttempts.removeValue(forKey: id) }
            ciTasks.values.forEach { $0.cancel() }
            ciTasks.removeAll()
            ciGenerations.removeAll()
            for id in endpointTasks.keys { endpointAttempts.removeValue(forKey: id) }
            endpointTasks.values.forEach { $0.cancel() }
            endpointTasks.removeAll()
            weatherTasks.values.forEach { $0.cancel() }
            weatherTasks.removeAll()
            gitTasks.values.forEach { $0.cancel() }
            gitTasks.removeAll()
            documentsWatcher?.cancel()
            documentsWatcher = nil
            documentReloadTask?.cancel()
            documentReloadTask = nil
            documentGeneration += 1
            persistCache()
            return
        }
        watchDocuments()
        reloadDocuments()
        poll = Task { [weak self] in
            while !Task.isCancelled {
                await self?.tick()
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    func cardDidAppear(_ id: String) {
        guard visible.insert(id).inserted else { return }
        if board.slot(id)?.source == WidgetKind.git.rawValue, cache.gitBySlot?[id] == nil {
            lastGit = .distantPast
        }
        if isLive { Task { await tick() } }
    }

    func cardDidDisappear(_ id: String) {
        guard visible.remove(id) != nil else { return }
        if !board.slots.contains(where: { visible.contains($0.id) && $0.source == WidgetKind.nowPlaying.rawValue }) {
            cancelNowPlaying()
        }
        if !board.slots.contains(where: { visible.contains($0.id) && $0.source == WidgetKind.system.rawValue }) {
            previousTicks = nil
            previousNetwork = nil
            networkDown = nil
            networkUp = nil
            networkHistory.removeAll()
        }
        translationTasks.removeValue(forKey: id)?.cancel()
        translating.remove(id)
        if !hasVisibleTranslator { languageTask?.cancel(); languageTask = nil }
        if !hasVisiblePorts {
            portsTask?.cancel()
            portsTask = nil
            lastPorts = .distantPast
        }
        if !hasVisibleCleaner {
            cleanerTask?.cancel()
            cleanerTask = nil
            cleanerScanning = false
        }
        if !hasVisibleBrowserTabs { clearBrowserTabs() }
        if !hasVisibleSSH {
            sshTask?.cancel()
            sshTask = nil
            sshLoaded = false
        }
        weatherTasks.removeValue(forKey: id)?.cancel()
        gitTasks.removeValue(forKey: id)?.cancel()
        ciTasks.removeValue(forKey: id)?.cancel()
        ciGenerations.removeValue(forKey: id)
        ciAttempts.removeValue(forKey: id)
        dockerTasks.removeValue(forKey: id)?.cancel()
        dockerAttempts.removeValue(forKey: id)
        cancelKubernetesChoices(id)
        closeKubernetesLogs(id)
        kubernetesTasks.removeValue(forKey: id)?.cancel()
        kubernetesAttempts.removeValue(forKey: id)
        endpointTasks.removeValue(forKey: id)?.cancel()
        endpointAttempts.removeValue(forKey: id)
    }

    func setEnabled(_ enabled: Bool) {
        guard let lock = beginBoardUpdate() else { return }
        defer { WidgetBoardFileLock.release(lock) }
        let previous = board
        board.enabled = enabled
        guard commitBoard(revertingTo: previous) else { return }
        if !enabled { setLive(false) }
    }

    func setScrollDirection(_ direction: WidgetScrollDirection) {
        guard let lock = beginBoardUpdate() else { return }
        defer { WidgetBoardFileLock.release(lock) }
        let previous = board
        board.scrollDirection = direction
        commitBoard(revertingTo: previous)
    }

    func add(_ id: String) {
        guard let lock = beginBoardUpdate() else { return }
        defer { WidgetBoardFileLock.release(lock) }
        guard !board.slots.contains(where: { $0.id == id }) else { return }
        let previous = board
        board.slots.append(WidgetSlot(id: id, span: .compact, settings: .empty))
        commitBoard(revertingTo: previous)
    }

    @discardableResult
    func duplicate(_ id: String) -> String? {
        guard let lock = beginBoardUpdate() else { return nil }
        defer { WidgetBoardFileLock.release(lock) }
        guard let slot = board.slot(id) else { return nil }
        let copy = slot.duplicate()
        guard let index = board.slots.firstIndex(where: { $0.id == id }) else { return nil }
        let previous = board
        board.slots.insert(copy, at: index + 1)
        guard commitBoard(revertingTo: previous) else { return nil }
        return copy.id
    }

    @discardableResult
    func importWidgets(_ transfer: WidgetTransfer) -> Bool {
        let slots = transfer.safeSlots
        guard !slots.isEmpty, let lock = beginBoardUpdate() else { return false }
        defer { WidgetBoardFileLock.release(lock) }
        let previous = board
        board.slots.append(contentsOf: slots)
        return commitBoard(revertingTo: previous)
    }

    func remove(_ id: String) {
        guard let lock = beginBoardUpdate() else { return }
        defer { WidgetBoardFileLock.release(lock) }
        guard let slot = board.slot(id) else { return }
        let previous = board
        var savedValues: [String: String] = [:]
        if let account = slot.settings.ciCredentialID {
            do {
                savedValues = try KeychainSecretStore.widgetCI.values(for: account)
                try KeychainSecretStore.widgetCI.removeSecret(for: account)
            } catch {
                ciCredentialErrors[id] = String(localized: "The credentials could not be removed from your login Keychain.")
                return
            }
        }
        board.slots.removeAll { $0.id == id }
        board.savedExpandedIDs?.remove(id)
        guard commitBoard(revertingTo: previous) else {
            if let account = slot.settings.ciCredentialID, !savedValues.isEmpty {
                try? KeychainSecretStore.widgetCI.setValues(savedValues, for: account)
            }
            ciCredentialErrors[id] = String(localized: "The credentials could not be removed from your login Keychain.")
            return
        }
        ciTasks.removeValue(forKey: id)?.cancel()
        ciGenerations.removeValue(forKey: id)
        ciAttempts.removeValue(forKey: id)
        ci.removeValue(forKey: id)
        ciCredentialErrors.removeValue(forKey: id)
        dockerTasks.removeValue(forKey: id)?.cancel()
        dockerAttempts.removeValue(forKey: id)
        docker.removeValue(forKey: id)
        closeKubernetesLogs(id)
        cancelKubernetesChoices(id)
        kubernetesContexts.removeValue(forKey: id)
        kubernetesNamespaces.removeValue(forKey: id)
        kubernetesTasks.removeValue(forKey: id)?.cancel()
        kubernetesAttempts.removeValue(forKey: id)
        kubernetes.removeValue(forKey: id)
        weatherTasks.removeValue(forKey: id)?.cancel()
        gitTasks.removeValue(forKey: id)?.cancel()
        endpointTasks.removeValue(forKey: id)?.cancel()
        endpointAttempts.removeValue(forKey: id)
        endpoints.removeValue(forKey: id)
        cache.gitBySlot?.removeValue(forKey: id)
        weatherFailures.removeValue(forKey: id)
        cache.weatherBySlot?.removeValue(forKey: id)
        if temporaryExpandedID == id { temporaryExpandedID = nil }
    }

    func setSpan(_ id: String, span: WidgetSpan) {
        guard let lock = beginBoardUpdate() else { return }
        defer { WidgetBoardFileLock.release(lock) }
        guard let index = board.slots.firstIndex(where: { $0.id == id }) else { return }
        let previous = board
        board.slots[index].span = span
        board.savedExpandedIDs?.remove(id)
        if commitBoard(revertingTo: previous) {
            if temporaryExpandedID == id { temporaryExpandedID = nil }
            closeKubernetesLogs(id)
        }
    }

    @discardableResult
    func updateSettings(_ id: String, expected: WidgetSlotSettings? = nil, _ edit: (inout WidgetSlotSettings) -> Void) -> Bool {
        guard let lock = beginBoardUpdate() else { return false }
        defer { WidgetBoardFileLock.release(lock) }
        guard let index = board.slots.firstIndex(where: { $0.id == id }) else { return false }
        let priorBoard = board
        let previous = board.slots[index].settings
        if let expected, previous != expected { return false }
        edit(&board.slots[index].settings)
        if board.slots[index].settings.gitPaths != previous.gitPaths {
            gitTasks.removeValue(forKey: id)?.cancel()
            cache.gitBySlot?.removeValue(forKey: id)
            lastGit = .distantPast
        }
        if board.slots[index].settings.weatherPlace != previous.weatherPlace {
            weatherFailures.removeValue(forKey: id)
            weatherTasks.removeValue(forKey: id)?.cancel()
            cache.weatherBySlot?.removeValue(forKey: id)
        }
        if board.slots[index].settings.ciURL != previous.ciURL
            || board.slots[index].settings.ciProvider != previous.ciProvider
            || board.slots[index].settings.ciCredentialID != previous.ciCredentialID
            || board.slots[index].settings.ciCredentialOrigin != previous.ciCredentialOrigin
            || board.slots[index].settings.ciCredentialRevision != previous.ciCredentialRevision {
            ciTasks.removeValue(forKey: id)?.cancel()
            ciGenerations.removeValue(forKey: id)
            ciAttempts[id] = Date().addingTimeInterval(-58)
            ci.removeValue(forKey: id)
        }
        if board.slots[index].settings.dockerContext != previous.dockerContext
            || board.slots[index].settings.dockerResource != previous.dockerResource {
            dockerTasks.removeValue(forKey: id)?.cancel()
            dockerAttempts[id] = Date().addingTimeInterval(-28)
            docker.removeValue(forKey: id)
        }
        if board.slots[index].settings.kubernetes != previous.kubernetes
            || board.slots[index].settings.kubernetesResource != previous.kubernetesResource {
            kubernetesTasks.removeValue(forKey: id)?.cancel()
            closeKubernetesLogs(id)
            if board.slots[index].settings.kubernetes != previous.kubernetes {
                cancelKubernetesChoices(id)
                if board.slots[index].settings.kubernetes?.kubeconfig != previous.kubernetes?.kubeconfig {
                    kubernetesContexts.removeValue(forKey: id)
                }
                kubernetesNamespaces.removeValue(forKey: id)
            }
            let interval = max(5, board.slots[index].settings.kubernetes?.refreshInterval ?? 30)
            kubernetesAttempts[id] = Date().addingTimeInterval(-Double(interval) + 2)
            kubernetes.removeValue(forKey: id)
        }
        if board.slots[index].settings.endpointURL != previous.endpointURL {
            endpointTasks.removeValue(forKey: id)?.cancel()
            // Debounce edits so an incomplete address is not queried on every keystroke.
            let interval = max(15, board.slots[index].settings.endpointRefreshInterval ?? 30)
            endpointAttempts[id] = Date().addingTimeInterval(-Double(interval) + 2)
            endpoints.removeValue(forKey: id)
        }
        guard persistBoard() else {
            board = priorBoard
            return false
        }
        return true
    }

    func move(from source: IndexSet, to offset: Int) {
        let ids = source.compactMap { board.slots.indices.contains($0) ? board.slots[$0].id : nil }
        guard ids.count == source.count, offset >= 0, offset <= board.slots.count else { return }
        let anchor = offset < board.slots.count ? board.slots[offset].id : nil
        guard let lock = beginBoardUpdate() else { return }
        defer { WidgetBoardFileLock.release(lock) }
        let indices = IndexSet(board.slots.indices.filter { ids.contains(board.slots[$0].id) })
        guard indices.count == ids.count else { return }
        let destination: Int
        if let anchor {
            guard let index = board.slots.firstIndex(where: { $0.id == anchor }) else { return }
            destination = index
        } else {
            destination = board.slots.count
        }
        let previous = board
        board.slots.move(fromOffsets: indices, toOffset: destination)
        commitBoard(revertingTo: previous)
    }

    func noteScroll(_ offset: CGFloat) {
        guard let lock = beginBoardUpdate() else { return }
        defer { WidgetBoardFileLock.release(lock) }
        let next = Double(offset)
        guard abs(next - board.scrollOffset) > 0.5 else { return }
        let previous = board
        board.scrollOffset = next
        commitBoard(revertingTo: previous)
    }

    func noteStrip(offset: CGFloat, viewport: CGFloat, content: CGFloat, persist: Bool) {
        stripOffset = offset
        stripViewport = viewport
        stripContent = content
        if persist { noteScroll(offset) }
    }

    func reload() {
        reloadBoard()
        reloadDocuments()
    }

    func reloadBoard() {
        guard let stored = Self.read(WidgetBoard.self, from: boardURL), stored != board else { return }
        let changed = board.slots.filter { old in
            guard let next = stored.slot(old.id) else { return true }
            return old.source != next.source || old.settings != next.settings
        }.map(\.id)
        let priorExpansion = expandedIDs
        let changedMode = (board.savedExpandedIDs == nil) != (stored.savedExpandedIDs == nil)
        board = stored
        if changedMode { temporaryExpandedID = nil }
        for id in priorExpansion.subtracting(expandedIDs) { closeKubernetesLogs(id) }
        for id in changed {
            ciTasks.removeValue(forKey: id)?.cancel()
            ciGenerations.removeValue(forKey: id)
            ciAttempts.removeValue(forKey: id)
            ci.removeValue(forKey: id)
            dockerTasks.removeValue(forKey: id)?.cancel()
            dockerAttempts.removeValue(forKey: id)
            docker.removeValue(forKey: id)
            kubernetesTasks.removeValue(forKey: id)?.cancel()
            kubernetesAttempts.removeValue(forKey: id)
            kubernetes.removeValue(forKey: id)
            cancelKubernetesChoices(id)
            closeKubernetesLogs(id)
            kubernetesContexts.removeValue(forKey: id)
            kubernetesNamespaces.removeValue(forKey: id)
            endpointTasks.removeValue(forKey: id)?.cancel()
            endpointAttempts.removeValue(forKey: id)
            endpoints.removeValue(forKey: id)
            weatherTasks.removeValue(forKey: id)?.cancel()
            weatherFailures.removeValue(forKey: id)
            gitTasks.removeValue(forKey: id)?.cancel()
            cache.weatherBySlot?.removeValue(forKey: id)
            cache.gitBySlot?.removeValue(forKey: id)
            lastGit = .distantPast
        }
        if let temporaryExpandedID, stored.slot(temporaryExpandedID) == nil { self.temporaryExpandedID = nil }
    }

    var widgetsFolder: URL { widgetsDirectory }

    func customWidgetFiles() -> [WidgetCustomFile] {
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: widgetsDirectory, includingPropertiesForKeys: nil)) ?? []
        return urls.compactMap { url -> WidgetCustomFile? in
            let name = url.lastPathComponent
            if name.hasSuffix(".widget.json") {
                return WidgetCustomFile(name: String(name.dropLast(".widget.json".count)), script: false)
            }
            if name.hasSuffix(".widget.js") {
                return WidgetCustomFile(name: String(name.dropLast(".widget.js".count)), script: true)
            }
            return nil
        }.sorted { $0.name == $1.name ? !$0.script && $1.script : $0.name < $1.name }
    }

    /// The name the board lists for a card: its profile name, kind, or widget file name.
    func title(forSlot id: String) -> String {
        guard let slot = board.slot(id) else { return id }
        let source = slot.source
        if let name = slot.settings.profileName, !name.isEmpty { return name }
        if let kind = WidgetID.builtin(source) { return kind.title }
        if let widget = WidgetID.extensionWidget(source) { return widget.widget }
        return WidgetID.jsonName(source) ?? WidgetID.scriptName(source) ?? source
    }

    /// A configured card asks first, because nothing brings its typed values back.
    func removeAskingFirst(_ id: String, core: AppCore) {
        guard let slot = board.slot(id) else { return }
        guard slot.hasUserSettings else {
            remove(id)
            return
        }
        guard !removalConfirmations.contains(id) else { return }
        removalConfirmations.insert(id)
        Task {
            defer { removalConfirmations.remove(id) }
            guard await core.confirm(
                title: String(localized: "Remove “\(title(forSlot: id))”?"),
                message: String(localized: "Its settings will be lost."),
                symbol: WidgetID.builtin(slot.source)?.symbol ?? "square.grid.2x2",
                confirmTitle: String(localized: "Remove")) else { return }
            remove(id)
        }
    }

  func saveCustomWidget(name: String, contents: String, script: Bool) -> String? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.range(of: #"^[A-Za-z0-9._-]+$"#, options: .regularExpression) != nil
        else {
            return String(localized: "Use letters, numbers, dots, dashes or underscores for the name.")
        }
        let result: Result<JSONWidgetDocument, WidgetFailure> =
            script ? WidgetScriptRunner.evaluate(source: contents) : decodeJSON(contents)
        switch result {
        case .failure(let failure): return failure.message
        case .success:
            try? FileManager.default.createDirectory(at: widgetsDirectory, withIntermediateDirectories: true)
            let suffix = script ? "widget.js" : "widget.json"
            let url = widgetsDirectory.appendingPathComponent("\(trimmed).\(suffix)")
            do {
                try contents.write(to: url, atomically: true, encoding: .utf8)
            } catch {
                return error.localizedDescription
            }
            reloadDocuments()
            let slotID = script ? "script:\(trimmed)" : "json:\(trimmed)"
            if !board.slots.contains(where: { $0.id == slotID }) { add(slotID) }
            return nil
        }
    }

    @discardableResult
    func deleteCustomWidget(name: String, script: Bool) -> String? {
        let file = WidgetCustomFile(name: name, script: script)
        let url = widgetsDirectory.appendingPathComponent(file.fileName)
        if FileManager.default.fileExists(atPath: url.path) {
            do {
                // The file may have been authored by hand; the Trash keeps it recoverable.
                try FileManager.default.trashItem(at: url, resultingItemURL: nil)
            } catch {
                return error.localizedDescription
            }
        }
        remove(file.slotID)
        reloadDocuments()
        return nil
    }

    private func decodeJSON(_ contents: String) -> Result<JSONWidgetDocument, WidgetFailure> {
        guard let data = contents.data(using: .utf8),
            let document = try? JSONDecoder().decode(JSONWidgetDocument.self, from: data)
        else {
            return .failure(WidgetFailure(message: String(localized: "Widget file is not schema 1 JSON.")))
        }
        if let reason = document.unsupportedReason { return .failure(WidgetFailure(message: reason)) }
        return .success(document)
    }

    func reloadDocuments() {
        documentGeneration += 1
        let generation = documentGeneration
        let directory = widgetsDirectory
        let found = Task.detached { Self.scan(directory) }
        Task { [weak self] in
            let scanned = await found.value
            guard let self, self.documentGeneration == generation else { return }
            self.cache.documents = scanned.documents
            self.cache.documentErrors = scanned.errors
        }
    }

    private func watchDocuments() {
        guard documentsWatcher == nil else { return }
        try? FileManager.default.createDirectory(at: widgetsDirectory, withIntermediateDirectories: true)
        let descriptor = open(widgetsDirectory.path, O_EVTONLY)
        guard descriptor >= 0 else { return }
        let watcher = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: descriptor, eventMask: [.write, .extend, .rename, .delete], queue: .main)
        watcher.setEventHandler { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.documentReloadTask?.cancel()
                self.documentReloadTask = Task { [weak self] in
                    try? await Task.sleep(for: .milliseconds(150))
                    guard !Task.isCancelled else { return }
                    self?.reloadDocuments()
                }
            }
        }
        watcher.setCancelHandler { close(descriptor) }
        documentsWatcher = watcher
        watcher.resume()
    }

    private func tick() async {
        guard isLive, !ticking else { return }
        ticking = true
        defer { ticking = false }
        var active = board.slots.filter { visible.contains($0.id) }
        var sources = Set(active.map(\.source))
        if sources.contains(WidgetKind.system.rawValue) { await refreshSystem() }
        guard isLive else { return }
        if lastStorage.timeIntervalSinceNow < -10, needsStorage {
            let volume = await VolumeProbe.startupVolume()
            guard isLive, !Task.isCancelled else { return }
            if needsStorage {
                lastStorage = Date()
                if let volume { cache.volumes = [volume] }
            }
        }
        active = board.slots.filter { visible.contains($0.id) }
        sources = Set(active.map(\.source))
        if sources.contains(WidgetKind.git.rawValue), lastGit.timeIntervalSinceNow < -15 {
            await refreshGit(active.filter { $0.source == WidgetKind.git.rawValue })
        }
        guard isLive else { return }
        active = board.slots.filter { visible.contains($0.id) }
        sources = Set(active.map(\.source))
        if sources.contains(WidgetKind.nowPlaying.rawValue) { await refreshNowPlaying() }
        guard isLive else { return }
        active = board.slots.filter { visible.contains($0.id) }
        for slot in active where slot.source == WidgetKind.weather.rawValue { refreshWeatherIfStale(slot) }
        for slot in active where slot.source == WidgetKind.endpoints.rawValue { refreshEndpointIfStale(slot) }
        for slot in active where slot.source == WidgetKind.kubernetes.rawValue { refreshKubernetesIfStale(slot) }
        for slot in active where slot.source == WidgetKind.docker.rawValue { refreshDockerIfStale(slot) }
        for slot in active where slot.source == WidgetKind.cicd.rawValue { refreshCIIfStale(slot) }
        if hasVisiblePorts { refreshPortsIfStale() }
        if hasVisibleSSH { refreshSSHHosts() }
        if hasVisibleTranslator { loadTranslationLanguages() }
    }

    private var hasVisibleBrowserTabs: Bool {
        board.slots.contains { visible.contains($0.id) && $0.source == WidgetKind.browserTabs.rawValue }
    }

    private func clearBrowserTabs() {
        browserTabsGeneration = UUID()
        browserTabsTask?.cancel()
        browserTabsTask = nil
        browserFaviconTask?.cancel()
        browserFaviconTask = nil
        browserActivationTask?.cancel()
        browserActivationTask = nil
        browserTabActivationFailed = false
        browserFavicons = [:]
        browserTabsLoading = false
        browserTabs = nil
        browserTabFailures = 0
    }

    func loadBrowserTabs() {
        guard isLive, hasVisibleBrowserTabs, browserTabsTask == nil else { return }
        browserFaviconTask?.cancel()
        browserTabActivationFailed = false
        browserFavicons = [:]
        let instances = BrowserTabsService.running()
        let generation = UUID()
        browserTabsGeneration = generation
        browserTabsLoading = true
        browserTabsTask = Task.detached { [weak self] in
            let result = BrowserTabsService.load(instances)
            guard !Task.isCancelled else { return }
            await self?.receiveBrowserTabs(result.tabs, failures: result.failures, generation: generation)
        }
    }

    private func receiveBrowserTabs(_ tabs: [BrowserTab], failures: Int, generation: UUID) {
        guard isLive, hasVisibleBrowserTabs, browserTabsGeneration == generation else { return }
        browserTabsTask = nil
        browserTabsLoading = false
        browserTabs = tabs
        browserTabFailures = failures
        var seen = Set<String>()
        let origins = tabs.compactMap { BrowserFavicons.origin($0.url) }.filter { seen.insert($0).inserted }
        browserFaviconTask = Task { [weak self] in
            await BrowserFavicons.fetch(origins) { [weak self] origin, data in
                guard let self, self.isLive, self.hasVisibleBrowserTabs,
                      self.browserTabsGeneration == generation else { return }
                self.browserFavicons[origin] = data
            }
            guard !Task.isCancelled, let self, self.browserTabsGeneration == generation else { return }
            self.browserFaviconTask = nil
        }
    }

    func activateBrowserTab(_ tab: BrowserTab) {
        guard isLive, hasVisibleBrowserTabs else { return }
        guard BrowserTabsService.running().contains(where: {
            $0.bundleID == tab.browser && $0.processID == tab.processID
        }) else { browserTabActivationFailed = true; return }
        browserActivationTask?.cancel()
        browserTabActivationFailed = false
        let generation = browserTabsGeneration
        browserActivationTask = Task.detached { [weak self] in
            let succeeded = BrowserTabsService.activate(tab)
            guard !Task.isCancelled else { return }
            await self?.receiveBrowserActivation(succeeded, generation: generation)
        }
    }

    private func receiveBrowserActivation(_ succeeded: Bool, generation: UUID) {
        guard isLive, hasVisibleBrowserTabs, browserTabsGeneration == generation else { return }
        browserActivationTask = nil
        browserTabActivationFailed = !succeeded
    }

    private var hasVisibleSSH: Bool {
        board.slots.contains { visible.contains($0.id) && $0.source == WidgetKind.ssh.rawValue }
    }

    private var hasVisibleTranslator: Bool {
        board.slots.contains { visible.contains($0.id) && $0.source == WidgetKind.translator.rawValue }
    }

    static var defaultTranslationTarget: String {
        let current = Locale.current.language.minimalIdentifier
        return current.hasPrefix("en") ? "es" : current
    }

    func setTranslationPair(_ id: String, source: String, target: String) {
        guard updateSettings(id, { $0.translationSource = source; $0.translationTarget = target }) else { return }
        translationTasks.removeValue(forKey: id)?.cancel()
        translating.remove(id)
        translations[id] = nil
        translationErrors[id] = nil
    }

    func loadTranslationLanguages() {
        guard isLive, hasVisibleTranslator, !translationLanguagesLoaded, languageTask == nil else { return }
        languageTask = Task { [weak self] in
            let languages = await TextTranslator.supportedLanguages()
            guard !Task.isCancelled, let self else { return }
            self.languageTask = nil
            guard self.isLive, self.hasVisibleTranslator else { return }
            var seen = Set<String>()
            self.translationLanguages = languages.map(\.minimalIdentifier).filter { seen.insert($0).inserted }
            self.translationLanguagesLoaded = true
        }
    }

    func translateSelection(slot: WidgetSlot, core: AppCore) {
        guard isLive, visible.contains(slot.id), translationTasks[slot.id] == nil else { return }
        var text: String?
        if Permissions.isAccessibilityTrusted(), !IsSecureEventInputEnabled(),
            let app = core.paletteCoordinator.targetApp, app.bundleIdentifier != Bundle.main.bundleIdentifier
        {
            text = AccessibilityText.nonsecureSelection(in: app)
        }
        let input = text ?? NSPasteboard.general.string(forType: .string) ?? ""
        guard let input = try? QuickActionRunner.accepted(input) else {
            translationErrors[slot.id] = String(localized: "Select or copy text to translate")
            return
        }
        let source = slot.settings.translationSource ?? "en"
        let target = slot.settings.translationTarget ?? Self.defaultTranslationTarget
        translating.insert(slot.id)
        translationErrors[slot.id] = nil
        translationTasks[slot.id] = Task { [weak self] in
            do {
                let result = try await TextTranslator.translate(
                    input, from: Locale.Language(identifier: source), to: Locale.Language(identifier: target))
                guard !Task.isCancelled, let self else { return }
                self.finishTranslation(result, error: nil, slotID: slot.id, source: source, target: target)
            } catch {
                guard !Task.isCancelled, let self else { return }
                self.finishTranslation(nil, error: error.localizedDescription,
                                       slotID: slot.id, source: source, target: target)
            }
        }
    }

    private func finishTranslation(_ result: String?, error: String?, slotID: String, source: String, target: String) {
        translationTasks[slotID] = nil
        translating.remove(slotID)
        guard isLive, visible.contains(slotID), let slot = board.slot(slotID),
            (slot.settings.translationSource ?? "en") == source,
            (slot.settings.translationTarget ?? Self.defaultTranslationTarget) == target
        else { return }
        translations[slotID] = result
        translationErrors[slotID] = error
    }

    func chooseRepositories(_ slotID: String) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        panel.showsHiddenFiles = true
        guard panel.runModal() == .OK else { return }
        updateSettings(slotID) { settings in
            var seen = Set(settings.gitPaths.map { ($0 as NSString).expandingTildeInPath })
            settings.gitPaths.removeAll(where: \.isEmpty)
            for url in panel.urls where seen.insert(url.path).inserted {
                settings.gitPaths.append(url.path)
            }
        }
    }

    func refreshSSHHosts(force: Bool = false) {
        guard isLive, hasVisibleSSH, force || !sshLoaded, sshTask == nil else { return }
        sshTask = Task.detached { [weak self] in
            let home = FileManager.default.homeDirectoryForCurrentUser
            let hosts = SSHConfigReader.hosts(config: home.appendingPathComponent(".ssh/config"), home: home)
            guard !Task.isCancelled else { return }
            await self?.receiveSSHHosts(hosts)
        }
    }

    private func receiveSSHHosts(_ hosts: [String]) {
        guard !Task<Never, Never>.isCancelled else { return }
        sshTask = nil
        guard isLive, hasVisibleSSH else { return }
        sshHosts = hosts
        sshLoaded = true
    }

    func toggleSSHFavorite(_ host: String, slotID: String) {
        updateSettings(slotID) { settings in
            var favorites = settings.sshFavorites ?? []
            if let index = favorites.firstIndex(of: host) {
                favorites.remove(at: index)
            } else {
                favorites.append(host)
            }
            settings.sshFavorites = favorites
        }
    }

    func connectSSH(_ url: URL, terminalID: String?, core: AppCore) {
        guard let terminalID, !terminalID.isEmpty else {
            if !NSWorkspace.shared.open(url) {
                core.showMessage(String(localized: "Couldn’t open SSH connection"), tone: .danger)
            }
            return
        }
        guard let application = NSWorkspace.shared.urlForApplication(withBundleIdentifier: terminalID) else {
            core.showMessage(String(localized: "Selected terminal is unavailable"), tone: .danger)
            return
        }
        Task {
            do {
                _ = try await NSWorkspace.shared.open(
                    [url], withApplicationAt: application, configuration: NSWorkspace.OpenConfiguration())
            } catch {
                core.showMessage(String(localized: "Couldn’t open SSH connection"), tone: .danger)
            }
        }
    }

    private var hasVisiblePorts: Bool {
        board.slots.contains { visible.contains($0.id) && $0.source == WidgetKind.localPorts.rawValue }
    }

    private var hasVisibleCleaner: Bool {
        board.slots.contains { visible.contains($0.id) && $0.source == WidgetKind.projectCleaner.rawValue }
    }

    var cleanerRoots: [String] {
        board.slots.filter { $0.source == WidgetKind.git.rawValue }.flatMap(\.settings.gitPaths)
    }

    func scanProjects() {
        guard isLive, hasVisibleCleaner, !cleanerScanning, !cleanerTrashing, !cleanerConfirming else { return }
        let paths = cleanerRoots
        cleanerScanning = true
        cleanerSelection = []
        cleanerTask = Task.detached { [weak self] in
            let candidates = ProjectCleanerScanner.scan(paths: paths)
            guard !Task.isCancelled else { return }
            await self?.receiveCleaner(candidates, paths: paths)
        }
    }

    private func receiveCleaner(_ candidates: [ProjectCleanerCandidate], paths: [String]) {
        guard !Task<Never, Never>.isCancelled else { return }
        cleanerTask = nil
        cleanerScanning = false
        guard isLive, hasVisibleCleaner, cleanerRoots == paths else { return }
        cleanerCandidates = candidates
        cleanerHasScanned = true
    }

    func toggleCleanerSelection(_ id: String) {
        guard cleanerCandidates.contains(where: { $0.id == id }), !cleanerTrashing, !cleanerConfirming else { return }
        if !cleanerSelection.insert(id).inserted { cleanerSelection.remove(id) }
    }

    func trashSelectedProjects(core: AppCore) {
        let chosen = cleanerCandidates.filter { cleanerSelection.contains($0.id) }
        guard !chosen.isEmpty, !cleanerTrashing, !cleanerConfirming else { return }
        cleanerConfirming = true
        Task {
            defer { cleanerConfirming = false }
            let count = chosen.count
            guard await core.confirm(
                title: String(localized: "Move \(count) items to Trash?"),
                message: String(localized: "Selected build artifacts can be restored from the Trash."),
                symbol: "trash", confirmTitle: String(localized: "Move to Trash")) else { return }
            let roots = Set(cleanerRoots.map {
                URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath).resolvingSymlinksInPath().path
            })
            guard !cleanerTrashing, chosen.allSatisfy({
                cleanerSelection.contains($0.id) && roots.contains($0.root.path)
            }) else { return }
            cleanerTrashing = true
            let moved = await Task.detached(priority: .userInitiated) {
                ProjectCleanerScanner.trash(chosen)
            }.value
            cleanerTrashing = false
            cleanerCandidates.removeAll { moved.contains($0.id) }
            cleanerSelection.subtract(moved)
            if moved.count != chosen.count {
                core.showMessage(String(localized: "Some items could not be moved to Trash"), tone: .danger)
            }
        }
    }

    private func refreshPortsIfStale() {
        guard portsTask == nil, lastPorts.timeIntervalSinceNow < -10 else { return }
        lastPorts = Date()
        portsTask = Task.detached { [weak self] in
            let ports = LocalPortsProbe.snapshot()
            guard !Task.isCancelled else { return }
            await self?.receivePorts(ports)
        }
    }

    private func receivePorts(_ ports: [LocalPortEntry]?) {
        guard !Task<Never, Never>.isCancelled else { return }
        portsTask = nil
        guard isLive, hasVisiblePorts else { return }
        localPortsUnavailable = ports == nil
        localPorts = ports
    }

    func terminatePort(_ entry: LocalPortEntry, core: AppCore) {
        Task {
            let process = entry.port.processName
            let pid = entry.port.processID
            guard await core.confirm(
                title: String(localized: "Terminate “\(process)” (PID \(pid))?"),
                message: String(localized: "This sends a termination signal to the process."),
                symbol: "network", confirmTitle: String(localized: "Terminate")) else { return }
            guard LocalPortsProbe.terminate(entry) else {
                core.showMessage(String(localized: "Couldn’t terminate the process"), tone: .danger)
                return
            }
            lastPorts = .distantPast
            if isLive && hasVisiblePorts { refreshPortsIfStale() }
        }
    }

    private func refreshSystem() async {
        let previous = previousTicks
        let sample = await Task.detached { () -> (CPUTicks?, (used: Double, total: Double), NetworkCounters?, Double?, Double?) in
            (SystemSampler.cpuTicks(), SystemSampler.memory(), SystemSampler.network(),
             SystemSampler.swap(), SystemSampler.battery())
        }.value
        guard isLive, board.slots.contains(where: {
            visible.contains($0.id) && $0.source == WidgetKind.system.rawValue
        }) else { return }
        if let ticks = sample.0 {
            if let previous {
                let fraction = SystemSampler.cpuFraction(from: previous, to: ticks)
                cache.cpu = fraction
                cache.cpuHistory.append(fraction)
                if cache.cpuHistory.count > 24 { cache.cpuHistory.removeFirst(cache.cpuHistory.count - 24) }
            }
            previousTicks = ticks
        }
        if let network = sample.2 {
            if let previousNetwork, let rates = network.rates(since: previousNetwork) {
                networkDown = rates.down
                networkUp = rates.up
                networkHistory.append(max(rates.down, rates.up))
                networkHistory = Array(networkHistory.suffix(24))
            } else {
                networkDown = nil
                networkUp = nil
            }
            previousNetwork = network
        } else {
            previousNetwork = nil
            networkDown = nil
            networkUp = nil
        }
        swap = sample.3
        battery = sample.4
        cache.memoryUsed = sample.1.used
        cache.memoryTotal = sample.1.total
        if sample.1.total > 0 {
            var history = cache.memoryHistory ?? []
            history.append(sample.1.used / sample.1.total)
            cache.memoryHistory = Array(history.suffix(24))
        }
    }

    private var needsStorage: Bool {
        board.slots.contains { slot in
            visible.contains(slot.id) && (slot.source == WidgetKind.storage.rawValue ||
                (slot.source == WidgetKind.system.rawValue && slot.settings.showsDisk))
        }
    }

    private func refreshGit(_ slots: [WidgetSlot]) async {
        lastGit = Date()
        for slot in slots {
            guard isLive else { return }
            guard visible.contains(slot.id) else { continue }
            let paths = slot.settings.gitPaths.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            let task = Task.detached { GitProbe.status(paths: paths) }
            gitTasks[slot.id] = task
            let snapshots = await task.value
            guard !task.isCancelled else { continue }
            gitTasks[slot.id] = nil
            guard isLive, visible.contains(slot.id),
                  board.slot(slot.id)?.settings.gitPaths == slot.settings.gitPaths else { continue }
            if cache.gitBySlot == nil { cache.gitBySlot = [:] }
            cache.gitBySlot?[slot.id] = snapshots
        }
    }

    private func cancelNowPlaying() {
        nowPlayingGeneration += 1
        nowPlayingControl?.cancel()
        nowPlayingControl = nil
    }

    func controlNowPlaying(_ action: @escaping @Sendable () -> Void) {
        cancelNowPlaying()
        let generation = nowPlayingGeneration
        nowPlayingControl = Task {
            let operation = Task.detached { if !Task.isCancelled { action() } }
            await withTaskCancellationHandler {
                await operation.value
            } onCancel: {
                operation.cancel()
            }
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled, isLive, generation == nowPlayingGeneration else { return }
            nowPlayingControl = nil
            await refreshNowPlaying()
        }
    }

    func seekNowPlaying(_ position: Double, track: NowPlayingSnapshot) {
        controlNowPlaying {
            if track.quickTimeWindow != nil {
                QuickTimeNowPlaying.control(track, seek: position)
                return
            }
            let current = NowPlayingProbe.snapshot()
            guard !Task.isCancelled, current.canSeek == true, current.sameTrack(as: track) else { return }
            NowPlayingProbe.seek(position)
        }
    }

    private func refreshNowPlaying() async {
        guard nowPlayingControl == nil else { return }
        nowPlayingGeneration += 1
        let generation = nowPlayingGeneration
        let snapshot = await Task.detached { NowPlayingProbe.snapshot() }.value
        guard !Task.isCancelled, generation == nowPlayingGeneration, isLive, board.slots.contains(where: {
            visible.contains($0.id) && $0.source == WidgetKind.nowPlaying.rawValue
        }) else { return }
        cache.nowPlaying = snapshot
    }

    func retryWeather(_ id: String) {
        guard isLive, visible.contains(id), let slot = board.slot(id) else { return }
        weatherFailures.removeValue(forKey: id)
        refreshWeatherIfStale(slot)
    }

    private func refreshWeatherIfStale(_ slot: WidgetSlot) {
        let trimmed = slot.settings.weatherPlace.trimmingCharacters(in: .whitespacesAndNewlines)
        let cached = cache.weatherBySlot?[slot.id]
        guard !trimmed.isEmpty, weatherTasks[slot.id] == nil,
              weatherFailures[slot.id].map({ Date().timeIntervalSince($0) >= 60 }) ?? true,
              cached.map({ ($0.timeZoneIdentifier == nil && $0.daily.isEmpty) ||
                  Date().timeIntervalSince($0.fetchedAt) > Double(max(60, slot.settings.weatherRefreshInterval ?? 900)) }) ?? true
        else { return }
        weatherTasks[slot.id] = Task { [weak self] in
            let snapshot = await WeatherProbe.fetch(place: trimmed)
            guard !Task.isCancelled, let self else { return }
            self.weatherTasks[slot.id] = nil
            guard self.isLive, self.visible.contains(slot.id),
                  self.board.slot(slot.id)?.settings.weatherPlace == slot.settings.weatherPlace else { return }
            if let snapshot {
                self.weatherFailures.removeValue(forKey: slot.id)
                if self.cache.weatherBySlot == nil { self.cache.weatherBySlot = [:] }
                self.cache.weatherBySlot?[slot.id] = snapshot
                self.persistCache()
            } else {
                self.weatherFailures[slot.id] = Date()
            }
        }
    }

    func selectKubernetesContext(_ target: WidgetKubernetesProfile.Context, for id: String) {
        updateSettings(id) { settings in
            settings.kubernetes?.select(target)
            if settings.kubernetes?.workload != nil, settings.kubernetesResource == .services {
                settings.kubernetesResource = .pods
            }
        }
    }

    func loadKubernetesChoices(_ id: String, namespaces: Bool) {
        guard let slot = board.slot(id) else { return }
        let profile = slot.settings.kubernetes ?? WidgetKubernetesProfile(kubeconfig: "", context: "", namespace: "")
        let query: WidgetKubernetesQuery = namespaces ? .namespaces : .contexts
        guard let arguments = query.arguments(profile: profile) else {
            let message = namespaces ? String(localized: "Enter a kubeconfig path and context")
                : String(localized: "Enter a kubeconfig path")
            let result = KubernetesChoiceSnapshot(values: [], error: message)
            if namespaces { kubernetesNamespaces[id] = result } else { kubernetesContexts[id] = result }
            return
        }
        let key = id + (namespaces ? ":namespaces" : ":contexts")
        kubernetesChoiceTasks.removeValue(forKey: key)?.cancel()
        guard let executable = KubernetesCommandRunner.findExecutable() else {
            let result = KubernetesChoiceSnapshot.parse(.unavailable, namespaces: namespaces)
            if namespaces { kubernetesNamespaces[id] = result } else { kubernetesContexts[id] = result }
            return
        }
        kubernetesChoiceTasks[key] = Task.detached { [weak self] in
            let result = KubernetesCommandRunner.run(executable: executable, arguments: arguments)
            guard !Task.isCancelled else { return }
            let snapshot = KubernetesChoiceSnapshot.parse(result, namespaces: namespaces)
            await self?.receiveKubernetesChoices(snapshot, id: id, profile: profile, namespaces: namespaces)
        }
    }

    private func receiveKubernetesChoices(
        _ snapshot: KubernetesChoiceSnapshot, id: String, profile: WidgetKubernetesProfile, namespaces: Bool
    ) {
        guard !Task<Never, Never>.isCancelled else { return }
        let key = id + (namespaces ? ":namespaces" : ":contexts")
        kubernetesChoiceTasks[key] = nil
        guard board.slot(id)?.settings.kubernetes == profile else { return }
        if namespaces { kubernetesNamespaces[id] = snapshot } else { kubernetesContexts[id] = snapshot }
    }

    func cancelKubernetesChoices(_ id: String) {
        for suffix in [":contexts", ":namespaces"] {
            kubernetesChoiceTasks.removeValue(forKey: id + suffix)?.cancel()
        }
    }

    func showKubernetesLogs(_ id: String, pod: String) {
        guard isLive, visible.contains(id), expandedIDs.contains(id),
              let slot = board.slot(id), let profile = slot.settings.kubernetes,
              let arguments = WidgetKubernetesQuery.logs(pod: pod).arguments(profile: profile),
              let executable = KubernetesCommandRunner.findExecutable() else { return }
        closeKubernetesLogs(id)
        kubernetesLogLoading.insert(id)
        kubernetesLogTasks[id] = Task.detached { [weak self] in
            let result = KubernetesCommandRunner.run(executable: executable, arguments: arguments)
            guard !Task.isCancelled else { return }
            let snapshot: KubernetesLogSnapshot
            if case .success(let data) = result {
                // Pod output can contain invalid UTF-8; keep readable replacement characters.
                // swiftlint:disable:next optional_data_string_conversion
                snapshot = KubernetesLogSnapshot(pod: pod, text: String(decoding: data, as: UTF8.self), error: nil)
            } else {
                snapshot = KubernetesLogSnapshot(pod: pod, text: "", error: String(localized: "Unable to read pod logs"))
            }
            await self?.receiveKubernetesLogs(snapshot, for: slot)
        }
    }

    private func receiveKubernetesLogs(_ snapshot: KubernetesLogSnapshot, for slot: WidgetSlot) {
        guard !Task<Never, Never>.isCancelled else { return }
        kubernetesLogTasks[slot.id] = nil
        kubernetesLogLoading.remove(slot.id)
        guard isLive, visible.contains(slot.id), expandedIDs.contains(slot.id),
              board.slot(slot.id)?.settings.kubernetes == slot.settings.kubernetes else { return }
        kubernetesLogs[slot.id] = snapshot
    }

    func closeKubernetesLogs(_ id: String) {
        kubernetesLogTasks.removeValue(forKey: id)?.cancel()
        kubernetesLogLoading.remove(id)
        kubernetesLogs.removeValue(forKey: id)
    }

    func refreshDocker(_ slot: WidgetSlot) {
        guard isLive, visible.contains(slot.id), board.slot(slot.id) == slot,
              dockerTasks[slot.id] == nil else { return }
        dockerAttempts.removeValue(forKey: slot.id)
        refreshDockerIfStale(slot)
    }

    func refreshCI(_ slot: WidgetSlot) {
        guard isLive, visible.contains(slot.id), board.slot(slot.id) == slot,
              ciTasks[slot.id] == nil else { return }
        ciAttempts.removeValue(forKey: slot.id)
        refreshCIIfStale(slot)
    }

    func refreshEndpoint(_ slot: WidgetSlot) {
        guard isLive, visible.contains(slot.id), board.slot(slot.id) == slot,
              endpointTasks[slot.id] == nil else { return }
        endpointAttempts.removeValue(forKey: slot.id)
        refreshEndpointIfStale(slot)
    }

    private func refreshDockerIfStale(_ slot: WidgetSlot) {
        guard dockerTasks[slot.id] == nil,
              dockerAttempts[slot.id].map({ Date().timeIntervalSince($0) >= 30 }) ?? true,
              let context = slot.settings.dockerContext else { return }
        let resource = slot.settings.dockerResource ?? .containers
        guard let arguments = resource.arguments(context: context) else { return }
        dockerAttempts[slot.id] = Date()
        guard let executable = KubernetesCommandRunner.findExecutable(named: "docker") else {
            docker[slot.id] = DockerWidgetSnapshot.parse(.unavailable, resource: resource)
            return
        }
        dockerTasks[slot.id] = Task.detached { [weak self] in
            let result = KubernetesCommandRunner.run(executable: executable, arguments: arguments)
            guard !Task.isCancelled else { return }
            let snapshot = DockerWidgetSnapshot.parse(result, resource: resource)
            await self?.receiveDocker(snapshot, for: slot)
        }
    }

    private func receiveDocker(_ snapshot: DockerWidgetSnapshot, for slot: WidgetSlot) {
        guard !Task<Never, Never>.isCancelled else { return }
        dockerTasks[slot.id] = nil
        guard isLive, visible.contains(slot.id),
              board.slot(slot.id)?.settings.dockerContext == slot.settings.dockerContext,
              board.slot(slot.id)?.settings.dockerResource == slot.settings.dockerResource else { return }
        docker[slot.id] = snapshot
    }

    private func refreshKubernetesIfStale(_ slot: WidgetSlot) {
        guard let profile = slot.settings.kubernetes,
              kubernetesTasks[slot.id] == nil,
              kubernetesAttempts[slot.id].map({
                  Date().timeIntervalSince($0) >= Double(max(5, profile.refreshInterval ?? 30))
              }) ?? true else { return }
        let resource = slot.settings.kubernetesResource ?? .pods
        guard resource.query.arguments(profile: profile) != nil else { return }
        kubernetesAttempts[slot.id] = Date()
        guard let executable = KubernetesCommandRunner.findExecutable() else {
            kubernetes[slot.id] = KubernetesWidgetSnapshot.parse(.unavailable, resource: resource)
            return
        }
        kubernetesTasks[slot.id] = Task.detached { [weak self] in
            let snapshot = KubernetesWidgetSnapshot.fetch(executable: executable, profile: profile, resource: resource)
            guard !Task.isCancelled else { return }
            await self?.receiveKubernetes(snapshot, for: slot)
        }
    }

    private func receiveKubernetes(_ snapshot: KubernetesWidgetSnapshot, for slot: WidgetSlot) {
        guard !Task<Never, Never>.isCancelled else { return }
        kubernetesTasks[slot.id] = nil
        guard isLive, visible.contains(slot.id),
              board.slot(slot.id)?.settings.kubernetes == slot.settings.kubernetes,
              board.slot(slot.id)?.settings.kubernetesResource == slot.settings.kubernetesResource else { return }
        kubernetes[slot.id] = snapshot
    }

    func saveCISecret(_ id: String, token: String) {
        reloadBoard()
        guard let slot = board.slot(id), let url = WidgetCIAddress.parse(slot.settings.ciURL),
              url.scheme?.lowercased() == "https", let origin = WidgetCIAddress.origin(url) else {
            ciCredentialErrors[id] = String(localized: "Enter an HTTPS CI address before saving a token")
            return
        }
        let token = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty,
              token.unicodeScalars.allSatisfy({ !CharacterSet.controlCharacters.contains($0) }) else {
            ciCredentialErrors[id] = String(localized: "Enter a valid CI token")
            return
        }
        // A new account makes a concurrent replacement independent of the old secret.
        let account = UUID()
        do {
            try KeychainSecretStore.widgetCI.setValues(["origin": origin, "token": token], for: account)
            var committed = false
            let persisted = updateSettings(id) {
                guard $0.hasSameCICredentialState(as: slot.settings) else { return }
                $0.ciCredentialID = account
                $0.ciCredentialOrigin = origin
                $0.ciCredentialRevision = UUID()
                committed = true
            }
            guard committed && persisted else {
                try? KeychainSecretStore.widgetCI.removeSecret(for: account)
                ciCredentialErrors[id] = String(localized: "The credentials could not be saved to your login Keychain.")
                return
            }
            if let previous = slot.settings.ciCredentialID {
                try? KeychainSecretStore.widgetCI.removeSecret(for: previous)
            }
            ciTasks.removeValue(forKey: id)?.cancel()
            ciGenerations.removeValue(forKey: id)
            ciAttempts.removeValue(forKey: id)
            ci.removeValue(forKey: id)
            ciCredentialErrors.removeValue(forKey: id)
        } catch {
            ciCredentialErrors[id] = String(localized: "The credentials could not be saved to your login Keychain.")
        }
    }

    func clearCISecret(_ id: String) {
        reloadBoard()
        guard let previous = board.slot(id)?.settings, let account = previous.ciCredentialID else { return }
        do {
            let savedValues = try KeychainSecretStore.widgetCI.values(for: account)
            try KeychainSecretStore.widgetCI.removeSecret(for: account)
            var committed = false
            let persisted = updateSettings(id) {
                guard $0.hasSameCISecret(as: previous) else { return }
                $0.ciCredentialID = nil
                $0.ciCredentialOrigin = nil
                $0.ciCredentialRevision = nil
                committed = true
            }
            if committed && persisted {
                ciCredentialErrors.removeValue(forKey: id)
            } else if !persisted {
                if !savedValues.isEmpty { try? KeychainSecretStore.widgetCI.setValues(savedValues, for: account) }
                ciCredentialErrors[id] = String(localized: "The credentials could not be removed from your login Keychain.")
            }
        } catch {
            ciCredentialErrors[id] = String(localized: "The credentials could not be removed from your login Keychain.")
        }
    }

    private func refreshCIIfStale(_ slot: WidgetSlot) {
        guard ciTasks[slot.id] == nil,
              ciAttempts[slot.id].map({ Date().timeIntervalSince($0) >= 60 }) ?? true,
              let url = WidgetCIAddress.parse(slot.settings.ciURL) else { return }
        let provider = slot.settings.ciProvider ?? .github
        ciAttempts[slot.id] = Date()
        let credentialID = slot.settings.ciCredentialID
        let origin = slot.settings.ciCredentialOrigin
        let generation = UUID()
        ciGenerations[slot.id] = generation
        ciTasks[slot.id] = Task.detached { [weak self] in
            let token: String?
            if let credentialID {
                guard origin == WidgetCIAddress.origin(url) else {
                    await self?.receiveCI(
                        .init(runs: [], error: String(localized: "CI token belongs to another server")),
                        for: slot, generation: generation)
                    return
                }
                do {
                    let saved = try KeychainSecretStore.widgetCI.values(for: credentialID)
                    guard let savedToken = saved["token"], !savedToken.isEmpty else {
                        await self?.receiveCI(
                        .init(runs: [], error: String(localized: "CI token is missing from Keychain")),
                        for: slot, generation: generation)
                        return
                    }
                    guard WidgetCIAddress.credentialMatches(url, recorded: origin, protected: saved["origin"]) else {
                        await self?.receiveCI(
                        .init(runs: [], error: String(localized: "CI token belongs to another server")),
                        for: slot, generation: generation)
                        return
                    }
                    token = savedToken
                } catch {
                    await self?.receiveCI(
                        .init(runs: [], error: String(localized: "The login Keychain could not be accessed.")),
                        for: slot, generation: generation)
                    return
                }
            } else {
                token = nil
            }
            guard !Task.isCancelled else { return }
            let snapshot = await WidgetCIProbe.fetch(url: url, provider: provider, token: token)
            guard !Task.isCancelled else { return }
            await self?.receiveCI(snapshot, for: slot, generation: generation)
        }
    }

    private func receiveCI(_ snapshot: WidgetCISnapshot, for slot: WidgetSlot, generation: UUID) {
        guard ciGenerations[slot.id] == generation else { return }
        ciGenerations.removeValue(forKey: slot.id)
        ciTasks[slot.id] = nil
        guard isLive, visible.contains(slot.id),
              let current = board.slot(slot.id)?.settings,
              current.ciURL == slot.settings.ciURL, current.ciProvider == slot.settings.ciProvider,
              current.ciCredentialID == slot.settings.ciCredentialID,
              current.ciCredentialOrigin == slot.settings.ciCredentialOrigin,
              current.ciCredentialRevision == slot.settings.ciCredentialRevision else { return }
        ci[slot.id] = snapshot
    }

    private func refreshEndpointIfStale(_ slot: WidgetSlot) {
        let interval = Double(max(15, slot.settings.endpointRefreshInterval ?? 30))
        guard endpointTasks[slot.id] == nil,
              endpointAttempts[slot.id].map({ Date().timeIntervalSince($0) >= interval }) ?? true,
              let url = WidgetEndpointAddress.parse(slot.settings.endpointURL) else { return }
        endpointAttempts[slot.id] = Date()
        endpointTasks[slot.id] = Task { [weak self] in
            let result = await EndpointProbe.check(url)
            guard !Task.isCancelled, let self else { return }
            self.endpointTasks[slot.id] = nil
            guard self.isLive, self.visible.contains(slot.id),
                  self.board.slot(slot.id)?.settings.endpointURL == slot.settings.endpointURL else { return }
            self.endpoints[slot.id] = result
        }
    }

    private func beginBoardUpdate() -> Int32? {
        guard let lock = WidgetBoardFileLock.acquire(for: boardURL) else {
            NSLog("SpeechCast: unable to lock widget settings for writing")
            return nil
        }
        reloadBoard()
        return lock
    }

    @discardableResult
    private func commitBoard(revertingTo previous: WidgetBoard) -> Bool {
        guard persistBoard() else {
            board = previous
            return false
        }
        return true
    }

    @discardableResult
    private func persistBoard() -> Bool {
        guard Self.write(board, to: boardURL) else { return false }
        DistributedNotificationCenter.default().postNotificationName(
            boardNotification, object: nil, userInfo: nil, deliverImmediately: true)
        return true
    }

    private func persistCache() {
        Self.write(cache, to: cacheURL)
    }

    nonisolated private static func scan(_ directory: URL) -> (
        documents: [String: JSONWidgetDocument], errors: [String: String]
    ) {
        let files = (try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: nil)) ?? []
        var documents: [String: JSONWidgetDocument] = [:]
        var errors: [String: String] = [:]
        for url in files {
            let name = url.lastPathComponent
            let result: Result<JSONWidgetDocument, WidgetFailure>
            let id: String
            if name.hasSuffix(".widget.json") {
                id = "json:" + name.replacingOccurrences(of: ".widget.json", with: "")
                result = WidgetScriptRunner.loadJSON(at: url)
            } else if name.hasSuffix(".widget.js") {
                id = "script:" + name.replacingOccurrences(of: ".widget.js", with: "")
                let source = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
                result = WidgetScriptRunner.evaluate(source: source)
            } else {
                continue
            }
            switch result {
            case .success(let document): documents[id] = document
            case .failure(let failure): errors[id] = failure.message
            }
        }
        return (documents, errors)
    }

    private static func read<T: Decodable>(_ type: T.Type, from url: URL) -> T? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    @discardableResult
    private static func write<T: Encodable>(_ value: T, to url: URL) -> Bool {
        let directory = url.deletingLastPathComponent()
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(value)
            try data.write(to: url, options: .atomic)
            return true
        } catch {
            NSLog("SpeechCast: unable to write widget data: %@", String(describing: error))
            return false
        }
    }
}
