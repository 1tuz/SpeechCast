import Foundation

struct ACPSessionOptions: Equatable, Sendable, Codable {
    struct ACPMode: Identifiable, Equatable, Sendable, Codable {
        let id: String
        let name: String
        let description: String?
    }

    private(set) var modes: [ACPMode] = []
    private(set) var currentModeID: String?
    private(set) var configOptions: [ACPConfigOption] = []

    /// Reads the `modes`/`configOptions` of a `session/new`, `session/load`, `session/resume` or
    /// `session/options` result; nil when neither key is present.
    init?(_ json: JSONValue) {
        guard let object = json.objectValue, object["modes"] != nil || object["configOptions"] != nil else {
            return nil
        }
        if let state = object["modes"]?.objectValue {
            for raw in state["availableModes"]?.arrayValue ?? [] {
                guard let mode = raw.objectValue, let id = nonempty(mode["id"]?.stringValue),
                      let name = nonempty(mode["name"]?.stringValue) else { continue }
                modes.append(ACPMode(id: id, name: name, description: mode["description"]?.stringValue))
            }
            currentModeID = nonempty(state["currentModeId"]?.stringValue)
        }
        for raw in object["configOptions"]?.arrayValue ?? [] {
            if let option = ACPConfigOption(raw) { configOptions.append(option) }
        }
    }

    mutating func replaceOptions(_ options: [ACPConfigOption]) {
        configOptions = options
    }

    /// A `current_mode_update` names the active mode; the setup responses carry it inline.
    mutating func setCurrentModeID(_ id: String) {
        currentModeID = id
    }

    var model: ACPConfigOption? {
        configOptions.first { $0.category == .model }
    }

    var mode: ACPMode? {
        guard let currentModeID else { return nil }
        return modes.first { $0.id == currentModeID }
    }

    var modeOption: ACPConfigOption? {
        configOptions.first { $0.category == .mode }
    }
}
