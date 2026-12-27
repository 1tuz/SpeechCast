import SwiftUI

/// The widget cards' shared faces, plain so offscreen renders can host them.

private struct WidgetProfileNameKey: EnvironmentKey {
    static let defaultValue: String? = nil
}

private struct WidgetSpanKey: EnvironmentKey {
    static let defaultValue: WidgetSpan = .compact
}

extension EnvironmentValues {
    @Entry var widgetHeader: WidgetHeader?
    @Entry var widgetItemLimit = Int.max

    var widgetProfileName: String? {
        get { self[WidgetProfileNameKey.self] }
        set { self[WidgetProfileNameKey.self] = newValue }
    }

    var widgetSpan: WidgetSpan {
        get { self[WidgetSpanKey.self] }
        set { self[WidgetSpanKey.self] = newValue }
    }
}

struct WidgetCardChrome<Content: View>: View {
    @Environment(\.metrics) private var metrics
    @Environment(\.widgetHeader) private var header
    @Environment(\.widgetProfileName) private var profileName
    var title: String
    var symbol: String
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: metrics.spacing.md) {
            HStack(spacing: metrics.spacing.sm) {
                let label = profileName.flatMap { $0.isEmpty ? nil : $0 } ?? title
                if header != .title {
                    SymbolImage(name: symbol, size: metrics.scaled(12), monochrome: true)
                        .accessibilityLabel(label)
                }
                if header != .icon {
                    Text(label).lineLimit(1)
                }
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
                .minimumScaleFactor(0.75)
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

extension KubernetesRolloutState {
    var widgetTone: WidgetStatusTone {
        switch self {
        case .ready: .success
        case .progressing: .pending
        case .error: .failure
        }
    }
}

extension AgentSessionState {
    /// Working reads as healthy; only the attention and danger states borrow the warm tones.
    var widgetTone: WidgetStatusTone {
        switch tone {
        case .idle: .neutral
        case .working: .success
        case .attention: .pending
        case .danger: .failure
        }
    }
}

/// The Kubernetes card's two facts: pod state, then rollout progress, each with a status word.
struct KubernetesRolloutFacts: View {
    @Environment(\.metrics) private var metrics
    let rollout: KubernetesRolloutState
    let replicas: (ready: Int, updated: Int, desired: Int)
    let podCounts: (ready: Int, pending: Int, error: Int)

    var body: some View {
        VStack(alignment: .leading, spacing: metrics.spacing.xs) {
            HStack(spacing: metrics.spacing.xs) {
                factLabel("Pods")
                KubernetesScale(counts: podCounts).frame(maxWidth: .infinity)
                Text("\(podCounts.ready)/\(podCounts.ready + podCounts.pending + podCounts.error) ready")
                    .foregroundStyle(podTone.color).lineLimit(1).fixedSize()
            }
            // Long translations drop the status word to its own line rather than truncate.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: metrics.spacing.xs) {
                    factLabel("Rollout")
                    updatedCount()
                    Spacer(minLength: 0)
                    statusWord()
                }
                HStack(alignment: .top, spacing: metrics.spacing.xs) {
                    factLabel("Rollout")
                    VStack(alignment: .leading, spacing: metrics.spacing.xxs) {
                        updatedCount()
                        statusWord()
                    }
                }
            }
        }
        .font(.caption2)
    }

    private func factLabel(_ title: LocalizedStringKey) -> some View {
        Text(title)
            .foregroundStyle(Theme.Colors.widgetSecondary)
            .frame(width: metrics.scaled(Theme.Widget.factLabelWidth), alignment: .leading)
            .lineLimit(1).minimumScaleFactor(0.75)
    }

    private func updatedCount() -> some View {
        Text("\(replicas.updated)/\(replicas.desired) updated")
            .foregroundStyle(Theme.Colors.widgetSecondary).lineLimit(1)
            .minimumScaleFactor(0.75)
    }

    private func statusWord() -> some View {
        WidgetStatus(message: rollout.title, active: rollout == .ready, tone: rollout.widgetTone)
    }

    private var podTone: WidgetStatusTone {
        if podCounts.error > 0 { return .failure }
        if podCounts.pending > 0 { return .pending }
        return .success
    }
}

struct KubernetesScale: View {
    let counts: (ready: Int, pending: Int, error: Int)

    var body: some View {
        let total = max(1, counts.ready + counts.pending + counts.error)
        let summary = [String(localized: "Ready"), String(localized: "Pending"), String(localized: "Error")]
        let values = [counts.ready, counts.pending, counts.error]
        let colors = [Theme.Widget.statusSuccess, Theme.Widget.statusPending, Theme.Widget.statusFailure]
        let description = values.indices.map { summary[$0] + " " + String(values[$0]) }.joined(separator: " · ")
        GeometryReader { proxy in
            HStack(spacing: 0) {
                ForEach(values.indices, id: \.self) { index in
                    colors[index].frame(width: proxy.size.width * CGFloat(values[index]) / CGFloat(total))
                }
            }
        }
        .frame(height: Theme.Spacing.xs)
        .background(Theme.Colors.textSecondary.opacity(0.15))
        .clipShape(Capsule())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(description)
        .help(description)
    }
}

/// One AI Sessions row drawn from the plain pick, so the card never reaches into a live session.
struct AgentSessionCardRow: View {
    @Environment(\.metrics) private var metrics
    let model: AgentWidgetModel

    var body: some View {
        VStack(alignment: .leading, spacing: metrics.spacing.xxs) {
            WidgetStatus(message: model.status, active: model.state.isBusy, tone: model.state.widgetTone)
            Text(verbatim: model.title).lineLimit(1)
            Text(verbatim: "\(model.harness) · \(model.project)")
                .foregroundStyle(Theme.Colors.widgetSecondary).lineLimit(1)
            if let activity = model.activity {
                Text(verbatim: activityLine(activity))
                    .foregroundStyle(Theme.Colors.widgetSecondary).lineLimit(1)
            }
            if let fraction = model.fraction {
                // The caption keeps the gauge from reading as task progress.
                HStack(spacing: metrics.spacing.xs) {
                    WidgetProgress(value: fraction)
                    Text("Context")
                        .foregroundStyle(Theme.Colors.widgetSecondary)
                    Text(verbatim: fraction.formatted(.percent.precision(.fractionLength(0))))
                        .foregroundStyle(Theme.Colors.widgetSecondary)
                }
            }
        }
        .font(.caption2)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func activityLine(_ activity: AgentActivity) -> String {
        guard let detail = activity.detail else { return activity.title }
        return activity.title + " · " + detail
    }
}

/// One AI Usage row: a plan window, a session's context, or one of the agent's quota meters.
struct AgentUsageCardRow: View {
    @Environment(\.metrics) private var metrics
    let title: String
    let caption: AgentWidgetModel.UsageRow.Caption
    let fraction: Double

    var body: some View {
        VStack(alignment: .leading, spacing: metrics.spacing.xxs) {
            Text(verbatim: title).lineLimit(1)
            HStack {
                Group {
                    switch caption {
                    case .label(let label): Text(verbatim: label)
                    case .reset(let date): Text(date, style: .relative)
                    }
                }
                .foregroundStyle(Theme.Colors.widgetSecondary).lineLimit(1)
                Spacer(minLength: 0)
                Text(verbatim: fraction.formatted(.percent.precision(.fractionLength(0))))
                    .foregroundStyle(Theme.Colors.widgetSecondary)
            }
            WidgetProgress(value: fraction)
        }
        .font(.caption2)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
