import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct WidgetSettingsView: View {
    @Environment(WidgetCoordinator.self) private var widgets
    @State private var selected: String?
    @State private var showEditor = false
    @State private var dragging: String?
    @State private var removalCandidate: String?
    @State private var deletionCandidate: WidgetCustomFile?
    @State private var fileError: String?

    var body: some View {
        Form {
            Section {
                Toggle(isOn: enabled) {
                    SettingsRowTitle(.widgetsCarousel, "Enable widgets")
                    Text(
                        "A horizontal card strip under the launcher search field when the field is empty."
                    )
                }
                SettingsRow(title: "Show Launcher with Widgets", anchor: .widgetsCarousel) {
                    ShortcutRecorder(action: .showWidgetLauncher)
                }
                Picker("Scroll direction", selection: Binding(
                    get: { widgets.board.scrollDirection ?? .horizontal },
                    set: { widgets.setScrollDirection($0) })) {
                    Text("Horizontal").tag(WidgetScrollDirection.horizontal)
                    Text("Vertical").tag(WidgetScrollDirection.vertical)
                }
                if widgets.board.enabled, let slot = previewSlot {
                    WidgetFace(slot: slot, isPreview: true)
                        .allowsHitTesting(false)
                        .frame(height: 112)
                }
            } header: {
                SettingsSectionHeader(.widgetsCarousel)
            } footer: {
                if widgets.board.enabled {
                    Text("Open the launcher, leave search empty, and scroll in the selected direction.")
                } else {
                    Text("Turn on Enable widgets to show the strip in the launcher.")
                }
            }

            Section {
                ForEach(widgets.board.slots) { slot in
                    cardRow(slot)
                }
                addMenu
            } header: {
                SettingsSectionHeader(.widgetsBoard)
            } footer: {
                Text("Drag rows to reorder. Typing in search hides the strip until you clear the field.")
            }

            if let id = selected ?? widgets.board.slots.first?.id {
                Section {
                    WidgetSlotEditor(slotID: id)
                } header: {
                    Text(widgets.title(forSlot: id))
                }
            }

            Section {
                Button("New Widget…") { showEditor = true }
                ForEach(widgets.customWidgetFiles()) { file in
                    HStack {
                        Text(file.name)
                        Text(file.script ? "JavaScript" : "JSON")
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Add") { widgets.add(file.slotID) }
                            .disabled(widgets.board.slots.contains { $0.id == file.slotID })
                        Button("Delete", role: .destructive) { deletionCandidate = file }
                    }
                }
                if let fileError {
                    Text(fileError)
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            } header: {
                SettingsSectionHeader(.widgetsCustom)
            } footer: {
                Text(widgets.widgetsFolder.path)
            }
        }
        .formStyle(.grouped)
        .settingsScrollTarget(.widgets)
        .confirmationDialog(
            removalCandidate.map { String(localized: "Remove “\(widgets.title(forSlot: $0))”?") } ?? "",
            isPresented: Binding(get: { removalCandidate != nil }, set: { if !$0 { removalCandidate = nil } }),
            titleVisibility: .visible
        ) {
            Button("Remove", role: .destructive) {
                if let id = removalCandidate { widgets.remove(id) }
                if selected == removalCandidate { selected = nil }
                removalCandidate = nil
            }
            Button("Cancel", role: .cancel) { removalCandidate = nil }
        } message: {
            Text("Its settings will be lost.")
        }
        .confirmationDialog(
            deletionCandidate.map { String(localized: "Delete “\($0.name)”?") } ?? "",
            isPresented: Binding(get: { deletionCandidate != nil }, set: { if !$0 { deletionCandidate = nil } }),
            titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) {
                if let file = deletionCandidate {
                    fileError = widgets.deleteCustomWidget(name: file.name, script: file.script)
                }
                deletionCandidate = nil
            }
            Button("Cancel", role: .cancel) { deletionCandidate = nil }
        } message: {
            Text("The widget file moves to the Trash.")
        }
        .onAppear { widgets.reload() }
        .sheet(isPresented: $showEditor) { WidgetFileEditor() }
    }

    private var enabled: Binding<Bool> {
        Binding(get: { widgets.board.enabled }, set: { widgets.setEnabled($0) })
    }

    private var previewSlot: WidgetSlot? {
        widgets.board.slots.first { $0.id == selected } ?? widgets.board.slots.first
    }

    private func span(_ slot: WidgetSlot) -> Binding<WidgetSpan> {
        Binding(get: { slot.span }, set: { widgets.setSpan(slot.id, span: $0) })
    }

    /// Tapping a row picks the card whose settings show below, so the choice has to be visible.
    private func cardRow(_ slot: WidgetSlot) -> some View {
        let isSelected = (selected ?? widgets.board.slots.first?.id) == slot.id
        return HStack {
            Image(systemName: isSelected ? "checkmark.circle.fill" : (WidgetID.builtin(slot.source)?.symbol ?? "square.grid.2x2"))
                .foregroundStyle(isSelected ? Color.accentColor : Theme.Colors.textSecondary)
                .frame(width: 20)
            Text(widgets.title(forSlot: slot.id))
                .fontWeight(isSelected ? .semibold : .regular)
                .lineLimit(1)
            Spacer()
            Picker("Size", selection: span(slot)) {
                ForEach(WidgetSpan.allCases, id: \.self) { size in
                    Text(size == .compact ? "1×" : "2×").tag(size)
                }
            }
            .labelsHidden()
            .frame(width: 110)
            Button { selected = widgets.duplicate(slot.id) } label: {
                Image(systemName: "plus.square.on.square")
            }
            .buttonStyle(.plain)
            .help("Duplicate")
            Button { requestRemoval(slot.id) } label: {
                Image(systemName: "minus.circle")
            }
            .buttonStyle(.plain)
            .help("Remove")
        }
        .contentShape(Rectangle())
        .onTapGesture { selected = slot.id }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .onDrag {
            dragging = slot.id
            return NSItemProvider(object: slot.id as NSString)
        }
        .onDrop(of: [.text], delegate: WidgetReorderDelegate(
            target: slot.id, dragging: $dragging, widgets: widgets))
    }

    /// A configured card asks first; an untouched one simply leaves.
    private func requestRemoval(_ id: String) {
        if widgets.board.slot(id)?.hasUserSettings == true {
            removalCandidate = id
        } else {
            widgets.remove(id)
            if selected == id { selected = nil }
        }
    }

    private var addMenu: some View {
        Menu("Add built-in widget") {
            ForEach(WidgetKind.allCases) { kind in
                Button(kind.title) { widgets.add(kind.rawValue); selected = kind.rawValue }
                    .disabled(widgets.board.slots.contains { $0.id == kind.rawValue })
            }
        }
    }

}

