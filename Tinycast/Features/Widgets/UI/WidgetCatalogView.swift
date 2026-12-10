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
                        Image(systemName: WidgetID.builtin(slot.id)?.symbol ?? "square.grid.2x2")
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
