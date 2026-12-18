import AppKit
import SwiftUI

enum WidgetStripGeometry {
    static func cardHeight(_ metrics: InterfaceMetrics) -> CGFloat { metrics.scaled(112) }
    static func inset(_ metrics: InterfaceMetrics) -> CGFloat { metrics.scaled(Theme.Widget.containerInset) }
    static func topGap(_ metrics: InterfaceMetrics) -> CGFloat { metrics.spacing.lg }
    static func totalHeight(_ metrics: InterfaceMetrics) -> CGFloat {
        topGap(metrics) + cardHeight(metrics) + inset(metrics) * 2
    }
}

struct WidgetCarousel: View {
    var isCollapsed: Bool
    var catalogRequest = 0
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
    private var widths: [CGFloat] { widgets.board.slots.map { width($0) } }
    private var canScroll: Bool { widgets.stripContent > widgets.stripViewport + 1 && widgets.stripViewport > 0 }
    private var height: CGFloat { WidgetStripGeometry.cardHeight(metrics) }

    var body: some View {
        Group {
            if widgets.board.slots.isEmpty {
                emptyState
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: gap) {
                        ForEach(widgets.board.slots) { slot in
                            WidgetFace(slot: slot, isExpanded: widgets.expandedID == slot.id) {
                                toggleExpansion(slot)
                            }
                                .frame(width: width(slot), height: height)
                                .id(slot.id)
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
                .frame(height: height)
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
        .frame(height: height)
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

    private func toggleExpansion(_ slot: WidgetSlot) {
        widgets.expandedID = widgets.expandedID == slot.id ? nil : slot.id
        guard widgets.expandedID == slot.id,
              let index = widgets.board.slots.firstIndex(where: { $0.id == slot.id }) else { return }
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

struct WidgetCardChrome<Content: View>: View {
    @Environment(\.metrics) private var metrics
    @Environment(\.widgetProfileName) private var profileName
    var title: String
    var symbol: String
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: metrics.spacing.md) {
            HStack(spacing: metrics.spacing.sm) {
                SymbolImage(name: symbol, size: metrics.scaled(12), monochrome: true)
                Text(profileName.flatMap { $0.isEmpty ? nil : $0 } ?? title)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .font(metrics.typography.keyCap)
            .foregroundStyle(Theme.Colors.widgetSecondary)
            content()
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .padding(.horizontal, metrics.scaled(Theme.Widget.horizontalPadding))
        .padding(.vertical, metrics.scaled(Theme.Widget.verticalPadding))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background {
            RoundedRectangle(cornerRadius: metrics.radius.card, style: .continuous)
                .fill(Theme.Widget.cardFill)
        }
        .clipShape(RoundedRectangle(cornerRadius: metrics.radius.card, style: .continuous))
    }
}

private struct WidgetProfileNameKey: EnvironmentKey {
    static let defaultValue: String? = nil
}

private struct WidgetSpanKey: EnvironmentKey {
    static let defaultValue: WidgetSpan = .compact
}

extension EnvironmentValues {
    var widgetProfileName: String? {
        get { self[WidgetProfileNameKey.self] }
        set { self[WidgetProfileNameKey.self] = newValue }
    }

    var widgetSpan: WidgetSpan {
        get { self[WidgetSpanKey.self] }
        set { self[WidgetSpanKey.self] = newValue }
    }
}

struct WidgetPrimaryValue: ViewModifier {
    @Environment(\.metrics) private var metrics

    func body(content: Content) -> some View {
        content
            .font(metrics.typography.markdownHeading1.weight(.medium).monospacedDigit())
            .lineLimit(1)
            .minimumScaleFactor(0.65)
    }
}

struct WidgetValue: View {
    @Environment(\.metrics) private var metrics
    var value: String
    var unit: String?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: metrics.spacing.xs) {
            Text(value).modifier(WidgetPrimaryValue())
            if let unit { Text(unit).font(metrics.typography.keyCap).foregroundStyle(Theme.Colors.textSecondary).lineLimit(1) }
        }
        .accessibilityElement(children: .combine)
    }
}

struct WidgetProgress: View {
    var value: Double
    var tint: Color = Theme.Colors.widgetSecondary

    var body: some View {
        GeometryReader { geometry in
            Capsule().fill(Theme.Colors.cardStroke)
            Capsule().fill(tint.opacity(0.65))
                .frame(width: geometry.size.width * min(1, max(0, value.isFinite ? value : 0)))
        }
        .frame(height: 3)
        .accessibilityLabel(Text("Progress"))
        .accessibilityValue(Text("\(Int(min(1, max(0, value.isFinite ? value : 0)) * 100))%"))
    }
}

enum WidgetStatusTone {
    case success, failure, pending, neutral

    var color: Color {
        switch self {
        case .success: Theme.Widget.statusSuccess
        case .failure: Theme.Widget.statusFailure
        case .pending: Theme.Widget.statusPending
        case .neutral: Theme.Colors.textTertiary
        }
    }
}

struct WidgetStatus: View {
    @Environment(\.metrics) private var metrics
    var message: String
    var active: Bool
    var tone: WidgetStatusTone?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: metrics.spacing.xs) {
            Circle().fill(tone?.color ?? (active ? Theme.Widget.statusSuccess : Theme.Colors.textTertiary))
                .frame(width: metrics.spacing.sm, height: metrics.spacing.sm)
                .accessibilityHidden(true)
            Text(message).font(metrics.typography.keyCap.weight(.medium)).lineLimit(2)
        }
        .accessibilityElement(children: .combine)
    }
}

struct WidgetState: View {
    @Environment(\.metrics) private var metrics
    var message: String
    var symbol: String?

    var body: some View {
        HStack(alignment: .top, spacing: metrics.spacing.xs) {
            if let symbol { SymbolImage(name: symbol, size: metrics.scaled(12), monochrome: true) }
            Text(message).lineLimit(3)
        }
        .font(metrics.typography.keyCap)
        .foregroundStyle(Theme.Colors.widgetSecondary)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct WidgetList<Content: View>: View {
    @Environment(\.metrics) private var metrics
    @Environment(\.widgetSpan) private var span
    @ViewBuilder var content: () -> Content

    var body: some View {
        Group {
            if span == .wide {
                LazyVGrid(
                    columns: Array(repeating: GridItem(.flexible(), spacing: metrics.spacing.sm), count: 2),
                    alignment: .leading, spacing: metrics.spacing.xs, content: content)
            } else {
                VStack(alignment: .leading, spacing: metrics.spacing.xs, content: content)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct WidgetToggle: View {
    var title: String
    @Binding var isOn: Bool

    var body: some View {
        Toggle(title, isOn: $isOn)
            .toggleStyle(.switch)
            .controlSize(.mini)
            .font(.caption)
    }
}

struct WidgetThumbnail: View {
    enum Size { case row, artwork }
    @Environment(\.metrics) private var metrics
    var url: URL?
    var size: Size
    var copyingWith: URL?
    @State private var image: NSImage?

    private var width: CGFloat { metrics.scaled(size == .row ? 36 : 42) }
    private var height: CGFloat { metrics.scaled(size == .row ? 16 : 42) }

    var body: some View {
        Group {
            if let image { Image(nsImage: image).resizable().scaledToFill() } else {
                SymbolImage(name: "photo", size: metrics.scaled(16))
            }
        }
        .frame(width: width, height: height)
        .clipShape(RoundedRectangle(cornerRadius: metrics.radius.thumbnail, style: .continuous))
        .task(id: url) {
            guard let url else { image = nil; return }
            image = await ImageThumbnail.loadAsync(url, maxPixel: width * 2, copyingWith: copyingWith)
        }
    }
}

struct WidgetCountdown: View {
    var date: Date

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { timeline in
            Group {
                if timeline.date < date { Text(date, style: .timer) } else { Text("00:00") }
            }
            .modifier(WidgetPrimaryValue())
        }
    }
}

struct WidgetSparkline: View {
    var samples: [Double]

    var body: some View {
        GeometryReader { geometry in
            let values = samples.filter(\.isFinite)
            if values.count > 1, let low = values.min(), let high = values.max() {
                Path { path in
                    for (index, value) in values.enumerated() {
                        let x = geometry.size.width * CGFloat(index) / CGFloat(values.count - 1)
                        let y = geometry.size.height * (1 - CGFloat((value - low) / max(high - low, 0.0001)))
                        if index == 0 { path.move(to: CGPoint(x: x, y: y)) } else {
                            path.addLine(to: CGPoint(x: x, y: y))
                        }
                    }
                }
                .stroke(Theme.Colors.widgetSecondary.opacity(0.75), style: StrokeStyle(lineWidth: 1.5, lineJoin: .round))
            }
        }
        .accessibilityHidden(true)
    }
}

struct WidgetActionStyle: ButtonStyle {
    @Environment(\.metrics) private var metrics
    @Environment(\.isEnabled) private var isEnabled
    @State private var hovering = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(metrics.typography.keyCap)
            .padding(.horizontal, metrics.spacing.xs)
            .background {
                RoundedRectangle(cornerRadius: metrics.radius.barControl, style: .continuous)
                    .fill(configuration.isPressed ? Theme.Colors.controlPressed
                          : hovering ? Theme.Colors.controlHover : .clear)
            }
            .opacity(isEnabled ? 1 : 0.4)
            .onHover { hovering = $0 }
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
