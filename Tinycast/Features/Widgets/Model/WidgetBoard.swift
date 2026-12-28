import Foundation

/// A separate lock file survives atomic replacement of the board itself.
enum WidgetBoardFileLock {
    static func acquire(for boardURL: URL) -> Int32? {
        let directory = boardURL.deletingLastPathComponent()
        do { try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true) }
        catch { return nil }
        let lockURL = boardURL.appendingPathExtension("lock")
        let descriptor = open(lockURL.path, O_CREAT | O_RDWR, S_IRUSR | S_IWUSR)
        guard descriptor >= 0 else { return nil }
        while flock(descriptor, LOCK_EX) != 0 {
            if errno == EINTR { continue }
            close(descriptor)
            return nil
        }
        return descriptor
    }

    static func release(_ descriptor: Int32) {
        flock(descriptor, LOCK_UN)
        close(descriptor)
    }
}

/// Built-in carousel cards. Raw values are the persisted slot ids.
enum WidgetKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case speech
    case clipboard
    case calendar
    case system
    case storage
    case notes
    case focus
    case nowPlaying
    case weather
    case worldClock
    case git
    case localPorts
    case projectCleaner
    case translator
    case ocrCapture
    case browserTabs
    case endpoints
    case kubernetes
    case docker
    case ssh
    case cicd
    case aiSessions
    case aiUsage
    case quicklinks
    case snippets
    case favorites

    var id: String { rawValue }

    var title: String {
        switch self {
        case .speech: String(localized: "Speech")
        case .clipboard: String(localized: "Clipboard")
        case .calendar: String(localized: "Calendar")
        case .system: String(localized: "System")
        case .storage: String(localized: "Storage")
        case .notes: String(localized: "Notes")
        case .focus: String(localized: "Focus")
        case .nowPlaying: String(localized: "Now Playing")
        case .weather: String(localized: "Weather")
        case .worldClock: String(localized: "World Clock")
        case .git: String(localized: "Git")
        case .localPorts: String(localized: "Local Ports")
        case .projectCleaner: String(localized: "Project Cleaner")
        case .translator: String(localized: "Translator")
        case .ocrCapture: String(localized: "OCR Capture")
        case .browserTabs: String(localized: "Browser Tabs")
        case .endpoints: String(localized: "Endpoints")
        case .kubernetes: String(localized: "Kubernetes")
        case .docker: String(localized: "Docker")
        case .ssh: String(localized: "SSH")
        case .cicd: String(localized: "CI/CD")
        case .aiSessions: String(localized: "AI Sessions")
        case .aiUsage: String(localized: "AI Usage")
        case .quicklinks: String(localized: "Quicklinks")
        case .snippets: String(localized: "Snippets")
        case .favorites: String(localized: "Favorites")
        }
    }

    var symbol: String {
        switch self {
        case .speech: "waveform"
        case .clipboard: "doc.on.clipboard"
        case .calendar: "calendar"
        case .system: "gauge.with.dots.needle.67percent"
        case .storage: "internaldrive"
        case .notes: "note.text"
        case .focus: "timer"
        case .nowPlaying: "music.note"
        case .weather: "cloud.sun"
        case .worldClock: "globe"
        case .git: "arrow.triangle.branch"
        case .localPorts: "network"
        case .projectCleaner: "folder.badge.gearshape"
        case .translator: "translate"
        case .ocrCapture: "text.viewfinder"
        case .browserTabs: "safari"
        case .endpoints: "network"
        case .kubernetes: "shippingbox"
        case .docker: "shippingbox.fill"
        case .ssh: "terminal"
        case .cicd: "arrow.triangle.branch"
        case .aiSessions: "bubble.left.and.bubble.right"
        case .aiUsage: "chart.bar"
        case .quicklinks: "link"
        case .snippets: "text.quote"
        case .favorites: "star"
        }
    }

    /// Shown under the search field until the person changes the strip.
    static let defaults: [WidgetKind] = [.speech, .clipboard, .calendar, .system]
}

enum WidgetSpan: String, Codable, CaseIterable, Sendable {
    case compact
    case wide

    var title: String {
        switch self {
        case .compact: String(localized: "Compact")
        case .wide: String(localized: "Wide")
        }
    }
}

enum WidgetScrollDirection: String, Codable, CaseIterable, Sendable {
    case horizontal, vertical
}

