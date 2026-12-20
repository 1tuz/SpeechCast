import Foundation

/// What the built-in commands can do with the configured backend; nothing here asks the Mac.
struct LiveSkills: Equatable, Sendable {
    var canInspect = false
    var canLocate = false

    static let none = LiveSkills()
}

/// Where one recognized phrase goes before anything runs; a control word never reaches an agent.
enum LiveRouting: Equatable, Sendable {
    case stop, pause, resume, recap, inspect, handoff
    case guide(String)
    case local([LiveIntent])
    case agent(String)

    var allowedWhilePaused: Bool {
        switch self {
        case .stop, .resume: true
        default: false
        }
    }

    static func route(_ text: String, agent: String, controlMode: String, skills: LiveSkills) -> Self {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .local([]) }
        let highlightOnly = controlMode == "guide" && skills.canLocate
        switch LiveIntent.parse(trimmed) {
        case .stop: return .stop
        case .pause: return .pause
        case .resume: return .resume
        case .recap: return .recap
        case .inspect where skills.canInspect: return .inspect
        case .guide(let label) where skills.canLocate: return .guide(label)
        case .press(let label) where highlightOnly: return .guide(label)
        case .type(_, let label) where highlightOnly: return .guide(label)
        case .handoff: return .handoff
        default: break
        }
        guard !agent.isEmpty else { return .local(LiveIntent.steps(trimmed)) }
        return .agent(trimmed)
    }
}

extension LivePreferences {
    var grantsComputerUse: Bool {
        !agent.isEmpty && agentComputerUse && (controlMode == "ask" || controlMode == "background")
    }

    /// Guide needs element positions, which only the local Freefall client reports.
    var skills: LiveSkills {
        LiveSkills(canInspect: !backend.isEmpty, canLocate: backend == LiveRouting.freefallClient)
    }

    /// A changed grant ends the session: what leaves this Mac was consented to once.
    func changesGrants(comparedTo other: Self) -> Bool {
        agent != other.agent || folder != other.folder || toolServerIDs != other.toolServerIDs
            || agentComputerUse != other.agentComputerUse || grantsComputerUse != other.grantsComputerUse
    }

    /// A changed scope revokes the app Live was allowed to read.
    func changesScope(comparedTo other: Self) -> Bool {
        backend != other.backend || controlMode != other.controlMode || targetBundleID != other.targetBundleID
            || allowApps != other.allowApps || denyApps != other.denyApps
    }
}

extension LiveRouting {
    /// The Freefall local client's backend id, as the preference stores it.
    static let freefallClient = "freefall-client"
}
