import Foundation

@main
struct ACPEventTests {
    static func main() {
        func event(_ update: [String: JSONValue], session: String = "s") -> ACPEvent? {
            ACPEvent.parse(.object(["sessionId": .string(session), "update": .object(update)]), sessionID: "s")
        }
        let chunk: [String: JSONValue] = ["sessionUpdate": .string("agent_message_chunk"),
                                          "content": .object(["type": .string("text"), "text": .string(" hi ")])]
        precondition(event(chunk) == .text(" hi "))
        var user = chunk
        user["sessionUpdate"] = .string("user_message_chunk")
        precondition(event(user) == .user(" hi "))
        precondition(event(chunk, session: "other") == nil)
        user["content"] = .object(["type": .string("image"), "data": .string("secret")])
        precondition(event(user) == nil)
        precondition(event(["sessionUpdate": .string("tool_call"), "toolCallId": .string("t"),
                            "title": .string("Read file"), "rawInput": .string("secret")]) == .tool("Read file"))
        precondition(event(["sessionUpdate": .string("tool_call_update"), "toolCallId": .string("t"),
                            "rawInput": .string("secret")]) == nil)
        precondition(event(["sessionUpdate": .string("session_info_update"), "title": .string("Session")]) == .title("Session"))
        func usage(_ used: JSONValue, _ size: JSONValue) -> ACPEvent? {
            event(["sessionUpdate": .string("usage_update"), "used": used, "size": size])
        }
        precondition(usage(.number(10), .number(100)) == .usage(used: 10, size: 100))
        for invalid in [Double.infinity, Double.nan, Double.greatestFiniteMagnitude, -1, 1.5, Double(Int.max)] {
            precondition(usage(.number(invalid), .number(100)) == nil)
        }
        precondition(usage(.bool(true), .number(100)) == nil)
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
        precondition(request?.title == "Write file" && request?.options.count == 2 && request?.id == "number:1")
        precondition(permission(.string("1"), [allow])?.id != request?.id)
        precondition(permission(.null, [allow]) != nil)
        precondition(permission(.number(.infinity), [allow]) == nil)
        precondition(permission(.number(1.5), [allow]) == nil)
        precondition(permission(.string(" "), [allow]) == nil)
        precondition(permission(.bool(true), [allow]) == nil)
        precondition(permission(.number(1), [allow], session: "other") == nil)
        precondition(permission(.number(1), []) == nil)
        precondition(permission(.number(1), [allow, allow]) == nil)
        let unknown: JSONValue = .object(["optionId": .string("x"), "name": .string("X"), "kind": .string("custom")])
        precondition(permission(.number(1), [unknown]) == nil)
        let blank: JSONValue = .object(["optionId": .string(" "), "name": .string("X"), "kind": .string("allow_once")])
        precondition(permission(.number(1), [blank]) == nil)
        let noTitle = ACPPermission(requestID: .number(2), params: .object([
            "sessionId": .string("s"), "toolCall": .object(["toolCallId": .string("t")]), "options": .array([allow])
        ]), sessionID: "s")
        precondition(noTitle?.title == "t")
        print("ACP events: passed")
    }
}
