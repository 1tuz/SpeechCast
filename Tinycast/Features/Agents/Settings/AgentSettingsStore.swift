import Foundation
import Observation

@MainActor
@Observable
final class AgentSettingsStore {
    private let defaults: UserDefaults

    private(set) var configuration: AgentHarnessConfiguration {
        didSet { persist() }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        configuration = Self.decode(defaults.data(forKey: AppSettingsKey.agentHarnesses.rawValue))
    }

    /// Adopts what another process stored.
    func reload() {
        let stored = Self.decode(defaults.data(forKey: AppSettingsKey.agentHarnesses.rawValue))
        if stored != configuration { configuration = stored }
    }

    func `override`(for harnessID: String) -> AgentHarnessConfiguration.Override? {
        configuration.overrides[harnessID]
    }

    /// A nil override clears one, so a re-enabled built-in falls back to the catalog.
    func setOverride(_ override: AgentHarnessConfiguration.Override?, for harnessID: String) {
        if let override {
            configuration.overrides[harnessID] = override
        } else {
            configuration.overrides.removeValue(forKey: harnessID)
        }
    }

    func addCustom(_ adapter: AgentHarnessConfiguration.Custom) {
        configuration.custom.append(adapter)
    }

    func updateCustom(_ adapter: AgentHarnessConfiguration.Custom) {
        guard let index = configuration.custom.firstIndex(where: { $0.id == adapter.id }) else { return }
        configuration.custom[index] = adapter
    }

    func removeCustom(id: String) {
        configuration.custom.removeAll { $0.id == id }
    }

    private func persist() {
        guard let data = try? JSONEncoder().encode(configuration) else { return }
        defaults.set(data, forKey: AppSettingsKey.agentHarnesses.rawValue)
    }

    private static func decode(_ data: Data?) -> AgentHarnessConfiguration {
        guard let data,
            let configuration = try? JSONDecoder().decode(AgentHarnessConfiguration.self, from: data)
        else { return .empty }
        return configuration
    }
}
