import Foundation
import Observation

@MainActor
@Observable
final class AgentSession: Identifiable {
    enum Failure: LocalizedError {
        case cannotReconnect
        case sessionMissing
        case modeUnavailable

        var errorDescription: String? {
            switch self {
            case .cannotReconnect: String(localized: "This agent cannot resume the session.")
            case .sessionMissing: String(localized: "The agent no longer has this session.")
            case .modeUnavailable: String(localized: "This agent does not offer that mode.")
            }
        }
    }

    let id: UUID
    let harness: AgentHarness
    private(set) var folder: URL
    private(set) var record: AgentSessionRecord?

    private(set) var title: String
    private(set) var transcript: ACPTranscript
    private(set) var plans = ACPPlans()
    private(set) var usage: ACPUsage?
    private(set) var quota: [ACPQuota.Pool] = []
    private(set) var permissions: [ACPPermission] = []
    private(set) var capabilities: ACPCapabilities?
    private(set) var options: ACPSessionOptions?
    private(set) var auth: ACPAuthStatus?
    private(set) var authMethods: [ACPAuthStatus.Method] = []
    private(set) var servers: [AgentMCPServer] = []
    private(set) var computerUseServer: String?
    private(set) var failure: String?
    private(set) var turnStartedAt: Date?
    private(set) var hasControlledComputer = false
    var isWorktree = false
    var removingWorktree = false
    var activity: AgentActivity?
    @ObservationIgnored var onChange: (() -> Void)?

    /// The state a turn presents: running shifts to approval or Mac control while those hold.
    private var settledState: AgentSessionState = .idle
    @ObservationIgnored private var connection: ACPTransport?
    @ObservationIgnored private var operation: Task<Void, Never>?
    @ObservationIgnored private var remoteID: String?
    @ObservationIgnored private var modeRevision = 0
    // Live tool-call ids mapped to whether they actuate the Mac; emptied when the call settles.
    private var openCalls: [String: Bool] = [:]

    init(id: UUID = UUID(), harness: AgentHarness, folder: URL, record: AgentSessionRecord? = nil,
         restored: ACPTranscriptSnapshot? = nil) {
        self.id = id
        self.harness = harness
        self.folder = folder
        self.record = record
        title = record?.title ?? folder.lastPathComponent
        transcript = restored?.transcript ?? ACPTranscript()
        plans = restored?.plans ?? ACPPlans()
        usage = restored?.usage
        options = restored?.options
    }

    var isLive: Bool { harness.id == "speechcast-live" }
    private(set) var liveActive = false

    func liveUser(_ text: String) {
        guard isLive else { return }
        transcript.userDidSend(text)
        changed()
    }

    func liveReply(_ text: String) {
        guard isLive else { return }
        transcript.apply(.agentMessage(id: UUID().uuidString, .text(text)))
        transcript.endTurn()
        changed()
    }

    func liveTool(id: String, title: String, finished: Bool, failed: Bool) {
        guard isLive, let call = ACPToolCall(.object([
            "toolCallId": .string(id), "title": .string(title),
            "status": .string(failed ? "failed" : finished ? "completed" : "in_progress")
        ])) else { return }
        transcript.apply(.toolCall(call))
        updateActivity()
        changed()
    }

    func liveState(_ state: AgentSessionState) {
        guard isLive else { return }
        liveActive = true
        settledState = state
        updateActivity()
        changed()
    }

    func liveEnd() {
        guard isLive else { return }
        transcript.endTurn()
        liveActive = false
        settledState = .idle
        clearActivity()
        changed()
    }

    var state: AgentSessionState {
        switch settledState {
        case .running:
            if !permissions.isEmpty { return .awaitingApproval }
            if openCalls.values.contains(true) { return .controllingComputer }
            return .running
        default:
            return settledState
        }
    }

    var isRunning: Bool {
        switch state {
        case .running, .awaitingApproval, .controllingComputer: true
        default: false
        }
    }

    var isConnecting: Bool { state == .connecting }
    var isConnected: Bool { connection != nil && remoteID != nil }
    var isControllingComputer: Bool { state == .controllingComputer }

    // MARK: Starting

