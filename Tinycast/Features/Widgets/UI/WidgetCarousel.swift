import AppKit
import SwiftUI

struct WidgetCarousel: View {
    @Environment(AppCore.self) private var core
    @Environment(WidgetCoordinator.self) private var widgets
    @Environment(\.metrics) private var metrics
    @State private var showCatalog = false

    private var unit: CGFloat { metrics.scaled(156) }
    private var gap: CGFloat { metrics.spacing.sm }
    private var height: CGFloat { metrics.scaled(84) }

    var body: some View {
        VStack(spacing: metrics.spacing.xs) {
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: gap) {
                    ForEach(widgets.board.slots) { slot in
                        WidgetFace(slot: slot)
                            .frame(width: width(slot.span), height: height)
                            .id(slot.id)
                    }
                    catalogButton
                }
                .scrollTargetLayout()
                .padding(.horizontal, metrics.spacing.md)
                .background(WidgetWheelBridge(unit: unit, gap: gap, restore: widgets.board.scrollOffset) { offset, viewport, content, persist in
                    widgets.noteStrip(offset: offset, viewport: viewport, content: content, persist: persist)
                })
            }
            .scrollTargetBehavior(.viewAligned)
            .frame(height: height)
            .mask { edgeFade }
            WidgetScrollHint()
                .padding(.horizontal, metrics.spacing.lg)
        }
        .padding(.bottom, metrics.spacing.xs)
        .contextMenu {
            Button(String(localized: "Widget Catalog")) { showCatalog = true }
            Button(
                widgets.board.enabled
                    ? String(localized: "Hide Widgets") : String(localized: "Show Widgets")
            ) {
                widgets.setEnabled(!widgets.board.enabled)
            }
        }
        .popover(isPresented: $showCatalog, arrowEdge: .bottom) {
            WidgetCatalogView()
                .frame(width: metrics.scaled(420), height: metrics.scaled(480))
        }
        .onAppear { widgets.noteScroll(widgets.board.scrollOffset) }
    }

    private func width(_ span: WidgetSpan) -> CGFloat {
        WidgetLayout.cardWidth(span: span, unit: unit, gap: gap)
    }

    private var catalogButton: some View {
        Button { showCatalog = true } label: {
            Image(systemName: "square.grid.2x2")
                .font(metrics.typography.bar)
                .foregroundStyle(Theme.Colors.textSecondary)
                .frame(width: metrics.scaled(36), height: height)
        }
        .buttonStyle(.plain)
        .help(String(localized: "Widgets"))
        .focusable(false)
    }

    private var edgeFade: some View {
        HStack(spacing: 0) {
            LinearGradient(colors: [.clear, .black], startPoint: .leading, endPoint: .trailing)
                .frame(width: metrics.spacing.xl)
            Rectangle()
            LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing)
                .frame(width: metrics.spacing.xl)
        }
    }
}

/// A hairline thumb. Hidden contrast when every card already fits.
struct WidgetScrollHint: View {
    @Environment(WidgetCoordinator.self) private var widgets

    var body: some View {
        GeometryReader { geo in
            let content = max(widgets.stripContent, 1)
            let viewport = max(widgets.stripViewport, 1)
            let travel = max(content - viewport, 1)
            let thumb = max(18, geo.size.width * min(1, viewport / content))
            let x = (geo.size.width - thumb) * min(1, max(0, widgets.stripOffset / travel))
            Capsule()
                .fill(Theme.Colors.textTertiary.opacity(content > viewport + 8 ? 0.7 : 0.2))
                .frame(width: thumb, height: 2)
                .offset(x: x)
        }
        .frame(height: 2)
        .accessibilityHidden(true)
    }
}

struct WidgetCardChrome<Content: View>: View {
    var title: String
    var symbol: String
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            HStack(spacing: Theme.Spacing.xs) {
                Image(systemName: symbol)
                Text(title)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(Theme.Colors.textSecondary)
            content()
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .padding(Theme.Spacing.sm)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background {
            RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                .fill(Theme.Colors.cardFill)
        }
        .overlay {
            RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                .stroke(Theme.Colors.cardStroke, lineWidth: 1)
        }
    }
}

/// Turns a vertical wheel into horizontal scrolling while the pointer is over the strip.
/// Local monitor only, and only after the pointer enters this view. No global tap.
struct WidgetWheelBridge: NSViewRepresentable {
    var unit: CGFloat
    var gap: CGFloat
    var restore: CGFloat
    var onMetrics: (CGFloat, CGFloat, CGFloat, Bool) -> Void

