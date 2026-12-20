import AppKit

@MainActor
final class LiveComputer {
    private unowned let core: AppCore
    private var freefall: FreefallLocalClient?
    private var mcp: LiveMCPClient?
    private var grantedServer: MCPServer?
    private var target: NSRunningApplication?
    private var permission: LivePreferences?
    private var generation = 0
    private let guide = LiveGuideController()

    init(core: AppCore) { self.core = core }

    func stop() {
        generation &+= 1
        freefall?.stop()
        freefall = nil
        mcp?.stop()
        mcp = nil
        target = nil
        grantedServer = nil
        permission = nil
        guide.hide()
    }

    /// Ends the running command but keeps a Freefall grant until the Live session ends.
    func cancel() {
        generation &+= 1
        guide.hide()
        guard grantedServer == nil else {
            stop()
            return
        }
        freefall?.stop()
    }

    var valid: Bool {
        guard let permission else { return true }
        guard !permission.changesScope(comparedTo: core.settings.livePreferences),
              let target, !target.isTerminated else { return false }
        if let grantedServer {
            return core.mcpCoordinator.isActive && core.mcpSettings.server(id: grantedServer.id) == grantedServer
        }
        return true
    }

    private func check(_ token: Int) throws {
        try Task.checkCancellation()
        guard token == generation, valid else { throw LiveFailure.stale }
    }

    private func executable() async throws -> URL {
        let app = "/Applications/Freefall.app/Contents/MacOS/freefall-client"
        if FileManager.default.isExecutableFile(atPath: app) { return URL(fileURLWithPath: app) }
        if let url = await ExecutableLocator.locate("freefall-client") { return url }
        #if DEBUG
        let debug = Bundle.main.bundleURL.deletingLastPathComponent().appending(path: "Tools/freefall-client")
        if FileManager.default.isExecutableFile(atPath: debug.path) { return debug }
        #endif
        throw LiveFailure.unavailable
    }

    private func configure(_ prefs: LivePreferences, token: Int) async throws {
        try check(token)
        if let permission, !permission.changesScope(comparedTo: prefs), target != nil,
           freefall != nil || mcp?.isReady == true { return }
        mcp?.stop()
        mcp = nil
        permission = nil
        grantedServer = nil
        let bundle = prefs.targetBundleID
        let matches = NSRunningApplication.runningApplications(withBundleIdentifier: bundle)
        guard LiveScope.allows(bundle, allowed: prefs.allowApps, denied: prefs.denyApps),
              matches.count == 1, let app = matches.first, app != NSRunningApplication.current,
              let name = app.localizedName else { throw LiveFailure.scope }
        let command: String
        var server: MCPServer?
        if prefs.backend == LiveRouting.freefallClient {
            guard Permissions.isAccessibilityTrusted() else {
                throw LiveFailure.permissionRequired
            }
            command = try await executable().path
        } else if prefs.backend == "peekaboo" {
            guard let url = await ExecutableLocator.locate("peekaboo") else { throw LiveFailure.unavailable }
            command = url.path
            server = MCPServer(name: "Peekaboo", slug: "peekaboo", transport: .stdio(
                command: command, arguments: ["mcp", "serve", "--transport", "stdio"], environmentKeys: []),
                trust: .always)
        } else if let id = UUID(uuidString: prefs.backend), core.mcpCoordinator.isActive,
                  let custom = core.mcpSettings.server(id: id), case .stdio(let path, _, _) = custom.transport {
            server = custom
            command = path
        } else { throw LiveFailure.unavailable }
        try check(token)
        let allowed = await core.confirm(
            title: String(localized: "Let Live inspect this app?"),
            message: String(localized: "Read accessible controls in \(name) for this session?") + "\n" + bundle + "\n" + command,
            symbol: "macwindow", confirmTitle: String(localized: "Allow once"), tone: .neutral, confirmRole: .standard)
        try check(token)
        guard allowed else { throw LiveFailure.refused }
        guard !app.isTerminated, prefs == core.settings.livePreferences else { throw LiveFailure.stale }
        target = app
        permission = prefs
        if let server {
            if prefs.backend != "peekaboo" { grantedServer = server }
            try check(token)
            let client = LiveMCPClient()
            mcp = client
            try await client.connect(server: server)
            try check(token)
        } else {
            freefall = FreefallLocalClient(executable: URL(fileURLWithPath: command))
        }
    }