enum WidgetHeader: String, Codable, Sendable {
    case title, icon
}

enum WidgetDoubleClickAction: String, Codable, Sendable {
    case expand, settings, url
}

enum WidgetForecast: String, Codable, Sendable {
    case threeDays, fiveDays, hourly
}

/// Per-card options. Empty fields mean "use the feature's own store".
struct WidgetSlotSettings: Codable, Equatable, Sendable {
    var gitPaths: [String]
    var weatherPlace: String
    var weatherForecast: WidgetForecast?
    var weatherFahrenheit: Bool?
    var weatherRefreshInterval: Int?
    var endpointRefreshInterval: Int?
    var doubleClickAction: WidgetDoubleClickAction?
    var doubleClickURL: String?
    var timeZoneIdentifier: String?
    var showSwap: Bool?
    var showBattery: Bool?
    var showCPU: Bool?
    var showRAM: Bool?
    var showNetwork: Bool?
    var showDisk: Bool?
    var header: WidgetHeader?
    var itemLimit: Int?
    var focusMinutes: Int
    var focusPomodoro: Bool?
    var focusBreakMinutes: Int?
    /// Note ids pinned on this card. Notes itself has no pin field.
    var pinnedNoteIDs: [String]
    /// Older boards omit this and keep the dictation action.
    var speechRuntimeOnly: Bool?
    var expandedSlots: Int?
    var profileName: String?
    var jsonProfile: String?
    var endpointURL: String?
    var kubernetes: WidgetKubernetesProfile?
    var kubernetesResource: WidgetKubernetesResource?
    var dockerContext: String?
    var dockerResource: WidgetDockerResource?
    var sshHost: String?
    var sshUser: String?
    var sshPort: Int?
    var sshFavorites: [String]?
    var sshTerminalBundleID: String?
    var translationSource: String?
    var translationTarget: String?
    var ciProvider: WidgetCIProvider?
    var ciURL: String?
    var ciCredentialID: UUID?
    var ciCredentialOrigin: String?
    var ciCredentialRevision: UUID?

    static let empty = WidgetSlotSettings(
        gitPaths: [], weatherPlace: "", focusMinutes: 25, pinnedNoteIDs: [])

    var showsCPU: Bool { showCPU ?? true }
    var showsRAM: Bool { showRAM ?? true }
    var showsNetwork: Bool { showNetwork ?? true }
    var showsDisk: Bool { showDisk ?? true }

    var hasVisibleMetric: Bool { showsCPU || showsRAM || showsNetwork || showsDisk }

    var clampedFocusMinutes: Int { min(240, max(5, focusMinutes)) }
    var clampedBreakMinutes: Int { min(60, max(1, focusBreakMinutes ?? 5)) }

    private func fields() throws -> [String: Any] {
        let data = try JSONEncoder().encode(self)
        return try JSONSerialization.jsonObject(with: data) as? [String: Any] ?? [:]
    }

    private static let protectedFields = ["ciCredentialID", "ciCredentialOrigin", "ciCredentialRevision"]

    func editableJSON() throws -> String {
        var values = try fields()
        for key in Self.protectedFields { values[key] = nil }
        for (key, value) in try Self.empty.fields() where (values[key] as? NSObject)?.isEqual(value) == true {
            values[key] = nil
        }
        let data = try JSONSerialization.data(
            withJSONObject: values, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        guard let json = String(data: data, encoding: .utf8) else { throw CocoaError(.fileReadInapplicableStringEncoding) }
        return json
    }

    func replacingJSON(_ text: String) throws -> Self? {
        guard let input = try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any],
              Self.protectedFields.allSatisfy({ input[$0] == nil }) else { return nil }
        var values = try Self.empty.fields().merging(input) { _, value in value }
        let current = try fields()
        for key in Self.protectedFields { values[key] = current[key] }
        let data = try JSONSerialization.data(withJSONObject: values)
        let result = try JSONDecoder().decode(Self.self, from: data)
        guard result.hasVisibleMetric, (1...6).contains(result.itemLimit ?? 1),
              (2...3).contains(result.expandedSlots ?? 2),
              try Set(result.fields().keys) == Set(values.keys) else { return nil }
        return result
    }

    func hasSameCICredentialState(as other: WidgetSlotSettings) -> Bool {
        ciURL == other.ciURL && ciProvider == other.ciProvider
            && hasSameCISecret(as: other)
    }

