import SwiftUI

/// What the user asked, shown back exactly as they sent it — text in the bubble, pictures above it.
struct AgentUserMessageRow: View {
    let message: ACPTranscript.Message

    var body: some View {
        HStack {
            Spacer(minLength: Theme.Spacing.xxl)
            VStack(alignment: .trailing, spacing: Theme.Spacing.sm) {
                if !images.isEmpty {
                    HStack(spacing: Theme.Spacing.sm) {
                        ForEach(Array(images.enumerated()), id: \.offset) { _, image in
                            ChatImageThumbnail(image: image, edge: Theme.Size.chatImageThumb)
                        }
                    }
                }
                if !message.text.isEmpty {
                    Text(verbatim: message.text)
                        .textSelection(.enabled)
                        .padding(.horizontal, Theme.Spacing.xl)
                        .padding(.vertical, Theme.Spacing.md)
                        .background(
                            RoundedRectangle(cornerRadius: Theme.Radius.row, style: .continuous)
                                .fill(Theme.Colors.controlSurface)
                        )
                }
            }
        }
    }

    /// Elided media above the snapshot's limit carries empty data: no tile for a picture gone.
    private var images: [AIImage] {
        message.blocks.compactMap {
            guard case .image(let data, let mimeType) = $0, data.isEmpty == false,
                let decoded = Data(base64Encoded: data)
            else { return nil }
            return AIImage(data: decoded, mimeType: mimeType)
        }
    }
}
