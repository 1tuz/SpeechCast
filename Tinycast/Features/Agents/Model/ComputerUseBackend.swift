import Foundation

struct ComputerUseBackend: Identifiable, Hashable, Sendable {
    let id: String
    let title: String
    let command: String
    let arguments: [String]
    let installHint: String?

    func matches(command: String) -> Bool {
        (command as NSString).lastPathComponent.lowercased() == self.command
    }

    static let peekaboo = ComputerUseBackend(id: "peekaboo", title: "Peekaboo", command: "peekaboo",
                                             arguments: ["mcp", "serve", "--transport", "stdio"],
                                             installHint: nil)
    static let freefall = ComputerUseBackend(id: "freefall", title: "Freefall", command: "freefall",
                                             arguments: ["mcp"], installHint: nil)
    static let builtIns: [ComputerUseBackend] = [peekaboo, freefall]
}
