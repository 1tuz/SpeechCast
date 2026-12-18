import Foundation

enum ACPEvent: Equatable, Sendable {
    case agentMessage(id: String?, ACPContentBlock)
    case agentThought(id: String?, ACPContentBlock)
    case userMessage(id: String?, ACPContentBlock)
    case toolCall(ACPToolCall)
    case toolCallUpdate(id: String, ACPToolCall.Patch)
    case plan([ACPPlan.Entry])
    case planUpdate(ACPPlan)
    case planRemoved(id: String)
    case currentMode(id: String)
    case configOptions([ACPConfigOption])
    case sessionInfo(SessionInfo)
    case usage(ACPUsage)
    case notice(ACPNotice)

    struct SessionInfo: Equatable, Sendable {
        let title: String?
        let updatedAt: String?
    }

    /// Nil for another session, a malformed update, or a `sessionUpdate` this model does not consume.
    static func parse(_ params: JSONValue, sessionID: String) -> ACPEvent? {
        guard !sessionID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let object = params.objectValue, object["sessionId"]?.stringValue == sessionID,
              let update = object["update"]?.objectValue,
              let type = update["sessionUpdate"]?.stringValue else { return nil }
        switch type {
        case "agent_message_chunk":
            guard let (id, block) = chunk(update) else { return nil }
            return .agentMessage(id: id, block)
        case "user_message_chunk":
            guard let (id, block) = chunk(update) else { return nil }
            return .userMessage(id: id, block)
        case "agent_thought_chunk":
            guard let (id, block) = chunk(update) else { return nil }
            return .agentThought(id: id, block)
        case "tool_call":
            guard let call = ACPToolCall(.object(update)) else { return nil }
            return .toolCall(call)
        case "tool_call_update":
            guard let id = nonempty(update["toolCallId"]?.stringValue) else { return nil }
            return .toolCallUpdate(id: id, ACPToolCall.Patch(.object(update)))
        case "plan":
            guard let entries = entries(update["entries"]) else { return nil }
            return .plan(entries)
        case "plan_update":
            guard let plan = plan(update["plan"]) else { return nil }
            return .planUpdate(plan)
        case "plan_removed":
            guard let id = nonempty(update["planId"]?.stringValue) else { return nil }
            return .planRemoved(id: id)
        case "current_mode_update":
            guard let id = nonempty(update["currentModeId"]?.stringValue) else { return nil }
            return .currentMode(id: id)
        case "config_option_update":
            guard let rawOptions = update["configOptions"]?.arrayValue else { return nil }
            return .configOptions(rawOptions.compactMap(ACPConfigOption.init))
        case "session_info_update":
            let title = nonempty(update["title"]?.stringValue)
            let updatedAt = nonempty(update["updatedAt"]?.stringValue)
            guard title != nil || updatedAt != nil else { return nil }
            return .sessionInfo(SessionInfo(title: title, updatedAt: updatedAt))
        case "usage_update":
            return usage(update)
        case "notice":
            return notice(update)
        default:
            return nil
        }
    }

    // A replayed chunk may carry the text at the top level instead of a content block.
    private static func chunk(_ update: [String: JSONValue]) -> (String?, ACPContentBlock)? {
        let block: ACPContentBlock?
        if let content = update["content"] {
            block = ACPContentBlock(content)
        } else if let text = update["text"]?.stringValue {
            block = .text(text)
        } else {
            block = nil
        }
        guard let block else { return nil }
        return (nonempty(update["messageId"]?.stringValue), block)
    }

    private static func entries(_ json: JSONValue?) -> [ACPPlan.Entry]? {
        guard let rawEntries = json?.arrayValue else { return nil }
        var parsed: [ACPPlan.Entry] = []
        for raw in rawEntries {
            guard let object = raw.objectValue, let content = object["content"]?.stringValue,
                  let priority = object["priority"]?.stringValue.flatMap(ACPPlan.Entry.Priority.init(rawValue:)),
                  let status = object["status"]?.stringValue.flatMap(ACPPlan.Entry.Status.init(rawValue:)) else {
                return nil
            }
            parsed.append(ACPPlan.Entry(content: content, priority: priority, status: status))
        }
        return parsed
    }

    private static func plan(_ json: JSONValue?) -> ACPPlan? {
        guard let object = json?.objectValue, let id = nonempty(object["planId"]?.stringValue) else { return nil }
        switch object["type"]?.stringValue {
        case "items":
            guard let items = entries(object["entries"]) else { return nil }
            return ACPPlan(id: id, source: .items(items))
        case "markdown":
            guard let content = object["content"]?.stringValue else { return nil }
            return ACPPlan(id: id, source: .markdown(content: content, path: object["path"]?.stringValue))
        default:
            return nil
        }
    }

    private static func usage(_ update: [String: JSONValue]) -> ACPEvent? {
        guard let used = nonnegativeInteger(update["used"]),
              let size = nonnegativeInteger(update["size"]) else { return nil }
        var cost: ACPUsage.Cost?
        if let raw = update["cost"], raw != .null {
            guard let object = raw.objectValue, let amount = object["amount"]?.doubleValue,
                  let currency = nonempty(object["currency"]?.stringValue) else { return nil }
            cost = ACPUsage.Cost(amount: amount, currency: currency)
        }
        return .usage(ACPUsage(used: used, size: size, cost: cost))
    }

    private static func notice(_ update: [String: JSONValue]) -> ACPEvent? {
        guard let title = nonempty(update["title"]?.stringValue),
              let rawSeverity = update["severity"]?.stringValue else { return nil }
        let severity: ACPNotice.Severity
        switch rawSeverity {
        case "info": severity = .info
        case "warning": severity = .warning
        case "error": severity = .error
        default: severity = .other(rawSeverity)
        }
        return .notice(ACPNotice(severity: severity, title: title, description: update["description"]?.stringValue))
    }

    private static func nonnegativeInteger(_ value: JSONValue?) -> Int? {
        guard let number = value?.doubleValue, number >= 0 else { return nil }
        return Int(exactly: number)
    }
}
