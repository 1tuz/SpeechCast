import AppKit
import Carbon.HIToolbox

@main
@MainActor
struct HotKeyDispatchTests {
    static var failures = 0
    static var checks = 0

    static func check(_ name: String, _ value: Bool) {
        checks += 1
        if !value { failures += 1; print("FAIL \(name)") }
    }

    static func main() {
        for includesShift in [false, true] { dispatch(includesShift: includesShift) }
        allowance()
        crossProcess()
        externalConflicts()
        holdKeys()
        print("\(checks) dispatch checks; \(failures) failures")
        if failures > 0 { exit(1) }
    }

    static func externalConflicts() {
        let domain = "tinycast.hotkey-dispatch-test.\(UUID())"
        let defaults = UserDefaults(suiteName: domain)!
        defer { defaults.removePersistentDomain(forName: domain) }
        let manager = HotKeyManager(defaults: defaults)
        let center = HotKeyCenter.current!
        let shortcut = KeyShortcut(carbonKeyCode: kVK_Space, carbonModifiers: cmdKey)
        let binding = HotKeyBinding.combo(shortcut)
        center.reservedShortcuts.insert(shortcut)
        check(
            "onboarding rejects an external combination",
            manager.conflictOwner(of: binding, excluding: .togglePalette, includingExternal: true) != nil)
        check(
            "existing recorders retain their local conflict policy",
            manager.conflictOwner(of: binding, excluding: .togglePalette) == nil)
        let action = HotKeyAction.command(.sample)
        manager.setBinding(binding, for: action)
        check(
            "a known Tinycast owner takes precedence",
            manager.conflictOwner(of: binding, excluding: .togglePalette, includingExternal: true)
                == manager.displayName(of: action))
        manager.setBinding(nil, for: action)
        center.reservedShortcuts.remove(shortcut)
        check(
            "onboarding can offer the combination again when it is cleared",
            manager.conflictOwner(of: binding, excluding: .togglePalette, includingExternal: true) == nil)
        manager.startListening(for: .togglePalette)
        check("onboarding's listener reports its action", manager.recordingAction == .togglePalette)
        manager.recordingAction = nil
        check("clearing the action ends the listener", manager.recordingAction == nil)
    }

    static func dispatch(includesShift: Bool) {
        let domain = "tinycast.hotkey-dispatch-test.\(UUID())"
        let defaults = UserDefaults(suiteName: domain)!
        defer { defaults.removePersistentDomain(forName: domain) }
        let manager = HotKeyManager(defaults: defaults)
        let center = HotKeyCenter.current!
        manager.activate()
        var commands = 0
        var palette = 0
        manager.onRunCommand = { _ in commands += 1 }
        manager.onTogglePalette = { palette += 1 }
        let chord = KeyShortcut.hyperChord(includesShift: includesShift)
        let hyper = KeyShortcut(
            carbonKeyCode: kVK_ANSI_G, carbonModifiers: KeyShortcut.carbonModifiers(from: chord))
        let control = KeyShortcut(carbonKeyCode: kVK_ANSI_G, carbonModifiers: controlKey)
        let action = HotKeyAction.command(.sample)
        manager.setBinding(.combo(hyper), for: action)
        let normal = center.entries[action.defaultsKey]!
        normal.onKeyDown(0)
        check("normal command dispatches", commands == 1)
        manager.setSecureInputEquivalents(includesShift: includesShift)
        let id = "secureInputEquivalent." + action.defaultsKey
        let secure = center.entries[id]!
        secure.onKeyDown(CGEventFlags.maskControl.rawValue | 1)
        secure.onKeyUp?()
        check("Left Control cannot invoke Hyper", commands == 1)
        secure.onKeyDown(CGEventFlags.maskControl.rawValue)
        secure.onKeyUp?()
        check("missing side identity cannot invoke Hyper", commands == 1)
        secure.onKeyDown(CGEventFlags.maskControl.rawValue | 0x2000)
        secure.onKeyUp?()
        check("Right Control dispatches Hyper", commands == 2)
        secure.onKeyDown(CGEventFlags.maskControl.rawValue | 0x2001)
        secure.onKeyUp?()
        check("both Controls keep the reserved Right Control route", commands == 3)
        manager.setBinding(.combo(control), for: .togglePalette)
        check(
            "shared Control combination has one registration",
            center.entries.values.filter { $0.shortcut == control }.count == 1)
        let shared = center.entries[id]!
        shared.onKeyDown(CGEventFlags.maskControl.rawValue | 1)
        shared.onKeyUp?()
        check(
            "Left Control retains its ordinary Tinycast binding",
            palette == 1 && commands == 3)
        shared.onKeyDown(CGEventFlags.maskControl.rawValue | 0x2000)
        shared.onKeyUp?()
        check(
            "Right Control selects Hyper rather than ordinary binding",
            palette == 1 && commands == 4)
        shared.onKeyDown(CGEventFlags.maskControl.rawValue | 0x2000)
        manager.recordingAction = .togglePalette
        manager.recordingAction = nil
        let resumed = center.entries[id]!
        let beforeResume = commands
        resumed.onKeyDown(CGEventFlags.maskControl.rawValue | 1)
        resumed.onKeyUp?()
        check("recording clears the previous Hyper press route", commands == beforeResume && palette == 2)
        resumed.onKeyDown(CGEventFlags.maskControl.rawValue | 0x2000)
        manager.setSecureInputEquivalents(includesShift: nil)
        check("leaving Secure Input removes equivalent", center.entries[id] == nil)
        check(
            "leaving Secure Input restores ordinary registration",
            center.entries[HotKeyAction.togglePalette.defaultsKey]?.shortcut == control)
        manager.setSecureInputEquivalents(includesShift: includesShift)
        manager.setBinding(nil, for: action)
        check("unbinding removes equivalent", center.entries[id] == nil)
        check(
            "unbinding preserves ordinary Control registration",
            center.entries[HotKeyAction.togglePalette.defaultsKey]?.shortcut == control)
        manager.setBinding(.combo(hyper), for: action)
        manager.setBinding(nil, for: .togglePalette)
        check(
            "deleting ordinary binding preserves Hyper equivalent",
            center.entries[id]?.shortcut == control
                && center.entries[HotKeyAction.togglePalette.defaultsKey] == nil)
        manager.setSecureInputEquivalents(includesShift: nil)
        manager.setBinding(.combo(control), for: action)
        manager.setBinding(.combo(hyper), for: .togglePalette)
        manager.setSecureInputEquivalents(includesShift: includesShift)
        let swappedID = "secureInputEquivalent." + HotKeyAction.togglePalette.defaultsKey
        let swapped = center.entries[swappedID]!
        let beforeCommand = commands
        swapped.onKeyDown(CGEventFlags.maskControl.rawValue | 1)
        swapped.onKeyUp?()
        check(
            "ordinary Control command uses the shared registration",
            commands == beforeCommand + 1)
        swapped.onKeyDown(CGEventFlags.maskControl.rawValue | 0x2000)
        swapped.onKeyUp?()
        check(
            "Hyper selects the other action in a shared registration",
            palette == 3 && commands == beforeCommand + 1)
    }