    /// Opens and runs the first turn; true only when the prompt went out.
    func start(executable: URL, servers: [AgentMCPServer], computerUse: AgentMCPServer?, worktree: Bool,
               prompt: [ACPContentBlock]?, model: String?, mode: String?) async -> Bool {
        guard connection == nil, !removingWorktree, !harness.command.isEmpty,
              !worktree || record == nil else { return false }
        let transport = ACPTransport()
        connection = transport
        bind(transport)
        failure = nil
        hasControlledComputer = false
        openCalls.removeAll()
        quota.removeAll()
        isWorktree = worktree
        let openingText = prompt?.compactMap(\.text).joined() ?? ""
        if !openingText.isEmpty { title = String(openingText.prefix(80)) }
        self.servers = servers.filter { $0.name != computerUse?.name } + (computerUse.map { [$0] } ?? [])
        computerUseServer = computerUse?.name
        settledState = .connecting
        updateActivity()
        changed()
        do {
            let workspace = try await AgentWorkspace.prepare(folder: folder, worktree: worktree, id: id)
            guard connection === transport, !Task.isCancelled else { return false }
            folder = workspace
            try transport.start(executable: executable, arguments: harness.arguments, directory: workspace)
            try await openSession(over: transport, model: model)
        } catch is CancellationError {
            return false
        } catch {
            guard connection === transport else { return false }
            // A -32000 anywhere in the handshake leaves the process alive for signIn(methodID:).
            if let remote = error as? ACPTransport.TransportError, Self.authenticationRequired(remote) {
                settledState = .needsSignIn
                updateActivity()
                changed()
                return false
            }
            fail(error.localizedDescription, over: transport)
            return false
        }
        guard connection === transport else { return false }
        // A chosen mode is a precondition; a refusal holds the turn, not the teardown.
        if let mode, options?.mode?.id != mode {
            let name = Self.modeName(mode, in: options)
            guard options != nil else {
                noteSelectionFailure(String(localized: "The agent does not offer the \(name) mode."))
                return false
            }
            do {
                try await select(mode: mode)
                guard connection === transport else { return false }
            } catch is CancellationError {
                return false
            } catch {
                guard connection === transport else { return false }
                noteSelectionFailure(String(
                    localized: "The agent rejected the \(name) mode: \(error.localizedDescription)"))
                return false
            }
        }
        guard let prompt else { return false }
        operation = Task { await runTurn(prompt, over: transport) }
        return true
    }

    private static func modeName(_ id: String, in options: ACPSessionOptions?) -> String {
        options?.modes.first { $0.id == id }?.name
            ?? options?.modeOption?.choices.first { $0.value == id }?.name ?? id
    }

    private func openSession(over transport: ACPTransport, model: String?) async throws {
        let response = try await transport.request("initialize", [
            "protocolVersion": 1, "clientCapabilities": [String: Any](),
            "clientInfo": [
                "name": "speechcast",
                "version": Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1"
            ]
        ])
        guard connection === transport else { throw CancellationError() }
        guard let info = ACPInitializeResponse(response) else {
            throw ACPTransport.TransportError.invalidMessage
        }
        capabilities = info.capabilities
        authMethods = info.authMethods
        if info.capabilities.authStatus,
           let status = try? await transport.request("auth/status", [:]),
           let parsed = ACPAuthStatus(status) {
            guard connection === transport else { throw CancellationError() }
            auth = parsed
            if parsed.state == .unauthenticated {
                settledState = .needsSignIn
                changed()
                return
            }
        }
        try await open(over: transport, model: model)
        settledState = .ready
        clearActivity()
        changed()
    }

    private func open(over transport: ACPTransport, model: String?) async throws {
        let stored = record?.sessionID
        do {
            let result: JSONValue
            if let stored {
                guard let capabilities, capabilities.canReconnect else { throw Failure.cannotReconnect }
                remoteID = stored
                if capabilities.loadSession {
                    transcript = ACPTranscript()
                    plans = ACPPlans()
                    usage = nil
                    options = nil
                    result = try await transport.request("session/load", openParams(sessionID: stored))
                } else {
                    result = try await transport.request("session/resume", openParams(sessionID: stored))
                }
            } else {
                options = nil
                var params: [String: Any] = ["cwd": folder.path, "mcpServers": servers.map(\.params)]
                if let capabilities, capabilities.sessionOptions, let model, !model.isEmpty {
                    params["configOptions"] = [["configId": "model", "value": model]]
                }
                result = try await transport.request("session/new", params)
            }
            guard connection === transport else { throw CancellationError() }
            guard let object = result.objectValue,
                  let sessionID = nonempty(object["sessionId"]?.stringValue ?? stored) else {
                throw ACPTransport.TransportError.invalidMessage
            }
            remoteID = sessionID
            adopt(sessionID: sessionID, from: result, created: stored == nil)
        } catch let error as ACPTransport.TransportError {
            if Self.authenticationRequired(error) { throw error }
            if Self.sessionMissing(error), stored != nil {
                record?.sessionID = nil
                changed()
                throw Failure.sessionMissing
            }
            throw error
        }
    }

