import SwiftUI

/// The new-task screen: a short prompt, the composer with its controls, and the recent projects.
struct AgentNewTaskView: View {
    @Environment(AgentCoordinator.self) private var coordinator
    let composerHeight: CGFloat

    /// One key per (adapter, folder, scan) triple; a rescan re-asks a retained pick.
    private var preflightKey: String {
        "\(coordinator.selectedHarnessID ?? "")|\(coordinator.effectiveFolder.path)|\(coordinator.scanning)"
    }

    var body: some View {
        VStack {
            Spacer(minLength: 0)
            VStack(alignment: .leading, spacing: Theme.Spacing.lg) {
                heading
                if let failure = coordinator.selectedReport?.failure {
                    Text(verbatim: failure)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                composer
                if coordinator.voiceUnavailable {
                    Text("Check Voice Ask settings and microphone availability.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                projectChips
            }
            .frame(maxWidth: Theme.Size.aiChatReadingWidth)
            .padding(.horizontal, Theme.Spacing.xxl)
            Spacer(minLength: 0)
        }
        .onChange(of: preflightKey, initial: true) { coordinator.preflight() }
        .onDisappear {
            coordinator.cancelNewTaskDictation()
            coordinator.cancelPreflight()
        }
    }

    private var composer: some View {
        let state = coordinator.composerState(in: nil)
        return AgentComposer(
            session: nil,
            state: state,
            draft: Binding(
                get: { coordinator.draft },
                set: { coordinator.draft = $0 }),
            images: coordinator.newTaskImages,
            maximumTextHeight: composerHeight,
            canStart: coordinator.canStartNewTask,
            harness: coordinator.harnessFacts(),
            project: coordinator.projectFacts(in: nil),
            tools: coordinator.toolsFacts(state, in: nil),
            computerUse: coordinator.computerUseFacts(state, in: nil),
            model: coordinator.modelFacts(state, in: nil),
            mode: coordinator.modeFacts(state, in: nil),
            onAttachImages: { coordinator.chooseImages(in: nil) },
            onRemoveImage: { coordinator.removeImage($0, in: nil) },
            isRecording: coordinator.recordingTask,
            listeningTranscript: coordinator.voiceTranscript,
            onDictate: { coordinator.startDictation() },
            onSend: {
                Task {
                    await coordinator.start(
                        coordinator.promptBlocks(
                            text: coordinator.draft, images: coordinator.newTaskImages))
                }
            })
    }

    /// What this screen is for, said once; the composer's placeholder carries the rest.
    @ViewBuilder private var heading: some View {
        if coordinator.scanning {
            HStack(spacing: Theme.Spacing.sm) {
                ProgressView().controlSize(.small)
                Text("Looking for installed agents…")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        } else if coordinator.harnessFacts() == nil {
            HStack(spacing: Theme.Spacing.md) {
                Text("No ACP agent found")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Button("Agents Settings") { coordinator.showSettings() }
                    .controlSize(.small)
            }
        } else {
            Text("What should the agent do?")
                .font(.headline)
                .foregroundStyle(Theme.Colors.textSecondary)
        }
    }

    /// The recent projects, newest first; picking one sets the folder the agent works in.
    @ViewBuilder private var projectChips: some View {
        if !coordinator.projects.isEmpty {
            ScrollView(.horizontal) {
                HStack(spacing: Theme.Spacing.sm) {
                    ForEach(coordinator.projects, id: \.absoluteString) { project in
                        projectChip(project)
                    }
                }
            }
            .scrollIndicators(.never)
        }
    }

    private func projectChip(_ project: URL) -> some View {
        let selected = project.standardizedFileURL.path
            == coordinator.effectiveFolder.standardizedFileURL.path
        return Button {
            coordinator.folder = project
        } label: {
            HStack(spacing: Theme.Spacing.sm) {
                SymbolImage(name: "folder", size: Theme.Size.transcriptGlyph)
                    .foregroundStyle(selected ? Theme.Colors.textPrimary : Theme.Colors.textTertiary)
                Text(verbatim: project.lastPathComponent)
                    .font(Theme.Typography.rowTrailing)
                    .lineLimit(1)
            }
            .background(Capsule().fill(selected ? Theme.Colors.selection : Color.clear))
            .chatChip()
        }
        .buttonStyle(.plain)
        .help(project.path)
        .accessibilityLabel("Project \(project.lastPathComponent)")
    }
}
