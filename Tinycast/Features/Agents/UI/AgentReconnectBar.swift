import SwiftUI

/// The reconnect decision on Resume: which of the recorded grants to ask for again, in the window,
/// where plain controls are the native face. The resume action is handed in like the composer's;
/// the coordinator confirms Computer Use after the choice, never before.
struct AgentReconnectBar: View {
    let offer: AgentReconnectOffer
    /// The chosen servers and, when its toggle is on, the Computer Use backend.
    let onResume: (_ servers: [AgentMCPServer], _ computerUse: AgentMCPServer?) -> Void

    @State private var withdrawnServers: Set<UUID>
    @State private var computerUseOn: Bool

    init(offer: AgentReconnectOffer, withdrawnServers: Set<UUID> = [], computerUseOn: Bool = true,
         onResume: @escaping (_ servers: [AgentMCPServer], _ computerUse: AgentMCPServer?) -> Void) {
        self.offer = offer
        _withdrawnServers = State(initialValue: withdrawnServers)
        _computerUseOn = State(initialValue: computerUseOn)
        self.onResume = onResume
    }

    var body: some View {
        // Every candidate carries the toggles: the choice is the bar's whole point.
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Theme.Spacing.md) {
                question
                toggles
                Spacer(minLength: 0)
                buttons
            }
            VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                HStack(spacing: Theme.Spacing.md) {
                    question
                    Spacer(minLength: 0)
                }
                HStack(spacing: Theme.Spacing.sm) {
                    toggles
                    Spacer(minLength: 0)
                    buttons
                }
            }
            VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                HStack(spacing: Theme.Spacing.md) {
                    question
                    Spacer(minLength: 0)
                }
                HStack(spacing: Theme.Spacing.sm) {
                    toggles
                    Spacer(minLength: 0)
                }
                HStack(spacing: Theme.Spacing.sm) {
                    Spacer(minLength: 0)
                    buttons
                }
            }
        }
        .padding(Theme.Spacing.md)
        .background(
            RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                .fill(Theme.Colors.cardFill)
        )
        .overlay(
            RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                .strokeBorder(Theme.Colors.cardStroke, lineWidth: Theme.Size.hairline)
        )
    }

    private var question: some View {
        Text("This task used tools. Reconnect them?")
            .font(.callout)
            .foregroundStyle(Theme.Colors.textSecondary)
            .lineLimit(2)
    }

    private var toggles: some View {
        HStack(spacing: Theme.Spacing.md) {
            ForEach(offer.servers) { server in
                Toggle(isOn: Binding(
                    get: { !withdrawnServers.contains(server.id) },
                    set: { added in
                        if added { withdrawnServers.remove(server.id) }
                        else { withdrawnServers.insert(server.id) }
                    })) {
                    // Ideal width, so a candidate only fits when the names truly do.
                    Text(verbatim: server.name)
                        .fixedSize(horizontal: true, vertical: false)
                        .lineLimit(1)
                }
                .controlSize(.small)
                .help(server.command)
            }
            if let computerUse = offer.computerUse {
                Toggle(isOn: $computerUseOn) {
                    // The feature's own name: this toggle re-grants it, it does not report a call.
                    HStack(spacing: Theme.Spacing.md) {
                        Text(verbatim: computerUse.name)
                            .lineLimit(1)
                        Text("Computer Use")
                            .font(Theme.Typography.badge)
                            .foregroundStyle(Theme.Widget.statusPending)
                            .padding(.horizontal, Theme.Spacing.sm)
                            .padding(.vertical, Theme.Spacing.xxs)
                            .background(Capsule().fill(Theme.Colors.controlSurface))
                            .lineLimit(1)
                    }
                    .fixedSize(horizontal: true, vertical: false)
                }
                .controlSize(.small)
                .help(computerUse.command)
            }
        }
    }

    @ViewBuilder private var buttons: some View {
        Button("Resume Without Tools") {
            onResume([], nil)
        }
        .controlSize(.small)
        .buttonStyle(.bordered)
        Button("Resume") {
            onResume(offer.servers.filter { !withdrawnServers.contains($0.id) },
                     computerUseOn ? offer.computerUse : nil)
        }
        .controlSize(.small)
        .buttonStyle(.borderedProminent)
        .tint(Theme.Colors.primaryAction)
    }
}
