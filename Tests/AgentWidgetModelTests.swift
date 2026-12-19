import Foundation

@main
struct AgentWidgetModelTests {
    static func main() {
        pickOrder()
        summaryMapping()
        rowLimit()
        activeBeforeRecent()
        print("agent widget model: passed")
    }

    /// Every neighbouring pair of the pick: a session that needs the user outranks one that works.
    static func pickOrder() {
        let approval = model(1, state: .awaitingApproval)
        let computer = model(2, state: .controllingComputer)
        let running = model(3, state: .running)
        let ready = model(4, state: .ready)
        tryExpect(AgentWidgetModel.compact(sessions: [computer, approval])?.id == UUID(1),
                  "an approval outranks Mac control")
        tryExpect(AgentWidgetModel.compact(sessions: [running, computer])?.id == UUID(2),
                  "Mac control outranks plain running")
        tryExpect(AgentWidgetModel.compact(sessions: [ready, running])?.id == UUID(3),
                  "a running turn outranks a merely connected session")
        tryExpect(AgentWidgetModel.compact(sessions: [ready, model(5, state: .idle)])?.id == UUID(4),
                  "with nothing busy the caller's active-first order decides")
        tryExpect(AgentWidgetModel.compact(sessions: []) == nil, "an empty card picks nothing")
        tryExpect(AgentWidgetModel.compact(sessions: [ready])?.id == UUID(4), "one session is itself the pick")
    }

    static func summaryMapping() {
        let summary = AgentSessionSummary(
            id: UUID(7), title: "Ship the fix", project: "tinycast", harness: "Codex",
            state: .running,
            activity: AgentActivity(title: "cargo test", detail: nil, isComputerUse: false),
            usage: ACPUsage(used: 150_000, size: 200_000, cost: nil),
            quota: [], updatedAt: nil, isConnected: true)
        let model = AgentWidgetModel(summary: summary)
        tryExpect(model.id == UUID(7) && model.title == "Ship the fix", "identity and title carry over")
        tryExpect(model.project == "tinycast" && model.harness == "Codex", "the caption facts carry over")
        tryExpect(model.status == summary.state.title, "the status word is the state's own")
        tryExpect(model.activity == summary.activity, "the activity carries over")
        tryExpect(model.fraction == 0.75, "context is the usage fraction")
        let over = AgentWidgetModel(summary: AgentSessionSummary(
            id: UUID(8), title: "t", project: "p", harness: "h", state: .idle, activity: nil,
            usage: ACPUsage(used: 3, size: 2, cost: nil), quota: [], updatedAt: nil, isConnected: false))
        tryExpect(over.fraction == 1, "an over-limit context clamps")
        let empty = AgentWidgetModel(summary: AgentSessionSummary(
            id: UUID(9), title: "t", project: "p", harness: "h", state: .idle, activity: nil,
            usage: nil, quota: [], updatedAt: nil, isConnected: false))
        tryExpect(empty.fraction == nil, "no usage draws no bar")
    }

    static func rowLimit() {
        let now = Date()
        let sessions = (1...5).map { summary($0, state: .idle, updatedAt: now - TimeInterval($0)) }
        tryExpect(AgentWidgetModel.rows(from: sessions, limit: 3).count == 3, "the limit caps the rows")
        tryExpect(AgentWidgetModel.rows(from: sessions, limit: 0).isEmpty, "no room draws nothing")
        tryExpect(AgentWidgetModel.rows(from: [], limit: 6).isEmpty, "no sessions draw nothing")
    }

    /// Active sessions first, then recent ones — regardless of the order they arrived in.
    static func activeBeforeRecent() {
        let now = Date()
        let newestIdle = summary(1, state: .idle, updatedAt: now)
        let olderRunning = summary(2, state: .running, updatedAt: now - 600)
        let olderIdle = summary(3, state: .idle, updatedAt: now - 3_600)
        let rows = AgentWidgetModel.rows(from: [newestIdle, olderIdle, olderRunning], limit: 3)
        tryExpect(rows.map(\.id) == [UUID(2), UUID(1), UUID(3)],
                  "active leads, then idle by recency")
        let undated = summary(4, state: .idle, updatedAt: nil)
        let rest = AgentWidgetModel.rows(from: [undated, newestIdle, olderIdle], limit: 3)
        tryExpect(rest.map(\.id) == [UUID(1), UUID(3), UUID(4)], "an undated idle row comes last")
    }

    static func summary(_ number: Int, state: AgentSessionState, updatedAt: Date?) -> AgentSessionSummary {
        AgentSessionSummary(
            id: UUID(number), title: "Task \(number)", project: "tinycast", harness: "Codex",
            state: state, activity: nil, usage: ACPUsage(used: 1, size: 4, cost: nil),
            quota: [], updatedAt: updatedAt, isConnected: false)
    }

    static func model(_ number: Int, state: AgentSessionState) -> AgentWidgetModel {
        AgentWidgetModel(
            id: UUID(number), title: "Task \(number)", project: "tinycast", harness: "Codex",
            status: state.title, activity: nil, state: state, fraction: nil)
    }

    static func tryExpect(
        _ condition: @autoclosure () -> Bool, _ note: @autoclosure () -> String = "",
        file: StaticString = #filePath, line: UInt = #line
    ) {
        guard condition() else {
            fputs("expect failed at \(file):\(line) \(note())\n", stderr)
            exit(1)
        }
    }
}

private extension UUID {
    init(_ number: Int) {
        self = UUID(uuidString: "00000000-0000-0000-0000-\(String(format: "%012d", number))")!
    }
}
