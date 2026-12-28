import AppKit
import SwiftUI

struct PreviewText: View {
    let url: URL
    @Bindable var state: PreviewState
    @State private var content = ""
    @State private var truncated = false
    @State private var error: String?
    @State private var rendered = false
    @State private var tree = false
    @State private var live = false
    @State private var filter = ""
    @State private var formatted = false
    @State private var folded = false
    @State private var searchStep = 0

    private var ext: String { url.pathExtension.lowercased() }
    private var markdown: Bool { ["md", "markdown"].contains(ext) }
    private var json: Bool { ext == "json" }
    private var log: Bool { ext == "log" }
    private var xml: Bool { ["xml", "svg", "xhtml"].contains(ext) }
    private var yaml: Bool { ["yaml", "yml"].contains(ext) }

    private var allowsStructuredView: Bool {
        content.utf8.count <= 8_192 && content.filter { "<{[".contains($0) }.count <= 256
            && content.components(separatedBy: "\n").count <= 1_000
            && !content.localizedCaseInsensitiveContains("<!DOCTYPE")
            && !content.localizedCaseInsensitiveContains("<!ENTITY")
    }

    private var displayed: String {
        var result = content
        if allowsStructuredView, formatted, json, let data = content.data(using: .utf8),
            let object = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]),
            let data = try? JSONSerialization.data(
                withJSONObject: object, options: [.prettyPrinted, .sortedKeys, .fragmentsAllowed]),
            let pretty = String(data: data, encoding: .utf8)
        {
            result = pretty
        }
        if allowsStructuredView && formatted && xml, let data = content.data(using: .utf8),
            let document = try? XMLDocument(data: data, options: [.nodeLoadExternalEntitiesNever]),
            let pretty = String(data: document.xmlData(options: [.nodePrettyPrint]), encoding: .utf8)
        {
            result = pretty
        }
        if log && !filter.isEmpty {
            result = result.components(separatedBy: "\n")
                .filter { $0.localizedCaseInsensitiveContains(filter) }.joined(separator: "\n")
        }
        if folded { result = PreviewFold.collapse(result) }
        return result
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                if markdown && allowsStructuredView {
                    Toggle("Rendered", isOn: $rendered).toggleStyle(.button)
                }
                if allowsStructuredView && (json || xml) {
                    Toggle("Format", isOn: $formatted).toggleStyle(.button)
                }
                if allowsStructuredView && (json || xml || yaml) {
                    Toggle("Tree", isOn: $tree).toggleStyle(.button)
                }
                Toggle("Fold blocks", isOn: $folded).toggleStyle(.button)
                if !state.query.isEmpty { Button("Next match") { searchStep += 1 } }
                if log {
                    TextField("Filter log", text: $filter)
                    Toggle("Live", isOn: $live).toggleStyle(.button)
                }
            }
            .padding(.horizontal, 16).padding(.top, 8)
            if let error {
                Text(error).foregroundStyle(.secondary).textSelection(.enabled)
            } else if markdown && rendered && allowsStructuredView {
                ScrollView {
                    Text((try? AttributedString(markdown: content)) ?? AttributedString(content))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                }
            } else if tree && json && allowsStructuredView {
                PreviewJSONTree(text: content)
            } else if tree && xml && allowsStructuredView {
                PreviewXMLTree(text: content)
            } else if tree && yaml && allowsStructuredView {
                PreviewYAMLOutline(text: content)
            } else {
                PreviewTextSurface(
                    text: displayed, language: ext, state: state, searchStep: searchStep, follow: live && log)
            }
        }
        .task(id: "\(url.absoluteString)\(live)") {
            await load()
            while live && !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { return }
                await load()
            }
        }
        .onChange(of: displayed, initial: true) { _, _ in updateInfo() }
        .onChange(of: truncated) { _, _ in updateInfo() }
    }

    private func updateInfo() {
        let value = displayed
        let lines = value.reduce(1) { $1 == "\n" ? $0 + 1 : $0 }
        state.info =
            truncated
            ? String(localized: "\(lines) lines · \(value.utf8.count) bytes · UTF-8 · truncated")
            : String(localized: "\(lines) lines · \(value.utf8.count) bytes · UTF-8")
    }

    private func load() async {
        let source = url
        let tail = log && live
        let result = await Task.detached(priority: .userInitiated) { () -> Result<(String, Bool), Error> in
            Result {
                guard try source.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
                    throw CocoaError(.fileReadUnsupportedScheme)
                }
                let file = try FileHandle(forReadingFrom: source)
                defer { try? file.close() }
                let limit = 65_536
                let size = try file.seekToEnd()
                let truncated = size > limit
                if tail && truncated {
                    try file.seek(toOffset: size - UInt64(limit))
                } else {
                    try file.seek(toOffset: 0)
                }
                var data = try file.read(upToCount: limit) ?? Data()
                if tail && truncated {
                    if let newline = data.firstIndex(of: 10) {
                        data.removeSubrange(...newline)
                    } else {
                        for _ in 0..<3 {
                            guard let first = data.first, first & 0xC0 == 0x80 else { break }
                            data.removeFirst()
                        }
                    }
                }
                if truncated {
                    for _ in 0..<4 {
                        if let value = String(data: data, encoding: .utf8) { return (value, true) }
                        guard !data.isEmpty else { break }
                        data.removeLast()
                    }
                }
                guard let value = String(data: data, encoding: .utf8) else {
                    throw CocoaError(.fileReadInapplicableStringEncoding)
                }
                return (value, false)
            }
        }.value
        guard !Task.isCancelled, source == url else { return }
        switch result {
        case .success(let value): content = value.0; truncated = value.1; error = nil
        case .failure(let failure): error = failure.localizedDescription
        }
    }
}

