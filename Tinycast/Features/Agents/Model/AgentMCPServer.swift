import Foundation

struct AgentMCPServer: Identifiable, Equatable, Codable, Sendable {
    let id: UUID
    let name: String
    let command: String
    let arguments: [String]

    var params: [String: Any] {
        ["name": name, "command": command, "args": arguments, "env": []]
    }
}