private struct WidgetFileEditor: View {
    @Environment(WidgetCoordinator.self) private var widgets
    @Environment(\.dismiss) private var dismiss
    @State private var name = "my-widget"
    @State private var bodyText = Self.sampleJSON
    @State private var isScript = false
    @State private var preview: JSONWidgetDocument?
    @State private var error: String?
    @State private var importing = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: Theme.Spacing.md) {
                Picker(selection: $isScript) {
                    Text("JSON").tag(false)
                    Text("JavaScript").tag(true)
                } label: {
                    EmptyView()
                }
                .pickerStyle(.segmented)
                .fixedSize()
                TextField("File name", text: $name)
            }
            TextEditor(text: $bodyText)
                .font(.system(.caption, design: .monospaced))
                .frame(minHeight: 180)
            if let document = preview {
                Text("Preview").font(.caption).foregroundStyle(.secondary)
                WidgetCardChrome(title: document.title, symbol: document.symbol ?? "square.dashed") {
                    JSONWidgetContent(document: document).allowsHitTesting(false)
                }
                .frame(height: 112)
            }
            if let error { Text(error).font(.caption).foregroundStyle(.red) }
            HStack {
                Button("Import…") { importing = true }
                Button("Reset sample") {
                    bodyText = isScript ? Self.sampleScript : Self.sampleJSON
                    error = nil
                }
                Spacer()
                Button("Cancel") { dismiss() }
                Button("Save Widget") {
                    error = widgets.saveCustomWidget(name: name, contents: bodyText, script: isScript)
                    if error == nil { dismiss() }
                }
            }
        }
        .padding(20)
        .frame(width: 480)
        .task(id: "\(isScript)\n\(bodyText)") {
            guard isScript else {
                preview = Self.decode(bodyText)
                return
            }
            // The script limit is a quarter second, too long to sit under every keystroke.
            try? await Task.sleep(for: .milliseconds(400))
            let source = bodyText
            let evaluated = Task.detached { WidgetScriptRunner.evaluate(source: source) }
                preview = try? await evaluated.value.get()
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json, .javaScript]) { result in
            do {
                let url = try result.get()
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                bodyText = try String(contentsOf: url, encoding: .utf8)
                name = url.deletingPathExtension().lastPathComponent
                isScript = url.pathExtension.lowercased() == "js"
                error = nil
            } catch {
                self.error = error.localizedDescription
            }
        }
    }

    private static func decode(_ text: String) -> JSONWidgetDocument? {
        try? JSONDecoder().decode(JSONWidgetDocument.self, from: Data(text.utf8))
    }

    private static let sampleJSON = """
        {
          "schemaVersion": 1,
          "template": "status",
          "title": "Status",
          "subtitle": "Edit this file, then save."
        }
        """

    private static let sampleScript = """
        return {
          schemaVersion: 1,
          template: "status",
          title: "Status",
          subtitle: "Returned by the script."
        }
        """
}