private struct PreviewTextSurface: NSViewRepresentable {
    let text: String
    let language: String
    let state: PreviewState
    let searchStep: Int
    let follow: Bool

    @MainActor final class Coordinator: NSObject, NSTextViewDelegate {
        var state: PreviewState
        var signature = ""
        var line = 0
        var searchStep = 0
        var query = ""
        init(state: PreviewState) { self.state = state }
        func textViewDidChangeSelection(_ notification: Notification) {
            guard let view = notification.object as? NSTextView else { return }
            let range = view.selectedRange()
            state.selectedText = (view.string as NSString).substring(with: range)
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(state: state) }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSTextView.scrollableTextView()
        guard let view = scroll.documentView as? NSTextView else { return scroll }
        view.isEditable = false
        view.isSelectable = true
        view.drawsBackground = false
        scroll.drawsBackground = false
        scroll.verticalRulerView = PreviewLineRuler(scrollView: scroll, orientation: .verticalRuler)
        scroll.hasVerticalRuler = true
        view.delegate = context.coordinator
        view.textContainerInset = NSSize(width: 16, height: 16)
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let view = scroll.documentView as? NSTextView, let container = view.textContainer else {
            return
        }
        let size = max(6, min(72, state.fontSize * state.zoom))
        let font =
            NSFont(name: state.fontName, size: size) ?? .monospacedSystemFont(ofSize: size, weight: .regular)
        let signature =
            "\(text)\u{0}\(language)\u{0}\(size)\u{0}\(state.fontName)\u{0}\(state.query)\u{0}\(state.theme)"
        if context.coordinator.signature != signature {
            context.coordinator.signature = signature
            let body = NSMutableAttributedString(
                string: text, attributes: [.font: font, .foregroundColor: NSColor.textColor])
            for token in SyntaxHighlighter.tokens(in: text, language: language) {
                body.addAttribute(.foregroundColor, value: color(token.kind), range: token.range)
            }
            if !state.query.isEmpty {
                let source = text as NSString
                var position = 0
                var matches = 0
                while position < source.length && matches < 500 {
                    let range = source.range(
                        of: state.query, options: [.caseInsensitive],
                        range: NSRange(location: position, length: source.length - position))
                    if range.location == NSNotFound { break }
                    body.addAttribute(
                        .backgroundColor, value: NSColor.selectedTextBackgroundColor, range: range)
                    position = NSMaxRange(range)
                    matches += 1
                }
            }
            let selected = view.selectedRange()
            view.textStorage?.setAttributedString(body)
            if NSMaxRange(selected) <= body.length { view.setSelectedRange(selected) }
            if follow { view.scrollToEndOfDocument(nil) }
        }
        view.appearance =
            state.theme == "dark"
            ? NSAppearance(named: .darkAqua) : state.theme == "light" ? NSAppearance(named: .aqua) : nil
        view.isHorizontallyResizable = !state.wrap
        container.widthTracksTextView = state.wrap
        container.containerSize = NSSize(
            width: state.wrap ? scroll.contentSize.width : CGFloat.greatestFiniteMagnitude,
            height: CGFloat.greatestFiniteMagnitude)
        scroll.hasHorizontalScroller = !state.wrap
        scroll.rulersVisible = state.lineNumbers
        scroll.verticalRulerView?.needsDisplay = true
        if !state.query.isEmpty
            && (context.coordinator.searchStep != searchStep || context.coordinator.query != state.query)
        {
            let source = text as NSString
            let start = context.coordinator.query == state.query ? NSMaxRange(view.selectedRange()) : 0
            var match = source.range(
                of: state.query, options: [.caseInsensitive],
                range: NSRange(
                    location: min(start, source.length), length: source.length - min(start, source.length)))
            if match.location == NSNotFound {
                match = source.range(of: state.query, options: [.caseInsensitive])
            }
            if match.location != NSNotFound { view.setSelectedRange(match); view.scrollRangeToVisible(match) }
            context.coordinator.searchStep = searchStep
            context.coordinator.query = state.query
        }
        if context.coordinator.line != state.line, state.line > 0 {
            context.coordinator.line = state.line
            let source = text as NSString
            var offset = 0
            var remaining = state.line - 1
            while remaining > 0 && offset < source.length {
                let range = source.lineRange(for: NSRange(location: offset, length: 0))
                offset = NSMaxRange(range)
                remaining -= 1
            }
            view.scrollRangeToVisible(NSRange(location: min(offset, source.length), length: 0))
        }
    }

