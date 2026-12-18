import Foundation

enum AgentHarnessCatalog {
    // Distribution commands and install hints follow the ACP registry (github.com/agentclientprotocol/registry).
    static let builtIns: [AgentHarness] = [
        AgentHarness(id: "codex", title: "Codex", command: "codex-acp", arguments: [],
                               baseCommand: "codex",
                               installHint: "npm install -g @agentclientprotocol/codex-acp", isBuiltIn: true),
        AgentHarness(id: "claude", title: "Claude Code", command: "claude-agent-acp", arguments: [],
                               baseCommand: "claude",
                               installHint: "npm install -g @agentclientprotocol/claude-agent-acp", isBuiltIn: true),
        AgentHarness(id: "cursor", title: "Cursor", command: "cursor-agent", arguments: ["acp"],
                               baseCommand: nil, installHint: nil, isBuiltIn: true),
        AgentHarness(id: "openCode", title: "OpenCode", command: "opencode", arguments: ["acp"],
                               baseCommand: nil, installHint: nil, isBuiltIn: true),
        AgentHarness(id: "glm", title: String(localized: "GLM (Third-party)"),
                               command: "glm-acp-agent", arguments: [], baseCommand: nil,
                               installHint: "npm install -g glm-acp-agent", isBuiltIn: true),
        AgentHarness(id: "gemini", title: "Gemini CLI", command: "gemini", arguments: ["--acp"],
                               baseCommand: nil, installHint: "npm install -g @google/gemini-cli", isBuiltIn: true),
        AgentHarness(id: "copilot", title: "GitHub Copilot", command: "copilot", arguments: ["--acp"],
                               baseCommand: nil, installHint: "npm install -g @github/copilot", isBuiltIn: true),
        AgentHarness(id: "kimi", title: "Kimi Code", command: "kimi", arguments: ["acp"],
                               baseCommand: nil, installHint: "npm install -g @moonshot-ai/kimi-code",
                               isBuiltIn: true),
        AgentHarness(id: "miniMax", title: "MiniMax Code", command: "mcode", arguments: ["acp"],
                               baseCommand: nil, installHint: "npm install -g @minimax-ai/code-acp",
                               isBuiltIn: true),
    ]
}
