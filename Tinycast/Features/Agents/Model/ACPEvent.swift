import Foundation

enum ACPEvent: Equatable, Sendable {
    case text(String)
    case user(String)
    case tool(String)
    case usage(used: Int, size: Int)
    case title(String)

    static func parse(_ params: JSONValue, sessionID: String) -> ACPEvent? {
        guard !sessionID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let object = params.objectValue, object["sessionId"]?.stringValue == sessionID,
              let update = object["update"]?.objectValue,
              let type = update["sessionUpdate"]?.stringValue else { return nil }
        switch type {
        case "agent_message_chunk", "user_message_chunk":
            guard let content = update["content"]?.objectValue,
                  content["type"]?.stringValue == "text", let text = content["text"]?.stringValue else { return nil }
            return type == "agent_message_chunk" ? .text(text) : .user(text)
        case "tool_call", "tool_call_update":
            guard nonempty(update["toolCallId"]?.stringValue) != nil,
                  let title = nonempty(update["title"]?.stringValue) else { return nil }
            return .tool(title)
        case "usage_update":
            guard let used = nonnegativeInteger(update["used"]),
                  let size = nonnegativeInteger(update["size"]) else { return nil }
            return .usage(used: used, size: size)
        case "session_info_update":
            guard let title = nonempty(update["title"]?.stringValue) else { return nil }
            return .title(title)
        default: return nil
        }
    }
}

struct ACPPermission: Identifiable, Equatable, Sendable {
    struct Option: Identifiable, Equatable, Sendable {
        let id: String
        let name: String
        let kind: String
    }

    let requestID: JSONValue
    let title: String
    let details: String?
    let options: [Option]
    let id: String

    init?(requestID: JSONValue, params: JSONValue, sessionID: String) {
        let identifier: String
        switch requestID {
        case .null: identifier = "null"
        case .string(let value):
            guard nonempty(value) != nil else { return nil }
            identifier = "string:\(value)"
        case .number(let value):
            guard let number = Int64(exactly: value) else { return nil }
            identifier = "number:\(number)"
        default: return nil
        }
        guard !sessionID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let object = params.objectValue, object["sessionId"]?.stringValue == sessionID,
              let tool = object["toolCall"]?.objectValue,
              let toolID = nonempty(tool["toolCallId"]?.stringValue),
              let rawOptions = object["options"]?.arrayValue, !rawOptions.isEmpty else { return nil }
        let kinds = Set(["allow_once", "allow_always", "reject_once", "reject_always"])
        var options: [Option] = []
        var ids: Set<String> = []
        for raw in rawOptions {
            guard let object = raw.objectValue,
                  let id = nonempty(object["optionId"]?.stringValue), ids.insert(id).inserted,
                  let name = nonempty(object["name"]?.stringValue),
                  let kind = object["kind"]?.stringValue, kinds.contains(kind) else { return nil }
            options.append(Option(id: id, name: name, kind: kind))
        }
        self.requestID = requestID
        self.title = nonempty(tool["title"]?.stringValue) ?? toolID
        let detailFields = tool.filter { ["rawInput", "locations", "content", "kind"].contains($0.key) }
        if !detailFields.isEmpty,
           let data = try? JSONSerialization.data(withJSONObject: detailFields.mapValues(\.jsonObject),
                                                  options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]),
           let text = String(data: data, encoding: .utf8) {
            self.details = text
        } else {
            self.details = nil
        }
        self.options = options
        self.id = identifier
    }
}

private func nonempty(_ value: String?) -> String? {
    guard let value, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
    return value
}

private func nonnegativeInteger(_ value: JSONValue?) -> Int? {
    guard let number = value?.doubleValue, number >= 0 else { return nil }
    return Int(exactly: number)
}
