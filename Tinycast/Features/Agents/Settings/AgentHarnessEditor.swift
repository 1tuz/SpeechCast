import SwiftUI

struct AgentHarnessEditorTarget: Identifiable {
    let adapter: AgentHarnessConfiguration.Custom
    let isNew: Bool
    /// The ids the other adapters hold, so a new title cannot collide with one of them.
    var takenIDs: Set<String> = []
    var id: String { adapter.id }
}

/// Adds or edits one custom adapter; its id is derived from the title once and never changes, so
/// sessions keep pointing at it across renames.
struct AgentHarnessEditor: View {
    let target: AgentHarnessEditorTarget
    let onSave: (AgentHarnessConfiguration.Custom) -> Void
    let onCancel: () -> Void

    @State private var title: String
    @State private var command: String
    @State private var argumentText: String
    @State private var error: String?

    init(
        target: AgentHarnessEditorTarget,
        onSave: @escaping (AgentHarnessConfiguration.Custom) -> Void,
        onCancel: @escaping () -> Void
    ) {
        self.target = target
        self.onSave = onSave
        self.onCancel = onCancel
        _title = State(initialValue: target.adapter.title)
        _command = State(initialValue: target.adapter.command)
        _argumentText = State(initialValue: target.adapter.arguments.joined(separator: "\n"))
    }

    var body: some View {
        VStack(spacing: 0) {
            SettingsEditorHeader(title: target.isNew ? "Add Adapter" : "Edit Adapter")
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Theme.Spacing.dialogInset)
                .padding(.top, Theme.Spacing.dialogInset)
                .padding(.bottom, Theme.Spacing.xl)

            Form {
                Section {
                    field("Title") {
                        TextField("Title", text: $title, prompt: Text(verbatim: "GLM via pipx"))
                            .settingsEditorTextField()
                    }
                    field("Command") {
                        TextField("Command", text: $command, prompt: Text(verbatim: "glm-acp-agent"))
                            .settingsEditorTextField()
                    }
                    field("Arguments") {
                        TextField(
                            "Arguments", text: $argumentText,
                            prompt: Text(verbatim: "--model glm-4.7"), axis: .vertical
                        )
                        .textFieldStyle(.plain)
                        .lineLimit(2...5)
                        .settingsEditorTextArea(height: Theme.Size.editorTextHeight)
                    }
                } footer: {
                    Text("One argument per line. The command runs on this Mac with your own account.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if let error {
                    Section {
                        Text(error).foregroundStyle(.orange)
                    }
                }
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)

            Divider()
            HStack(spacing: Theme.Spacing.md) {
                Button("Cancel", action: onCancel)
                    .buttonStyle(.modalAction(.cancel))
                    .keyboardShortcut(.cancelAction)
                Button("Save", action: save)
                    .buttonStyle(.modalAction(.primary))
                    .keyboardShortcut(.defaultAction)
            }
            .padding(Theme.Spacing.dialogInset)
        }
        .frame(width: 560, height: 420)
        .settingsEditorPanelSurface()
    }

    private func field<Content: View>(
        _ label: LocalizedStringResource, @ViewBuilder content: () -> Content
    ) -> some View {
        SettingsEditorField(label, content: content)
    }

    private func save() {
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedTitle.isEmpty else {
            error = String(localized: "Give the adapter a title.")
            return
        }
        let trimmedCommand = command.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedCommand.isEmpty else {
            error = String(localized: "Give the adapter a command to run.")
            return
        }
        let id = target.isNew ? Self.id(for: trimmedTitle) : target.adapter.id
        guard !target.takenIDs.contains(id) else {
            error = String(localized: "An adapter with this name already exists.")
            return
        }
        onSave(AgentHarnessConfiguration.Custom(
            id: id, title: trimmedTitle, command: trimmedCommand, arguments: Self.arguments(argumentText)))
    }

    /// Slugged from the title, so the same name recreates the same id and old sessions follow.
    static func id(for title: String) -> String {
        let slugged = title.lowercased().map { character -> String in
            character.isLetter || character.isNumber ? String(character) : "-"
        }.joined()
        let trimmed = slugged.replacingOccurrences(of: "-{2,}", with: "-", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        return trimmed.isEmpty ? "custom/adapter" : "custom/\(trimmed)"
    }

    private static func arguments(_ text: String) -> [String] {
        text.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }
}
