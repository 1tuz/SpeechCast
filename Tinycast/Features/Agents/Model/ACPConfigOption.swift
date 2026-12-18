import Foundation

struct ACPConfigOption: Identifiable, Equatable, Sendable, Codable {
    /// A closed set the spec reserves plus any custom value an agent sends; never a switch target.
    struct Category: RawRepresentable, Hashable, Sendable, Codable {
        let rawValue: String

        static let mode = Category(rawValue: "mode")
        static let model = Category(rawValue: "model")
        static let modelConfig = Category(rawValue: "model_config")
        static let speed = Category(rawValue: "speed")
        static let thoughtLevel = Category(rawValue: "thought_level")
    }

    struct Choice: Equatable, Sendable, Codable {
        let value: String
        let name: String
        let description: String?
        let group: String?
    }

    let id: String
    let name: String
    let description: String?
    let category: Category?
    let currentValue: String?
    let choices: [Choice]

    /// Select options only; a boolean option is not consumed and parses as nil.
    init?(_ json: JSONValue) {
        guard let object = json.objectValue, object["type"]?.stringValue == "select",
              let id = nonempty(object["id"]?.stringValue),
              let name = nonempty(object["name"]?.stringValue),
              let rawOptions = object["options"]?.arrayValue else { return nil }
        var choices: [Choice] = []
        for raw in rawOptions {
            guard let element = raw.objectValue else { continue }
            if let grouped = element["options"]?.arrayValue, let group = nonempty(element["group"]?.stringValue) {
                for item in grouped {
                    guard let option = item.objectValue, let value = option["value"]?.stringValue,
                          let choiceName = nonempty(option["name"]?.stringValue) else { continue }
                    choices.append(Choice(value: value, name: choiceName,
                                          description: option["description"]?.stringValue, group: group))
                }
            } else if let value = element["value"]?.stringValue,
                      let choiceName = nonempty(element["name"]?.stringValue) {
                choices.append(Choice(value: value, name: choiceName,
                                      description: element["description"]?.stringValue, group: nil))
            }
        }
        self.id = id
        self.name = name
        self.description = object["description"]?.stringValue
        self.category = object["category"]?.stringValue.map(Category.init(rawValue:))
        self.currentValue = object["currentValue"]?.stringValue
        self.choices = choices
    }
}
