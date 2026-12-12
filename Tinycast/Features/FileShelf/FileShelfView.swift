import AppKit
import QuickLookThumbnailing
import SwiftUI
import UniformTypeIdentifiers

enum FileShelfGeometry {
    static func height(_ metrics: InterfaceMetrics, collapsed: Bool) -> CGFloat {
        metrics.scaled(collapsed ? 32 : 104)
    }
}

struct FileShelfView: View {
    @Environment(FileShelfCoordinator.self) private var shelf
    @Environment(\.metrics) private var metrics
    var isCompact: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: metrics.spacing.xs) {
            HStack {
                Button {
                    shelf.isCollapsed.toggle()
                } label: {
                    HStack(spacing: metrics.spacing.xs) {
                        SymbolImage(name: shelf.isCollapsed ? "chevron.right" : "chevron.down", size: 10)
                        Text("File Shelf")
                    }
                }
                .buttonStyle(.plain)
                Spacer()
                if !shelf.store.items.isEmpty {
                    Button("Clear shelf") { shelf.clear() }
                        .buttonStyle(.plain)
                }
            }
            .font(.caption)
            .foregroundStyle(Theme.Colors.textSecondary)
            if !shelf.isCollapsed {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: metrics.spacing.md) {
                        ForEach(shelf.store.items) { item in
                            FileShelfItemView(item: item)
                        }
                    }
                }
            }
        }
        .padding(.horizontal, metrics.spacing.xl)
        .padding(.vertical, metrics.spacing.xs)
        .frame(height: FileShelfGeometry.height(metrics, collapsed: shelf.isCollapsed), alignment: .top)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            let shape = RoundedRectangle(cornerRadius: metrics.radius.card, style: .continuous)
            if isCompact {
                Color.clear
                    .glassEffect(.clear, in: shape)
                    .overlay { shape.fill(Theme.Colors.panelScrim) }
                    .clipShape(shape)
            } else {
                shape.fill(Theme.Colors.cardFill)
            }
        }
    }

}

private struct FileShelfItemView: View {
    let item: FileShelfItem
    @Environment(FileShelfCoordinator.self) private var shelf
    @Environment(AppSettings.self) private var settings
    @Environment(\.metrics) private var metrics
    @State private var thumbnail: NSImage?

    var body: some View {
        VStack(spacing: metrics.spacing.xxs) {
            Image(nsImage: thumbnail ?? NSWorkspace.shared.icon(forFile: item.url.path))
                .resizable().scaledToFit()
                .frame(width: metrics.scaled(42), height: metrics.scaled(42))
            Text(item.url.lastPathComponent)
                .font(.caption2).lineLimit(1)
        }
        .frame(width: metrics.scaled(76))
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { NSWorkspace.shared.open(item.url) }
        .onDrag { NSItemProvider(object: item.url as NSURL) }
        .contextMenu {
            Button("Quick Look") { shelf.preview(item.url) }
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([item.url]) }
            Button("Share…") { shelf.share(item.url) }
            Button("Remove") { shelf.remove(item.id) }
        }
        .task(id: settings.fileShelfShowsThumbnails) {
            thumbnail = nil
            guard settings.fileShelfShowsThumbnails else { return }
            let request = QLThumbnailGenerator.Request(
                fileAt: item.url, size: CGSize(width: 84, height: 84), scale: 2,
                representationTypes: .thumbnail)
            let result = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request)
            guard !Task.isCancelled else { return }
            thumbnail = result?.nsImage
        }
    }
}