    private func openParams(sessionID: String) -> [String: Any] {
        ["sessionId": sessionID, "cwd": folder.path, "mcpServers": servers.map(\.params)]
    }

    private func adopt(sessionID: String, from result: JSONValue, created: Bool) {
        if let openOptions = ACPSessionOptions(result) {
            options = openOptions
        }
        // What this run received, and the facts the record keeps about it.
        let received = servers
        let backend = computerUseServer
        if var updated = record {
            updated.sessionID = sessionID
            updated.title = title
            updated.canReconnect = capabilities?.canReconnect
            // The offer basis only grows; the last-run facts state what THIS run received.
            updated.servers = AgentReconnectPolicy.merging(received, into: updated.servers ?? [])
            if let backend { updated.computerUseServer = backend }
            updated.lastRunServers = received.isEmpty ? [] : received
            updated.lastRunComputerUseServer = backend
            record = updated
        } else {
            record = AgentSessionRecord(
                id: id, harness: harness.id, folder: folder, sessionID: sessionID,
                canReconnect: capabilities?.canReconnect,
                title: title,
                createdAt: created ? Date() : nil,
                updatedAt: nil,
                harnessTitle: harness.title,
                launchCommand: ([harness.command] + harness.arguments).joined(separator: " "),
                servers: received.isEmpty ? nil : received,
                computerUseServer: backend, isWorktree: isWorktree ? true : nil,
                lastRunServers: received.isEmpty ? [] : received,
                lastRunComputerUseServer: backend)
        }
        changed()
    }

    // MARK: Turns

    func send(_ text: String) {
        send([.text(text)])
    }

    /// The one `session/prompt` shape: text plus whatever the prompt capabilities allow.
    func send(_ blocks: [ACPContentBlock]) {
        guard isConnected, !isRunning, blocks.isEmpty == false, let transport = connection else { return }
        operation = Task { await runTurn(blocks, over: transport) }
    }

    /// Stop answers pending approvals cancelled at once; the turn ends at the harness.
    func cancel() {
        guard isRunning, let remoteID else { return }
        for request in permissions { try? connection?.respond(id: request.requestID, result: Self.cancelled) }
        permissions.removeAll()
        updateActivity()
        changed()
        try? connection?.notify("session/cancel", ["sessionId": remoteID])
    }

    private func runTurn(_ blocks: [ACPContentBlock], over transport: ACPTransport) async {
        guard let remoteID else { return }
        transcript.userDidSend(blocks)
        turnStartedAt = Date()
        settledState = .running
        updateActivity()
        changed()
        do {
            let response = try await transport.request("session/prompt", [
                "sessionId": remoteID, "prompt": blocks.map(\.params)
            ])
            guard connection === transport, self.remoteID == remoteID else { return }
            guard let reason = response.objectValue?["stopReason"]?.stringValue else {
                throw ACPTransport.TransportError.invalidMessage
            }
            switch reason {
            case "end_turn": break
            case "cancelled": transcript.note(.cancelled)
            default: transcript.note(.stopReason(reason))
            }
        } catch is CancellationError {
            return
        } catch {
            guard connection === transport, self.remoteID == remoteID else { return }
            if let remote = error as? ACPTransport.TransportError, Self.authenticationRequired(remote) {
                settledState = .needsSignIn
                updateActivity()
                changed()
                return
            }
            transcript.endTurn()
            turnStartedAt = nil
            fail(error.localizedDescription, over: transport)
            return
        }
        endTurn()
    }

    private func endTurn() {
        for request in permissions { try? connection?.respond(id: request.requestID, result: Self.cancelled) }
        permissions.removeAll()
        transcript.endTurn()
        turnStartedAt = nil
        if connection != nil { settledState = .ready }
        record?.updatedAt = Date()
        updateActivity()
        changed()
    }

