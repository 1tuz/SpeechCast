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

        /// The id an adapter is created with: slugged from the title once and never changed, so a
        /// re-added adapter with the same title relinks its sessions.
        static func id(for title: String) -> String {
            let slugged = title.lowercased().map { character -> String in
                character.isLetter || character.isNumber ? String(character) : "-"
            }.joined()
            let trimmed = slugged.replacingOccurrences(of: "-{2,}", with: "-", options: .regularExpression)
                .trimmingCharacters(in: CharacterSet(charactersIn: "-"))
            return trimmed.isEmpty ? "custom/adapter" : "custom/\(trimmed)"
        }
    }

    var overrides: [String: Override] = [:]
    var custom: [Custom] = []

    static let empty = AgentHarnessConfiguration()

    /// Every adapter SpeechCast knows, enabled or not: built-ins in catalog order, then the customs.
    var all: [AgentHarness] {
        var adapters: [AgentHarness] = []
        for harness in AgentHarnessCatalog.builtIns {
            let override = overrides[harness.id]
            adapters.append(AgentHarness(
                id: harness.id,
                title: override?.title ?? harness.title,
                command: override?.command ?? harness.command,
                arguments: override?.arguments ?? harness.arguments,
                baseCommand: harness.baseCommand,
                installHint: harness.installHint,
                isBuiltIn: true))
        }
        for adapter in custom {
            adapters.append(AgentHarness(id: adapter.id, title: adapter.title, command: adapter.command,
                                                   arguments: adapter.arguments, baseCommand: nil,
                                                   installHint: nil, isBuiltIn: false))
        }
        return adapters
    }

    /// Enabled built-ins with overrides applied, in catalog order, then the custom adapters.
    func resolved() -> [AgentHarness] {
        all.filter { overrides[$0.id]?.isEnabled ?? true }
    }
}
