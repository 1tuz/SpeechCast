import SwiftUI

/// One tool call: a quiet disclosure while it runs, its input, output and file changes when opened.
struct AgentToolRow: View {
    let call: ACPToolCall
    /// The session's Computer Use backend name, so a Mac-control call can carry its badge.
    let computerUseServer: String?

    @State private var isExpanded: Bool
    private static let detailTextLimit = 4_000
    private static let outputLines = 8

    init(call: ACPToolCall, computerUseServer: String?, isExpanded: Bool = false) {
        self.call = call
        self.computerUseServer = computerUseServer
        _isExpanded = State(initialValue: isExpanded)
    }

    private var isMacControl: Bool {
        computerUseServer.map { ComputerUsePolicy.isComputerUse(call, server: $0) } == true
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            Button {
                withAnimation(.easeOut(duration: Theme.Duration.chatFooter)) { isExpanded.toggle() }
            } label: {
                HStack(spacing: Theme.Spacing.sm) {
                    SymbolImage(name: kindGlyph, size: Theme.Size.transcriptGlyph)
                        .frame(width: Theme.Size.transcriptGlyph, height: Theme.Size.toolRowHeight)
                    Text(verbatim: call.title)
                        .font(.callout)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    if isMacControl {
                        Text("Mac control")
                            .font(Theme.Typography.badge)
                            .foregroundStyle(Theme.Widget.statusPending)
                            .padding(.horizontal, Theme.Spacing.sm)
                            .padding(.vertical, Theme.Spacing.xxs)
                            .background(Capsule().fill(Theme.Colors.controlSurface))
                    }
                    Spacer(minLength: 0)
                    indicator
                    Image(systemName: "chevron.right")
                        .font(Theme.Typography.keyCap)
                        .foregroundStyle(Theme.Colors.textTertiary)
                        .rotationEffect(.degrees(isExpanded ? 90 : 0))
                }
                .frame(minHeight: Theme.Size.toolRowHeight)
                .foregroundStyle(Theme.Colors.textSecondary)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(call.title)
            .accessibilityValue(isExpanded ? "Expanded" : "Collapsed")
            if isExpanded { details.transition(.opacity) }
        }
        .animation(.easeOut(duration: Theme.Duration.chatFooter), value: isExpanded)
    }

    private var kindGlyph: String {
        switch call.kind {
        case .read: "doc.text"
        case .edit: "pencil"
        case .delete: "trash"
        case .move: "arrow.right"
        case .search: "magnifyingglass"
        case .execute: "terminal"
        case .think: "brain"
        case .fetch: "globe"
        case .switchMode: "arrow.triangle.branch"
        case .other, nil: "wrench.and.screwdriver"
        }
    }

    @ViewBuilder private var indicator: some View {
        switch call.status {
        case .pending, .inProgress, nil:
            ProgressView().controlSize(.small)
        case .completed:
            Image(systemName: "checkmark")
                .font(.callout)
                .foregroundStyle(Theme.Colors.textSecondary)
        case .failed:
            Image(systemName: "exclamationmark.triangle")
                .font(.callout)
                .foregroundStyle(Theme.Colors.destructive)
        }
    }

    @ViewBuilder private var details: some View {
        if let input = Self.prettyJSON(call.rawInput) {
            detailBlock(label: String(localized: "Input"), text: input, scrolls: false)
        }
        if let output = outputText {
            detailBlock(label: String(localized: "Output"), text: output, scrolls: true)
        }
        ForEach(Array(call.diffs.enumerated()), id: \.offset) { _, diff in
            if case .diff(let path, let oldText, let newText) = diff {
                AgentFileChangeView(path: path, oldText: oldText, newText: newText)
            }
        }
        if !call.locations.isEmpty {
            ChatFlowLayout(spacing: Theme.Spacing.sm) {
                ForEach(Array(call.locations.enumerated()), id: \.offset) { _, location in
                    locationButton(location)
                }
            }
        }
    }

    private func locationButton(_ location: ACPToolCall.Location) -> some View {
        Button {
            NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: location.path)])
        } label: {
            HStack(spacing: Theme.Spacing.xs) {
                Image(systemName: "arrow.up.right.document")
                    .font(.caption)
                Text(verbatim: location.line.map { "\(location.path):\($0)" } ?? location.path)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .font(.caption)
            .foregroundStyle(Theme.Colors.textSecondary)
            .chatChip()
        }
        .buttonStyle(.plain)
        .help(location.path)
    }

    private func detailBlock(label: String, text: String, scrolls: Bool) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
            Text(label)
                .font(Theme.Typography.badge)
                .foregroundStyle(Theme.Colors.textTertiary)
            if scrolls {
                ScrollView(.vertical) {
                    Text(verbatim: text)
                        .font(Theme.Typography.code)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: Theme.Size.toolRowHeight * CGFloat(Self.outputLines))
            } else {
                Text(verbatim: text)
                    .font(Theme.Typography.code)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Theme.Spacing.md)
        .background(
            RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                .fill(Theme.Colors.cardFill)
        )
    }

    private static func prettyJSON(_ value: JSONValue?) -> String? {
        guard let value, value != .null else { return nil }
        let object = value.jsonObject
        guard JSONSerialization.isValidJSONObject(object),
            let data = try? JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys]),
            let text = String(data: data, encoding: .utf8)
        else { return nil }
        guard text.utf8.count > detailTextLimit else { return text }
        return String(text.prefix(detailTextLimit)) + "…"
    }

    private var outputText: String? {
        if let terminal = call.terminalOutput, !terminal.isEmpty {
            let exit = call.terminalExitCode.map { String(localized: "Exit code \($0)") } ?? ""
            let head = exit.isEmpty ? "" : exit + "\n"
            return capped(head + terminal)
        }
        guard let raw = call.rawOutput, raw != .null else { return nil }
        if let text = raw.stringValue { return capped(text) }
        return Self.prettyJSON(raw)
    }

    private func capped(_ text: String) -> String {
        guard text.utf8.count > Self.detailTextLimit else { return text }
        return String(text.prefix(Self.detailTextLimit)) + "…"
    }
}
