import Foundation

/// The Computer Use confirmation's wording; permission facts arrive as parameters.
enum AgentComputerUseConsent {
    static func message(
        harness: String, folder: String, server: AgentMCPServer,
        screenRecording: Bool, accessibility: Bool
    ) -> String {
        let command = ([server.command] + server.arguments).joined(separator: " ")
        return [
            capability(server: server.name),
            String(localized: "Harness: \(harness)"),
            String(localized: "Working directory: \(folder)"),
            String(localized: "Backend command: \(command)"),
            statusLine(screenRecording: screenRecording, accessibility: accessibility),
        ]
        .joined(separator: "\n")
    }

    /// One sentence naming every capability the grant opens, not just the missing permissions.
    static func capability(server: String) -> String {
        String(localized: "The \(server) backend may see your screen and click and type while this session runs.")
    }

    static func statusLine(screenRecording: Bool, accessibility: Bool) -> String {
        switch (screenRecording, accessibility) {
        case (true, true):
            String(localized: "Screen Recording and Accessibility are granted in System Settings.")
        case (false, true):
            String(localized: "Screen Recording is still missing, so the backend cannot see your screen yet.")
        case (true, false):
            String(localized: "Accessibility is still missing, so the backend cannot click or type yet.")
        case (false, false):
            String(localized: "Screen Recording and Accessibility are both still missing, so the backend can neither see your screen nor click or type.")
        }
    }
}
