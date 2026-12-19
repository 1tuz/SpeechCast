import Foundation

@main
struct ACPTranscriptTests {
    static func main() throws {
        // Built the way the transport delivers one, so parse and reducer are exercised together.
        func parse(_ update: [String: JSONValue], session: String = "s") -> ACPEvent {
            guard let event = ACPEvent.parse(.object(["sessionId": .string(session), "update": .object(update)]),
                                             sessionID: "s") else { preconditionFailure("unparsed") }
            return event
        }
        func textChunk(_ kind: String, _ text: String, _ messageID: String? = nil) -> ACPEvent {
            var update: [String: JSONValue] = ["sessionUpdate": .string(kind),
                                               "content": .object(["type": .string("text"), "text": .string(text)])]
            if let messageID { update["messageId"] = .string(messageID) }
            return parse(update)
        }
        func toolCall(_ id: String, _ title: String, body: [String: JSONValue] = [:]) -> ACPEvent {
            var update: [String: JSONValue] = ["sessionUpdate": .string("tool_call"),
                                               "toolCallId": .string(id), "title": .string(title)]
            for (key, value) in body { update[key] = value }
            return parse(update)
        }
        func toolUpdate(_ id: String, body: [String: JSONValue]) -> ACPEvent {
            var update: [String: JSONValue] = ["sessionUpdate": .string("tool_call_update"),
                                               "toolCallId": .string(id)]
            for (key, value) in body { update[key] = value }
            return parse(update)
        }
        func message(_ item: ACPTranscript.Item?) -> ACPTranscript.Message? {
            guard case .message(let message) = item else { preconditionFailure("not a message") }
            return message
        }
        func user(_ item: ACPTranscript.Item?) -> ACPTranscript.Message? {
            guard case .user(let message) = item else { preconditionFailure("not a user message") }
            return message
        }
        func thought(_ item: ACPTranscript.Item?) -> ACPTranscript.Thought? {
            guard case .thought(let thought) = item else { preconditionFailure("not a thought") }
            return thought
        }
        func tool(_ item: ACPTranscript.Item?) -> ACPToolCall? {
            guard case .tool(let call) = item else { preconditionFailure("not a tool call") }
            return call
        }
        func item(_ transcript: ACPTranscript, _ index: Int) -> ACPTranscript.Item? {
            transcript.items.indices.contains(index) ? transcript.items[index] : nil
        }

        // Rule 1: userDidSend appends a complete .user item with a generated id.
        var transcript = ACPTranscript()
        transcript.userDidSend("hello")
        precondition(transcript.items.count == 1)
        precondition(user(item(transcript, 0))?.text == "hello")
        precondition(user(item(transcript, 0))?.isStreaming == false)
        precondition(user(item(transcript, 0))?.id.isEmpty == false)

        // Rule 2: an id joins the last item carrying it; an id-less chunk joins the streaming tail.
        transcript = ACPTranscript()
        transcript.apply(textChunk("user_message_chunk", "one ", "u1"))
        transcript.apply(textChunk("user_message_chunk", "two", "u1"))
        transcript.apply(textChunk("user_message_chunk", "next", "u2"))
        precondition(transcript.items.count == 2)
        precondition(user(item(transcript, 0))?.id == "u1" && user(item(transcript, 0))?.text == "one two")
        precondition(user(item(transcript, 0))?.isStreaming == false)
        precondition(user(item(transcript, 1))?.id == "u2" && user(item(transcript, 1))?.isStreaming == true)
        transcript.apply(textChunk("user_message_chunk", "more"))
        precondition(transcript.items.count == 2 && user(item(transcript, 1))?.text == "nextmore"
            && user(item(transcript, 1))?.isStreaming == true)
        transcript.apply(toolCall("t", "Read file"))
        transcript.apply(textChunk("user_message_chunk", "new"))
        precondition(transcript.items.count == 4 && user(item(transcript, 3))?.text == "new")
        precondition(user(item(transcript, 1))?.isStreaming == false)
        transcript.apply(textChunk("agent_message_chunk", "agent"))
        precondition(transcript.items.count == 5 && message(item(transcript, 4))?.text == "agent")

        // Rule 3: messages and thoughts follow it too; a new item closes the one before it.
        transcript = ACPTranscript()
        transcript.apply(textChunk("agent_message_chunk", "Hel"))
        transcript.apply(textChunk("agent_message_chunk", "lo"))
        precondition(transcript.items.count == 1 && message(item(transcript, 0))?.text == "Hello")
        transcript.apply(textChunk("agent_thought_chunk", "Think", "r1"))
        precondition(message(item(transcript, 0))?.isStreaming == false)
        transcript.apply(textChunk("agent_thought_chunk", "ing", "r1"))
        precondition(transcript.items.count == 2 && thought(item(transcript, 1))?.text == "Thinking")
        precondition(message(item(transcript, 0))?.isStreaming == false)
        transcript.apply(textChunk("agent_message_chunk", "Answer"))
        transcript.apply(textChunk("agent_message_chunk", " part two"))
        precondition(transcript.items.count == 3 && message(item(transcript, 2))?.text == "Answer part two")
        // A non-text thought chunk is ignored.
        transcript.apply(parse(["sessionUpdate": .string("agent_thought_chunk"),
                                "content": .object(["type": .string("image"), "data": .string("x"),
                                                    "mimeType": .string("image/png")])]))
        precondition(transcript.items.count == 3)
        // The tool call between two id-less chunks starts a new message.
        transcript.apply(toolCall("t", "Read file"))
        transcript.apply(textChunk("agent_message_chunk", "After"))
        precondition(transcript.items.count == 5 && message(item(transcript, 4))?.text == "After")
        precondition(message(item(transcript, 2))?.isStreaming == false)
        // A chunk with a new id opens a new message even after a closed one.
        transcript.apply(textChunk("agent_message_chunk", "Second", "m9"))
        precondition(transcript.items.count == 6 && message(item(transcript, 5))?.id == "m9")

        // Rule 4: a tool call replaces its id or appends; an unknown update id is ignored.
        transcript = ACPTranscript()
        transcript.apply(textChunk("agent_message_chunk", "Working"))
        transcript.apply(toolCall("t1", "Write file", body: ["kind": .string("edit"),
                                                             "locations": .array([]), "rawInput": .object([:])]))
        precondition(message(item(transcript, 0))?.isStreaming == false)
        transcript.apply(toolUpdate("t1", body: ["status": .string("in_progress"),
                                                 "locations": .array([.object(["path": .string("/tmp/hello.txt")])]),
                                                 "rawInput": .object(["path": .string("/tmp/hello.txt")])]))
        precondition(transcript.items.count == 2)
        precondition(tool(item(transcript, 1))?.status == .inProgress)
        precondition(tool(item(transcript, 1))?.locations == [ACPToolCall.Location(path: "/tmp/hello.txt", line: nil)])
        transcript.apply(toolUpdate("t1", body: ["status": .string("completed"),
                                                 "content": .array([.object(["type": .string("content"),
                                                                             "content": .object(["type": .string("text"),
                                                                                                 "text": .string("done")])])])]))
        precondition(transcript.items.count == 2)
        precondition(tool(item(transcript, 1))?.status == .completed)
        precondition(tool(item(transcript, 1))?.content == [.content(.text("done"))])
        transcript.apply(toolUpdate("unknown", body: ["status": .string("failed")]))
        precondition(transcript.items.count == 2 && tool(item(transcript, 1))?.status == .completed)
        // A repeated tool call replaces in place and does not close the streaming item twice.
        transcript.apply(toolCall("t1", "Write file", body: ["status": .string("completed")]))
        precondition(transcript.items.count == 2)

        // Rule 5: a notice appends; plan, mode, config, info and usage events leave it alone.
        transcript = ACPTranscript()
        transcript.apply(parse(["sessionUpdate": .string("notice"), "severity": .string("warning"),
                                "title": .string("MCP server unavailable")]))
        precondition(transcript.items.count == 1)
        transcript.apply(parse(["sessionUpdate": .string("plan"), "entries": .array([])]))
        transcript.apply(parse(["sessionUpdate": .string("plan_update"),
                                "plan": .object(["type": .string("markdown"), "planId": .string("p"),
                                                 "content": .string("# Plan")])]))
        transcript.apply(parse(["sessionUpdate": .string("plan_removed"), "planId": .string("p")]))
        transcript.apply(parse(["sessionUpdate": .string("current_mode_update"), "currentModeId": .string("agent")]))
        transcript.apply(parse(["sessionUpdate": .string("config_option_update"), "configOptions": .array([])]))
        transcript.apply(parse(["sessionUpdate": .string("session_info_update"), "title": .string("T")]))
        transcript.apply(parse(["sessionUpdate": .string("usage_update"), "used": .number(1), "size": .number(2)]))
        precondition(transcript.items.count == 1)

        // Rule 6: endTurn clears every streaming flag; plainText joins user and agent text.
        transcript = ACPTranscript()
        transcript.userDidSend("create a file")
        transcript.apply(textChunk("agent_message_chunk", "Doing it", "m1"))
        transcript.apply(textChunk("agent_thought_chunk", "thinking", "r1"))
        precondition(transcript.plainText == "› create a file\n\nDoing it")
        transcript.endTurn()
        precondition(message(item(transcript, 1))?.isStreaming == false)
        precondition(thought(item(transcript, 2))?.isStreaming == false)
        precondition(transcript.items[1].id == "m1")
        // An empty transcript is empty text.
        precondition(ACPTranscript().plainText == "")

        // Rule 7: changedPaths unions the tool calls' paths in first-seen order.
        transcript = ACPTranscript()
        transcript.apply(toolCall("t1", "Write", body: ["kind": .string("edit"),
                                                        "locations": .array([.object(["path": .string("/b")])])]))
        transcript.apply(toolCall("t2", "Edit", body: ["content": .array([.object(["type": .string("diff"),
                                                                                   "path": .string("/a"),
                                                                                   "newText": .string("x")])])]))
        transcript.apply(toolCall("t3", "Read", body: ["kind": .string("read"),
                                                       "locations": .array([.object(["path": .string("/a")])])]))
        transcript.apply(toolCall("t4", "Move", body: ["kind": .string("move"),
                                                       "locations": .array([.object(["path": .string("/c")])])]))
        precondition(transcript.changedPaths == ["/b", "/a", "/c"])

        // The live sequence from observed-shapes §5: message, tool call, update, new message id.
        transcript = ACPTranscript()
        transcript.apply(textChunk("agent_message_chunk", "I'll write hello.txt and read it back.", "m1"))
        transcript.apply(toolCall("exec-090e", "printf '%s\\n' 'hello' > hello.txt && cat hello",
                                  body: ["name": .string("exec_command"), "kind": .string("execute"),
                                         "status": .string("pending"),
                                         "content": .array([.object(["type": .string("terminal"),
                                                                     "terminalId": .string("term-1")])])]))
        transcript.apply(toolUpdate("exec-090e", body: ["status": .string("in_progress")]))
        let exit: [String: JSONValue] = ["terminal_output_delta": .object(["data": .string("hello from speechcast\n")]),
                                         "terminal_exit": .object(["exit_code": .number(0)])]
        transcript.apply(toolUpdate("exec-090e", body: ["status": .string("completed"), "_meta": .object(exit)]))
        transcript.apply(textChunk("agent_message_chunk", "hello.txt contains the line.", "m2"))
        transcript.apply(parse(["sessionUpdate": .string("usage_update"), "used": .number(63_007), "size": .number(200_000)]))
        precondition(transcript.items.count == 3)
        precondition(message(item(transcript, 0))?.id == "m1" && message(item(transcript, 0))?.isStreaming == false)
        precondition(tool(item(transcript, 1))?.status == .completed)
        precondition(tool(item(transcript, 1))?.terminalOutput == "hello from speechcast\n")
        precondition(tool(item(transcript, 1))?.terminalExitCode == 0)
        precondition(tool(item(transcript, 1))?.content == [.terminal(id: "term-1")])
        precondition(message(item(transcript, 2))?.id == "m2" && message(item(transcript, 2))?.isStreaming == true)
        precondition(transcript.runningToolCalls.isEmpty)
        transcript.endTurn()
        precondition(message(item(transcript, 2))?.isStreaming == false)
        precondition(transcript.runningToolCalls.isEmpty)

        // The session/load replay from §7: whole messages, completed calls, top-level text.
        transcript = ACPTranscript()
        transcript.apply(parse(["sessionUpdate": .string("user_message_chunk"), "messageId": .string("u1"),
                                "text": .string("create a file named hello.txt")]))
        transcript.apply(parse(["sessionUpdate": .string("agent_message_chunk"), "messageId": .string("m1"),
                                "text": .string("I'll write `hello.txt` and read it back to verify the line.")]))
        transcript.apply(toolCall("exec-92be", "context-mode: ctx_resume",
                                  body: ["name": .null, "status": .string("completed"),
                                         "rawInput": .object(["server": .string("context-mode"),
                                                              "tool": .string("ctx_resume")])]))
        transcript.apply(toolCall("exec-090e", "printf '%s\\n' 'hello' > hello.txt",
                                  body: ["name": .string("exec_command"), "status": .string("completed")]))
        let replayExit: [String: JSONValue] = ["terminal_output_delta": .object(["data": .string("hello\n")]),
                                               "terminal_exit": .object(["exit_code": .number(0)])]
        transcript.apply(toolUpdate("exec-090e", body: ["status": .null, "_meta": .object(replayExit)]))
        transcript.apply(parse(["sessionUpdate": .string("agent_message_chunk"), "messageId": .string("m2"),
                                "text": .string("`hello.txt` contains exactly `hello from speechcast`.")]))
        transcript.apply(parse(["sessionUpdate": .string("session_info_update"), "title": .string("Create hello.txt")]))
        precondition(transcript.items.count == 5)
        precondition(user(item(transcript, 0))?.id == "u1")
        precondition(tool(item(transcript, 2))?.name == nil && tool(item(transcript, 2))?.tool == "ctx_resume")
        precondition(tool(item(transcript, 2))?.server == "context-mode")
        precondition(tool(item(transcript, 2))?.status == .completed)
        precondition(tool(item(transcript, 3))?.status == .completed)
        precondition(tool(item(transcript, 3))?.terminalOutput == "hello\n")
        precondition(message(item(transcript, 4))?.id == "m2" && message(item(transcript, 4))?.isStreaming == true)
        precondition(transcript.lastMessage?.id == "m2")
        transcript.endTurn()
        precondition(transcript.items.allSatisfy { !$0.id.isEmpty })

        // Running tool calls: pending, in-progress and unreported run; completed and failed do not.
        transcript = ACPTranscript()
        transcript.apply(toolCall("t1", "Pending", body: ["status": .string("pending")]))
        transcript.apply(toolCall("t2", "Running", body: ["status": .string("in_progress")]))
        transcript.apply(toolCall("t3", "Unreported"))
        transcript.apply(toolCall("t4", "Done", body: ["status": .string("completed")]))
        transcript.apply(toolCall("t5", "Failed", body: ["status": .string("failed")]))
        precondition(transcript.runningToolCalls.map(\.id) == ["t1", "t2", "t3"])

        // Status notes and streaming flags.
        transcript = ACPTranscript()
        transcript.note(.stopReason("end_turn"))
        transcript.note(.cancelled)
        transcript.note(.failure("crashed"))
        transcript.note(.info("reconnected"))
        precondition(transcript.items.count == 4)
        precondition(transcript.items[0].id.isEmpty == false && transcript.items[1].id.isEmpty == false)
        // A noted status item keeps one stable id across reads and a Codable round trip.
        precondition(transcript.items[0].id == transcript.items[0].id
            && transcript.items[0].id != transcript.items[1].id)
        let noted = try JSONDecoder().decode(ACPTranscript.Item.self,
                                             from: try JSONEncoder().encode(transcript.items[0]))
        precondition(noted == transcript.items[0] && noted.id == transcript.items[0].id)
        transcript.apply(textChunk("agent_message_chunk", "text"))
        transcript.note(.info("note closes the streaming message"))
        precondition(message(item(transcript, 4))?.isStreaming == false)

        // The transcript and its items survive a Codable round trip unchanged.
        transcript.userDidSend("sent")
        let data = try JSONEncoder().encode(transcript)
        let decoded = try JSONDecoder().decode(ACPTranscript.self, from: data)
        precondition(decoded == transcript)
        let sent = try JSONDecoder().decode(ACPTranscript.Item.self,
                                            from: try JSONEncoder().encode(transcript.items[6]))
        precondition(sent == transcript.items[6] && sent.id == transcript.items[6].id)

        // The approval card's evidence: command with arguments, or a path, never raw JSON.
        func rawCall(_ body: [String: JSONValue]) -> ACPToolCall {
            var full: [String: JSONValue] = ["toolCallId": .string("t"), "title": .string("T")]
            for (key, value) in body { full[key] = value }
            guard let call = ACPToolCall(.object(full)) else { preconditionFailure("unparsed") }
            return call
        }
        precondition(
            rawCall(["rawInput": .object(["command": .string("cargo"),
                                          "args": .array([.string("test"), .string("--allfeatures")])])
            ]).inputSummary == "cargo test --allfeatures")
        precondition(
            rawCall(["rawInput": .object(["path": .string("/tmp/a.swift")])]).inputSummary == "/tmp/a.swift")
        precondition(rawCall(["rawInput": .string("git status")]).inputSummary == "git status")
        precondition(
            rawCall(["rawInput": .object(["depth": .number(3)])]).inputSummary == nil,
            "an input naming no command or path falls back to the request details")
        precondition(rawCall(["rawInput": .null]).inputSummary == nil)
        precondition(rawCall([:]).inputSummary == nil)

        // The storage bound caps tool input and content text; the raw input keeps its JSON shape.
        transcript = ACPTranscript()
        let fileBody = String(repeating: "f", count: 20_000)
        transcript.apply(toolCall("w1", "Write file", body: [
            "rawInput": .object(["path": .string("/tmp/hello.txt"), "content": .string(fileBody)]),
            "content": .array([.object(["type": .string("content"),
                                        "content": .object(["type": .string("text"),
                                                            "text": .string(String(repeating: "c",
                                                                                   count: 20_000))])])]),
        ]))
        let bound = transcript.bounded(itemCount: 400, textLimit: 16_384, mediaLimit: 32_768)
        guard case .tool(let stored) = bound.items[0] else { preconditionFailure("not a tool call") }
        precondition(stored.rawInput?.objectValue?["path"]?.stringValue == "/tmp/hello.txt",
                     "the shape around a capped leaf survives")
        precondition(
            stored.rawInput?.objectValue?["content"]?.stringValue == String(repeating: "f", count: 16_384),
            "a long input leaf is prefix-capped")
        precondition(stored.content == [.content(.text(String(repeating: "c", count: 16_384)))])
        let boundedData = try JSONEncoder().encode(bound)
        let boundedDecoded = try JSONDecoder().decode(ACPTranscript.self, from: boundedData)
        precondition(boundedDecoded == bound)

        // Diff texts follow the text cap; oversized media in tool content is elided.
        transcript = ACPTranscript()
        transcript.apply(toolCall("d1", "Edit file", body: [
            "content": .array([
                .object(["type": .string("diff"), "path": .string("/tmp/a"),
                         "oldText": .string(String(repeating: "o", count: 20_000)),
                         "newText": .string(String(repeating: "n", count: 20_000))]),
                .object(["type": .string("content"),
                         "content": .object(["type": .string("image"),
                                             "data": .string(String(repeating: "x", count: 40_000)),
                                             "mimeType": .string("image/png")])]),
                .object(["type": .string("content"),
                         "content": .object(["type": .string("audio"),
                                             "data": .string(String(repeating: "y", count: 40_000)),
                                             "mimeType": .string("audio/wav")])]),
            ]),
        ]))
        let bounded2 = transcript.bounded(itemCount: 400, textLimit: 16_384, mediaLimit: 32_768)
        guard case .tool(let stored2) = bounded2.items[0] else { preconditionFailure("not a tool call") }
        precondition(stored2.content[0] == .diff(path: "/tmp/a",
                                                 oldText: String(repeating: "o", count: 16_384),
                                                 newText: String(repeating: "n", count: 16_384)),
                     "both sides of a long diff are prefix-capped")
        precondition(stored2.content[1] == .content(.image(data: "", mimeType: "image/png")),
                     "an oversized tool-content image is elided")
        precondition(stored2.content[2] == .content(.audio(data: "", mimeType: "audio/wav")),
                     "an oversized tool-content audio is elided")

        // Statuses render by consequence: known stop reasons translate, failures keep the card.
        precondition(AgentStatusPresentation(status: .stopReason("end_turn")) == .hidden)
        precondition(
            AgentStatusPresentation(status: .stopReason("max_tokens"))
                == .quiet(String(localized: "Stopped: the output limit was reached.")))
        precondition(
            AgentStatusPresentation(status: .stopReason("max_turn_requests"))
                == .quiet(String(localized: "Stopped: the turn limit was reached.")))
        precondition(
            AgentStatusPresentation(status: .stopReason("refusal"))
                == .quiet(String(localized: "Stopped: the agent declined to continue.")))
        precondition(
            AgentStatusPresentation(status: .stopReason("something_new"))
                == .quiet(String(localized: "Stopped: something_new")),
            "an unknown reason prints verbatim")
        precondition(AgentStatusPresentation(status: .cancelled) == .quiet(String(localized: "Cancelled")))
        precondition(AgentStatusPresentation(status: .info("note")) == .quiet("note"))
        precondition(AgentStatusPresentation(status: .failure("boom")) == .card("boom"))

        // The approval card's options: ruled kinds first, unknown kinds appended and answerable.
        func option(_ id: String, _ name: String, _ kind: String) -> ACPPermission.Option {
            ACPPermission.Option(id: id, name: name, kind: kind)
        }
        let mixedKinds = [
            option("a", "Allow", "allow_once"),
            option("b", "Custom", "run_anyway"),
            option("c", "Deny", "reject_once"),
            option("d", "Custom 2", "approve"),
            option("e", "Always allow", "allow_always"),
        ]
        precondition(
            ACPPermission.ordered(mixedKinds).map(\.id) == ["c", "e", "a", "b", "d"],
            "reject, then allow, then the unknown kinds in the harness's order")
        precondition(ACPPermission.ordered([]).isEmpty)
        let known = [
            option("a", "Allow", "allow_once"), option("b", "Always allow", "allow_always"),
            option("c", "Deny", "reject_once"), option("d", "Always deny", "reject_always"),
        ]
        precondition(
            ACPPermission.ordered(known).map(\.kind)
                == ["reject_always", "reject_once", "allow_always", "allow_once"],
            "the ruled order, whatever order the harness sent")
        // Only the two known allow kinds are the affirmative; an allow_*-prefixed stranger is not.
        precondition(option("a", "Allow", "allow_once").isAllowing)
        precondition(option("b", "Always allow", "allow_always").isAllowing)
        precondition(!option("x", "Allow always", "allow_forever").isAllowing)
        precondition(option("c", "Deny", "reject_once").isDenying)
        precondition(!option("x", "Approve", "approve").isDenying && !option("y", "Run", "run_anyway").isDenying)
        // A known kind's kind names the answer; an unknown kind prints its own name.
        precondition(option("a", "ignored", "allow_once").buttonLabel == String(localized: "Allow once"))
        precondition(option("d", "ignored", "reject_always").buttonLabel == String(localized: "Always deny"))
        precondition(option("x", "Run it anyway", "run_anyway").buttonLabel == "Run it anyway")
        precondition(option("x", "  ", "run_anyway").buttonLabel == "run_anyway",
                     "an empty name falls back to the kind")
        let long = option("x", String(repeating: "w", count: 40), "run_anyway").buttonLabel
        precondition(long.count == 24 && long.hasSuffix("…"), "an unknown kind's name stays short")

        // The parser carries an unknown kind; only a malformed option fails the request closed.
        func permissionJSON(_ options: [String: JSONValue]...) -> JSONValue {
            .object([
                "sessionId": .string("s"),
                "toolCall": .object(["toolCallId": .string("t"), "title": .string("Run cargo test")]),
                "options": .array(options.map { .object($0) }),
            ])
        }
        let carried = ACPPermission(
            requestID: .number(1),
            params: permissionJSON(
                ["optionId": .string("a"), "name": .string("Allow"), "kind": .string("allow_once")],
                ["optionId": .string("b"), "name": .string("Deny"), "kind": .string("reject_once")],
                ["optionId": .string("c"), "name": .string("Allow for this project"),
                 "kind": .string("allow_session")],
            ),
            sessionID: "s")
        precondition(carried?.options.count == 3, "an unknown kind is carried, not rejected")
        precondition(
            ACPPermission.ordered(carried!.options).map(\.kind)
                == ["reject_once", "allow_once", "allow_session"],
            "the carried unknown kind answers last, as a plain button")
        precondition(
            ACPPermission(
                requestID: .number(1),
                params: permissionJSON(
                    ["optionId": .string("a"), "name": .string("Allow"), "kind": .string("")],
                ),
                sessionID: "s") == nil,
            "an empty kind still fails the request closed")
        precondition(
            ACPPermission(
                requestID: .number(1),
                params: permissionJSON(
                    ["optionId": .string("a"), "kind": .string("allow_once")],
                ),
                sessionID: "s") == nil,
            "a missing name still fails the request closed")

        print("ACP transcript: passed")
    }
}
