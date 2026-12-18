import SwiftUI

struct WidgetCatalogView: View {
    @Environment(AppCore.self) private var core
    @Environment(WidgetCoordinator.self) private var widgets
    /// The catalog closes before a confirmation, so the dialog is never hidden behind it.
    let onDismiss: (() -> Void)?
    @State private var selected: String?

    init(onDismiss: (() -> Void)? = nil, initialSelection: String? = nil) {
        self.onDismiss = onDismiss
        _selected = State(initialValue: initialSelection)
    }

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
                            selected = kind.rawValue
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
            List(selection: $selected) {
                ForEach(widgets.board.slots) { slot in
                    cardRow(slot)
                        .tag(slot.id)
                }
                .onMove { widgets.move(from: $0, to: $1) }
            }
            .frame(minHeight: 88, maxHeight: 120)
            if let id = selected ?? widgets.board.slots.first?.id {
                ScrollView {
                    VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                        WidgetSlotEditor(slotID: id)
                    }
                    .padding(.horizontal, Theme.Spacing.sm)
                }
                .id(id)
            }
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

    private func cardRow(_ slot: WidgetSlot) -> some View {
        HStack {
            Image(systemName: WidgetID.builtin(slot.source)?.symbol ?? "square.grid.2x2")
                .frame(width: 20)
            Text(widgets.title(forSlot: slot.id)).lineLimit(1)
            Spacer()
            Picker("Size", selection: span(slot)) {
                ForEach(WidgetSpan.allCases, id: \.self) { span in
                    Text(span == .compact ? "1×" : "2×").tag(span)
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
    }

    /// A configured card's dialog would sit under the open popover, so the popover closes first.
    private func requestRemoval(_ id: String) {
        if selected == id { selected = nil }
        if widgets.board.slot(id)?.hasUserSettings == true { onDismiss?() }
        widgets.removeAskingFirst(id, core: core)
    }

    private var addMenu: some View {
        Menu("Add Widget") {
            ForEach(WidgetKind.allCases) { kind in
                Button(kind.title) {
                    widgets.add(kind.rawValue)
                    selected = kind.rawValue
                }
                .disabled(widgets.board.slots.contains { $0.id == kind.rawValue })
            }
            let files = widgets.customWidgetFiles()
            if !files.isEmpty {
                Divider()
                ForEach(files) { file in
                    Button(file.name) {
                        widgets.add(file.slotID)
                        selected = file.slotID
                    }
                    .disabled(widgets.board.slots.contains { $0.id == file.slotID })
                }
            }
        }
    }
}
