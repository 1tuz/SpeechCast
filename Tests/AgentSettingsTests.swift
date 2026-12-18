import Foundation

@main
@MainActor
struct AgentSettingsTests {
    static var failures = 0

    static func check(_ condition: @autoclosure () -> Bool, _ message: String) {
        if condition() {
            print("PASS  \(message)")
        } else {
            print("FAIL  \(message)")
            failures += 1
        }
    }

    static func main() throws {
        let defaults = UserDefaults(suiteName: "tinycast-agent-settings-tests")!
        defer { defaults.removePersistentDomain(forName: "tinycast-agent-settings-tests") }
        defaults.removePersistentDomain(forName: "tinycast-agent-settings-tests")

        let store = AgentSettingsStore(defaults: defaults)
        check(store.configuration == .empty, "a fresh store starts empty")
        check(store.configuration.resolved() == AgentHarnessCatalog.builtIns, "and resolves the catalog")

        // Disabling a built-in stores an override and drops it from the resolution.
        store.setOverride(AgentHarnessConfiguration.Override(isEnabled: false), for: "cursor")
        check(store.override(for: "cursor")?.isEnabled == false, "the override is stored")
        check(
            !store.configuration.resolved().contains { $0.id == "cursor" },
            "a disabled built-in leaves the resolution")
        check(store.configuration.resolved().count == AgentHarnessCatalog.builtIns.count - 1, "and only it")
        check(
            store.configuration.all.map(\.id) == AgentHarnessCatalog.builtIns.map(\.id)
                && store.configuration.all.first { $0.id == "cursor" } != nil,
            "but `all` keeps the disabled built-in, so its row and sessions stay reachable")
        // Re-enabling keeps the other fields an override may carry.
        var override = store.override(for: "cursor") ?? AgentHarnessConfiguration.Override()
        override.isEnabled = true
        override.command = "/opt/cursor-agent"
        store.setOverride(override, for: "cursor")
        let resolved = store.configuration.resolved().first { $0.id == "cursor" }
        check(resolved?.command == "/opt/cursor-agent", "an override replaces the catalog command")
        store.setOverride(nil, for: "cursor")
        check(
            store.override(for: "cursor") == nil
                && store.configuration.resolved().first { $0.id == "cursor" }?.command == "cursor-agent",
            "a cleared override falls back to the catalog")

        // Custom adapters add, update and remove by id.
        let adapter = AgentHarnessConfiguration.Custom(
            id: "custom/glm-acp-agent", title: "GLM via pipx", command: "glm-acp-agent", arguments: [])
        store.addCustom(adapter)
        check(
            store.configuration.resolved().last?.id == adapter.id
                && store.configuration.resolved().last?.isBuiltIn == false,
            "a custom adapter resolves after the built-ins")
        var updated = adapter
        updated.arguments = ["--verbose"]
        store.updateCustom(updated)
        check(
            store.configuration.custom.count == 1
                && store.configuration.resolved().last?.arguments == ["--verbose"],
            "an update replaces the adapter in place")
        store.removeCustom(id: adapter.id)
        check(
            store.configuration.custom.isEmpty
                && !store.configuration.resolved().contains { $0.id == adapter.id },
            "removing the adapter leaves the resolution")

        // What one process persisted, another reads back equal.
        store.setOverride(AgentHarnessConfiguration.Override(title: "My Gemini"), for: "gemini")
        store.addCustom(adapter)
        let second = AgentSettingsStore(defaults: defaults)
        check(second.configuration == store.configuration, "a second store loads the same configuration")
        check(second.configuration.resolved() == store.configuration.resolved(), "and resolves it the same")

        // Another process's write is adopted only when it differs.
        var foreign = store.configuration
        foreign.overrides["codex"] = AgentHarnessConfiguration.Override(isEnabled: false)
        let encoded = try JSONEncoder().encode(foreign)
        defaults.set(encoded, forKey: AppSettingsKey.agentHarnesses.rawValue)
        store.reload()
        check(store.configuration == foreign, "reload adopts another process's stored configuration")
        check(store.override(for: "codex")?.isEnabled == false, "and the resolution follows")
        let unchanged = store.configuration
        store.reload()
        check(store.configuration == unchanged, "reload with nothing new changes nothing")

        // Unreadable or absent stored data falls back to empty, never crashes.
        defaults.set(Data("not json".utf8), forKey: AppSettingsKey.agentHarnesses.rawValue)
        let broken = AgentSettingsStore(defaults: defaults)
        check(broken.configuration == .empty, "an unreadable configuration reads as empty")

        if failures == 0 {
            print("\nALL PASSED")
        } else {
            print("\n\(failures) FAILED")
        }
        exit(failures == 0 ? 0 : 1)
    }
}
