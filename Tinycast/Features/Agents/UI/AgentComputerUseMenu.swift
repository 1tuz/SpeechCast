import SwiftUI

/// The Computer Use backend a task may actuate: one server at a time, remembered by name.
struct AgentComputerUseMenu: View {
    let facts: Facts

    /// The facts and the single-choice action, built by the coordinator.
    struct Facts {
        let servers: [AgentToolsMenu.Server]
        let selectedID: UUID?
        let onSelect: (UUID?) -> Void
    }

    var body: some View {
        Menu {
            ForEach(facts.servers) { server in
                Toggle(
                    isOn: Binding(
                        get: { facts.selectedID == server.id },
                        set: { facts.onSelect($0 ? server.id : nil) })
                ) {
                    Text(verbatim: server.name)
                }
            }
            // The command the confirmation shows, so the grant is never a mystery.
            if let selected = facts.servers.first(where: { $0.id == facts.selectedID }) {
                Divider()
                Text(verbatim: selected.command)
            }
        } label: {
            ComposerControlLabel(title: String(localized: "Mac control")) {
                ComposerSymbol(name: "desktopcomputer")
            }
        }
        .composerMenu()
        .help("Choose the backend that can control your Mac")
        .accessibilityLabel("Mac control")
    }
}
