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
    /// The title is capped here, so a harness's long choice name can never stretch a row
    /// wherever the facts are built; the menu's own rows carry the full name.
    struct Facts {
        let symbol: String
        let title: String?
        let choices: [Choice]
        let onSelect: (String) -> Void
        let help: String

        init(
            symbol: String, title: String?, choices: [Choice],
            onSelect: @escaping (String) -> Void, help: String
        ) {
            self.symbol = symbol
            self.title = Self.capped(title)
            self.choices = choices
            self.onSelect = onSelect
            self.help = help
        }

        static func capped(_ name: String?) -> String? {
            guard let name, name.count > 28 else { return name }
            return name.prefix(16) + "…" + name.suffix(11)
        }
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
