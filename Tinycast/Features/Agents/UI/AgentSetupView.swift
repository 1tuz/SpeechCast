import SwiftUI

struct AgentSetupView: View {
    @Environment(AgentCoordinator.self) private var agents

    var body: some View {
        @Bindable var agents = agents
        Form {
            Section {
                if agents.enabledInstallations.contains(where: { $0.executable != nil }) {
                    Picker("Agent", selection: $agents.harness) {
                        ForEach(agents.enabledInstallations.filter { $0.executable != nil }) { item in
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
                if agents.voiceUnavailable {
                    Text("Check Voice Ask settings and microphone availability.").foregroundStyle(.secondary)
                }
            } header: {
                Text("New Session")
            } footer: {
                Text("The agent runs with your account’s permissions and decides when to request approval.")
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
                Button("Settings…") { agents.showSettings() }
            }
        }
        .formStyle(.grouped)
        .onDisappear { agents.closeSetup() }
    }
}
