import SwiftUI

final class PreviewWindow: NSPanel {
    let state = PreviewState()
    let remember: Bool
    override var canBecomeKey: Bool { true }

    init(files: [URL], index: Int, settings: AppSettings) {
        remember = settings.previewRemember
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 1000, height: 720),
            styleMask: [.titled, .closable, .resizable, .fullSizeContentView, .nonactivatingPanel],
            backing: .buffered, defer: false)
        state.files = files
        state.index = index
        state.wrap = settings.previewWrap
        state.lineNumbers = settings.previewLineNumbers
        state.fontSize = Double(settings.previewFontSize)
        state.fontName = settings.previewFontName
        state.status = settings.previewStatusBar
        state.theme = settings.previewTheme
        if state.theme != "auto" {
            appearance = NSAppearance(named: state.theme == "dark" ? .darkAqua : .aqua)
        }
        isReleasedWhenClosed = false
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        level = .dialog
        collectionBehavior.insert(.fullScreenAuxiliary)
        minSize = NSSize(width: 640, height: 380)
        center()
        if remember {
            _ = setFrameUsingName("SpeechCastPreview")
            let stored = UserDefaults.standard.double(forKey: "previewZoom")
            if (0.25...4).contains(stored) { state.zoom = stored }
        }
        let host = NSHostingView(rootView: PreviewSurface(state: state))
        host.sizingOptions = []
        contentView = host
    }

    override func close() {
        if remember {
            saveFrame(usingName: "SpeechCastPreview")
            UserDefaults.standard.set(state.zoom, forKey: "previewZoom")
        }
        super.close()
        contentView = nil
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
        let key = ASCIIKeyboardLayout.character(for: event)?.lowercased()
        if flags == [.command, .shift], key == "c" { state.copy(state.url.path); return true }
        if flags == [.command, .shift], event.keyCode == 24 {
            state.zoom = min(4, state.zoom + 0.1); return true
        }
        guard flags == .command else { return super.performKeyEquivalent(with: event) }
        switch event.keyCode {
        case 36: state.open()
        case 24, 69: state.zoom = min(4, state.zoom + 0.1)
        case 27, 78: state.zoom = max(0.25, state.zoom - 0.1)
        case 29: state.zoom = 1
        default:
            switch key {
            case "y", "w": state.dismiss?()
            case "f": state.jump = false; state.search = true
            case "l": state.search = false; state.query = ""; state.jump = true
            case "c"
            where (firstResponder as? NSTextView)?.isFieldEditor != true && !state.selectedText.isEmpty:
                state.copy(state.selectedText)
            default: return super.performKeyEquivalent(with: event)
            }
        }
        return true
    }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown,
            event.modifierFlags.isDisjoint(with: [.command, .option, .control, .shift])
        {
            if event.keyCode == 53 {
                if state.search || state.jump {
                    state.search = false; state.jump = false; state.query = ""
                } else {
                    state.dismiss?()
                }
                return
            }
            if (firstResponder as? NSTextView)?.isEditable != true {
                switch event.keyCode {
                case 49: state.dismiss?(); return
                case 123: state.move(-1); return
                case 124: state.move(1); return
                default: break
                }
            }
        }
        super.sendEvent(event)
    }
}

private struct PreviewSurface: View {
    @Bindable var state: PreviewState
    @State private var number = ""
    @State private var fileSize = ""
    @FocusState private var focused: Bool
    private var url: URL { state.url }