    func makeNSView(context: Context) -> WheelView {
        let view = WheelView()
        view.unit = unit
        view.gap = gap
        view.restore = restore
        view.onMetrics = onMetrics
        return view
    }

    func updateNSView(_ nsView: WheelView, context: Context) {
        nsView.unit = unit
        nsView.gap = gap
        nsView.restore = restore
        nsView.onMetrics = onMetrics
    }

    final class WheelView: NSView {
        var unit: CGFloat = 156
        var gap: CGFloat = 6
        var restore: CGFloat = 0
        var onMetrics: (CGFloat, CGFloat, CGFloat, Bool) -> Void = { _, _, _, _ in }
        private var didRestore = false
        private var monitor: Any?
        private var snapTimer: Timer?
        private var sampleTimer: Timer?

        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            trackingAreas.forEach(removeTrackingArea)
            addTrackingArea(NSTrackingArea(
                rect: bounds,
                options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
                owner: self))
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard window != nil, !didRestore else { return }
            didRestore = true
            DispatchQueue.main.async { [weak self] in self?.applyRestore() }
        }

        override func mouseEntered(with event: NSEvent) { install() }
        override func mouseExited(with event: NSEvent) { removeMonitor() }

        deinit { removeMonitor() }

        private func install() {
            guard monitor == nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
                self?.redirect(event) ?? event
            }
            sampleTimer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self, let scroll = self.enclosingScrollView else { return }
                    self.report(scroll, persist: false)
                }
            }
        }

        private func removeMonitor() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
            snapTimer?.invalidate()
            sampleTimer?.invalidate()
            sampleTimer = nil
        }

        private func redirect(_ event: NSEvent) -> NSEvent? {
            guard let scroll = enclosingScrollView, window === event.window else { return event }
            let point = scroll.convert(event.locationInWindow, from: nil)
            guard scroll.bounds.contains(point) else { return event }
            let vertical = abs(event.scrollingDeltaY) > abs(event.scrollingDeltaX)
            guard vertical, abs(event.scrollingDeltaY) > 0 else { return event }
            guard let document = scroll.documentView else { return event }
            let clip = scroll.contentView
            var origin = clip.bounds.origin
            let delta = event.hasPreciseScrollingDeltas ? event.scrollingDeltaY : event.scrollingDeltaY * 10
            origin.x -= delta
            let maxX = max(0, document.bounds.width - clip.bounds.width)
            origin.x = min(max(0, origin.x), maxX)
            clip.scroll(to: origin)
            scroll.reflectScrolledClipView(clip)
            report(scroll, persist: false)
            let ended = event.phase == .ended || event.momentumPhase == .ended
                || (event.phase == [] && event.momentumPhase == [])
            if ended { scheduleSnap(scroll) }
            return nil
        }

        private func scheduleSnap(_ scroll: NSScrollView) {
            snapTimer?.invalidate()
            snapTimer = Timer.scheduledTimer(withTimeInterval: 0.12, repeats: false) { [weak self, weak scroll] _ in
                MainActor.assumeIsolated {
                    guard let self, let scroll else { return }
                    self.snap(scroll)
                }
            }
        }

        private func applyRestore() {
            guard let scroll = enclosingScrollView else { return }
            let clip = scroll.contentView
            var origin = clip.bounds.origin
            origin.x = restore
            clip.scroll(to: origin)
            scroll.reflectScrolledClipView(clip)
            report(scroll, persist: true)
        }

        private func report(_ scroll: NSScrollView, persist: Bool) {
            guard let document = scroll.documentView else { return }
            let clip = scroll.contentView
            onMetrics(clip.bounds.origin.x, clip.bounds.width, document.bounds.width, persist)
        }

        private func snap(_ scroll: NSScrollView) {
            guard let document = scroll.documentView else { return }
            let clip = scroll.contentView
            let widths = document.subviews.compactMap { view -> CGFloat? in
                let width = view.bounds.width
                return width > 40 ? width : nil
            }
            let offset = WidgetLayout.snap(
                offset: clip.bounds.origin.x, widths: widths.isEmpty ? [unit] : widths,
                gap: gap, viewport: clip.bounds.width)
            var origin = clip.bounds.origin
            origin.x = offset
            onMetrics(offset, clip.bounds.width, document.bounds.width, true)
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.18
                clip.animator().setBoundsOrigin(origin)
                scroll.reflectScrolledClipView(clip)
            }
        }
    }
}
