import Foundation
import Observation

@MainActor
@Observable
final class AgentSession: Identifiable {
    struct Bookmark: Codable, Sendable {
        let id: UUID
        let harness: AgentHarness
        let folder: URL
        let sessionID: String
    }

    struct Server: Equatable, Identifiable {
        let id: UUID
        let name: String
        let command: String
        let arguments: [String]

        var params: [String: Any] {
            ["name": name, "command": command, "args": arguments, "env": []]
        }
    }

    let id: UUID
    let harness: AgentHarness
    private(set) var folder: URL
    private(set) var title: String
    private(set) var output = ""
    private(set) var failure: String?
    private(set) var usage: (used: Int, size: Int)?
    private(set) var permissions: [ACPPermission] = []
    private(set) var servers: [Server] = []
    private(set) var isBusy = false {
        didSet { if oldValue != isBusy { onActivity?() } }
    }
    @ObservationIgnored var onActivity: (() -> Void)?
    private(set) var isConnected = false
    var removingWorktree = false
    private(set) var bookmark: Bookmark?
    @ObservationIgnored var onBookmark: (() -> Void)?
    @ObservationIgnored private var remoteID: String?
    @ObservationIgnored private var connection: ACPTransport?
    @ObservationIgnored private var operation: Task<Void, Never>?
    @ObservationIgnored private var replaying = false
    @ObservationIgnored private var seenToolCalls: Set<String> = []

    init(id: UUID = UUID(), harness: AgentHarness, folder: URL, bookmark: Bookmark? = nil) {
        self.id = id
        self.harness = harness
        self.folder = folder
        self.title = folder.lastPathComponent
        self.bookmark = bookmark
    }

    var status: String {
        if failure != nil { return String(localized: "Failed") }
        if !permissions.isEmpty { return String(localized: "Waiting for approval") }
        if isBusy { return isConnected ? String(localized: "Running") : String(localized: "Starting…") }
        return isConnected ? String(localized: "Ready") : String(localized: "Stopped")
    }

    func start(executable: URL, servers: [Server], worktree: Bool, prompt: String? = nil) {
        guard !isBusy, !removingWorktree, connection == nil, !harness.command.isEmpty,
              !worktree || bookmark == nil else { return }
        let transport = ACPTransport()
        if let prompt { title = String(prompt.prefix(80)) }
        self.servers = servers
        connection = transport
        failure = nil
        seenToolCalls.removeAll()
        isBusy = true
        bind(transport)
        operation = Task {
            do {
                let workspace = try await AgentWorkspace.prepare(folder: folder, worktree: worktree, id: id)
                try Task.checkCancellation()
                folder = workspace
                try transport.start(executable: executable, arguments: harness.arguments, directory: workspace)
                try await open(transport)
                try Task.checkCancellation()
                isConnected = true
                if let prompt { try await turn(prompt, over: transport) }
                finish(transport)
            } catch {
                fail(error.localizedDescription, over: transport)
            }
        }
    }

    func send(_ prompt: String) {
        guard let transport = connection, isConnected, !isBusy else { return }
        isBusy = true
        operation = Task {
            do {
                try await turn(prompt, over: transport)
                finish(transport)
            } catch {
                fail(error.localizedDescription, over: transport)
            }
        }
    }

    private func open(_ transport: ACPTransport) async throws {
        let response = try await transport.request("initialize", [
            "protocolVersion": 1, "clientCapabilities": [String: Any](),
            "clientInfo": [
                "name": "speechcast",
                "version": Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1"
            ]
        ])
        try Task.checkCancellation()
        guard let info = response.objectValue, info["protocolVersion"] == .number(1) else {
            throw ACPTransport.TransportError.invalidMessage
        }
        let capabilities = info["agentCapabilities"]?.objectValue
        let load = capabilities?["loadSession"]?.boolValue == true
        let resume = capabilities?["sessionCapabilities"]?.objectValue?["resume"]?.objectValue != nil
        var params: [String: Any] = ["cwd": folder.path, "mcpServers": servers.map(\.params)]
        if let bookmark {
            guard load || resume else {
                throw ACPTransport.TransportError.remote(String(localized: "This agent cannot resume the session."))
            }
            params["sessionId"] = bookmark.sessionID
            remoteID = bookmark.sessionID
            replaying = load
            if load { output = ""; usage = nil }
            _ = try await transport.request(load ? "session/load" : "session/resume", params)
            replaying = false
        } else {
            let created = try await transport.request("session/new", params)
            try Task.checkCancellation()
            guard let key = created.objectValue?["sessionId"]?.stringValue, !key.isEmpty else {
                throw ACPTransport.TransportError.invalidMessage
            }
            remoteID = key
            if load || resume {
                bookmark = Bookmark(id: id, harness: harness, folder: folder, sessionID: key)
                onBookmark?()
            }
        }
    }