    /// The fork's voice keys report both edges and stay out of the Secure Input equivalents.
    static func holdKeys() {
        let domain = "tinycast.hold-key-test.\(UUID())"
        let defaults = UserDefaults(suiteName: domain)!
        defer { defaults.removePersistentDomain(forName: domain) }
        let manager = HotKeyManager(defaults: defaults)
        let center = HotKeyCenter.current!
        manager.activate()
        var downs = 0
        var ups = 0
        manager.onVoiceAskKeyDown = { downs += 1 }
        manager.onVoiceAskKeyUp = { ups += 1 }
        let chord = KeyShortcut.hyperChord(includesShift: false)
        let hyper = KeyShortcut(
            carbonKeyCode: kVK_ANSI_H, carbonModifiers: KeyShortcut.carbonModifiers(from: chord))
        manager.setBinding(.combo(hyper), for: .voiceAsk)
        let key = HotKeyAction.voiceAsk
        let entry = center.entries[key.defaultsKey]!
        entry.onKeyDown(0)
        entry.onKeyUp?()
        check("a voice hold reports both edges", downs == 1 && ups == 1)
        manager.setSecureInputEquivalents(includesShift: false)
        check(
            "a hold key gets no Secure Input equivalent",
            center.entries["secureInputEquivalent." + key.defaultsKey] == nil)
        manager.setSecureInputEquivalents(includesShift: nil)
    }

