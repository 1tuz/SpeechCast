import AppKit
import SwiftUI

enum WidgetStripGeometry {
    static func cardHeight(_ metrics: InterfaceMetrics) -> CGFloat { metrics.scaled(112) }
    static func inset(_ metrics: InterfaceMetrics) -> CGFloat { metrics.scaled(Theme.Widget.containerInset) }
    static func topGap(_ metrics: InterfaceMetrics) -> CGFloat { metrics.spacing.lg }
    static func totalHeight(_ metrics: InterfaceMetrics, rows: Int = 1) -> CGFloat {
        topGap(metrics) + cardHeight(metrics) * CGFloat(rows)
            + metrics.scaled(Theme.Widget.cardGap) * CGFloat(rows - 1) + inset(metrics) * 2
    }
}

struct WidgetCarousel: View {
    var isCollapsed: Bool
    var catalogRequest = 0
    var selectedID: String?
    var expansionRequest = 0
    @Environment(AppCore.self) private var core
    @Environment(WidgetCoordinator.self) private var widgets
    @Environment(\.metrics) private var metrics
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showCatalog = false
    @State private var navigationRevision = 0
    @State private var navigationTarget: CGFloat = 0

    private var navigationWidth: CGFloat { metrics.scaled(Theme.Widget.navigationWidth) }
    private var horizontalInset: CGFloat {
        metrics.scaled(Theme.Widget.containerInset)
    }
    private var unit: CGFloat { (metrics.size.panelWidth - horizontalInset * 2 - gap * 3) / 4 }
    private var gap: CGFloat { metrics.scaled(Theme.Widget.cardGap) }
    private var rows: Int { min(2, max(1, widgets.board.rowCount)) }
    private var columns: [[WidgetSlot]] {
        let slots = widgets.displayedSlots
        return stride(from: 0, to: slots.count, by: rows).map { Array(slots[$0..<min($0 + rows, slots.count)]) }
    }
    private var widths: [CGFloat] { columns.map { $0.map { width($0) }.max() ?? 0 } }
    private var canScroll: Bool { widgets.stripContent > widgets.stripViewport + 1 && widgets.stripViewport > 0 }
    private var height: CGFloat { WidgetStripGeometry.cardHeight(metrics) }
    private var stripHeight: CGFloat { height * CGFloat(rows) + gap * CGFloat(rows - 1) }

