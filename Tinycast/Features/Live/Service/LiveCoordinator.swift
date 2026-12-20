import AppKit
import AVFoundation

@MainActor
final class LiveCoordinator {
    private unowned let core: AppCore
    private let panel = LivePanelController()
    private let view = LivePanelState()
    private let audio: LiveAudioCoordinator
    private let computer: LiveComputer
    private let planner = LiveLocalPlanner()
    private let agent = LiveAgentSession()
    private var document = LiveDocument()
    /// The Agents row Live writes to when no agent session carries the conversation itself.
    private var transcript: AgentSession?
    private(set) var isActive = false
    private var preferences = LivePreferences()
    private var capture: Task<Void, Never>?
    private var starting: Task<Void, Never>?
    private var agentStart: Task<Void, Never>?
    private var turn: Task<Void, Never>?
    private var watchdog: Task<Void, Never>?
    private var lastActivity = ContinuousClock.now
    private var lastEscape: TimeInterval = 0
    private var monitors: [Any] = []
    private var generation = 0
    private var captureID = 0
    private var activeCall: (id: String, title: String)?
    private var messages: [String] = []
    private var completed: [String] = []
    private var lastRequest = ""
    private var pending: [LiveIntent] = []
    private var needsApproval = false
    private var agentTurnPaused = false
    private var computerUseServer: String?
    private var startupQueue: [String] = []
    private var notedAgentStatus: LivePanelStatus?

    init(core: AppCore) {
        self.core = core
        audio = LiveAudioCoordinator(capture: core.speechVoiceCapture)
        computer = LiveComputer(core: core)
        view.onMute = { [weak self] in self?.mute() }
        view.onPause = { [weak self] in self?.pauseOrResume() }
        view.onStop = { [weak self] in self?.stop() }
        view.onOpenAgents = { [weak self] in
            guard let self, let session = agent.session ?? transcript else { return }
            core.agents.show(session)
        }
        view.onOpenSettings = { [weak self] in
            self?.core.settingsCoordinator.showSettings(tab: .live)
        }
        view.onDelegate = { [weak self] in self?.stageDraft() }
        view.onSubmit = { [weak self] in self?.submit($0) }
        audio.onLevel = { [weak self] in self?.view.level = $0 }
        audio.onPhrase = { [weak self] phrase in
            guard let self, !view.isMuted, isActive else { return }
            submit(phrase)
        }
        audio.onBargeIn = { [weak self] in
            guard let self, isActive, !view.isPaused else { return }
            lastActivity = .now
            note("barge-in")
        }
        audio.onError = { [weak self] message in self?.recover(message) }
        audio.onSpeakingChanged = { [weak self] speaking in
            guard let self, isActive, !view.isPaused else { return }
            note("speaking=\(speaking)")
            if speaking { view.status = .speaking } else if view.status == .speaking { view.status = .listening }
        }
        agent.onEvent = { [weak self] in self?.agentEvent($0) }
    }

    func toggle() {
        guard ProcessRole.current == .main else { return }
        guard !isActive else { stop(); return }
        // A second toggle while the consent question is up answers it with Cancel.
        guard starting == nil else {
            starting?.cancel()
            starting = nil
            return
        }
        starting = Task { [weak self] in
            guard let self else { return }
            defer { if !Task.isCancelled { starting = nil } }
            await start()
        }
    }

    func stop() {
        guard isActive else { return }
        interrupt()
        computer.stop()
        agent.closeWhenDone()
        agentStart?.cancel()
        agentStart = nil
        releaseMicrophone()
        watchdog?.cancel()
        watchdog = nil
        for monitor in monitors { NSEvent.removeMonitor(monitor) }
        monitors.removeAll()
        lastEscape = 0
        transcript?.liveEnd()
        transcript = nil
        isActive = false
        messages.removeAll()
        completed.removeAll()
        pending.removeAll()
        lastRequest = ""
        startupQueue.removeAll()
        computerUseServer = nil
        agentTurnPaused = false
        notedAgentStatus = nil
        document = LiveDocument()
        panel.hide()
        note("stop")
    }

    private func start() async {
        let preferences = core.settings.livePreferences
        let request = consent(for: preferences)
        let choice = await core.choose(
            title: String(localized: "Start SpeechCast Live?"),
            message: LiveConsent.message(request), symbol: "waveform.circle.fill",
            options: [
                DialogAction(title: String(localized: "Start Listening")),
                DialogAction(title: String(localized: "Text Only")),
                DialogAction(title: String(localized: "Cancel"), role: .cancel),
            ],
            defaultIndex: 0, tone: .neutral)
        guard choice != 2, !Task.isCancelled, !isActive, preferences == core.settings.livePreferences,
              request == consent(for: preferences) else { return }
        computerUseServer = request.computerUse
        open(preferences, listening: choice == 0)
    }

