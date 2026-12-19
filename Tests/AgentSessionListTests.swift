import Foundation

@main
struct AgentSessionListTests {
    static func main() {
        activeFirst()
        relativeTime()
        resumePolicy()
        busyPredicate()
        activePredicate()
        preflightDecision()
        probeQueue()
        print("Agent session list: passed")
    }

    /// The one busyness fact the guards, sidebar, panel and widgets share: a turn is in flight.
    static func busyPredicate() {
        tryExpect(AgentSessionState.running.isBusy, "a running turn is busy")
        tryExpect(AgentSessionState.awaitingApproval.isBusy, "a held approval keeps the turn busy")
        tryExpect(AgentSessionState.controllingComputer.isBusy, "Mac control keeps the turn busy")
        for state in [AgentSessionState.idle, .connecting, .ready, .needsSignIn, .failed] {
            tryExpect(!state.isBusy, "\(state) is not busy")
        }
    }

    /// The sidebar's Active section: busy or connected; failed, idle and sign-in stay Recent.
    static func activePredicate() {
        tryExpect(AgentSessionState.running.isActive, "a running turn is active")
        tryExpect(AgentSessionState.connecting.isActive, "a connecting session is active")
        tryExpect(AgentSessionState.awaitingApproval.isActive, "a held approval is active")
        tryExpect(AgentSessionState.controllingComputer.isActive, "Mac control is active")
        tryExpect(AgentSessionState.ready.isActive, "a live ready connection is active")
        for state in [AgentSessionState.idle, .needsSignIn, .failed] {
            tryExpect(!state.isActive, "\(state) is Recent, not Active")
        }
    }

