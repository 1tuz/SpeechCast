import SwiftUI

/// Active and Recent sessions, filtered by a search field; selecting one opens it on the right.
struct AgentSidebarView: View {
    @Environment(AgentCoordinator.self) private var coordinator
    @State private var query = ""
    @FocusState private var searchFocused: Bool

    private struct AgentSection: Identifiable {
        let title: String
        let sessions: [AgentSession]
        var id: String { title }
    }

    private var sections: [AgentSection] {
        func matches(_ session: AgentSession) -> Bool {
            guard !query.isEmpty else { return true }
            let haystack = "\(session.title) \(session.harness.title) \(session.folder.lastPathComponent)"
            return haystack.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) != nil
        }
        let active = coordinator.activeSessions.filter(matches)
        let recent = coordinator.sessions.filter { !$0.state.isActive }.filter(matches)
        var sections: [AgentSection] = []
        if !active.isEmpty { sections.append(AgentSection(title: String(localized: "Active"), sessions: active)) }
        if !recent.isEmpty { sections.append(AgentSection(title: String(localized: "Recent"), sessions: recent)) }
        return sections
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { timeline in
            VStack(spacing: 0) {
                ChatSearchField(
                    query: $query, focused: $searchFocused,
                    accessibilityLabel: String(localized: "Search sessions"))
                    .padding(.horizontal, Theme.Spacing.lg)
                    .padding(.bottom, Theme.Spacing.md)
                list(now: timeline.date)
            }
            // The field sits under the toolbar's material; it needs its own top clearance.
            .padding(.top, Theme.Spacing.md)
            .onExitCommand {
                if query.isEmpty {
                    _ = coordinator.closeWindowIfKey()
                } else {
                    query = ""
                }
            }
        }
    }

    @ViewBuilder private func list(now: Date) -> some View {
        let sections = sections
        if sections.isEmpty {
            emptyState.frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            List(selection: selection) {
                ForEach(sections) { section in
                    Section(section.title) {
                        ForEach(section.sessions) { session in
                            AgentSessionRow(
                                session: session, now: now,
                                blocker: coordinator.resumeBlocker(for: session))
                                .tag(session.id)
                        }
                    }
                }
            }
            .listStyle(.sidebar)
            .contextMenu(forSelectionType: UUID.self) { ids in
                if let id = ids.first, let session = coordinator.sessions.first(where: { $0.id == id }) {
                    AgentSessionActions(session: session)
                }
            }
            .onDeleteCommand {
                guard let id = selection.wrappedValue,
                    let session = coordinator.sessions.first(where: { $0.id == id })
                else { return }
                Task { await coordinator.forget(session) }
            }
        }
        if let message = coordinator.historyError {
            Text(verbatim: message)
                .font(.caption)
                .foregroundStyle(Theme.Colors.destructive)
                .lineLimit(2)
                .padding(.horizontal, Theme.Spacing.lg)
                .padding(.vertical, Theme.Spacing.sm)
        }
    }

    @ViewBuilder private var emptyState: some View {
        if coordinator.sessions.isEmpty {
            ContentUnavailableView(
                "No Sessions Yet", systemImage: "sparkles",
                description: Text("Give an agent a task and it will run here."))
        } else {
            ContentUnavailableView.search(text: query)
        }
    }

    private var selection: Binding<UUID?> {
        Binding(
            get: { coordinator.selection },
            set: { coordinator.selection = $0 }
        )
    }
}

/// The row and header actions, shared by the sidebar's context menu and the detail header.
struct AgentSessionActions: View {
    @Environment(AgentCoordinator.self) private var coordinator
    let session: AgentSession

    private var blocker: LocalizedStringResource? {
        coordinator.resumeBlocker(for: session)
    }

    var body: some View {
        if let blocker {
            Text(blocker).foregroundStyle(.secondary)
            Divider()
        }
        // The same explicit question the header asks, so the row never offers a silent no-op.
        if coordinator.canResume(session), coordinator.reconnectOffer(for: session) == nil {
            Button("Resume", systemImage: "play") {
                Task { await coordinator.resume(session, servers: [], computerUse: nil) }
            }
            Divider()
        }
        if session.isRunning {
            Button("Stop", systemImage: "stop.fill") { coordinator.cancel(session) }
        }
        if session.state.isBusy || session.isConnected {
            Button("Close Session", systemImage: "xmark.circle") {
                Task { await coordinator.close(session) }
            }
        } else {
            Button("Forget Session…", systemImage: "trash", role: .destructive) {
                Task { await coordinator.forget(session) }
            }
        }
        Button("Reveal in Finder", systemImage: "folder") {
            NSWorkspace.shared.activateFileViewerSelecting([session.folder])
        }
        if !session.state.isBusy, !session.isConnected, !session.removingWorktree,
            AgentWorkspace.isManaged(session.folder, id: session.id, root: AgentWorkspace.root())
        {
            Button("Remove Worktree…", systemImage: "folder.badge.minus") {
                coordinator.removeWorktree(session)
            }
        }
    }
}
