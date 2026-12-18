import Foundation

enum ACPAuthState: String, Sendable, Codable {
    case authenticated
    case unauthenticated
    case notRequired = "not_required"
    case unknown

    // A state the model does not know still decodes, as the nearest it can express.
    init(from decoder: any Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = ACPAuthState(rawValue: raw) ?? .unknown
    }
}

struct ACPAuthStatus: Equatable, Sendable, Codable {
    struct Account: Equatable, Sendable, Codable {
        let label: String
        let description: String?
        let isActive: Bool?
        let name: String?
    }

    struct Method: Equatable, Sendable, Codable {
        let id: String
        let name: String
        let description: String?
        let isTerminal: Bool

        init?(_ json: JSONValue) {
            guard let object = json.objectValue, let id = nonempty(object["id"]?.stringValue),
                  let name = nonempty(object["name"]?.stringValue) else { return nil }
            self.id = id
            self.name = name
            description = object["description"]?.stringValue
            isTerminal = object["type"]?.stringValue == "terminal"
        }
    }

    let state: ACPAuthState
    let accounts: [Account]

    /// Parses an `auth/status` result.
    init?(_ json: JSONValue) {
        guard let object = json.objectValue, let state = Self.parseState(object) else { return nil }
        self.state = state
        accounts = Self.parseAccounts(object)
    }

    /// Parses the `auth/status_update` notification; the legacy `_auth/status_update` is not handed over.
    static func parseUpdate(_ params: JSONValue) -> ACPAuthStatus? {
        guard let object = params.objectValue, let state = Self.parseState(object) else { return nil }
        return ACPAuthStatus(state: state, accounts: Self.parseAccounts(object))
    }

    private init(state: ACPAuthState, accounts: [Account]) {
        self.state = state
        self.accounts = accounts
    }

    private static func parseState(_ object: [String: JSONValue]) -> ACPAuthState? {
        guard let raw = object["state"]?.stringValue else { return nil }
        return ACPAuthState(rawValue: raw) ?? .unknown
    }

    private static func parseAccounts(_ object: [String: JSONValue]) -> [Account] {
        var accounts: [Account] = []
        for raw in object["accounts"]?.arrayValue ?? [] {
            guard let entry = raw.objectValue, let label = nonempty(entry["label"]?.stringValue) else { continue }
            accounts.append(Account(label: label, description: entry["description"]?.stringValue,
                                    isActive: entry["active"]?.boolValue, name: entry["name"]?.stringValue))
        }
        return accounts
    }
}
