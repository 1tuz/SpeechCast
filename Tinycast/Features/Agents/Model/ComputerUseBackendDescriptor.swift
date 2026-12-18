import Foundation

struct ComputerUseBackendDescriptor: Identifiable, Hashable, Sendable {
    let id: String
    let title: String
    let command: String
    let arguments: [String]
    let installHint: String?

    func matches(command: String) -> Bool {
        (command as NSString).lastPathComponent.lowercased() == self.command
    }

    static let peekaboo = ComputerUseBackendDescriptor(id: "peekaboo", title: "Peekaboo", command: "peekaboo",
                                                       arguments: ["mcp", "serve", "--transport", "stdio"],
                                                       installHint: nil)
    static let freefall = ComputerUseBackendDescriptor(id: "freefall", title: "Freefall", command: "freefall",
                                                       arguments: ["mcp"], installHint: nil)
    static let builtIns: [ComputerUseBackendDescriptor] = [peekaboo, freefall]
}