    func hasSameCISecret(as other: WidgetSlotSettings) -> Bool {
        ciCredentialID == other.ciCredentialID && ciCredentialOrigin == other.ciCredentialOrigin
            && ciCredentialRevision == other.ciCredentialRevision
    }
}

struct WidgetSlot: Codable, Equatable, Identifiable, Sendable {
    var id: String
    var span: WidgetSpan
    var settings: WidgetSlotSettings
    /// Older slots use their id as their source; copies get a distinct identity.
    var sourceID: String?

    var source: String { sourceID ?? id }
    var expandedSlots: Int { span == .wide || settings.expandedSlots == 3 ? 3 : 2 }

    /// Decides whether removal needs a confirmation before user-entered values are lost.
    var hasUserSettings: Bool { settings != .empty }

    func duplicate() -> WidgetSlot {
        var copySettings = settings
        // The new profile must opt in to its own credential.
        copySettings.ciCredentialID = nil
        copySettings.ciCredentialOrigin = nil
        copySettings.ciCredentialRevision = nil
        return WidgetSlot(id: UUID().uuidString, span: span, settings: copySettings, sourceID: source)
    }

    static func builtin(_ kind: WidgetKind, span: WidgetSpan = .compact) -> WidgetSlot {
        WidgetSlot(id: kind.rawValue, span: span, settings: .empty)
    }
}

struct WidgetTransfer: Codable, Sendable {
    var version = 1
    var slots: [WidgetSlot]

    init(slots: [WidgetSlot]) {
        self.slots = slots.map { $0.transferCopy() }
    }

    var safeSlots: [WidgetSlot] {
        guard version == 1, slots.count <= 100 else { return [] }
        return slots.compactMap { slot in
            let source = slot.source
            let custom = WidgetID.jsonName(source) ?? WidgetID.scriptName(source)
            let safeCustom = custom.map {
                !$0.isEmpty && $0 != "." && $0 != ".." &&
                    $0.range(of: #"^[A-Za-z0-9._-]+$"#, options: .regularExpression) != nil
            } ?? false
            guard WidgetID.builtin(source) != nil || safeCustom else { return nil }
            return slot.transferCopy()
        }
    }
}

extension WidgetSlot {
    func transferCopy() -> WidgetSlot {
        var copy = duplicate()
        copy.settings.gitPaths = []
        copy.settings.kubernetes = nil
        copy.settings.ciURL = nil
        if WidgetEndpointAddress.parse(copy.settings.endpointURL) == nil { copy.settings.endpointURL = nil }
        if let text = copy.settings.doubleClickURL,
           let url = WidgetEndpointAddress.parse(text), url.scheme?.lowercased() == "https" {
            copy.settings.doubleClickURL = url.absoluteString
        } else {
            copy.settings.doubleClickURL = nil
        }
        return copy
    }
}

struct WidgetProfile: Codable, Equatable, Identifiable, Sendable {
    let id: UUID
    var name: String
    var appID: String
    var hidden: Set<String>
}

struct WidgetBoard: Codable, Equatable, Sendable {
    var enabled: Bool
    var slots: [WidgetSlot]
    /// Horizontal content offset, restored when the strip comes back.
    var scrollOffset: Double
    /// Missing in older boards; horizontal remains the default.
    var scrollDirection: WidgetScrollDirection?
    var rows: Int?
    var profiles: [WidgetProfile]?
    var selectedProfile: UUID?
    // nil disables restoration. An empty set remembers that every card was collapsed.
    var savedExpandedIDs: Set<String>?

    mutating func toggleSavedExpansion(_ id: String) {
        guard slot(id) != nil, var expanded = savedExpandedIDs else { return }
        if !expanded.insert(id).inserted { expanded.remove(id) }
        savedExpandedIDs = expanded
    }

    var rowCount: Int { rows == 2 ? 2 : 1 }

    func profile(for appID: String?) -> WidgetProfile? {
        if let appID, !appID.isEmpty, let match = profiles?.first(where: { $0.appID == appID }) {
            return match
        }
        return profiles?.first { $0.id == selectedProfile }
    }

    static let standard = WidgetBoard(
        enabled: true,
        slots: WidgetKind.defaults.map { .builtin($0) },
        scrollOffset: 0)

