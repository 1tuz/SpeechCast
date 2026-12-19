import SwiftUI

/// The Computer Use backend a task may actuate: one choice on the new task, the session's own
/// backend stated read-only, with the command the confirmation shows as the footer line.
struct AgentComputerUseMenu: View {
    struct Row: Identifiable {
        let server: AgentToolsMenu.Server
        let isOn: Bool
        /// Nil for a session's stated backend: a fact, not a choice.
        let onSelect: ((UUID, Bool) -> Void)?

        var id: UUID { server.id }
    }

    /// The facts and the single-choice actions, built by the coordinator from the composer state.
    struct Facts {
        let rows: [Row]
    }

    let facts: Facts

    var body: some View {
        Menu {
            ForEach(facts.rows) { row in
                Toggle(
                    isOn: Binding(
                        get: { row.isOn },
                        set: { row.onSelect?(row.server.id, $0) })
                ) {
                    Text(verbatim: row.server.name)
                }
                .disabled(row.onSelect == nil)
            }
            // The command the confirmation shows, so the grant is never a mystery.
            if let selected = facts.rows.first(where: { $0.isOn }) {
                Divider()
                Text(verbatim: selected.server.command)
            }
        } label: {
            ComposerControlLabel(title: String(localized: "Computer Use")) {
                ComposerSymbol(name: "desktopcomputer")
            }
        }
        .composerMenu()
        .help("Choose the backend that can control your Mac")
        .accessibilityLabel("Computer Use")
    }
}
