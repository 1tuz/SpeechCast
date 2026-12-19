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
        var options: [Option] = []
        var ids: Set<String> = []
        for raw in rawOptions {
            // Any non-empty kind is carried: rejecting would auto-cancel an answerable request.
            guard let object = raw.objectValue,
                  let id = nonempty(object["optionId"]?.stringValue), ids.insert(id).inserted,
                  let name = nonempty(object["name"]?.stringValue),
                  let kind = nonempty(object["kind"]?.stringValue) else { return nil }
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

extension ACPPermission {
    /// Ruled kinds first, then unknown kinds in the harness's order; nothing sits unanswerable.
    static func ordered(_ options: [Option]) -> [Option] {
        Self.knownOrder.flatMap { kind in options.filter { $0.kind == kind } }
            + options.filter { !Self.knownOrder.contains($0.kind) }
    }

    static let knownOrder = ["reject_always", "reject_once", "allow_always", "allow_once"]
}

extension ACPPermission.Option {
    /// Only the two known allow kinds are the affirmative; an allow_-prefixed stranger is not.
    var isAllowing: Bool {
        kind == "allow_once" || kind == "allow_always"
    }

    /// Only the two known reject kinds read as destructive; an unknown kind takes no side.
    var isDenying: Bool {
        kind == "reject_once" || kind == "reject_always"
    }

    /// The button's word: the ruled label, else the option's name, or the kind when unnamed.
    var buttonLabel: String {
        switch kind {
        case "allow_once": return String(localized: "Allow once")
        case "allow_always": return String(localized: "Always allow")
        case "reject_always": return String(localized: "Always deny")
        case "reject_once": return String(localized: "Deny once")
        default:
            let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard trimmed.count > Self.labelLimit else { return trimmed.isEmpty ? kind : trimmed }
            return String(trimmed.prefix(Self.labelLimit - 1)) + "…"
        }
    }

    static let labelLimit = 24
}