    var body: some View {
        Group {
            if widgets.displayedSlots.isEmpty {
                emptyState
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: gap) {
                        ForEach(Array(columns.enumerated()), id: \.offset) { index, column in
                            VStack(alignment: .leading, spacing: gap) {
                                ForEach(column) { slot in
                                    WidgetFace(slot: slot, isExpanded: widgets.expandedID == slot.id) {
                                        toggleExpansion(slot)
                                    }
                                    .frame(width: width(slot), height: height)
                                    .overlay {
                                        if selectedID == slot.id {
                                            RoundedRectangle(cornerRadius: metrics.radius.panel, style: .continuous)
                                                .strokeBorder(Theme.Colors.textSecondary, lineWidth: 2)
                                                .allowsHitTesting(false)
                                        }
                                    }
                                    .overlay(alignment: .trailing) { resizeHandle(slot) }
                                }
                                if column.count < rows { Spacer(minLength: 0) }
                            }
                            .frame(width: widths[index], height: stripHeight, alignment: .topLeading)
                            .id(index)
                        }
                    }
                    .scrollTargetLayout()
                    .background {
                        WidgetWheelBridge(
                            widths: widths, gap: gap, inset: 0,
                            vertical: (widgets.board.scrollDirection ?? .horizontal) == .vertical,
                            restore: widgets.board.scrollOffset, navigationRevision: navigationRevision,
                            navigationTarget: navigationTarget
                        ) { offset, viewport, content, persist in
                            widgets.noteStrip(offset: offset, viewport: viewport, content: content, persist: persist)
                        }
                    }
                }
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.22), value: widgets.expandedID)
                .scrollTargetBehavior(.viewAligned)
                .frame(height: stripHeight)
                .padding(.horizontal, horizontalInset)
                .padding(.vertical, WidgetStripGeometry.inset(metrics))
                .overlay {
                    if canScroll {
                        HStack {
                            navigationButton(forward: false)
                            Spacer(minLength: 0)
                            navigationButton(forward: true)
                        }
                    }
                }
                .background { stripBackground }
            }
        }
        .padding(.top, WidgetStripGeometry.topGap(metrics))
        .overlay(alignment: .top) {
            Color.clear
                .frame(height: WidgetStripGeometry.topGap(metrics))
                .contentShape(Rectangle())
                .contextMenu {
                    Button(String(localized: "Widget Catalog")) { showCatalog = true }
                    Button(
                        (widgets.board.enabled || core.palette.showWidgetsForSession)
                            ? String(localized: "Hide Widgets") : String(localized: "Show Widgets")
                    ) {
                        let enabled = !(widgets.board.enabled || core.palette.showWidgetsForSession)
                        core.palette.showWidgetsForSession = false
                        widgets.setEnabled(enabled)
                    }
                }
        }
        .popover(isPresented: $showCatalog, arrowEdge: .bottom) {
            WidgetCatalogView(onDismiss: { showCatalog = false })
                .frame(width: metrics.scaled(420), height: metrics.scaled(480))
        }
        .onAppear { widgets.noteScroll(widgets.board.scrollOffset) }
        .onChange(of: catalogRequest) { showCatalog = true }
        .onChange(of: expansionRequest) {
            if let slot = widgets.displayedSlots.first(where: { $0.id == selectedID }) { toggleExpansion(slot) }
        }
        .onChange(of: selectedID) {
            guard let index = columns.firstIndex(where: { $0.contains(where: { $0.id == selectedID }) }) else { return }
            let start = widths.prefix(index).reduce(0, +) + gap * CGFloat(index)
            let end = start + widths[index]
            if start < widgets.stripOffset || end > widgets.stripOffset + widgets.stripViewport {
                navigationTarget = start < widgets.stripOffset ? start : max(0, end - widgets.stripViewport)
                navigationRevision += 1
            }
        }
    }

    @ViewBuilder private var stripBackground: some View {
        let shape = RoundedRectangle(cornerRadius: metrics.radius.panel, style: .continuous)
        if isCollapsed {
            Color.clear
                .glassEffect(.clear, in: shape)
                .overlay { shape.fill(Theme.Colors.panelScrim) }
                .clipShape(shape)
        } else {
            shape.fill(Theme.Colors.cardFill)
        }
    }

    /// The strip keeps its height with no cards, so the launcher does not jump when one arrives.
    private var emptyState: some View {
        WidgetCardChrome(title: String(localized: "Widgets"), symbol: "square.grid.2x2") {
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                Text("No widgets yet.")
                    .font(metrics.typography.keyCap)
                    .foregroundStyle(Theme.Colors.textTertiary)
                Button("Add Widget") { showCatalog = true }
                    .buttonStyle(WidgetActionStyle())
            }
        }
        .frame(height: stripHeight)
        .padding(.horizontal, horizontalInset)
        .padding(.vertical, WidgetStripGeometry.inset(metrics))
        .background { stripBackground }
    }

    private func navigationButton(forward: Bool) -> some View {
        let enabled = forward
            ? widgets.stripOffset + widgets.stripViewport < widgets.stripContent - 1
            : widgets.stripOffset > 1
        return Button {
            navigationTarget = WidgetLayout.step(
                offset: widgets.stripOffset, widths: widths, gap: gap,
                viewport: widgets.stripViewport, inset: 0, forward: forward)
            navigationRevision += 1
        } label: {
            Image(systemName: (widgets.board.scrollDirection ?? .horizontal) == .vertical
                ? (forward ? "chevron.down" : "chevron.up")
                : (forward ? "chevron.right" : "chevron.left"))
                .font(.system(size: metrics.scaled(Theme.Widget.navigationSymbol), weight: .semibold))
                .frame(width: navigationWidth, height: metrics.scaled(Theme.Widget.navigationHeight))
                .contentShape(Rectangle())
        }
        .buttonStyle(WidgetNavigationStyle())
        .disabled(!enabled)
        .help(forward ? String(localized: "Next") : String(localized: "Back"))
        .accessibilityLabel(forward ? Text("Next") : Text("Back"))
    }

    private func width(_ slot: WidgetSlot) -> CGFloat {
        WidgetLayout.width(of: slot, expanded: widgets.expandedID == slot.id, unit: unit, gap: gap)
    }

    private func resizeHandle(_ slot: WidgetSlot) -> some View {
        Capsule()
            .fill(Theme.Colors.textSecondary.opacity(0.55))
            .frame(width: metrics.scaled(3), height: metrics.scaled(20))
            .frame(width: metrics.scaled(14), height: height)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 8).onEnded { value in
                guard abs(value.translation.width) > unit / 3 else { return }
                widgets.setSpan(slot.id, span: value.translation.width > 0 ? .wide : .compact)
            })
    }

    private func toggleExpansion(_ slot: WidgetSlot) {
        widgets.expandedID = widgets.expandedID == slot.id ? nil : slot.id
        guard widgets.expandedID == slot.id,
              let index = columns.firstIndex(where: { $0.contains(where: { $0.id == slot.id }) }) else { return }
        let start = widths.prefix(index).reduce(0, +) + gap * CGFloat(index)
        let end = start + widths[index]
        let target = start < widgets.stripOffset ? start : max(0, end - widgets.stripViewport)
        if start < widgets.stripOffset || end > widgets.stripOffset + widgets.stripViewport {
            DispatchQueue.main.asyncAfter(deadline: .now() + (reduceMotion ? 0 : 0.24)) {
                guard widgets.expandedID == slot.id else { return }
                navigationTarget = target
                navigationRevision += 1
            }
        }
    }
}

