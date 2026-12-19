import SwiftUI

/// The MCP servers a task may receive, or the ones a session holds: editable rows on the new
/// task, a session's grants stated read-only, and the disabled row that explains an empty list.
struct AgentToolsMenu: View {
    /// A server's plain facts: the name a row shows and the command its help names.
    struct Server: Identifiable, Equatable {
        let id: UUID
        let name: String
        let command: String
    }

    /// One row: editable when the new task toggles it, read-only when a session states it.
    struct Row: Identifiable {
        let server: Server
        let isOn: Bool
        let onToggle: ((Bool) -> Void)?

        var id: UUID { server.id }
    }

    /// The facts and the toggle actions, built by the coordinator from the composer state.
    struct Facts {
        let rows: [Row]
        let notice: String?
    }

    let facts: Facts
    /// The narrow stage of the composer row drops the word; help and accessibility keep it.
    var showsTitle = true

    var body: some View {
        Menu {
            if let notice = facts.notice {
                Text(notice)
            } else {
                ForEach(facts.rows) { row in
                    Toggle(
                        isOn: Binding(
                            get: { row.isOn },
                            set: { row.onToggle?($0) })
                    ) {
                        Text(verbatim: row.server.name)
                    }
                    .disabled(row.onToggle == nil)
                    .help(row.server.command)
                }
            }
        } label: {
            ComposerControlLabel(title: showsTitle ? String(localized: "Tools") : nil) {
                ComposerSymbol(name: "wrench.and.screwdriver")
            }
        }
        .composerMenu()
        .fixedSize()
        .help("Choose the MCP servers this task receives")
        .accessibilityLabel("Tools")
    }
}