    // MARK: Teardown

    func stop() {
        operation?.cancel()
        operation = nil
        for request in permissions { try? connection?.respond(id: request.requestID, result: Self.cancelled) }
        if isRunning, let remoteID { try? connection?.notify("session/cancel", ["sessionId": remoteID]) }
        connection?.close()
        connection = nil
        remoteID = nil
        openCalls.removeAll()
        permissions.removeAll()
        // A disconnected session reports nothing, so its last meters must not tick on.
        quota.removeAll()
        servers.removeAll()
        computerUseServer = nil
        turnStartedAt = nil
        settledState = .idle
        clearActivity()
        changed()
    }

    // Close must always finish: the agent's answer is welcome but never required.
    private static let closeTimeout = Duration.seconds(5)

    func close() async {
        if let transport = connection, let remoteID, capabilities?.sessionClose == true {
            let answer = Task { try await transport.request("session/close", ["sessionId": remoteID]) }
            let deadline = Task {
                try? await Task.sleep(for: Self.closeTimeout)
                answer.cancel()
            }
            _ = try? await answer.value
            deadline.cancel()
        }
        stop()
    }

    // MARK: Permissions, title, options, sign-in

    func answer(_ request: ACPPermission, option: ACPPermission.Option?) {
        guard let transport = connection, permissions.first == request,
              option.map(request.options.contains) ?? true else { return }
        let outcome = option.map { ["outcome": ["outcome": "selected", "optionId": $0.id]] }
        do {
            try transport.respond(id: request.requestID, result: outcome ?? Self.cancelled)
            permissions.removeFirst()
            updateActivity()
            changed()
        } catch {
            fail(error.localizedDescription, over: transport)
        }
    }

    func rename(_ title: String) async {
        guard !title.isEmpty else { return }
        self.title = title
        record?.title = title
        changed()
        guard let transport = connection, let remoteID, capabilities?.sessionTitle == true else { return }
        if let result = try? await transport.request("session/set_title",
                                                     ["sessionId": remoteID, "title": title]),
           let stored = nonempty(result.objectValue?["title"]?.stringValue), connection === transport {
            self.title = stored
            record?.title = stored
            changed()
        }
    }

    func select(option id: String, value: String) async throws {
        guard let transport = connection, let remoteID else {
            throw ACPTransport.TransportError.notRunning
        }
        let result = try await transport.request("session/set_config_option", [
            "sessionId": remoteID, "configId": id, "value": value
        ])
        guard connection === transport else { return }
        if let raw = result.objectValue?["configOptions"]?.arrayValue {
            options?.replaceOptions(raw.compactMap(ACPConfigOption.init))
        }
        changed()
    }

    /// A mode comes either from `session/set_mode` or from the session's own `mode` config option.
    func select(mode id: String) async throws {
        guard connection != nil, let options else { throw ACPTransport.TransportError.notRunning }
        if options.modes.contains(where: { $0.id == id }) {
            guard let transport = connection, let remoteID else {
                throw ACPTransport.TransportError.notRunning
            }
            modeRevision += 1
            let revision = modeRevision
            _ = try await transport.request("session/set_mode", ["sessionId": remoteID, "modeId": id])
            guard !Task.isCancelled, connection === transport, self.remoteID == remoteID,
                  modeRevision == revision else { return }
            if self.options?.currentModeID != id {
                self.options?.setCurrentModeID(id)
                changed()
            }
            return
        }
        guard let modeOption = options.modeOption else { throw Failure.modeUnavailable }
        try await select(option: modeOption.id, value: id)
    }

    /// A refused model or mode choice is told here, where this session's transcript reads.
    func noteSelectionFailure(_ message: String) {
        transcript.note(.failure(message))
        changed()
    }

    /// A fact the coordinator owes the transcript — a resumed session's missing grants, say.
    func note(_ status: ACPTranscript.Status) {
        transcript.note(status)
        changed()
    }

