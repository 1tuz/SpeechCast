import SwiftUI

/// The adapter a new task runs on; only the enabled, installed ones are listed.
struct AgentHarnessMenu: View {
    struct Choice: Identifiable, Equatable {
        let id: String
        let title: String
    }

    struct Facts {
        let selectedID: String?
        let choices: [Choice]
        let onSelect: (String?) -> Void
    }

    let facts: Facts

    var body: some View {
        Menu {
            Toggle(
                isOn: Binding(
                    get: { facts.selectedID == nil },
                    set: { if $0 { facts.onSelect(nil) } })
            ) {
                Text("Choose Agent")
            }
            ForEach(facts.choices) { choice in
                Toggle(
                    isOn: Binding(
                        get: { facts.selectedID == choice.id },
                        set: { if $0 { facts.onSelect(choice.id) } })
                ) {
                    Text(verbatim: choice.title)
                }
            }
        } label: {
            ComposerControlLabel(title: selectedTitle) {
                ComposerSymbol(name: "sparkles")
            }
        }
        .composerMenu()
        .help("Choose the agent this task runs on")
        .accessibilityLabel("Agent")
    }

    private var selectedTitle: String {
        facts.choices.first { $0.id == facts.selectedID }?.title ?? String(localized: "Choose Agent")
    }
}
