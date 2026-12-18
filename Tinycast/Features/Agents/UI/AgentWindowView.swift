import AppKit
import SwiftUI

struct AgentWindowView: View {
    @Environment(AgentCoordinator.self) private var agents
    @State private var replies: [UUID: String] = [:]
    @FocusState private var composing: Bool

    var body: some View {
        @Bindable var agents = agents
        HStack(spacing: 0) {
            VStack(spacing: Theme.Spacing.sm) {
                HStack {
                    Text("SpeechCast Agents").font(.headline)
                    Spacer()
                    Button {
                        agents.selection = nil
                        composing = true
                    } label: {
                        Label("New Session", systemImage: "square.and.pencil")
                    }
                    .labelStyle(.iconOnly)
                    .help("New Session")
                    .keyboardShortcut("n")
                }
                .padding(.horizontal, Theme.Spacing.xl)
                List(selection: $agents.selection) {
                    ForEach(agents.sessions) { session in
                        sessionRow(session).tag(session.id)
                    }
                }
                .listStyle(.sidebar)
                if let message = agents.historyError {
                    Text(verbatim: message).font(.caption).padding(Theme.Spacing.md)
                }
            }
            .padding(.top, Theme.Spacing.xl)
            .frame(width: Theme.Size.aiChatSidebarMinimum)
            .background(.bar)
            Divider()
            VStack(spacing: 0) {
                if let session = agents.selected {
                    conversation(session)
                    if session.isConnected || session.isBusy {
                        composer(session, text: Binding(
                            get: { replies[session.id] ?? "" }, set: { replies[session.id] = $0 }))
                    }
                } else {
                    AgentSetupView()
                    composer(nil, text: $agents.draft)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(nsColor: .windowBackgroundColor))
        }
    }

    private func sessionRow(_ session: AgentSession) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            Text(verbatim: session.title).lineLimit(1).fontWeight(.medium)
            HStack(spacing: Theme.Spacing.xs) {
                if !session.permissions.isEmpty {
                    Image(systemName: "hand.raised").foregroundStyle(Theme.Widget.statusPending)
                }
                Text(verbatim: session.harness.title)
                Spacer(minLength: 0)
                Text(verbatim: session.status).lineLimit(1)
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding(.vertical, Theme.Spacing.xs)
        .contextMenu { actions(session) }
    }

    @ViewBuilder private func actions(_ session: AgentSession) -> some View {
        Button("Reveal in Finder") { NSWorkspace.shared.activateFileViewerSelecting([session.folder]) }
        if !session.isBusy, !session.isConnected, !session.removingWorktree,
           AgentWorkspace.isManaged(session.folder, id: session.id, root: AgentWorkspace.root()) {
            Button("Remove Worktree…") { agents.removeWorktree(session) }
        }
        if session.isBusy || session.isConnected {
            Button("Close Session") { Task { await session.close() } }
        } else {
            Button("Forget Session") {
                agents.forget(session)
                replies.removeValue(forKey: session.id)
            }
        }
    }

    @ViewBuilder private func conversation(_ session: AgentSession) -> some View {
        HStack(spacing: Theme.Spacing.md) {
            VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                Text(verbatim: session.harness.title + " · " + session.status).font(.headline)
                Button { NSWorkspace.shared.open(session.folder) } label: {
                    Label(session.folder.path, systemImage: "folder").lineLimit(1).truncationMode(.middle)
                }
                .buttonStyle(.plain)
                .font(.caption)
                .foregroundStyle(.secondary)
                .help(session.folder.path)
            }
            Spacer(minLength: 0)
            if let usage = session.usage {
                Text(verbatim: "\(usage.used.formatted()) / \(usage.size.formatted())")
                    .font(.caption.monospacedDigit()).foregroundStyle(.secondary).help("Session context")
            }
            if !session.isConnected, !session.isBusy, session.record?.sessionID != nil {
                Button("Resume") { agents.resume(session) }
                    .disabled(agents.enabledExecutable(session.harness) == nil)
                if agents.enabledExecutable(session.harness) == nil, !agents.scanning {
                    Button("Rescan") { agents.rescan() }
                        .help(session.harness.command)
                }
            }
            Menu {
                actions(session)
            } label: {
                Label("Actions", systemImage: "ellipsis.circle")
            }
            .labelStyle(.iconOnly)
            .menuStyle(.borderlessButton)
            .fixedSize()
        }
        .padding(Theme.Spacing.xl)
        Divider()
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.lg) {
                Text(verbatim: session.output)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if let message = session.failure {
                    Label(message, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.secondary).textSelection(.enabled)
                }
                if session.isBusy, session.permissions.isEmpty { ProgressView().controlSize(.small) }
            }
            .padding(Theme.Spacing.xxl)
        }
        .defaultScrollAnchor(.bottom, for: .sizeChanges)
        .id(session.id)
        if let request = session.permissions.first {
            Divider()
            VStack(alignment: .leading, spacing: Theme.Spacing.md) {
                Label("Waiting for approval", systemImage: "hand.raised").font(.headline)
                let details = Text(verbatim: request.title)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
                ViewThatFits(in: .vertical) {
                    details.fixedSize(horizontal: false, vertical: true)
                    ScrollView { details }.frame(height: Theme.Spacing.xxxl * 3)
                }
                .frame(maxHeight: Theme.Spacing.xxxl * 3, alignment: .top)
                .fixedSize(horizontal: false, vertical: true)
                if let info = request.details {
                    ScrollView {
                        Text(verbatim: info).font(.caption.monospaced()).textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                        .frame(maxHeight: Theme.Spacing.xxxl * 3)
                }
                ScrollView(.horizontal) {
                    HStack {
                        Button("Cancel") { session.answer(request, option: nil) }
                        ForEach(request.options) { option in
                            Button(option.label) { session.answer(request, option: option) }
                                .help(option.name)
                        }
                    }
                    .padding(Theme.Spacing.xs)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Theme.Spacing.xl)
            .background(.bar)
        }
    }

    private func composer(_ session: AgentSession?, text: Binding<String>) -> some View {
        let prompt = text.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let available =
            session?.isConnected ?? (agents.enabledExecutable(agents.harness) != nil && agents.folder != nil)
        return VStack(spacing: 0) {
            Divider()
            HStack(alignment: .bottom, spacing: Theme.Spacing.md) {
                TextField("Ask the agent…", text: text, axis: .vertical)
                    .lineLimit(2...6)
                    .textFieldStyle(.plain)
                    .focused($composing)
                    .padding(Theme.Spacing.md)
                if session == nil {
                    Button { agents.toggleVoiceTask() } label: {
                        Label("Dictate Agent Task", systemImage: agents.recordingTask ? "stop.circle.fill" : "mic")
                    }
                    .labelStyle(.iconOnly)
                    .help("Dictate Agent Task")
                }
                if let session, session.isBusy {
                    Button("Stop") { session.cancel() }
                } else {
                    Button("Send") {
                        if let session {
                            session.send(prompt)
                            text.wrappedValue = ""
                        } else {
                            Task { await agents.run(prompt) }
                        }
                        composing = true
                    }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.return, modifiers: .command)
                    .disabled(!available || prompt.isEmpty || (session == nil && (agents.recordingTask || agents.confirming)))
                }
            }
            .padding(Theme.Spacing.xl)
        }
    }
}

private extension ACPPermission.Option {
    var label: String {
        switch kind {
        case "allow_once": String(localized: "Allow once")
        case "allow_always": String(localized: "Always allow")
        case "reject_always": String(localized: "Always deny")
        default: String(localized: "Deny once")
        }
    }
}