    private func consent(for preferences: LivePreferences) -> LiveConsent.Request {
        var request = LiveConsent.Request(
            screenRecording: Permissions.hasScreenRecording(),
            accessibility: Permissions.isAccessibilityTrusted())
        guard !preferences.agent.isEmpty else { return request }
        request.agent = agentTitle(preferences.agent)
        request.folder = preferences.folder.isEmpty ? NSHomeDirectory() : preferences.folder
        if preferences.grantsComputerUse, !core.settings.agentComputerUse.isEmpty {
            request.computerUse = core.settings.agentComputerUse
        }
        return request
    }

    private func open(_ preferences: LivePreferences, listening: Bool) {
        adopt(preferences)
        document = LiveDocument()
        isActive = true
        transcript = preferences.agent.isEmpty ? core.agents.makeLiveSession() : nil
        view.isPaused = false
        view.isMuted = true
        view.isExpanded = true
        view.transcription = ""
        view.action = String(localized: "Type a message or turn on the microphone.")
        view.status = .listening
        view.progress = nil
        view.agent = agentTitle(preferences.agent)
        view.model = preferences.localModel.isEmpty ? String(localized: "Speech Runtime") : preferences.localModel
        panel.show(model: view)
        startMonitoring()
        if !preferences.agent.isEmpty { connectAgent() }
        if listening { requestMicrophone(consented: true) }
        note("open agent=\(preferences.agent) mode=\(preferences.controlMode)")
    }

    private func connectAgent() {
        agentStart?.cancel()
        let preferences = preferences
        view.status = .thinking
        view.action = String(localized: "Connecting…")
        agentStart = Task { [weak self] in
            guard let self, !Task.isCancelled, isActive else { return }
            let connected = await agent.start(
                in: core.agents, preferences: preferences, computerUse: computerUseServer)
            guard isActive, !Task.isCancelled else { return }
            agentStart = nil
            let queued = startupQueue.count
            if !connected {
                startupQueue.removeAll()
                if view.status != .error {
                    view.status = .error
                    view.action = LiveAgentSession.Failure.unavailable.localizedDescription
                }
            } else {
                flushStartupQueue()
            }
            note("agent connected=\(connected) queued=\(queued)")
        }
    }

    private func flushStartupQueue() {
        guard grantsAreCurrent, !view.isPaused, !startupQueue.isEmpty, agent.isConnected else { return }
        let prompt = startupQueue.joined(separator: "\n")
        startupQueue.removeAll()
        agent.send(prompt)
    }

    private func agentTitle(_ id: String) -> String {
        core.agentSettings.configuration.all.first { $0.id == id }?.title ?? id
    }

    private func backendTitle(_ id: String) -> String {
        if id.isEmpty { return "" }
        if id == LiveRouting.freefallClient { return "Freefall" }
        return UUID(uuidString: id).flatMap { core.mcpSettings.server(id: $0)?.title } ?? id
    }

