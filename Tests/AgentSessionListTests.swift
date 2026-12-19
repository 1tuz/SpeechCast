import Foundation

@main
struct AgentSessionListTests {
    static func main() {
        activeFirst()
        relativeTime()
        resumePolicy()
        preflightDecision()
        probeQueue()
        print("Agent session list: passed")
    }

    static func activeFirst() {
        let now = Date()
        let entry = { (id: Int, state: AgentSessionState, updatedAt: Date?) in
            AgentSessionList.Entry(id: UUID(id), state: state, updatedAt: updatedAt)
        }
        let sessions = [
            entry(1, .idle, now.addingTimeInterval(-10)),  // newest idle
            entry(2, .running, now.addingTimeInterval(-3_600)),  // active, older
            entry(3, .idle, nil),  // idle without a date
            entry(4, .awaitingApproval, now.addingTimeInterval(-20)),
            entry(5, .idle, now.addingTimeInterval(-5_000)),  // oldest idle
            entry(6, .idle, now),  // newest of all, but idle
        ]
        let ordered = AgentSessionList.activeFirst(sessions)
        let ids = ordered.map(\.id)
        tryExpect(ids[0] == UUID(4), "approval session should lead, got \(ids[0])")
        tryExpect(ids[1] == UUID(2), "running session should follow, got \(ids[1])")
        tryExpect(ids[2] == UUID(6), "newest idle next, got \(ids[2])")
        tryExpect(ids[3] == UUID(1), "then the next idle by recency, got \(ids[3])")
        tryExpect(ids[4] == UUID(5), "older idle after, got \(ids[4])")
        tryExpect(ids[5] == UUID(3), "undated idle last, got \(ids[5])")
        tryExpect(AgentSessionList.activeFirst([]).isEmpty)
        tryExpect(AgentSessionList.activeFirst([entry(7, .idle, nil)]).map(\.id) == [UUID(7)])
    }

    static func relativeTime() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        let locale = Locale(identifier: "en_US")
        tryExpect(AgentRelativeTime.string(from: nil, now: now, locale: locale) == "")
        tryExpect(AgentRelativeTime.string(from: now, now: now, locale: locale) == "Now")
        tryExpect(
            AgentRelativeTime.string(from: now.addingTimeInterval(-59), now: now, locale: locale) == "Now")
        tryExpect(
            AgentRelativeTime.string(from: now.addingTimeInterval(-300), now: now, locale: locale) == "5m",
            "minutes")
        tryExpect(
            AgentRelativeTime.string(from: now.addingTimeInterval(-7_200), now: now, locale: locale) == "2h",
            "hours")
        tryExpect(
            AgentRelativeTime.string(from: now.addingTimeInterval(-3 * 86_400), now: now, locale: locale) == "3d",
            "days")
        let old = now.addingTimeInterval(-30 * 86_400)
        let expected = old.formatted(
            Date.FormatStyle(date: .abbreviated, time: .omitted, locale: locale))
        tryExpect(
            AgentRelativeTime.string(from: old, now: now, locale: locale) == expected,
            "an old date falls back to the date itself")
        // A future stamp must not print negative units.
        tryExpect(
            AgentRelativeTime.string(from: now.addingTimeInterval(120), now: now, locale: locale) == "Now",
            "clock skew clamps to Now")
    }

    /// The one resume fact the menu, header and blocker share: a stored, stopped, enabled session.
    static func resumePolicy() {
        tryExpect(
            AgentResumePolicy.canResume(
                hasSessionID: true, isConnected: false, isRunning: false, enabled: true, installed: true),
            "the plain stored session resumes")
        tryExpect(
            !AgentResumePolicy.canResume(
                hasSessionID: true, isConnected: true, isRunning: false, enabled: true, installed: true),
            "a connected session is not offered Resume")
        tryExpect(
            !AgentResumePolicy.canResume(
                hasSessionID: true, isConnected: false, isRunning: true, enabled: true, installed: true),
            "a running session is not offered Resume")
        tryExpect(
            !AgentResumePolicy.canResume(
                hasSessionID: false, isConnected: false, isRunning: false, enabled: true, installed: true),
            "a session without a stored id is not offered Resume")
        tryExpect(
            !AgentResumePolicy.canResume(
                hasSessionID: true, isConnected: false, isRunning: false, enabled: false, installed: true),
            "a disabled adapter is not offered Resume")
        tryExpect(
            !AgentResumePolicy.canResume(
                hasSessionID: true, isConnected: false, isRunning: false, enabled: true, installed: false),
            "a missing executable is not offered Resume")
    }

    /// Fresh skips, stale success re-asks on the next open, and only a re-picked failure retries.
    static func preflightDecision() {
        tryExpect(
            AgentPreflightPolicy.decision(isFresh: true, failedThisPick: false, isProbing: false)
                == .skip, "a fresh report skips the handshake")
        tryExpect(
            AgentPreflightPolicy.decision(isFresh: false, failedThisPick: false, isProbing: false)
                == .probe, "a stale successful report is re-probed on the next open")
        tryExpect(
            AgentPreflightPolicy.decision(isFresh: false, failedThisPick: true, isProbing: false)
                == .skip, "a failure this pick is never retried on its own")
        tryExpect(
            AgentPreflightPolicy.decision(isFresh: false, failedThisPick: false, isProbing: false)
                == .probe, "a failure whose harness was picked again is probed")
        tryExpect(
            AgentPreflightPolicy.decision(isFresh: false, failedThisPick: false, isProbing: true)
                == .skip, "an in-flight handshake is never doubled")
        tryExpect(
            AgentPreflightPolicy.decision(isFresh: true, failedThisPick: true, isProbing: false)
                == .skip, "fresh answers even over a stale failure mark")
    }

    /// One handshake at a time: run when free, queue latest-wins, never duplicate the running one.
    static func probeQueue() {
        tryExpect(AgentPreflightPolicy.queue(id: "a", running: nil, pending: nil) == .run,
                  "a free slot runs the request")
        tryExpect(AgentPreflightPolicy.queue(id: "b", running: "a", pending: nil) == .enqueue,
                  "a request while one runs queues behind it")
        tryExpect(AgentPreflightPolicy.queue(id: "a", running: "a", pending: nil) == .drop,
                  "a repeat of the running id is one handshake, not two")
        tryExpect(AgentPreflightPolicy.queue(id: "c", running: "a", pending: "b") == .enqueue,
                  "a third request replaces the queued one: a then c runs")
        tryExpect(AgentPreflightPolicy.queue(id: "b", running: "a", pending: "b") == .enqueue,
                  "re-queueing the pending id changes nothing that runs")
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
