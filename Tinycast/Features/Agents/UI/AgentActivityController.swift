import AppKit
import SwiftUI

/// The floating activity panel: one row per busy session, so "working" and "controlling your Mac"
/// stay readable at a glance. It wears the HUD glass recipe but keeps its own controller, since it
/// lists sessions rather than replacing one readout. Like the Agents window, it does not scale.
@MainActor
final class AgentActivityController {
    private var panel: HUDPanel?
    private var host: NSHostingView<AgentActivityPanelView>?
    /// The corner the panel keeps across updates; reset when it hides, so a return re-anchors.
    private var corner: NSPoint?
    /// What is on the panel right now, so an event that changes nothing skips the rebuild.
    private var shown: [Row] = []
    /// Terminal, like the probe queue: teardown owns the panel from here on.
    private var stopped = false

    /// The facts a row draws; two equal lists render identically, so no rebuild is owed.
    private struct Row: Equatable {
        let id: UUID
        let state: AgentSessionState
        let title: String

        @MainActor init(_ session: AgentSession) {
            id = session.id
            state = session.state
            title = session.title
        }
    }

    func update(_ busy: [AgentSession], open: @escaping (AgentSession) -> Void,
                cancel: @escaping (AgentSession) -> Void) {
        guard !stopped else { return }
        let rows = busy.map(Row.init)
        guard rows != shown || host == nil else { return }
        guard !busy.isEmpty else {
            hide()
            return
        }
        shown = rows
        let view = AgentActivityPanelView(sessions: busy, open: open, cancel: cancel)
        let panel = panel ?? make()
        // Never size from `host.frame` after attaching: AppKit resets it to the content rect.
        let host = self.host ?? NSHostingView(rootView: view)
        // Assigning the root updates the tree in place, so the entrance never replays.
        host.rootView = view
        let content = host.fittingSize
        host.setFrameSize(content)
        panel.setContentSize(content)
        if panel.contentView !== host {
            panel.contentView = host
        }
        self.host = host
        place(panel)
        // A panel on screen may be mid-fade, so bring it back rather than start another.
        if panel.isVisible {
            panel.cancelFade()
        } else {
            panel.fadeIn(duration: Theme.Duration.enter) { panel.orderFrontRegardless() }
        }
        self.panel = panel
    }

    func stop() {
        stopped = true
        hide()
        host = nil
    }

    private func hide() {
        // Cleared even mid-fade, so the same busy set coming back re-shows instead of skipping.
        shown = []
        guard let panel, panel.isVisible else { return }
        panel.fadeOut(duration: Theme.Duration.exit)
        // The reference stays, so a re-show cancels the fade instead of stacking a second panel.
        corner = nil
    }

    private func make() -> HUDPanel {
        let panel = HUDPanel(acceptsMouseEvents: true)
        panel.level = .floating
        self.panel = panel
        return panel
    }

    private func place(_ panel: NSPanel) {
        guard let visible = NSScreen.main?.visibleFrame else { return }
        let inset = Theme.Spacing.xxl
        let width = panel.frame.width
        let x = corner?.x ?? visible.maxX - inset - width
        let y = corner?.y ?? visible.maxY - inset
        let clamped = NSPoint(
            x: min(max(x, visible.minX + inset), max(visible.minX + inset, visible.maxX - inset - width)),
            y: min(max(y, visible.minY + inset), visible.maxY - inset))
        corner = clamped
        panel.setFrameTopLeftPoint(clamped)
    }
}

/// The panel's surface: the HUD recipe — scrim, native glass, one continuous clip.
struct AgentActivityPanelView: View {
    let sessions: [AgentSession]
    let open: (AgentSession) -> Void
    let cancel: (AgentSession) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            ForEach(sessions) { session in
                AgentActivityRow(session: session, open: open, cancel: cancel)
            }
        }
        .padding(Theme.Spacing.md)
        .frame(width: Theme.Size.agentActivityPanelWidth, alignment: .leading)
        .background(Theme.Colors.panelScrim)
        .background(GlassEffectView())
        .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.dialog, style: .continuous))
        .panelEntrance()
        // The controller's hosting root; every animation beneath it follows the one switch.
        .motionScope()
    }
}

/// One busy session: what is happening at a glance, the task, and the way out.
struct AgentActivityRow: View {
    let session: AgentSession
    let open: (AgentSession) -> Void
    let cancel: (AgentSession) -> Void
    @State private var hovered = false

    var body: some View {
        HStack(spacing: Theme.Spacing.md) {
            mark
            Button { open(session) } label: {
                VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                    Text(verbatim: session.title)
                        .font(Theme.Typography.bar)
                        .foregroundStyle(Theme.Colors.textPrimary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Text(verbatim: caption)
                        .font(Theme.Typography.compactKeyCap)
                        .foregroundStyle(tint)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(verbatim: "\(session.title), \(caption)"))
            Button("Stop", role: .destructive) { cancel(session) }
                .controlSize(.small)
        }
        .padding(.vertical, Theme.Spacing.xxs)
        .background(
            RoundedRectangle(cornerRadius: Theme.Radius.row, style: .continuous)
                .fill(hovered ? Theme.Colors.rowHover : Color.clear)
        )
        .onHover { hovered in
            withAnimation(.easeOut(duration: Theme.Duration.hover)) { self.hovered = hovered }
        }
    }

    // Working and Mac control must separate at a glance: glyph, tint and caption all differ.
    @ViewBuilder private var mark: some View {
        switch session.state {
        case .running, .connecting:
            HStack(spacing: Theme.Spacing.xxs) {
                SymbolImage(name: session.state.symbol, size: Theme.Size.transcriptGlyph)
                    .foregroundStyle(Theme.Colors.progress)
                SymbolImage(name: "progress.indicator", size: Theme.Size.chatMessageAction)
                    .foregroundStyle(Theme.Colors.progress)
                    .symbolEffect(.variableColor.iterative.dimInactiveLayers.nonReversing)
            }
        case .awaitingApproval:
            SymbolImage(name: "hand.raised", size: Theme.Size.transcriptGlyph)
                .foregroundStyle(Theme.Widget.statusPending)
        case .controllingComputer:
            SymbolImage(name: "desktopcomputer", size: Theme.Size.transcriptGlyph)
                .foregroundStyle(Theme.Widget.statusPending)
        default:
            SymbolImage(name: session.state.symbol, size: Theme.Size.transcriptGlyph)
                .foregroundStyle(Theme.Colors.textSecondary)
        }
    }

    private var tint: Color {
        switch session.state {
        case .running, .connecting: Theme.Colors.progress
        case .awaitingApproval, .controllingComputer: Theme.Widget.statusPending
        default: Theme.Colors.textSecondary
        }
    }

    private var caption: String {
        switch session.state {
        // The agent's name tells concurrent rows apart; the attention captions name the state.
        case .running, .connecting:
            [session.harness.title, String(localized: "Working")].joined(separator: " · ")
        case .awaitingApproval, .controllingComputer: session.state.title
        default: session.state.title
        }
    }
}
