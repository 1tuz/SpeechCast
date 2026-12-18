import Foundation

/// Work a pane asks of the main app, because the engine or surface it needs runs only there.
enum SettingsAction: Codable, Sendable {
    case resetLauncherRanking
    case inspectHyperKey(diagnostics: Bool)
    case restartHyperKey
    case focusStart(UUID?, Int?)
    case focusPause
    case focusResume
    case focusFinish
    case removeFocusProfile(UUID)
    case suspendForSharedManager
    case applyWindowShortcutPreset(WindowShortcutPreset)
    case showVoiceCommandCatalog
    case checkVoiceAskAvailability
    case voiceCommandsChanged
    case editCustomCommand(UUID?)
    case deleteCustomCommand(UUID)
    case editQuicklink(UUID?)
    case deleteQuicklink(UUID)
    case editSnippet(StoredSnippet.ID?)
    case createRoom
    case editRoomWindows(UUID)
    case deleteRoom(UUID)
    case enterRoom(UUID)
    case runWindowLayout(UUID)
    case deleteWindowLayout(UUID)
    case deleteCustomWindowSize(UUID)
    case deleteCustomQuickAction(UUID)
    case setShortcut(HotKeyAction, HotKeyBinding?)
    case clearClipboardHistory
    case rebuildFileIndex
    case refreshFileAccess
    case reloadCalendar
    case refreshInstalledAI(InstalledAIKind)
    case installedAILaunchChanged(InstalledAIKind)
    case discardUnsavedMCPServer(UUID)
    case probeAgentHarness(String)
    case setSettingsFile(SettingsFileChange)
    case setExtensionAppearance(String, ExtensionAppearance?)
    case setExtensionBackground(ExtensionCommandRef, Bool)
    case setExtensionMenuBar(ExtensionCommandRef, Bool)
    case setExtensionPreference(String, key: String, ExtensionPreferenceValue?)
    case discardBackup(UUID)
    case checkForUpdates
    case showSupport
    case showOnboarding

    var presentsWindow: Bool {
        switch self {
        case .showSupport, .showOnboarding: true
        default: false
        }
    }
}

/// What the Backup pane decided about the settings file, after asking in its own window.
enum SettingsFileChange: Codable, Sendable {
    case stop
    case start(importing: Bool)
}
