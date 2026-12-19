import Foundation

@main
struct AgentSessionStoreTests {
    @MainActor
    static func main() async throws {
        try await roundTripAndTrimming()
        try await legacyAndFailures()
        try await removal()
        try await recencyBound()
        try await reportCache()
        print("Agent session store: passed")
    }

    @MainActor
    static func store(in root: URL) -> AgentSessionStore {
        AgentSessionStore(directory: root.appending(path: "Agents", directoryHint: .isDirectory),
                          indexURL: root.appending(path: "agent-sessions.json"))
    }

    @MainActor
    static func roundTripAndTrimming() async throws {
        let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent(".build/review/store-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = store(in: root)
        var record = AgentSessionRecord(id: UUID(), harness: "codex", folder: root, sessionID: "s-1")
        record.title = "Title"
        record.createdAt = Date(timeIntervalSince1970: 100)
        record.harnessTitle = "Codex"
        record.servers = [AgentMCPServer(id: UUID(), name: "example", command: "/bin/example", arguments: [])]
        record.isWorktree = true
        record.lastRunServers = []
        record.lastRunComputerUseServer = nil
        let plain = AgentSessionRecord(id: UUID(), harness: "cursor", folder: root, sessionID: "s-2")
        var transcript = ACPTranscript()
        for index in 0..<450 {
            transcript.apply(.agentMessage(id: "m\(index)", .text("message \(index)")))
        }
        let longOutput = String(repeating: "y", count: 20_000)
        let longTerminal = String(repeating: "z", count: 20_000)
        let longInput = String(repeating: "i", count: 20_000)
        transcript.apply(.toolCall(ACPToolCall(.object([
            "toolCallId": .string("t1"), "title": .string("Tool"),
            "rawInput": .object(["path": .string("/tmp/in.txt"), "content": .string(longInput)]),
            "rawOutput": .string(longOutput),
            "_meta": .object(["terminal_output_delta": .object(["data": .string(longTerminal)])])
        ]))!))
        transcript.apply(.userMessage(id: "u1",
                                      .image(data: String(repeating: "x", count: 40_000), mimeType: "image/png")))
        transcript.apply(.userMessage(id: "u2", .image(data: "small", mimeType: "image/png")))
        let savedAt = Date(timeIntervalSince1970: 500)
        var snapshot = ACPTranscriptSnapshot(transcript: transcript, plans: ACPPlans(),
                                             usage: ACPUsage(used: 42, size: 100, cost: nil),
                                             options: nil, savedAt: savedAt)
        snapshot.trimmed()
        try await store.save([plain, record])
        try await store.save(snapshot, for: record.id)
        try await store.save(snapshot, for: plain.id)

        let loaded = try await store.load()
        try expect(loaded.records == [plain, record])
        try expect(loaded.transcripts.count == 2)
        try expect(loaded.transcripts[record.id] == snapshot)
        let items = loaded.transcripts[record.id]!.transcript.items
        try expect(items.count == 400)
        guard case .message(let first) = items[0] else { throw TestFailure.assertion }
        try expect(first.id == "m53")
        guard case .user(let small) = items[items.count - 1] else { throw TestFailure.assertion }
        try expect(small.blocks == [.image(data: "small", mimeType: "image/png")])
        guard case .user(let image) = items[items.count - 2] else { throw TestFailure.assertion }
        try expect(image.blocks == [.image(data: "", mimeType: "image/png")])
        guard case .tool(let call) = items[items.count - 3] else { throw TestFailure.assertion }
        try expect(call.rawOutput == .string(String(repeating: "y", count: 16_384)))
        try expect(call.terminalOutput == String(repeating: "z", count: 16_384))
        try expect(call.rawInput?.objectValue?["path"]?.stringValue == "/tmp/in.txt")
        try expect(call.rawInput?.objectValue?["content"]?.stringValue
            == String(repeating: "i", count: 16_384))
        try expect(loaded.transcripts[record.id]!.usage?.used == 42)
        try expect(loaded.transcripts[record.id]!.savedAt == savedAt)
    }

    @MainActor
    static func legacyAndFailures() async throws {
        let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent(".build/review/store-legacy-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = store(in: root)
        let id = UUID()
        let legacy = """
        [{"id": "\(id.uuidString)", "harness": "gemini", "folder": "\(root.absoluteString)", "sessionID": "old-1"}]
        """
        try Data(legacy.utf8).write(to: root.appending(path: "agent-sessions.json"))
        let loaded = try await store.load()
        try expect(loaded.records == [AgentSessionRecord(id: id, harness: "gemini", folder: root,
                                                         sessionID: "old-1")])
        try expect(loaded.records[0].title == nil && loaded.records[0].sessionID == "old-1")
        try expect(loaded.records[0].canReconnect == nil, "a record before the fact reads unknown")
        // Records written before the split carry one fact: a missing last run reads as the basis.
        let basis = [AgentMCPServer(id: UUID(), name: "example", command: "/bin/example", arguments: [])]
        var legacyRecord = loaded.records[0]
        legacyRecord.servers = basis
        try expect(legacyRecord.lastRunServers == nil)
        try expect(legacyRecord.latestServers == basis)
        try expect(legacyRecord.latestComputerUseServer == nil)

        try Data("not json".utf8).write(to: root.appending(path: "agent-sessions.json"))
        do {
            _ = try await store.load()
            throw TestFailure.assertion
        } catch let error as AgentSessionStore.StoreError {
            try expect(error.localizedDescription == String(localized: "The agent session history is unreadable."))
        }
        try? FileManager.default.removeItem(at: root.appending(path: "agent-sessions.json"))
        let empty = try await store.load()
        try expect(empty.records.isEmpty)

        let record = AgentSessionRecord(id: UUID(), harness: "codex", folder: root, sessionID: "s-3")
        try await store.save([record])
        let absent = try await store.load()
        try expect(absent.records.count == 1 && absent.transcripts.isEmpty)
    }

    @MainActor
    static func removal() async throws {
        let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent(".build/review/store-remove-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = store(in: root)
        let id = UUID()
        let record = AgentSessionRecord(id: id, harness: "codex", folder: root, sessionID: "s-4")
        try await store.save([record])
        try await store.save(ACPTranscriptSnapshot(transcript: ACPTranscript(), plans: ACPPlans(),
                                                   usage: nil, options: nil, savedAt: Date()), for: id)
        try await store.removeTranscript(for: id)
        let without = try await store.load()
        try expect(without.transcripts.isEmpty && without.records == [record])
        try await store.removeTranscript(for: id)
    }

    @MainActor
    static func recencyBound() async throws {
        let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent(".build/review/store-recency-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = store(in: root)
        // A retained record rides at the tail; the cap drops the oldest overall, never the tail.
        var records: [AgentSessionRecord] = []
        for index in 0..<AgentSessionStore.maximumRecords {
            var record = AgentSessionRecord(id: UUID(), harness: "codex", folder: root,
                                            sessionID: "old-\(index)")
            record.updatedAt = Date(timeIntervalSince1970: TimeInterval(index))
            records.append(record)
        }
        var retained = AgentSessionRecord(id: UUID(), harness: "custom/gone", folder: root, sessionID: nil)
        retained.updatedAt = Date(timeIntervalSince1970: 1_000)
        records.append(retained)
        try await store.save(records)
        let loaded = try await store.load()
        try expect(loaded.records.count == AgentSessionStore.maximumRecords)
        try expect(loaded.records.first?.id == retained.id)
        try expect(loaded.records.contains { $0.id == retained.id })
        try expect(loaded.records.contains { $0.sessionID == "old-\(AgentSessionStore.maximumRecords - 1)" })
        try expect(loaded.records.contains { $0.sessionID == "old-0" } == false)
        // Under the cap nothing is reordered, so an ordinary write round-trips as given.
        let under = records.dropLast()
        try await store.save(Array(under))
        let untrimmed = try await store.load()
        try expect(untrimmed.records == Array(under))
    }

    @MainActor
    static func reportCache() async throws {
        let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent(".build/review/store-reports-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = store(in: root)
        try expect(store.loadReports().isEmpty)
        let fresh = AgentHarnessReport(
            harnessID: "codex", executable: "/usr/local/bin/codex-acp", checkedAt: Date(),
            agent: nil, capabilities: ACPCapabilities(), auth: nil, options: nil, failure: nil)
        let retired = AgentHarnessReport(
            harnessID: "custom/gone", executable: "/usr/local/bin/gone-acp", checkedAt: Date(),
            agent: nil, capabilities: nil, auth: nil, options: nil, failure: nil)
        await store.saveReports(["codex": fresh, "custom/gone": retired], keeping: ["codex"])
        let loaded = store.loadReports()
        try expect(loaded.count == 1 && loaded["codex"] == fresh,
                   "reports outside the known adapters are dropped")
        // An empty bounded set clears the file instead of leaving stale answers behind.
        await store.saveReports([:], keeping: [])
        try expect(store.loadReports().isEmpty)
        try Data("not json".utf8).write(
            to: root.appending(path: "Agents").appending(path: "harness-reports.json"))
        try expect(store.loadReports().isEmpty)
    }

    static func expect(_ condition: @autoclosure () -> Bool, _ note: @autoclosure () -> String = "",
                       file: StaticString = #filePath, line: UInt = #line) throws {
        guard condition() else {
            fputs("expect failed at \(file):\(line) \(note())\n", stderr)
            throw TestFailure.assertion
        }
    }

    enum TestFailure: Error { case assertion }
}