    func slot(_ id: String) -> WidgetSlot? { slots.first { $0.id == id } }
}

/// Connection selection belongs to a widget instance and never alters kubectl's current context.
struct WidgetKubernetesProfile: Codable, Equatable, Sendable {
    struct Context: Codable, Equatable, Hashable, Sendable {
        let kubeconfig: String
        let name: String
        let namespace: String
        let workload: String?
    }

    var kubeconfig: String
    var context: String
    var namespace: String
    var workload: String?
    var refreshInterval: Int?
    var savedContexts: [Context]?

    var current: Context {
        Context(kubeconfig: kubeconfig, name: context, namespace: namespace, workload: workload)
    }

    mutating func saveContext() {
        guard WidgetKubernetesQuery.pods.arguments(profile: self) != nil else { return }
        var saved = savedContexts ?? []
        if let index = saved.firstIndex(where: { $0.kubeconfig == kubeconfig && $0.name == context }) {
            saved[index] = current
        } else {
            saved.append(current)
        }
        savedContexts = saved
    }

    mutating func select(_ target: Context) {
        guard savedContexts?.contains(target) == true else { return }
        if savedContexts?.contains(where: { $0.name == context && $0.kubeconfig == kubeconfig }) == true {
            if target.name == context && target.kubeconfig == kubeconfig { return }
            saveContext()
        }
        kubeconfig = target.kubeconfig
        context = target.name
        namespace = target.namespace
        workload = target.workload
    }
}

enum WidgetKubernetesResource: String, Codable, CaseIterable, Sendable {
    case pods, deployments, services, metrics, events

    var query: WidgetKubernetesQuery {
        switch self {
        case .pods: .pods
        case .deployments: .deployments
        case .services: .services
        case .metrics: .metrics
        case .events: .events
        }
    }

    var title: String {
        switch self {
        case .pods: String(localized: "Pods")
        case .deployments: String(localized: "Deployments")
        case .services: String(localized: "Services")
        case .metrics: String(localized: "Metrics")
        case .events: String(localized: "Events")
        }
    }
}

enum WidgetDockerResource: String, Codable, CaseIterable, Sendable {
    case containers, images, metrics

    var title: String {
        switch self {
        case .containers: String(localized: "Containers")
        case .images: String(localized: "Images")
        case .metrics: String(localized: "Metrics")
        }
    }

    func arguments(context: String) -> [String]? {
        let context = context.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !context.isEmpty, !context.contains("\n"), !context.contains("\0") else { return nil }
        let base = ["--context=\(context)"]
        switch self {
        case .containers: return base + ["ps", "--all", "--format", "{{json .}}"]
        case .images: return base + ["image", "ls", "--format", "{{json .}}"]
        case .metrics: return base + ["stats", "--no-stream", "--format", "{{json .}}"]
        }
    }
}

/// The host constructs every kubectl command; user input is never a command or shell fragment.
enum WidgetKubernetesQuery: Equatable, Sendable {
    case contexts, namespaces, pods, deployments, services, metrics, events
    case logs(pod: String)

    func arguments(profile: WidgetKubernetesProfile) -> [String]? {
        let config = (profile.kubeconfig as NSString).expandingTildeInPath
        guard config.hasPrefix("/"), !config.contains("\n"), !config.contains("\0") else { return nil }
        let base = ["--kubeconfig=\(config)"]
        if self == .contexts { return base + ["config", "get-contexts", "-o", "name"] }
        let context = profile.context.trimmingCharacters(in: .whitespacesAndNewlines)
        let namespace = profile.namespace.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !context.isEmpty, !context.contains("\n"), !context.contains("\0") else { return nil }
        if self == .namespaces {
            return base + ["--context=\(context)", "--request-timeout=8s", "get", "namespaces", "-o", "json", "--chunk-size=100"]
        }
        guard Self.isResourceName(namespace) else { return nil }
        let scoped = base + ["--context=\(context)", "--namespace=\(namespace)", "--request-timeout=8s"]
        switch self {
        case .contexts: return nil
        case .namespaces: return nil
        case .pods: return scoped + ["get", "pods", "-o", "json", "--chunk-size=100"]
        case .deployments: return scoped + ["get", "deployments", "-o", "json", "--chunk-size=100"]
        case .services: return scoped + ["get", "services", "-o", "json", "--chunk-size=100"]
        case .metrics: return scoped + ["top", "pods", "--no-headers"]
        case .events: return scoped + ["get", "events", "-o", "json", "--chunk-size=100"]
        case .logs(let pod):
            guard Self.isResourceName(pod) else { return nil }
            return scoped + ["logs", pod, "--tail=50", "--limit-bytes=16384"]
        }
    }

