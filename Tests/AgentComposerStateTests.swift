import Foundation

/// The capability matrix behind the Agents composer, pinned against the real harness shapes.
@main
struct AgentComposerStateTests {
    static func main() {
        images()
        modelMenu()
        modeMenu()
        initialChoicesForNewTask()
        computerUse()
        worktree()
        send()
        stop()
        grants()
        print("Agent composer state: passed")
    }

    // MARK: Fixtures, built from the recorded handshakes of codex-acp and opencode

    /// codex-acp: `promptCapabilities.image` and `sessionCapabilities.options` both on.
    static let codexCapabilities = ACPCapabilities(.object([
        "promptCapabilities": .object(["embeddedContext": .bool(true), "image": .bool(true)]),
        "sessionCapabilities": .object(["resume": .object([:]), "options": .object([:])]),
    ]))

    /// opencode: pictures yes, `sessionCapabilities.options` absent — so a session/new answer
    /// still carries config options, but nothing may be asked of it before the session opens.
    static let opencodeCapabilities = ACPCapabilities(.object([
        "promptCapabilities": .object(["embeddedContext": .bool(true), "image": .bool(true)]),
        "sessionCapabilities": .object(["resume": .object([:])]),
    ]))

    /// codex-acp's `session/options`: `modes` plus `model`, `reasoning_effort`, `fast-mode`,
    /// `mode` and `collaboration_mode`.
    static let codexOptions = ACPSessionOptions(.object([
        "modes": .object([
            "currentModeId": .string("agent"),
            "availableModes": .array([
                .object(["id": .string("read-only"), "name": .string("Read-only"),
                         "description": .string("Requires approval to edit files and access the internet.")]),
                .object(["id": .string("workspace-write"), "name": .string("Workspace access")]),
                .object(["id": .string("agent"), "name": .string("Auto review")]),
                .object(["id": .string("agent-full-access"), "name": .string("Full access")]),
            ]),
        ]),
        "configOptions": .array([
            .object([
                "id": .string("model"), "name": .string("Model"), "category": .string("model"),
                "type": .string("select"), "currentValue": .string("gpt-6.3-astra"),
                "options": .array([
                    .object(["value": .string("gpt-6.3-astra"), "name": .string("6.3 Astra")]),
                    .object(["value": .string("gpt-6.2-sol"), "name": .string("6.2 Sol")]),
                    .object(["value": .string("gpt-6-luna"), "name": .string("6 Luna")]),
                ]),
            ]),
            .object([
                "id": .string("reasoning_effort"), "name": .string("Reasoning effort"),
                "category": .string("thought_level"), "type": .string("select"),
                "currentValue": .string("xhigh"),
                "options": .array([
                    .object(["value": .string("low"), "name": .string("Low")]),
                    .object(["value": .string("xhigh"), "name": .string("Xhigh")]),
                ]),
            ]),
            .object([
                "id": .string("mode"), "name": .string("Mode"), "category": .string("mode"),
                "type": .string("select"), "currentValue": .string("agent"),
                "options": .array([
                    .object(["value": .string("read-only"), "name": .string("Read-only")]),
                    .object(["value": .string("agent"), "name": .string("Auto review")]),
                ]),
            ]),
        ]),
    ]))

    /// opencode's answer: no `modes`, three select options — `model`, `effort`, `mode`.
    static let opencodeOptions = ACPSessionOptions(.object([
        "configOptions": .array([
            .object([
                "id": .string("model"), "name": .string("Model"), "category": .string("model"),
                "type": .string("select"), "currentValue": .string("deepseek-v4.1-flash-free"),
                "options": .array([
                    .object(["group": .string("Free"),
                             "options": .array([
                                 .object(["value": .string("deepseek-v4.1-flash-free"),
                                          "name": .string("DeepSeek V4.1 Flash")]),
                                 .object(["value": .string("qwen3-coder"), "name": .string("Qwen3 Coder")]),
                             ])]),
                    .object(["group": .string("Paid"),
                             "options": .array([
                                 .object(["value": .string("claude-opus-4.6"), "name": .string("Claude Opus 4.6")]),
                             ])]),
                ]),
            ]),
            .object([
                "id": .string("effort"), "name": .string("Effort"),
                "category": .string("thought_level"), "type": .string("select"),
                "currentValue": .string("medium"),
                "options": .array([
                    .object(["value": .string("low"), "name": .string("Low")]),
                    .object(["value": .string("medium"), "name": .string("Medium")]),
                ]),
            ]),
            .object([
                "id": .string("mode"), "name": .string("Mode"), "category": .string("mode"),
                "type": .string("select"), "currentValue": .string("build"),
                "options": .array([
                    .object(["value": .string("build"), "name": .string("Build")]),
                    .object(["value": .string("plan"), "name": .string("Plan")]),
                ]),
            ]),
        ]),
    ]))