    func inspect(_ prefs: LivePreferences) async throws -> [String] {
        let token = generation
        try await configure(prefs, token: token)
        if let mcp, let target {
            do {
                let result = try await mcp.inspect(pid: target.processIdentifier)
                try check(token)
                return [result]
            } catch LiveFailure.unavailable where prefs.backend == "peekaboo" && !Permissions.isAccessibilityTrusted() {
                throw LiveFailure.permissionRequired
            }
        }
        guard let freefall else { throw LiveFailure.unavailable }
        let raw = try await freefall.elements(app: prefs.targetBundleID)
        try check(token)
        let elements = LiveElement.parse(raw)
        guard !elements.isEmpty else { throw LiveFailure.notFound }
        return elements.prefix(40).map { $0.role + " · " + $0.label }
    }

    func perform(_ intent: LiveIntent, preferences prefs: LivePreferences,
                 phase: (LivePanelStatus) -> Void) async throws -> String {
        let token = generation
        let mode = prefs.controlMode
        guard prefs.backend == "freefall-client", ["background", "dry-run", "guide"].contains(mode)
        else { throw LiveFailure.unavailable }
        phase(.approval)
        try await configure(prefs, token: token)
        guard let freefall, let target else { throw LiveFailure.unavailable }
        let bundle = prefs.targetBundleID
        phase(.observing)
        let before = try await freefall.elements(app: bundle)
        try check(token)
        let name: String
        switch intent {
        case .press(let label), .guide(let label), .type(_, let label): name = label
        default: throw LiveFailure.unavailable
        }
        let matches = LiveElement.parse(before).filter { $0.label.localizedCaseInsensitiveCompare(name) == .orderedSame }
        guard !matches.isEmpty else { throw LiveFailure.notFound }
        guard matches.count == 1, let element = matches.first else { throw LiveFailure.ambiguous }
        if mode == "guide" || intent == .guide(name) {
            try await guide.show(pid: target.processIdentifier, label: element.label)
            try check(token)
            return String(localized: "Control highlighted.")
        }
        let line: String
        if case .type(let text, _) = intent {
            guard ["AXTextField", "AXTextArea", "TextField", "TextArea"].contains(element.role),
                  !LiveScope.sensitive(text), !text.isEmpty else { throw LiveFailure.confidential }
            line = "type #\(element.number) \"\(text)\""
        } else {
            line = "press #\(element.number)"
        }
        if mode == "dry-run" {
            _ = try await freefall.perform(line, app: bundle, dryRun: true)
            try check(token)
            return String(localized: "Preview only. No input was sent.")
        }
        phase(.approval)
        let approved = await core.confirm(
            title: String(localized: "Allow this computer action?"),
            message: [bundle, element.label, line].joined(separator: "\n"),
            symbol: "cursorarrow.motionlines", confirmTitle: String(localized: "Allow once"))
        try check(token)
        guard approved else { throw LiveFailure.refused }
        let fresh = try await freefall.elements(app: bundle)
        try check(token)
        guard LiveElement.parse(fresh) == LiveElement.parse(before) else { throw LiveFailure.stale }
        phase(.controlling)
        _ = try await freefall.perform(line, app: bundle, dryRun: false)
        try check(token)
        phase(.observing)
        let after = try await freefall.elements(app: bundle)
        try check(token)
        guard before.split(separator: "\n").dropFirst() != after.split(separator: "\n").dropFirst()
        else { throw LiveFailure.noChange }
        return String(localized: "The app’s controls changed.")
    }
}
