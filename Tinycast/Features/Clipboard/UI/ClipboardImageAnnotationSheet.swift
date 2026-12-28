import ImageIO
import SwiftUI

struct ClipboardImageAnnotationSheet: View {
    @Environment(\.dismiss) private var dismiss
    let imageURL: URL
    let onSave: (Data) async -> Bool

    @State private var image: CGImage?
    @State private var marks: [AnnotationMark] = []
    @State private var previous: [[AnnotationMark]] = []
    @State private var next: [[AnnotationMark]] = []
    @State private var selected: UUID?
    @State private var tool: AnnotationTool = .pen
    @State private var color = Color.red
    @State private var width: CGFloat = 0.008
    @State private var text = ""
    @FocusState private var enteringText: Bool
    @State private var isSaving = false
    @State private var loadFailed = false
    @State private var saveFailed = false

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Text("Annotate Image").font(.headline)
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button {
                    saveCopy()
                } label: {
                    Label(isSaving ? "Saving…" : "Save Copy", systemImage: "square.and.arrow.down")
                }
                .keyboardShortcut(.defaultAction)
                .disabled(image == nil || marks.isEmpty || enteringText)
            }
            toolbar
            if tool == .text {
                TextField("Type text", text: $text)
                    .focused($enteringText)
                    .onSubmit { enteringText = false }
                    .onAppear { enteringText = true }
            }
            ZStack {
                Color.black.opacity(0.08)
                if let image {
                    AnnotationCanvas(
                        image: image, marks: $marks, selected: $selected, tool: tool,
                        color: NSColor(color).cgColor, width: width, text: text,
                        beforeEdit: remember)
                } else if loadFailed {
                    Text("Could not load this image.").foregroundStyle(.secondary)
                } else {
                    ProgressView()
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
            HStack {
                if saveFailed {
                    Text("Could not save the annotated image.").foregroundStyle(.red)
                } else {
                    Text(hint).foregroundStyle(.secondary)
                }
                Spacer()
            }.font(.callout)
        }
        .padding(16)
        .frame(minWidth: 660, idealWidth: 860, minHeight: 440, idealHeight: 600)
        .disabled(isSaving)
        .interactiveDismissDisabled(isSaving)
        .background(AnnotationFocus())
        .task(id: imageURL) {
            let loaded = await Self.loadImage(at: imageURL)
            guard !Task.isCancelled else { return }
            image = loaded
            loadFailed = loaded == nil
        }
    }

    private var hint: LocalizedStringKey {
        switch tool {
        case .text: "Enter text, then click the image."
        case .select: "Drag handles to resize."
        case .ellipse, .rectangle: "Hold Shift for a circle or square."
        default: "Draw on the image. Save Copy adds a separate history entry."
        }
    }

    private var toolbar: some View {
        HStack(spacing: 10) {
            Picker("Annotate Image", selection: $tool) {
                ForEach(AnnotationTool.allCases, id: \.self) { item in
                    Label(item.title, systemImage: item.symbol).labelStyle(.iconOnly)
                        .help(Text(item.title)).tag(item)
                }
            }
            .labelsHidden().pickerStyle(.segmented).fixedSize()
            .onChange(of: tool) { _, value in
                enteringText = false
                if value != .select { selected = nil }
            }
            ColorPicker("Color", selection: $color, supportsOpacity: false)
                .labelsHidden().fixedSize().help("Color")
                .onChange(of: color) {
                    if tool == .select, let index = marks.firstIndex(where: { $0.id == selected }) {
                        remember()
                        marks[index].color = NSColor(color).cgColor
                    }
                }
            Slider(value: $width, in: 0.002...0.025) {
                Text("Line width")
            } onEditingChanged: { editing in
                if editing && tool == .select && selected != nil { remember() }
            }
            .labelsHidden().frame(minWidth: 70, maxWidth: 140).help("Line width")
            .onChange(of: width) {
                if tool == .select, let index = marks.firstIndex(where: { $0.id == selected }) {
                    marks[index].width = width
                }
            }
            Spacer()
            Group {
                Button("Undo", systemImage: "arrow.uturn.backward") {
                    guard let prior = previous.popLast() else { return }
                    next.append(marks)
                    marks = prior
                    selected = nil
                }.keyboardShortcut("z").disabled(previous.isEmpty || enteringText).help("Undo")
                Button("Redo", systemImage: "arrow.uturn.forward") {
                    guard let future = next.popLast() else { return }
                    previous.append(marks)
                    marks = future
                    selected = nil
                }.keyboardShortcut("z", modifiers: [.command, .shift]).disabled(next.isEmpty || enteringText)
                    .help("Redo")
                Button("Delete", systemImage: "trash") {
                    remember()
                    marks.removeAll { $0.id == selected }
                    selected = nil
                }.keyboardShortcut(.delete, modifiers: []).disabled(selected == nil || enteringText).help(
                    "Delete")
            }.labelStyle(.iconOnly)
        }
    }

    private func remember() {
        enteringText = false
        if previous.count == 64 { previous.removeFirst() }
        previous.append(marks)
        next.removeAll()
    }

    private func saveCopy() {
        guard let image, !marks.isEmpty, !isSaving else { return }
        isSaving = true
        saveFailed = false
        let snapshot = marks
        Task {
            defer { isSaving = false }
            guard let data = await Self.encode(image, marks: snapshot), await onSave(data) else {
                saveFailed = true
                return
            }
            dismiss()
        }
    }

    @concurrent private static func encode(_ image: CGImage, marks: [AnnotationMark]) async -> Data? {
        AnnotationDrawing.png(image, marks: marks)
    }

    @concurrent private static func loadImage(at url: URL) async -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(
            source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
    }
}

private extension AnnotationTool {
    var title: LocalizedStringKey {
        switch self {
        case .select: "Select"
        case .pen: "Pen"
        case .arrow: "Arrow"
        case .ellipse: "Ellipse"
        case .rectangle: "Rectangle"
        case .text: "Text"
        }
    }

    var symbol: String {
        switch self {
        case .select: "cursorarrow"
        case .pen: "pencil.tip"
        case .arrow: "arrow.up.right"
        case .ellipse: "oval"
        case .rectangle: "rectangle"
        case .text: "textformat"
        }
    }
}

private struct AnnotationFocus: NSViewRepresentable {
    final class Anchor: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            // A sheet on the nonactivating palette can appear without taking keyboard focus.
            guard let window else { return }
            if window.isVisible {
                window.makeKey()
                return
            }
            NotificationCenter.default.addObserver(
                self, selector: #selector(visible), name: NSWindow.didChangeOcclusionStateNotification,
                object: window)
        }

        @objc private func visible() {
            guard let window, window.occlusionState.contains(.visible) else { return }
            NotificationCenter.default.removeObserver(self, name: NSWindow.didChangeOcclusionStateNotification, object: window)
            window.makeKey()
        }
    }

    func makeNSView(context: Context) -> Anchor { Anchor() }
    func updateNSView(_ view: Anchor, context: Context) {}
}
