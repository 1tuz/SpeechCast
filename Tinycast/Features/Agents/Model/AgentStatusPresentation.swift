import Foundation

/// How one transcript status renders, by consequence: a failure is a card, a cancellation or a
/// note from the agent is a quiet line, and a completed turn says nothing at all. Pure, so the
/// tests pin every known stop reason and the verbatim fallback for an unknown one.
enum AgentStatusPresentation: Equatable, Sendable {
    case hidden
    case quiet(String)
    case card(String)

    init(status: ACPTranscript.Status) {
        switch status {
        case .failure(let message):
            self = .card(message)
        case .cancelled:
            self = .quiet(String(localized: "Cancelled"))
        case .info(let message):
            self = .quiet(message)
        case .stopReason(let reason):
            switch reason {
            case "end_turn":
                self = .hidden
            case "max_tokens":
                self = .quiet(String(localized: "Stopped: the output limit was reached."))
            case "max_turn_requests":
                self = .quiet(String(localized: "Stopped: the turn limit was reached."))
            case "refusal":
                self = .quiet(String(localized: "Stopped: the agent declined to continue."))
            default:
                self = .quiet(String(localized: "Stopped: \(reason)"))
            }
        }
    }
}
