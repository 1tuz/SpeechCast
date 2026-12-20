import Foundation

@main
struct LiveRoutingTests {
    static func main() {
        let freefall = LiveSkills(canInspect: true, canLocate: true)
        func route(_ phrase: String, agent: String = "codex", mode: String = "ask",
                   skills: LiveSkills = LiveSkills(canInspect: true, canLocate: true)) -> LiveRouting {
            LiveRouting.route(phrase, agent: agent, controlMode: mode, skills: skills)
        }
        // A control word is Live's own, whatever agent or mode is set.
        expect(route("Стоп!") == .stop)
        expect(route("подожди") == .pause)
        expect(route("продолжай") == .resume)
        expect(route("Покажи, что ты уже сделал") == .recap)
        expect(route("стоп", agent: "", mode: "guide", skills: .none) == .stop)
        // Anything else reaches the agent verbatim, corrections included.
        expect(route("Нет, сначала stage и только за три часа") == .agent("Нет, сначала stage и только за три часа"))
        expect(route("не стоп") == .agent("не стоп"))
        expect(route("подожди минуту") == .agent("подожди минуту"))
        // Without an agent the built-in commands take the phrase.
        expect(route("Нажми Save", agent: "", mode: "background") == .local([.press("Save")]))
        expect(route("Нажми File, затем нажми Save", agent: "") == .local([.press("File"), .press("Save")]))
        expect(route("Нажми Save", agent: "", mode: "background", skills: .none) == .local([.press("Save")]))
        expect(route("", agent: "") == .local([]))
        expect(route("   ", agent: "codex") == .local([]))
        // Guide highlights instead of pressing, agent or not.
        expect(route("Нажми Save", mode: "guide") == .guide("Save"))
        expect(route("Нажми Save", agent: "", mode: "guide") == .guide("Save"))
        expect(route("type hello into Search", mode: "guide") == .guide("Search"))
        expect(route("покажи где Save", mode: "background") == .guide("Save"))
        // Without element positions there is nothing to highlight, so the phrase goes on.
        expect(route("Нажми Save", mode: "guide", skills: .none) == .agent("Нажми Save"))
        expect(route("покажи где Save", mode: "ask", skills: .none) == .agent("покажи где Save"))
        expect(route("Нажми Save", agent: "", mode: "guide", skills: .none) == .local([.press("Save")]))
        // Reading the screen is local while a backend can do it.
        expect(route("Что на экране?") == .inspect)
        expect(route("Что на экране?", skills: .none) == .agent("Что на экране?"))
        expect(route("передай агенту", agent: "") == .handoff)
        expect(route("стоп").allowedWhilePaused)
        expect(route("продолжай").allowedWhilePaused)
        for phrase in ["создай документ", "нажми Save", "что на экране", "передай агенту", "recap", "сделай задачу"] {
            expect(!route(phrase).allowedWhilePaused)
            expect(!route(phrase, agent: "").allowedWhilePaused)
        }
        let control = LivePreferences(agent: "codex", agentComputerUse: true)
        expect(control.grantsComputerUse)
        for mode in ["guide", "dry-run", "unknown"] {
            var preview = control
            preview.controlMode = mode
            expect(!preview.grantsComputerUse)
            expect(preview.changesGrants(comparedTo: control))
        }
        expect(LivePreferences().skills == .none)
        expect(LivePreferences(backend: LiveRouting.freefallClient).skills
               == LiveSkills(canInspect: true, canLocate: true))
        expect(LivePreferences(backend: UUID().uuidString).skills
               == LiveSkills(canInspect: true, canLocate: false))
        // Only a changed grant ends a session; a changed scope only revokes the target.
        let base = LivePreferences()
        expect(!base.changesGrants(comparedTo: LivePreferences()))
        expect(!base.changesScope(comparedTo: LivePreferences()))
        for changed in [LivePreferences(agent: "codex"), LivePreferences(folder: "/tmp"),
                        LivePreferences(toolServerIDs: ["a"]), LivePreferences(agentComputerUse: true)] {
            expect(base.changesGrants(comparedTo: changed))
            expect(!base.changesScope(comparedTo: changed))
        }
        for changed in [LivePreferences(backend: "freefall-client"), LivePreferences(controlMode: "guide"),
                        LivePreferences(targetBundleID: "com.apple.TextEdit"), LivePreferences(allowApps: "a"),
                        LivePreferences(denyApps: "b")] {
            expect(base.changesScope(comparedTo: changed))
            expect(!base.changesGrants(comparedTo: changed))
        }
        for changed in [LivePreferences(voice: "x"), LivePreferences(voiceResponses: false),
                        LivePreferences(localModel: "m"), LivePreferences(inactivityTimeout: 60)] {
            expect(!base.changesGrants(comparedTo: changed))
            expect(!base.changesScope(comparedTo: changed))
        }
        print("Live routing: passed")
    }

    private static func expect(_ condition: @autoclosure () -> Bool, line: Int = #line) {
        guard condition() else { fatalError("LiveRoutingTests failed at line \(line)") }
    }
}
