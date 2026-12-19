import SwiftUI

/// The new-task screen: adapter, project, servers and the composer, centred in the detail column.
/// Task 5 replaces these controls with capability-driven menus bound to this same state.
struct AgentNewTaskView: View {
    @Environment(AgentCoordinator.self) private var coordinator
    let composerHeight: CGFloat

    /// One key per (adapter, folder, scan) triple, so a retained pick is asked again after a rescan.
    private var preflightKey: String {
        "\(coordinator.selectedHarnessID ?? "")|\(coordinator.effectiveFolder.path)|\(coordinator.scanning)"
    }

    var body: some View {
        VStack {
            Spacer(minLength: 0)
            VStack(alignment: .leading, spacing: Theme.Spacing.lg) {
                controls
                    .frame(maxWidth: .infinity, alignment: .leading)
                AgentComposer(
                    session: nil, draft: Binding(
                        get: { coordinator.draft },
                        set: { coordinator.draft = $0 }),
                    isRecording: coordinator.recordingTask, maximumTextHeight: composerHeight,
                    canStart: coordinator.canStartNewTask,
                    onStart: { prompt in
                        Task { await coordinator.start(prompt) }
                    },
                    onDictate: { coordinator.startDictation() })
            }
            .frame(maxWidth: Theme.Size.aiChatReadingWidth)
            .padding(.horizontal, Theme.Spacing.xxl)
            Spacer(minLength: 0)
        }
        .onChange(of: preflightKey, initial: true) { coordinator.preflight() }
        .onDisappear {
            coordinator.cancelDictation()
            coordinator.cancelPreflight()
        }
    }

    @ViewBuilder private var controls: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            if coordinator.enabledInstallations.contains(where: { $0.executable != nil }) {
                adapterPicker
            } else if coordinator.scanning {
                HStack(spacing: Theme.Spacing.sm) {
                    ProgressView().controlSize(.small)
                    Text("Looking for installed agents…")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            } else {
                Text("No ACP agent found")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Button("Agents Settings…") { coordinator.showSettings() }
                    .controlSize(.small)
            }
            projectPicker
            if coordinator.isGitRepository {
                Toggle("Use a separate Git worktree", isOn: bindableWorktree)
            }
            if !coordinator.servers.isEmpty {
                serverToggles
            }
            if coordinator.voiceUnavailable {
                Text("Check Voice Ask settings and microphone availability.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var adapterPicker: some View {
        Picker("Agent", selection: bindableHarness) {
            Text("Choose Agent").tag(String?.none)
            ForEach(coordinator.enabledInstallations.filter { $0.executable != nil }) { installation in
                Text(verbatim: installation.harness.title).tag(String?.some(installation.harness.id))
            }
        }
        .pickerStyle(.menu)
        .labelsHidden()
        .frame(maxWidth: Theme.Size.dialogWidth, alignment: .leading)
    }

    private var projectPicker: some View {
        Menu {
            if !coordinator.projects.isEmpty {
                ForEach(Array(coordinator.projects.enumerated()), id: \.element) { _, project in
                    Button(project.lastPathComponent) { coordinator.folder = project }
                }
                Divider()
            }
            Button("Choose Folder…") { coordinator.chooseFolder() }
        } label: {
            HStack(spacing: Theme.Spacing.sm) {
                Image(systemName: "folder")
                    .font(.callout)
                    .foregroundStyle(Theme.Colors.textSecondary)
                Text(verbatim: coordinator.effectiveFolder.path)
                    .font(.callout)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Image(systemName: "chevron.down")
                    .font(Theme.Typography.disclosure)
                    .foregroundStyle(Theme.Colors.textTertiary)
            }
            .composerControl()
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .frame(maxWidth: Theme.Size.dialogWidth, alignment: .leading)
        .help("The folder the agent works in")
        .accessibilityLabel("Project folder")
    }

    private var serverToggles: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            Text("MCP servers")
                .font(.caption)
                .foregroundStyle(Theme.Colors.textTertiary)
            ForEach(coordinator.servers) { server in
                Toggle(server.name, isOn: binding(server.id))
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .help(server.command)
            }
        }
    }

    private var bindableWorktree: Binding<Bool> {
        Binding(
            get: { coordinator.worktree },
            set: { coordinator.worktree = $0 }
        )
    }

    private var bindableHarness: Binding<String?> {
        Binding(
            get: { coordinator.selectedHarnessID },
            set: { coordinator.selectedHarnessID = $0 }
        )
    }

    private func binding(_ id: UUID) -> Binding<Bool> {
        Binding(
            get: { coordinator.selectedServers.contains(id) },
            set: { enabled in
                if enabled {
                    coordinator.selectedServers.insert(id)
                } else {
                    coordinator.selectedServers.remove(id)
                }
            })
    }
}
