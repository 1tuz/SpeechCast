import SwiftUI

struct WidgetCatalogView: View {
    @Environment(AppCore.self) private var core
    @Environment(WidgetCoordinator.self) private var widgets
    @State private var selected: String?

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            Toggle(isOn: enabled) {
                Text(String(localized: "Enable widgets"))
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: Theme.Spacing.sm) {
                    ForEach(WidgetKind.allCases) { kind in
                        Button {
                            widgets.add(kind.rawValue)
                        } label: {
                            WidgetFace(slot: .builtin(kind), isPreview: true)
                                .frame(width: 176, height: 112)
                                .allowsHitTesting(false)
                        }
                        .buttonStyle(.plain)
                        .disabled(widgets.board.slots.contains { $0.id == kind.rawValue })
                        .accessibilityLabel(kind.title)
                    }
                }
            }
            .frame(height: 112)
            List {
                ForEach(widgets.board.slots) { slot in
                    HStack {
                        Image(systemName: WidgetID.builtin(slot.source)?.symbol ?? "square.grid.2x2")
                            .frame(width: 20)
                        Text(title(slot.id)).lineLimit(1)
                        Spacer()
                        Picker("Size", selection: span(slot)) {
                            ForEach(WidgetSpan.allCases, id: \.self) { span in
                                Text(span == .compact ? "1×" : "2×").tag(span)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 110)
                        Button { widgets.duplicate(slot.id) } label: {
                            Image(systemName: "plus.square.on.square")
                        }
                        .buttonStyle(.plain)
                        .help("Duplicate")
                        Button { widgets.remove(slot.id) } label: {
                            Image(systemName: "minus.circle")
                        }
                        .buttonStyle(.plain)
                        .help("Remove")
                    }
                    .contentShape(Rectangle())
                    .onTapGesture { selected = slot.id }
                }
                .onMove { widgets.move(from: $0, to: $1) }
            }
            .frame(minHeight: 160)
            settings
            addMenu
        }
        .padding(Theme.Spacing.lg)
        .onAppear { widgets.reload() }
    }

    private var enabled: Binding<Bool> {
        Binding(
            get: { widgets.board.enabled },
            set: { widgets.setEnabled($0) })
    }

    private func span(_ slot: WidgetSlot) -> Binding<WidgetSpan> {
        Binding(
            get: { slot.span },
            set: { widgets.setSpan(slot.id, span: $0) })
    }

    @ViewBuilder
    private var settings: some View {
        if let id = selected ?? widgets.board.slots.first?.id {
            let source = widgets.board.slot(id)?.source ?? id
            TextField("Profile name", text: settingsText(id, get: { $0.profileName ?? "" }) { text, settings in
                settings.profileName = text.isEmpty ? nil : text
            })
            if source == WidgetKind.git.rawValue {
                TextField(
                    "Repositories, one path per line",
                    text: settingsText(id, get: { $0.gitPaths.joined(separator: "\n") }) { text, settings in
                        settings.gitPaths = text.split(separator: "\n").map(String.init)
                    },
                    axis: .vertical)
                    .lineLimit(2...4)
            } else if source == WidgetKind.cicd.rawValue {
                WidgetCISettings(slotID: id).id(id)
            } else if source == WidgetKind.ssh.rawValue {
                WidgetSSHSettings(slotID: id)
            } else if source == WidgetKind.docker.rawValue {
                TextField("Docker context", text: settingsText(id, get: { $0.dockerContext ?? "" }) { text, settings in
                    settings.dockerContext = text.isEmpty ? nil : text
                })
            } else if source == WidgetKind.kubernetes.rawValue {
                WidgetKubernetesSettings(slotID: id)
            } else if source == WidgetKind.endpoints.rawValue {
                TextField("Endpoint URL", text: settingsText(id, get: { $0.endpointURL ?? "" }) { text, settings in
                    settings.endpointURL = text.isEmpty ? nil : text
                })
            } else if source == WidgetKind.weather.rawValue {
                TextField(
                    "City",
                    text: settingsText(id, get: { $0.weatherPlace }) { text, settings in
                        settings.weatherPlace = text
                    })
            } else if source == WidgetKind.focus.rawValue {
                Toggle("Pomodoro", isOn: Binding(
                    get: { widgets.board.slot(id)?.settings.focusPomodoro ?? false },
                    set: { value in widgets.updateSettings(id) { $0.focusPomodoro = value } }))
                Stepper(
                    "\(widgets.board.slot(id)?.settings.clampedFocusMinutes ?? 25) minutes",
                    value: focusMinutes(id), in: 5...240, step: 5)
                if widgets.board.slot(id)?.settings.focusPomodoro ?? false {
                    Stepper(value: Binding(
                        get: { widgets.board.slot(id)?.settings.clampedBreakMinutes ?? 5 },
                        set: { value in widgets.updateSettings(id) { $0.focusBreakMinutes = value } }), in: 1...60) {
                        HStack {
                            Text("Break")
                            Text("\(widgets.board.slot(id)?.settings.clampedBreakMinutes ?? 5)")
                            Text("min")
                        }
                    }
                }
            }
        }
    }

    private var addMenu: some View {
        Menu("Add Widget") {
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

    private func title(_ id: String) -> String {
        let source = widgets.board.slot(id)?.source ?? id
        if let name = widgets.board.slot(id)?.settings.profileName, !name.isEmpty { return name }
        if let kind = WidgetID.builtin(source) { return kind.title }
        if let widget = WidgetID.extensionWidget(source) { return widget.widget }
        return WidgetID.jsonName(source) ?? WidgetID.scriptName(source) ?? source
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
