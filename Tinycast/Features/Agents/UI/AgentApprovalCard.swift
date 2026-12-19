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
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Theme.Spacing.sm) {
                    cancelButton
                    answerOptions
                }
                VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                    cancelButton
                    HStack(spacing: Theme.Spacing.sm) { answerOptions }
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

    private var cancelButton: some View {
        Button {
            onAnswer(nil)
        } label: {
            Text("Cancel")
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
    }

    @ViewBuilder private var answerOptions: some View {
        ForEach(ACPPermission.ordered(request.options)) { option in
            if option.isAllowing {
                answerButton(option)
                    .buttonStyle(.borderedProminent)
                    .tint(Theme.Colors.primaryAction)
            } else if option.isDenying {
                answerButton(option)
                    .buttonStyle(.bordered)
                    .tint(Theme.Colors.destructive)
            } else {
                // A kind the card does not know takes no side: plain, but still answerable.
                answerButton(option)
                    .buttonStyle(.bordered)
            }
        }
    }

    private func answerButton(_ option: ACPPermission.Option) -> some View {
        Button {
            onAnswer(option)
        } label: {
            Text(verbatim: option.buttonLabel)
                .frame(maxWidth: .infinity)
        }
        .help(option.name)
    }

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
