import Foundation

@main
struct AgentComputerUseConsentTests {
    static func main() {
        let server = AgentMCPServer(
            id: UUID(), name: "peekaboo", command: "/opt/homebrew/bin/peekaboo",
            arguments: ["mcp", "serve", "--transport", "stdio"])

        let granted = AgentComputerUseConsent.message(
            harness: "Codex", folder: "/Users/adam/Projects/tinycast", server: server,
            screenRecording: true, accessibility: true)
        let grantedLines = granted.split(separator: "\n").map(String.init)
        tryExpect(grantedLines.count == 5, "one sentence per line", line: #line)
        tryExpect(grantedLines[0]
                == "The peekaboo backend may see your screen and click and type while this session runs.",
                  "the first line states what the session can do", line: #line)
        tryExpect(grantedLines[1] == String(localized: "Harness: Codex"), "the harness line", line: #line)
        tryExpect(grantedLines[2] == String(localized: "Working directory: /Users/adam/Projects/tinycast"),
                  "the working directory line", line: #line)
        tryExpect(grantedLines[3] == String(localized: "Backend command: /opt/homebrew/bin/peekaboo mcp serve --transport stdio"),
                  "the backend command line", line: #line)
        tryExpect(grantedLines[4] == AgentComputerUseConsent.statusLine(screenRecording: true, accessibility: true),
                  "the status line closes the message", line: #line)

        let screenMissing = AgentComputerUseConsent.statusLine(screenRecording: false, accessibility: true)
        tryExpect(screenMissing.contains("Screen Recording") && !screenMissing.contains("Accessibility is"),
                  "the screen-recording line names only what is missing", line: #line)
        let accessibilityMissing = AgentComputerUseConsent.statusLine(screenRecording: true, accessibility: false)
        tryExpect(accessibilityMissing.contains("Accessibility") && !accessibilityMissing.contains("Screen Recording is"),
                  "the accessibility line names only what is missing", line: #line)
        let bothMissing = AgentComputerUseConsent.statusLine(screenRecording: false, accessibility: false)
        tryExpect(bothMissing.contains("Screen Recording") && bothMissing.contains("Accessibility"),
                  "both missing are named together", line: #line)
        tryExpect(AgentComputerUseConsent.statusLine(screenRecording: true, accessibility: true)
                != screenMissing && screenMissing != accessibilityMissing
                && accessibilityMissing != bothMissing,
                  "every permission state has its own sentence", line: #line)

        let message = AgentComputerUseConsent.message(
            harness: "Codex", folder: "/tmp/work", server: server,
            screenRecording: false, accessibility: false)
        tryExpect(message.hasSuffix(bothMissing), "the status line ends the message", line: #line)

        print("Agent computer use consent: passed")
    }

    static func tryExpect(_ condition: Bool, _ message: String, line: UInt) {
        guard condition else { fatalError("Line \(line): \(message)") }
    }
}
