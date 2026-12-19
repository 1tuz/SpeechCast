import Foundation

struct ACPToolCall: Identifiable, Equatable, Sendable, Codable {
    enum Kind: String, Sendable, Codable {
        case read, edit, delete, move, search, execute, think, fetch
        case switchMode = "switch_mode"
        case other

        // An agent may invent kinds; a transcript must still carry the call.
        init(from decoder: any Decoder) throws {
            let raw = try decoder.singleValueContainer().decode(String.self)
            self = Kind(rawValue: raw) ?? .other
        }
    }

    enum Status: String, Sendable, Codable {
        case pending
        case inProgress = "in_progress"
        case completed
        case failed
    }

    enum Content: Equatable, Sendable, Codable {
        case content(ACPContentBlock)
        case diff(path: String, oldText: String?, newText: String)
        case terminal(id: String)
        case session(id: String)
    }

    struct Location: Equatable, Sendable, Codable {
        let path: String
        let line: Int?
    }

    /// Transient view of a `tool_call_update`; present fields replace, a JSON `null` is omission like
    /// for every other field, deltas append.
    struct Patch: Equatable, Sendable {
        let title: String?
        let name: String?
        let kind: Kind?
        let status: Status?
        let content: [Content]?
        let locations: [Location]?
        let rawInput: JSONValue?
        let rawOutput: JSONValue?
        let terminalOutput: String?
        let terminalExitCode: Int?

        init(_ json: JSONValue) {
            let object = json.objectValue ?? [:]
            title = nonempty(object["title"]?.stringValue)
            name = nonempty(object["name"]?.stringValue)
            if let raw = object["kind"]?.stringValue { kind = Kind(rawValue: raw) ?? .other } else { kind = nil }
            status = object["status"]?.stringValue.flatMap(Status.init(rawValue:))
            content = object["content"]?.arrayValue.map { $0.compactMap(ACPToolCall.content) }
            locations = object["locations"]?.arrayValue.map { $0.compactMap(ACPToolCall.location) }
            rawInput = ACPToolCall.rawField("rawInput", of: object)
            rawOutput = ACPToolCall.rawField("rawOutput", of: object)
            let meta = object["_meta"]?.objectValue
            terminalOutput = meta?["terminal_output_delta"]?.objectValue?["data"]?.stringValue
            terminalExitCode = meta?["terminal_exit"]?.objectValue?["exit_code"]?.intValue
        }
    }

    let id: String
    var title: String
    var name: String?
    var kind: Kind?
    var status: Status?
    var content: [Content]
    var locations: [Location]
    var rawInput: JSONValue?
    var rawOutput: JSONValue?
    var terminalOutput: String?
    var terminalExitCode: Int?

    init?(_ json: JSONValue) {
        guard let object = json.objectValue,
              let id = nonempty(object["toolCallId"]?.stringValue),
              let title = nonempty(object["title"]?.stringValue) else { return nil }
        self.id = id
        self.title = title
        self.name = nonempty(object["name"]?.stringValue)
        if let raw = object["kind"]?.stringValue { kind = Kind(rawValue: raw) ?? .other } else { kind = nil }
        status = object["status"]?.stringValue.flatMap(Status.init(rawValue:))
        content = object["content"]?.arrayValue.map { $0.compactMap(Self.content) } ?? []
        locations = object["locations"]?.arrayValue.map { $0.compactMap(Self.location) } ?? []
        rawInput = Self.rawField("rawInput", of: object)
        rawOutput = Self.rawField("rawOutput", of: object)
        let meta = object["_meta"]?.objectValue
        terminalOutput = meta?["terminal_output_delta"]?.objectValue?["data"]?.stringValue
        terminalExitCode = meta?["terminal_exit"]?.objectValue?["exit_code"]?.intValue
    }

    mutating func apply(_ patch: Patch) {
        if let title = patch.title { self.title = title }
        if let name = patch.name { self.name = name }
        if let kind = patch.kind { self.kind = kind }
        if let status = patch.status { self.status = status }
        if let content = patch.content { self.content = content }
        if let locations = patch.locations { self.locations = locations }
        if let rawInput = patch.rawInput { self.rawInput = rawInput }
        if let rawOutput = patch.rawOutput { self.rawOutput = rawOutput }
        if let delta = patch.terminalOutput { terminalOutput = (terminalOutput ?? "") + delta }
        if let code = patch.terminalExitCode { terminalExitCode = code }
    }

    var tool: String? {
        if let name { return name }
        guard rawInput?.objectValue?["server"] != nil else { return nil }
        return rawInput?.objectValue?["tool"]?.stringValue
    }

    var server: String? {
        guard rawInput?.objectValue?["tool"] != nil else { return nil }
        return rawInput?.objectValue?["server"]?.stringValue
    }

    var diffs: [Content] {
        content.filter { if case .diff = $0 { return true } else { return false } }
    }

    var changedPaths: [String] {
        var paths: [String] = []
        func record(_ path: String) {
            guard !paths.contains(path) else { return }
            paths.append(path)
        }
        for item in content {
            if case .diff(let path, _, _) = item { record(path) }
        }
        if kind == .edit || kind == .delete || kind == .move {
            for location in locations { record(location.path) }
        }
        return paths
    }

    private static func content(_ json: JSONValue) -> Content? {
        guard let object = json.objectValue else { return nil }
        switch object["type"]?.stringValue {
        case "content":
            return object["content"].flatMap(ACPContentBlock.init).map(Content.content)
        case "diff":
            guard let path = nonempty(object["path"]?.stringValue),
                  let newText = object["newText"]?.stringValue else { return nil }
            return .diff(path: path, oldText: object["oldText"]?.stringValue, newText: newText)
        case "terminal":
            guard let id = nonempty(object["terminalId"]?.stringValue) else { return nil }
            return .terminal(id: id)
        case "session":
            guard let id = nonempty(object["sessionId"]?.stringValue) else { return nil }
            return .session(id: id)
        default:
            return nil
        }
    }

    private static func location(_ json: JSONValue) -> Location? {
        guard let object = json.objectValue, let path = nonempty(object["path"]?.stringValue) else { return nil }
        return Location(path: path, line: object["line"]?.intValue)
    }

    private static func rawField(_ key: String, of object: [String: JSONValue]) -> JSONValue? {
        guard let value = object[key], value != .null else { return nil }
        return value
    }
}

extension ACPToolCall {
    /// The approval card's evidence: the command with its arguments, or a path — never raw JSON.
    /// Nil when the input names neither, so the caller falls back to the request's own details.
    var inputSummary: String? {
        guard let input = rawInput, input != .null else { return nil }
        guard let object = input.objectValue else { return nonempty(input.stringValue) }
        let arguments = (object["args"] ?? object["arguments"])?.arrayValue?.map {
            $0.stringValue ?? "\($0.jsonObject)"
        } ?? []
        if let command = object["command"]?.stringValue ?? object["cmd"]?.stringValue {
            let line = ([command] + arguments).joined(separator: " ")
            return nonempty(line)
        }
        let paths = ["path", "file_path", "file", "url"].compactMap { object[$0]?.stringValue }
        return paths.isEmpty ? nil : paths.joined(separator: "\n")
    }
}