private struct WidgetReorderDelegate: DropDelegate {
    let target: String
    @Binding var dragging: String?
    let widgets: WidgetCoordinator

    func dropEntered(info: DropInfo) {
        guard let dragging, dragging != target,
            let from = widgets.board.slots.firstIndex(where: { $0.id == dragging }),
            let to = widgets.board.slots.firstIndex(where: { $0.id == target })
        else { return }
        widgets.move(from: IndexSet(integer: from), to: to > from ? to + 1 : to)
    }

    func performDrop(info: DropInfo) -> Bool {
        guard dragging != nil else { return false }
        dragging = nil
        return true
    }
}

/// One card's own fields, drawn by the Settings pane and the palette's widget catalog alike.
struct WidgetSlotEditor: View {
    @Environment(WidgetCoordinator.self) private var widgets
    var slotID: String

    var body: some View {
        let source = widgets.board.slot(slotID)?.source ?? slotID
        TextField("Profile name", text: settingsText(slotID, get: { $0.profileName ?? "" }) { text, settings in
            settings.profileName = text.isEmpty ? nil : text
        })
        if widgets.board.slot(slotID)?.span == .compact {
            Picker("Expanded size", selection: Binding(
                get: { widgets.board.slot(slotID)?.settings.expandedSlots ?? 2 },
                set: { size in widgets.updateSettings(slotID) { $0.expandedSlots = size == 3 ? 3 : nil } })) {
                Text(verbatim: "2×").tag(2)
                Text(verbatim: "3×").tag(3)
            }
        }
        if let profiles = widgets.cache.documents[source]?.profiles, !profiles.isEmpty {
            Picker("Profile name", selection: Binding(
                get: { widgets.board.slot(slotID)?.settings.jsonProfile ?? "" },
                set: { value in widgets.updateSettings(slotID) { $0.jsonProfile = value.isEmpty ? nil : value } })) {
                Text("Default").tag("")
                ForEach(profiles.keys.sorted(), id: \.self) { name in Text(name).tag(name) }
            }
        } else if source == WidgetKind.git.rawValue {
            TextField(
                "Repositories, one path per line",
                text: settingsText(slotID, get: { $0.gitPaths.joined(separator: "\n") }) { text, settings in
                    // Keep the trailing empty line while the next path is being entered.
                    settings.gitPaths = text.components(separatedBy: "\n")
                },
                axis: .vertical)
                .lineLimit(2...4)
            Button("Choose Folders…") { widgets.chooseRepositories(slotID) }
        } else if source == WidgetKind.cicd.rawValue {
            WidgetCISettings(slotID: slotID).id(slotID)
        } else if source == WidgetKind.ssh.rawValue {
            WidgetSSHSettings(slotID: slotID)
        } else if source == WidgetKind.docker.rawValue {
            TextField("Docker context", text: settingsText(slotID, get: { $0.dockerContext ?? "" }) { text, settings in
                settings.dockerContext = text.isEmpty ? nil : text
            })
        } else if source == WidgetKind.kubernetes.rawValue {
            WidgetKubernetesSettings(slotID: slotID)
        } else if source == WidgetKind.endpoints.rawValue {
            TextField("Endpoint URL", text: settingsText(slotID, get: { $0.endpointURL ?? "" }) { text, settings in
                settings.endpointURL = text.isEmpty ? nil : text
            })
        } else if source == WidgetKind.weather.rawValue {
            TextField(
                "City",
                text: settingsText(slotID, get: { $0.weatherPlace }) { text, settings in
                    settings.weatherPlace = text
                })
        } else if source == WidgetKind.focus.rawValue {
            Toggle("Pomodoro", isOn: Binding(
                get: { widgets.board.slot(slotID)?.settings.focusPomodoro ?? false },
                set: { value in widgets.updateSettings(slotID) { $0.focusPomodoro = value } }))
            Stepper(
                "\(widgets.board.slot(slotID)?.settings.clampedFocusMinutes ?? 25) minutes",
                value: focusMinutes(slotID), in: 5...240, step: 5)
            if widgets.board.slot(slotID)?.settings.focusPomodoro ?? false {
                Stepper(value: Binding(
                    get: { widgets.board.slot(slotID)?.settings.clampedBreakMinutes ?? 5 },
                    set: { value in widgets.updateSettings(slotID) { $0.focusBreakMinutes = value } }), in: 1...60) {
                    HStack {
                        Text("Break")
                        Text("\(widgets.board.slot(slotID)?.settings.clampedBreakMinutes ?? 5)")
                        Text("min")
                    }
                }
            }
        }
    }

