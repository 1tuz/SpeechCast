import AppKit
import CoreAudio
import Foundation
@preconcurrency import ApplicationServices

nonisolated enum VibeNowPlaying {
    enum Result {
        case track(VibeNowPlayingFields, playing: Bool)
        case needsAccessibility
        case metadataUnavailable
        case unavailable
    }

    static func capture() -> Result {
        let app = NSRunningApplication.runningApplications(
            withBundleIdentifier: "com.commonwealthrecordings.Vibe").first { !$0.isTerminated }
        let audio = outputActivity(pid: app?.processIdentifier)
        guard let app else { return audio.other ? .metadataUnavailable : .unavailable }
        guard audio.vibe || !audio.other else { return .metadataUnavailable }
        guard AXIsProcessTrusted() else { return .needsAccessibility }
        let application = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(application, 0.1)
        guard let windows = elements(kAXWindowsAttribute, of: application),
              let window = windows.first(where: { string(kAXIdentifierAttribute, of: $0) == "main_window" })
        else { return .metadataUnavailable }
        let deadline = ProcessInfo.processInfo.systemUptime + 0.6
        var pending: [(AXUIElement, Int)] = [(window, 0)]
        var labels: [String] = []
        var visited = 0
        while !pending.isEmpty, visited < 80, ProcessInfo.processInfo.systemUptime < deadline {
            let (element, depth) = pending.removeFirst()
            visited += 1
            AXUIElementSetMessagingTimeout(element, 0.1)
            let role = string(kAXRoleAttribute, of: element)
            if role == kAXScrollAreaRole as String || role == kAXTableRole as String { continue }
            if role == kAXStaticTextRole as String,
               let value = string(kAXValueAttribute, of: element) ?? string(kAXTitleAttribute, of: element),
               !value.isEmpty {
                labels.append(value)
                if let fields = VibeNowPlayingText.parse(labels) {
                    return .track(fields, playing: audio.vibe)
                }
            }
            guard depth < 5, let children = elements(kAXChildrenAttribute, of: element) else { continue }
            pending.append(contentsOf: children.prefix(30).map { ($0, depth + 1) })
        }
        return .metadataUnavailable
    }

    private static func string(_ attribute: String, of element: AXUIElement) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else { return nil }
        return value as? String
    }

    private static func elements(_ attribute: String, of element: AXUIElement) -> [AXUIElement]? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else { return nil }
        return value as? [AXUIElement]
    }

    private static func outputActivity(pid: pid_t?) -> (vibe: Bool, other: Bool) {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyProcessObjectList, mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        let system = AudioObjectID(kAudioObjectSystemObject)
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr,
              size <= 16_384 else { return (false, false) }
        var processes = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &processes) == noErr else {
            return (false, false)
        }
        var vibe = false
        var other = false
        for process in processes {
            var pidAddress = AudioObjectPropertyAddress(
                mSelector: kAudioProcessPropertyPID, mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain)
            var candidate: pid_t = 0
            var pidSize = UInt32(MemoryLayout<pid_t>.size)
            guard AudioObjectGetPropertyData(process, &pidAddress, 0, nil, &pidSize, &candidate) == noErr,
                  candidate > 0 else { continue }
            var outputAddress = AudioObjectPropertyAddress(
                mSelector: kAudioProcessPropertyIsRunningOutput, mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain)
            var active: UInt32 = 0
            var outputSize = UInt32(MemoryLayout<UInt32>.size)
            guard AudioObjectGetPropertyData(process, &outputAddress, 0, nil, &outputSize, &active) == noErr,
                  active != 0 else { continue }
            if candidate == pid { vibe = true } else { other = true }
        }
        return (vibe, other)
    }
}