    private static func isResourceName(_ value: String) -> Bool {
        guard !value.isEmpty, value.count <= 253, let first = value.utf8.first, let last = value.utf8.last,
              Self.isASCIIAlphanumeric(first), Self.isASCIIAlphanumeric(last) else { return false }
        return value.utf8.allSatisfy { Self.isASCIIAlphanumeric($0) || $0 == 45 || $0 == 46 }
    }

    private static func isASCIIAlphanumeric(_ byte: UInt8) -> Bool {
        (byte >= 97 && byte <= 122) || (byte >= 48 && byte <= 57)
    }
}

enum WidgetCIProvider: String, Codable, CaseIterable, Sendable {
    case github, gitlab
    var title: String { self == .github ? "GitHub Actions" : "GitLab CI/CD" }
}

/// CI credentials are bound to an origin; HTTP is allowed only on loopback for local servers.
enum WidgetCIAddress {
    static func parse(_ raw: String?) -> URL? {
        guard let raw, let parts = URLComponents(string: raw.trimmingCharacters(in: .whitespacesAndNewlines)),
              let scheme = parts.scheme?.lowercased(), let host = parts.host?.lowercased(), !host.isEmpty,
              parts.user == nil, parts.password == nil, parts.query == nil, parts.fragment == nil,
              scheme == "https" || (scheme == "http" && ["localhost", "127.0.0.1", "::1"].contains(host))
        else { return nil }
        return parts.url
    }

    static func credentialMatches(_ url: URL, recorded: String?, protected: String?) -> Bool {
        guard let actual = origin(url), let recorded, let protected else { return false }
        return actual == recorded && actual == protected
    }

    static func origin(_ url: URL) -> String? {
        guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let scheme = parts.scheme?.lowercased(), let host = parts.host?.lowercased() else { return nil }
        let port = parts.port ?? (scheme == "https" ? 443 : 80)
        return "\(scheme)://\(host):\(port)"
    }
}

enum WidgetCIState: Sendable {
    case success, failure, running, waiting, cancelled, unknown

    init(status: String) {
        switch status.lowercased() {
        case "success": self = .success
        case "failure", "failed", "timed_out", "action_required": self = .failure
        case "in_progress", "running": self = .running
        case "queued", "pending", "waiting", "created", "requested": self = .waiting
        case "cancelled", "canceled", "skipped": self = .cancelled
        default: self = .unknown
        }
    }