    private func color(_ kind: SyntaxKind) -> NSColor {
        switch kind {
        case .keyword: NSColor(Theme.Colors.Syntax.keyword)
        case .string: NSColor(Theme.Colors.Syntax.string)
        case .number: NSColor(Theme.Colors.Syntax.number)
        case .comment: NSColor(Theme.Colors.Syntax.comment)
        case .type: NSColor(Theme.Colors.Syntax.type)
        case .function: NSColor(Theme.Colors.Syntax.function)
        case .constant: NSColor(Theme.Colors.Syntax.constant)
        case .attribute: NSColor(Theme.Colors.Syntax.attribute)
        case .property: NSColor(Theme.Colors.Syntax.property)
        case .inserted: NSColor(Theme.Colors.Syntax.inserted)
        case .deleted: NSColor(Theme.Colors.Syntax.deleted)
        }
    }
}

private struct PreviewJSONTree: View {
    let text: String

    var body: some View {
        if let data = text.data(using: .utf8),
            let object = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
        {
            ScrollView {
                PreviewJSONNode(name: "Root", value: object).frame(maxWidth: .infinity, alignment: .leading)
            }
        } else {
            Text("Invalid JSON").foregroundStyle(.secondary)
        }
    }
}

private struct PreviewJSONNode: View {
    let name: String
    let value: Any

    var body: some View {
        if let dictionary = value as? [String: Any] {
            DisclosureGroup(name) {
                ForEach(dictionary.keys.sorted(), id: \.self) { key in
                    if let child = dictionary[key] { PreviewJSONNode(name: key, value: child) }
                }
            }
        } else if let array = value as? [Any] {
            DisclosureGroup(name) {
                ForEach(array.indices, id: \.self) { index in
                    PreviewJSONNode(name: String(index), value: array[index])
                }
            }
        } else {
            Text("\(name): \(String(describing: value))").textSelection(.enabled)
        }
    }
}

private final class PreviewLineRuler: NSRulerView {
    override init(scrollView: NSScrollView?, orientation: NSRulerView.Orientation) {
        super.init(scrollView: scrollView, orientation: orientation)
        ruleThickness = 42
    }

    required init(coder: NSCoder) { super.init(coder: coder) }

