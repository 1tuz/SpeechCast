import SwiftUI

struct WidgetSettingsView: View {
    @Environment(AppCore.self) private var core
    @Environment(AppSettings.self) private var settings
    @Environment(WidgetCoordinator.self) private var widgets
    @State private var selected: String?
    @State private var jsonName = "my-widget"
    @State private var jsonBody = Self.sampleJSON
    @State private var jsonError: String?

    var body: some View {
        Form {
            Section {
                Toggle(isOn: enabled) {
                    SettingsRowTitle(.widgetsCarousel, "Enable widgets")
                    Text(
                        "A horizontal card strip under the launcher search field when the field is empty."
                    )
                }
                if settings.compactMode {
                    Text(
                        "With widgets on, the launcher opens expanded so the strip fits. Compact shortcuts return when widgets are off."
                    )
                    .font(.callout)
                    .foregroundStyle(.secondary)
                }
                if widgets.board.enabled, let slot = previewSlot {
                    WidgetFace(slot: slot)
                        .frame(height: 84)
                }
            } header: {
                SettingsSectionHeader(.widgetsCarousel)
            } footer: {
                if widgets.board.enabled {
                    Text("Open the launcher (global shortcut), leave search empty, and scroll the strip horizontally.")
                } else {
                    Text("Turn on Enable widgets to show the strip in the launcher.")
                }
            }

            Section {
                ForEach(widgets.board.slots) { slot in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(label(slot.id))
                            Text(slot.id).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Picker("Size", selection: span(slot)) {
                            ForEach(WidgetSpan.allCases, id: \.self) { size in
                                Text(size.title).tag(size)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 110)
                        Button("Remove") { widgets.remove(slot.id) }
                    }
                    .contentShape(Rectangle())
                    .onTapGesture { selected = slot.id }
                }
                .onMove { widgets.move(from: $0, to: $1) }
                slotSettings
                addMenu
            } header: {
                SettingsSectionHeader(.widgetsBoard)
            } footer: {
                Text("Drag rows to reorder. Typing in search hides the strip until you clear the field.")
            }

            Section {
                TextField("File name", text: $jsonName)
                TextEditor(text: $jsonBody)
                    .font(.system(.caption, design: .monospaced))
                    .frame(minHeight: 140)
                if let jsonError {
                    Text(jsonError).font(.caption).foregroundStyle(.red)
                }
                HStack {
                    Button("Save JSON widget") { saveJSON() }
                    Button("Reset sample") { jsonBody = Self.sampleJSON; jsonError = nil }
                }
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

    private func saveJSON() {
        jsonError = widgets.saveCustomWidget(name: jsonName, contents: jsonBody, script: false)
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

    private static let sampleJSON = """
        {
          "schemaVersion": 1,
          "template": "status",
          "title": "Status",
          "subtitle": "Edit this file, then save."
        }
        """
}