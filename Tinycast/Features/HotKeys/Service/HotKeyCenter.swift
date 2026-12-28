import Carbon.HIToolbox

@MainActor
private func hotKeyCarbonEventHandler(
    _: EventHandlerCallRef?, event: EventRef?, userData: UnsafeMutableRawPointer?
) -> OSStatus {
    guard let event, let userData else { return OSStatus(eventNotHandledErr) }
    var hotKeyID = EventHotKeyID()
    let error = GetEventParameter(
        event,
        UInt32(kEventParamDirectObject),
        UInt32(typeEventHotKeyID),
        nil,
        MemoryLayout<EventHotKeyID>.size,
        nil,
        &hotKeyID
    )
    guard error == noErr else { return error }
    let center = Unmanaged<HotKeyCenter>.fromOpaque(userData).takeUnretainedValue()
    let kind = GetEventKind(event)
    let flagsRaw = CopyEventCGEvent(event)?.takeRetainedValue().flags.rawValue ?? 0
    return center.handle(hotKeyID, kind: kind, flagsRaw: flagsRaw)
}

/// The Carbon layer only; which shortcuts exist is `HotKeyManager`'s business.
@MainActor
final class HotKeyCenter {
    private struct Entry {
        let shortcut: KeyShortcut
        let onKeyDown: (UInt64) -> Void
        let onKeyUp: (() -> Void)?
        let onKeyCancel: (() -> Void)?
        let carbonID: UInt32
        var ref: EventHotKeyRef?
        var isPressed = false
    }

    private var entries: [String: Entry] = [:]
    private var idToKey: [UInt32: String] = [:]
    private var nextCarbonID: UInt32 = 0
    private var eventHandler: EventHandlerRef?
    private let signature: OSType = 0x5459_4354  // FourCC "TYCT"

    /// While true every hotkey is soft-unregistered, so a recorder can capture combos.
    var isPaused = false {
        didSet {
            guard isPaused != oldValue else { return }
            for key in Array(entries.keys) {
                if isPaused { deactivate(key) } else { activate(key) }
            }
        }
    }

    /// Registers `shortcut` under `id`, dropping any previous one so no combo leaks.
    func register(
        id: String, shortcut: KeyShortcut, onKeyDown: @escaping (UInt64) -> Void,
        onKeyUp: (() -> Void)? = nil, onKeyCancel: (() -> Void)? = nil
    ) {
        unregister(id: id)
        nextCarbonID += 1
        entries[id] = Entry(
            shortcut: shortcut, onKeyDown: onKeyDown, onKeyUp: onKeyUp, onKeyCancel: onKeyCancel,
            carbonID: nextCarbonID, ref: nil)
        idToKey[nextCarbonID] = id
        if !isPaused { activate(id) }
    }

    func unregister(id: String) {
        guard var entry = entries.removeValue(forKey: id) else { return }
        let cancel = entry.isPressed ? (entry.onKeyCancel ?? entry.onKeyUp) : nil
        entry.isPressed = false
        if let ref = entry.ref { UnregisterEventHotKey(ref) }
        idToKey.removeValue(forKey: entry.carbonID)
        cancel?()
    }

    static func systemShortcuts() -> Set<KeyShortcut> {
        var symbolicHotKeys: Unmanaged<CFArray>?
        guard CopySymbolicHotKeys(&symbolicHotKeys) == noErr,
              let hotKeys = symbolicHotKeys?.takeRetainedValue() as? [[String: Any]] else { return [] }
        return Set(hotKeys.compactMap { row -> KeyShortcut? in
            guard row[kHISymbolicHotKeyEnabled] as? Bool == true,
                  let code = row[kHISymbolicHotKeyCode] as? Int, code >= 0, code < 128,
                  let modifiers = row[kHISymbolicHotKeyModifiers] as? Int else { return nil }
            let shortcut = KeyShortcut(carbonKeyCode: code, carbonModifiers: modifiers)
            return shortcut.carbonModifiers == modifiers ? shortcut : nil
        })
    }

    func isReservedOutsideApp(_ shortcut: KeyShortcut) -> Bool {
        if Self.systemShortcuts().contains(shortcut) { return true }

        // A second registration in this process would look like an external conflict.
        let ownID = entries.first { $0.value.shortcut == shortcut && $0.value.ref != nil }?.key
        if let ownID { deactivate(ownID) }
        defer { if let ownID { activate(ownID) } }

        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(
            UInt32(shortcut.carbonKeyCode), UInt32(shortcut.carbonModifiers),
            EventHotKeyID(signature: signature, id: 0), GetEventDispatcherTarget(),
            UInt32(kEventHotKeyExclusive), &ref)
        if let ref { UnregisterEventHotKey(ref) }
        return status == eventHotKeyExistsErr
    }

    private func activate(_ id: String) {
        guard var entry = entries[id], entry.ref == nil else { return }
        installEventHandlerIfNeeded()
        var ref: EventHotKeyRef?
        let error = RegisterEventHotKey(
            UInt32(entry.shortcut.carbonKeyCode),
            UInt32(entry.shortcut.carbonModifiers),
            EventHotKeyID(signature: signature, id: entry.carbonID),
            GetEventDispatcherTarget(),
            0,
            &ref
        )
        // Another app may own the combo; the binding stays visible but doesn't fire.
        guard error == noErr, let ref else {
            NSLog("Tinycast: could not register hotkey for %@ (OSStatus %d)", id, error)
            return
        }
        entry.ref = ref
        entries[id] = entry
    }

    private func deactivate(_ id: String) {
        guard var entry = entries[id] else { return }
        if let ref = entry.ref { UnregisterEventHotKey(ref) }
        entry.ref = nil
        let cancel = entry.isPressed ? (entry.onKeyCancel ?? entry.onKeyUp) : nil
        entry.isPressed = false
        entries[id] = entry
        cancel?()
    }

    private func installEventHandlerIfNeeded() {
        guard eventHandler == nil, let dispatcher = GetEventDispatcherTarget() else { return }
        var eventTypes = [
            EventTypeSpec(
                eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)),
            EventTypeSpec(
                eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased))
        ]
        InstallEventHandler(
            dispatcher,
            { @MainActor call, event, userData in
                hotKeyCarbonEventHandler(call, event: event, userData: userData)
            },
            eventTypes.count,
            &eventTypes,
            Unmanaged.passUnretained(self).toOpaque(),
            &eventHandler
        )
    }

    fileprivate func handle(_ hotKeyID: EventHotKeyID, kind: UInt32, flagsRaw: UInt64) -> OSStatus {
        guard
            hotKeyID.signature == signature,
            let key = idToKey[hotKeyID.id],
            var entry = entries[key]
        else { return OSStatus(eventNotHandledErr) }
        if kind == kEventHotKeyPressed {
            if entry.onKeyUp != nil {
                guard !entry.isPressed else { return noErr }
                entry.isPressed = true
                entries[key] = entry
            }
            entry.onKeyDown(flagsRaw)
        } else if kind == kEventHotKeyReleased {
            guard let onKeyUp = entry.onKeyUp else { return OSStatus(eventNotHandledErr) }
            guard entry.isPressed else { return noErr }
            entry.isPressed = false
            entries[key] = entry
            onKeyUp()
        } else {
            return OSStatus(eventNotHandledErr)
        }
        return noErr
    }
}
