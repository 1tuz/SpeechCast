import Combine
import SwiftUI

struct AgentsSettingsView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(AgentSettingsStore.self) private var store
    @Environment(MainAppLink.self) private var mainApp
    @State private var editor: AgentHarnessEditorTarget?
    @State private var pendingRemoval: AgentHarnessConfiguration.Custom?
    @State private var screenRecordingGranted = Permissions.hasScreenRecording()
    @State private var accessibilityGranted = Permissions.isAccessibilityTrusted()
    private let grantTimer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        Form {
            adapters
            computerUse
            FeatureCommandsSection(owner: .agents, anchor: .agentsShortcuts)
            diagnostics
        }
        .formStyle(.grouped)
        .settingsScrollTarget(.agents)
        .onAppear(perform: refreshGrants)
        .onReceive(grantTimer) { _ in refreshGrants() }
        .settingsEditorPanel(item: $editor) { target in
            AgentHarnessEditor(
                target: target,
                onSave: { adapter in
                    if target.isNew { store.addCustom(adapter) } else { store.updateCustom(adapter) }
                    editor = nil
                },
                onCancel: { editor = nil })
        }
        .confirmationDialog(
            pendingRemoval.map { String(localized: "Remove \($0.title)?") }
                ?? String(localized: "Remove this adapter?"),
            isPresented: removalBinding, presenting: pendingRemoval
        ) { _ in
            Button("Remove", role: .destructive) {
                if let adapter = pendingRemoval { store.removeCustom(id: adapter.id) }
                pendingRemoval = nil
            }
        } message: { _ in
            Text("Its sessions stay in history and come back if you add the adapter again.")
        }
    }

    private var removalBinding: Binding<Bool> {
        Binding(get: { pendingRemoval != nil }, set: { if !$0 { pendingRemoval = nil } })
    }

    private var adapters: some View {
        Section {
            ForEach(store.configuration.all) { harness in
                AdapterRow(
                    harness: harness,
                    status: mainApp.status.agentInstallations.first { $0.harnessID == harness.id },
                    isEnabled: Binding(
                        get: { store.override(for: harness.id)?.isEnabled ?? true },
                        set: { enabled in
                            var override =
                                store.override(for: harness.id)
                                ?? AgentHarnessConfiguration.Override()
                            override.isEnabled = enabled
                            store.setOverride(override, for: harness.id)
                        }),
                    onEdit: {
                        guard let adapter = store.configuration.custom.first(where: { $0.id == harness.id })
                        else { return }
                        editor = AgentHarnessEditorTarget(
                            adapter: adapter, isNew: false,
                            takenIDs: Set(store.configuration.custom.map(\.id))
                                .subtracting([adapter.id]))
                    },
                    onRemove: {
                        guard let adapter = store.configuration.custom.first(where: { $0.id == harness.id })
                        else { return }
                        pendingRemoval = adapter
                    })
            }
            Button {
                editor = AgentHarnessEditorTarget(
                    adapter: AgentHarnessConfiguration.Custom(id: "", title: "", command: "", arguments: []),
                    isNew: true, takenIDs: Set(store.configuration.custom.map(\.id)))
            } label: {
                Label {
                    SettingsRowTitle(.agentsAdapters, "Add Adapter…")
                } icon: {
                    Image(systemName: "plus")
                        .foregroundStyle(.primary)
                }
            }
        } header: {
            SettingsSectionHeader(.agentsAdapters)
        } footer: {
            Text("Adapters are the ACP commands SpeechCast offers as agents.")
                .font(.caption)
                .foregroundStyle(.secondary)
            Text("Nothing is launched to find them.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var computerUse: some View {
        Section {
            Picker(
                "Computer Use",
                selection: Binding(
                    // An absent stored name shows as Off instead of an invisible selection.
                    get: {
                        let stored = settings.agentComputerUse
                        return mainApp.status.computerUseChoices.contains { $0.name == stored } ? stored : ""
                    },
                    set: { settings.agentComputerUse = $0 })
            ) {
                Text("Off").tag("")
                ForEach(mainApp.status.computerUseChoices) { choice in
                    Text(verbatim: choice.title).tag(choice.name)
                }
            }
            .accessibilityLabel("Preferred Computer Use server")
            permissionRow(
                granted: screenRecordingGranted,
                subtitle: "Lets Computer Use read the screen.",
                help: "Opens Privacy & Security › Screen Recording.",
                symbol: "display", open: Permissions.openScreenRecordingSettings
            ) {
                SettingsRowTitle(.agentsComputerUse, "Screen Recording")
            }
            permissionRow(
                granted: accessibilityGranted,
                subtitle: "Lets Computer Use click and type.",
                help: "Opens Privacy & Security › Accessibility.",
                symbol: "accessibility.fill", open: Permissions.openAccessibilitySettings
            ) {
                SettingsRowTitle(.agentsComputerUse, "Accessibility")
            }
        } header: {
            SettingsSectionHeader(.agentsComputerUse)
        } footer: {
            Text("One server may see and control your Mac.")
                .font(.caption)
                .foregroundStyle(.secondary)
            Text("SpeechCast asks for permission again for every session.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func permissionRow(
        granted: Bool, subtitle: LocalizedStringResource, help: LocalizedStringResource,
        symbol: String, open: @escaping () -> Void, @ViewBuilder title: () -> some View
    ) -> some View {
        LabeledContent {
            HStack(spacing: Theme.Spacing.lg) {
                HStack(spacing: Theme.Spacing.xs) {
                    Image(systemName: granted ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .accessibilityHidden(true)
                    Text(granted ? "Granted" : "Not granted")
                }
                .foregroundStyle(
                    granted ? AnyShapeStyle(Theme.Widget.statusSuccess)
                            : AnyShapeStyle(Theme.Widget.statusPending))
                Button("Open…", action: open)
                    .help(help.resolved())
            }
        } label: {
            HStack(spacing: Theme.Spacing.lg) {
                SettingsSymbolTile(symbol: symbol, tint: SettingsTab.agents.tint, scale: .feature)
                VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                    title()
                    Text(subtitle)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func refreshGrants() {
        let recording = Permissions.hasScreenRecording()
        if recording != screenRecordingGranted { screenRecordingGranted = recording }
        let trusted = Permissions.isAccessibilityTrusted()
        if trusted != accessibilityGranted { accessibilityGranted = trusted }
    }

    private var diagnostics: some View {
        Section {
            ForEach(store.configuration.all) { harness in
                DiagnosticRow(
                    harness: harness,
                    report: mainApp.status.agentHarnessReports[harness.id],
                    inFlight: mainApp.status.agentProbesInFlight.contains(harness.id),
                    onCheck: { mainApp.send(.probeAgentHarness(harness.id)) })
            }
        } header: {
            SettingsSectionHeader(.agentsDiagnostics)
        } footer: {
            Text("A check starts the adapter once.")
                .font(.caption)
                .foregroundStyle(.secondary)
            Text("It creates no session and sends no prompt.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

/// The row shell is local on purpose: its subtitle pairs a monospaced command line with a status,
/// which `SettingsRow`'s fixed subtitle cannot carry and shared components should not grow for.
private struct AdapterRow: View {
    let harness: AgentHarness
    let status: AgentInstallationStatus?
    @Binding var isEnabled: Bool
    let onEdit: () -> Void
    let onRemove: () -> Void

    var body: some View {
        LabeledContent {
            if harness.isBuiltIn {
                Toggle("", isOn: $isEnabled)
                    .labelsHidden()
                    .accessibilityLabel("Enable \(harness.title)")
            } else {
                Button(action: onEdit) { Image(systemName: "pencil") }
                    .buttonStyle(.plain)
                    .help("Edit \(harness.title)")
                    .accessibilityLabel("Edit \(harness.title)")
                Button(action: onRemove) {
                    Image(systemName: "trash").foregroundStyle(Theme.Colors.destructive)
                }
                .buttonStyle(.plain)
                .help("Remove \(harness.title)")
                .accessibilityLabel("Remove \(harness.title)")
            }
        } label: {
            HStack(spacing: Theme.Spacing.lg) {
                SettingsSymbolTile(
                    symbol: SettingsTab.agents.systemImage, tint: SettingsTab.agents.tint, scale: .feature)
                VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                    Text(verbatim: harness.title)
                    Text(verbatim: invocation)
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    if !statusLine.isEmpty {
                        Text(verbatim: statusLine)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                }
            }
            // Dimmed, not disabled: the toggle has to stay reachable to re-enable the adapter.
            .opacity(isEnabled ? 1 : 0.45)
        }
        .help(invocation)
    }

    private var invocation: String {
        ([harness.command] + harness.arguments).joined(separator: " ")
    }

    private var statusLine: String {
        guard let status else { return "" }
        if status.isInstalled, let path = status.executable {
            return [String(localized: "Found"), path].joined(separator: " — ")
        }
        if status.requiresAdapter {
            let hint = harness.installHint ?? ""
            return [String(localized: "Adapter required"), hint]
                .filter { !$0.isEmpty }.joined(separator: " — ")
        }
        let hint = harness.installHint ?? ""
        return [String(localized: "Not installed"), hint]
            .filter { !$0.isEmpty }.joined(separator: " — ")
    }
}

private struct DiagnosticRow: View {
    let harness: AgentHarness
    let report: AgentHarnessReport?
    let inFlight: Bool
    let onCheck: () -> Void

    var body: some View {
        LabeledContent {
            HStack(spacing: Theme.Spacing.lg) {
                if inFlight {
                    ProgressView().controlSize(.small)
                }
                Button("Check", action: onCheck)
                    .disabled(inFlight)
            }
        } label: {
            VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                Text(verbatim: harness.title)
                if let report {
                    if report.isReachable {
                        reachableLines(report)
                    } else if let failure = report.failure {
                        Text(verbatim: failure)
                            .font(.caption)
                            .foregroundStyle(Theme.Colors.warning)
                            .lineLimit(2)
                            .textSelection(.enabled)
                    }
                } else {
                    Text(verbatim: invocation)
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
        }
    }

    @ViewBuilder private func reachableLines(_ report: AgentHarnessReport) -> some View {
        if let agent = report.agent {
            Text(verbatim: "\(agent.title ?? agent.name) \(agent.version)")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        if let account = report.auth?.accounts.first?.label {
            Text(verbatim: account)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
        }
        if !Self.capabilities(of: report).isEmpty {
            Text(verbatim: Self.capabilities(of: report).joined(separator: " · "))
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)
        }
    }

    private var invocation: String {
        ([harness.command] + harness.arguments).joined(separator: " ")
    }

    private static func capabilities(of report: AgentHarnessReport) -> [String] {
        guard let capabilities = report.capabilities else { return [] }
        var labels: [String] = []
        if capabilities.loadSession { labels.append(String(localized: "Restores sessions")) }
        if capabilities.sessionList { labels.append(String(localized: "Lists sessions")) }
        if let count = report.options?.model?.choices.count, count > 0 {
            labels.append(String(localized: "\(count) models"))
        }
        if capabilities.promptImages { labels.append(String(localized: "Accepts images")) }
        return labels
    }
}
