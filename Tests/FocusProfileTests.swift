import Foundation

@main
struct FocusProfileTest {
    static func main() throws {
        precondition(FocusDomain.normalize("https://www.youtube.com/watch?v=1") == "youtube.com")
        precondition(FocusDomain.normalize(" reddit.com/r/swift ") == "reddit.com")
        precondition(FocusDomain.normalize("abc") == nil)
        precondition(FocusDomain.normalize("something.com; delete") == nil)
        precondition(FocusDomain.normalize("-invalid.com") == nil)
        precondition(FocusDomain.matches("m.youtube.com", blocked: "youtube.com"))
        precondition(!FocusDomain.matches("notyoutube.com", blocked: "youtube.com"))
        precondition(FocusDomain.shouldBlock(URL(string: "https://reddit.com/r/swift")!, domains: ["reddit.com"]))
        precondition(!FocusDomain.shouldBlock(URL(string: "https://reddit.com.evil.org")!, domains: ["reddit.com"]))
        let profile = FocusProfile(name: "Работа", blockedDomains: ["reddit.com"])
        let session = FocusSession(profileID: profile.id, startedAt: Date(), deadline: Date().addingTimeInterval(600))
        let saved = FocusSavedState(profiles: [profile], selectedProfileID: profile.id, session: session)
        let decoded = try JSONDecoder().decode(FocusSavedState.self, from: JSONEncoder().encode(saved))
        precondition(decoded.profiles == [profile])
        precondition(decoded.session?.profileID == profile.id)

        let secondProfile = FocusProfile(name: "Чтение", durationMinutes: 30)
        let activeRemoval = FocusProfileRemovalPlan(
            profileID: profile.id, profiles: [profile, secondProfile],
            selectedProfileID: profile.id, session: session)
        precondition(activeRemoval?.mustFinishSession == true)
        precondition(activeRemoval?.remainingProfiles == [secondProfile])
        precondition(activeRemoval?.selectedProfileID == secondProfile.id)
        let otherSession = FocusSession(
            profileID: secondProfile.id, startedAt: Date(), deadline: Date().addingTimeInterval(600))
        let inactiveRemoval = FocusProfileRemovalPlan(
            profileID: profile.id, profiles: [profile, secondProfile],
            selectedProfileID: secondProfile.id, session: otherSession)
        precondition(inactiveRemoval?.mustFinishSession == false)
        precondition(
            FocusProfileRemovalPlan(
                profileID: profile.id, profiles: [profile], selectedProfileID: profile.id, session: session)
                == nil)

        // Both processes read one file: a selection that names a deleted profile falls back.
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("focus-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("focus-sessions.json")
        precondition(FocusSavedState.read(from: file) == nil, "a missing file reads as nothing")
        let second = FocusProfile(name: "Чтение", durationMinutes: 30)
        var latestProfile = profile
        latestProfile.name = "Обновлённый профиль"
        latestProfile.endWorkflowID = UUID()
        let latestState = FocusSavedState(
            profiles: [latestProfile, second], selectedProfileID: profile.id, session: session)
        try JSONEncoder().encode(latestState).write(to: file)
        let removal = FocusProfileRemovalPlan(profileID: profile.id, reading: file, session: session)
        precondition(removal?.sourceProfiles.first == latestProfile)
        precondition(removal?.remainingProfiles == [second])
        precondition(removal?.mustFinishSession == true)
        let stale = FocusSavedState(profiles: [profile, second], selectedProfileID: UUID(), session: nil)
        try JSONEncoder().encode(stale).write(to: file)
        let read = FocusSavedState.read(from: file)
        precondition(read?.profiles == [profile, second] && read?.selectedProfileID == profile.id)
        precondition(read?.session == nil, "a saved nil session stays nil")
        try JSONEncoder().encode(saved).write(to: file)
        precondition(FocusSavedState.read(from: file)?.session?.profileID == profile.id)
        try Data("not json".utf8).write(to: file)
        precondition(FocusSavedState.read(from: file) == nil, "an unreadable file reads as nothing")
        let empty = FocusSavedState(profiles: [], selectedProfileID: profile.id, session: nil)
        try JSONEncoder().encode(empty).write(to: file)
        precondition(FocusSavedState.read(from: file) == nil, "a file with no profile reads as nothing")
        print("Focus models: all assertions passed")
    }
}