    override func drawHashMarksAndLabels(in rect: NSRect) {
        guard let view = scrollView?.documentView as? NSTextView,
            let layout = view.layoutManager
        else { return }
        let source = view.string as NSString
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(
                ofSize: max(8, (view.font?.pointSize ?? 13) - 2), weight: .regular),
            .foregroundColor: NSColor.secondaryLabelColor
        ]
        var location = 0
        var number = 1
        while location < source.length {
            let glyph = layout.glyphIndexForCharacter(at: location)
            let point = layout.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil).origin
            let y = point.y + view.textContainerOrigin.y - (scrollView?.contentView.bounds.origin.y ?? 0)
            if y > rect.maxY { break }
            if y + 24 >= rect.minY {
                let label = String(number) as NSString
                let size = label.size(withAttributes: attributes)
                label.draw(at: NSPoint(x: ruleThickness - size.width - 6, y: y), withAttributes: attributes)
            }
            let line = source.lineRange(for: NSRange(location: location, length: 0))
            location = NSMaxRange(line)
            number += 1
        }
    }
}

private enum PreviewFold {
    static func collapse(_ text: String) -> String {
        let lines = text.components(separatedBy: "\n")
        func indent(_ line: String) -> Int { line.prefix { $0 == " " || $0 == "\t" }.count }
        var output: [String] = []
        var index = 0
        while index < lines.count {
            let current = lines[index]
            output.append(current)
            if !current.trimmingCharacters(in: .whitespaces).isEmpty, index + 1 < lines.count,
                !lines[index + 1].trimmingCharacters(in: .whitespaces).isEmpty,
                indent(lines[index + 1]) > indent(current)
            {
                let base = indent(current)
                index += 1
                while index < lines.count
                    && (lines[index].trimmingCharacters(in: .whitespaces).isEmpty
                        || indent(lines[index]) > base)
                { index += 1 }
                output[output.count - 1] += " …"
            } else {
                index += 1
            }
        }
        return output.joined(separator: "\n")
    }
}

private struct PreviewXMLTree: View {
    let text: String
    var body: some View {
        if let data = text.data(using: .utf8),
            let document = try? XMLDocument(data: data, options: [.nodeLoadExternalEntitiesNever]),
            let root = document.rootElement()
        {
            ScrollView { PreviewXMLNode(node: root).frame(maxWidth: .infinity, alignment: .leading) }
        } else {
            Text("Invalid XML").foregroundStyle(.secondary)
        }
    }
}

private struct PreviewXMLNode: View {
    let node: XMLNode
    var body: some View {
        let children = (node.children ?? []).filter { $0.kind == .element }
        if children.isEmpty {
            Text("\(node.name ?? ""): \(node.stringValue ?? "")").textSelection(.enabled)
        } else {
            DisclosureGroup(node.name ?? "") {
                ForEach(Array(children.enumerated()), id: \.offset) { _, child in PreviewXMLNode(node: child)
                }
            }
        }
    }
}

private struct PreviewYAMLOutline: View {
    let text: String
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(PreviewYAMLNode.parse(text)) { node in PreviewYAMLRow(node: node) }
            }.frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private final class PreviewYAMLNode: Identifiable {
    let id = UUID()
    let text: String
    let indent: Int
    var children: [PreviewYAMLNode] = []

    init(text: String, indent: Int) { self.text = text; self.indent = indent }

    static func parse(_ text: String) -> [PreviewYAMLNode] {
        var roots: [PreviewYAMLNode] = []
        var stack: [PreviewYAMLNode] = []
        for line in text.components(separatedBy: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty { continue }
            let node = PreviewYAMLNode(text: trimmed, indent: line.prefix { $0 == " " || $0 == "\t" }.count)
            while let last = stack.last, last.indent >= node.indent { stack.removeLast() }
            if let parent = stack.last { parent.children.append(node) } else { roots.append(node) }
            stack.append(node)
        }
        return roots
    }
}

private struct PreviewYAMLRow: View {
    let node: PreviewYAMLNode
    var body: some View {
        if node.children.isEmpty {
            Text(node.text).textSelection(.enabled)
        } else {
            DisclosureGroup(node.text) {
                ForEach(node.children) { child in PreviewYAMLRow(node: child) }
            }
        }
    }
}
