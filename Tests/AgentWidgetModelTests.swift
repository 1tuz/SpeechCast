import Foundation

@main
struct AgentWidgetModelTests {
    static func main() {
        pickOrder()
        summaryMapping()
        rowLimit()
        activeBeforeRecent()
        usageRows()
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

    /// The usage card's rows: contexts, then meters, then plans; only connected sessions report.
    static func usageRows() {
        let now = Date()
        func pool(id: String, meterID: String, label: String? = "Prompts", percent: Double? = 36,
                  reset: Date? = nil) -> [ACPQuota.Pool] {
            [ACPQuota.Pool(id: id, label: "Plan", state: nil, meters: [
                ACPQuota.Meter(id: meterID, label: label, usedPercent: percent, window: "5h", resetsAt: reset),
            ])]
        }
        func plan(_ provider: PlanUsage.Provider, percent: Double, updated: Date?) -> PlanUsageEntry {
            PlanUsageEntry(usage: PlanUsage(plan: nil, windows: [
                PlanUsage.Window(id: "w1", title: "5-hour window", usedPercent: percent,
                                 duration: PlanUsage.fiveHours, resetsAt: now.addingTimeInterval(3_600)),
            ], resetCredit: nil), updatedAt: updated)
        }
        let connected = AgentSessionSummary(
            id: UUID(1), title: "Ship the fix", project: "tinycast", harness: "Codex",
            state: .running, activity: nil, usage: ACPUsage(used: 21, size: 100, cost: nil),
            quota: pool(id: "main", meterID: "primary", percent: 36,
                        reset: now.addingTimeInterval(600)),
            updatedAt: nil, isConnected: true)
        let twin = AgentSessionSummary(
            id: UUID(2), title: "Draft the notes", project: "tinycast", harness: "Codex",
            state: .ready, activity: nil, usage: nil,
            quota: pool(id: "main", meterID: "primary", percent: 12),
            updatedAt: nil, isConnected: true)
        let closed = AgentSessionSummary(
            id: UUID(3), title: "Lost session", project: "tinycast", harness: "Codex",
            state: .idle, activity: nil, usage: ACPUsage(used: 5, size: 100, cost: nil),
            quota: pool(id: "main", meterID: "primary", percent: 90),
            updatedAt: nil, isConnected: false)
        let silent = AgentSessionSummary(
            id: UUID(4), title: "Signed out", project: "tinycast", harness: "Codex",
            state: .needsSignIn, activity: nil, usage: nil, quota: [],
            updatedAt: nil, isConnected: false)
        let fresh = [
            PlanUsage.Provider.claude: plan(.claude, percent: 34, updated: now),
            PlanUsage.Provider.chatGPT: plan(.chatGPT, percent: 7, updated: now.addingTimeInterval(-60)),
        ]
        let stale = [
            PlanUsage.Provider.claude: plan(.claude, percent: 34, updated: now.addingTimeInterval(-3_000)),
            PlanUsage.Provider.chatGPT: PlanUsageEntry(usage: nil, updatedAt: now, failed: true),
        ]
        let expired = [
            PlanUsage.Provider.claude: PlanUsageEntry(
                usage: PlanUsage(plan: nil, windows: [
                    PlanUsage.Window(id: "w1", title: "5-hour window", usedPercent: 34,
                                     duration: PlanUsage.fiveHours, resetsAt: now.addingTimeInterval(-60)),
                ], resetCredit: nil), updatedAt: now),
        ]

        let rows = AgentWidgetModel.usageRows(sessions: [connected, twin, closed, silent], plans: fresh, at: now)
        tryExpect(rows.count == 5, "one context, two meters, two plan windows, got \(rows.count)")
        tryExpect(rows[0].id == UUID(1).uuidString && rows[0].sessionID == UUID(1)
            && rows[0].fraction == 0.21, "the live session's context leads")
        tryExpect(rows[1].id == UUID(1).uuidString + "/main/primary" && rows[1].fraction == 0.36
            && rows[1].sessionID == UUID(1), "the session's meters follow its context")
        tryExpect(rows[1].caption == .reset(now.addingTimeInterval(600)), "a reported reset ticks")
        tryExpect(rows[2].id == UUID(2).uuidString + "/main/primary",
                  "two sessions sharing meter ids stay distinct rows")
        tryExpect(rows[2].fraction == 0.12 && rows[2].caption == .label(String(localized: "Quota")),
                  "a meter without a reset names the quota")
        tryExpect(rows[3].title == "Claude · 5-hour window" && rows[3].fraction == 0.34,
                  "plan windows come last")
        tryExpect(rows[4].fraction == 0.07, "the second provider's window follows")
        tryExpect(Set(rows.map(\.id)).count == rows.count, "row identities are unique")

        let staleRows = AgentWidgetModel.usageRows(sessions: [connected], plans: stale, at: now)
        tryExpect(staleRows.count == 2 && staleRows.allSatisfy { $0.sessionID != nil },
                  "a failed or stale plan entry shows no row")
        let expiredRows = AgentWidgetModel.usageRows(sessions: [connected], plans: expired, at: now)
        tryExpect(expiredRows.count == 2 && expiredRows.allSatisfy { $0.sessionID != nil },
                  "an expired plan window shows no row")
        tryExpect(
            AgentWidgetModel.usageRows(sessions: [], plans: fresh, at: now).map(\.fraction) == [0.34, 0.07],
            "plans alone still render")
        let disconnected = AgentWidgetModel.usageRows(sessions: [closed, silent], plans: fresh, at: now)
        tryExpect(disconnected.count == 2 && disconnected.allSatisfy { $0.sessionID == nil },
                  "a disconnected session reports neither context nor meters")
        let over = AgentSessionSummary(
            id: UUID(5), title: "Over the roof", project: "tinycast", harness: "Codex",
            state: .running, activity: nil, usage: nil,
            quota: pool(id: "main", meterID: "primary", percent: 128.5),
            updatedAt: nil, isConnected: true)
        tryExpect(
            AgentWidgetModel.usageRows(sessions: [over], plans: [:], at: now).first?.fraction == 1,
            "a meter over 100 clamps like a context does")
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
