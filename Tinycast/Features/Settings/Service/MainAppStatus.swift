import Foundation

/// What only the main app knows, mirrored into Settings' process for its panes to show.
struct MainAppStatus: Codable, Equatable, Sendable {
    struct HyperKey: Codable, Equatable, Sendable {
        var status: HyperKeyManager.Status = .off
        var route: HyperKeyRoute?
        /// Read on demand, as the main app's own pane did: a takeover leaves nothing to observe.
        var takeover: HyperKeyDiagnostics.Takeover?
        var diagnostics: HyperKeyDiagnostics?
    }

    struct Focus: Codable, Equatable, Sendable {
        var isActive = false
        var isPaused = false
        var remainingSeconds = 0
        var profileName: String?
    }

    struct Extensions: Codable, Equatable, Sendable {
        /// Moves with the main app's installed set, so Settings reads the disk again.
        var catalogRevision = 0
        /// Title by manifest name.
        var updates: [String: String] = [:]
        var updating: Set<String> = []
        var appearances: [String: ExtensionAppearance] = [:]
        /// By command entry ID; the menu-bar snapshot stays behind, as no pane draws it.
        var commands: [String: ExtensionCommandMetadata] = [:]
    }

    struct Updates: Codable, Equatable, Sendable {
        var updatesItself = false
        var isChecking = false
        var lastCheckedAt: Date?
        var availableVersion: String?
    }

    var hiddenCommands: Set<CommandID> = []
    var unlistedCommands: Set<CommandID> = []
    var launcherRankingIsEmpty = true
    var hyperKey = HyperKey()
    var modifierTapsNeedAccessibility = false
    var snippetsNeedAccessibility = false
    var fileIndex: FileIndexer.Status = .off
    var mcpStatuses: [UUID: MCPServerStatus] = [:]
    var mcpAuthentication: [UUID: MCPOAuthManager.Status] = [:]
    var agentInstallations: [AgentInstallationStatus] = []
    var agentHarnessReports: [String: AgentHarnessReport] = [:]
    var agentProbesInFlight: Set<String> = []
    var computerUseChoices: [ComputerUseChoice] = []
    var updates = Updates()
    var focus = Focus()
    var extensions = Extensions()
    var voiceAskAvailability = ""
    var dictationAutoLearnSummary: String?
}
