import Foundation

@main
struct AgentSessionTests {
    static func main() async throws {
        if CommandLine.arguments.contains("--acp") {
            FakeACPAgent.runIfRequested()
            return
        }
        try await fullTurnAndControls()
        try await advertisedOnly()
        try await stuckClose()
        try await signInFlow()
        try await reconnectPaths()
        try await resumeRecordsThisRunsGrants()
        try await storedTranscriptResume()
        try computerUseClassification()
        try await computerUseTracking()
        try await turnEndNotification()
        try await quotaStopsWithTheSession()
        try await imageBlocks()
        try await chosenModeIsPrecondition()
        try await refusedModeHoldsTheTurn()
        try await customKindRequestStaysPending()
        try await cancelAnswersPendingApprovals()
        print("Agent session: passed")
    }

    static let fixture = AgentHarness(id: "fixture", title: "Fixture", command: "fixture", arguments: ["--acp"],
                                      baseCommand: nil, installHint: nil, isBuiltIn: false)
    static var executable: URL { URL(fileURLWithPath: CommandLine.arguments[0]).standardizedFileURL }

    @MainActor
    static func makeSession(_ script: String, in folder: URL, record: AgentSessionRecord? = nil,
                            restored: ACPTranscriptSnapshot? = nil) -> AgentSession {
        setenv("FAKE_ACP_SCRIPT", script, 1)
        return AgentSession(id: record?.id ?? UUID(), harness: fixture, folder: folder,
                            record: record, restored: restored)
    }

