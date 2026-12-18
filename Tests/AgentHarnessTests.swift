import Foundation

@main
struct AgentHarnessTests {
    static func main() throws {
        func call(_ body: [String: JSONValue]) -> ACPToolCall {
            var full: [String: JSONValue] = ["toolCallId": .string("t"), "title": .string("Untitled")]
            for (key, value) in body { full[key] = value }
            guard let call = ACPToolCall(.object(full)) else { preconditionFailure("uncallable") }
            return call
        }

        // Catalog order and commands follow the ACP registry; there is no ZCode entry.
        precondition(AgentHarnessCatalog.builtIns.map(\.id)
            == ["codex", "claude", "cursor", "openCode", "glm", "gemini", "copilot", "kimi", "miniMax"])
        precondition(AgentHarnessCatalog.builtIns.map(\.command)
            == ["codex-acp", "claude-agent-acp", "cursor-agent", "opencode", "glm-acp-agent", "gemini", "copilot",
                "kimi", "mcode"])
        precondition(AgentHarnessCatalog.builtIns.map(\.arguments)
            == [[], [], ["acp"], ["acp"], [], ["--acp"], ["--acp"], ["acp"], ["acp"]])
        precondition(AgentHarnessCatalog.builtIns.allSatisfy(\.isBuiltIn))
        let codex = AgentHarnessCatalog.builtIns[0]
        precondition(codex.baseCommand == "codex"
            && codex.installHint == "npm install -g @agentclientprotocol/codex-acp")
        let glm = AgentHarnessCatalog.builtIns[4]
        precondition(glm.title == String(localized: "GLM (Third-party)")
            && glm.installHint == "npm install -g glm-acp-agent")
        precondition(AgentHarnessCatalog.builtIns[7].installHint == "npm install -g @moonshot-ai/kimi-code"
            && AgentHarnessCatalog.builtIns[8].installHint == "npm install -g @minimax-ai/code-acp")
        let claude = AgentHarnessCatalog.builtIns[1]
        precondition(claude.baseCommand == "claude"
            && claude.installHint == "npm install -g @agentclientprotocol/claude-agent-acp")
        precondition(AgentHarnessCatalog.builtIns[2].baseCommand == nil
            && AgentHarnessCatalog.builtIns[2].installHint == nil)

        // resolved(): enabled built-ins in catalog order with overrides, then custom adapters.
        let empty = AgentHarnessConfiguration.empty.resolved()
        precondition(empty == AgentHarnessCatalog.builtIns)
        var configuration = AgentHarnessConfiguration(
            overrides: ["cursor": AgentHarnessConfiguration.Override(isEnabled: false, title: nil, command: nil,
                                                                     arguments: nil),
                         "gemini": AgentHarnessConfiguration.Override(title: "My Gemini", command: "/opt/gemini",
                                                                      arguments: [])],
            custom: [AgentHarnessConfiguration.Custom(id: "custom/1", title: "My Adapter",
                                                      command: "/usr/local/bin/myacp", arguments: ["serve"])])
        let resolved = configuration.resolved()
        precondition(resolved.map(\.id) == ["codex", "claude", "openCode", "glm", "gemini", "copilot", "kimi",
                                            "miniMax", "custom/1"])
        precondition(resolved.first { $0.id == "gemini" }?.title == "My Gemini"
            && resolved.first { $0.id == "gemini" }?.command == "/opt/gemini"
            && resolved.first { $0.id == "gemini" }?.arguments == []
            && resolved.first { $0.id == "gemini" }?.isBuiltIn == true)
        let adapter = resolved.last!
        precondition(adapter.title == "My Adapter" && adapter.command == "/usr/local/bin/myacp"
            && adapter.arguments == ["serve"] && adapter.isBuiltIn == false
            && adapter.baseCommand == nil && adapter.installHint == nil)
        // Equality and hashing are on the id only.
        precondition(resolved.first { $0.id == "glm" } == AgentHarnessCatalog.builtIns[4]
            && Set(resolved).count == resolved.count)
        // `all` keeps a disabled built-in, with its overrides applied: adapter state hides a row,
        // never deletes the adapter or its sessions.
        let every = configuration.all
        precondition(every.map(\.id) == AgentHarnessCatalog.builtIns.map(\.id) + ["custom/1"])
        precondition(every.first { $0.id == "cursor" }?.command == "cursor-agent"
            && every.first { $0.id == "gemini" }?.command == "/opt/gemini")
        precondition(configuration.resolved().contains { $0.id == "cursor" } == false)
        // A configuration survives a settings round trip with the same resolved harnesses.
        let data = try JSONEncoder().encode(configuration)
        let decoded = try JSONDecoder().decode(AgentHarnessConfiguration.self, from: data)
        precondition(decoded == configuration && decoded.resolved() == resolved && decoded.all == every)

        // Adapter ids are slugged from the title once, so punctuation-only titles still collide.
        precondition(AgentHarnessConfiguration.Custom.id(for: "GLM via pipx") == "custom/glm-via-pipx")
        precondition(AgentHarnessConfiguration.Custom.id(for: "  MiXeD CASE  ") == "custom/mixed-case")
        precondition(AgentHarnessConfiguration.Custom.id(for: "A+B") == "custom/a-b"
            && AgentHarnessConfiguration.Custom.id(for: "A B") == "custom/a-b")
        precondition(AgentHarnessConfiguration.Custom.id(for: "multi--dash___x") == "custom/multi-dash-x")
        precondition(AgentHarnessConfiguration.Custom.id(for: "中文标题") == "custom/中文标题")
        precondition(AgentHarnessConfiguration.Custom.id(for: "!!!") == "custom/adapter")

        // Adapter state never deletes history: records restore against every adapter that exists,
        // enabled or not, and the rest ride every save until their adapter returns.
        let codexRecord = AgentSessionRecord(
            id: UUID(), harness: "codex", folder: URL(fileURLWithPath: "/tmp/work"), sessionID: "s1",
            title: "Codex", createdAt: nil, updatedAt: nil, harnessTitle: nil, launchCommand: nil,
            servers: nil, computerUseServer: nil, isWorktree: nil)
        let cursorRecord = AgentSessionRecord(
            id: UUID(), harness: "cursor", folder: URL(fileURLWithPath: "/tmp/cursor"), sessionID: "s2",
            title: nil, createdAt: nil, updatedAt: nil, harnessTitle: nil, launchCommand: nil,
            servers: nil, computerUseServer: nil, isWorktree: nil)
        let goneRecord = AgentSessionRecord(
            id: UUID(), harness: "custom/gone", folder: URL(fileURLWithPath: "/tmp/gone"), sessionID: nil,
            title: nil, createdAt: nil, updatedAt: nil, harnessTitle: nil, launchCommand: nil,
            servers: nil, computerUseServer: nil, isWorktree: nil)
        let remoteRecord = AgentSessionRecord(
            id: UUID(), harness: "codex", folder: URL(string: "https://example.invalid/folder")!, sessionID: nil,
            title: nil, createdAt: nil, updatedAt: nil, harnessTitle: nil, launchCommand: nil,
            servers: nil, computerUseServer: nil, isWorktree: nil)
        let records = [codexRecord, cursorRecord, goneRecord, remoteRecord]
        let plan = AgentSessionRecord.restorePlan(
            records: records, adapterIDs: Set(configuration.all.map(\.id)))
        precondition(plan.restorable.map(\.id) == [codexRecord.id, cursorRecord.id])
        precondition(plan.retained.map(\.id) == [goneRecord.id, remoteRecord.id])
        // Writing what loaded back — restorable plus retained — round-trips the file unchanged.
        try roundTrip(plan.restorable + plan.retained)
        precondition(plan.restorable + plan.retained == records)
        // Re-adding the removed adapter under the same name relinks its record without a relaunch.
        var later = configuration
        later.custom.append(AgentHarnessConfiguration.Custom(
            id: "custom/gone", title: "Gone Again", command: "gone-acp", arguments: []))
        let relinked = AgentSessionRecord.restorePlan(
            records: records, adapterIDs: Set(later.all.map(\.id)))
        precondition(relinked.restorable.contains(goneRecord)
            && relinked.retained.map(\.id) == [remoteRecord.id])

        // Computer Use backends: command matching on the last path component, lowercased.
        let peekaboo = ComputerUseBackend.peekaboo
        precondition(ComputerUseBackend.builtIns == [peekaboo, .freefall])
        precondition(peekaboo.arguments == ["mcp", "serve", "--transport", "stdio"]
            && ComputerUseBackend.freefall.arguments == ["mcp"])
        precondition(peekaboo.matches(command: "/opt/homebrew/bin/peekaboo"))
        precondition(peekaboo.matches(command: "/opt/homebrew/bin/Peekaboo"))
        precondition(peekaboo.matches(command: "peekaboo"))
        precondition(!peekaboo.matches(command: "/opt/homebrew/bin/not-peekaboo"))
        precondition(!peekaboo.matches(command: "freefall"))
        precondition(ComputerUseBackend.freefall.matches(command: "/usr/local/bin/freefall"))
        precondition(ComputerUseBackend.builtIns[0].installHint == nil)

        // Computer Use policy: the Peekaboo tools decide actuation against observation.
        for name in ["click", "type", "press", "drag", "scroll", "paste", "set_value", "action", "select_text",
                     "agent", "browser"] {
            precondition(ComputerUsePolicy.action(of: call(["name": .string(name)])) == .actuate, name)
        }
        for name in ["image", "see", "inspect_ui", "verify_state", "clipboard", "permissions", "sleep", "analyze",
                     "capture"] {
            precondition(ComputerUsePolicy.action(of: call(["name": .string(name)])) == .observe, name)
        }
        // Multi-action tools decide by their action argument.
        func action(_ arguments: JSONValue) -> ComputerUsePolicy.Action {
            ComputerUsePolicy.action(of: call(["name": .string("window"), "rawInput": .object(["arguments": arguments])]))
        }
        precondition(action(.object(["action": .string("list")])) == .observe)
        precondition(action(.object(["action": .string("status")])) == .observe)
        precondition(action(.object(["action": .string("inspect")])) == .observe)
        precondition(action(.object(["action": .string("get")])) == .observe)
        precondition(action(.object(["action": .string("focus")])) == .actuate)
        precondition(action(.object(["action": .string("MOVE")])) == .actuate)
        precondition(action(.object([:])) == .actuate)
        precondition(ComputerUsePolicy.action(of: call(["name": .string("menu")])) == .actuate)
        // A typed name wins over the title.
        precondition(ComputerUsePolicy.action(of: call(["name": .string("see"), "title": .string("click things")]))
            == .observe)
        // Unknown tool names: verbs matched on tokens decide, otherwise they may control.
        precondition(ComputerUsePolicy.action(of: call(["name": .string("read_file")])) == .observe)
        precondition(ComputerUsePolicy.action(of: call(["name": .string("write_file")])) == .actuate)
        precondition(ComputerUsePolicy.action(of: call(["name": .string("search_web")])) == .observe)
        precondition(ComputerUsePolicy.action(of: call(["name": .string("run_command")])) == .actuate)
        precondition(ComputerUsePolicy.action(of: call(["name": .string("delete_item")])) == .actuate)
        precondition(ComputerUsePolicy.action(of: call(["name": .string("take_screenshot")])) == .observe)
        precondition(ComputerUsePolicy.action(of: call(["name": .string("get_screen")])) == .observe)
        precondition(ComputerUsePolicy.action(of: call(["name": .string("click_element")])) == .actuate)
        precondition(ComputerUsePolicy.action(of: call(["name": .string("ui_click")])) == .actuate)
        precondition(ComputerUsePolicy.action(of: call(["name": .string("list_windows")])) == .observe)
        precondition(ComputerUsePolicy.action(of: call(["name": .string("move_mouse")])) == .actuate)
        precondition(ComputerUsePolicy.action(of: call(["name": .string("somethingelse")])) == .actuate)
        precondition(ComputerUsePolicy.action(of: call([:])) == .actuate)

        // MCP naming: server field, a "<server>__tool" token, or a "<server>: " title prefix.
        let named = call(["name": .null, "title": .string("peekaboo: click"),
                          "rawInput": .object(["server": .string("peekaboo"), "tool": .string("click"),
                                               "arguments": .object([:])])])
        precondition(named.server == "peekaboo" && named.tool == "click")
        precondition(ComputerUsePolicy.isComputerUse(named, server: "peekaboo"))
        precondition(ComputerUsePolicy.isComputerUse(named, server: "Peekaboo"))
        precondition(!ComputerUsePolicy.isComputerUse(named, server: "freefall"))
        precondition(!ComputerUsePolicy.isComputerUse(named, server: ""))
        let token = call(["name": .string("Peekaboo__click")])
        precondition(ComputerUsePolicy.isComputerUse(token, server: "peekaboo"))
        precondition(ComputerUsePolicy.isComputerUse(call(["name": .string("peekaboo-click")]), server: "peekaboo"))
        precondition(ComputerUsePolicy.isComputerUse(call(["name": .string("peekaboo.click")]), server: "peekaboo"))
        precondition(ComputerUsePolicy.isComputerUse(call(["name": .string("peekaboo:click")]), server: "peekaboo"))
        precondition(ComputerUsePolicy.isComputerUse(call(["name": .string("peekaboo(click")]), server: "peekaboo"))
        precondition(!ComputerUsePolicy.isComputerUse(call(["name": .string("peekaboo")]), server: "peekaboo"))
        precondition(!ComputerUsePolicy.isComputerUse(call(["name": .string("_peekaboo")]), server: "peekaboo"))
        let titled = call(["name": .null, "title": .string("Peekaboo: see")])
        precondition(ComputerUsePolicy.isComputerUse(titled, server: "peekaboo"))
        // A title-only call classifies by the tokens of its title.
        precondition(ComputerUsePolicy.action(of: titled) == .observe)
        precondition(!ComputerUsePolicy.isComputerUse(call(["name": .string("exec_command")]), server: "peekaboo"))

        // A protocol-legal no-op update (rawInput/rawOutput null) leaves the reported input alone.
        var patched = named
        patched.apply(ACPToolCall.Patch(.object(["toolCallId": .string("t"), "status": .string("in_progress"),
                                                 "rawInput": .null, "rawOutput": .null])))
        precondition(patched.rawInput == named.rawInput && patched.rawOutput == nil
            && patched.server == "peekaboo" && patched.tool == "click" && patched.status == .inProgress)
        precondition(ComputerUsePolicy.isComputerUse(patched, server: "peekaboo"))

        // Agent activity: nil for idle, ready and failed; a running tool call titles it.
        func activity(_ state: AgentSessionState, running: ACPToolCall? = nil, computerUse: String? = nil,
                      planProgress: (done: Int, total: Int)? = nil) -> AgentActivity? {
            AgentActivity.make(state: state, running: running, computerUse: computerUse,
                               planProgress: planProgress)
        }
        precondition(activity(.idle) == nil && activity(.ready) == nil && activity(.failed) == nil)
        precondition(activity(.running) == AgentActivity(title: String(localized: "Working"), detail: nil,
                                                         isComputerUse: false))
        precondition(activity(.connecting) != nil)
        precondition(activity(.running, planProgress: (2, 5))?.detail == "Step 2 of 5")
        precondition(activity(.running, planProgress: nil)?.detail == nil)
        let tool = call(["name": .string("click"), "title": .string("Click the button"),
                         "rawInput": .object(["server": .string("peekaboo"), "tool": .string("click"),
                                              "arguments": .object([:])])])
        let actuation = activity(.running, running: tool, computerUse: "peekaboo")
        precondition(actuation?.title == "Click the button" && actuation?.isComputerUse == true
            && actuation?.detail == String(localized: "Mac control"))
        // An observing Computer Use call keeps the plain tool activity.
        let screenshot = call(["name": .string("see"), "title": .string("Screenshot"),
                               "rawInput": .object(["server": .string("peekaboo"), "tool": .string("see"),
                                                    "arguments": .object([:])])])
        let observation = activity(.running, running: screenshot, computerUse: "peekaboo")
        precondition(observation?.title == "Screenshot" && observation?.isComputerUse == false
            && observation?.detail == nil)
        // A tool call that is not the selected Computer Use server stays plain.
        let plain = activity(.running, running: tool, computerUse: "freefall")
        precondition(plain?.title == "Click the button" && plain?.isComputerUse == false && plain?.detail == nil)
        precondition(activity(.running, running: tool, computerUse: nil)?.isComputerUse == false)

        // Session state titles, symbols and tones.
        precondition(AgentSessionState.idle.title == String(localized: "Not connected")
            && AgentSessionState.connecting.title == String(localized: "Connecting…")
            && AgentSessionState.ready.title == String(localized: "Ready")
            && AgentSessionState.running.title == String(localized: "Running")
            && AgentSessionState.awaitingApproval.title == String(localized: "Waiting for approval")
            && AgentSessionState.controllingComputer.title == String(localized: "Controlling your Mac")
            && AgentSessionState.needsSignIn.title == String(localized: "Sign-in required")
            && AgentSessionState.failed.title == String(localized: "Failed"))
        precondition(AgentSessionState.awaitingApproval.symbol == "hand.raised"
            && AgentSessionState.controllingComputer.symbol == "desktopcomputer"
            && AgentSessionState.failed.symbol == "exclamationmark.triangle"
            && !AgentSessionState.running.symbol.isEmpty)
        precondition(AgentSessionState.idle.tone == .idle && AgentSessionState.ready.tone == .idle
            && AgentSessionState.connecting.tone == .working && AgentSessionState.running.tone == .working
            && AgentSessionState.awaitingApproval.tone == .attention
            && AgentSessionState.controllingComputer.tone == .attention
            && AgentSessionState.needsSignIn.tone == .attention
            && AgentSessionState.failed.tone == .danger)

        // The MCP server value type mirrors the params the transport sends today.
        let server = AgentMCPServer(id: UUID(), name: "example", command: "/bin/example", arguments: ["--safe"])
        let params = server.params
        precondition(params["name"] as? String == "example" && params["command"] as? String == "/bin/example"
            && params["args"] as? [String] == ["--safe"] && (params["env"] as? [Any])?.isEmpty == true)
        precondition(server == AgentMCPServer(id: server.id, name: "example", command: "/bin/example",
                                              arguments: ["--safe"]))
        try roundTrip(server)

        // A report answers for one harness at one executable path, for a day, unless it failed.
        let now = Date()
        let report = AgentHarnessReport(
            harnessID: "codex", executable: "/usr/local/bin/codex-acp", checkedAt: now,
            agent: nil, capabilities: ACPCapabilities(), auth: nil, options: nil, failure: nil)
        precondition(AgentHarnessReport.isFresh(report, for: "codex",
                                                executable: "/usr/local/bin/codex-acp", now: now))
        precondition(AgentHarnessReport.isFresh(report, for: "codex",
                                                executable: "/usr/local/bin/codex-acp",
                                                now: now.addingTimeInterval(24 * 60 * 60 - 1)))
        precondition(!AgentHarnessReport.isFresh(report, for: "codex",
                                                 executable: "/usr/local/bin/codex-acp",
                                                 now: now.addingTimeInterval(24 * 60 * 60)))
        precondition(!AgentHarnessReport.isFresh(report, for: "codex", executable: "/opt/bin/codex-acp", now: now))
        precondition(!AgentHarnessReport.isFresh(report, for: "claude",
                                                 executable: "/usr/local/bin/codex-acp", now: now))
        precondition(!AgentHarnessReport.isFresh(nil, for: "codex",
                                                 executable: "/usr/local/bin/codex-acp", now: now))
        let failed = AgentHarnessReport(
            harnessID: "codex", executable: "/usr/local/bin/codex-acp", checkedAt: now,
            agent: nil, capabilities: nil, auth: nil, options: nil, failure: "boom")
        precondition(!AgentHarnessReport.isFresh(failed, for: "codex",
                                                 executable: "/usr/local/bin/codex-acp", now: now))
        try roundTrip(report)
        print("Agent harnesses: passed")
    }

    private static func roundTrip<T: Codable & Equatable & Sendable>(_ value: T) throws {
        let data = try JSONEncoder().encode(value)
        let decoded = try JSONDecoder().decode(T.self, from: data)
        precondition(decoded == value)
    }
}
