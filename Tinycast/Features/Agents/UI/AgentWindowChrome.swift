import AppKit

/// The Agents window's toolbar and chords; it lives exactly as long as the window does.
@MainActor
final class AgentWindowChrome: NSObject, WindowChrome, NSToolbarDelegate {
    static let windowIdentifier = NSUserInterfaceItemIdentifier("SpeechCastAgentsWindow")
    private static let sidebar = NSToolbarItem.Identifier("AgentsToggleSidebar")
    private static let newTask = NSToolbarItem.Identifier("AgentsNewTask")
    private static let actions = NSToolbarItem.Identifier("AgentsActions")

    private let coordinator: AgentCoordinator
    private weak var window: NSWindow?
    private var keyMonitor: Any?
    private let actionsButton: NSButton

    init(coordinator: AgentCoordinator) {
        self.coordinator = coordinator
        actionsButton = NSButton(
            image: NSImage(
                systemSymbolName: "gearshape",
                accessibilityDescription: String(localized: "Agents"))
                ?? NSImage(),
            target: nil, action: nil)
        super.init()
        actionsButton.bezelStyle = .toolbar
        actionsButton.target = self
        actionsButton.action = #selector(showActions)
    }

    isolated deinit {
        if window != nil { coordinator.cancelDictation() }
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
    }

    // MARK: - WindowChrome

    func install(in window: NSWindow) {
        self.window = window
        window.identifier = Self.windowIdentifier
        window.titleVisibility = .visible
        window.toolbarStyle = .unified
        window.titlebarSeparatorStyle = .none
        // The system's own toolbar band, as every document window has: content scrolls beneath it.
        window.titlebarAppearsTransparent = false
        // Dragging across a transcript selects text; it must never move the window.
        window.isMovableByWindowBackground = false

        let toolbar = NSToolbar(identifier: "SpeechCastAgentsToolbar")
        toolbar.delegate = self
        toolbar.displayMode = .iconOnly
        toolbar.allowsUserCustomization = false
        toolbar.allowsDisplayModeCustomization = false
        window.toolbar = toolbar

        installKeyMonitor()
    }

    // MARK: - NSToolbarDelegate

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [.flexibleSpace, Self.sidebar, .space, Self.newTask, .sidebarTrackingSeparator, .flexibleSpace, Self.actions]
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbarDefaultItemIdentifiers(toolbar)
    }

    func toolbar(
        _ toolbar: NSToolbar, itemForItemIdentifier identifier: NSToolbarItem.Identifier,
        willBeInsertedIntoToolbar flag: Bool
    ) -> NSToolbarItem? {
        switch identifier {
        case Self.sidebar:
            return button(
                identifier, symbol: "sidebar.left", label: String(localized: "Sidebar"),
                toolTip: String(localized: "Show or Hide Sidebar  ⌘B"),
                action: #selector(toggleSidebar))
        case Self.newTask:
            return button(
                identifier, symbol: "square.and.pencil", label: String(localized: "New Task"),
                toolTip: String(localized: "New Task  ⌘N"),
                action: #selector(newTaskAction))
        case Self.actions:
            let item = NSToolbarItem(itemIdentifier: identifier)
            item.view = actionsButton
            item.label = String(localized: "Agents")
            return item
        default:
            return nil
        }
    }

    private func button(
        _ identifier: NSToolbarItem.Identifier, symbol: String, label: String, toolTip: String,
        action: Selector
    ) -> NSToolbarItem {
        let item = NSToolbarItem(itemIdentifier: identifier)
        item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        item.label = label
        item.toolTip = toolTip
        item.target = self
        item.action = action
        return item
    }

    // MARK: - Actions

    @objc private func newTaskAction() {
        coordinator.selection = nil
    }

    @objc private func toggleSidebar() {
        (window?.contentViewController as? NSSplitViewController)?.toggleSidebar(nil)
    }

    @objc private func showActions() {
        menu().popUp(
            positioning: nil,
            at: NSPoint(x: 0, y: actionsButton.bounds.maxY + Theme.Spacing.xs),
            in: actionsButton)
    }

    /// Window level only: a session's own actions stay on its header and its sidebar row.
    private func menu() -> NSMenu {
        let menu = NSMenu()
        menu.addItem(ClosureMenuItem(String(localized: "SpeechCast Live"), symbol: "waveform.circle.fill") {
            self.coordinator.toggleLive()
        })
        if let session = coordinator.selected, session.isRunning {
            menu.addItem(
                ClosureMenuItem(String(localized: "Stop"), symbol: "stop.fill", key: ".") {
                    self.coordinator.cancel(session)
                })
            menu.addItem(.separator())
        }
        menu.addItem(
            ClosureMenuItem(
                String(localized: "Agents Settings"), symbol: "slider.horizontal.3",
                key: ",", modifiers: [.command, .option]
            ) {
                self.coordinator.showSettings()
            })
        return menu
    }

    // MARK: - Keys

    /// The Actions menu's chords work with it closed too, so the window claims them before AppKit.
    private func installKeyMonitor() {
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, let window = self.window, event.window === window, window.isKeyWindow,
                !event.isARepeat
            else { return event }
            return self.handle(event) ? nil : event
        }
    }

    private func handle(_ event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
        let key = (ASCIIKeyboardLayout.character(for: event) ?? event.charactersIgnoringModifiers)?
            .lowercased()
        switch (modifiers, key) {
        case ([.command], "b"):
            toggleSidebar()
        case ([.command], "n"):
            coordinator.selection = nil
        case ([.command], "."):
            if let session = coordinator.selected, session.isRunning { coordinator.cancel(session) }
        case ([.command, .option], ","):
            coordinator.showSettings()
        default:
            return false
        }
        return true
    }
}
