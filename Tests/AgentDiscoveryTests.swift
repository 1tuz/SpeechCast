import Foundation
import Synchronization

@main
struct AgentDiscoveryTests {
    static func main() async throws {
        let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appending(path: ".build/review/agent-discovery-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let binary = root.appending(path: "binary")
        try Data("unused".utf8).write(to: binary)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: binary.path)
        let nonExecutable = root.appending(path: "non-executable")
        try Data().write(to: nonExecutable)
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: nonExecutable.path)
        let catalog = { id in AgentHarnessCatalog.builtIns.first { $0.id == id } }
        let custom = AgentHarness(id: "custom", title: "Custom", command: "customcmd", arguments: ["serve"],
                                  baseCommand: nil, installHint: nil, isBuiltIn: false)
        let absolute = AgentHarness(id: "absolute", title: "Absolute", command: binary.path, arguments: [],
                                    baseCommand: nil, installHint: nil, isBuiltIn: false)
        let list = [catalog("codex")!, catalog("claude")!, catalog("copilot")!, catalog("gemini")!,
                    custom, absolute, catalog("kimi")!]
        let bare = Mutex([String]())
        let locate: @Sendable (String, [String]) async -> URL? = { command, paths in
            bare.withLock { $0.append(paths.isEmpty ? command : command + "|" + paths.joined(separator: ",")) }
            switch command {
            case "codex", "codex-acp", "claude", "claude-agent-acp", "customcmd": return binary
            case "copilot": return nonExecutable
            case "gemini": return root
            default: return nil
            }
        }
        let results = await AgentDiscovery.scan(list, locate: locate)
        precondition(results.map { $0.harness.id } == list.map(\.id))
        precondition(results[0].executable == binary && results[0].baseExecutable == binary)
        precondition(results[1].executable == binary && results[1].baseExecutable == binary)
        precondition(results[2].executable == nil)
        precondition(results[3].executable == nil)
        precondition(results[4].executable == binary && results[4].baseExecutable == nil)
        precondition(results[5].executable == binary && results[5].baseExecutable == nil)
        precondition(results[6].executable == nil)
        let calls = bare.withLock { $0 }
        precondition(calls.contains("kimi|.kimi-code/bin/kimi"))
        precondition(!calls.contains { $0.hasPrefix("/") })
        precondition(catalog("kimi")?.command == "kimi" && catalog("kimi")?.arguments == ["acp"])
        let tools = await AgentDiscovery.computerTools { $0 == "peekaboo" ? binary : nonExecutable }
        precondition(tools == [.peekaboo: binary])
        precondition(ComputerUseBackend.peekaboo.arguments == ["mcp", "serve", "--transport", "stdio"])
        precondition(ComputerUseBackend.peekaboo.matches(command: "/opt/homebrew/bin/peekaboo"))
        precondition(ComputerUseBackend.freefall.matches(command: "freefall"))
        precondition(!ComputerUseBackend.peekaboo.matches(command: "not-peekaboo"))
        print("Agent discovery: passed")
    }
}