    var body: some View {
        VStack(spacing: 0) {
            header
            if state.search || state.jump {
                HStack {
                    if state.jump {
                        TextField("Go to line", text: $number).focused($focused)
                            .onSubmit {
                                state.line = min(1000000, max(1, Int(number) ?? 1))
                                state.jump = false
                            }
                    } else {
                        TextField("Search", text: $state.query).focused($focused)
                    }
                    Button("Done") {
                        state.search = false; state.jump = false; state.query = ""
                    }
                }.padding(10).onAppear { focused = true }.onChange(of: state.jump) { focused = true }
            }
            Divider()
            Group {
                switch PreviewFormat.resolve(url) {
                case .media: PreviewMedia(url: url, state: state)
                case .table: PreviewTable(url: url, state: state)
                default: PreviewText(url: url, state: state)
                }
            }.id(url).frame(maxWidth: .infinity, maxHeight: .infinity).clipped()
            if state.status {
                Divider()
                HStack(spacing: 12) {
                    Text(verbatim: url.pathExtension.uppercased())
                    Text(verbatim: [state.info, fileSize].filter { !$0.isEmpty }.joined(separator: " · "))
                        .foregroundStyle(.secondary).lineLimit(1)
                    Spacer()
                    Button {
                        state.zoom = max(0.25, state.zoom - 0.1)
                    } label: {
                        Image(systemName: "minus")
                    }
                    Button {
                        state.zoom = 1
                    } label: {
                        Text(state.zoom, format: .percent.precision(.fractionLength(0)))
                    }
                    Button {
                        state.zoom = min(4, state.zoom + 0.1)
                    } label: {
                        Image(systemName: "plus")
                    }
                    if state.files.count > 1 {
                        Divider().frame(height: 14)
                        Button {
                            state.move(-1)
                        } label: {
                            Image(systemName: "chevron.left")
                        }.disabled(state.index == 0)
                        Text(verbatim: "\(state.index + 1) / \(state.files.count)")
                        Button {
                            state.move(1)
                        } label: {
                            Image(systemName: "chevron.right")
                        }.disabled(state.index + 1 == state.files.count)
                    }
                }.buttonStyle(.borderless).font(.callout).monospacedDigit().padding(.horizontal, 16).frame(
                    height: 36)
            }
        }.background(Color(nsColor: .textBackgroundColor)).ignoresSafeArea()
            .task(id: url) {
                fileSize = ""
                let source = url
                guard !source.hasDirectoryPath, let bytes = await Self.size(source), !Task.isCancelled,
                    source == url
                else { return }
                if PreviewFormat.resolve(source) != .text || bytes > 65_536 {
                    fileSize = ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
                }
            }
    }

    @concurrent private static func size(_ url: URL) async -> Int? {
        try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize
    }

    private var header: some View {
        HStack(spacing: 14) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().frame(
                width: 30, height: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: url.lastPathComponent).font(.headline)
                Text(verbatim: url.deletingLastPathComponent().path).foregroundStyle(.secondary).font(
                    .caption)
            }.lineLimit(1).truncationMode(.middle)
            Spacer()
            Button {
                state.search.toggle(); state.jump = false; state.query = ""
            } label: {
                Image(systemName: "magnifyingglass")
            }.help("Search")
            Menu {
                Button("Copy") { state.copy(state.selectedText) }.disabled(state.selectedText.isEmpty)
                Button("Copy Path") { state.copy(url.path) }
                Button("Quick Look") { state.system?(url) }
                Toggle("Show line numbers", isOn: $state.lineNumbers)
                Toggle("Wrap lines", isOn: $state.wrap)
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            if let ai = state.ai {
                Menu {
                    ForEach(
                        [
                            String(localized: "Explain selection"), String(localized: "Find bugs"),
                            String(localized: "Translate"), String(localized: "Summarize"),
                            String(localized: "Analyze log")
                        ], id: \.self
                    ) { prompt in
                        Button(prompt) { ai(prompt + "\n\n" + state.selectedText) }
                    }
                    Button("Send to Chat") { ai(state.selectedText) }
                } label: {
                    Image(systemName: "sparkles")
                }.disabled(state.selectedText.isEmpty)
            }
            ShareLink(item: url) { Image(systemName: "square.and.arrow.up") }
            Button("Open") { state.open() }.buttonStyle(.bordered)
        }.buttonStyle(.borderless).menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize(
            horizontal: false, vertical: true
        )
        .padding(.leading, 84).padding(.trailing, 14).frame(height: 56).background(.bar)
    }
}
