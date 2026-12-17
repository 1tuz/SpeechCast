import AppKit
import Observation

@MainActor
@Observable
final class OCRCaptureCoordinator {
    private(set) var text = ""
    private(set) var isCapturing = false
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var generation = 0
    private unowned let core: AppCore

    init(core: AppCore) { self.core = core }

    func capture() {
        guard !isCapturing else { return }
        generation += 1
        let current = generation
        let changeCount = NSPasteboard.general.changeCount
        isCapturing = true
        core.paletteCoordinator.hidePalette(restoreFocus: false)
        task = Task { [weak self] in
            do {
                let result = try await OCRCaptureService.captureText()
                guard !Task.isCancelled, let self, self.generation == current else { return }
                self.isCapturing = false
                self.task = nil
                guard let result else { return }
                guard !result.isEmpty else {
                    self.core.showMessage(String(localized: "No text found"), tone: .neutral)
                    return
                }
                self.text = result
                guard NSPasteboard.general.changeCount == changeCount else {
                    self.core.showMessage(String(localized: "Clipboard changed, text not copied"), tone: .neutral)
                    return
                }
                Paster.copyPlainText(result)
                self.core.showMessage(String(localized: "Copied text"))
            } catch {
                guard !Task.isCancelled, let self, self.generation == current else { return }
                self.isCapturing = false
                self.task = nil
                self.core.showMessage(String(localized: "Couldn’t read the text"), tone: .danger)
            }
        }
    }

    func cancel() {
        generation += 1
        task?.cancel()
        task = nil
        isCapturing = false
    }

    func openAI() {
        guard !text.isEmpty, core.settings.aiEnabled else { return }
        core.quickAICoordinator.show(draft: text)
    }
}