    static func allowance() {
        let domain = "tinycast.hotkey-allowance-test.\(UUID())"
        let defaults = UserDefaults(suiteName: domain)!
        defer { defaults.removePersistentDomain(forName: domain) }
        let manager = HotKeyManager(defaults: defaults)
        let center = HotKeyCenter.current!
        var refused: Set<HotKeyAction> = []
        manager.allowsAction = { !refused.contains($0) }
        manager.activate()
        let actions: [HotKeyAction] = [
            .command(.sample), .customCommand(id: UUID()), .windowCommand(id: .sample),
            .windowLayout(id: UUID()), .windowRoom(id: UUID()), .customWindowSize(id: UUID()),
            .quicklink(id: UUID()), .quickAction(id: UUID()), .appleShortcut(id: UUID()),
            .snippet(id: "sample"), .extensionCommand(entryID: "sample"), .dictation
        ]
        for (offset, action) in actions.enumerated() {
            let shortcut = KeyShortcut(carbonKeyCode: kVK_F1 + offset, carbonModifiers: cmdKey)
            manager.setBinding(.combo(shortcut), for: action)
        }
        func registered(_ action: HotKeyAction) -> Bool { center.entries[action.defaultsKey] != nil }
        check("allowed actions register", actions.allSatisfy(registered))
        refused = Set(actions)
        manager.applyAllowance()
        check("refused actions unregister", !actions.contains(where: registered))
        let late = HotKeyAction.quicklink(id: UUID())
        refused.insert(late)
        manager.setBinding(.combo(KeyShortcut(carbonKeyCode: kVK_ANSI_Q, carbonModifiers: cmdKey)), for: late)
        check("binding a refused action leaves it unregistered", !registered(late))
        refused = []
        manager.applyAllowance()
        check("re-allowed actions register again", (actions + [late]).allSatisfy(registered))

        let chord = KeyShortcut.hyperChord(includesShift: false)
        let hyper = KeyShortcut(
            carbonKeyCode: kVK_ANSI_H, carbonModifiers: KeyShortcut.carbonModifiers(from: chord))
        let windowCommand = HotKeyAction.windowCommand(id: .sample)
        let equivalentID = "secureInputEquivalent." + windowCommand.defaultsKey
        manager.setBinding(.combo(hyper), for: windowCommand)
        refused = [windowCommand]
        manager.applyAllowance()
        manager.setSecureInputEquivalents(includesShift: false)
        check("refused action gets no Secure Input equivalent", center.entries[equivalentID] == nil)
        refused = []
        manager.applyAllowance()
        check("re-allowed action gets its Secure Input equivalent", center.entries[equivalentID] != nil)

        let snippet = HotKeyAction.snippet(id: "sample")
        let relaunched = HotKeyManager(defaults: defaults)
        let relaunchedCenter = HotKeyCenter.current!
        var snippetsLoaded = false
        relaunched.allowsAction = { $0 != snippet || snippetsLoaded }
        relaunched.load(
            customCommandIDs: [], quicklinkIDs: [], windowLayoutIDs: [], windowRoomIDs: [],
            customWindowSizeIDs: [], quickActionIDs: [])
        check("a loaded manager registers nothing", relaunchedCenter.entries.isEmpty)
        relaunched.activate()
        check("snippet waits at launch", relaunchedCenter.entries[snippet.defaultsKey] == nil)
        snippetsLoaded = true
        relaunched.applyAllowance()
        check("snippet registers once loaded", relaunchedCenter.entries[snippet.defaultsKey] != nil)
    }
    /// Settings edits bindings in another process; the main app adopts them and pauses for it.
    static func crossProcess() {
        let domain = "tinycast.hotkey-cross-process-test.\(UUID())"
        let defaults = UserDefaults(suiteName: domain)!
        defer { defaults.removePersistentDomain(forName: domain) }
        let editor = HotKeyManager(defaults: defaults)
        let editorCenter = HotKeyCenter.current!
        let combo = KeyShortcut(carbonKeyCode: kVK_ANSI_K, carbonModifiers: cmdKey | optionKey)
        let action = HotKeyAction.customCommand(id: UUID())
        editor.setBinding(.combo(combo), for: action)
        check("an editing role never registers", editorCenter.entries.isEmpty)

        let mainApp = HotKeyManager(defaults: defaults)
        let center = HotKeyCenter.current!
        mainApp.activate()
        check("an untouched store adopts nothing", center.entries[action.defaultsKey] == nil)
        mainApp.reloadBindings()
        check("a binding stored elsewhere registers", center.entries[action.defaultsKey] != nil)
        let revision = mainApp.revision
        mainApp.reloadBindings()
        check("an equal reload changes nothing", mainApp.revision == revision)
        editor.setBinding(nil, for: action)
        mainApp.reloadBindings()
        check("a binding removed elsewhere unregisters", center.entries[action.defaultsKey] == nil)

        let anotherID = UUID()
        let anotherAction = HotKeyAction.customCommand(id: anotherID)
        var requestedEdit: (HotKeyAction, HotKeyBinding?)?
        editor.onBindingEdit = { requestedEdit = ($0, $1) }
        editor.setBinding(.combo(combo), for: action)
        check(
            "the editing role sends an action without writing a shared binding",
            requestedEdit?.0 == action && requestedEdit?.1 == .combo(combo)
                && defaults.object(forKey: action.defaultsKey) == nil)
        if let (action, binding) = requestedEdit { mainApp.setBinding(binding, for: action) }
        mainApp.setBinding(.doubleTap(.shift), for: anotherAction)
        editor.reloadBindings()
        editor.setBinding(nil, for: action)
        if let (action, binding) = requestedEdit { mainApp.setBinding(binding, for: action) }
        check(
            "removing one binding through its owner preserves the other item index",
            mainApp.binding(for: action) == nil && mainApp.boundCustomCommandIDs == [anotherID])

        mainApp.isRecordingInSettings = true
        check("recording in Settings pauses the engines", center.isPaused)
        mainApp.isRecordingInSettings = false
        check("ending it resumes them", !center.isPaused)
    }
}
