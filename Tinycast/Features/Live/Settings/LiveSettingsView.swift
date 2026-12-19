import AppKit
import AVFoundation
import SwiftUI

struct LiveSettingsView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(MCPSettingsStore.self) private var mcp
    @Environment(AgentSettingsStore.self) private var agentStore
    @Environment(MainAppLink.self) private var mainApp
    @State private var speechModels: [SpeechRuntimeModel] = []
    @State private var runningApps: [NSRunningApplication] = []
    @State private var speechError: String?
    @State private var freefallClientPath: String?

    var body: some View {
        @Bindable var settings = settings
        Form {
            agent
            voice
            local
            privacy
            diagnostics
            FeatureCommandsSection(owner: .live, anchor: .liveShortcuts)
        }
        .formStyle(.grouped)
        .settingsScrollTarget(.live)
        .task { await refresh() }
    }

    /// A row's label: the searchable title over its one-line consequence.
    private func label(
        _ anchor: SettingsAnchor, _ title: LocalizedStringResource, _ subtitle: LocalizedStringResource
    ) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
            SettingsRowTitle(anchor, title)
            Text(subtitle).font(.subheadline).foregroundStyle(.secondary)
        }
    }

    // MARK: - Agent

    private var agent: some View {
        @Bindable var settings = settings
        return Section {
            LabeledContent {
                Picker("Agent", selection: $settings.livePreferences.agent) {
                    Text("Built-in Commands").tag("")
                    ForEach(installedAdapters) { harness in
                        Text(verbatim: harness.title).tag(harness.id)
                    }
                }
                .accessibilityLabel("Live agent")
            } label: {
                label(.liveAgent, "Agent", "The adapter that answers when you speak.")
            }
            LabeledContent {
                HStack(spacing: Theme.Spacing.xs) {
                    Text(
                        verbatim: settings.livePreferences.folder.isEmpty
                            ? NSHomeDirectory() : settings.livePreferences.folder
                    )
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(maxWidth: 240, alignment: .trailing)
                    Button("Choose…") { chooseFolder() }
                }
            } label: {
                label(.liveAgent, "Working Folder", "Where the agent reads and writes.")
            }
            .settingsEnabled(!settings.livePreferences.agent.isEmpty)
            LabeledContent {
                toolToggles
            } label: {
                label(.liveAgent, "Tools", "MCP servers the agent may use.")
            }
            .settingsEnabled(!settings.livePreferences.agent.isEmpty)
            LabeledContent {
                Toggle("", isOn: $settings.livePreferences.agentComputerUse)
                    .labelsHidden()
                    .accessibilityLabel("Mac Control")
            } label: {
                label(.liveAgent, "Mac Control", "Lets the agent see and control this Mac.")
            }
            .settingsEnabled(
                !settings.livePreferences.agent.isEmpty && !mainApp.status.computerUseChoices.isEmpty)
        } header: {
            SettingsSectionHeader(.liveAgent)
        } footer: {
            Text("Live runs one agent from the first phrase until you stop it.")
                .font(.caption)
                .foregroundStyle(.secondary)
            Text("Nothing starts until you begin a Live session.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private var toolToggles: some View {
        if mcp.enabledServers.isEmpty {
            Text("No MCP servers").foregroundStyle(.secondary)
        } else {
            VStack(alignment: .trailing, spacing: Theme.Spacing.xxs) {
                ForEach(mcp.enabledServers) { server in
                    Toggle(server.title, isOn: toolBinding(server))
                }
            }
        }
    }

    private func toolBinding(_ server: MCPServer) -> Binding<Bool> {
        Binding(
            get: { settings.livePreferences.toolServerIDs.contains(server.id.uuidString) },
            set: { on in
                if on {
                    settings.livePreferences.toolServerIDs.append(server.id.uuidString)
                } else {
                    settings.livePreferences.toolServerIDs.removeAll { $0 == server.id.uuidString }
                }
            })
    }

    private var installedAdapters: [AgentHarness] {
        agentStore.configuration.all.filter { harness in
            mainApp.status.agentInstallations.contains {
                $0.harnessID == harness.id && $0.isInstalled
            }
        }
    }

    /// Foundation pluralizes and formats the duration, so the row needs no counted string.
    private func seconds(_ value: Int) -> String {
        Duration.seconds(value).formatted(.units(allowed: [.seconds], width: .wide))
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        // Tinycast is an accessory app, so the panel opens behind the frontmost app without this.
        NSApp.activate(ignoringOtherApps: true)
        if panel.runModal() == .OK {
            settings.livePreferences.folder = panel.url?.path ?? ""
        }
    }

    // MARK: - Voice

    private var voice: some View {
        @Bindable var settings = settings
        return Section {
            LabeledContent {
                VStack(alignment: .trailing, spacing: Theme.Spacing.xxs) {
                    Picker("Speech Model", selection: $settings.livePreferences.localModel) {
                        Text("Default").tag("")
                        ForEach(speechModels, id: \.model) { model in
                            Text(verbatim: model.model).tag(model.model)
                        }
                    }
                    if let speechError {
                        Text(verbatim: speechError)
                            .font(.caption)
                            .foregroundStyle(Theme.Colors.warning)
                    }
                }
            } label: {
                label(.liveVoice, "Speech Model", "A model with streaming sessions.")
            }
            LabeledContent {
                TextField("Language", text: $settings.livePreferences.language)
            } label: {
                label(.liveVoice, "Language", "For example ru-RU or en-US.")
            }
            LabeledContent {
                Toggle("Voice Responses", isOn: $settings.livePreferences.voiceResponses)
                    .labelsHidden()
            } label: {
                label(.liveVoice, "Voice Responses", "Reads each answer aloud.")
            }
            LabeledContent {
                Picker("Voice", selection: $settings.livePreferences.voice) {
                    Text("Default").tag("")
                    ForEach(AVSpeechSynthesisVoice.speechVoices(), id: \.identifier) { voice in
                        Text(verbatim: "\(voice.name) (\(voice.language))").tag(voice.identifier)
                    }
                }
            } label: {
                label(.liveVoice, "Voice", "The voice that reads answers.")
            }
            LabeledContent {
                Slider(value: $settings.livePreferences.voiceRate, in: 0.5...2)
            } label: {
                label(.liveVoice, "Voice Speed", "How fast answers are read.")
            }
            LabeledContent {
                Slider(value: $settings.livePreferences.speechSensitivity, in: 0...1)
            } label: {
                label(.liveVoice, "Speech Sensitivity", "Higher hears quieter speech.")
            }
            LabeledContent {
                Toggle("Automatic Interruption", isOn: $settings.livePreferences.bargeIn)
                    .labelsHidden()
            } label: {
                label(.liveVoice, "Automatic Interruption", "Your voice stops an answer.")
            }
            LabeledContent {
                Stepper(
                    value: $settings.livePreferences.inactivityTimeout, in: 30...3600, step: 30
                ) {
                    Text(seconds(settings.livePreferences.inactivityTimeout))
                }
            } label: {
                label(.liveVoice, "Inactivity Timeout", "Live stops after this much silence.")
            }
            LabeledContent {
                TextField("Local Advisor", text: $settings.livePreferences.localPlannerModel)
            } label: {
                label(.liveVoice, "Local Advisor", "An Ollama model for answers without an agent.")
            }
        } header: {
            SettingsSectionHeader(.liveVoice)
        } footer: {
            Text("Speech Runtime transcribes on this Mac.")
                .font(.caption)
                .foregroundStyle(.secondary)
            Text("Leave Language empty to use the system language.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: - Local Commands

    private var local: some View {
        @Bindable var settings = settings
        return Section {
            LabeledContent {
                Picker("Backend", selection: $settings.livePreferences.backend) {
                    Text("Off").tag("")
                    if freefallClientPath != nil {
                        Text("Freefall").tag(LiveRouting.freefallClient)
                    }
                    ForEach(trustedServers) { server in
                        Text(verbatim: server.title).tag(server.id.uuidString)
                    }
                }
                // Only Freefall offers the acting modes, so any other backend restarts at Ask.
                .onChange(of: settings.livePreferences.backend) { _, newValue in
                    if newValue != LiveRouting.freefallClient {
                        settings.livePreferences.controlMode = "ask"
                    }
                }
            } label: {
                label(.liveLocal, "Backend", "The tool that reads the chosen app.")
            }
            LabeledContent {
                Picker("Control Mode", selection: $settings.livePreferences.controlMode) {
                    Text("Ask").tag("ask")
                    if settings.livePreferences.backend == LiveRouting.freefallClient {
                        Text("Guide").tag("guide")
                        Text("Background").tag("background")
                        Text("Dry Run").tag("dry-run")
                    }
                }
            } label: {
                label(.liveLocal, "Control Mode", "How far a command may go.")
            }
            .settingsEnabled(!settings.livePreferences.backend.isEmpty)
            LabeledContent {
                HStack(spacing: Theme.Spacing.xs) {
                    Picker("Target Application", selection: $settings.livePreferences.targetBundleID) {
                        Text("Choose an Application").tag("")
                        ForEach(
                            runningApps.filter { $0.bundleIdentifier != nil },
                            id: \.processIdentifier
                        ) { app in
                            Text(verbatim: app.localizedName ?? app.bundleIdentifier ?? "")
                                .tag(app.bundleIdentifier ?? "")
                        }
                        // A stored app that is not running would otherwise show as an empty selection.
                        if !settings.livePreferences.targetBundleID.isEmpty,
                            !runningApps.contains(where: {
                                $0.bundleIdentifier == settings.livePreferences.targetBundleID
                            }) {
                            Text(verbatim: settings.livePreferences.targetBundleID)
                                .tag(settings.livePreferences.targetBundleID)
                        }
                    }
                    Button("Refresh") { runningApps = NSWorkspace.shared.runningApplications }
                }
            } label: {
                label(.liveLocal, "Target Application", "The app commands act on.")
            }
            LabeledContent {
                TextField("Allowed Applications", text: $settings.livePreferences.allowApps)
            } label: {
                label(.liveLocal, "Allowed Applications", "Comma-separated bundle IDs. Empty allows any.")
            }
            LabeledContent {
                TextField("Blocked Applications", text: $settings.livePreferences.denyApps)
            } label: {
                label(.liveLocal, "Blocked Applications", "Comma-separated bundle IDs.")
            }
        } header: {
            SettingsSectionHeader(.liveLocal)
        } footer: {
            Text("Without an agent, Live answers with commands that run on this Mac.")
                .font(.caption)
                .foregroundStyle(.secondary)
            Text("Guide highlights a control instead of pressing it.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var trustedServers: [MCPServer] {
        mcp.enabledServers.filter { server in
            guard server.trust == .always, case .stdio(let command, _, let keys) = server.transport
            else { return false }
            return !command.isEmpty && keys.isEmpty
        }
    }

    // MARK: - Privacy

    private var privacy: some View {
        Section {
            LabeledContent {
                Button("Show in Finder") { showDraftsFolder() }
            } label: {
                label(.livePrivacy, "Drafts Folder", "Documents Live creates stay here.")
            }
        } header: {
            SettingsSectionHeader(.livePrivacy)
        } footer: {
            Text("Live stores no audio and no screenshots.")
                .font(.caption)
                .foregroundStyle(.secondary)
            Text("Every computer action asks first.")
                .font(.caption)
                .foregroundStyle(.secondary)
            Text("Press Escape twice anywhere to stop Live.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func showDraftsFolder() {
        let drafts = AppPaths.applicationSupport()
            .appending(path: "Live Drafts", directoryHint: .isDirectory)
        if FileManager.default.fileExists(atPath: drafts.path) {
            NSWorkspace.shared.activateFileViewerSelecting([drafts])
        } else {
            NSWorkspace.shared.open(drafts.deletingLastPathComponent())
        }
    }

    // MARK: - Diagnostics

    private var diagnostics: some View {
        Section {
            LabeledContent {
                Text(freefallClientPath == nil ? "Not Found" : "Found").foregroundStyle(.secondary)
            } label: {
                label(.liveDiagnostics, "Freefall", "Required for Guide, Background and Dry Run.")
            }
            LabeledContent {
                Text(speechModels.isEmpty ? "Unavailable" : "Available").foregroundStyle(.secondary)
            } label: {
                label(.liveDiagnostics, "Speech Runtime", "Local speech recognition.")
            }
        } header: {
            SettingsSectionHeader(.liveDiagnostics)
        } footer: {
            Text("Freefall is found by its executable; nothing is launched to check it.")
                .font(.caption)
                .foregroundStyle(.secondary)
            Text("Install Freefall from freefall.sh, or build freefall-client from its source.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: - Facts from this Mac

    private func refresh() async {
        runningApps = NSWorkspace.shared.runningApplications
        let bundled = "/Applications/Freefall.app/Contents/MacOS/freefall-client"
        if FileManager.default.isExecutableFile(atPath: bundled) {
            freefallClientPath = bundled
        } else {
            freefallClientPath = await ExecutableLocator.locate("freefall-client")?.path
        }
        do {
            speechModels = try await SpeechRuntimeService().models()
                .filter { $0.capabilities?.streamingSessions == true }
            speechError = nil
        } catch {
            speechModels = []
            speechError = error.localizedDescription
        }
    }
}
