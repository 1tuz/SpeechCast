import SwiftUI
import UniformTypeIdentifiers

struct WidgetSettingsView: View {
    @Environment(AppCore.self) private var core
    @Environment(WidgetCoordinator.self) private var widgets
    @State private var selected: String?
    @State private var showEditor = false
    @State private var dragging: String?

    var body: some View {
        Form {
            Section {
                Toggle(isOn: enabled) {
                    SettingsRowTitle(.widgetsCarousel, "Enable widgets")
                    Text(
                        "A horizontal card strip under the launcher search field when the field is empty."
                    )
                }
                Picker("Scroll direction", selection: Binding(
                    get: { widgets.board.scrollDirection ?? .horizontal },
                    set: { widgets.setScrollDirection($0) })) {
                    Text("Horizontal").tag(WidgetScrollDirection.horizontal)
                    Text("Vertical").tag(WidgetScrollDirection.vertical)
                }
                if widgets.board.enabled, let slot = previewSlot {
                    WidgetFace(slot: slot, isPreview: true)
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
                    HStack {
                        Image(systemName: WidgetID.builtin(slot.id)?.symbol ?? "square.grid.2x2")
                            .frame(width: 20)
                        Text(label(slot.id)).lineLimit(1)
                        Spacer()
                        Picker("Size", selection: span(slot)) {
                            ForEach(WidgetSpan.allCases, id: \.self) { size in
                                Text(size == .compact ? "1×" : "2×").tag(size)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 110)
                        Button { widgets.remove(slot.id) } label: {
                            Image(systemName: "minus.circle")
                        }
                        .buttonStyle(.plain)
                        .help("Remove")
                    }
                    .contentShape(Rectangle())
                    .onTapGesture { selected = slot.id }
                    .onDrag {
                        dragging = slot.id
                        return NSItemProvider(object: slot.id as NSString)
                    }
                    .onDrop(of: [.text], delegate: WidgetReorderDelegate(
                        target: slot.id, dragging: $dragging, widgets: widgets))
                }
                slotSettings
                addMenu
            } header: {
                SettingsSectionHeader(.widgetsBoard)
            } footer: {
                Text("Drag rows to reorder. Typing in search hides the strip until you clear the field.")
            }

            Section {
                Button("Save JSON widget") { showEditor = true }
                ForEach(widgets.customWidgetFileNames(), id: \.self) { name in
                    HStack {
                        Text(name)
                        Spacer()
                        Button("Add") { widgets.add("json:\(name)") }
                            .disabled(widgets.board.slots.contains { $0.id == "json:\(name)" })
                        Button("Delete", role: .destructive) { widgets.deleteCustomWidget(name: name, script: false) }
                    }
                }
            } header: {
                SettingsSectionHeader(.widgetsCustom)
            } footer: {
                Text(widgets.widgetsFolder.path)
            }
        }
        .formStyle(.grouped)
        .settingsScrollTarget(.widgets)
        .onAppear { widgets.reload() }
        .sheet(isPresented: $showEditor) { WidgetJSONEditor() }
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

    @ViewBuilder
    private var slotSettings: some View {
        if let id = selected ?? widgets.board.slots.first?.id {
            if id == WidgetKind.git.rawValue {
                TextField(
                    "Repositories, one path per line",
                    text: settingsText(id, get: { $0.gitPaths.joined(separator: "\n") }) { text, settings in
                        settings.gitPaths = text.split(separator: "\n").map(String.init)
                    },
                    axis: .vertical)
                    .lineLimit(2...4)
            } else if id == WidgetKind.weather.rawValue {
                TextField(
                    "City",
                    text: settingsText(id, get: { $0.weatherPlace }) { text, settings in
                        settings.weatherPlace = text
                    })
            } else if id == WidgetKind.focus.rawValue {
                Stepper(
                    "\(widgets.board.slot(id)?.settings.clampedFocusMinutes ?? 25) minutes",
                    value: focusMinutes(id), in: 5...240, step: 5)
            }
        }
    }

    private var addMenu: some View {
        Menu("Add built-in widget") {
            ForEach(WidgetKind.allCases) { kind in
                Button(kind.title) { widgets.add(kind.rawValue) }
                    .disabled(widgets.board.slots.contains { $0.id == kind.rawValue })
            }
            if !extensionRows.isEmpty {
                Divider()
                ForEach(extensionRows, id: \.id) { row in
                    Button("\(row.title) — unsupported") { widgets.add(row.id) }
                        .disabled(widgets.board.slots.contains { $0.id == row.id })
                }
            }
        }
    }

    private var extensionRows: [(id: String, title: String)] {
        core.extensions.installed.flatMap { installed in
            installed.manifest.widgets.map { widget in
                (id: "ext:\(installed.manifest.name)/\(widget.name)", title: widget.title)
            }
        }
    }

    private func label(_ id: String) -> String {
        if let kind = WidgetID.builtin(id) { return kind.title }
        if let widget = WidgetID.extensionWidget(id) { return widget.widget }
        return WidgetID.jsonName(id) ?? WidgetID.scriptName(id) ?? id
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

private struct WidgetJSONEditor: View {
    @Environment(WidgetCoordinator.self) private var widgets
    @Environment(\.dismiss) private var dismiss
    @State private var name = "my-widget"
    @State private var bodyText = Self.sampleJSON
    @State private var error: String?
    @State private var importing = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            TextField("File name", text: $name)
            TextEditor(text: $bodyText)
                .font(.system(.caption, design: .monospaced))
                .frame(minHeight: 180)
            if let document = try? JSONDecoder().decode(JSONWidgetDocument.self, from: Data(bodyText.utf8)) {
                Text("Preview").font(.caption).foregroundStyle(.secondary)
                WidgetCardChrome(title: document.title, symbol: document.symbol ?? "square.dashed") {
                    JSONWidgetContent(document: document).allowsHitTesting(false)
                }
                .frame(height: 112)
            }
            if let error { Text(error).font(.caption).foregroundStyle(.red) }
            HStack {
                Button("Import…") { importing = true }
                Button("Reset sample") { bodyText = Self.sampleJSON; error = nil }
                Spacer()
                Button("Cancel") { dismiss() }
                Button("Save JSON widget") {
                    error = widgets.saveCustomWidget(name: name, contents: bodyText, script: false)
                    if error == nil { dismiss() }
                }
            }
        }
        .padding(20)
        .frame(width: 480)
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
            do {
                let url = try result.get()
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                bodyText = try String(contentsOf: url, encoding: .utf8)
                name = url.deletingPathExtension().lastPathComponent
                error = nil
            } catch {
                self.error = error.localizedDescription
            }
        }
    }

    private static let sampleJSON = """
        {
          "schemaVersion": 1,
          "template": "status",
          "title": "Status",
          "subtitle": "Edit this file, then save."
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
