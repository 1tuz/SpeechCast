import SwiftUI

/// A pending permission request, pinned at the transcript's bottom edge until it is answered.
struct AgentApprovalCard: View {
    let request: ACPPermission
    let tool: ACPToolCall?
    let onAnswer: (ACPPermission.Option?) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            HStack(spacing: Theme.Spacing.sm) {
                SymbolImage(name: glyph, size: Theme.Size.transcriptGlyph)
                    .foregroundStyle(Theme.Widget.statusPending)
                Text(verbatim: request.title)
                    .font(.callout.weight(.medium))
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            if let tool, !tool.locations.isEmpty {
                Text(verbatim: tool.locations.map(Self.locationLabel).joined(separator: ", "))
                    .font(.caption)
                    .foregroundStyle(Theme.Colors.textTertiary)
                    .lineLimit(2)
            }
            if let evidence {
                ScrollView {
                    Text(verbatim: evidence)
                        .font(Theme.Typography.code)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                }
                .frame(maxHeight: Theme.Size.toolRowHeight * 6)
            }
            HStack(spacing: Theme.Spacing.sm) {
                Button {
                    onAnswer(nil)
                } label: {
                    Text("Cancel")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                ForEach(orderedOptions) { option in
                    if option.isAllowing {
                        answerButton(option)
                            .buttonStyle(.borderedProminent)
                            .tint(Theme.Colors.primaryAction)
                    } else {
                        answerButton(option)
                            .buttonStyle(.bordered)
                            .tint(Theme.Colors.destructive)
                    }
                }
            }
        }
        .padding(Theme.Spacing.lg)
        .background(
            RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                .fill(Theme.Colors.cardFill)
        )
        .overlay(
            RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                .strokeBorder(Theme.Colors.cardStroke, lineWidth: Theme.Size.hairline)
        )
    }

    /// The tool's input as the agent itself would have typed it, else the request's own details.
    private var evidence: String? {
        tool?.inputSummary ?? request.details
    }

    private func answerButton(_ option: ACPPermission.Option) -> some View {
        Button {
            onAnswer(option)
        } label: {
            Text(verbatim: option.label)
                .frame(maxWidth: .infinity)
        }
        .help(option.name)
    }

    /// Cancel leads, then the deny kinds, then the allow kinds trailing — decided by the kinds,
    /// never the harness's array order, with each kind's narrower choice sitting last.
    private var orderedOptions: [ACPPermission.Option] {
        Self.optionOrder.flatMap { kind in request.options.filter { $0.kind == kind } }
    }

    private static let optionOrder = ["reject_always", "reject_once", "allow_always", "allow_once"]

    private static func locationLabel(_ location: ACPToolCall.Location) -> String {
        location.line.map { "\(location.path):\($0)" } ?? location.path
    }

    private var glyph: String {
        guard let kind = tool?.kind else { return "hand.raised" }
        switch kind {
        case .execute: return "terminal"
        case .delete: return "trash"
        case .edit: return "pencil"
        case .move: return "arrow.right"
        case .read: return "doc.text"
        case .search: return "magnifyingglass"
        case .fetch: return "globe"
        case .think: return "brain"
        case .switchMode: return "arrow.triangle.branch"
        case .other: return "hand.raised"
        }
    }
}

private extension ACPPermission.Option {
    var isAllowing: Bool { kind.hasPrefix("allow") }

    /// The option's kind names the answer it gives, so the button never restates it.
    var label: String {
        switch kind {
        case "allow_once": String(localized: "Allow once")
        case "allow_always": String(localized: "Always allow")
        case "reject_always": String(localized: "Always deny")
        default: String(localized: "Deny once")
        }
    }
}
