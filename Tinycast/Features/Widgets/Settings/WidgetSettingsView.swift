import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct WidgetSettingsView: View {
    @Environment(WidgetCoordinator.self) private var widgets
    @State private var selected: String?
    @State private var importURL: URL?
    @State private var importingWidgets = false
    @State private var exportingWidgets = false
    @State private var transferDocument = WidgetTransferDocument()
    @State private var pendingTransfer: WidgetTransfer?
    @State private var transferError: String?
    @State private var previewExpanded = false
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
                    WidgetFace(slot: slot, isPreview: true, isExpanded: previewExpanded)
                        .allowsHitTesting(false)
                        .frame(height: 112)
                    Toggle("Preview expanded", isOn: $previewExpanded)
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

            WidgetProfilesEditor()

            Section {
                ForEach(widgets.board.slots) { slot in
                    cardRow(slot)
                }
                addMenu
                Button("Export selected widget…") {
                    if let slot = previewSlot { exportWidgets([slot]) }
                }
                .disabled(previewSlot == nil)
                Button("Export widget board…") { exportWidgets(widgets.board.slots) }
                    .disabled(widgets.board.slots.isEmpty)
                Button("Import widgets…") { importingWidgets = true }
                if let transferError { Text(transferError).foregroundStyle(.red) }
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
        .fileImporter(isPresented: $importingWidgets, allowedContentTypes: [.json]) { result in
            do { importURL = try result.get() } catch { transferError = error.localizedDescription }
        }
        .task(id: importURL) {
            guard let url = importURL else { return }
            defer { if !Task.isCancelled { importURL = nil } }
            do {
                let transfer = try await Self.readTransfer(url)
                guard !Task.isCancelled else { return }
                pendingTransfer = transfer
                transferError = nil
            } catch {
                if !Task.isCancelled { transferError = error.localizedDescription }
            }
        }
        .fileExporter(isPresented: $exportingWidgets, document: transferDocument,
                      contentType: .json, defaultFilename: "widgets") { result in
            if case .failure(let error) = result { transferError = error.localizedDescription }
        }
        .confirmationDialog("Trust these widgets?", isPresented: Binding(
            get: { pendingTransfer != nil }, set: { if !$0 { pendingTransfer = nil } }), titleVisibility: .visible) {
            Button("Import copies") {
                if let transfer = pendingTransfer, !widgets.importWidgets(transfer) {
                    transferError = String(localized: "Widgets could not be imported.")
                }
                pendingTransfer = nil
            }
            Button("Cancel", role: .cancel) { pendingTransfer = nil }
        } message: {
            Text("Import only widgets you trust. Local paths and CI credentials are removed.")
        }
        .onAppear { widgets.reload() }
        .sheet(isPresented: $showEditor) { WidgetFileEditor() }
    }

    @concurrent
    private static func readTransfer(_ url: URL) async throws -> WidgetTransfer {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        let data = try file.read(upToCount: 1_000_001) ?? Data()
        guard data.count <= 1_000_000 else { throw CocoaError(.fileReadTooLarge) }
        let transfer = try JSONDecoder().decode(WidgetTransfer.self, from: data)
        guard !transfer.safeSlots.isEmpty else { throw CocoaError(.fileReadCorruptFile) }
        return transfer
    }

    private func exportWidgets(_ slots: [WidgetSlot]) {
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            transferDocument = WidgetTransferDocument(data: try encoder.encode(WidgetTransfer(slots: slots)))
            transferError = nil
            exportingWidgets = true
        } catch { transferError = error.localizedDescription }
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
        Picker("Card header", selection: Binding(
            get: { widgets.board.slot(slotID)?.settings.header },
            set: { value in widgets.updateSettings(slotID) { $0.header = value } })) {
            Text("Icon and title").tag(WidgetHeader?.none)
            Text("Title only").tag(WidgetHeader.title as WidgetHeader?)
            Text("Icon only").tag(WidgetHeader.icon as WidgetHeader?)
        }
        Picker("Double-click action", selection: Binding(
            get: { widgets.board.slot(slotID)?.settings.doubleClickAction ?? .expand },
            set: { value in widgets.updateSettings(slotID) { $0.doubleClickAction = value } })) {
            Text("Show widget details").tag(WidgetDoubleClickAction.expand)
            Text("Open widget settings").tag(WidgetDoubleClickAction.settings)
            Text("Open HTTPS URL").tag(WidgetDoubleClickAction.url)
        }
        if widgets.board.slot(slotID)?.settings.doubleClickAction == .url {
            TextField("HTTPS URL", text: settingsText(slotID, get: { $0.doubleClickURL ?? "" }) { text, settings in
                settings.doubleClickURL = text.isEmpty ? nil : text
            })
        }
        if let kind = WidgetID.builtin(source),
           [.clipboard, .notes, .git, .quicklinks, .snippets, .favorites, .localPorts, .ssh].contains(kind) {
            Picker("Maximum items", selection: Binding(
                get: { widgets.board.slot(slotID)?.settings.itemLimit ?? 0 },
                set: { value in widgets.updateSettings(slotID) { $0.itemLimit = value == 0 ? nil : value } })) {
                Text("Default").tag(0)
                ForEach(1...6, id: \.self) { Text(verbatim: String($0)).tag($0) }
            }
        }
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
            refreshInterval(slotID, key: \.endpointRefreshInterval, defaultValue: 30, options: [15, 30, 60, 300])
        } else if source == WidgetKind.weather.rawValue {
            refreshInterval(slotID, key: \.weatherRefreshInterval, defaultValue: 900, options: [60, 300, 900, 1800])
            TextField(
                "City",
                text: settingsText(slotID, get: { $0.weatherPlace }) { text, settings in
                    settings.weatherPlace = text
                })
            Toggle("Fahrenheit", isOn: Binding(
                get: { widgets.board.slot(slotID)?.settings.weatherFahrenheit ?? false },
                set: { value in widgets.updateSettings(slotID) { $0.weatherFahrenheit = value } }))
            WeatherCitySuggestions(slotID: slotID)
            Picker("Expanded forecast", selection: Binding(
                get: { widgets.board.slot(slotID)?.settings.weatherForecast ?? .fiveDays },
                set: { mode in widgets.updateSettings(slotID) { $0.weatherForecast = mode } })) {
                Text("3 days").tag(WidgetForecast.threeDays)
                Text("5 days").tag(WidgetForecast.fiveDays)
                Text("Next 6 hours").tag(WidgetForecast.hourly)
            }
        } else if source == WidgetKind.worldClock.rawValue {
            Picker("Time Zone", selection: Binding(
                get: { widgets.board.slot(slotID)?.settings.timeZoneIdentifier ?? TimeZone.current.identifier },
                set: { value in widgets.updateSettings(slotID) { $0.timeZoneIdentifier = value } })) {
                ForEach(TimeZone.knownTimeZoneIdentifiers, id: \.self) { identifier in
                    Text(verbatim: identifier.replacingOccurrences(of: "_", with: " ")).tag(identifier)
                }
            }
        } else if source == WidgetKind.system.rawValue {
            metric("CPU", \.showCPU)
            metric("RAM", \.showRAM)
            metric("SSD", \.showDisk)
            metric(String(localized: "Network speed"), \.showNetwork)
            Toggle("Swap", isOn: Binding(
                get: { widgets.board.slot(slotID)?.settings.showSwap ?? false },
                set: { value in widgets.updateSettings(slotID) { $0.showSwap = value } }))
            Toggle("Battery", isOn: Binding(
                get: { widgets.board.slot(slotID)?.settings.showBattery ?? false },
                set: { value in widgets.updateSettings(slotID) { $0.showBattery = value } }))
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
        WidgetSettingsJSON(slotID: slotID).id(slotID)
    }

    private func refreshInterval(
        _ id: String, key: WritableKeyPath<WidgetSlotSettings, Int?>, defaultValue: Int, options: [Int]
    ) -> some View {
        Picker("Refresh interval", selection: Binding(
            get: { widgets.board.slot(id)?.settings[keyPath: key] ?? defaultValue },
            set: { value in widgets.updateSettings(id) { $0[keyPath: key] = value } })) {
            ForEach(options, id: \.self) { seconds in
                if seconds < 60 {
                    Text("\(seconds) seconds").tag(seconds)
                } else {
                    Text("\(seconds / 60) minutes").tag(seconds)
                }
            }
        }
    }

    private func metric(_ title: String, _ key: WritableKeyPath<WidgetSlotSettings, Bool?>) -> some View {
        let settings = widgets.board.slot(slotID)?.settings ?? .empty
        let enabled = [settings.showsCPU, settings.showsRAM, settings.showsDisk, settings.showsNetwork]
        return Toggle(title, isOn: Binding(
            get: { widgets.board.slot(slotID)?.settings[keyPath: key] ?? true },
            set: { value in widgets.updateSettings(slotID) { $0[keyPath: key] = value ? nil : false } }))
            .disabled(settings[keyPath: key] != false && enabled.filter { $0 }.count == 1)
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

private struct WidgetSettingsJSON: View {
    @Environment(WidgetCoordinator.self) private var widgets
    let slotID: String
    @State private var draft = ""
    @State private var original: WidgetSlotSettings?
    @State private var failed = false

    var body: some View {
        if let original {
            TextEditor(text: $draft)
                .font(.system(.caption, design: .monospaced))
                .frame(minHeight: 130)
                .autocorrectionDisabled()
            if failed {
                Text("Check the JSON or reopen it if the widget changed.")
                    .foregroundStyle(.secondary)
            }
            HStack {
                Button("Apply") { apply(original) }
                Button("Cancel") { self.original = nil }
            }
        } else {
            Button("Edit widget JSON…") {
                guard let settings = widgets.board.slot(slotID)?.settings,
                      let json = try? settings.editableJSON() else { return }
                draft = json
                original = settings
                failed = false
            }
        }
    }

    private func apply(_ original: WidgetSlotSettings) {
        guard let settings = try? original.replacingJSON(draft),
              widgets.updateSettings(slotID, expected: original, { $0 = settings }) else {
            failed = true
            return
        }
        self.original = nil
    }
}

private struct WeatherCitySuggestions: View {
    let slotID: String
    @Environment(WidgetCoordinator.self) private var widgets
    @State private var suggestions: [String] = []

    var body: some View {
        let query = widgets.board.slot(slotID)?.settings.weatherPlace ?? ""
        VStack(alignment: .leading) {
            ForEach(suggestions, id: \.self) { city in
                Button(city) {
                    widgets.updateSettings(slotID) { $0.weatherPlace = city }
                    suggestions = []
                }
                .buttonStyle(.plain)
            }
        }
        .task(id: query) {
            suggestions = []
            guard query.count >= 2 else { return }
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            let matches = await WeatherProbe.suggestions(query)
            guard !Task.isCancelled else { return }
            suggestions = matches.filter { $0 != query }
        }
    }
}

private struct WidgetTransferDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var data = Data()

    init(data: Data = Data()) { self.data = data }
    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

private struct WidgetProfilesEditor: View {
    @Environment(WidgetCoordinator.self) private var widgets
    @State private var name = ""
    @State private var confirmingRemoval = false

    var body: some View {
        let profiles = widgets.board.profiles ?? []
        Section {
            Toggle("Remember widget sizes", isOn: Binding(
                get: { widgets.board.savedExpandedIDs != nil },
                set: { enabled in
                    widgets.editLayout { $0.savedExpandedIDs = enabled ? [] : nil }
                }))
            Picker("Widget rows", selection: Binding(
                get: { widgets.board.rowCount },
                set: { rows in widgets.editLayout { $0.rows = rows } })) {
                Text(verbatim: "1").tag(1)
                Text(verbatim: "2").tag(2)
            }
            Picker("Widget profile", selection: Binding(
                get: { widgets.board.selectedProfile },
                set: { id in widgets.editLayout { $0.selectedProfile = id } })) {
                Text("All widgets").tag(UUID?.none)
                ForEach(profiles) { profile in Text(profile.name).tag(Optional(profile.id)) }
            }
            HStack {
                TextField("Profile name", text: $name)
                let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
                Button("Add") {
                    let profile = WidgetProfile(id: UUID(), name: title, appID: "", hidden: [])
                    widgets.editLayout {
                        $0.profiles = ($0.profiles ?? []) + [profile]
                        $0.selectedProfile = profile.id
                    }
                    name = ""
                }
                .disabled(title.isEmpty || profiles.contains { $0.name == title } || profiles.count >= 9)
            }
            if let profile = widgets.board.profile(for: nil) {
                TextField("App bundle ID", text: Binding(
                    get: { profile.appID },
                    set: { value in edit(profile.id) { $0.appID = value.trimmingCharacters(in: .whitespaces) } }))
                ForEach(widgets.board.slots) { slot in
                    Toggle(widgets.title(forSlot: slot.id), isOn: Binding(
                        get: { !profile.hidden.contains(slot.id) },
                        set: { visible in
                            edit(profile.id) {
                                if visible { $0.hidden.remove(slot.id) } else { $0.hidden.insert(slot.id) }
                            }
                        }))
                }
                Button("Remove", role: .destructive) { confirmingRemoval = true }
                    .confirmationDialog("Remove", isPresented: $confirmingRemoval) {
                        Button("Remove", role: .destructive) {
                            widgets.editLayout {
                                $0.profiles?.removeAll { $0.id == profile.id }
                                $0.selectedProfile = nil
                            }
                        }
                    }
            }
        } header: {
            Text("Widget profile")
        } footer: {
            Text("Use ⌃⌥1–9 in the launcher to switch profiles, or ⌃⌥0 for all widgets.")
        }
    }

    private func edit(_ id: UUID, _ change: (inout WidgetProfile) -> Void) {
        widgets.editLayout { board in
            guard let index = board.profiles?.firstIndex(where: { $0.id == id }) else { return }
            change(&board.profiles![index])
        }
    }
}
