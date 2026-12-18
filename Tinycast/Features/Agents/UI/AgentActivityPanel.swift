import AppKit
import SwiftUI

@MainActor
final class AgentActivityPanel {
    private var panel: NSPanel?

    func update(_ active: [AgentSession], open: @escaping (AgentSession) -> Void) {
        guard !active.isEmpty else {
            panel?.orderOut(nil)
            panel = nil
            return
        }
        let window = panel ?? NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                                      backing: .buffered, defer: false)
        window.level = .floating
        window.hidesOnDeactivate = false
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        window.isMovableByWindowBackground = true
        window.isOpaque = false
        window.backgroundColor = .clear
        let content = NSHostingView(rootView: AgentActivityView(sessions: active, open: open))
        window.contentView = content
        let frame = window.frame
        let size = content.fittingSize
        window.setContentSize(size)
        if panel == nil, let screen = NSScreen.main?.visibleFrame {
            window.setFrameTopLeftPoint(NSPoint(x: screen.maxX - size.width - Theme.Spacing.xxl,
                                                y: screen.maxY - Theme.Spacing.xxl))
        } else {
            window.setFrameTopLeftPoint(NSPoint(x: frame.minX, y: frame.maxY))
        }
        panel = window
        window.orderFrontRegardless()
    }
}

private struct AgentActivityView: View {
    let sessions: [AgentSession]
    let open: (AgentSession) -> Void

    var body: some View {
        VStack(spacing: Theme.Spacing.md) {
            ForEach(sessions) { session in
                HStack(spacing: Theme.Spacing.lg) {
                            Button { open(session) } label: {
                                HStack(spacing: Theme.Spacing.md) {
                                    Image(systemName: session.permissions.isEmpty ? "desktopcomputer" : "hand.raised")
                                    VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                                        Text(verbatim: session.title).fontWeight(.medium)
                                        Text(verbatim: session.harness.title + " · " + session.state.title)
                                            .font(.caption).foregroundStyle(.secondary)
                                    }
                                    .lineLimit(1)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                }
                                .contentShape(Rectangle())
                            }
                    .buttonStyle(.plain)
                    Button("Stop", role: .destructive) { session.cancel() }
                }
            }
        }
        .padding(Theme.Spacing.xl)
        .frame(width: Theme.Size.actionMenuWidth)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: Theme.Radius.menu))
    }
}
