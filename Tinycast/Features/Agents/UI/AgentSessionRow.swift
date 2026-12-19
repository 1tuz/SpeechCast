import SwiftUI

/// One sidebar row: the state's glyph, the task title, and where and when it last ran. An approval
/// pending turns the state glyph itself into the raised hand, so there is one mark, not two.
struct AgentSessionRow: View {
    let session: AgentSession
    let now: Date
    /// Why the session cannot resume, already asked of the coordinator by the sidebar.
    let blocker: LocalizedStringResource?

    var body: some View {
        HStack(spacing: Theme.Spacing.md) {
            SymbolImage(name: session.state.symbol, size: Theme.Size.transcriptGlyph)
                .foregroundStyle(session.state.tone.color)
                .frame(width: Theme.Size.transcriptGlyph, height: Theme.Size.transcriptGlyph)
            VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                Text(verbatim: session.title)
                    .fontWeight(.medium)
                    .lineLimit(1)
                    .truncationMode(.tail)
                HStack(spacing: Theme.Spacing.sm) {
                    Text(verbatim: session.harness.title)
                        .lineLimit(1)
                    if !session.folder.lastPathComponent.isEmpty {
                        Text(verbatim: "·")
                        Text(verbatim: session.folder.lastPathComponent)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    if !time.isEmpty {
                        Text(verbatim: "·")
                        // The time is the fact the row exists to state; the folder yields instead.
                        Text(verbatim: time)
                            .lineLimit(1)
                            .layoutPriority(1)
                    }
                    Spacer(minLength: 0)
                    if let blocker {
                        // The blocker reads whole; the subtitle is the side that yields.
                        Text(blocker)
                            .foregroundStyle(Theme.Widget.statusPending)
                            .lineLimit(1)
                            .layoutPriority(2)
                    }
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding(.vertical, Theme.Spacing.xxs)
        .help(session.title)
    }

    private var time: String {
        AgentRelativeTime.string(from: session.record?.updatedAt, now: now)
    }
}

extension AgentSessionState.Tone {
    /// Status tones map onto the shared colours: working, attention, danger, and idle stays quiet.
    var color: Color {
        switch self {
        case .working: Theme.Colors.progress
        case .attention: Theme.Widget.statusPending
        case .danger: Theme.Colors.destructive
        case .idle: Color.secondary
        }
    }
}