    static func makeRoot(_ name: String) throws -> URL {
        let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent(".build/review/\(name)-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }

    @MainActor
    static func fullTurnAndControls() async throws {
        let root = try makeRoot("session-full")
        defer { try? FileManager.default.removeItem(at: root) }
        let server = AgentMCPServer(id: UUID(), name: "example", command: "/bin/example", arguments: ["--safe"])
        let session = makeSession("full", in: root)
        defer { session.stop() }
        var changes = 0
        session.onChange = { changes += 1 }
        let sent = await session.start(executable: executable, servers: [server], computerUse: nil,
                                       worktree: false, prompt: [.text("hello")], model: "m1", mode: nil)
        try expect(sent, "the opening prompt went out")
        try expect(session.failure == nil)
        try expect(session.isConnected)
        // The first turn runs in the session's own task: no further test action starts it.
        try await wait { !session.permissions.isEmpty || session.failure != nil }
        try expect(session.options?.model?.currentValue == "m1")
        try expect(session.options?.mode?.id == "ask")
        try expect(session.record?.sessionID == "session-1")
        try expect(session.record?.canReconnect == true, "the full harness advertises reconnect")
        try expect(session.record?.createdAt != nil)
        try expect(session.record?.updatedAt == nil)
        try expect(session.record?.servers == [server])
        try expect(session.record?.launchCommand == "fixture --acp")
        try await wait { !session.permissions.isEmpty || session.failure != nil }
        try expect(session.failure == nil && session.state == .awaitingApproval)
        let items = session.transcript.items
        try expect(items.count == 4)
        guard case .user(let sent) = items[0] else { throw TestFailure.assertion }
        try expect(sent.text == "hello" && !sent.isStreaming)
        guard case .message(let message) = items[1] else { throw TestFailure.assertion }
        try expect(message.text == "response" && message.id == "m1")
        guard case .thought(let thought) = items[2] else { throw TestFailure.assertion }
        try expect(thought.text == "thinking")
        guard case .tool(let call) = items[3] else { throw TestFailure.assertion }
        try expect(call.title == "Edit file" && !call.diffs.isEmpty && call.terminalOutput == "running…")
        try expect(call.terminalExitCode == 0 && call.status == .completed)
        try expect(session.plans.progress.map { $0 == (done: 1, total: 2) } == true)
        try expect(session.usage?.used == 42 && session.usage?.size == 100)
        let request = session.permissions[0]
        try expect(request.title == "Run tool" && request.options.count == 2)
        session.answer(request, option: request.options[0])
        try await wait { session.state == .ready || session.failure != nil }
        // The lifecycle fires exactly eight times; chunks, tools and plans never notify.
        try expect(changes == 8, "the turn notified \(changes) times")
        try expect(session.title == "Hello title" && session.record?.title == "Hello title")
        try expect(session.failure == nil && session.permissions.isEmpty)
        try expect(session.record?.updatedAt != nil)
        try await session.select(option: "model", value: "m2")
        try expect(session.failure == nil && session.options?.model?.currentValue == "m2")
        try await session.select(mode: "code")
        try expect(session.failure == nil && session.options?.mode?.id == "code")
        await session.rename("Renamed session")
        try expect(session.title == "Stored: Renamed session")
        try expect(session.record?.title == "Stored: Renamed session")
        session.send("double")
        try await wait { session.permissions.count == 2 || session.failure != nil }
        try expect(session.failure == nil && session.state == .awaitingApproval)
        let first = session.permissions[0]
        let second = session.permissions[1]
        session.answer(second, option: second.options[0])
        try expect(session.permissions.count == 2)
        session.answer(first, option: first.options[0])
        try await wait { session.permissions.isEmpty && session.state == .ready }
        try expect(session.failure == nil)
        session.send("plain")
        let plainBase = changes
        try await wait { session.transcript.lastMessage?.text == "ok" }
        try await wait { session.state == .ready }
        // Turn start and end notify; the streamed chunk between them does not.
        try expect(changes - plainBase == 2, "the plain turn notified \(changes - plainBase) times")
        session.send("hold")
        try await wait { session.state == .running }
        session.cancel()
        try await wait { session.state == .ready }
        try expect(session.isConnected && session.failure == nil)
        try expect(session.transcript.items.contains {
            if case .status(_, .cancelled) = $0 { return true } else { return false }
        })
        await session.close()
        try expect(session.title == "Closed" && session.state == .idle && !session.isConnected)
        try expect(session.failure == nil && session.permissions.isEmpty)
    }

    @MainActor
    static func advertisedOnly() async throws {
        let root = try makeRoot("session-basic")
        defer { try? FileManager.default.removeItem(at: root) }
        let session = makeSession("basic", in: root)
        defer { session.stop() }
        // No options advertised: the model is dropped and `session/new` carries no configOptions.
        let sent = await session.start(executable: executable, servers: [], computerUse: nil,
                                       worktree: false, prompt: [.text("plain")], model: "m1", mode: nil)
        try expect(sent)
        try expect(session.failure == nil && session.state == .ready)
        try expect(session.record?.sessionID == "session-b" && session.record?.canReconnect == false)
        try expect(session.record?.createdAt != nil, "createdAt says when, not whether")
        await session.rename("Local name")
        try expect(session.title == "Local name" && session.failure == nil)
        await session.close()
        try expect(session.failure == nil && !session.isConnected)
        let record = session.record
        let resumed = await session.start(executable: executable, servers: [], computerUse: nil,
                                          worktree: false, prompt: nil, model: nil, mode: nil)
        try expect(!resumed)
        try expect(session.state == .failed)
        try expect(session.failure == String(localized: "This agent cannot resume the session."))
        try expect(record?.sessionID == "session-b")
    }

    @MainActor
    static func stuckClose() async throws {
        let root = try makeRoot("session-close")
        defer { try? FileManager.default.removeItem(at: root) }
        let session = makeSession("stuck", in: root)
        defer { session.stop() }
        await session.start(executable: executable, servers: [], computerUse: nil, worktree: false,
                            prompt: nil, model: nil, mode: nil)
        try expect(session.failure == nil && session.isConnected)
        try expect(session.record?.sessionID == "session-s")
        let began = Date()
        await session.close()
        let elapsed = Date().timeIntervalSince(began)
        try expect(elapsed >= 4.5 && elapsed < 15, "close returned after \(elapsed)s")
        try expect(session.state == .idle && !session.isConnected && session.failure == nil)
        try expect(session.permissions.isEmpty && session.turnStartedAt == nil && session.record != nil)
        try await wait { FileManager.default.fileExists(atPath: root.appending(path: "fixture-exited").path) }
        try expect(FileManager.default.fileExists(atPath: root.appending(path: "close-received").path))
    }

    @MainActor
    static func signInFlow() async throws {
        let root = try makeRoot("session-auth")
        defer { try? FileManager.default.removeItem(at: root) }
        let session = makeSession("auth", in: root)
        defer { session.stop() }
        await session.start(executable: executable, servers: [], computerUse: nil, worktree: false,
                                prompt: nil, model: nil, mode: nil)
        try expect(session.state == .needsSignIn && !session.isConnected)
        try expect(session.record == nil && session.failure == nil)
        try expect(session.authMethods.map(\.id) == ["agent-login"])
        try expect(session.auth?.state == .authenticated)
        try await session.signIn(methodID: "agent-login")
        try expect(session.failure == nil && session.state == .ready && session.isConnected)
        try expect(session.record?.sessionID == "session-a")
    }

    @MainActor
    static func reconnectPaths() async throws {
        let root = try makeRoot("session-load")
        defer { try? FileManager.default.removeItem(at: root) }
        let session = makeSession("load", in: root)
        defer { session.stop() }
        await session.start(executable: executable, servers: [], computerUse: nil, worktree: false,
                                prompt: nil, model: nil, mode: nil)
        try expect(session.failure == nil && session.record?.sessionID == "session-l")
        let record = session.record
        await session.close()
        try expect(session.failure == nil)
        let resumed = makeSession("load", in: root, record: record)
        defer { resumed.stop() }
        await resumed.start(executable: executable, servers: [], computerUse: nil, worktree: false,
                                prompt: nil, model: nil, mode: nil)
        try expect(resumed.failure == nil && resumed.isConnected)
        try await wait { resumed.usage?.used == 7 }
        try expect(resumed.transcript.plainText.contains("earlier prompt"))
        try expect(resumed.transcript.plainText.contains("earlier response"))
        try expect(resumed.record?.sessionID == "session-l")
        var missing = record ?? AgentSessionRecord(id: UUID(), harness: "fixture", folder: root, sessionID: nil)
        missing.sessionID = "gone"
        let rejected = makeSession("load", in: root, record: missing)
        defer { rejected.stop() }
        await rejected.start(executable: executable, servers: [], computerUse: nil, worktree: false,
                                 prompt: nil, model: nil, mode: nil)
        try expect(rejected.state == .failed)
        try expect(rejected.failure == String(localized: "The agent no longer has this session."))
        let failures = rejected.transcript.items.compactMap { item -> String? in
            guard case .status(_, .failure(let message)) = item else { return nil }
            return message
        }
        try expect(failures == [rejected.failure], "the failure appears once in the transcript")
        try expect(rejected.record?.sessionID == nil)
    }

    /// The record keeps two facts: the only-grows offer basis, and this run's grants.
    @MainActor
    static func resumeRecordsThisRunsGrants() async throws {
        let root = try makeRoot("session-grants")
        defer { try? FileManager.default.removeItem(at: root) }
        let docs = AgentMCPServer(id: UUID(), name: "docs-search", command: "/usr/local/bin/docs-search",
                                  arguments: ["--stdio"])
        let fetch = AgentMCPServer(id: UUID(), name: "fetch", command: "/usr/local/bin/fetch", arguments: [])
        let other = AgentMCPServer(id: UUID(), name: "other", command: "/usr/local/bin/other", arguments: [])
        let session = makeSession("load", in: root)
        defer { session.stop() }
        await session.start(executable: executable, servers: [docs, fetch], computerUse: nil,
                            worktree: false, prompt: nil, model: nil, mode: nil)
        try expect(session.failure == nil && session.record?.servers == [docs, fetch])
        try expect(session.record?.lastRunServers == [docs, fetch])
        await session.close()

        // A reduced run keeps the basis and states the reduced truth as the latest run.
        let reduced = makeSession("load", in: root, record: session.record)
        defer { reduced.stop() }
        await reduced.start(executable: executable, servers: [docs], computerUse: nil,
                            worktree: false, prompt: nil, model: nil, mode: nil)
        try expect(reduced.failure == nil && reduced.isConnected)
        try expect(reduced.record?.servers == [docs, fetch])
        try expect(reduced.record?.lastRunServers == [docs])
        try expect(reduced.record?.latestServers == [docs])
        try expect(reduced.record?.computerUseServer == nil && reduced.record?.latestComputerUseServer == nil)
        await reduced.close()

        // A run without servers leaves the basis untouched and records an empty latest run.
        let plain = makeSession("load", in: root, record: reduced.record)
        defer { plain.stop() }
        await plain.start(executable: executable, servers: [], computerUse: nil,
                          worktree: false, prompt: nil, model: nil, mode: nil)
        try expect(plain.failure == nil && plain.isConnected)
        try expect(plain.record?.servers == [docs, fetch])
        try expect(plain.record?.lastRunServers == [])
        try expect(plain.record?.latestServers == [])
        try expect(plain.record?.latestComputerUseServer == nil)
        await plain.close()

        // A new grant grows the basis; the latest run names exactly what arrived.
        let grown = makeSession("load", in: root, record: plain.record)
        defer { grown.stop() }
        await grown.start(executable: executable, servers: [other], computerUse: nil,
                          worktree: false, prompt: nil, model: nil, mode: nil)
        try expect(grown.failure == nil && grown.isConnected)
        try expect(grown.record?.servers == [docs, fetch, other])
        try expect(grown.record?.lastRunServers == [other])
        try expect(grown.record?.latestServers == [other])
        try expect(grown.record?.computerUseServer == nil && grown.record?.latestComputerUseServer == nil)
    }

    @MainActor
    static func storedTranscriptResume() async throws {
        let root = try makeRoot("session-resume")
        defer { try? FileManager.default.removeItem(at: root) }
        let store = AgentSessionStore(directory: root.appending(path: "Agents", directoryHint: .isDirectory),
                                      indexURL: root.appending(path: "agent-sessions.json"))
        let id = UUID()
        var stored = ACPTranscript()
        stored.userDidSend("stored question")
        let storedOptions = ACPSessionOptions(.object(["modes": .object([
            "currentModeId": .string("ask"),
            "availableModes": .array([.object(["id": .string("ask"), "name": .string("Ask")])])])]))
        try await store.save(
            ACPTranscriptSnapshot(transcript: stored, plans: ACPPlans(), usage: nil, options: storedOptions,
                                  savedAt: Date()),
            for: id)
        let record = AgentSessionRecord(id: id, harness: "fixture", folder: root, sessionID: "session-r")
        try await store.save([record])
        let loaded = try await store.load()
        try expect(loaded.records == [record] && loaded.transcripts[id] != nil)
        let session = makeSession("resume", in: root, record: loaded.records[0],
                                  restored: loaded.transcripts[id])
        defer { session.stop() }
        await session.start(executable: executable, servers: [], computerUse: nil, worktree: false,
                                prompt: nil, model: nil, mode: nil)
        try expect(session.failure == nil && session.isConnected)
        try expect(session.transcript.plainText.contains("stored question"))
        // The resume response carries no options, so the snapshot's restored options survive.
        try expect(session.options?.mode?.id == "ask")
    }

    static func computerUseClassification() throws {
        for name in ["mcp__peekaboo__startup", "peekaboo: inspect_ui", "mcp__peekaboo__inspect_ui"] {
            let call = ACPToolCall(.object(["toolCallId": .string("test"), "title": .string(name)]))!
            try expect(ComputerUsePolicy.action(of: call) == .observe, "\(name) is observation")
        }
        let call = ACPToolCall(.object(["toolCallId": .string("test"), "title": .string("peekaboo: click")]))!
        try expect(ComputerUsePolicy.action(of: call) == .actuate)
    }

    @MainActor
    static func computerUseTracking() async throws {
        let root = try makeRoot("session-computer")
        defer { try? FileManager.default.removeItem(at: root) }
        let backend = AgentMCPServer(id: UUID(), name: "peekaboo", command: "/bin/peekaboo", arguments: ["mcp"])
        let session = makeSession("full", in: root)
        defer { session.stop() }
        var changes = 0
        session.onChange = { changes += 1 }
        await session.start(executable: executable, servers: [backend], computerUse: backend, worktree: false,
                                prompt: [.text("computer")], model: nil, mode: nil)
        try expect(session.failure == nil)
        try expect(session.computerUseServer == "peekaboo" && session.servers == [backend])
        // The fixture advances the ladder per mode change, so the test drives it without timing.
        try await wait { session.transcript.toolCall(withID: "cu-1")?.status == .pending }
        try expect(changes == 5 && session.state == .controllingComputer && session.isControllingComputer,
                   "changes \(changes), state \(session.state)")
        try await session.select(mode: "code")
        try expect(changes == 5 && session.state == .controllingComputer)
        try await session.select(mode: "code")
        try await wait { session.transcript.toolCall(withID: "cu-2")?.status == .pending }
        try expect(changes == 6 && session.state == .running && !session.isControllingComputer)
        try await session.select(mode: "code")
        try await wait { session.transcript.toolCall(withID: "cu-3")?.status == .pending }
        try expect(changes == 6 && session.state == .running)
        try await session.select(mode: "code")
        try await wait { session.state == .ready }
        try expect(changes == 7)
        try expect(session.hasControlledComputer && !session.isControllingComputer)
        try expect(session.record?.computerUseServer == "peekaboo")
    }

    /// The quota report belongs to the connection: stop clears it with the session.
    @MainActor
    static func quotaStopsWithTheSession() async throws {
        let root = try makeRoot("session-quota")
        defer { try? FileManager.default.removeItem(at: root) }
        let session = makeSession("quota", in: root)
        defer { session.stop() }
        await session.start(executable: executable, servers: [], computerUse: nil, worktree: false,
                            prompt: nil, model: nil, mode: nil)
        try expect(session.isConnected)
        try await wait { !session.quota.isEmpty }
        try expect(session.quota.first?.meters.first?.usedPercent == 36.5)
        session.stop()
        try expect(session.quota.isEmpty, "a disconnected session reports no quota")
    }

    @MainActor
    static func turnEndNotification() async throws {
        let root = try makeRoot("session-notify")
        defer { try? FileManager.default.removeItem(at: root) }
        let session = makeSession("basic", in: root)
        defer { session.stop() }
        var changes = 0
        session.onChange = { changes += 1 }
        _ = await session.start(executable: executable, servers: [], computerUse: nil, worktree: false,
                                prompt: [.text("plain")], model: nil, mode: nil)
        try await wait { changes >= 5 }
        try expect(session.failure == nil && session.state == .ready)
        // Connecting, record, ready, turn start, turn end: streamed chunks never notify.
        try expect(changes == 5, "the first turn notified \(changes) times")
        changes = 0
        session.send("plain")
        try await wait { changes >= 2 }
        try expect(changes == 2, "the second turn notified \(changes) times")
    }

    /// The chosen mode is a precondition: applied before the first prompt.
    @MainActor
    static func chosenModeIsPrecondition() async throws {
        let root = try makeRoot("session-premode")
        defer { try? FileManager.default.removeItem(at: root) }
        let session = makeSession("premode", in: root)
        defer { session.stop() }
        let sent = await session.start(executable: executable, servers: [], computerUse: nil,
                                       worktree: false, prompt: [.text("go")], model: nil, mode: "code")
        try expect(sent)
        try expect(session.failure == nil)
        try expect(session.options?.mode?.id == "code")
        try await wait { session.transcript.lastMessage?.text == "ran in the chosen mode" }
        guard case .user(let opening)? = session.transcript.items.first else {
            throw TestFailure.assertion
        }
        try expect(opening.text == "go")
    }

    /// A refused mode holds the turn: no prompt, a named failure row, and the session stays usable.
    @MainActor
    static func refusedModeHoldsTheTurn() async throws {
        let root = try makeRoot("session-badmode")
        defer { try? FileManager.default.removeItem(at: root) }
        let session = makeSession("badmode", in: root)
        defer { session.stop() }
        let sent = await session.start(executable: executable, servers: [], computerUse: nil,
                                       worktree: false, prompt: [.text("go")], model: nil, mode: "code")
        try expect(!sent, "a refused precondition holds the prompt")
        try expect(session.isConnected && session.state == .ready && session.failure == nil)
        try expect(session.transcript.items.count == 1, "no turn ran")
        guard case .status(_, .failure(let message))? = session.transcript.items.first else {
            throw TestFailure.assertion
        }
        try expect(message.contains("Code") && message.contains("not available"), message)
        // Picking a mode the agent takes, then sending: the same session runs the turn.
        try await session.select(mode: "ask")
        try expect(session.options?.mode?.id == "ask")
        session.send([.text("go")])
        try await wait { session.transcript.lastMessage?.text == "ran in the chosen mode" }
        try await wait { session.state == .ready }
    }

    /// A permission with an unknown kind stays answerable, never auto-cancelled.
    @MainActor
    static func customKindRequestStaysPending() async throws {
        let root = try makeRoot("session-customkind")
        defer { try? FileManager.default.removeItem(at: root) }
        let session = makeSession("customkind", in: root)
        defer { session.stop() }
        let sent = await session.start(executable: executable, servers: [], computerUse: nil,
                                       worktree: false, prompt: [.text("hello")], model: nil, mode: nil)
        try expect(sent)
        try await wait { !session.permissions.isEmpty || session.failure != nil }
        try expect(session.failure == nil && session.permissions.count == 1,
                   "a request with an unknown kind is shown, not answered cancelled")
        try expect(session.state == .awaitingApproval)
        let request = session.permissions[0]
        try expect(request.options.count == 2)
        try expect(request.options[0].kind == "allow_session" && !request.options[0].isAllowing)
        session.answer(request, option: request.options[0])
        try await wait { (session.permissions.isEmpty && session.state == .ready) || session.failure != nil }
        try expect(session.failure == nil)
    }

    /// Stop answers a pending approval cancelled at once; the turn still ends at the harness.
    @MainActor
    static func cancelAnswersPendingApprovals() async throws {
        let root = try makeRoot("session-cancel")
        defer { try? FileManager.default.removeItem(at: root) }
        let session = makeSession("holdapproval", in: root)
        defer { session.stop() }
        _ = await session.start(executable: executable, servers: [], computerUse: nil, worktree: false,
                                prompt: [.text("hold")], model: nil, mode: nil)
        try await wait { session.state == .awaitingApproval }
        session.cancel()
        try expect(session.permissions.isEmpty, "the pending approval is answered at once")
        let answerDeadline = ContinuousClock.now + .seconds(5)
        while !FileManager.default.fileExists(atPath: root.appending(path: "cancel-answer-received").path) {
            guard ContinuousClock.now < answerDeadline else { throw TestFailure.timeout }
            try await Task.sleep(for: .milliseconds(10))
        }
        try await wait { session.state == .ready || session.failure != nil }
        try expect(session.failure == nil && session.state == .ready)
        try expect(session.transcript.items.contains {
            if case .status(_, .cancelled) = $0 { return true } else { return false }
        })
    }

    /// A prompt with content blocks reaches the agent whole and echoes back as the user sent it.
    @MainActor
    static func imageBlocks() async throws {
        let root = try makeRoot("session-image")
        defer { try? FileManager.default.removeItem(at: root) }
        let session = makeSession("image", in: root)
        defer { session.stop() }
        _ = await session.start(executable: executable, servers: [], computerUse: nil, worktree: false,
                                prompt: nil, model: nil, mode: nil)
        try expect(session.isConnected)
        let blocks: [ACPContentBlock] = [.text("look"), .image(data: "00", mimeType: "image/png")]
        session.send(blocks)
        try await wait { !session.transcript.items.isEmpty }
        try await wait { session.state == .ready || session.failure != nil }
        try expect(session.failure == nil)
        guard case .user(let sent)? = session.transcript.items.first else {
            fputs("imageBlocks: no user item, items \(session.transcript.items.count)\n", stderr)
            throw TestFailure.assertion
        }
        try expect(sent.blocks == blocks, "the transcript echoed \(sent.blocks)")
        guard case .message(let reply)? = session.transcript.items.last else {
            fputs("imageBlocks: no reply item\n", stderr)
            throw TestFailure.assertion
        }
        try expect(reply.text == "seen")
    }

    @MainActor
    static func wait(_ condition: () -> Bool, file: StaticString = #filePath, line: UInt = #line) async throws {
        let deadline = ContinuousClock.now + .seconds(10)
        while !condition() {
            guard ContinuousClock.now < deadline else {
                fputs("wait timed out at \(file):\(line)\n", stderr)
                throw TestFailure.timeout
            }
            try await Task.sleep(for: .milliseconds(10))
        }
    }

    static func expect(_ condition: @autoclosure () -> Bool, _ note: @autoclosure () -> String = "",
                       file: StaticString = #filePath, line: UInt = #line) throws {
        guard condition() else {
            fputs("expect failed at \(file):\(line) \(note())\n", stderr)
            throw TestFailure.assertion
        }
    }

    enum TestFailure: Error { case timeout, assertion }
}
