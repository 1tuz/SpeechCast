import Foundation

@main
struct AgentSessionListTests {
    static func main() {
        activeFirst()
        relativeTime()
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