/// Turns a vertical wheel into horizontal scrolling while the pointer is over the strip.
/// Local monitor only, and only after the pointer enters this view. No global tap.
private struct WidgetNavigationStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @State private var hovering = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(Theme.Colors.textPrimary.opacity(
                !isEnabled ? 0.22 : configuration.isPressed || hovering ? 1 : 0.55))
            .onHover { hovering = $0 }
    }
}

struct WidgetWheelBridge: NSViewRepresentable {
    var widths: [CGFloat]
    var gap: CGFloat
    var inset: CGFloat
    var vertical: Bool
    var restore: CGFloat
    var navigationRevision: Int
    var navigationTarget: CGFloat
    var onMetrics: (CGFloat, CGFloat, CGFloat, Bool) -> Void

    func makeNSView(context: Context) -> WheelView {
        let view = WheelView()
        view.widths = widths
        view.gap = gap
        view.inset = inset
        view.vertical = vertical
        view.restore = restore
        view.onMetrics = onMetrics
        return view
    }

    func updateNSView(_ nsView: WheelView, context: Context) {
        nsView.widths = widths
        nsView.gap = gap
        nsView.inset = inset
        nsView.vertical = vertical
        nsView.restore = restore
        nsView.onMetrics = onMetrics
        if nsView.navigationRevision != navigationRevision {
            nsView.navigationRevision = navigationRevision
            let target = navigationTarget
            DispatchQueue.main.async { nsView.navigate(to: target) }
        }
    }

    final class WheelView: NSView {
        var widths: [CGFloat] = []
        var gap: CGFloat = 6
        var inset: CGFloat = 0
        var vertical = false
        var restore: CGFloat = 0
        var navigationRevision = 0
        var onMetrics: (CGFloat, CGFloat, CGFloat, Bool) -> Void = { _, _, _, _ in }
        private var didRestore = false
        private var monitor: Any?
        private var snapTimer: Timer?
        private var sampleTimer: Timer?
        private var persistTimer: Timer?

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

        isolated deinit {
            removeMonitor()
            NotificationCenter.default.removeObserver(self)
        }

        private func install() {
            guard monitor == nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
                guard let self else { return event }
                return self.redirect(event)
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
            // Nested vertical content, such as a log viewer, owns its own wheel events.
            var hit = scroll.contentView.hitTest(point)
            while let view = hit, view !== scroll {
                if view is NSScrollView { return event }
                hit = view.superview
            }
            let vertical = abs(event.scrollingDeltaY) > abs(event.scrollingDeltaX)
            guard self.vertical, vertical, abs(event.scrollingDeltaY) > 0 else { return event }
            snapTimer?.invalidate()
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
            clip.postsBoundsChangedNotifications = true
            NotificationCenter.default.addObserver(
                self, selector: #selector(boundsChanged), name: NSView.boundsDidChangeNotification, object: clip)
            if let document = scroll.documentView {
                document.postsFrameChangedNotifications = true
                NotificationCenter.default.addObserver(
                    self, selector: #selector(boundsChanged), name: NSView.frameDidChangeNotification, object: document)
            }
            var origin = clip.bounds.origin
            origin.x = restore
            clip.scroll(to: origin)
            scroll.reflectScrolledClipView(clip)
            report(scroll, persist: true)
        }

        @objc private func boundsChanged() {
            guard let scroll = enclosingScrollView else { return }
            DispatchQueue.main.async { [weak self, weak scroll] in
                guard let self, let scroll else { return }
                self.report(scroll, persist: false)
                self.persistTimer?.invalidate()
                self.persistTimer = Timer.scheduledTimer(withTimeInterval: 0.3, repeats: false) { [weak self, weak scroll] _ in
                    MainActor.assumeIsolated {
                        guard let self, let scroll else { return }
                        self.report(scroll, persist: true)
                    }
                }
            }
        }

        func navigate(to offset: CGFloat) {
            guard let scroll = enclosingScrollView, let document = scroll.documentView else { return }
            snapTimer?.invalidate()
            let clip = scroll.contentView
            let origin = NSPoint(x: min(max(0, offset), max(0, document.bounds.width - clip.bounds.width)),
                                 y: clip.bounds.origin.y)
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.18
                clip.animator().setBoundsOrigin(origin)
                scroll.reflectScrolledClipView(clip)
            }
        }

        private func report(_ scroll: NSScrollView, persist: Bool) {
            guard let document = scroll.documentView else { return }
            let clip = scroll.contentView
            onMetrics(clip.bounds.origin.x, clip.bounds.width, document.bounds.width, persist)
        }

        private func snap(_ scroll: NSScrollView) {
            guard let document = scroll.documentView else { return }
            let clip = scroll.contentView
            let offset = WidgetLayout.snap(
                offset: clip.bounds.origin.x, widths: widths,
                gap: gap, viewport: clip.bounds.width, inset: inset)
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
