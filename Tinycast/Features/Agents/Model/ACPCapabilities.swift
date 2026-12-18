import Foundation

struct ACPCapabilities: Equatable, Sendable, Codable {
    var loadSession = false
    var promptImages = false
    var promptAudio = false
    var promptEmbeddedContext = false
    var mcpHTTP = false
    var mcpSSE = false
    var sessionList = false
    var sessionResume = false
    var sessionClose = false
    var sessionDelete = false
    var sessionFork = false
    var sessionTitle = false
    var sessionOptions = false
    var authStatus = false
    var logout = false
    var quota = false

    init() {}

    /// Reads `agentCapabilities`; a key is on when its value is `true` or a non-null object (`{}` counts).
    init(_ json: JSONValue?) {
        loadSession = Self.enabled("loadSession", in: json)
        let prompt = json?.objectValue?["promptCapabilities"]
        promptImages = Self.enabled("image", in: prompt)
        promptAudio = Self.enabled("audio", in: prompt)
        promptEmbeddedContext = Self.enabled("embeddedContext", in: prompt)
        let mcp = json?.objectValue?["mcpCapabilities"]
        mcpHTTP = Self.enabled("http", in: mcp)
        mcpSSE = Self.enabled("sse", in: mcp)
        let session = json?.objectValue?["sessionCapabilities"]
        sessionList = Self.enabled("list", in: session)
        sessionResume = Self.enabled("resume", in: session)
        sessionClose = Self.enabled("close", in: session)
        sessionDelete = Self.enabled("delete", in: session)
        sessionFork = Self.enabled("fork", in: session)
        sessionTitle = Self.enabled("title", in: session)
        sessionOptions = Self.enabled("options", in: session)
        let auth = json?.objectValue?["auth"]
        authStatus = Self.enabled("status", in: auth)
        logout = Self.enabled("logout", in: auth)
        quota = Self.enabled("quota", in: json)
    }

    var canReconnect: Bool {
        loadSession || sessionResume
    }

    private static func enabled(_ key: String, in capabilities: JSONValue?) -> Bool {
        switch capabilities?.objectValue?[key] {
        case .bool(true), .object: true
        default: false
        }
    }
}
