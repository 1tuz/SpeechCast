import SwiftUI

/// The project picker: recents by name over a truncated path, Choose Folder…, and the worktree
/// switch only while the folder is in a Git repository. Without actions it states the folder.
struct AgentProjectMenu: View {
    struct Facts {
        let folderName: String
        let folderPath: String
        var projects: [URL] = []
        var onSelect: ((URL) -> Void)?
        var onChooseFolder: (() -> Void)?
        var showsWorktree = false
        var isWorktree = false
        var onSetWorktree: ((Bool) -> Void)?
    }

    let facts: Facts
    /// The narrow stage of the composer row drops the name; help and accessibility keep it.
    var showsTitle = true

    var body: some View {
        Menu {
            if facts.onSelect != nil || facts.onChooseFolder != nil {
                ForEach(facts.projects, id: \.absoluteString) { project in
                    Button {
                        facts.onSelect?(project)
                    } label: {
                        VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                            Text(verbatim: project.lastPathComponent)
                            Text(verbatim: project.path)
                                .font(.caption)
                                .foregroundStyle(Theme.Colors.textTertiary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                    }
                }
                if !facts.projects.isEmpty {
                    Divider()
                }
                Button("Choose Folder…", systemImage: "folder.badge.plus") {
                    facts.onChooseFolder?()
                }
                if facts.showsWorktree, let onSetWorktree = facts.onSetWorktree {
                    Divider()
                    Toggle(
                        "Separate Git worktree",
                        isOn: Binding(
                            get: { facts.isWorktree },
                            set: { onSetWorktree($0) }))
                }
            } else {
                Text(verbatim: facts.folderPath)
            }
        } label: {
            ComposerControlLabel(title: showsTitle ? facts.folderName : nil) {
                ComposerSymbol(name: "folder")
            }
        }
        .composerMenu()
        .fixedSize()
        .help("The folder the agent works in")
        .accessibilityLabel("Project")
    }
}
