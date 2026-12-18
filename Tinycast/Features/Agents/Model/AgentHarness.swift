import Foundation

enum ComputerUseBackend: String, CaseIterable, Sendable {
    case peekaboo, freefall

    var title: String {
        switch self {
        case .peekaboo: "Peekaboo"
        case .freefall: "Freefall"
        }
    }

    var arguments: [String] {
        switch self {
        case .peekaboo: ["mcp", "serve", "--transport", "stdio"]
        case .freefall: ["mcp"]
        }
    }

    static func matching(_ command: String) -> Self? {
        Self(rawValue: (command as NSString).lastPathComponent.lowercased())
    }
}

enum AgentHarness: String, Codable, CaseIterable, Identifiable, Sendable {
    case codex, claude, cursor, openCode, glm, gemini, copilot, kimi, miniMax, zcode

    var id: String { rawValue }

    var title: String {
        switch self {
        case .codex: "Codex"
        case .claude: "Claude Code"
        case .cursor: "Cursor"
        case .openCode: "OpenCode"
        case .glm: String(localized: "GLM (Third-party)")
        case .gemini: "Gemini CLI"
        case .copilot: "GitHub Copilot"
        case .kimi: "Kimi Code"
        case .miniMax: "MiniMax Code"
        case .zcode: "ZCode"
        }
    }

    var command: String {
        switch self {
        case .codex: "codex-acp"
        case .claude: "claude-agent-acp"
        case .cursor: "cursor-agent"
        case .openCode: "opencode"
        case .glm: "glm-acp-agent"
        case .gemini: "gemini"
        case .copilot: "copilot"
        case .kimi: "kimi"
        case .miniMax: "mcode"
        case .zcode: ""
        }
    }

    var arguments: [String] {
        switch self {
        case .cursor, .openCode, .kimi, .miniMax: ["acp"]
        case .gemini: ["--acp"]
        case .copilot: ["--acp", "--stdio"]
        case .codex, .claude, .glm, .zcode: []
        }
    }

    var baseCommand: String? {
        switch self {
        case .codex: "codex"
        case .claude: "claude"
        default: nil
        }
    }
}
