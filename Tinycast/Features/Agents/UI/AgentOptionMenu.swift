import SwiftUI

/// The composer control face for one ACP choice list: a model option, or the session's modes.
struct AgentOptionMenu: View {
    struct Choice: Identifiable, Equatable {
        let id: String
        let name: String
        var group: String?
        var isCurrent = false
    }

    /// The facts one menu renders, built by the coordinator for a session or the new task.
    struct Facts {
        let symbol: String
        let title: String?
        let choices: [Choice]
        let onSelect: (String) -> Void
        let help: String
    }

    let facts: Facts

    var body: some View {
        Menu {
            ForEach(Array(sections.enumerated()), id: \.offset) { _, section in
                if let group = section.group {
                    Section(group) {
                        rows(section.choices)
                    }
                } else {
                    rows(section.choices)
                }
            }
        } label: {
            ComposerControlLabel(title: facts.title) {
                ComposerSymbol(name: facts.symbol)
            }
        }
        .composerMenu()
        .help(facts.help)
        .frame(maxWidth: Theme.Size.agentChoiceTitle)
    }

    @ViewBuilder private func rows(_ choices: [Choice]) -> some View {
        ForEach(choices) { choice in
            Toggle(
                isOn: Binding(
                    get: { choice.isCurrent },
                    set: { if $0 { facts.onSelect(choice.id) } })
            ) {
                Text(verbatim: choice.name)
            }
        }
    }

    /// Consecutive choices sharing a group header form one section; ungrouped ones stand alone.
    private var sections: [(group: String?, choices: [Choice])] {
        var sections: [(group: String?, choices: [Choice])] = []
        for choice in facts.choices {
            if let last = sections.last, last.group == choice.group {
                sections[sections.count - 1].choices.append(choice)
            } else {
                sections.append((group: choice.group, choices: [choice]))
            }
        }
        return sections
    }
}
