import Foundation

enum AgentSessionState: Equatable, Sendable, Codable {
    case idle
    case connecting
    case ready
    case running
    case awaitingApproval
    case controllingComputer
    case needsSignIn
    case failed

    enum Tone: Equatable, Sendable, Codable {
        case idle
        case working
        case attention
        case danger
    }

    /// A turn is in flight: working, or held where only the user can release it.
    var isBusy: Bool {
        switch self {
        case .running, .awaitingApproval, .controllingComputer: true
        default: false
        }
    }

    /// The sidebar's Active section: busy, connecting, or a live connection waiting to be used.
    /// `ready` only exists while the transport is open, so the state alone decides.
    var isActive: Bool {
        isBusy || self == .connecting || self == .ready
    }

    var title: String {
        switch self {
        case .idle: String(localized: "Not connected")
        case .connecting: String(localized: "Connecting…")
        case .ready: String(localized: "Ready")
        case .running: String(localized: "Running")
        case .awaitingApproval: String(localized: "Waiting for approval")
        case .controllingComputer: String(localized: "Controlling your Mac")
        case .needsSignIn: String(localized: "Sign-in required")
        case .failed: String(localized: "Failed")
        }
    }

    var symbol: String {
        switch self {
        case .idle: "circle.dashed"
        case .connecting: "hourglass"
        case .ready: "checkmark.circle"
        // The turn's own mark: sparkles stay the agent's, not a state's.
        case .running: "bolt"
        case .awaitingApproval: "hand.raised"
        case .controllingComputer: "desktopcomputer"
        case .needsSignIn: "person.badge.key"
        case .failed: "exclamationmark.triangle"
        }
    }

    var tone: Tone {
        switch self {
        case .idle, .ready: .idle
        case .connecting, .running: .working
        case .awaitingApproval, .controllingComputer, .needsSignIn: .attention
        case .failed: .danger
        }
    }
}
