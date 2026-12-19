import Foundation

/// The Live start confirmation's wording; every fact about this Mac arrives as a parameter.
enum LiveConsent {
    struct Request: Equatable, Sendable {
        var agent: String?
        var folder: String?
        var computerUse: String?
        var screenRecording = false
        var accessibility = false
    }

    static func message(_ request: Request) -> String {
        var lines = [String(localized: "Speech Runtime transcribes locally until you mute or stop Live.")]
        if let agent = request.agent {
            lines.append(String(localized: "Harness: \(agent)"))
            lines.append(String(localized: "Working directory: \(request.folder ?? "")"))
        }
        if let server = request.computerUse {
            lines.append(AgentComputerUseConsent.capability(server: server))
            lines.append(AgentComputerUseConsent.statusLine(
                screenRecording: request.screenRecording, accessibility: request.accessibility))
        }
        return lines.joined(separator: "\n")
    }
}
