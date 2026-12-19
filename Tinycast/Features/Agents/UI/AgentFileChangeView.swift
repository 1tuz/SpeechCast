import SwiftUI

/// One file a tool changed: old text struck, new text inserted-coloured.
struct AgentFileChangeView: View {
    let path: String
    let oldText: String?
    let newText: String

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            HStack(spacing: Theme.Spacing.sm) {
                // An edit, additions and deletions alike: a plus would lie about a deletion.
                Image(systemName: "pencil")
                    .font(.caption)
                    .foregroundStyle(Theme.Colors.textTertiary)
                Text(verbatim: path)
                    .font(.caption)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .foregroundStyle(Theme.Colors.textTertiary)
            }
            if let oldText {
                Text(verbatim: oldText)
                    .font(Theme.Typography.code)
                    .strikethrough()
                    .foregroundStyle(Theme.Colors.Syntax.deleted)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(Theme.Spacing.sm)
                    .background(
                        RoundedRectangle(cornerRadius: Theme.Radius.row, style: .continuous)
                            .fill(Theme.Colors.cardFill)
                    )
            }
            Text(verbatim: newText)
                .font(Theme.Typography.code)
                .foregroundStyle(Theme.Colors.Syntax.inserted)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(Theme.Spacing.sm)
                .background(
                    RoundedRectangle(cornerRadius: Theme.Radius.row, style: .continuous)
                        .fill(Theme.Colors.cardFill)
                )
        }
    }
}