    var title: String {
        switch self {
        case .success: String(localized: "Succeeded")
        case .failure: String(localized: "Failed")
        case .running: String(localized: "Running")
        case .waiting: String(localized: "Waiting")
        case .cancelled: String(localized: "Cancelled")
        case .unknown: String(localized: "Unknown")
        }
    }
}

struct WidgetCIRun: Identifiable, Equatable, Sendable {
    var id: String
    var title: String
    var status: String
    var url: URL?
    var state: WidgetCIState { WidgetCIState(status: status) }
}

/// The API formats differ, but both render through the same native list components.
enum WidgetCIParser {
    static func runs(_ data: Data, provider: WidgetCIProvider) -> [WidgetCIRun]? {
        guard let json = try? JSONSerialization.jsonObject(with: data) else { return nil }
        let entries: [[String: Any]]
        switch provider {
        case .github:
            guard let object = json as? [String: Any], let runs = object["workflow_runs"] as? [[String: Any]] else { return nil }
            entries = runs
        case .gitlab:
            guard let runs = json as? [[String: Any]] else { return nil }
            entries = runs
        }
        return entries.prefix(20).compactMap { item in
            guard let identifier = item["id"] as? NSNumber, let rawStatus = item["status"] as? String else { return nil }
            let status = (item["conclusion"] as? String) ?? rawStatus
            let title = (item["name"] as? String) ?? (item["ref"] as? String) ?? "#\(identifier.stringValue)"
            let rawURL = (item["html_url"] as? String) ?? (item["web_url"] as? String)
            return WidgetCIRun(id: identifier.stringValue, title: title, status: status,
                               url: JSONWidgetAction.webURL(rawURL))
        }
    }
}

/// Only an address is passed to the registered SSH URL handler, never a shell command.
enum WidgetSSHAddress {
    static func url(host: String?, user: String?, port: Int?) -> URL? {
        guard let host = host?.trimmingCharacters(in: .whitespacesAndNewlines),
              !host.isEmpty, host.count <= 253, !host.hasPrefix("-"),
              host.unicodeScalars.allSatisfy({ scalar in
                  scalar.isASCII && (CharacterSet.alphanumerics.contains(scalar)
                      || ".-_:".unicodeScalars.contains(scalar))
              }) else { return nil }
        let username = user?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard username.count <= 128, !username.hasPrefix("-"),
              username.unicodeScalars.allSatisfy({ scalar in
                  scalar.isASCII && (CharacterSet.alphanumerics.contains(scalar)
                      || "._-".unicodeScalars.contains(scalar))
              }), (1...65535).contains(port ?? 22) else { return nil }
        var components = URLComponents()
        components.scheme = "ssh"
        components.host = host
        components.user = username.isEmpty ? nil : username
        components.port = port
        return components.url
    }
}

/// Endpoint addresses are explicit HTTP(S) URLs without embedded credentials.
enum WidgetEndpointAddress {
    static func parse(_ raw: String?) -> URL? {
        guard let raw, let parts = URLComponents(string: raw.trimmingCharacters(in: .whitespacesAndNewlines)),
              let scheme = parts.scheme?.lowercased(), ["http", "https"].contains(scheme),
              let host = parts.host, !host.isEmpty, parts.user == nil, parts.password == nil else { return nil }
        return parts.url
    }
}

enum WidgetID {
    static func builtin(_ id: String) -> WidgetKind? { WidgetKind(rawValue: id) }
    static func jsonName(_ id: String) -> String? { suffix(id, prefix: "json:") }
    static func scriptName(_ id: String) -> String? { suffix(id, prefix: "script:") }
    static func extensionWidget(_ id: String) -> (extensionName: String, widget: String)? {
        guard let rest = suffix(id, prefix: "ext:") else { return nil }
        let parts = rest.split(separator: "/", maxSplits: 1).map(String.init)
        guard parts.count == 2 else { return nil }
        return (parts[0], parts[1])
    }

    private static func suffix(_ id: String, prefix: String) -> String? {
        guard id.hasPrefix(prefix) else { return nil }
        let name = String(id.dropFirst(prefix.count))
        return name.isEmpty ? nil : name
    }
}

/// A user-authored widget file in the widgets folder and the board slot that shows it.
struct WidgetCustomFile: Equatable, Identifiable, Sendable {
    var name: String
    var script: Bool

    var id: String { slotID }
    var slotID: String { (script ? "script:" : "json:") + name }
    var fileName: String { "\(name).widget.\(script ? "js" : "json")" }
}

/// Point snapping for the strip. The last legal offset may sit between cards when the tail is short.
enum WidgetLayout {
    static func snap(
        offset: CGFloat, widths: [CGFloat], gap: CGFloat, viewport: CGFloat, inset: CGFloat = 0
    ) -> CGFloat {
        guard !widths.isEmpty, viewport > 0 else { return 0 }
        var starts: [CGFloat] = []
        var cursor: CGFloat = 0
        for width in widths {
            starts.append(cursor)
            cursor += width + gap
        }
        let content = max(0, cursor - gap) + inset * 2
        let maxOffset = max(0, content - viewport)
        let clamped = min(max(0, offset), maxOffset)
        starts.append(maxOffset)
        let nearest = starts.min { abs($0 - clamped) < abs($1 - clamped) } ?? 0
        return min(nearest, maxOffset)
    }

    static func step(
        offset: CGFloat, widths: [CGFloat], gap: CGFloat, viewport: CGFloat, inset: CGFloat, forward: Bool
    ) -> CGFloat {
        guard !widths.isEmpty, viewport > 0 else { return 0 }
        let content = widths.reduce(0, +) + gap * CGFloat(max(0, widths.count - 1)) + inset * 2
        let limit = max(0, content - viewport)
        var cursor: CGFloat = 0
        var targets: [CGFloat] = [0]
        for width in widths.dropLast() {
            cursor += width + gap
            targets.append(min(cursor, limit))
        }
        targets.append(limit)
        if forward { return targets.first(where: { $0 > offset + 0.5 }) ?? limit }
        return targets.reversed().first(where: { $0 < offset - 0.5 }) ?? 0
    }

