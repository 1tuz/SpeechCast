import Foundation

@main
struct ACPContractTests {
    static func main() throws {
        // The codex-acp initialize response from refs/acp/observed-shapes.md §1.
        let codex = ACPInitializeResponse(.object([
            "protocolVersion": .number(1),
            "agentInfo": .object(["name": .string("@agentclientprotocol/codex-acp"), "title": .string("Codex"),
                                  "version": .string("2.16.1")]),
            "agentCapabilities": .object([
                "auth": .object(["logout": .object([:]), "status": .object([:])]),
                "providers": .object([:]),
                "quota": .object([:]),
                "loadSession": .bool(true),
                "promptCapabilities": .object(["embeddedContext": .bool(true), "image": .bool(true)]),
                "sessionCapabilities": .object(["resume": .object([:]), "list": .object([:]),
                                                "close": .object([:]), "delete": .object([:]),
                                                "fork": .object([:]), "options": .object([:]),
                                                "title": .object([:])]),
                "mcpCapabilities": .object(["acp": .bool(true), "http": .bool(true), "sse": .bool(false)]),
            ]),
            "authMethods": .array([
                .object(["id": .string("api-key"), "name": .string("API Key"),
                         "description": .string("Use an API key to authenticate")]),
                .object(["id": .string("chat-gpt"), "name": .string("ChatGPT"),
                         "description": .string("Use ChatGPT to authenticate")]),
            ]),
        ]))
        precondition(codex?.protocolVersion == 1)
        precondition(codex?.agent?.name == "@agentclientprotocol/codex-acp" && codex?.agent?.title == "Codex"
            && codex?.agent?.version == "2.16.1")
        let codexCapabilities = codex?.capabilities
        precondition(codexCapabilities?.loadSession == true && codexCapabilities?.authStatus == true
            && codexCapabilities?.logout == true && codexCapabilities?.quota == true)
        precondition(codexCapabilities?.promptImages == true && codexCapabilities?.promptAudio == false
            && codexCapabilities?.promptEmbeddedContext == true)
        precondition(codexCapabilities?.mcpHTTP == true && codexCapabilities?.mcpSSE == false)
        precondition(codexCapabilities?.sessionList == true && codexCapabilities?.sessionResume == true
            && codexCapabilities?.sessionClose == true && codexCapabilities?.sessionDelete == true
            && codexCapabilities?.sessionFork == true && codexCapabilities?.sessionTitle == true
            && codexCapabilities?.sessionOptions == true)
        precondition(codexCapabilities?.canReconnect == true)
        precondition(codex?.authMethods.map(\.id) == ["api-key", "chat-gpt"]
            && codex?.authMethods.allSatisfy { !$0.isTerminal } == true)

        // The opencode initialize response from §8: no auth, no quota, no options, no title.
        let opencode = ACPInitializeResponse(.object([
            "protocolVersion": .number(1),
            "agentCapabilities": .object([
                "loadSession": .bool(true),
                "mcpCapabilities": .object(["http": .bool(true), "sse": .bool(false)]),
                "promptCapabilities": .object(["embeddedContext": .bool(true), "image": .bool(true)]),
                "sessionCapabilities": .object(["resume": .object([:]), "list": .object([:]),
                                                "close": .object([:]), "delete": .object([:]),
                                                "fork": .object([:])]),
            ]),
            "authMethods": .array([.object(["id": .string("opencode-login"), "name": .string("Login with opencode"),
                                            "description": .string("Run `opencode auth login` in the terminal")])]),
            "agentInfo": .object(["name": .string("OpenCode"), "version": .string("2.4.6")]),
        ]))
        precondition(opencode?.agent?.title == nil)
        precondition(opencode?.capabilities.authStatus == false && opencode?.capabilities.logout == false
            && opencode?.capabilities.quota == false && opencode?.capabilities.sessionOptions == false
            && opencode?.capabilities.sessionTitle == false && opencode?.capabilities.promptAudio == false)
        precondition(opencode?.capabilities.canReconnect == true)
        precondition(opencode?.authMethods.first?.id == "opencode-login")

        // A different protocol version, a missing version or malformed agent info parse as nil.
        precondition(ACPInitializeResponse(.object(["protocolVersion": .number(2)])) == nil)
        precondition(ACPInitializeResponse(.object([:])) == nil)
        precondition(ACPInitializeResponse(.object(["protocolVersion": .number(1),
                                                    "agentInfo": .object(["name": .string("Agent")])]))?.agent == nil)
        precondition(ACPInitializeResponse(.object(["protocolVersion": .number(1),
                                                    "agentInfo": .object(["name": .string("Agent"),
                                                                          "version": .null])]))?.agent == nil)
        precondition(ACPInitializeResponse(.string("x")) == nil)

        // Capabilities: true, {} and null spell on/off; an absent document is all off.
        var capabilities = ACPCapabilities(nil)
        precondition(capabilities == ACPCapabilities() && !capabilities.canReconnect)
        capabilities = ACPCapabilities(.object([:]))
        precondition(capabilities == ACPCapabilities())
        capabilities = ACPCapabilities(.object(["loadSession": .bool(false),
                                                "sessionCapabilities": .object(["resume": .null]),
                                                "quota": .object([:])]))
        precondition(!capabilities.loadSession && !capabilities.sessionResume && capabilities.quota
            && !capabilities.canReconnect)
        capabilities = ACPCapabilities(.object(["loadSession": .bool(true),
                                                "sessionCapabilities": .object(["resume": .bool(false)])]))
        precondition(capabilities.canReconnect && !capabilities.sessionResume)

        // Session options: the codex session/options result from §4.
        func select(_ id: String, _ category: String, _ values: [JSONValue]) -> JSONValue {
            .object(["id": .string(id), "name": .string(id), "description": .string("d"),
                     "category": .string(category), "type": .string("select"), "currentValue": .string("v1"),
                     "options": .array(values)])
        }
        let codexOptions = ACPSessionOptions(.object([
            "modes": .object(["availableModes": .array([
                .object(["id": .string("read-only"), "name": .string("Read-only"),
                         "description": .string("Requires approval")]),
                .object(["id": .string("agent"), "name": .string("Auto review")]),
            ]), "currentModeId": .string("agent")]),
            "configOptions": .array([select("model", "model", [
                .object(["value": .string("v1"), "name": .string("Model 1"), "description": .string("fast")]),
                .object(["value": .string("v2"), "name": .string("Model 2")]),
            ]), select("effort", "thought_level", [
                .object(["value": .string("v1"), "name": .string("Low")]),
            ])]),
        ]))
        precondition(codexOptions?.modes.count == 2)
        precondition(codexOptions?.modes[0].id == "read-only" && codexOptions?.modes[0].description == "Requires approval")
        precondition(codexOptions?.currentModeID == "agent" && codexOptions?.mode?.id == "agent")
        precondition(codexOptions?.configOptions.count == 2)
        precondition(codexOptions?.model?.id == "model" && codexOptions?.model?.choices.count == 2)
        precondition(codexOptions?.model?.choices[0].description == "fast"
            && codexOptions?.model?.choices[1].group == nil)
        precondition(codexOptions?.modeOption == nil)

        // Grouped choices flatten with their group id.
        let recommended: JSONValue = .object(["group": .string("recommended"), "name": .string("Recommended"),
                                              "options": .array([.object(["value": .string("m2"),
                                                                          "name": .string("Model 2")])])])
        let legacyGroup: JSONValue = .object(["group": .string("legacy"), "name": .string("Legacy"),
                                              "options": .array([.object(["value": .string("m1"),
                                                                          "name": .string("Model 1")])])])
        let grouped = ACPConfigOption(.object(["id": .string("model"), "name": .string("Model"),
                                               "type": .string("select"), "currentValue": .string("m2"),
                                               "options": .array([recommended, legacyGroup])]))
        precondition(grouped?.currentValue == "m2")
        precondition(grouped?.choices == [ACPConfigOption.Choice(value: "m2", name: "Model 2",
                                                                 description: nil, group: "recommended"),
                                          ACPConfigOption.Choice(value: "m1", name: "Model 1",
                                                                 description: nil, group: "legacy")])
        // A boolean option or a missing type parses as nil; a broken option is filtered.
        precondition(ACPConfigOption(.object(["id": .string("brave"), "name": .string("Brave"),
                                              "type": .string("boolean"), "currentValue": .bool(true)])) == nil)
        precondition(ACPConfigOption(.object(["id": .string("x"), "name": .string("X")])) == nil)
        precondition(ACPConfigOption(.string("x")) == nil)
        precondition(ACPConfigOption(.object(["id": .string(" "), "name": .string("X"), "type": .string("select"),
                                              "options": .array([])])) == nil)
        let mixed = ACPSessionOptions(.object(["configOptions": .array([
            select("model", "model", [.object(["value": .string("v"), "name": .string("V")])]),
            .object(["id": .string("brave"), "name": .string("Brave"), "type": .string("boolean"),
                     "currentValue": .bool(true)]),
        ])]))
        precondition(mixed?.configOptions.count == 1 && mixed?.modes.isEmpty == true
            && mixed?.currentModeID == nil && mixed?.mode == nil)

        // The opencode shape: no modes, the mode arrives as a config option.
        let opencodeOptions = ACPSessionOptions(.object(["configOptions": .array([
            select("model", "model", [.object(["value": .string("v"), "name": .string("V")])]),
            select("mode", "mode", [
                .object(["value": .string("build"), "name": .string("Build")]),
                .object(["value": .string("plan"), "name": .string("Plan")]),
            ]),
        ])]))
        precondition(opencodeOptions?.modes.isEmpty == true)
        precondition(opencodeOptions?.modeOption?.id == "mode" && opencodeOptions?.modeOption?.category == .mode)
        precondition(opencodeOptions?.modeOption?.choices.map(\.value) == ["build", "plan"])
        precondition(opencodeOptions?.model != nil)

        // A result without either key, or a modes-only result, parses accordingly.
        precondition(ACPSessionOptions(.object(["sessionId": .string("s")])) == nil)
        precondition(ACPSessionOptions(.string("x")) == nil)
        let modesOnly = ACPSessionOptions(.object(["modes": .null]))
        precondition(modesOnly != nil && modesOnly?.modes.isEmpty == true)
        var replaceable = ACPSessionOptions(.object(["configOptions": .array([
            select("model", "model", [.object(["value": .string("v"), "name": .string("V")])])])]))!
        precondition(replaceable.configOptions.count == 1)
        replaceable.replaceOptions([])
        precondition(replaceable.configOptions.isEmpty)

        // Auth: the codex status result and notification from §2; email and organization are never stored.
        let authenticated = ACPAuthStatus(.object(["state": .string("authenticated"), "accounts": .array([
            .object(["label": .string("ChatGPT Team"), "active": .bool(true), "email": .string("user@example.com"),
                     "organization": .string("Example Inc.")]),
            .object(["label": .string("API key"), "description": .string("helper"), "name": .string("octocat")]),
        ])]))
        precondition(authenticated?.state == .authenticated)
        precondition(authenticated?.accounts.count == 2)
        precondition(authenticated?.accounts[0].label == "ChatGPT Team"
            && authenticated?.accounts[0].isActive == true
            && authenticated?.accounts[0].description == nil && authenticated?.accounts[0].name == nil)
        precondition(authenticated?.accounts[1].name == "octocat"
            && authenticated?.accounts[1].isActive == nil)
        precondition(ACPAuthStatus(.object(["state": .string("unknown")]))?.accounts.isEmpty == true)
        precondition(ACPAuthStatus(.object(["state": .string("not_required")]))?.state == .notRequired)
        precondition(ACPAuthStatus(.object(["state": .string("pending")]))?.state == .unknown)
        precondition(ACPAuthStatus(.object([:])) == nil)
        precondition(ACPAuthStatus(.object(["state": .bool(true)])) == nil)
        let update = ACPAuthStatus.parseUpdate(.object(["state": .string("unauthenticated")]))
        precondition(update?.state == .unauthenticated && update?.accounts.isEmpty == true)
        let updateWithAccounts = ACPAuthStatus.parseUpdate(.object(["state": .string("weird"), "accounts": .array([
            .object(["label": .string("Team")]), .string("junk")])]))
        precondition(updateWithAccounts?.state == .unknown && updateWithAccounts?.accounts.map(\.label) == ["Team"])
        precondition(ACPAuthStatus.parseUpdate(.string("x")) == nil)

        // An unrecognized state survives the Codable round trip as .unknown.
        func roundTrip<T: Codable & Equatable & Sendable>(_ value: T) throws {
            let data = try JSONEncoder().encode(value)
            let decoded = try JSONDecoder().decode(T.self, from: data)
            precondition(decoded == value)
        }
        try roundTrip(ACPAuthState.notRequired)
        let stale = try JSONDecoder().decode(ACPAuthState.self, from: Data("\"login_pending\"".utf8))
        precondition(stale == .unknown)
        try roundTrip(authenticated!)

        // Quota pools, with ISO-8601 reset times both with and without fractional seconds.
        let quota = ACPQuota.parse(.object(["pools": .array([
            .object(["id": .string("weekly"), "label": .string("Weekly usage"), "state": .string("ok"),
                     "meters": .array([
                         .object(["id": .string("tokens"), "usedPercent": .number(42.5),
                                  "window": .string("7d"), "resetsAt": .string("2026-12-21T00:00:00Z")]),
                         .object(["id": .string("requests"), "usedPercent": .number(0),
                                  "resetsAt": .string("2026-12-21T09:23:01.337Z")]),
                         .string("junk"),
                     ])]),
            .object(["id": .string(" ")]),
            .string("junk"),
        ])]))
        precondition(quota?.count == 1 && quota?[0].meters.count == 2)
        precondition(quota?[0].meters[0].usedPercent == 42.5 && quota?[0].meters[0].window == "7d"
            && quota?[0].meters[0].resetsAt != nil)
        precondition(quota?[0].meters[1].label == nil && quota?[0].meters[1].resetsAt != nil)
        precondition(ACPQuota.parse(.object([:])) == nil)
        precondition(ACPQuota.parse(.string("x")) == nil)
        precondition(ACPQuota.parse(.object(["pools": .array([.object(["id": .string(" ")]), .string("junk")])]))?
            .isEmpty == true)
        precondition(ACPQuota.parse(.object(["pools": .array([])]))?.isEmpty == true)

        // Plans: the legacy checklist, upserts by id, removals, and progress.
        var plans = ACPPlans()
        precondition(plans.primary == nil && plans.progress == nil)
        let done = ACPPlan.Entry(content: "Write it", priority: .high, status: .completed)
        let waiting = ACPPlan.Entry(content: "Read it", priority: .low, status: .pending)
        plans.apply(.plan([done, waiting]))
        precondition(plans.primary?.id == ACPPlan.legacyID && plans.plans.count == 1)
        precondition(plans.progress?.done == 1 && plans.progress?.total == 2
            && plans.primary?.completedCount == 1)
        plans.apply(.plan([waiting]))
        precondition(plans.primary?.entries?.count == 1 && plans.progress?.done == 0
            && plans.progress?.total == 1)
        let markdown = ACPPlan(id: "doc", source: .markdown(content: "# Plan", path: nil))
        plans.apply(.planUpdate(markdown))
        precondition(plans.plans.count == 2 && plans.primary?.id == ACPPlan.legacyID)
        precondition(plans.progress?.done == 0 && plans.progress?.total == 1)
        let items = ACPPlan(id: "plan-1", source: .items([ACPPlan.Entry(content: "s", priority: .medium,
                                                                        status: .inProgress)]))
        plans.apply(.planUpdate(items))
        precondition(plans.plans.map(\.id) == [ACPPlan.legacyID, "doc", "plan-1"])
        plans.apply(.planUpdate(items))
        precondition(plans.plans.count == 3)
        plans.apply(.planRemoved(id: "doc"))
        precondition(plans.plans.map(\.id) == [ACPPlan.legacyID, "plan-1"])
        plans.apply(.planRemoved(id: "doc"))
        precondition(plans.plans.count == 2)
        // An empty or markdown plan carries no progress.
        plans.apply(.plan([]))
        precondition(plans.primary?.entries?.isEmpty == true && plans.progress == nil)
        try roundTrip(plans)

        // An ignored event leaves plans alone.
        plans.apply(.usage(ACPUsage(used: 1, size: 2, cost: nil)))
        precondition(plans.plans.count == 2)

        // Codable round trips: the JSON tree, content blocks, calls and notices.
        let value = JSONValue.object(["a": .array([.bool(true), .number(1.5), .null, .string("s")]),
                                      "b": .number(0), "c": .bool(false)])
        try roundTrip(value)
        let blocks: [ACPContentBlock] = [.text("hi"), .image(data: "abc", mimeType: "image/png"),
                                         .audio(data: "xyz", mimeType: "audio/wav"),
                                         .resourceLink(ACPContentBlock.ResourceLink(uri: "file:///a", name: "a",
                                                                                    title: "A", description: nil,
                                                                                    mimeType: "text/plain")),
                                         .embeddedResource(uri: "file:///b", mimeType: "text/plain", text: "body"),
                                         .embeddedBlob(uri: "file:///c", mimeType: nil, blob: "ZZ")]
        for block in blocks { try roundTrip(block) }
        let call = ACPToolCall(.object(["toolCallId": .string("t"), "title": .string("Write"), "kind": .string("wat"),
                                        "status": .string("in_progress"), "rawInput": .object([:])]))!
        precondition(call.kind == .other)
        try roundTrip(call)
        let notice = ACPNotice(severity: .warning, title: "Heads up", description: nil)
        try roundTrip(notice)
        try roundTrip(ACPNotice.Severity.other("siren"))
        try roundTrip(ACPNotice.Severity.error)
        try roundTrip(markdown.source)
        try roundTrip(ACPUsage(used: 5, size: 10, cost: ACPUsage.Cost(amount: 0.5, currency: "USD")))
        precondition(ACPUsage(used: 5, size: 0, cost: nil).fraction == nil
            && ACPUsage(used: 5, size: 10, cost: nil).fraction == 0.5)
        print("ACP contracts: passed")
    }
}
