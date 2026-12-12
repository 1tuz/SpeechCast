import AppKit
import Observation

@MainActor
@Observable
final class FileShelfCoordinator {
    let store: FileShelfStore
    var isCollapsed = false
    var isDropTargeted = false
    private let settings: AppSettings
    private let palette: PaletteCoordinator
    private let window: PaletteWindowController
    private unowned let core: AppCore
    private var sharePicker: NSSharingServicePicker?

    init(settings: AppSettings, palette: PaletteCoordinator, window: PaletteWindowController, core: AppCore) {
        self.settings = settings
        self.palette = palette
        self.window = window
        self.core = core
        store = FileShelfStore(
            fileURL: AppPaths.applicationSupport().appendingPathComponent("file-shelf.json"),
            savesContents: settings.fileShelfSavesContents)
    }

    var isVisible: Bool {
        settings.fileShelfEnabled
            && (!settings.fileShelfHidesWhenEmpty || !store.items.isEmpty || isDropTargeted)
    }

    func applySettings() {
        do {
            try store.setSavesContents(settings.fileShelfSavesContents)
            if settings.fileShelfEnabled { try store.load() }
        } catch { report(error) }
    }

    func add(_ urls: [URL]) {
        guard settings.fileShelfEnabled else { return }
        do { try store.add(urls) } catch { report(error) }
    }

    func remove(_ id: UUID) {
        do { try store.remove(id: id) } catch { report(error) }
    }

    func clear() {
        do { try store.clear() } catch { report(error) }
    }

    func preview(_ url: URL) { window.quickLook.toggle(url) }

    func share(_ url: URL) {
        guard let provider = NSItemProvider(contentsOf: url), let anchor = palette.anchorView else { return }
        let picker = NSSharingServicePicker(items: [provider])
        sharePicker = picker
        picker.show(
            relativeTo: CGRect(x: anchor.bounds.maxX, y: anchor.bounds.midY, width: 0, height: 0),
            of: anchor, preferredEdge: .maxX)
    }

    private func report(_ error: Error) {
        core.showMessage(error.localizedDescription, tone: .danger)
    }
}