    private func turn(_ text: String, over transport: ACPTransport) async throws {
        guard let remoteID else { throw ACPTransport.TransportError.notRunning }
        append("\n\n› " + text + "\n\n")
        let response = try await transport.request("session/prompt", [
            "sessionId": remoteID, "prompt": [["type": "text", "text": text]]
        ])
        try Task.checkCancellation()
        guard let reason = response.objectValue?["stopReason"]?.stringValue else {
            throw ACPTransport.TransportError.invalidMessage
        }
        if reason != "end_turn" { append("\n[" + reason + "]") }
    }

    private func bind(_ transport: ACPTransport) {
        transport.onExit = { [weak self, weak transport] message in
            guard let self, let transport else { return }
            self.fail(message, over: transport)
        }
        transport.onNotification = { [weak self, weak transport] method, params in
            guard let self, let transport, self.connection === transport, method == "session/update",
                  let key = self.remoteID, let event = ACPEvent.parse(params, sessionID: key) else { return }
            switch event {
            case .agentMessage(_, let block):
                if let text = block.text { self.append(text) }
            case .userMessage(_, let block):
                if self.replaying, let text = block.text { self.append("\n\n› " + text + "\n\n") }
            case .toolCall(let call):
                guard !self.seenToolCalls.contains(call.id) else { return }
                self.seenToolCalls.insert(call.id)
                self.append("\n↳ " + call.title + "\n")
            case .sessionInfo(let info):
                if let title = info.title { self.title = String(title.prefix(160)) }
            case .usage(let usage):
                self.usage = usage.size > 0 ? (usage.used, usage.size) : nil
            default: break
            }
        }
        transport.onRequest = { [weak self, weak transport] id, method, params in
            guard let self, let transport, self.connection === transport else { return }
            do {
                guard method == "session/request_permission" else {
                    try transport.respond(id: id, result: nil)
                    return
                }
                guard let key = self.remoteID, self.isBusy, self.permissions.count < 32,
                      let request = ACPPermission(requestID: id, params: params, sessionID: key),
                      !self.permissions.contains(where: { $0.id == request.id }) else {
                    try transport.respond(id: id, result: Self.cancelled)
                    return
                }
                self.permissions.append(request)
            } catch {
                self.fail(error.localizedDescription, over: transport)
            }
        }
    }

    private static let cancelled = ["outcome": ["outcome": "cancelled"]]

    func answer(_ request: ACPPermission, option: ACPPermission.Option?) {
        guard let transport = connection, permissions.first == request,
              option.map(request.options.contains) ?? true else { return }
        let outcome = option.map { ["outcome": ["outcome": "selected", "optionId": $0.id]] }
        do {
            try transport.respond(id: request.requestID, result: outcome ?? Self.cancelled)
            permissions.removeFirst()
        } catch {
            fail(error.localizedDescription, over: transport)
        }
    }

    private func append(_ text: String) {
        if output.isEmpty { output = String(text.drop(while: { $0.isNewline })) } else { output += text }
        if output.utf8.count > 262_144 {
            var tail = output.utf8.suffix(131_072)
            while let first = tail.first, first & 0xC0 == 0x80 { tail = tail.dropFirst() }
            output = "…\n" + (String(bytes: tail, encoding: .utf8) ?? "")
        }
    }

    private func finish(_ transport: ACPTransport) {
        guard connection === transport else { return }
        for request in permissions { try? transport.respond(id: request.requestID, result: Self.cancelled) }
        permissions.removeAll()
        isBusy = false
        operation = nil
    }

    private func fail(_ message: String, over transport: ACPTransport) {
        guard connection === transport else { return }
        stop()
        failure = message
    }

    func stop() {
        operation?.cancel()
        operation = nil
        for request in permissions { try? connection?.respond(id: request.requestID, result: Self.cancelled) }
        if isBusy, let remoteID { try? connection?.notify("session/cancel", ["sessionId": remoteID]) }
        connection?.close()
        connection = nil
        remoteID = nil
        seenToolCalls.removeAll()
        servers.removeAll()
        permissions.removeAll()
        isBusy = false
        isConnected = false
        replaying = false
    }
}
