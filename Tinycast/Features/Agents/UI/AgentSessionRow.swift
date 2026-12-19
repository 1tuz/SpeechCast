import SwiftUI

/// One sidebar row: the state's glyph, the task title, and where and when it last ran.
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
                    Text(verbatim: subtitle)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Spacer(minLength: 0)
                    if let blocker {
                        // The blocker reads whole; the subtitle is the side that yields.
                        Text(blocker)
                            .foregroundStyle(Theme.Widget.statusPending)
                            .lineLimit(1)
                            .layoutPriority(1)
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            if !session.permissions.isEmpty {
                // The state glyph is the hand already; this filled one marks "needs you" at the end.
                SymbolImage(name: "hand.raised.fill", size: Theme.Size.transcriptGlyph)
                    .foregroundStyle(Theme.Widget.statusPending)
                    .accessibilityLabel("Waiting for approval")
            }
        }
        .padding(.vertical, Theme.Spacing.xxs)
        .help(session.title)
    }

    private var subtitle: String {
        [session.harness.title, session.folder.lastPathComponent,
         AgentRelativeTime.string(from: session.record?.updatedAt, now: now)]
            .filter { !$0.isEmpty }
            .joined(separator: " · ")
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