    private func startMonitoring() {
        lastActivity = .now
        if let local = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { [weak self] event in
            self?.key(event)
            return event
        }) { monitors.append(local) }
        if let global = NSEvent.addGlobalMonitorForEvents(matching: .keyDown, handler: { [weak self] event in
            self?.key(event)
        }) { monitors.append(global) }
        watchdog = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(500))
                guard let self, !Task.isCancelled, isActive else { return }
                let current = core.settings.livePreferences
                let limit = max(30, min(3600, preferences.inactivityTimeout))
                if ContinuousClock.now - lastActivity >= .seconds(limit)
                    || !grantsAreCurrent {
                    stop()
                    return
                }
                if current.changesScope(comparedTo: preferences) || !computer.valid {
                    if turn != nil { interrupt() }
                    computer.stop()
                }
                if current != preferences { adopt(current) }
            }
        }
    }

    private var grantsAreCurrent: Bool {
        !core.settings.livePreferences.changesGrants(comparedTo: preferences)
            && (!preferences.grantsComputerUse || (computerUseServer ?? "") == core.settings.agentComputerUse)
    }

    private func adopt(_ current: LivePreferences) {
        preferences = current
        audio.bargeIn = current.bargeIn
        view.mode = current.controlMode
        view.backend = backendTitle(current.backend)
    }

    private func key(_ event: NSEvent) {
        guard event.keyCode == 53, !event.isARepeat else { return }
        if lastEscape > 0, event.timestamp - lastEscape < 0.6 { stop() }
        lastEscape = event.timestamp
    }

    private func mute() {
        if view.isMuted { requestMicrophone() } else { releaseMicrophone() }
    }

    private func releaseMicrophone() {
        captureID &+= 1
        capture?.cancel()
        capture = nil
        audio.stop()
        view.isMuted = true
        view.isMicrophoneActive = false
        view.level = 0
    }

    private func requestMicrophone(consented: Bool = false) {
        guard capture == nil, !view.isPaused else { return }
        captureID &+= 1
        let key = captureID
        capture = Task { [weak self] in
            guard let self, isActive, key == captureID else { return }
            defer { if key == captureID { capture = nil } }
            if consented {
                await openAudio(key: key)
                return
            }
            let granted = await core.confirm(
                title: String(localized: "Start continuous listening?"),
                message: String(localized: "Speech Runtime transcribes locally until you mute or stop Live."),
                symbol: "mic.fill", confirmTitle: String(localized: "Start Listening"),
                tone: .neutral, confirmRole: .standard, dismissTitle: String(localized: "Text Only"))
            guard granted, key == captureID, !Task.isCancelled else { return }
            await openAudio(key: key)
        }
    }

    private func openAudio(key: Int) async {
        do {
            view.status = .reconnecting
            let selected = preferences.localModel.isEmpty
                ? UserDefaults.standard.string(forKey: "speechVoice.model") ?? "" : preferences.localModel
            let status = await core.speechRuntime.ensureRunning(model: selected)
            guard key == captureID, !Task.isCancelled else { return }
            guard case .ready(let listed) = status else { throw SpeechVoiceFailure(detail: status.summary) }
            let available = listed.filter { $0.capabilities?.streamingSessions == true }
            let model = selected.isEmpty ? available.first(where: { $0.loaded == true }) ?? available.first
                : available.first { $0.model == selected }
            guard let model else { throw LiveFailure.noSpeech }
            let sensitivity = Float(preferences.speechSensitivity)
            #if DEBUG
            if let fixture = LiveFixture.items {
                try await audio.startFixture(model: model.model, sensitivity: sensitivity)
                guard key == captureID, !Task.isCancelled else { return }
                view.isMuted = false
                view.status = .listening
                view.action = model.model
                note("fixture start \(model.model)")
                try await LiveFixture.feed(fixture, to: audio) { [weak self] in self?.note($0) }
                note("fixture end")
                return
            }
            #endif
            try await audio.startLocal(model: model.model, sensitivity: sensitivity)
            guard key == captureID, !Task.isCancelled else { return }
            view.action = model.model
            view.isMuted = false
            view.isMicrophoneActive = true
            view.status = .listening
            note("microphone on \(model.model)")
        } catch {
            guard key == captureID, !Task.isCancelled else { return }
            releaseMicrophone()
            view.status = .error
            view.action = error.localizedDescription
            note("audio error \(error.localizedDescription)")
        }
    }

    private func recover(_ message: String) {
        guard isActive, !view.isMuted else { return }
        interrupt()
        releaseMicrophone()
        view.action = message
        view.status = .reconnecting
        note("audio recover \(message)")
        let key = captureID
        capture = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard let self, key == captureID, !Task.isCancelled else { return }
            await openAudio(key: key)
            if key == captureID { capture = nil }
        }
    }

    private func interrupt() {
        generation &+= 1
        turn?.cancel()
        turn = nil
        audio.stopSpeaking()
        planner.stop()
        computer.cancel()
        document.stop()
        agent.cancelTurn()
        if let call = activeCall {
            transcript?.liveTool(id: call.id, title: call.title, finished: true, failed: true)
            activeCall = nil
        }
        if needsApproval { pending.removeAll() }
        needsApproval = false
        view.progress = nil
        view.status = .listening
        transcript?.liveState(.ready)
    }

    private func pauseOrResume() {
        lastActivity = .now
        if view.isPaused {
            view.isPaused = false
            view.status = .listening
            view.action = ""
            if !startupQueue.isEmpty {
                flushStartupQueue()
            } else if agentTurnPaused {
                agentTurnPaused = false
                agent.send(LiveAgentSession.Prompt.resume)
            } else if !pending.isEmpty {
                execute(pending)
            }
        } else {
            agentTurnPaused = agent.isRunning
            interrupt()
            view.isPaused = true
            view.status = .paused
            view.action = String(localized: "Say “continue” or use Resume.")
            transcript?.liveState(.idle)
        }
        note("paused=\(view.isPaused)")
    }

    private func resume() {
        if view.isPaused {
            pauseOrResume()
        } else if agent.isConnected, !agent.isRunning {
            agent.send(LiveAgentSession.Prompt.resume)
        }
    }

    private func recap() {
        interrupt()
        guard agent.isConnected else {
            execute([.recap])
            return
        }
        agent.recap()
    }

    private func stageDraft() {
        guard !lastRequest.isEmpty else { return }
        if !view.isPaused { pauseOrResume() }
        releaseMicrophone()
        core.agents.stageLiveDraft(lastRequest)
    }

    private func submit(_ text: String) {
        guard isActive, !text.isEmpty else { return }
        guard grantsAreCurrent else { stop(); return }
        let route = LiveRouting.route(text, agent: preferences.agent, controlMode: preferences.controlMode,
                                      skills: preferences.skills)
        guard !view.isPaused || route.allowedWhilePaused else { return }
        lastActivity = .now
        if !LiveScope.sensitive(text) { note("phrase \(text)") }
        switch route {
        case .stop: stop()
        case .pause: if !view.isPaused { pauseOrResume() }
        case .resume: resume()
        case .recap: recap()
        case .handoff: stageDraft()
        case .inspect: performLocally(text, [.inspect])
        case .guide(let label): performLocally(text, [.guide(label)])
        case .local(let steps): performLocally(text, steps)
        case .agent(let prompt): performWithAgent(prompt)
        }
    }

    /// Keeps a sensitive phrase on this Mac: nothing downstream ever sees it.
    private func record(_ text: String) -> Bool {
        guard !LiveScope.sensitive(text) else {
            view.status = .error
            view.action = LiveFailure.confidential.localizedDescription
            return false
        }
        let request = String(text.prefix(4000))
        view.transcription = request
        lastRequest = request
        messages.append(request)
        messages = Array(messages.suffix(30))
        transcript?.liveUser(request)
        return true
    }

    private func performLocally(_ text: String, _ steps: [LiveIntent]) {
        interrupt()
        guard record(text) else { return }
        execute(steps)
    }

    private func performWithAgent(_ text: String) {
        interrupt()
        guard record(text) else { return }
        // The adapter needs seconds to start; what was said meanwhile is the request, not a mistake.
        if agentStart != nil, startupQueue.count < 8 {
            startupQueue.append(text)
            return
        }
        guard agent.isConnected else {
            view.status = .error
            view.action = LiveAgentSession.Failure.unavailable.localizedDescription
            note("agent unavailable")
            return
        }
        agent.send(text)
    }

    private func agentEvent(_ event: LiveAgentSession.Event) {
        guard isActive else { return }
        switch event {
        case .status(let status):
            if status == .error {
                view.status = .error
            } else if !view.isPaused, view.status != .speaking {
                view.status = status
            }
            if status != notedAgentStatus {
                notedAgentStatus = status
                note("agent \(status.title)")
            }
        case .action(let text):
            view.action = text
        case .progress(let progress):
            view.progress = progress
        case .approval:
            speak(String(localized: "The agent is waiting for your approval."))
        case .reply(let speech):
            view.action = speech
            note("agent reply \(speech.prefix(120))")
            speak(speech)
        case .failure(let message):
            view.status = .error
            view.action = message
            note("agent failure \(message)")
        }
    }

    private func speak(_ text: String) {
        guard preferences.voiceResponses, !view.isPaused else { return }
        let voice = preferences.voice.isEmpty
            ? AVSpeechSynthesisVoice(language: language)?.identifier : preferences.voice
        audio.speak(text, voice: voice, rate: Float(preferences.voiceRate) * AVSpeechUtteranceDefaultSpeechRate)
    }

    private func execute(_ steps: [LiveIntent]) {
        guard !steps.isEmpty, isActive else { return }
        generation &+= 1
        let id = generation
        pending = steps
        turn = Task { [weak self] in
            guard let self, id == generation, !Task.isCancelled else { return }
            defer {
                if id == generation {
                    turn = nil
                    pending.removeAll()
                    view.progress = nil
                    transcript?.liveState(.ready)
                }
            }
            do {
                for (index, step) in steps.enumerated() {
                    try validate(id)
                    view.progress = steps.count > 1 ? Double(index) / Double(steps.count) : nil
                    pending = Array(steps.dropFirst(index + 1))
                    phase(.thinking)
                    let result = try await perform(step, id: id)
                    try validate(id)
                    finishCall(failed: false)
                    view.action = result
                    transcript?.liveReply(result)
                    note("local step done: \(result.replacingOccurrences(of: "\n", with: " | ").prefix(140))")
                    messages.append(result)
                    if step != .recap { completed = Array((completed + [result]).suffix(8)) }
                    lastActivity = .now
                    view.status = .listening
                    if index == steps.count - 1 { speak(result) }
                }
            } catch {
                guard id == generation, !Task.isCancelled else { return }
                finishCall(failed: true)
                view.action = error.localizedDescription
                view.status = .error
                transcript?.liveReply(view.action)
                computer.cancel()
                note("local error \(error.localizedDescription)")
            }
        }
    }

    private func validate(_ id: Int) throws {
        try Task.checkCancellation()
        guard id == generation, isActive, preferences == core.settings.livePreferences else {
            throw CancellationError()
        }
    }

    private func phase(_ status: LivePanelStatus) {
        view.status = status
        switch status {
        case .approval: transcript?.liveState(.awaitingApproval)
        case .controlling: transcript?.liveState(.controllingComputer)
        default: transcript?.liveState(.running)
        }
    }

    private var language: String {
        preferences.language.isEmpty ? Locale.preferredLanguages.first ?? "en" : preferences.language
    }

    private func beginCall(_ title: String) {
        let id = UUID().uuidString
        activeCall = (id, title)
        view.action = title
        transcript?.liveTool(id: id, title: title, finished: false, failed: false)
    }

    private func finishCall(failed: Bool) {
        if let call = activeCall {
            transcript?.liveTool(id: call.id, title: call.title, finished: true, failed: failed)
        }
        activeCall = nil
    }

    private func perform(_ intent: LiveIntent, id: Int) async throws -> String {
        switch intent {
        case .create, .append, .undo:
            guard LiveScope.allows("com.apple.TextEdit", allowed: preferences.allowApps, denied: preferences.denyApps),
                  preferences.targetBundleID.isEmpty || preferences.targetBundleID == "com.apple.TextEdit"
            else { throw LiveFailure.scope }
            guard preferences.controlMode != "dry-run", preferences.controlMode != "guide" else {
                return String(localized: "Preview only. No input was sent.")
            }
            beginCall("TextEdit")
            phase(.approval)
            needsApproval = true
            let approved = await core.confirm(
                title: String(localized: "Open a new draft version in TextEdit?"),
                message: view.transcription, symbol: "doc.text", confirmTitle: String(localized: "Allow once"),
                tone: .neutral, confirmRole: .standard)
            try validate(id)
            needsApproval = false
            guard approved else { throw LiveFailure.refused }
            phase(.working)
            switch intent {
            case .create(let text): try await document.create(text)
            case .append(let text): try await document.append("\n" + text)
            default: try await document.undo()
            }
            return String(localized: "Opened a new draft version in TextEdit.")
        case .recap:
            return completed.isEmpty ? String(localized: "No completed steps yet.") : completed.joined(separator: "\n")
        case .inspect:
            beginCall(String(localized: "Observing Screen"))
            phase(.observing)
            let summary = try await computer.inspect(preferences)
            return summary.prefix(8).joined(separator: "\n")
        case .press, .guide, .type:
            beginCall(backendTitle(preferences.backend))
            return try await computer.perform(intent, preferences: preferences) { [weak self] status in
                guard let self, id == generation else { return }
                needsApproval = status == .approval
                phase(status)
            }
        case .question:
            guard !preferences.localPlannerModel.isEmpty else { throw LiveFailure.noPlan }
            var elements: [String] = []
            if !preferences.backend.isEmpty, !preferences.targetBundleID.isEmpty {
                phase(.observing)
                elements = try await computer.inspect(preferences)
                try validate(id)
            }
            phase(.thinking)
            return try await planner.reply(model: preferences.localPlannerModel, language: language,
                                           turns: messages, elements: elements)
        case .stop, .pause, .resume, .handoff: throw LiveFailure.refused
        }
    }

    /// Verification without a screen recording: each state change lands in a file a harness can read.
    private func note(_ line: String) {
        #if DEBUG
        guard let path = ProcessInfo.processInfo.environment["SPEECHCAST_LIVE_LOG"] else { return }
        let entry = "\(Date().formatted(.iso8601)) [\(view.status.title)] \(line)\n"
        if !FileManager.default.fileExists(atPath: path) {
            FileManager.default.createFile(atPath: path, contents: nil)
        }
        guard let handle = FileHandle(forWritingAtPath: path) else { return }
        defer { try? handle.close() }
        _ = try? handle.seekToEnd()
        try? handle.write(contentsOf: Data(entry.utf8))
        #endif
    }
}
