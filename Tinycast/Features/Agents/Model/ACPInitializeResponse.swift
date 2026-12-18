import Foundation

struct ACPInitializeResponse: Equatable, Sendable, Codable {
    struct Implementation: Equatable, Sendable, Codable {
        let name: String
        let title: String?
        let version: String
    }

    let protocolVersion: Int
    let agent: Implementation?
    let capabilities: ACPCapabilities
    let authMethods: [ACPAuthStatus.Method]

    init?(_ json: JSONValue) {
        guard let object = json.objectValue,
              let version = object["protocolVersion"]?.intValue, version == 1 else { return nil }
        protocolVersion = version
        if let info = object["agentInfo"]?.objectValue,
           let name = nonempty(info["name"]?.stringValue),
           let implementationVersion = nonempty(info["version"]?.stringValue) {
            agent = Implementation(name: name, title: info["title"]?.stringValue,
                                   version: implementationVersion)
        } else {
            agent = nil
        }
        capabilities = ACPCapabilities(object["agentCapabilities"])
        var methods: [ACPAuthStatus.Method] = []
        for raw in object["authMethods"]?.arrayValue ?? [] {
            if let method = ACPAuthStatus.Method(raw) { methods.append(method) }
        }
        authMethods = methods
    }
}
