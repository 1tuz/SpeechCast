import Foundation

@main
struct ACPEventTests {
    static func main() {
        func event(_ update: [String: JSONValue], session: String = "s") -> ACPEvent? {
            ACPEvent.parse(.object(["sessionId": .string(session), "update": .object(update)]), sessionID: "s")
        }
        func chunk(_ kind: String, _ content: JSONValue, messageID: JSONValue? = nil) -> ACPEvent? {
            var update: [String: JSONValue] = ["sessionUpdate": .string(kind), "content": content]
            if let messageID { update["messageId"] = messageID }
            return event(update)
        }
        func text(_ value: String) -> JSONValue {
            .object(["type": .string("text"), "text": .string(value)])
        }

        // Message chunks of any type are delivered, with the chunk's message id when present.
        precondition(chunk("agent_message_chunk", text(" hi ")) == .agentMessage(id: nil, .text(" hi ")))
        precondition(chunk("agent_message_chunk", text(" hi "), messageID: .string("m1"))
            == .agentMessage(id: "m1", .text(" hi ")))
        precondition(chunk("user_message_chunk", text(" hi ")) == .userMessage(id: nil, .text(" hi ")))
        precondition(chunk("agent_thought_chunk", text(" thinking"))
            == .agentThought(id: nil, .text(" thinking")))
        precondition(chunk("agent_message_chunk", .object(["type": .string("image"), "data": .string("abc"),
                                                           "mimeType": .string("image/png")]))
            == .agentMessage(id: nil, .image(data: "abc", mimeType: "image/png")))
        // A replayed chunk carries the text at the top level instead of a content block.
        precondition(event(["sessionUpdate": .string("user_message_chunk"), "text": .string(" earlier")])
            == .userMessage(id: nil, .text(" earlier")))
        // Malformed chunks parse as nil.
        precondition(chunk("agent_message_chunk", .object(["type": .string("text")])) == nil)
        precondition(chunk("agent_message_chunk", .object(["type": .string("typewriter"), "text": .string("x")]))
            == nil)
        precondition(event(["sessionUpdate": .string("agent_message_chunk")]) == nil)
        precondition(event(["sessionUpdate": .string("agent_message_chunk"), "text": .number(3)]) == nil)
        precondition(event(["sessionUpdate": .string("agent_message_chunk"), "content": .string("plain")]) == nil)
        precondition(chunk("agent_message_chunk", text(" hi "), messageID: .string(" ")) == .agentMessage(id: nil, .text(" hi ")))

        // Another session, a missing update or a missing sessionUpdate name parse as nil.
        precondition(ACPEvent.parse(.object(["sessionId": .string("other"), "update": .object([
            "sessionUpdate": .string("agent_message_chunk"), "content": text(" hi ")])]), sessionID: "s") == nil)
        precondition(ACPEvent.parse(.string("junk"), sessionID: "s") == nil)
        precondition(ACPEvent.parse(.object(["sessionId": .string("s")]), sessionID: "s") == nil)
        precondition(event(["sessionUpdate": .string("agent_message_chunk"), "content": text(" ")], session: "") == nil)
        for unconsumed in ["available_commands_update", "compaction_update", "compaction_summary_chunk",
                           "subagent_update", "session_message", "session_message_chunk"] {
            precondition(event(["sessionUpdate": .string(unconsumed)]) == nil)
        }

        // A tool call: the opencode shape, kind and status mapping, content, locations, raw fields.
        guard case .toolCall(let write) = event(["sessionUpdate": .string("tool_call"),
                                                 "toolCallId": .string("call_1"), "name": .string("write"),
                                                 "title": .string("write"), "kind": .string("edit"),
                                                 "status": .string("pending"), "locations": .array([]),
                                                 "rawInput": .object([:])])! else { preconditionFailure() }
        precondition(write.id == "call_1" && write.title == "write" && write.name == "write")
        precondition(write.kind == .edit && write.status == .pending)
        precondition(write.locations.isEmpty && write.content.isEmpty && write.rawInput == .object([:]))
        guard case .toolCall(let unknown) = event(["sessionUpdate": .string("tool_call"),
                                                   "toolCallId": .string("t"), "title": .string("Odd"),
                                                   "kind": .string("transform"), "status": .string("paused)"),
                                                   "name": .null, "rawOutput": .null])! else { preconditionFailure() }
        precondition(unknown.kind == .other && unknown.status == nil && unknown.name == nil
            && unknown.rawOutput == nil)
        guard case .toolCall(let diff) = event(["sessionUpdate": .string("tool_call"),
                                                "toolCallId": .string("t"), "title": .string("Edit"),
                                                "content": .array([
                                                    .object(["type": .string("diff"), "path": .string("/tmp/a"),
                                                             "oldText": .null, "newText": .string("new")]),
                                                    .object(["type": .string("content"), "content": text("out")]),
                                                    .object(["type": .string("terminal"), "terminalId": .string("term")]),
                                                    .object(["type": .string("session"), "sessionId": .string("child")]),
                                                    .object(["type": .string("wat")]),
                                                ]),
                                                "locations": .array([
                                                    .object(["path": .string("/tmp/a"), "line": .number(4)]),
                                                    .object(["path": .string(" ")]),
                                                ])])! else { preconditionFailure() }
        precondition(diff.content == [.diff(path: "/tmp/a", oldText: nil, newText: "new"), .content(.text("out")),
                                      .terminal(id: "term"), .session(id: "child")])
        precondition(diff.diffs == [.diff(path: "/tmp/a", oldText: nil, newText: "new")])
        precondition(diff.locations == [ACPToolCall.Location(path: "/tmp/a", line: 4)])
        precondition(diff.changedPaths == ["/tmp/a"])
        precondition(event(["sessionUpdate": .string("tool_call"), "toolCallId": .string("t")]) == nil)
        precondition(event(["sessionUpdate": .string("tool_call"), "title": .string("No id")]) == nil)
        precondition(event(["sessionUpdate": .string("tool_call"), "toolCallId": .string(" "),
                            "title": .string("Blank id")]) == nil)
        precondition(event(["sessionUpdate": .string("tool_call"), "toolCallId": .string("t"),
                            "title": .string(" ")]) == nil)

        // An MCP tool call: no name, a "<server>: <tool>" title, rawInput {server, tool}.
        guard case .toolCall(let mcp) = event(["sessionUpdate": .string("tool_call"), "toolCallId": .string("t"),
                                               "title": .string("peekaboo: click"),
                                               "rawInput": .object(["server": .string("peekaboo"),
                                                                    "tool": .string("click"),
                                                                    "arguments": .object([:])])])! else {
            preconditionFailure()
        }
        precondition(mcp.name == nil && mcp.tool == "click" && mcp.server == "peekaboo")

        // The Codex terminal fields arrive in _meta.
        let meta: JSONValue = .object(["terminal_output_delta": .object(["data": .string("hi\n")]),
                                       "terminal_exit": .object(["exit_code": .number(3)])])
        guard case .toolCall(let terminal) = event(["sessionUpdate": .string("tool_call"),
                                                    "toolCallId": .string("t"), "title": .string("Run"),
                                                    "_meta": meta])! else { preconditionFailure() }
        precondition(terminal.terminalOutput == "hi\n" && terminal.terminalExitCode == 3)

        // A tool call update: only a tool call id is required; status null leaves the field alone.
        guard case .toolCallUpdate(let updateID, let patch) = event(["sessionUpdate": .string("tool_call_update"),
                                                                     "toolCallId": .string("t"), "status": .null,
                                                                     "rawInput": .null, "rawOutput": .null])! else {
            preconditionFailure()
        }
        precondition(updateID == "t" && patch.status == nil && patch.title == nil && patch.content == nil
            && patch.rawInput == nil && patch.rawOutput == nil
            && patch.terminalOutput == nil && patch.terminalExitCode == nil)
        let updateMeta: JSONValue = .object(["terminal_output_delta": .object(["data": .string("more")]),
                                             "terminal_exit": .object(["exit_code": .number(0)])])
        guard case .toolCallUpdate(_, let terminalPatch) = event(["sessionUpdate": .string("tool_call_update"),
                                                                  "toolCallId": .string("t"),
                                                                  "_meta": updateMeta])! else { preconditionFailure() }
        precondition(terminalPatch.terminalOutput == "more" && terminalPatch.terminalExitCode == 0)
        precondition(event(["sessionUpdate": .string("tool_call_update"), "title": .string("No id")]) == nil)

        // Plans: the unversioned checklist, items and markdown updates, removals.
        precondition(event(["sessionUpdate": .string("plan"), "entries": .array([
            .object(["content": .string("Do it"), "priority": .string("high"), "status": .string("pending")]),
        ])]) == .plan([ACPPlan.Entry(content: "Do it", priority: .high, status: .pending)]))
        precondition(event(["sessionUpdate": .string("plan"), "entries": .array([])]) == .plan([]))
        precondition(event(["sessionUpdate": .string("plan"), "entries": .array([
            .object(["content": .string("Do it"), "priority": .string("urgent"), "status": .string("pending")]),
        ])]) == nil)
        precondition(event(["sessionUpdate": .string("plan")]) == nil)
        precondition(event(["sessionUpdate": .string("plan_update"), "plan": .object([
            "type": .string("items"), "planId": .string("plan-1"),
            "entries": .array([.object(["content": .string("Step"), "priority": .string("low"),
                                        "status": .string("completed")])]),
        ])]) == .planUpdate(ACPPlan(id: "plan-1", source: .items(
            [ACPPlan.Entry(content: "Step", priority: .low, status: .completed)]))))
        precondition(event(["sessionUpdate": .string("plan_update"), "plan": .object([
            "type": .string("markdown"), "planId": .string("md"), "content": .string("# Plan"), "path": .null,
        ])]) == .planUpdate(ACPPlan(id: "md", source: .markdown(content: "# Plan", path: nil))))
        precondition(event(["sessionUpdate": .string("plan_update"),
                            "plan": .object(["type": .string("items"), "entries": .array([])])]) == nil)
        precondition(event(["sessionUpdate": .string("plan_update")]) == nil)
        precondition(event(["sessionUpdate": .string("plan_removed"), "planId": .string("plan-1")])
            == .planRemoved(id: "plan-1"))
        precondition(event(["sessionUpdate": .string("plan_removed"), "planId": .string(" ")]) == nil)
        precondition(event(["sessionUpdate": .string("current_mode_update"), "currentModeId": .string("agent")])
            == .currentMode(id: "agent"))
        precondition(event(["sessionUpdate": .string("current_mode_update")]) == nil)

        // Config options: select options only, booleans and junk filtered.
        func option(_ id: String, _ type: String, _ category: String) -> JSONValue {
            .object(["id": .string(id), "name": .string(id), "type": .string(type),
                     "category": .string(category), "currentValue": .string("v"),
                     "options": .array([.object(["value": .string("v"), "name": .string(id)])])])
        }
        guard case .configOptions(let options) = event(["sessionUpdate": .string("config_option_update"),
                                                         "configOptions": .array([option("model", "select", "model"),
                                                                                  option("brave", "boolean", "speed"),
                                                                                  .string("junk")])])! else {
            preconditionFailure()
        }
        precondition(options.count == 1 && options[0].id == "model" && options[0].category == .model)
        precondition(event(["sessionUpdate": .string("config_option_update")]) == nil)

        // Session info: a title, an updatedAt, or both; neither is malformed.
        precondition(event(["sessionUpdate": .string("session_info_update"), "title": .string("Session")])
            == .sessionInfo(ACPEvent.SessionInfo(title: "Session", updatedAt: nil)))
        precondition(event(["sessionUpdate": .string("session_info_update"), "title": .null,
                            "updatedAt": .string("2026-12-18T09:23:01Z")])
            == .sessionInfo(ACPEvent.SessionInfo(title: nil, updatedAt: "2026-12-18T09:23:01Z")))
        precondition(event(["sessionUpdate": .string("session_info_update")]) == nil)
        precondition(event(["sessionUpdate": .string("session_info_update"), "title": .null]) == nil)

        // Usage: token counts and optional cost.
        func usage(_ used: JSONValue, _ size: JSONValue, _ cost: JSONValue? = nil) -> ACPEvent? {
            var update: [String: JSONValue] = ["sessionUpdate": .string("usage_update"), "used": used, "size": size]
            if let cost { update["cost"] = cost }
            return event(update)
        }
        precondition(usage(.number(10), .number(100)) == .usage(ACPUsage(used: 10, size: 100, cost: nil)))
        precondition(usage(.number(10), .number(100), .object(["amount": .number(0), "currency": .string("USD")]))
            == .usage(ACPUsage(used: 10, size: 100, cost: ACPUsage.Cost(amount: 0, currency: "USD"))))
        precondition(usage(.number(10), .number(100), .null) == .usage(ACPUsage(used: 10, size: 100, cost: nil)))
        precondition(usage(.number(10), .number(100), .object(["amount": .number(0)])) == nil)
        precondition(usage(.number(10), .number(100), .object(["amount": .number(0), "currency": .string(" ")]))
            == nil)
        precondition(usage(.number(10), .number(100), .string("cheap")) == nil)
        for invalid in [Double.infinity, Double.nan, Double.greatestFiniteMagnitude, -1, 1.5, Double(Int.max)] {
            precondition(usage(.number(invalid), .number(100)) == nil)
        }
        precondition(usage(.bool(true), .number(100)) == nil)
        precondition(usage(.number(10), .null) == nil)

        // Notices: severity mapping and a fresh id per parse.
        func notice(_ severity: String) -> ACPNotice {
            guard case .notice(let parsed) = event(["sessionUpdate": .string("notice"),
                                                    "severity": .string(severity), "title": .string("Heads up"),
                                                    "description": .string("Detail.")])! else {
                preconditionFailure()
            }
            return parsed
        }
        precondition(notice("info").severity == .info && notice("warning").severity == .warning)
        precondition(notice("error").severity == .error && notice("emergency").severity == .other("emergency"))
        precondition(notice("info").title == "Heads up" && notice("info").description == "Detail.")
        precondition(notice("info").id != notice("info").id)
        precondition(event(["sessionUpdate": .string("notice"), "severity": .string("info")]) == nil)
        precondition(event(["sessionUpdate": .string("notice"), "title": .string("No severity")]) == nil)

        // The request parser: which ids, sessions and options it accepts, and what it carries.
        let tool: JSONValue = .object(["toolCallId": .string("t"), "title": .string("Write file"),
                                       "rawInput": .string("secret")])
        let allow: JSONValue = .object(["optionId": .string("a"), "name": .string("Allow"), "kind": .string("allow_once")])
        let deny: JSONValue = .object(["optionId": .string("d"), "name": .string("Deny"), "kind": .string("reject_always")])
        func permission(_ id: JSONValue, _ options: [JSONValue], session: String = "s") -> ACPPermission? {
            ACPPermission(requestID: id, params: .object(["sessionId": .string(session), "toolCall": tool,
                                                          "options": .array(options)]), sessionID: "s")
        }
        let request = permission(.number(1), [allow, deny])
        precondition(request?.details?.contains("secret") == true)
        precondition(request?.title == "Write file" && request?.toolCallID == "t"
            && request?.options.count == 2 && request?.id == "number:1")
        precondition(permission(.string("1"), [allow])?.id != request?.id)
        precondition(permission(.null, [allow]) != nil)
        precondition(permission(.number(.infinity), [allow]) == nil)
        precondition(permission(.number(1.5), [allow]) == nil)
        precondition(permission(.string(" "), [allow]) == nil)
        precondition(permission(.bool(true), [allow]) == nil)
        precondition(permission(.number(1), [allow], session: "other") == nil)
        precondition(permission(.number(1), []) == nil)
        precondition(permission(.number(1), [allow, allow]) == nil)
        let custom: JSONValue = .object(["optionId": .string("x"), "name": .string("X"), "kind": .string("custom")])
        let carried = permission(.number(1), [custom])
        precondition(carried != nil && carried?.options.count == 1,
                     "an unknown kind is carried, never dropped")
        precondition(carried?.options[0].isAllowing == false && carried?.options[0].isDenying == false)
        precondition(carried?.id == request?.id && carried?.title == "Write file"
            && carried?.toolCallID == "t")
        let blank: JSONValue = .object(["optionId": .string(" "), "name": .string("X"), "kind": .string("allow_once")])
        precondition(permission(.number(1), [blank]) == nil)
        let noTitle = ACPPermission(requestID: .number(2), params: .object([
            "sessionId": .string("s"), "toolCall": .object(["toolCallId": .string("t")]), "options": .array([allow])
        ]), sessionID: "s")
        precondition(noTitle?.title == "t" && noTitle?.toolCallID == "t")
        print("ACP events: passed")
    }
}
