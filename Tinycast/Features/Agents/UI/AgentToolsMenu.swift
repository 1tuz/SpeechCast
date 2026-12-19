import SwiftUI

/// The MCP servers a task may receive: one toggle per eligible server, or why the list is empty.
struct AgentToolsMenu: View {
    /// A server's plain facts: the name a toggle shows and the command its help names.
    struct Server: Identifiable, Equatable {
        let id: UUID
        let name: String
        let command: String
    }

    /// The facts and the toggle action, built by the coordinator for one composer target.
    struct Facts {
        let servers: [Server]
        let selected: Set<UUID>
        let isUnavailable: Bool
        let onToggle: (UUID) -> Void
    }

    let facts: Facts

    var body: some View {
        Menu {
            if facts.isUnavailable {
                Text("Enable AI and MCP to share servers with a task.")
            } else {
                ForEach(facts.servers) { server in
                    Toggle(
                        isOn: Binding(
                            get: { facts.selected.contains(server.id) },
                            set: { _ in facts.onToggle(server.id) })
                    ) {
                        Text(verbatim: server.name)
                    }
                    .help(server.command)
                }
            }
        } label: {
            ComposerControlLabel(title: String(localized: "Tools")) {
                ComposerSymbol(name: "wrench.and.screwdriver")
            }
        }
        .composerMenu()
        .help("Choose the MCP servers this task receives")
        .accessibilityLabel("Tools")
    }
}
