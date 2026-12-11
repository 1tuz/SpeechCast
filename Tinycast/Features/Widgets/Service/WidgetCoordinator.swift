import AppKit
import Foundation
import Observation

struct WidgetCache: Codable, Equatable, Sendable {
    var cpu: Double = 0
    var cpuHistory: [Double] = []
    var memoryUsed: Double = 0
    var memoryTotal: Double = 0
    var volumes: [VolumeSnapshot] = []
    var weather: WeatherSnapshot?
    var git: [GitRepoSnapshot] = []
    var nowPlaying: NowPlayingSnapshot?
    var documents: [String: JSONWidgetDocument] = [:]
    var documentErrors: [String: String] = [:]
}

/// Owns the strip's saved layout and the cached samples the cards draw before a refresh lands.
@MainActor
@Observable
final class WidgetCoordinator {
    private(set) var board: WidgetBoard
    private(set) var cache: WidgetCache
    private(set) var isLive = false
    private(set) var visible: Set<String> = []
    private(set) var stripOffset: CGFloat = 0
    private(set) var stripViewport: CGFloat = 1
    private(set) var stripContent: CGFloat = 1

    @ObservationIgnored private var previousTicks: CPUTicks?
    @ObservationIgnored private var poll: Task<Void, Never>?
    @ObservationIgnored private var weatherTask: Task<Void, Never>?
    @ObservationIgnored private var lastGit = Date.distantPast
    @ObservationIgnored private var lastStorage = Date.distantPast
    @ObservationIgnored private var volumeObservers: [NSObjectProtocol] = []
    @ObservationIgnored private var documentsWatcher: DispatchSourceFileSystemObject?
    @ObservationIgnored private var documentReloadTask: Task<Void, Never>?
    @ObservationIgnored private var documentGeneration = 0
    @ObservationIgnored private let boardURL: URL
    @ObservationIgnored private let cacheURL: URL
    @ObservationIgnored private let widgetsDirectory: URL