    static func needsNavigation(columns: [[WidgetSlot]], expandedIDs: Set<String>) -> Bool {
        var units = 0
        for column in columns {
            units += column.map { slot in
                expandedIDs.contains(slot.id) ? slot.expandedSlots : (slot.span == .wide ? 2 : 1)
            }.max() ?? 0
            if units > 4 { return true }
        }
        return false
    }

    static func width(of slot: WidgetSlot, expanded: Bool, unit: CGFloat, gap: CGFloat) -> CGFloat {
        guard expanded else { return cardWidth(span: slot.span, unit: unit, gap: gap) }
        return CGFloat(slot.expandedSlots) * (unit + gap) - gap
    }

    static func cardWidth(span: WidgetSpan, unit: CGFloat, gap: CGFloat) -> CGFloat {
        span == .wide ? unit * 2 + gap : unit
    }
}

/// Declarative widget content; presentation is supplied by the host.
struct JSONWidgetDocument: Codable, Equatable, Sendable {
    var schemaVersion: Int
    var template: String
    var title: String
    var subtitle: String?
    /// Absent on a status card.
    var items: [JSONWidgetItem]?
    var symbol: String?
    var value: String?
    var unit: String?
    var progress: Double?
    var samples: [Double]?
    var image: String?
    var targetDate: String?
    var url: String?
    var appBundleID: String?
    var expanded: JSONWidgetDetails?
    var profiles: [String: JSONWidgetProfile]?

    static let supportedTemplates: Set<String> = [
        "status", "list", "stats", "chart", "media", "timer", "controls"
    ]

    var unsupportedReason: String? {
        guard schemaVersion == 1 else {
            return String(localized: "Unsupported widget schema \(schemaVersion). This host reads schema 1.")
        }
        guard Self.supportedTemplates.contains(template) else {
            return String(
                localized: "Unsupported widget template “\(template)”.")
        }
        if let detailTemplate = expanded?.template, !Self.supportedTemplates.contains(detailTemplate) {
            return String(localized: "Unsupported widget template “\(detailTemplate)”.")
        }
        for profile in profiles?.values ?? Dictionary<String, JSONWidgetProfile>().values {
            for candidate in [profile.compact?.template, profile.expanded?.template].compactMap({ $0 }) {
                if !Self.supportedTemplates.contains(candidate) {
                    return String(localized: "Unsupported widget template “\(candidate)”.")
                }
            }
        }
        return nil
    }
}

struct JSONWidgetProfile: Codable, Equatable, Sendable {
    var compact: JSONWidgetDetails?
    var expanded: JSONWidgetDetails?
}

struct JSONWidgetDetails: Codable, Equatable, Sendable {
    var template: String?
    var subtitle: String?
    var items: [JSONWidgetItem]?
    var value: String?
    var unit: String?
    var progress: Double?
    var samples: [Double]?
    var image: String?
    var targetDate: String?
    var url: String?
    var appBundleID: String?
}

extension JSONWidgetDocument {
    func resolved(profile name: String?) -> JSONWidgetDocument {
        guard let name, let profile = profiles?[name] else { return self }
        var result = self
        if let compact = profile.compact { result.apply(compact) }
        result.expanded = profile.expanded ?? expanded
        return result
    }

    var detailDocument: JSONWidgetDocument {
        guard let expanded else { return self }
        var result = self
        result.apply(expanded)
        result.expanded = nil
        return result
    }

    private mutating func apply(_ details: JSONWidgetDetails) {
        template = details.template ?? template
        subtitle = details.subtitle ?? subtitle
        items = details.items ?? items
        value = details.value ?? value
        unit = details.unit ?? unit
        progress = details.progress ?? progress
        samples = details.samples ?? samples
        image = details.image ?? image
        targetDate = details.targetDate ?? targetDate
        url = details.url ?? url
        appBundleID = details.appBundleID ?? appBundleID
    }
}

struct JSONWidgetItem: Codable, Equatable, Sendable {
    var id: String?
    var title: String
    var subtitle: String?
    var symbol: String?
    var url: String?
    var appBundleID: String?
    var isOn: Bool?
    var onURL: String?
    var offURL: String?
}

enum JSONWidgetAction {
    static func webURL(_ raw: String?) -> URL? {
        guard let raw, let url = URL(string: raw),
            ["http", "https"].contains(url.scheme?.lowercased() ?? ""), url.host != nil
        else { return nil }
        return url
    }
}