    static func report(
        _ capabilities: ACPCapabilities?, _ options: ACPSessionOptions?, failure: String? = nil
    ) -> AgentHarnessReport {
        AgentHarnessReport(
            harnessID: "fixture", executable: "/usr/local/bin/fixture", checkedAt: Date(),
            agent: nil, capabilities: capabilities, auth: nil, options: options, failure: failure)
    }

    static var failedReport: AgentHarnessReport {
        report(nil, nil, failure: "The agent process exited before answering")
    }

    /// A live session reads its own handshake; the new task reads the preflight report.
    static func make(
        report: AgentHarnessReport?, state: AgentSessionState?, options: ACPSessionOptions?,
        capabilities: ACPCapabilities?, draft: String = "",
        hasComputerServers: Bool = false, isGitRepository: Bool = false,
        isRecording: Bool = false, isConfirming: Bool = false
    ) -> AgentComposerState {
        AgentComposerState.make(
            report: report, state: state, options: options, capabilities: capabilities,
            hasComputerServers: hasComputerServers, isGitRepository: isGitRepository,
            draft: draft, isRecording: isRecording, isConfirming: isConfirming)
    }

    // MARK: The matrix

    static func images() {
        expect(
            make(report: codexReport(), state: nil, options: nil, capabilities: nil, draft: "x")
                .canAttachImages, "the report advertises pictures")
        expect(
            !make(report: noImageReport(), state: nil, options: nil, capabilities: nil, draft: "x")
                .canAttachImages, "the report keeps pictures off")
        expect(
            make(report: nil, state: .ready, options: codexOptions, capabilities: codexCapabilities,
                 draft: "x").canAttachImages, "the session advertises pictures")
        expect(
            !make(report: nil, state: .ready, options: codexOptions,
                  capabilities: ACPCapabilities(), draft: "x").canAttachImages,
            "a session without the capability hides the control")
    }

    static func modelMenu() {
        expect(
            make(report: nil, state: .ready, options: codexOptions, capabilities: nil, draft: "")
                .showsModelMenu, "a session with a model option shows the menu")
        expect(
            make(report: nil, state: .ready, options: codexOptions, capabilities: nil, draft: "")
                .showsModeMenu, "a session with modes shows the mode menu")
        expect(
            make(report: nil, state: .ready, options: opencodeOptions, capabilities: nil, draft: "")
                .showsModelMenu, "opencode's session options carry a model option")
        expect(
            !make(report: nil, state: .ready, options: nil, capabilities: nil, draft: "")
                .showsModelMenu, "no options, no model menu")
    }

    static func modeMenu() {
        // opencode has no `modes` but a select option whose category is `mode`: still a mode menu.
        expect(
            make(report: nil, state: .ready, options: opencodeOptions, capabilities: nil, draft: "")
                .showsModeMenu, "a mode config option backs the menu")
        expect(
            !make(report: nil, state: .ready,
                  options: ACPSessionOptions(.object([
                      "configOptions": .array([
                          .object([
                              "id": .string("effort"), "name": .string("Effort"),
                              "category": .string("thought_level"), "type": .string("select"),
                              "currentValue": .string("medium"),
                              "options": .array([
                                  .object(["value": .string("low"), "name": .string("Low")]),
                              ]),
                          ]),
                      ]),
                  ])),
                  capabilities: nil, draft: "").showsModeMenu,
            "options without any mode shape show no menu")
    }

    static func initialChoicesForNewTask() {
        // The row that rules the new task: a choice applies at session/new only with
        // `sessionCapabilities.options`, so opencode's report offers no menus however rich
        // its config options are.
        expect(
            !make(report: opencodeReport(), state: nil, options: nil, capabilities: nil, draft: "x")
                .showsModelMenu, "opencode advertises no initial model")
        expect(
            !make(report: opencodeReport(), state: nil, options: nil, capabilities: nil, draft: "x")
                .showsModeMenu, "opencode advertises no initial mode")
        expect(
            make(report: codexReport(), state: nil, options: nil, capabilities: nil, draft: "x")
                .showsModelMenu, "codex offers its model before the session opens")
        expect(
            make(report: codexReport(), state: nil, options: nil, capabilities: nil, draft: "x")
                .showsModeMenu, "codex offers its mode before the session opens")
        expect(
            !make(report: failedReport, state: nil, options: nil, capabilities: nil, draft: "x")
                .showsModelMenu, "a failed handshake offers nothing")
        expect(
            !make(report: nil, state: nil, options: nil, capabilities: nil, draft: "x")
                .showsModelMenu, "no report yet offers nothing")
        expect(
            make(report: codexReport(), state: nil, options: nil, capabilities: nil, draft: "Build it")
                .isSendEnabled, "send stays draft-driven while the report is pending")
    }

