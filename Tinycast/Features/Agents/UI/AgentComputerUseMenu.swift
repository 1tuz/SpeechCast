import SwiftUI

/// The Computer Use backend a task may actuate: one choice on the new task, the session's own
/// backend stated read-only, with the command the confirmation shows and the macOS permissions
/// the backend needs as the footer.
struct AgentComputerUseMenu: View {
    struct Row: Identifiable {
        let server: AgentToolsMenu.Server
        let isOn: Bool
        /// Nil for a session's stated backend: a fact, not a choice.
        let onSelect: ((UUID, Bool) -> Void)?

        var id: UUID { server.id }
    }

    /// The facts and the single-choice actions, built by the coordinator from the composer state.
    /// The two permissions are read when the facts are built, not by this menu itself.
    struct Facts {
        let rows: [Row]
        let screenRecording: Bool
        let accessibility: Bool
    }

    let facts: Facts
    /// The narrow stage of the composer row drops the word; help and accessibility keep it.
    var showsTitle = true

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
            Divider()
            Footer(facts: facts)
        } label: {
            ComposerControlLabel(title: showsTitle ? String(localized: "Computer Use") : nil) {
                ComposerSymbol(name: "desktopcomputer")
            }
        }
        .composerMenu()
        .fixedSize()
        .help("Choose the backend that can control your Mac")
        .accessibilityLabel("Computer Use")
    }

    /// The macOS permissions the backend needs, each with its way into System Settings.
    struct Footer: View {
        let facts: Facts

        var body: some View {
            Text(facts.screenRecording
                ? String(localized: "Screen Recording is granted.")
                : String(localized: "Screen Recording is missing."))
            if !facts.screenRecording {
                Button("Open Screen Recording Settings…") { Permissions.openScreenRecordingSettings() }
            }
            Text(facts.accessibility
                ? String(localized: "Accessibility is granted.")
                : String(localized: "Accessibility is missing."))
            if !facts.accessibility {
                Button("Open Accessibility Settings…") { Permissions.openAccessibilitySettings() }
            }
            Divider()
            Text("Screen Recording lets the backend see your screen; Accessibility lets it click and type.")
        }
    }
}
