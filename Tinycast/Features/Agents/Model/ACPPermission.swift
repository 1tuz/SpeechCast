import Foundation

struct ACPPermission: Identifiable, Equatable, Sendable {
    struct Option: Identifiable, Equatable, Sendable {
        let id: String
        let name: String
        let kind: String
    }

    let requestID: JSONValue
    let toolCallID: String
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
        self.toolCallID = toolID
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