    static func computerUse() {
        expect(
            make(report: nil, state: nil, options: nil, capabilities: nil, draft: "",
                 hasComputerServers: true).showsComputerUse, "a backend exists, the control shows")
        expect(
            !make(report: nil, state: nil, options: nil, capabilities: nil, draft: "")
                .showsComputerUse, "no backend, no control")
    }

    static func worktree() {
        expect(
            make(report: nil, state: nil, options: nil, capabilities: nil, draft: "",
                 isGitRepository: true).showsWorktree, "a Git folder offers the worktree switch")
        expect(
            !make(report: nil, state: nil, options: nil, capabilities: nil, draft: "")
                .showsWorktree, "a plain folder hides the switch")
    }

    static func send() {
        expect(
            make(report: nil, state: .ready, options: nil, capabilities: nil, draft: "Build it")
                .isSendEnabled, "a written draft enables send")
        expect(
            !make(report: nil, state: .ready, options: nil, capabilities: nil, draft: "   \n")
                .isSendEnabled, "a blank draft does not")
        expect(
            !make(report: nil, state: .ready, options: nil, capabilities: nil, draft: "Build it",
                  isRecording: true).isSendEnabled, "a recording holds a session's send")
        expect(
            !make(report: nil, state: .ready, options: nil, capabilities: nil, draft: "Build it",
                  isConfirming: true).isSendEnabled, "a pending confirmation holds send")
        expect(
            !make(report: nil, state: .idle, options: nil, capabilities: nil, draft: "Build it")
                .isSendEnabled, "a session that is not live takes no prompt")
        expect(
            make(report: codexReport(), state: nil, options: nil, capabilities: nil, draft: "Build it")
                .isSendEnabled, "the new task sends from the draft alone")
        expect(
            !make(report: codexReport(), state: nil, options: nil, capabilities: nil, draft: "Build it",
                  isRecording: true).isSendEnabled, "the new task holds send while recording")
        expect(
            !make(report: codexReport(), state: nil, options: nil, capabilities: nil, draft: "Build it",
                  isConfirming: true).isSendEnabled,
            "the new task holds send while a confirmation is pending")
    }

    static func grants() {
        expect(
            make(report: codexReport(), state: nil, options: nil, capabilities: nil, draft: "")
                .grantsAreEditable, "the new task edits its grants")
        expect(
            !make(report: nil, state: .ready, options: codexOptions, capabilities: nil, draft: "")
                .grantsAreEditable, "a session states its grants, whatever its state")
        expect(
            !make(report: nil, state: .idle, options: nil, capabilities: nil, draft: "")
                .grantsAreEditable, "a stored session states its grants too")
    }

    static func stop() {
        expect(
            make(report: nil, state: .running, options: nil, capabilities: nil, draft: "").isStopEnabled,
            "a running turn offers stop")
        expect(
            make(report: nil, state: .awaitingApproval, options: nil, capabilities: nil, draft: "")
                .isStopEnabled, "an approval wait offers stop")
        expect(
            make(report: nil, state: .controllingComputer, options: nil, capabilities: nil, draft: "")
                .isStopEnabled, "Mac control offers stop")
        expect(
            !make(report: nil, state: .ready, options: nil, capabilities: nil, draft: "").isStopEnabled,
            "an idle session has nothing to stop")
        expect(
            !make(report: nil, state: nil, options: nil, capabilities: nil, draft: "").isStopEnabled,
            "the new task never stops")
    }

    // MARK: Shorthands

    static func codexReport() -> AgentHarnessReport {
        report(codexCapabilities, codexOptions)
    }

    static func opencodeReport() -> AgentHarnessReport {
        report(opencodeCapabilities, opencodeOptions)
    }

    /// codex's handshake with the picture capability missing, so the add control stays hidden.
    static func noImageReport() -> AgentHarnessReport {
        report(
            ACPCapabilities(.object([
                "promptCapabilities": .object(["embeddedContext": .bool(true)]),
                "sessionCapabilities": .object(["options": .object([:])]),
            ])), codexOptions)
    }

    static func expect(
        _ condition: Bool, _ note: @autoclosure () -> String = "",
        file: StaticString = #filePath, line: UInt = #line
    ) {
        guard condition else {
            fputs("expect failed at \(file):\(line) \(note())\n", stderr)
            exit(1)
        }
    }
}