    private func settingsText(
        _ id: String,
        get: @escaping (WidgetSlotSettings) -> String,
        set: @escaping (String, inout WidgetSlotSettings) -> Void
    ) -> Binding<String> {
        Binding(
            get: { widgets.board.slot(id).map { get($0.settings) } ?? "" },
            set: { text in widgets.updateSettings(id) { set(text, &$0) } })
    }

    private func focusMinutes(_ id: String) -> Binding<Int> {
        Binding(
            get: { widgets.board.slot(id)?.settings.clampedFocusMinutes ?? 25 },
            set: { minutes in widgets.updateSettings(id) { $0.focusMinutes = minutes } })
    }
}

/// Profile fields are separate from the machine's global kubectl context.
struct WidgetKubernetesSettings: View {
    @Environment(WidgetCoordinator.self) private var widgets
    var slotID: String

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            HStack {
                TextField("Kubeconfig path", text: field(\.kubeconfig))
                Button("Choose…") {
                    let panel = NSOpenPanel()
                    panel.canChooseFiles = true
                    panel.canChooseDirectories = false
                    panel.allowsMultipleSelection = false
                    panel.showsHiddenFiles = true
                    if panel.runModal() == .OK, let url = panel.url {
                        field(\.kubeconfig).wrappedValue = url.path
                    }
                }
            }
            HStack {
                TextField("Context", text: field(\.context))
                choiceMenu(namespaces: false)
            }
            HStack {
                TextField("Namespace", text: field(\.namespace))
                choiceMenu(namespaces: true)
            }
            Picker("Refresh interval", selection: Binding(
                get: { widgets.board.slot(slotID)?.settings.kubernetes?.refreshInterval ?? 30 },
                set: { value in
                    widgets.updateSettings(slotID) { settings in
                        var profile = settings.kubernetes ?? WidgetKubernetesProfile(kubeconfig: "", context: "", namespace: "")
                        profile.refreshInterval = value
                        settings.kubernetes = profile
                    }
                })) {
                    ForEach([15, 30, 60, 300], id: \.self) { seconds in
                        Text(Duration.seconds(seconds).formatted(.units(allowed: [.minutes, .seconds], width: .wide)))
                            .tag(seconds)
                    }
                }
            if let error = widgets.kubernetesContexts[slotID]?.error ?? widgets.kubernetesNamespaces[slotID]?.error {
                Text(error).font(.caption).foregroundStyle(Theme.Colors.textSecondary)
            }
        }
        .onDisappear { widgets.cancelKubernetesChoices(slotID) }
    }

    private func choiceMenu(namespaces: Bool) -> some View {
        let values = namespaces ? widgets.kubernetesNamespaces[slotID]?.values : widgets.kubernetesContexts[slotID]?.values
        return Menu {
            if !namespaces, let profile = widgets.board.slot(slotID)?.settings.kubernetes {
                ForEach(profile.savedContexts ?? [], id: \.self) { target in
                    Menu(target.name + " · " + target.namespace) {
                        Button(target.kubeconfig) { widgets.selectKubernetesContext(target, for: slotID) }
                        Button("Remove") {
                            widgets.updateSettings(slotID) { $0.kubernetes?.savedContexts?.removeAll { $0 == target } }
                        }
                    }
                }
                Button("Save") { widgets.updateSettings(slotID) { $0.kubernetes?.saveContext() } }
                    .disabled(WidgetKubernetesQuery.pods.arguments(profile: profile) == nil)
                Divider()
            }
            Button(namespaces ? "Load namespaces" : "Load contexts") {
                widgets.loadKubernetesChoices(slotID, namespaces: namespaces)
            }
            ForEach(values ?? [], id: \.self) { value in
                Button(value) {
                    field(namespaces ? \.namespace : \.context).wrappedValue = value
                }
            }
        } label: { Image(systemName: "chevron.down") }
        .menuStyle(.borderlessButton).fixedSize()
        .help(namespaces ? "Namespace" : "Context")
    }

    private func field(_ key: WritableKeyPath<WidgetKubernetesProfile, String>) -> Binding<String> {
        Binding(
            get: { widgets.board.slot(slotID)?.settings.kubernetes?[keyPath: key] ?? "" },
            set: { value in
                widgets.updateSettings(slotID) { settings in
                    var profile = settings.kubernetes ?? WidgetKubernetesProfile(kubeconfig: "", context: "", namespace: "")
                    if profile[keyPath: key] != value {
                        if key == \.kubeconfig { profile.context = ""; profile.namespace = "" }
                        if key == \.context { profile.namespace = "" }
                        profile.workload = nil
                    }
                    profile[keyPath: key] = value
                    settings.kubernetes = profile
                }
            })
    }
}

