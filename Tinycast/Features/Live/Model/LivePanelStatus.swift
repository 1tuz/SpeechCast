import Foundation

enum LivePanelStatus: Sendable {
    case listening, thinking, speaking, observing, working, controlling, approval, paused, reconnecting, error

    var title: String {
        switch self {
        case .listening: String(localized: "Listening")
        case .thinking: String(localized: "Thinking")
        case .speaking: String(localized: "Speaking")
        case .observing: String(localized: "Observing Screen")
        case .working: String(localized: "Working")
        case .controlling: String(localized: "Controlling Mac")
        case .approval: String(localized: "Waiting for Approval")
        case .paused: String(localized: "Paused")
        case .reconnecting: String(localized: "Reconnecting")
        case .error: String(localized: "Error")
        }
    }
}