    func signIn(methodID: String) async throws {
        guard let transport = connection, state == .needsSignIn else {
            throw ACPTransport.TransportError.notRunning
        }
        failure = nil
        do {
            _ = try await transport.request("authenticate", ["methodId": methodID])
            guard connection === transport else { return }
            if capabilities?.authStatus == true,
               let status = try? await transport.request("auth/status", [:]),
               let parsed = ACPAuthStatus(status) {
                auth = parsed
            }
            try await open(over: transport, model: nil)
            guard connection === transport else { return }
            settledState = .ready
            clearActivity()
            changed()
        } catch is CancellationError {
            return
        } catch let error as ACPTransport.TransportError where Self.authenticationRequired(error) {
            failure = error.localizedDescription
            changed()
        } catch {
            guard connection === transport else { return }
            fail(error.localizedDescription, over: transport)
        }
    }

    // MARK: Incoming transport traffic

    private func bind(_ transport: ACPTransport) {
        transport.onExit = { [weak self, weak transport] message in
            guard let self, let transport else { return }
            self.fail(message, over: transport)
        }
        transport.onNotification = { [weak self, weak transport] method, params in
            guard let self, let transport, self.connection === transport else { return }
            switch method {
            case "session/update":
                guard let key = self.remoteID, let event = ACPEvent.parse(params, sessionID: key) else { return }
                self.apply(event)
            case "auth/status_update":
                if let status = ACPAuthStatus.parseUpdate(params) { self.auth = status }
            case "quota/status_update":
                if self.capabilities?.quota == true, let pools = ACPQuota.parse(params) { self.quota = pools }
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
                guard let key = self.remoteID, self.isRunning, self.permissions.count < 32,
                      let request = ACPPermission(requestID: id, params: params, sessionID: key),
                      !self.permissions.contains(where: { $0.id == request.id }) else {
                    try transport.respond(id: id, result: Self.cancelled)
                    return
                }
                self.permissions.append(request)
                self.updateActivity()
                self.changed()
            } catch {
                self.fail(error.localizedDescription, over: transport)
            }
        }
    }

    private func apply(_ event: ACPEvent) {
        transcript.apply(event)
        plans.apply(event)
        switch event {
        case .sessionInfo(let info):
            if let title = info.title {
                self.title = String(title.prefix(160))
                record?.title = self.title
                changed()
            }
        case .toolCall(let call):
            index(call)
        case .toolCallUpdate(let id, _):
            if let call = transcript.toolCall(withID: id) { index(call) }
        case .configOptions(let list):
            options?.replaceOptions(list)
        case .currentMode(let id):
            options?.setCurrentModeID(id)
        case .usage(let usage):
            self.usage = usage.size > 0 ? usage : nil
        case .agentMessage, .agentThought, .userMessage, .plan, .planUpdate, .planRemoved, .notice:
            break
        }
        updateActivity()
    }

    // MARK: Derived state

    private func index(_ call: ACPToolCall) {
        guard let server = computerUseServer else { return }
        let actuates = ComputerUsePolicy.isComputerUse(call, server: server)
            && ComputerUsePolicy.action(of: call) == .actuate
        let settled = call.status == .completed || call.status == .failed
        let before = state
        if settled {
            if actuates && call.status == .completed { hasControlledComputer = true }
            openCalls.removeValue(forKey: call.id)
        } else {
            openCalls[call.id] = actuates
        }
        // Only the approval and Mac-control flips notify; streamed chunks never do.
        if state != before {
            updateActivity()
            changed()
        }
    }

    private func updateActivity() {
        let updated = AgentActivity.make(state: state, running: transcript.runningToolCalls.last,
                                         computerUse: computerUseServer, planProgress: plans.progress)
        // An equal write still fires Observation; a streamed chunk must not re-render.
        if updated != activity { activity = updated }
    }

    private func clearActivity() {
        if activity != nil { activity = nil }
    }

    private func changed() {
        if isLive { record?.updatedAt = Date() }
        onChange?()
    }

    private func fail(_ message: String, over transport: ACPTransport) {
        guard connection === transport else { return }
        stop()
        let reason = String(message.unicodeScalars.prefix(1000).filter {
            !CharacterSet.controlCharacters.contains($0) || $0 == "\n"
        })
        failure = reason
        transcript.note(.failure(reason))
        settledState = .failed
        changed()
    }

    private static func authenticationRequired(_ error: ACPTransport.TransportError) -> Bool {
        if case .remote(let code, _) = error { return code == -32000 }
        return false
    }

    private static func sessionMissing(_ error: ACPTransport.TransportError) -> Bool {
        if case .remote(let code, _) = error { return code == -32002 }
        return false
    }

    private static let cancelled = ["outcome": ["outcome": "cancelled"]]
}