    /// The probe serial queue: one running request, latest preflight wins, checks never cancel.
    static func probeQueue() {
        func request(_ number: Int, harnessID: String, preflight: Bool) -> AgentProbeQueue.Request {
            AgentProbeQueue.Request(
                harnessID: harnessID, isPreflight: preflight, id: UUID(number))
        }
        let checkA = request(1, harnessID: "a", preflight: false)
        let checkA2 = request(2, harnessID: "a", preflight: false)
        let checkB = request(3, harnessID: "b", preflight: false)
        let preflightB = request(4, harnessID: "c", preflight: true)
        let preflightC = request(5, harnessID: "d", preflight: true)

        // A request runs alone: dequeue hands out nothing while one runs (the Critical hole).
        var queue = AgentProbeQueue()
        tryExpect(queue.dequeue() == nil, "an empty queue hands out nothing")
        queue.enqueue(checkA)
        tryExpect(queue.dequeue() == checkA, "the only request runs")
        queue.enqueue(checkB)
        tryExpect(queue.running == checkA && queue.pending == [checkB], "a busy request queues")
        tryExpect(queue.dequeue() == nil, "dequeue never starts a second while one runs")
        tryExpect(queue.ids == ["a", "b"], "ids track running and pending")

        // One request per harness id, running or pending.
        queue.enqueue(checkA2)
        tryExpect(queue.pending == [checkB] && queue.running == checkA, "the running id is deduped")
        queue.enqueue(checkB)
        tryExpect(queue.pending == [checkB], "a pending id is deduped")

        // A preflight supersedes other preflights: pending removed, running reported cancelled.
        queue.enqueue(preflightB)
        tryExpect(queue.pending == [checkB, preflightB], "a check stays and waits its turn")
        queue.enqueue(preflightC)
        tryExpect(queue.pending == [checkB, preflightC] && queue.running == checkA,
                  "the queued preflight is superseded, the check stays")
        let cancelled = queue.enqueue(preflightB)
        tryExpect(cancelled.isEmpty && queue.pending == [checkB, preflightB],
                  "a queued preflight is superseded by the newest pick")
        queue.finishRunning()
        tryExpect(queue.dequeue() == checkB, "the earlier check keeps its turn")
        queue.finishRunning()
        tryExpect(queue.dequeue() == preflightB, "the superseding preflight follows")

        // A preflight over the RUNNING preflight reports it cancelled and frees the slot at once.
        let superseded = queue.enqueue(preflightC)
        tryExpect(superseded == [preflightB] && queue.running == nil && queue.pending == [preflightC],
                  "the running preflight is reported cancelled, its slot freed")
        tryExpect(queue.dequeue() == preflightC, "the next dequeue hands out the new request")

        // A check never cancels anything.
        queue = AgentProbeQueue()
        queue.enqueue(preflightB)
        tryExpect(queue.dequeue() == preflightB, "a preflight runs when free")
        queue.enqueue(checkA)
        tryExpect(queue.running == preflightB && queue.pending == [checkA],
                  "a check never cancels a running preflight")

        // finishRunning frees the slot for the queued head.
        queue.finishRunning()
        tryExpect(queue.running == nil && queue.dequeue() == checkA, "finish frees the slot")

        // cancel(where:) and cancelAll remove pending and running matches and report them.
        queue = AgentProbeQueue()
        queue.enqueue(preflightB)
        queue.enqueue(checkA)
        tryExpect(queue.dequeue() == preflightB, "preflight runs first for the cancel pin")
        let withdrawn = queue.cancel(where: \.isPreflight)
        tryExpect(withdrawn == [preflightB] && queue.running == nil && queue.pending == [checkA],
                  "cancel(where:) removes the running match and leaves checks")
        let all = queue.cancelAll()
        tryExpect(all == [checkA] && queue.ids.isEmpty, "cancelAll clears everything")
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

        // Active is busy or connected: a failed or sign-in session stays Recent at any recency.
        let mixed = [
            entry(11, .failed, now.addingTimeInterval(-1)),
            entry(12, .ready, now.addingTimeInterval(-7_200)),
            entry(13, .needsSignIn, now),
        ]
        tryExpect(
            AgentSessionList.activeFirst(mixed).map(\.id) == [UUID(12), UUID(13), UUID(11)],
            "ready leads as Active, then the recent sign-in and failed sessions")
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

    /// The one resume fact: a stored, stopped, enabled session whose harness can reconnect.
    static func resumePolicy() {
        tryExpect(
            AgentResumePolicy.canResume(
                canReconnect: true, hasSessionID: true, isConnected: false, isRunning: false,
                enabled: true, installed: true),
            "the plain stored session resumes")
        tryExpect(
            AgentResumePolicy.canResume(
                canReconnect: nil, hasSessionID: true, isConnected: false, isRunning: false,
                enabled: true, installed: true),
            "no recorded fact anywhere still offers Resume, for the prototype-era records")
        tryExpect(
            !AgentResumePolicy.canResume(
                canReconnect: false, hasSessionID: true, isConnected: false, isRunning: false,
                enabled: true, installed: true),
            "a harness that recorded no reconnect is not offered Resume")
        tryExpect(
            !AgentResumePolicy.canResume(
                canReconnect: true, hasSessionID: true, isConnected: true, isRunning: false,
                enabled: true, installed: true),
            "a connected session is not offered Resume")
        tryExpect(
            !AgentResumePolicy.canResume(
                canReconnect: true, hasSessionID: true, isConnected: false, isRunning: true,
                enabled: true, installed: true),
            "a running session is not offered Resume")
        tryExpect(
            !AgentResumePolicy.canResume(
                canReconnect: true, hasSessionID: false, isConnected: false, isRunning: false,
                enabled: true, installed: true),
            "a session without a stored id is not offered Resume")
        tryExpect(
            !AgentResumePolicy.canResume(
                canReconnect: true, hasSessionID: true, isConnected: false, isRunning: false,
                enabled: false, installed: true),
            "a disabled adapter is not offered Resume")
        tryExpect(
            !AgentResumePolicy.canResume(
                canReconnect: true, hasSessionID: true, isConnected: false, isRunning: false,
                enabled: true, installed: false),
            "a missing executable is not offered Resume")

        // A resume sends no prompt, so the connection is what proves it went through.
        tryExpect(
            AgentResumePolicy.notesMissingServers(isConnected: true, grantedServers: 0),
            "a connected resume without tools owes the transcript the sentence")
        tryExpect(
            !AgentResumePolicy.notesMissingServers(isConnected: true, grantedServers: 2),
            "a connected resume with tools says nothing")
        tryExpect(
            !AgentResumePolicy.notesMissingServers(isConnected: false, grantedServers: 0),
            "a resume that never connected says nothing")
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
