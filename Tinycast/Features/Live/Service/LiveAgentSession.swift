import Foundation
import Observation

/// Live's hold on one ACP session: phrases go in as prompts, and an interruption cancels the turn first.
@MainActor
final class LiveAgentSession {
    enum Failure: LocalizedError {
        case unavailable, needsSignIn

        var errorDescription: String? {
            switch self {
            case .unavailable: String(localized: "Choose an installed agent in Live settings.")
            case .needsSignIn: String(localized: "Sign in to the agent from the Agents window.")
            }
        }
    }

    enum Event {
        case status(LivePanelStatus), action(String), progress(Double?), approval, reply(String), failure(String)
    }

    /// Prompts are model input, so they stay in one language and are never localized.
    enum Prompt {
        static let resume = "Continue the task from where you stopped. Keep everything you already did."
        static let recap = """
        Without taking any new action, briefly list what you have already done in this task and what remains.
        """
    }

    private(set) var session: AgentSession?
    private var generation = UUID()
    /// A phrase that arrived mid-turn; it follows once the cancelled turn has settled.
    private var pendingPrompt: String?
    private var wasRunning = false
    private var silenced = false
    private var announcedApproval = false
    private var reportedFailure = false
    var onEvent: ((Event) -> Void)?

    var isConnected: Bool { session?.isConnected == true }
    var isRunning: Bool { session?.isRunning == true }

    /// True once the adapter answered; a sign-in or a failed start is reported and keeps the session listed.
    func start(in agents: AgentCoordinator, preferences: LivePreferences, computerUse: String?) async -> Bool {
        closeWhenDone()
        let operation = generation
        let started = await agents.startLiveAgent(preferences, computerUseName: computerUse)
        guard generation == operation, !Task.isCancelled else {
            if let started { Task { await started.close() } }
            return false
        }
        guard let session = started else {
            onEvent?(.failure(Failure.unavailable.localizedDescription))
            return false
        }
        self.session = session
        wasRunning = false
        publish(session)
        track(session)
        return session.isConnected
    }

    /// The phrase goes to the agent; mid-turn it first cancels that turn, then follows in the same session.
    func send(_ text: String) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, let session else { return }
        guard session.isConnected else {
            pendingPrompt = text
            onEvent?(.action(String(localized: "Waiting for the agent…")))
            return
        }
        guard session.isRunning else {
            session.send(text)
            return
        }
        pendingPrompt = text
        if !silenced {
            silenced = true
            session.cancel()
        }
        onEvent?(.action(String(localized: "Stopping the agent…")))
    }

    func resume() { send(Prompt.resume) }

    func recap() { send(Prompt.recap) }

    /// Ends the running turn and keeps what the agent already did.
    func cancelTurn() {
        pendingPrompt = nil
        guard let session, session.isRunning, !silenced else { return }
        silenced = true
        session.cancel()
    }

    // A new session can start while its predecessor finishes the close handshake.
    func closeWhenDone() {
        generation = UUID()
        pendingPrompt = nil
        wasRunning = false
        silenced = false
        announcedApproval = false
        reportedFailure = false
        guard let session else { return }
        self.session = nil
        Task { await session.close() }
    }

    private func track(_ session: AgentSession) {
        withObservationTracking {
            _ = session.state
            _ = session.activity
            _ = session.transcript
        } onChange: { [weak self, weak session] in
            Task { @MainActor [weak self, weak session] in
                guard let self, let session, self.session === session else { return }
                self.refresh(session)
                self.track(session)
            }
        }
    }

    private func refresh(_ session: AgentSession) {
        let running = session.isRunning
        let speech = wasRunning && !running ? turnEnded(session) : nil
        wasRunning = running
        guard self.session === session else { return }
        publish(session)
        if let speech { onEvent?(.reply(speech)) }
    }

    private func turnEnded(_ session: AgentSession) -> String? {
        if pendingPrompt != nil {
            // The held phrase follows from `publish`, once the session reports ready.
            silenced = false
            return nil
        }
        defer { silenced = false }
        guard !silenced, session.state == .ready, !Self.wasCancelled(session),
              let text = session.transcript.lastMessage?.text else { return nil }
        return LiveSpeechText.speech(text)
    }

    /// A stop pressed in the Agents window reads like Live's own: no half answer is spoken.
    private static func wasCancelled(_ session: AgentSession) -> Bool {
        for item in session.transcript.items.reversed() {
            if case .status(_, .cancelled) = item { return true }
            if case .message = item { return false }
        }
        return false
    }

    private func publish(_ session: AgentSession) {
        if session.isRunning { onEvent?(.progress(Self.progress(of: session))) }
        switch session.state {
        case .connecting:
            onEvent?(.status(.thinking))
            onEvent?(.action(String(localized: "Connecting…")))
        case .ready:
            onEvent?(.status(.listening))
            flushPending(session)
        case .idle:
            onEvent?(.status(.listening))
            if !session.isConnected { fail(String(localized: "The agent session was closed.")) }
        case .running:
            onEvent?(.status(Self.status(of: session)))
            onEvent?(.action(Self.action(of: session)))
        case .awaitingApproval:
            onEvent?(.status(.approval))
            onEvent?(.action(String(localized: "Open Agents to allow or deny.")))
            if !announcedApproval {
                announcedApproval = true
                onEvent?(.approval)
            }
        case .controllingComputer:
            onEvent?(.status(.controlling))
            onEvent?(.action(Self.action(of: session)))
        case .needsSignIn:
            fail(Failure.needsSignIn.localizedDescription)
        case .failed:
            fail(session.failure ?? String(localized: "The agent stopped."))
        }
        if session.state != .awaitingApproval { announcedApproval = false }
        if session.state != .failed { reportedFailure = false }
    }

    private func flushPending(_ session: AgentSession) {
        guard let prompt = pendingPrompt, !session.isRunning else { return }
        pendingPrompt = nil
        silenced = false
        session.send(prompt)
    }

    private func fail(_ message: String) {
        guard !reportedFailure else { return }
        reportedFailure = true
        onEvent?(.status(.error))
        onEvent?(.failure(message))
    }

    /// An open tool that only looks at the screen reads as observing; any other open tool as work.
    private static func status(of session: AgentSession) -> LivePanelStatus {
        guard let call = session.transcript.runningToolCalls.last else { return .thinking }
        if let server = session.computerUseServer, ComputerUsePolicy.isComputerUse(call, server: server),
           ComputerUsePolicy.action(of: call) == .observe {
            return .observing
        }
        return .working
    }

    private static func action(of session: AgentSession) -> String {
        if let call = session.transcript.runningToolCalls.last { return call.title }
        let tail = session.transcript.lastMessage?.text ?? ""
        return tail.isEmpty ? String(localized: "Thinking…") : String(tail.suffix(160))
    }

    private static func progress(of session: AgentSession) -> Double? {
        session.plans.progress.map { Double($0.done) / Double(max($0.total, 1)) }
    }
}
