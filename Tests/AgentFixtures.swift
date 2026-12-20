import Darwin
import Foundation

/// The fake ACP agent the harnesses re-execute as (`--acp`); `FAKE_ACP_SCRIPT` picks the behaviour.
enum FakeACPAgent {
    static func runIfRequested() {
        guard CommandLine.arguments.contains("--acp") else { return }
        run()
    }

    static func run() {
        let script = ProcessInfo.processInfo.environment["FAKE_ACP_SCRIPT"] ?? "full"
        var authenticated = false
        var modeApplied = false
        var promptID: Any?
        var holdID: Any?
        var computerStep = 0
        var computerTurnID: Any?

        func write(_ value: [String: Any]) {
            guard let data = try? JSONSerialization.data(withJSONObject: value) else { exit(2) }
            FileHandle.standardOutput.write(data + Data([10]))
        }
        func reply(_ id: Any?, _ result: [String: Any]) {
            if let id { write(["jsonrpc": "2.0", "id": id, "result": result]) }
        }
        func replyError(_ id: Any?, _ code: Int, _ message: String) {
            if let id { write(["jsonrpc": "2.0", "id": id, "error": ["code": code, "message": message]]) }
        }
        func update(_ session: String, _ body: [String: Any]) {
            write(["jsonrpc": "2.0", "method": "session/update",
                   "params": ["sessionId": session, "update": body]])
        }
        func chunk(_ session: String, _ kind: String, _ id: String?, _ text: String) {
            var body: [String: Any] = ["sessionUpdate": kind, "content": ["type": "text", "text": text]]
            if let id { body["messageId"] = id }
            update(session, body)
        }
        func permission(_ session: String, _ id: String, _ tool: String) {
            write(["jsonrpc": "2.0", "id": id, "method": "session/request_permission", "params": [
                "sessionId": session, "toolCall": ["toolCallId": "call-" + id, "title": tool],
                "options": [["optionId": "yes", "name": "Allow", "kind": "allow_once"],
                            ["optionId": "no", "name": "Deny", "kind": "reject_once"]]
            ]])
        }
        /// A kind the client cannot know: the request must still reach the user answerable.
        func customPermission(_ session: String, _ id: String, _ tool: String) {
            write(["jsonrpc": "2.0", "id": id, "method": "session/request_permission", "params": [
                "sessionId": session, "toolCall": ["toolCallId": "call-" + id, "title": tool],
                "options": [["optionId": "yes", "name": "Allow this project", "kind": "allow_session"],
                            ["optionId": "no", "name": "Deny", "kind": "reject_once"]]
            ]])
        }
        func capabilities(_ extra: [String: Any]) -> [String: Any] {
            var all: [String: Any] = ["loadSession": false, "sessionCapabilities": [String: Any]()]
            for (key, value) in extra { all[key] = value }
            return ["protocolVersion": 1, "agentInfo": ["name": "fixture", "title": "Fixture", "version": "1.0"],
                    "agentCapabilities": all]
        }
        func finishTurn(_ reason: String, _ id: Any?) {
            reply(id, ["stopReason": reason])
        }
        /// Holds the reply like a slow harness but notices stdin closing, so cancellation ends it.
        func stallNoticingStdinEOF(_ seconds: Double) -> Bool {
            let deadline = Date().addingTimeInterval(seconds)
            while Date() < deadline {
                var watched = [pollfd(fd: 0, events: Int16(POLLIN), revents: 0)]
                _ = poll(&watched, 1, 100)
                guard watched[0].revents & Int16(POLLIN) != 0
                    || watched[0].revents & Int16(POLLHUP) != 0 else { continue }
                var byte = UInt8(0)
                if read(0, &byte, 1) == 0 { return true }
            }
            return false
        }

        requests: while let line = readLine(), let data = line.data(using: .utf8),
              let message = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] {
            let id = message["id"]
            if let method = message["method"] as? String {
                let params = message["params"] as? [String: Any] ?? [:]
                let session = params["sessionId"] as? String

                func requireServers() {
                    guard params["cwd"] as? String == FileManager.default.currentDirectoryPath,
                          let servers = params["mcpServers"] as? [[String: Any]] else { exit(4) }
                    for server in servers {
                        guard server["name"] != nil, server["command"] != nil,
                              server["args"] is [Any], (server["env"] as? [Any])?.isEmpty == true else { exit(4) }
                    }
                }

                switch method {
                case "initialize":
                    guard params["protocolVersion"] as? Int == 1 else { exit(3) }
                    switch script {
                    case "full":
                        var result = capabilities(["loadSession": true, "sessionCapabilities": [
                            "resume": [String: Any](), "close": [String: Any](),
                            "options": [String: Any](), "title": [String: Any]()]])
                        result["authMethods"] = [] as [Any]
                        reply(id, result)
                    case "nomodel":
                        reply(id, capabilities(["loadSession": true, "sessionCapabilities": [
                            "options": [String: Any]()]]))
                    case "auth":
                        var result = capabilities(["loadSession": true, "auth": ["status": [String: Any]()]])
                        result["authMethods"] = [["id": "agent-login", "name": "Agent login"]]
                        reply(id, result)
                    case "load":
                        reply(id, capabilities(["loadSession": true]))
                    case "holdapproval":
                        reply(id, capabilities(["loadSession": true]))
                    case "resume":
                        reply(id, capabilities(["sessionCapabilities": ["resume": [String: Any]()]]))
                    case "basic", "customkind":
                        reply(id, capabilities([String: Any]()))
                    case "image":
                        reply(id, capabilities([String: Any]()))
                    case "premode", "badmode":
                        var result = capabilities(["loadSession": true, "sessionCapabilities": [
                            "options": [String: Any]()]])
                        result["authMethods"] = [] as [Any]
                        reply(id, result)
                    case "stuck":
                        reply(id, capabilities(["loadSession": true, "sessionCapabilities": [
                            "close": [String: Any]()]]))
                    case "quota":
                        var result = capabilities(["loadSession": true, "quota": [String: Any]()])
                        result["authMethods"] = [] as [Any]
                        reply(id, result)
                    case "probe":
                        var result = capabilities([
                            "auth": ["status": [String: Any]()],
                            "sessionCapabilities": ["resume": [String: Any](), "options": [String: Any]()],
                            "quota": [String: Any]()])
                        result["authMethods"] = [["id": "api-key", "name": "API Key",
                                                  "description": "Use an API key"]]
                        reply(id, result)
                    case "probeslow":
                        reply(id, capabilities(["auth": ["status": [String: Any]()]]))
                    default: exit(1)
                    }
                case "auth/status":
                    guard script == "auth" || script == "probe" || script == "probeslow" else { exit(13) }
                    if script == "probe" {
                        reply(id, ["state": "authenticated",
                                   "accounts": [["label": "Probe account", "active": true]]])
                    } else {
                        // The slow probe stalls here, so a cancellation lands inside the await.
                        if script == "probeslow", stallNoticingStdinEOF(1.5) { break requests }
                        reply(id, ["state": "authenticated"])
                    }
                case "authenticate":
                    guard script == "auth", params["methodId"] as? String == "agent-login" else { exit(14) }
                    authenticated = true
                    reply(id, [String: Any]())
                case "session/options":
                    guard script == "probe" else { exit(15) }
                    reply(id, [
                        "modes": ["currentModeId": "agent", "availableModes": [["id": "agent", "name": "Auto"]]],
                        "configOptions": [["id": "model", "name": "Model", "category": "model", "type": "select",
                                           "currentValue": "p1",
                                           "options": [["value": "p1", "name": "P1"]]]]
                    ])
                case "session/new":
                    requireServers()
                    if script == "nomodel" || script == "basic" {
                        guard params["configOptions"] == nil else { exit(10) }
                    }
                    if script == "auth", !authenticated {
                        replyError(id, -32000, "Sign in first")
                        continue
                    }
                    let sessionID = ["full": "session-1", "nomodel": "session-n", "auth": "session-a",
                                     "load": "session-l", "resume": "session-r", "basic": "session-b",
                                     "stuck": "session-s", "image": "session-i",
                                     "quota": "session-q", "holdapproval": "session-h",
                                     "premode": "session-pre", "badmode": "session-bad",
                                     "customkind": "session-k"][script]
                    guard let sessionID else { exit(1) }
                    var result: [String: Any] = ["sessionId": sessionID]
                    if script == "quota" {
                        // The agent's own usage report; only a connected session carries it.
                        reply(id, result)
                        write(["jsonrpc": "2.0", "method": "quota/status_update", "params": [
                            "sessionId": sessionID,
                            "pools": [["id": "main", "label": "Plan", "meters": [
                                ["id": "primary", "label": "Prompts", "usedPercent": 36.5,
                                 "window": "5h"]]]]]])
                        continue
                    }
                    if script == "premode" || script == "badmode" {
                        result["modes"] = ["currentModeId": "ask", "availableModes": [
                            ["id": "ask", "name": "Ask"], ["id": "code", "name": "Code"]]]
                    }
                    if script == "full" {
                        var model = "m1"
                        if let config = params["configOptions"] as? [[String: Any]] {
                            guard config.count == 1, config[0]["configId"] as? String == "model",
                                  let chosen = config[0]["value"] as? String,
                                  ["m1", "m2"].contains(chosen) else { exit(10) }
                            model = chosen
                        }
                        result["configOptions"] = [["id": "model", "name": "Model", "category": "model",
                                                    "type": "select", "currentValue": model,
                                                    "options": [["value": "m1", "name": "One"],
                                                                ["value": "m2", "name": "Two"]]]]
                        result["modes"] = ["currentModeId": "ask", "availableModes": [
                            ["id": "ask", "name": "Ask"], ["id": "code", "name": "Code"]]]
                    }
                    reply(id, result)
                case "session/load", "session/resume":
                    guard script == "load" || script == "resume" else { exit(16) }
                    let expected = script == "load" ? "session-l" : "session-r"
                    let loadable = script == "load"
                    if method == (loadable ? "session/load" : "session/resume") {
                        guard session == expected else {
                            replyError(id, -32002, "No such session")
                            continue
                        }
                        if loadable {
                            chunk(expected, "user_message_chunk", "u1", "earlier prompt")
                            chunk(expected, "agent_message_chunk", "a1", "earlier response")
                            update(expected, ["sessionUpdate": "usage_update", "used": 7, "size": 100])
                        }
                        reply(id, [String: Any]())
                    } else {
                        exit(5)
                    }
                case "session/prompt":
                    guard let session, let blocks = params["prompt"] as? [[String: Any]],
                          let id else { exit(6) }
                    if script == "premode" || script == "badmode" {
                        guard modeApplied, blocks.count == 1,
                              blocks[0]["type"] as? String == "text",
                              blocks[0]["text"] as? String == "go" else { exit(25) }
                        chunk(session, "agent_message_chunk", "p1", "ran in the chosen mode")
                        finishTurn("end_turn", id)
                        continue
                    }
                    if script == "image" {
                        guard blocks.count == 2,
                              blocks[0]["type"] as? String == "text",
                              blocks[0]["text"] as? String == "look",
                              let image = blocks[1]["data"] as? String, !image.isEmpty,
                              blocks[1]["mimeType"] as? String == "image/png" else { exit(6) }
                        chunk(session, "agent_message_chunk", "i1", "seen")
                        finishTurn("end_turn", id)
                        continue
                    }
                    guard blocks.count == 1, blocks[0]["type"] as? String == "text",
                          let text = blocks[0]["text"] as? String else { exit(6) }
                    switch (script, text) {
                    case ("full", "hello"):
                        chunk(session, "agent_message_chunk", "m1", "response")
                        chunk(session, "agent_thought_chunk", "t1", "thinking")
                        update(session, ["sessionUpdate": "tool_call", "toolCallId": "tool-1",
                                         "title": "Edit file", "kind": "edit", "status": "pending",
                                         "content": [["type": "diff", "path": "/tmp/demo.txt",
                                                      "oldText": "a", "newText": "b"]],
                                         "_meta": ["terminal_output_delta": ["data": "running…"]]])
                        update(session, ["sessionUpdate": "tool_call_update", "toolCallId": "tool-1",
                                         "status": "completed",
                                         "_meta": ["terminal_exit": ["exit_code": 0]]])
                        update(session, ["sessionUpdate": "plan_update", "plan": [
                            "planId": "p1", "type": "items", "entries": [
                                ["content": "Step one", "priority": "high", "status": "completed"],
                                ["content": "Step two", "priority": "medium", "status": "pending"]]]])
                        update(session, ["sessionUpdate": "usage_update", "used": 42, "size": 100])
                        permission(session, "perm-1", "Run tool")
                        promptID = id
                    case ("full", "double"):
                        permission(session, "perm-a", "First tool")
                        permission(session, "perm-b", "Second tool")
                        promptID = id
                    case ("full", "hold"), ("basic", "hold"):
                        chunk(session, "agent_message_chunk", "h1", "holding")
                        holdID = id
                    case ("customkind", "hello"):
                        customPermission(session, "perm-1", "Run tool")
                        promptID = id
                    case ("holdapproval", "hold"):
                        // The turn ends only when the permission is answered, cancelled or not.
                        permission(session, "perm-h", "Run tool")
                        promptID = id
                    case ("full", "computer"):
                        update(session, ["sessionUpdate": "tool_call", "toolCallId": "cu-1",
                                         "title": "peekaboo: click", "status": "pending",
                                         "rawInput": ["server": "peekaboo", "tool": "click"]])
                        computerTurnID = id
                    case (_, "plain"):
                        chunk(session, "agent_message_chunk", "p1", "ok")
                        finishTurn("end_turn", id)
                    default:
                        exit(7)
                    }
                case "session/cancel":
                    guard let pending = holdID else { break }
                    reply(pending, ["stopReason": "cancelled"])
                    holdID = nil
                case "session/request_permission":
                    exit(17)
                case "session/set_title":
                    guard script == "full", let session, let title = params["title"] as? String else { exit(11) }
                    update(session, ["sessionUpdate": "session_info_update", "title": "Stored: " + title])
                    reply(id, ["title": "Stored: " + title])
                case "session/close":
                    guard script == "full" || script == "stuck", let session else { exit(12) }
                    if script == "stuck" {
                        FileManager.default.createFile(atPath: "close-received", contents: nil)
                        break
                    }
                    update(session, ["sessionUpdate": "session_info_update", "title": "Closed"])
                    reply(id, [String: Any]())
                case "session/set_config_option":
                    guard script == "full", params["configId"] as? String == "model",
                          let value = params["value"] as? String, ["m1", "m2"].contains(value) else { exit(18) }
                    reply(id, ["configOptions": [["id": "model", "name": "Model", "category": "model",
                                                  "type": "select", "currentValue": value,
                                                  "options": [["value": "m1", "name": "One"],
                                                              ["value": "m2", "name": "Two"]]]]])
                case "session/set_mode":
                    guard let session, let mode = params["modeId"] as? String,
                          ["ask", "code"].contains(mode) else { exit(19) }
                    if script == "badmode" {
                        guard mode == "ask" else {
                            replyError(id, -32001, "That mode is not available")
                            continue
                        }
                    }
                    guard script == "full" || script == "premode" || script == "badmode" else { exit(19) }
                    if script != "full" { modeApplied = true }
                    if computerTurnID != nil {
                        // One ladder step per mode change, so the test drives it without timing.
                        computerStep += 1
                        switch computerStep {
                        case 1:
                            update(session, ["sessionUpdate": "tool_call_update", "toolCallId": "cu-1",
                                             "status": "in_progress"])
                        case 2:
                            update(session, ["sessionUpdate": "tool_call_update", "toolCallId": "cu-1",
                                             "status": "completed"])
                            update(session, ["sessionUpdate": "tool_call", "toolCallId": "cu-2",
                                             "title": "other: click", "status": "pending",
                                             "rawInput": ["server": "other", "tool": "click"]])
                        case 3:
                            update(session, ["sessionUpdate": "tool_call_update", "toolCallId": "cu-2",
                                             "status": "completed"])
                            update(session, ["sessionUpdate": "tool_call", "toolCallId": "cu-3",
                                             "title": "peekaboo: image", "status": "pending",
                                             "rawInput": ["server": "peekaboo", "tool": "image"]])
                        default:
                            update(session, ["sessionUpdate": "tool_call_update", "toolCallId": "cu-3",
                                             "status": "completed"])
                            finishTurn("end_turn", computerTurnID)
                            computerTurnID = nil
                        }
                    }
                    update(session, ["sessionUpdate": "current_mode_update",
                                     "currentModeId": script == "premode" ? "ask" : mode])
                    reply(id, [String: Any]())
                case "session/list":
                    guard script == "probe" || script == "full" else { exit(20) }
                    reply(id, ["sessions": [] as [Any]])
                default:
                    if script == "probe" {
                        FileManager.default.createFile(atPath: "probe-forbidden", contents: nil)
                        replyError(id, -32601, "Not offered")
                    } else {
                        exit(8)
                    }
                }
            } else if let answerID = message["id"] as? String, answerID.hasPrefix("perm") {
                let result = message["result"] as? [String: Any]
                let outcome = result?["outcome"] as? [String: Any]
                let kind = outcome?["outcome"] as? String
                if answerID == "perm-1" {
                    guard kind == "selected", outcome?["optionId"] as? String == "yes", let pending = promptID
                    else { exit(9) }
                    if script == "customkind" {
                        finishTurn("end_turn", pending)
                    } else {
                        update("session-1", ["sessionUpdate": "session_info_update", "title": "Hello title"])
                        finishTurn("end_turn", pending)
                    }
                    promptID = nil
                } else if answerID == "perm-a" {
                    // The first request decides the turn; the queued one answers cancelled next.
                    guard kind == "selected", let pending = promptID else { exit(21) }
                    finishTurn("end_turn", pending)
                    promptID = nil
                } else if answerID == "perm-h" {
                    guard let pending = promptID else { exit(21) }
                    if kind == "cancelled" {
                        FileManager.default.createFile(atPath: "cancel-answer-received", contents: nil)
                        finishTurn("cancelled", pending)
                    } else if kind == "selected", outcome?["optionId"] as? String == "yes" {
                        finishTurn("end_turn", pending)
                    } else {
                        exit(9)
                    }
                    promptID = nil
                }
            }
        }
        if script == "stuck" || script == "probe" || script == "probeslow" {
            try? Data("exited".utf8).write(to: URL(fileURLWithPath: "fixture-exited"))
        }
    }
}
