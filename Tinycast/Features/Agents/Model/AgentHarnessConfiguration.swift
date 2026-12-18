import Foundation

struct AgentHarnessConfiguration: Equatable, Codable, Sendable {
    struct Override: Equatable, Codable, Sendable {
        var isEnabled = true
        var title: String?
        var command: String?
        var arguments: [String]?
    }

    struct Custom: Equatable, Codable, Sendable {
        let id: String
        var title: String
        var command: String
        var arguments: [String]
    }

    var overrides: [String: Override] = [:]
    var custom: [Custom] = []

    static let empty = AgentHarnessConfiguration()

    /// Enabled built-ins with overrides applied, in catalog order, then the custom adapters.
    func resolved() -> [AgentHarnessDescriptor] {
        var resolved: [AgentHarnessDescriptor] = []
        for harness in AgentHarnessCatalog.builtIns {
            guard overrides[harness.id]?.isEnabled ?? true else { continue }
            let override = overrides[harness.id]
            resolved.append(AgentHarnessDescriptor(
                id: harness.id,
                title: override?.title ?? harness.title,
                command: override?.command ?? harness.command,
                arguments: override?.arguments ?? harness.arguments,
                baseCommand: harness.baseCommand,
                installHint: harness.installHint,
                isBuiltIn: true))
        }
        for adapter in custom {
            resolved.append(AgentHarnessDescriptor(id: adapter.id, title: adapter.title, command: adapter.command,
                                                   arguments: adapter.arguments, baseCommand: nil,
                                                   installHint: nil, isBuiltIn: false))
        }
        return resolved
    }
}
