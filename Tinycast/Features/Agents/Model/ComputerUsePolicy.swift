import Foundation

enum ComputerUsePolicy {
    enum Action: Equatable, Sendable {
        case observe
        case actuate
    }

    // Peekaboo 4.9.12 MCP tool names; multi-action tools decide by their `action` argument.
    private static let actuatingTools: Set<String> = [
        "click", "type", "press", "drag", "scroll", "paste", "set_value", "action", "select_text", "agent",
        "browser",
    ]
    private static let observingTools: Set<String> = [
        "image", "see", "inspect_ui", "verify_state", "clipboard", "permissions", "sleep", "analyze", "capture",
    ]
    private static let multiActionTools: Set<String> = ["window", "app", "menu", "dialog", "space", "dock"]
    private static let observingActions: Set<String> = ["list", "inspect", "status", "get"]
    private static let actuatingVerbs: Set<String> = [
        "click", "tap", "type", "key", "press", "drag", "scroll", "swipe", "paste", "move", "launch", "open",
        "quit", "close", "input", "set", "write", "delete",
    ]
    private static let observingVerbs: Set<String> = [
        "screen", "shot", "capture", "image", "see", "list", "inspect", "read", "get", "status", "wait",
        "verify", "find", "search",
    ]

    /// Unknown tool names may control the Mac, so an unmatched name actuates.
    static func action(of call: ACPToolCall) -> Action {
        let name = (call.tool ?? call.title).lowercased()
        if actuatingTools.contains(name) { return .actuate }
        if observingTools.contains(name) { return .observe }
        if multiActionTools.contains(name) {
            if let action = call.rawInput?.objectValue?["arguments"]?.objectValue?["action"]?.stringValue {
                return observingActions.contains(action.lowercased()) ? .observe : .actuate
            }
            return .actuate
        }
        if actuatingVerbs.contains(where: name.hasPrefix) { return .actuate }
        if observingVerbs.contains(where: name.hasPrefix) { return .observe }
        return .actuate
    }

    /// The server match, a `<server>__tool`-style name token, or a `"<server>: "` title prefix.
    static func isComputerUse(_ call: ACPToolCall, server named: String) -> Bool {
        let server = named.lowercased()
        guard !server.isEmpty else { return false }
        if call.server?.lowercased() == server { return true }
        if let tool = call.tool?.lowercased() {
            for separator in ["__", "_", "-", ".", ":", "("] where tool.contains(server + separator) {
                return true
            }
        }
        return call.title.lowercased().hasPrefix(server + ": ")
    }
}
