import SwiftUI

/// The session's transcript: a centred reading column that follows the tail while the agent works.
struct AgentTranscriptView: View {
    let session: AgentSession

    /// Cleared when the reader scrolls up, so a streaming reply stops dragging them back down.
    @State private var followsTail = true

    /// Below this a backward move is momentum settling, not the reader asking for the wheel.
    private static let deliberateScroll: CGFloat = 2

    /// Where the reader sits and whether that is the end; a growing reply moves the end on its own.
    private struct ScrollMark: Equatable {
        var offset: CGFloat
        var container: CGFloat
        var atEnd: Bool
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: Theme.Spacing.xl) {
                    ForEach(session.transcript.items) { item in
                        AgentTranscriptRow(item: item, computerUseServer: session.computerUseServer)
                            .equatable()
                            .id(item.id)
                    }
                    Color.clear
                        .frame(height: Theme.Spacing.xxs)
                        .id("agent-transcript-tail")
                }
                .padding(.top, Theme.Spacing.xl)
                .padding(.bottom, Theme.Spacing.xl)
                .frame(maxWidth: Theme.Size.aiChatReadingWidth)
                .padding(.horizontal, Theme.Spacing.xxl)
                .frame(maxWidth: .infinity)
            }
            // Reopened sessions start at the latest item; other anchor roles fight the reader.
            .defaultScrollAnchor(.bottom, for: .initialOffset)
            .onScrollGeometryChange(for: ScrollMark.self) { geometry in
                ScrollMark(
                    offset: geometry.contentOffset.y,
                    container: geometry.containerSize.height,
                    // The offset rests at `-insetTop`, so the end is that far past offset plus band
                    atEnd: geometry.contentOffset.y + geometry.containerSize.height
                        + geometry.contentInsets.top
                        >= geometry.contentSize.height - Theme.Spacing.chatFollowTailSlack)
            } action: { old, new in
                // The offset is the only signal every device gives; the end wins, tested first
                if new.atEnd {
                    followsTail = true
                } else if new.container != old.container || new.offset >= old.offset {
                    // A scroll asked inside this geometry pass is lost, so the re-pin waits a turn
                    if followsTail { Task { follow(proxy, always: false) } }
                } else if new.offset < old.offset - Self.deliberateScroll {
                    followsTail = false
                }
            }
            .onChange(of: session.transcript.items.count) {
                // Only the reader's own send yanks the tail; agent items follow only while the
                // reader is already there, so studying an earlier call is never interrupted.
                if isUserSend {
                    followsTail = true
                    follow(proxy, always: true)
                } else {
                    follow(proxy, always: false)
                }
            }
            .onChange(of: session.transcript.items) { follow(proxy, always: false) }
            .overlay(alignment: .bottom) {
                ResumeFollowingButton {
                    followsTail = true
                    follow(proxy, always: true)
                }
                .padding(.bottom, Theme.Spacing.lg)
                .opacity(followsTail ? 0 : 1)
                .allowsHitTesting(!followsTail)
                .animation(.easeOut(duration: Theme.Duration.chatFooter), value: followsTail)
            }
        }
    }

    /// A sent message always comes into view; a growing reply only while the reader is at the end.
    private func follow(_ proxy: ScrollViewProxy, always: Bool) {
        guard always || followsTail else { return }
        proxy.scrollTo("agent-transcript-tail", anchor: .bottom)
    }

    /// Items only ever append in a live transcript, so the tail is the newest item.
    private var isUserSend: Bool {
        if case .user? = session.transcript.items.last { return true }
        return false
    }
}

/// Equatable, so a streaming chunk re-renders the one row it touched and nothing beside it.
private struct AgentTranscriptRow: View, @MainActor Equatable {
    let item: ACPTranscript.Item
    let computerUseServer: String?

    var body: some View {
        switch item {
        case .user(let message):
            AgentUserMessageRow(message: message)
        case .message(let message):
            AgentMessageRow(message: message)
        case .thought(let thought):
            AgentThoughtRow(thought: thought)
        case .tool(let call):
            AgentToolRow(call: call, computerUseServer: computerUseServer)
        case .notice(let notice):
            AgentNoticeRow(notice: notice)
        case .status(_, let status):
            AgentStatusRow(status: status)
        }
    }
}

extension AgentTranscriptRow {
    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.item == rhs.item && lhs.computerUseServer == rhs.computerUseServer
    }
}