struct WidgetSSHSettings: View {
    @Environment(WidgetCoordinator.self) private var widgets
    var slotID: String

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            TextField("Host or SSH alias", text: field(\.sshHost))
            TextField("User", text: field(\.sshUser))
            Picker("Terminal", selection: Binding(
                get: { widgets.board.slot(slotID)?.settings.sshTerminalBundleID ?? "" },
                set: { value in widgets.updateSettings(slotID) { $0.sshTerminalBundleID = value.isEmpty ? nil : value } }
            )) {
                Text("Default").tag("")
                ForEach(handlers, id: \.id) { handler in
                    Text(handler.name).tag(handler.id)
                }
            }
            Stepper(value: Binding(
                get: { widgets.board.slot(slotID)?.settings.sshPort ?? 22 },
                set: { value in widgets.updateSettings(slotID) { $0.sshPort = value } }), in: 1...65535) {
                if let port = widgets.board.slot(slotID)?.settings.sshPort {
                    Text("Port: \(port)")
                } else {
                    Text("Port from SSH configuration")
                }
            }
            if widgets.board.slot(slotID)?.settings.sshPort != nil {
                Button("Use SSH configuration") { widgets.updateSettings(slotID) { $0.sshPort = nil } }
            }
        }
    }

    private var handlers: [(id: String, name: String)] {
        guard let url = URL(string: "ssh://localhost") else { return [] }
        return NSWorkspace.shared.urlsForApplications(toOpen: url).compactMap { application in
            guard let id = Bundle(url: application)?.bundleIdentifier else { return nil }
            return (id, FileManager.default.displayName(atPath: application.path))
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private func field(_ key: WritableKeyPath<WidgetSlotSettings, String?>) -> Binding<String> {
        Binding(get: { widgets.board.slot(slotID)?.settings[keyPath: key] ?? "" },
                set: { value in widgets.updateSettings(slotID) { $0[keyPath: key] = value.isEmpty ? nil : value } })
    }
}

/// Credentials never enter the board JSON and are scoped to this card and server origin.
struct WidgetCISettings: View {
    @Environment(WidgetCoordinator.self) private var widgets
    var slotID: String
    @State private var token = ""

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            Picker("CI provider", selection: Binding(
                get: { widgets.board.slot(slotID)?.settings.ciProvider ?? .github },
                set: { value in widgets.updateSettings(slotID) { $0.ciProvider = value } })) {
                ForEach(WidgetCIProvider.allCases, id: \.self) { provider in
                    Text(provider.title).tag(provider)
                }
            }
            TextField("CI API URL", text: Binding(
                get: { widgets.board.slot(slotID)?.settings.ciURL ?? "" },
                set: { value in widgets.updateSettings(slotID) { $0.ciURL = value.isEmpty ? nil : value } }))
            HStack {
                SecureField("CI token (optional)", text: $token)
                Button("Save token") {
                    widgets.saveCISecret(slotID, token: token)
                    if widgets.ciCredentialErrors[slotID] == nil { token = "" }
                }.disabled(token.isEmpty)
                if widgets.board.slot(slotID)?.settings.ciCredentialID != nil {
                    Button("Remove token") { widgets.clearCISecret(slotID) }
                }
            }
            if let error = widgets.ciCredentialErrors[slotID] {
                Text(error).font(.caption).foregroundStyle(Theme.Colors.textSecondary)
            } else if widgets.board.slot(slotID)?.settings.ciCredentialID != nil {
                Text("Stored in Keychain").font(.caption).foregroundStyle(Theme.Colors.textSecondary)
            }
        }
    }
}
