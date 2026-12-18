import SwiftUI

struct AgentSetupView: View {
    @Environment(AgentCoordinator.self) private var agents

    var body: some View {
        @Bindable var agents = agents
        Form {
            Section {
                if agents.installations.contains(where: { $0.executable != nil }) {
                    Picker("Agent", selection: $agents.harness) {
                        ForEach(agents.installations.filter { $0.executable != nil }) { item in
                            Text(verbatim: item.harness.title).tag(Optional(item.harness))
                        }
                    }
                } else if agents.scanning {
                    ProgressView().controlSize(.small)
                } else {
                    Text("No ACP agent found").foregroundStyle(.secondary)
                }
                LabeledContent("Working folder") {
                    Button { agents.chooseFolder() } label: {
                        if let folder = agents.folder {
                            Label(folder.path, systemImage: "folder").lineLimit(1).truncationMode(.middle)
                        } else { Text("Choose Folder…") }
                    }
                }
                Toggle("Use a separate Git worktree", isOn: $agents.worktree)
            } header: {
                Text("New Session")
            } footer: {
                Text("The agent runs with your account’s permissions and decides when to request approval.")
            }
            Section {
                LabeledContent("Dictate Agent Task") {
                    ShortcutRecorder(action: .command(.agentVoiceTask))
                }
                if agents.voiceUnavailable {
                    Text("Check Voice Ask settings and microphone availability.").foregroundStyle(.secondary)
                }
                Picker("Computer Use", selection: $agents.computerServerID) {
                    Text("Off").tag(UUID?.none)
                    ForEach(agents.computerServers) { server in
                        let backend = ComputerUseBackend.matching(server.command)
                        let name = server.name == backend?.rawValue ? backend?.title : nil
                        Text(verbatim: name ?? server.name).tag(Optional(server.id))
                    }
                }
                .disabled(agents.computerServers.isEmpty)
            } footer: {
                if let server = agents.computerServers.first(where: { $0.id == agents.computerServerID }) {
                    Text("This session can see and control your Mac.")
                    Text(verbatim: ([server.command] + server.arguments).joined(separator: " "))
                        .textSelection(.enabled)
                } else if !agents.mcpEnabled {
                    Text("Enable AI and MCP to use Computer Use.")
                } else if agents.computerServers.isEmpty {
                    Text("No eligible Computer Use server found.")
                }
            }
            if !agents.servers.isEmpty {
                Section("MCP servers") {
                    ForEach(agents.servers) { server in
                        Toggle(server.name, isOn: Binding(
                            get: { agents.selectedServers.contains(server.id) },
                            set: { enabled in
                                if enabled {
                                    agents.selectedServers.insert(server.id)
                                } else {
                                    agents.selectedServers.remove(server.id)
                                }
                            }))
                            .help(server.command)
                    }
                }
            }
            Section {
                ForEach(agents.installations) { item in
                    LabeledContent {
                        installationStatus(item)
                            .foregroundStyle(.secondary)
                            .font(.caption)
                    } label: {
                        Text(verbatim: item.harness.title)
                    }
                    .help(item.executable?.path ?? item.baseExecutable?.path ?? item.harness.command)
                }
            } header: {
                HStack {
                    Text("Installed agents")
                    Spacer()
                    Button("Rescan") { agents.rescan() }.disabled(agents.scanning)
                }
            }
        }
        .formStyle(.grouped)
        .onDisappear { agents.closeSetup() }
    }

    @ViewBuilder private func installationStatus(_ item: AgentInstallation) -> some View {
        if let url = item.executable {
            Label(url.lastPathComponent, systemImage: "checkmark.circle")
        } else if item.harness == .zcode, item.baseExecutable != nil {
            Text("No verified ACP interface")
        } else if item.baseExecutable != nil {
            HStack {
                Text("Adapter required")
                Text(verbatim: item.harness.command)
            }
        } else {
            Text("Not installed")
        }
    }
}
