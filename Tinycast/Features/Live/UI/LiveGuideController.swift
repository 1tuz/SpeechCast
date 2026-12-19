import AppKit
import ApplicationServices
import SwiftUI

@MainActor
final class LiveGuideController {
    private var panel: NSPanel?
    private var hideTask: Task<Void, Never>?
    private var generation = UUID()

    func show(pid: Int32, label: String) async throws {
        hide()
        let token = generation
        guard pid > 0, !label.isEmpty, AXIsProcessTrusted() else { throw LiveFailure.accessibility }
        let bounds = try await Self.findTarget(pid: pid, label: label)
        try Task.checkCancellation()
        guard generation == token, NSRunningApplication(processIdentifier: pid) != nil,
            let primary = NSScreen.screens.first else { throw LiveFailure.accessibility }
        let frame = CGRect(x: bounds.minX, y: primary.frame.maxY - bounds.maxY,
                           width: bounds.width, height: bounds.height).insetBy(dx: -4, dy: -4)
        guard frame.width > 0, frame.height > 0,
            NSScreen.screens.contains(where: { $0.frame.contains(frame) }) else { throw LiveFailure.notFound }
        let panel = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .floating
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.contentView = NSHostingView(rootView: LiveGuideOutline())
        panel.orderFrontRegardless()
        self.panel = panel
        hideTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(5))
            guard !Task.isCancelled, self?.generation == token else { return }
            self?.hide()
        }
    }

    func hide() {
        generation = UUID()
        hideTask?.cancel()
        hideTask = nil
        panel?.close()
        panel = nil
    }

    @concurrent
    private static func findTarget(pid: Int32, label: String) async throws -> CGRect {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.5)
        var rawWindows: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &rawWindows) == .success,
            let windows = rawWindows as? [AXUIElement], windows.count == 1, let window = windows.first
        else { throw LiveFailure.ambiguous }
        var stack = [window]
        var matches: [CGRect] = []
        var visited = 0
        let roles: Set<String> = ["AXButton", "AXCheckBox", "AXRadioButton", "AXTextField", "AXTextArea",
                                  "AXPopUpButton", "AXComboBox", "AXSlider", "AXSwitch", "AXLink"]
        while let element = stack.popLast() {
            try Task.checkCancellation()
            visited += 1
            guard visited <= 2000 else { throw LiveFailure.ambiguous }
            AXUIElementSetMessagingTimeout(element, 0.5)
            let role = string(element, kAXRoleAttribute)
            if let role, roles.contains(role) {
                let subrole = string(element, kAXSubroleAttribute)
                if subrole != "AXSecureTextField" {
                    let title = string(element, kAXTitleAttribute)
                    let description = string(element, kAXDescriptionAttribute)
                    if title == label || description == label {
                        guard let bounds = rect(element) else { throw LiveFailure.notFound }
                        matches.append(bounds)
                        if matches.count > 1 { throw LiveFailure.ambiguous }
                    }
                }
            }
            var rawChildren: CFTypeRef?
            if AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &rawChildren) == .success,
               let children = rawChildren as? [AXUIElement] {
                stack.append(contentsOf: children)
            }
        }
        guard let match = matches.first else { throw LiveFailure.notFound }
        return match
    }

    /// An element that will not answer is skipped: one slow control must not hide the one being looked for.
    nonisolated private static func string(_ element: AXUIElement, _ attribute: String) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else { return nil }
        return value as? String
    }

    nonisolated private static func rect(_ element: AXUIElement) -> CGRect? {
        var position: CFTypeRef?
        var size: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXPositionAttribute as CFString, &position) == .success,
            AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &size) == .success,
            let position, let size, CFGetTypeID(position) == AXValueGetTypeID(),
            CFGetTypeID(size) == AXValueGetTypeID() else { return nil }
        var point = CGPoint.zero
        var dimensions = CGSize.zero
        guard AXValueGetValue(position as! AXValue, .cgPoint, &point),
            AXValueGetValue(size as! AXValue, .cgSize, &dimensions),
            point.x.isFinite, point.y.isFinite, dimensions.width.isFinite, dimensions.height.isFinite,
            dimensions.width > 0, dimensions.height > 0 else { return nil }
        return CGRect(origin: point, size: dimensions)
    }
}

private struct LiveGuideOutline: View {
    var body: some View {
        RoundedRectangle(cornerRadius: Theme.Radius.card)
            .strokeBorder(Theme.Colors.primaryAction, lineWidth: 3)
            .accessibilityHidden(true)
    }
}
