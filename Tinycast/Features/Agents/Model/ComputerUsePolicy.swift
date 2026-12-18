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

    /// Unknown tool names may control the Mac, so an unmatched name actuates; an actuate match wins.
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
        let tokens = name.split { !$0.isLetter && !$0.isNumber }.map(String.init)
        let actuating = tokens.contains { matches(actuatingVerbs, token: $0) }
        let observing = tokens.contains { matches(observingVerbs, token: $0) }
        return observing && !actuating ? .observe : .actuate
    }

    // A verb matches a token on equality, or as a prefix reaching at least four characters into it
    // (`screenshot` via `screen`); shorter overlaps fall through to the actuate default.
    private static func matches(_ verbs: Set<String>, token: String) -> Bool {
        verbs.contains(token) || verbs.contains { token.hasPrefix($0) && token.count - $0.count >= 4 }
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
