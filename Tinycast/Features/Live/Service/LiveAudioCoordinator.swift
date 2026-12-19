import AVFoundation
import Foundation

@MainActor
final class LiveAudioCoordinator {
    var onPhrase: ((String) -> Void)?
    var onBargeIn: (() -> Void)?
    var onError: ((String) -> Void)?
    var onLevel: ((Float) -> Void)?
    var onSpeakingChanged: ((Bool) -> Void)?
    var bargeIn = true

    private let capture: SpeechVoiceCapture
    private let synthesizer = AVSpeechSynthesizer()
    private var active = false
    private var generation = 0
    private var sensitivity: Float = 0.5
    private var voiceFrames = 0
    private var silenceFrames = 0
    private var speechDetected = false
    private var speechMonitor: Task<Void, Never>?
    private var suppressAudioUntil: ContinuousClock.Instant?
    /// The last second of capture while the speaker plays, for the words a barge-in started with.
    private var suppressed = Data()
    private var interruption = LiveBargeInDetector()

    init(capture: SpeechVoiceCapture) { self.capture = capture }

    func startLocal(model: String, sensitivity: Float) async throws {
        try await start(model: model, sensitivity: sensitivity, microphone: true)
    }

    #if DEBUG
    func startFixture(model: String, sensitivity: Float) async throws {
        try await start(model: model, sensitivity: sensitivity, microphone: false)
    }
    #endif

    private func start(model: String, sensitivity: Float, microphone: Bool) async throws {
        stop()
        let token = generation
        let handlers = SpeechVoiceCapture.Handlers(
            audio: { [weak self] data, level in self?.receive(data, level: level) },
            deviceLost: { [weak self] in self?.fail("Microphone disconnected") },
            final: { [weak self] text in self?.onPhrase?(text) })
        guard capture.claim(.live, handlers: handlers) else {
            throw SpeechVoiceFailure(detail: "Microphone is already in use")
        }
        active = true
        self.sensitivity = min(max(sensitivity, 0), 1)
        do {
            capture.transcriber.onFailure = { [weak self] message in self?.fail(message) }
            try await capture.transcriber.start(model: model)
            guard token == generation else { throw CancellationError() }
            if microphone { try await capture.microphone.start(voiceProcessing: true) }
            guard token == generation else { throw CancellationError() }
        } catch {
            if token == generation { stop() }
            throw error
        }
    }

    func stop() {
        generation &+= 1
        stopSpeaking()
        if capture.owner == .live { capture.transcriber.onFailure = nil }
        capture.release(.live)
        active = false
        suppressed.removeAll()
        voiceFrames = 0
        silenceFrames = 0
        speechDetected = false
        interruption = LiveBargeInDetector()
    }

    func speak(_ text: String, voice: String?, rate: Float) {
        stopSpeaking()
        interruption.reset()
        suppressed.removeAll(keepingCapacity: true)
        let utterance = AVSpeechUtterance(string: text)
        if let voice { utterance.voice = AVSpeechSynthesisVoice(identifier: voice) }
        utterance.rate = min(max(rate, AVSpeechUtteranceMinimumSpeechRate), AVSpeechUtteranceMaximumSpeechRate)
        synthesizer.speak(utterance)
        onSpeakingChanged?(true)
        speechMonitor = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(100))
                guard let self, !Task.isCancelled else { return }
                if !self.synthesizer.isSpeaking {
                    self.speechMonitor = nil
                    self.suppressAudioUntil = .now.advanced(by: .milliseconds(800))
                    self.onSpeakingChanged?(false)
                    return
                }
            }
        }
    }

    func stopSpeaking() {
        let wasSpeaking = synthesizer.isSpeaking || speechMonitor != nil
        speechMonitor?.cancel()
        speechMonitor = nil
        synthesizer.stopSpeaking(at: .immediate)
        if wasSpeaking {
            suppressAudioUntil = .now.advanced(by: .milliseconds(800))
            onSpeakingChanged?(false)
        }
    }

    func receive(_ data: Data, level: Float) {
        guard active else { return }
        onLevel?(level)
        guard active, capture.owner == .live else { return }
        let speaking = synthesizer.isSpeaking || speechMonitor != nil
        let interrupted = interruption.observe(data, speaking: speaking, sensitivity: sensitivity)
        // Suppress speaker feedback until the capture path has acoustic echo cancellation.
        guard !speaking,
              suppressAudioUntil.map({ .now >= $0 }) ?? true else {
            if speaking, bargeIn, interrupted {
                interruption.reset()
                stopSpeaking()
                guard active, capture.owner == .live else { return }
                // The speaker covered the first words, so the recognizer gets what was held back.
                capture.transcriber.appendAudio(suppressed)
                suppressed.removeAll(keepingCapacity: true)
                suppressAudioUntil = .now
                onBargeIn?()
                return
            }
            suppressed = (suppressed + data).suffix(48_000)
            capture.transcriber.appendAudio(Data(repeating: 0, count: data.count))
            return
        }
        let frames = data.count / MemoryLayout<Float>.size
        guard frames > 0 else { return }
        let threshold = 0.12 - 0.105 * sensitivity
        if level >= threshold {
            voiceFrames += frames
            silenceFrames = 0
            if !speechDetected, voiceFrames >= 2_400 {
                speechDetected = true
                onBargeIn?()
            }
        } else {
            silenceFrames += frames
            if silenceFrames >= 12_800 {
                voiceFrames = 0
                speechDetected = false
            }
        }
        capture.transcriber.appendAudio(data)
    }

    private func fail(_ message: String) {
        stop()
        onError?(message)
    }
}