    init() {
        let support = AppPaths.applicationSupport()
        boardURL = support.appendingPathComponent("widgets-board.json")
        cacheURL = support.appendingPathComponent("widgets-cache.json")
        widgetsDirectory = support.appendingPathComponent("widgets", isDirectory: true)
        board = Self.read(WidgetBoard.self, from: boardURL) ?? .standard
        cache = Self.read(WidgetCache.self, from: cacheURL) ?? WidgetCache()
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didMountNotification, NSWorkspace.didUnmountNotification] {
            volumeObservers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.refreshVolumesIfNeeded(force: true) }
            })
        }
    }

    func setLive(_ live: Bool) {
        guard live != isLive else { return }
        isLive = live
        poll?.cancel()
        if !live {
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
        visible.insert(id)
        if isLive { Task { await tick() } }
    }

    func cardDidDisappear(_ id: String) {
        visible.remove(id)
    }

    func setEnabled(_ enabled: Bool) {
        board.enabled = enabled
        persistBoard()
        if !enabled { setLive(false) }
    }

    func setScrollDirection(_ direction: WidgetScrollDirection) {
        board.scrollDirection = direction
        persistBoard()
    }

    func add(_ id: String) {
        guard !board.slots.contains(where: { $0.id == id }) else { return }
        board.slots.append(WidgetSlot(id: id, span: .compact, settings: .empty))
        persistBoard()
    }

    func remove(_ id: String) {
        board.slots.removeAll { $0.id == id }
        persistBoard()
    }

    func setSpan(_ id: String, span: WidgetSpan) {
        guard let index = board.slots.firstIndex(where: { $0.id == id }) else { return }
        board.slots[index].span = span
        persistBoard()
    }

    func updateSettings(_ id: String, _ edit: (inout WidgetSlotSettings) -> Void) {
        guard let index = board.slots.firstIndex(where: { $0.id == id }) else { return }
        edit(&board.slots[index].settings)
        persistBoard()
    }

    func move(from source: IndexSet, to offset: Int) {
        board.slots.move(fromOffsets: source, toOffset: offset)
        persistBoard()
    }

    func noteScroll(_ offset: CGFloat) {
        let next = Double(offset)
        guard abs(next - board.scrollOffset) > 0.5 else { return }
        board.scrollOffset = next
        persistBoard()
    }

    func noteStrip(offset: CGFloat, viewport: CGFloat, content: CGFloat, persist: Bool) {
        stripOffset = offset
        stripViewport = viewport
        stripContent = content
        if persist { noteScroll(offset) }
    }

    func reload() {
        if let stored = Self.read(WidgetBoard.self, from: boardURL) { board = stored }
        reloadDocuments()
    }

    var widgetsFolder: URL { widgetsDirectory }

    func customWidgetFileNames() -> [String] {
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: widgetsDirectory, includingPropertiesForKeys: nil)) ?? []
        return urls.compactMap { url -> String? in
            let name = url.lastPathComponent
            if name.hasSuffix(".widget.json") {
                return String(name.dropLast(".widget.json".count))
            }
            if name.hasSuffix(".widget.js") {
                return String(name.dropLast(".widget.js".count))
            }
            return nil
        }.sorted()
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

    func deleteCustomWidget(name: String, script: Bool) {
        let suffix = script ? "widget.js" : "widget.json"
        let url = widgetsDirectory.appendingPathComponent("\(name).\(suffix)")
        try? FileManager.default.removeItem(at: url)
        let slotID = script ? "script:\(name)" : "json:\(name)"
        remove(slotID)
        reloadDocuments()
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
        if visible.contains(WidgetKind.system.rawValue) { await refreshSystem() }
        if visible.contains(WidgetKind.storage.rawValue) { refreshVolumesIfNeeded(force: false) }
        if visible.contains(WidgetKind.git.rawValue), lastGit.timeIntervalSinceNow < -15 {
            await refreshGit()
        }
        if visible.contains(WidgetKind.nowPlaying.rawValue) { await refreshNowPlaying() }
        if visible.contains(WidgetKind.weather.rawValue) { refreshWeatherIfStale() }
    }

    private func refreshSystem() async {
        let previous = previousTicks
        let sample = await Task.detached { () -> (CPUTicks?, (used: Double, total: Double)) in
            (SystemSampler.cpuTicks(), SystemSampler.memory())
        }.value
        if let ticks = sample.0 {
            if let previous {
                let fraction = SystemSampler.cpuFraction(from: previous, to: ticks)
                cache.cpu = fraction
                cache.cpuHistory.append(fraction)
                if cache.cpuHistory.count > 24 { cache.cpuHistory.removeFirst(cache.cpuHistory.count - 24) }
            }
            previousTicks = ticks
        }
        cache.memoryUsed = sample.1.used
        cache.memoryTotal = sample.1.total
    }

    private func refreshVolumesIfNeeded(force: Bool) {
        guard force || lastStorage.timeIntervalSinceNow < -10 else { return }
        lastStorage = Date()
        let volumes = VolumeProbe.snapshot()
        cache.volumes = volumes
    }

    private func refreshGit() async {
        lastGit = Date()
        let paths = board.slots.first { $0.id == WidgetKind.git.rawValue }?.settings.gitPaths ?? []
        let cleaned = paths.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        let snapshots = await Task.detached { GitProbe.status(paths: cleaned) }.value
        cache.git = snapshots
    }

    private func refreshNowPlaying() async {
        let snapshot = await Task.detached { NowPlayingProbe.snapshot() }.value
        cache.nowPlaying = snapshot
    }

    private func refreshWeatherIfStale() {
        let place = board.slots.first { $0.id == WidgetKind.weather.rawValue }?.settings.weatherPlace ?? ""
        let stale = cache.weather.map { Date().timeIntervalSince($0.fetchedAt) > 15 * 60 } ?? true
        guard stale, weatherTask == nil else { return }
        let trimmed = place.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        weatherTask = Task { [weak self] in
            let snapshot = await WeatherProbe.fetch(place: trimmed)
            await MainActor.run {
                guard let self else { return }
                if let snapshot { self.cache.weather = snapshot }
                self.weatherTask = nil
                self.persistCache()
            }
        }
    }

    private func persistBoard() {
        Self.write(board, to: boardURL)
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

    private static func write<T: Encodable>(_ value: T, to url: URL) {
        let directory = url.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        guard let data = try? JSONEncoder().encode(value) else { return }
        try? data.write(to: url, options: .atomic)
    }
}
