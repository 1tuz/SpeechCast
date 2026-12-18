import Foundation

@main
struct AgentSessionTests {
    static func main() async throws {
        if CommandLine.arguments.contains("--acp") {
            runFakeAgent()
            return
        }
        try await exerciseSession()
        print("Agent session: passed")
    }

    @MainActor
    static func exerciseSession() async throws {
        let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent(".build/review/session-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let executable = URL(fileURLWithPath: CommandLine.arguments[0]).standardizedFileURL
        let server = AgentSession.Server(id: UUID(), name: "example", command: "/bin/example", arguments: ["--safe"])
        let session = AgentSession(harness: .gemini, folder: root)
        var activity: [Bool] = []
        session.onActivity = { [weak session] in activity.append(session?.isBusy == true) }
        defer { session.stop() }
        session.start(executable: executable, servers: [server], worktree: false, prompt: "hello")
        try await wait { !session.permissions.isEmpty || session.failure != nil }
        try expect(session.failure == nil)
        try expect(session.isConnected && session.isBusy)
        try expect(session.output.contains("hello") && session.output.contains("response"))
        try expect(session.usage?.used == 42 && session.usage?.size == 100)
        let permission = session.permissions[0]
        try expect(permission.title == "Run tool" && permission.options.count == 2)
        session.answer(permission, option: permission.options[0])
        try await wait { !session.isBusy || session.failure != nil }
        try expect(session.failure == nil)
        try expect(session.permissions.isEmpty && session.bookmark?.sessionID == "session-1")
        let bookmark = session.bookmark!
        session.send("hold")
        try await wait { session.output.contains("holding") || session.failure != nil }
        try expect(session.failure == nil)
        session.stop()
        try expect(activity == [true, false, true, false])
        try expect(!session.isConnected && !session.isBusy && session.permissions.isEmpty)
        let resumed = AgentSession(id: bookmark.id, harness: .gemini, folder: root, bookmark: bookmark)
        defer { resumed.stop() }
        resumed.start(executable: executable, servers: [server], worktree: false)
        try await wait { resumed.isConnected || resumed.failure != nil }
        try expect(resumed.failure == nil)
        try expect(resumed.output.contains("earlier prompt") && resumed.output.contains("earlier response"))
        try expect(resumed.usage?.used == 7 && resumed.usage?.size == 100)
        resumed.stop()
        try await Task.sleep(for: .milliseconds(150))
    }

    @MainActor
    static func wait(_ condition: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(8)
        while !condition() {
            guard ContinuousClock.now < deadline else { throw TestFailure.timeout }
            try await Task.sleep(for: .milliseconds(10))
        }
    }

    static func expect(_ condition: @autoclosure () -> Bool) throws {
        guard condition() else { throw TestFailure.assertion }
    }

    enum TestFailure: Error { case timeout, assertion }

    static func runFakeAgent() {
        func write(_ value: [String: Any]) {
            guard let data = try? JSONSerialization.data(withJSONObject: value) else { exit(2) }
            FileHandle.standardOutput.write(data + Data([10]))
        }
        func update(_ body: [String: Any]) {
            write(["jsonrpc": "2.0", "method": "session/update", "params": ["sessionId": "session-1", "update": body]])
        }
        func chunk(_ kind: String, _ text: String) {
            update(["sessionUpdate": kind, "content": ["type": "text", "text": text]])
        }
        var promptID: Any?
        while let line = readLine(), let data = line.data(using: .utf8),
              let message = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] {
            if let method = message["method"] as? String {
                let params = message["params"] as? [String: Any] ?? [:]
                let id = message["id"]
                func reply(_ result: [String: Any]) { if let id { write(["jsonrpc": "2.0", "id": id, "result": result]) } }
                switch method {
                case "initialize":
                    guard params["protocolVersion"] as? Int == 1 else { exit(3) }
                    reply(["protocolVersion": 1, "agentCapabilities": ["loadSession": true]])
                case "session/new", "session/load":
                    guard params["cwd"] as? String == FileManager.default.currentDirectoryPath,
                          let servers = params["mcpServers"] as? [[String: Any]], servers.count == 1,
                          servers[0]["name"] as? String == "example", servers[0]["command"] as? String == "/bin/example",
                          servers[0]["args"] as? [String] == ["--safe"],
                          let env = servers[0]["env"] as? [Any], env.isEmpty else { exit(4) }
                    if method == "session/new" { reply(["sessionId": "session-1"]) } else {
                        guard params["sessionId"] as? String == "session-1" else { exit(5) }
                        chunk("user_message_chunk", "earlier prompt")
                        chunk("agent_message_chunk", "earlier response")
                        update(["sessionUpdate": "usage_update", "used": 7, "size": 100])
                        reply([:])
                    }
                case "session/prompt":
                    guard params["sessionId"] as? String == "session-1",
                          let blocks = params["prompt"] as? [[String: Any]], blocks.count == 1,
                          blocks[0]["type"] as? String == "text", let text = blocks[0]["text"] as? String else { exit(6) }
                    if text == "hold" { chunk("agent_message_chunk", "holding"); continue }
                    guard text == "hello", let id else { exit(7) }
                    promptID = id
                    chunk("agent_message_chunk", "response")
                    update(["sessionUpdate": "usage_update", "used": 42, "size": 100])
                    write(["jsonrpc": "2.0", "id": "permission-1", "method": "session/request_permission", "params": [
                        "sessionId": "session-1", "toolCall": ["toolCallId": "tool-1", "title": "Run tool"],
                        "options": [["optionId": "yes", "name": "Allow", "kind": "allow_once"],
                                    ["optionId": "no", "name": "Deny", "kind": "reject_once"]]
                    ]])
                case "session/cancel": break
                default: exit(8)
                }
            } else if message["id"] as? String == "permission-1" {
                guard let result = message["result"] as? [String: Any],
                      let outcome = result["outcome"] as? [String: Any], outcome["outcome"] as? String == "selected",
                      outcome["optionId"] as? String == "yes", let promptID else { exit(9) }
                write(["jsonrpc": "2.0", "id": promptID, "result": ["stopReason": "end_turn"]])
            }
        }
    }
}
