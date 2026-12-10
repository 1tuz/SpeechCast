import Foundation

enum CommandID: String, CaseIterable, Codable, Sendable {
    case sample
    var name: String { rawValue }
    var hotKeyAction: HotKeyAction? { .command(self) }
}
struct SystemAction {
    enum ID: String, CaseIterable, Codable, Sendable { case sample }
    let name: String
}
enum SystemActionCatalog {
    static func action(id: SystemAction.ID) -> SystemAction { SystemAction(name: id.rawValue) }
}
struct WindowCommand {
    enum ID: String, CaseIterable, Codable, Sendable {
        case sample, moveLeft = "move-left", moveRight = "move-right"
        case moveUp = "move-up", moveDown = "move-down"
    }
    let name: String
}
enum WindowCommandCatalog {
    static func command(id: WindowCommand.ID) -> WindowCommand? { WindowCommand(name: id.rawValue) }
}
enum StoredSnippet { typealias ID = String }
@MainActor
enum AppLauncher {
    static func toggle(bundleID: String) {}
    static func openSettingsPane(bundleID: String) {}
}
@MainActor
final class ModifierTapMonitor {
    var isPaused = false
    var onTrigger: ((HotKeyBinding) -> Void)?
    func start() {}
    func update(bound: Set<HotKeyBinding>) {}
}
@MainActor
final class ShortcutCaptureSession {
    enum Mode: Equatable { case field, live }
    func start(action: HotKeyAction, mode: Mode, hotKeys: HotKeyManager) {}
    func stop() {}
}
@MainActor
final class HotKeyCenter {
    final class Entry {
        let shortcut: KeyShortcut
        let onKeyDown: (UInt64) -> Void
        let onKeyUp: (() -> Void)?
        let onKeyCancel: (() -> Void)?

        var isPressed = false

        init(shortcut: KeyShortcut, onKeyDown: @escaping (UInt64) -> Void, onKeyUp: (() -> Void)?, onKeyCancel: (() -> Void)?) {
            self.shortcut = shortcut
            self.onKeyDown = onKeyDown
            self.onKeyUp = onKeyUp
            self.onKeyCancel = onKeyCancel
        }

        func press(flags: UInt64 = 0) {
            guard !isPressed else { return }
            isPressed = true
            onKeyDown(flags)
        }

        func release() {
            guard isPressed else { return }
            isPressed = false
            onKeyUp?()
        }

        func cancel() {
            guard isPressed else { return }
            isPressed = false
            (onKeyCancel ?? onKeyUp)?()
        }
    }
    static weak var current: HotKeyCenter?
    var entries: [String: Entry] = [:]
    var reservedShortcuts: Set<KeyShortcut> = []
    var isPaused = false {
        didSet {
            guard isPaused, !oldValue else { return }
            for entry in entries.values { entry.cancel() }
        }
    }
    init() { Self.current = self }
    func register(
        id: String, shortcut: KeyShortcut, onKeyDown: @escaping (UInt64) -> Void,
        onKeyUp: (() -> Void)? = nil, onKeyCancel: (() -> Void)? = nil
    ) {
        entries[id] = Entry(shortcut: shortcut, onKeyDown: onKeyDown, onKeyUp: onKeyUp, onKeyCancel: onKeyCancel)
    }
    func unregister(id: String) { entries.removeValue(forKey: id)?.cancel() }
    func isReservedOutsideApp(_ shortcut: KeyShortcut) -> Bool { reservedShortcuts.contains(shortcut) }
}
