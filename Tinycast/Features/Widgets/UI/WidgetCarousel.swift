import AppKit
import SwiftUI

enum WidgetStripGeometry {
    static func cardHeight(_ metrics: InterfaceMetrics) -> CGFloat { metrics.scaled(112) }
    static func inset(_ metrics: InterfaceMetrics) -> CGFloat { metrics.spacing.md }
    static func topGap(_ metrics: InterfaceMetrics) -> CGFloat { metrics.spacing.lg }
    static func totalHeight(_ metrics: InterfaceMetrics) -> CGFloat {
        topGap(metrics) + cardHeight(metrics) + inset(metrics) * 2
    }
}

struct WidgetCarousel: View {
    var isCollapsed: Bool
    @Environment(AppCore.self) private var core
    @Environment(WidgetCoordinator.self) private var widgets
    @Environment(\.metrics) private var metrics
    @State private var showCatalog = false

    private var unit: CGFloat { (metrics.size.panelWidth - metrics.spacing.md * 2 - gap * 3) / 4 }
    private var gap: CGFloat { metrics.spacing.sm }
    private var height: CGFloat { WidgetStripGeometry.cardHeight(metrics) }

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: gap) {
                    ForEach(widgets.board.slots) { slot in
                        WidgetFace(slot: slot)
                            .frame(width: width(slot.span), height: height)
                            .id(slot.id)
                    }
                }
                .scrollTargetLayout()
                .padding(.horizontal, metrics.spacing.md)
                .background {
                    WidgetWheelBridge(
                        widths: widgets.board.slots.map { width($0.span) }, gap: gap, inset: metrics.spacing.md,
                        restore: widgets.board.scrollOffset
                    ) { offset, viewport, content, persist in
                        widgets.noteStrip(offset: offset, viewport: viewport, content: content, persist: persist)
                    }
                }
            }
            .scrollTargetBehavior(.viewAligned)
            .frame(height: height)
            .mask { edgeFade }
            .padding(.vertical, WidgetStripGeometry.inset(metrics))
            .background {
                let shape = RoundedRectangle(cornerRadius: metrics.radius.panel, style: .continuous)
                if isCollapsed {
                    Color.clear
                        .glassEffect(.clear, in: shape)
                        .overlay { shape.fill(Theme.Colors.widgetStripScrim) }
                } else {
                    shape.fill(Theme.Colors.cardFill)
                }
            }
        .padding(.top, WidgetStripGeometry.topGap(metrics))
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

    private var edgeFade: some View {
        HStack(spacing: 0) {
            LinearGradient(
                colors: [widgets.stripOffset > 1 ? .clear : .black, .black],
                startPoint: .leading, endPoint: .trailing)
                .frame(width: metrics.spacing.xl)
            Rectangle()
            LinearGradient(
                colors: [.black, widgets.stripOffset + widgets.stripViewport < widgets.stripContent - 1
                    ? .clear : .black],
                startPoint: .leading, endPoint: .trailing)
                .frame(width: metrics.spacing.xl)
        }
    }
}

struct WidgetCardChrome<Content: View>: View {
    @Environment(\.metrics) private var metrics
    var title: String
    var symbol: String
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: metrics.spacing.md) {
            HStack(spacing: metrics.spacing.sm) {
                SymbolImage(name: symbol, size: metrics.scaled(12), monochrome: true)
                Text(title)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .font(metrics.typography.keyCap)
            .foregroundStyle(Theme.Colors.widgetSecondary)
            content()
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .padding(metrics.spacing.lg)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background {
            RoundedRectangle(cornerRadius: metrics.radius.card, style: .continuous)
                .fill(Theme.Colors.cardFill)
        }
        .clipShape(RoundedRectangle(cornerRadius: metrics.radius.card, style: .continuous))
    }
}

private struct WidgetSpanKey: EnvironmentKey {
    static let defaultValue: WidgetSpan = .compact
}

extension EnvironmentValues {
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
    var tint: Color = .accentColor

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

struct WidgetStatus: View {
    @Environment(\.metrics) private var metrics
    var message: String
    var active: Bool

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: metrics.spacing.xs) {
            Circle().fill(active ? Color.green.opacity(0.7) : Theme.Colors.textTertiary)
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
                .stroke(Color.accentColor.opacity(0.75), style: StrokeStyle(lineWidth: 1.5, lineJoin: .round))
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
struct WidgetWheelBridge: NSViewRepresentable {
    var widths: [CGFloat]
    var gap: CGFloat
    var inset: CGFloat
    var restore: CGFloat
    var onMetrics: (CGFloat, CGFloat, CGFloat, Bool) -> Void

    func makeNSView(context: Context) -> WheelView {
        let view = WheelView()
        view.widths = widths
        view.gap = gap
        view.inset = inset
        view.restore = restore
        view.onMetrics = onMetrics
        return view
    }

    func updateNSView(_ nsView: WheelView, context: Context) {
        nsView.widths = widths
        nsView.gap = gap
        nsView.inset = inset
        nsView.restore = restore
        nsView.onMetrics = onMetrics
    }

    final class WheelView: NSView {
        var widths: [CGFloat] = []
        var gap: CGFloat = 6
        var inset: CGFloat = 0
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

        isolated deinit { removeMonitor() }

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
