import SwiftUI

/// The one composer control face AI Chat and the Agents window share: a bare label at rest, a
/// `controlSurface` fill under the pointer, and Send as the row's one strong mark.

/// The composers' shared Send disc, which becomes the Stop square while a reply is streaming.
/// The busy label travels with the surface: the Agents window stops a turn, chat stops a response.
struct ComposerSendButton: View {
    let isBusy: Bool
    let isEnabled: Bool
    var busyLabel: LocalizedStringResource = "Stop Response"
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: isBusy ? "stop.fill" : "arrow.up")
                .font(isBusy ? Theme.Typography.composerStop : Theme.Typography.composerSend)
                .contentTransition(.symbolEffect(.replace))
                .foregroundStyle(
                    isEnabled ? Theme.Colors.composerSendInk : Theme.Colors.textTertiary)
                .frame(width: Theme.Size.aiChatComposerControl, height: Theme.Size.aiChatComposerControl)
                .background(
                    Circle().fill(isEnabled ? Theme.Colors.composerSend : Theme.Colors.controlSurface)
                )
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .animation(.easeOut(duration: Theme.Duration.hover), value: isEnabled)
        .help(isBusy ? Text(busyLabel) : Text("Send  ↵"))
        .accessibilityLabel(isBusy ? Text(busyLabel) : Text("Send"))
    }
}

/// Shared with the Agents window's composer and header controls, which wear the same face.
struct ComposerControlLabel<Icon: View>: View {
    var title: String?
    var showsChevron = true
    @ViewBuilder let icon: Icon

    var body: some View {
        HStack(spacing: Theme.Spacing.sm) {
            if Icon.self != EmptyView.self {
                icon.frame(width: Theme.Size.aiChatComposerGlyph, height: Theme.Size.aiChatComposerGlyph)
            }
            if let title {
                Text(title)
                    .font(.callout)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            if showsChevron {
                Image(systemName: "chevron.down")
                    .font(Theme.Typography.disclosure)
                    .foregroundStyle(Theme.Colors.textTertiary)
            }
        }
        .foregroundStyle(Theme.Colors.textSecondary)
        .padding(.horizontal, title == nil && !showsChevron ? 0 : Theme.Spacing.md)
        .frame(minWidth: Theme.Size.aiChatComposerControl)
        .frame(height: Theme.Size.aiChatComposerControl)
        .contentShape(Rectangle())
        // One element: VoiceOver would otherwise read the mark and the chevron as menus of their own.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title ?? "")
    }
}

extension ComposerControlLabel where Icon == EmptyView {
    init(title: String) {
        self.init(title: title) { EmptyView() }
    }
}

struct ComposerSymbol: View {
    let name: String

    var body: some View {
        Image(systemName: name).font(Theme.Typography.composerSymbol)
    }
}

/// Bare at rest and filled under the pointer, so the row reads as one line until it is used.
struct ComposerControlChrome: ViewModifier {
    @State private var hovered = false

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.barControl, style: .continuous)
        content
            .background(shape.fill(hovered ? Theme.Colors.controlSurface : Color.clear))
            .contentShape(shape)
            .onHover { hovered = $0 }
            .animation(.easeOut(duration: Theme.Duration.hover), value: hovered)
    }
}

extension View {
    func composerControl() -> some View {
        modifier(ComposerControlChrome())
    }

    /// A stock menu with Tinycast's own face, so its hover and sizes match the rest of the row.
    func composerMenu() -> some View {
        menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .composerControl()
    }
}

/// The composers' context ring; the tint thresholds live here so both rows read the same.
struct ContextRing: View {
    let fill: Double

    init(fill: Double) {
        self.fill = min(max(fill, 0), 1)
    }

    static func tint(for fill: Double) -> Color {
        if fill >= 1 { return Theme.Colors.destructive }
        return fill >= 0.8 ? Theme.Colors.warning : Theme.Colors.textSecondary
    }

    var tint: Color { Self.tint(for: fill) }

    var body: some View {
        ZStack {
            Circle().stroke(Theme.Colors.border, lineWidth: Theme.Size.contextRingStroke)
            Circle()
                .trim(from: 0, to: fill)
                .stroke(tint, style: StrokeStyle(lineWidth: Theme.Size.contextRingStroke, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .frame(width: Theme.Size.chatContextGauge, height: Theme.Size.chatContextGauge)
    }
}
