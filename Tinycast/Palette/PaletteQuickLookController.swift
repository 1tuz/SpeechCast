import AppKit
import QuickLookUI

@MainActor
final class PaletteQuickLookController: NSObject {
    weak var settings: AppSettings?
    var draft: ((String) -> Void)?
    private var preview: PreviewWindow?
    var onKeyLost: (() -> Void)?
    private var item: PreviewItem?
    private var keyObserver: NotificationToken?

    var isVisible: Bool {
        preview?.isVisible == true
            || QLPreviewPanel.sharedPreviewPanelExists() && QLPreviewPanel.shared().isVisible
    }

    var acceptsControl: Bool { item != nil }

    func toggle(_ url: URL, title: String? = nil, files: [URL] = []) {
        if preview?.isVisible == true {
            close()
            return
        }
        guard let settings, usesPreview(url, settings: settings) else {
            showSystem(url, title: title)
            return
        }
        close()
        let candidates = files.filter { usesPreview($0, settings: settings) }
        let index = candidates.firstIndex(of: url)
        let window = PreviewWindow(
            files: index == nil ? [url] : candidates, index: index ?? 0, settings: settings)
        preview = window
        window.state.dismiss = { [weak self] in self?.close() }
        window.state.system = { [weak self] selected in
            self?.close()
            self?.showSystem(selected, title: title)
        }
        if settings.aiEnabled {
            window.state.ai = { [weak self] text in
                self?.close()
                self?.draft?(text)
            }
        }
        window.delegate = self
        observeKeyLoss(of: window)
        window.makeKeyAndOrderFront(nil)
    }

    private func usesPreview(_ url: URL, settings: AppSettings) -> Bool {
        let ext = url.pathExtension.lowercased()
        for rule in settings.previewOverrides.lowercased().split(separator: "\n").reversed() {
            let pair = rule.split(separator: "=")
            if pair.count == 2, pair[0] == ext { return pair[1] == "builtin" }
        }
        return settings.previewEnabled && PreviewFormat.resolve(url) != nil
    }

    private func showSystem(_ url: URL, title: String?) {
        guard !isVisible || item?.previewItemURL != url else {
            close()
            return
        }
        item = PreviewItem(url: url, title: title)
        guard let panel = QLPreviewPanel.shared() else { return }
        // Takes key as the palette does: macOS may refuse to activate an accessory app.
        panel.styleMask.insert(.nonactivatingPanel)
        if panel.isVisible { panel.reloadData() }
        panel.makeKeyAndOrderFront(nil)
    }

    func close() {
        if let preview { preview.close(); return }
        guard isVisible else { return }
        QLPreviewPanel.shared().orderOut(nil)
    }

    func beginControl(of panel: QLPreviewPanel) {
        panel.dataSource = self
        panel.delegate = self
        panel.level = .dialog
        panel.collectionBehavior.insert(.fullScreenAuxiliary)
        observeKeyLoss(of: panel)
    }

    func endControl(of panel: QLPreviewPanel) {
        panel.dataSource = nil
        panel.delegate = nil
        keyObserver = nil
        item = nil
    }

    /// Key moves between the palette and the panel, so only its leaving both is a click away.
    func noteKeyLost() {
        DispatchQueue.main.async { [weak self] in
            guard let self, isVisible, NSApp.keyWindow == nil else { return }
            onKeyLost?()
        }
    }

    private func observeKeyLoss(of panel: NSWindow) {
        let center = NotificationCenter.default
        let token = center.addObserver(
            forName: NSWindow.didResignKeyNotification, object: panel, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.noteKeyLost() }
        }
        keyObserver = NotificationToken(token, center: center)
    }
}

extension PaletteQuickLookController: @MainActor QLPreviewPanelDataSource {
    func numberOfPreviewItems(in panel: QLPreviewPanel?) -> Int { item == nil ? 0 : 1 }

    func previewPanel(_ panel: QLPreviewPanel?, previewItemAt index: Int) -> (any QLPreviewItem)? {
        item
    }
}

extension PaletteQuickLookController: @MainActor QLPreviewPanelDelegate {
    func previewPanel(_ panel: QLPreviewPanel?, handle event: NSEvent?) -> Bool {
        guard let event, event.type == .keyDown, event.modifierFlags.contains(.command),
            ASCIIKeyboardLayout.character(for: event)?.lowercased() == "y"
        else { return false }
        if !event.isARepeat { close() }
        return true
    }
}

private final class PreviewItem: NSObject, QLPreviewItem {
    let previewItemURL: URL?
    let previewItemTitle: String?

    init(url: URL, title: String?) {
        previewItemURL = url
        previewItemTitle = title
    }
}

extension PaletteQuickLookController: NSWindowDelegate {
    func windowWillClose(_ notification: Notification) {
        keyObserver = nil
        preview = nil
    }
}
