import Foundation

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
        let app = root.appending(path: "ZCode.app")
        let contents = app.appending(path: "Contents")
        let appBinary = contents.appending(path: "MacOS/ZCode")
        try FileManager.default.createDirectory(at: appBinary.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        try Data().write(to: appBinary)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: appBinary.path)
        let plist: [String: String] = ["CFBundleIdentifier": "dev.zcode.app", "CFBundleExecutable": "ZCode"]
        let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        try data.write(to: contents.appending(path: "Info.plist"))
        let results = await AgentDiscovery.scan(locate: { command, _ in
            switch command {
            case "codex", "claude-agent-acp": binary
            case "copilot": nonExecutable
            case "gemini": root
            default: nil
            }
        }, zcodeApp: app)
        precondition(results.map(\.harness) == AgentHarness.allCases)
        precondition(results.first { $0.harness == .codex }?.baseExecutable == binary)
        precondition(results.first { $0.harness == .codex }?.executable == nil)
        precondition(results.first { $0.harness == .claude }?.executable == binary)
        precondition(results.first { $0.harness == .copilot }?.executable == nil)
        precondition(results.first { $0.harness == .gemini }?.executable == nil)
        precondition(results.first { $0.harness == .zcode }?.baseExecutable == app)
        precondition(results.first { $0.harness == .zcode }?.executable == nil)
        precondition(AgentHarness.kimi.command == "kimi" && AgentHarness.kimi.arguments == ["acp"])
        precondition(AgentHarness.zcode.command.isEmpty)
        let tools = await AgentDiscovery.computerTools { $0 == "peekaboo" ? binary : nonExecutable }
        precondition(tools == [.peekaboo: binary])
        precondition(ComputerUseBackend.peekaboo.arguments == ["mcp", "serve", "--transport", "stdio"])
        precondition(ComputerUseBackend.matching("/opt/homebrew/bin/peekaboo") == .peekaboo)
        precondition(ComputerUseBackend.matching("freefall") == .freefall)
        precondition(ComputerUseBackend.matching("not-peekaboo") == nil)
        print("Agent discovery: passed")
    }
}
