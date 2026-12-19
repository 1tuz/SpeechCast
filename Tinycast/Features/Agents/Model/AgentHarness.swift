import Foundation

/// One launchable agent: built-in or custom (`custom/<uuid>`); identity is the id.
struct AgentHarness: Identifiable, Hashable, Codable, Sendable {
    let id: String
    var title: String
    var command: String
    var arguments: [String]
    var baseCommand: String?
    var installHint: String?
    var isBuiltIn: Bool

    static func == (lhs: AgentHarness, rhs: AgentHarness) -> Bool {
        lhs.id == rhs.id
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}
