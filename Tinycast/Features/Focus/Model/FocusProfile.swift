import Foundation

/// A deliberately soft blocker: it hides apps and redirects supported active browser tabs.
/// It does not require elevated privileges and never modifies /etc/hosts or network settings.
struct FocusBlockedApplication: Codable, Equatable, Hashable, Identifiable, Sendable {
    var bundleID: String
    var name: String
    var id: String { bundleID }
}

struct FocusProfile: Codable, Equatable, Identifiable, Sendable {
    var id: UUID = UUID()
    var name: String
    var durationMinutes: Int = 45
    var blockedApplications: [FocusBlockedApplication] = []
    var blockedDomains: [String] = []
    /// Existing Apple Shortcuts may orchestrate app launches, window layouts, and notifications.
    var startShortcutID: UUID?
    var endShortcutID: UUID?
    /// SpeechCast workflows can also be attached directly to a Focus profile.
    var startWorkflowID: UUID?
    var endWorkflowID: UUID?

    static let initial: [FocusProfile] = [
        FocusProfile(name: "Работа", durationMinutes: 50),
        FocusProfile(name: "Чтение", durationMinutes: 30)
    ]
}

enum FocusPomodoroPhase: String, Codable, Sendable {
    case work, rest
}

/// The deadline remains on FocusSession so pause, wake and persistence share one clock.
struct FocusPomodoro: Codable, Equatable, Sendable {
    var workMinutes: Int
    var breakMinutes: Int
    var phase: FocusPomodoroPhase = .work
    var completedWorkSessions = 0
}

struct FocusSession: Codable, Equatable, Sendable {
    var profileID: UUID
    var startedAt: Date
    var deadline: Date
    /// Nil means running; otherwise the clock is stopped at this many seconds.
    var pausedSeconds: TimeInterval?
    /// An optional scheduled end to a break. On wake or relaunch, refresh resumes if elapsed.
    var resumeAt: Date?
    var extraBlockedApplications: [FocusBlockedApplication] = []
    var extraBlockedDomains: [String] = []
    var allowedDomainsUntil: [String: Date] = [:]
    /// Missing in existing saved sessions; ordinary Focus behaviour is unchanged.
    var pomodoro: FocusPomodoro?

    /// Advances to the current phase even after sleep, without looping once per missed cycle.
    mutating func advancePomodoro(now: Date) -> Bool {
        guard var plan = pomodoro, pausedSeconds == nil, now >= deadline,
              (5...240).contains(plan.workMinutes), (1...60).contains(plan.breakMinutes) else { return false }
        func transition() {
            if plan.phase == .work {
                plan.phase = .rest
                plan.completedWorkSessions += 1
                deadline.addTimeInterval(Double(plan.breakMinutes * 60))
            } else {
                plan.phase = .work
                deadline.addTimeInterval(Double(plan.workMinutes * 60))
            }
        }
        transition()
        if now >= deadline {
            let cycle = Double((plan.workMinutes + plan.breakMinutes) * 60)
            let skipped = Int(now.timeIntervalSince(deadline) / cycle)
            if skipped > 0 {
                deadline.addTimeInterval(Double(skipped) * cycle)
                plan.completedWorkSessions += skipped
            }
            while now >= deadline { transition() }
        }
        pomodoro = plan
        return true
    }
}

struct FocusSavedState: Codable, Sendable {
    var profiles: [FocusProfile]
    var selectedProfileID: UUID
    var session: FocusSession?
}

struct FocusProfileRemovalPlan: Equatable {
    let sourceProfiles: [FocusProfile]
    let sourceSelectedProfileID: UUID
    let mustFinishSession: Bool
    let remainingProfiles: [FocusProfile]
    let selectedProfileID: UUID

    init?(
        profileID: UUID, profiles: [FocusProfile], selectedProfileID: UUID, session: FocusSession?
    ) {
        guard profiles.count > 1, let removed = profiles.firstIndex(where: { $0.id == profileID }) else {
            return nil
        }
        sourceProfiles = profiles
        sourceSelectedProfileID = selectedProfileID
        var remainingProfiles = profiles
        remainingProfiles.remove(at: removed)
        self.remainingProfiles = remainingProfiles
        self.selectedProfileID = selectedProfileID == profileID
            ? remainingProfiles[0].id : selectedProfileID
        mustFinishSession = session?.profileID == profileID
    }

    init?(profileID: UUID, reading fileURL: URL, session: FocusSession?) {
        guard let saved = FocusSavedState.read(from: fileURL) else { return nil }
        self.init(
            profileID: profileID, profiles: saved.profiles,
            selectedProfileID: saved.selectedProfileID, session: session)
    }
}

extension FocusSavedState {
    /// Nil when the file is missing, unreadable or holds no profile: the caller keeps its defaults.
    static func read(from fileURL: URL) -> FocusSavedState? {
        guard let data = try? Data(contentsOf: fileURL),
            let saved = try? JSONDecoder().decode(Self.self, from: data),
            !saved.profiles.isEmpty
        else { return nil }
        guard saved.profiles.contains(where: { $0.id == saved.selectedProfileID }) else {
            return Self(
                profiles: saved.profiles, selectedProfileID: saved.profiles[0].id,
                session: saved.session)
        }
        return saved
    }
}

enum FocusDomain {
    /// Accept bare domains and https:// URLs. Do not store paths, wildcards or arbitrary scripts.
    static func normalize(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !trimmed.isEmpty else { return nil }
        let candidate = trimmed.contains("://") ? trimmed : "https://" + trimmed
        guard let components = URLComponents(string: candidate),
              let host = components.host?.trimmingCharacters(in: CharacterSet(charactersIn: ".")),
              host.contains("."), !host.isEmpty, host.count <= 253
        else { return nil }
        let labels = host.split(separator: ".", omittingEmptySubsequences: false)
        guard labels.allSatisfy({ label in
            !label.isEmpty && label.count <= 63 &&
            label.first != "-" && label.last != "-" &&
            label.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }
        }) else { return nil }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    static func matches(_ host: String, blocked: String) -> Bool {
        let host = host.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
        return host == blocked || host.hasSuffix("." + blocked)
    }

    static func shouldBlock(_ url: URL, domains: [String]) -> Bool {
        guard let host = url.host else { return false }
        return domains.contains { matches(host, blocked: $0) }
    }
}
