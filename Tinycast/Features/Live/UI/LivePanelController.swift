import AppKit
import SwiftUI

@MainActor
final class LivePanelController {
    private var panel: LivePanel?

    func show(model: LivePanelState) {
        let panel = self.panel ?? makePanel()
        panel.contentView = NSHostingView(rootView: LivePanelView(
            model: model,
            onHeightChange: { [weak panel] height in panel?.resizeContent(height: height) },
            onRequestTextInput: { [weak panel] in panel?.makeKey() }))
        panel.orderFrontRegardless()
        self.panel = panel
    }

    func hide() {
        panel?.close()
        panel = nil
    }

    private func makePanel() -> LivePanel {
        let panel = LivePanel()
        let frame = NSScreen.main?.visibleFrame ?? .zero
        panel.setFrameOrigin(NSPoint(x: frame.midX - panel.frame.width / 2,
                                     y: frame.maxY - panel.frame.height - Theme.Spacing.xl))
        panel.clampToVisibleScreen()
        return panel
    }
}

private final class LivePanel: NSPanel {
    init() {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 370, height: 230),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        level = .floating
        hidesOnDeactivate = false
        animationBehavior = .none
        becomesKeyOnlyIfNeeded = true
        isMovableByWindowBackground = true
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        isReleasedWhenClosed = false
    }

    func resizeContent(height: CGFloat) {
        let height = max(50, min(height, 500))
        guard abs(frame.height - height) > 1 else { return }
        var next = frame
        next.origin.y += next.height - height
        next.size.height = height
        setFrame(next, display: true)
        clampToVisibleScreen()
    }

    func clampToVisibleScreen() {
        guard let visible = (screen ?? NSScreen.main)?.visibleFrame else { return }
        var next = frame
        next.origin.x = max(visible.minX, min(next.origin.x, visible.maxX - next.width))
        next.origin.y = max(visible.minY, min(next.origin.y, visible.maxY - next.height))
        if next.origin != frame.origin { setFrameOrigin(next.origin) }
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}
