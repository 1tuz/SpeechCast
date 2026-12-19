#if DEBUG
import AVFoundation

/// Feeds recorded speech where the microphone would be; `path.wav` plays a file, `wait=2` keeps silence.
enum LiveFixture {
    struct Item: Equatable {
        var file: URL?
        var seconds: TimeInterval = 0
    }

    static var items: [Item]? {
        ProcessInfo.processInfo.environment["SPEECHCAST_LIVE_WAV"]?.split(separator: ":").map { entry in
            let text = String(entry)
            guard text.hasPrefix("wait=") else { return Item(file: URL(fileURLWithPath: text)) }
            return Item(seconds: Double(text.dropFirst(5)) ?? 0)
        }
    }

    /// One float32 mono frame at 16 kHz, in bytes: the capture path's own packet size.
    private static let frameBytes = 3200

    /// Silence after every file, in audio seconds.
    private static let gap: TimeInterval = 2.4

    @concurrent
    private static func samples(_ url: URL) async throws -> Data {
        let file = try AVAudioFile(forReading: url)
        let format = file.processingFormat
        guard file.length > 0, file.length < 16_000 * 60, format.sampleRate == 16_000,
              format.channelCount == 1, format.commonFormat == .pcmFormatFloat32,
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(file.length))
        else { throw LiveFailure.noSpeech }
        try file.read(into: buffer)
        guard let samples = buffer.floatChannelData?[0] else { throw LiveFailure.noSpeech }
        return Data(bytes: samples, count: Int(buffer.frameLength) * MemoryLayout<Float>.size)
    }

    @MainActor
    static func feed(_ items: [Item], to audio: LiveAudioCoordinator, progress: (String) -> Void) async throws {
        let clock = ContinuousClock()
        let began = clock.now
        for item in items {
            if let url = item.file {
                let pcm = try await samples(url)
                progress(String(format: "feed %@ %.2fs at t+%.2fs", url.lastPathComponent, Double(pcm.count) / 64_000,
                                elapsed(clock.now - began)))
                try await stream(pcm, to: audio)
                progress(String(format: "fed %@ at t+%.2fs", url.lastPathComponent, elapsed(clock.now - began)))
            }
            try await stream(Data(count: Int((item.seconds + gap) * 64_000)), to: audio)
        }
        progress(String(format: "feed end at t+%.2fs", elapsed(clock.now - began)))
    }

    private static func elapsed(_ duration: Duration) -> Double {
        let (seconds, attoseconds) = duration.components
        return Double(seconds) + Double(attoseconds) * 1e-18
    }

    /// Paces off the main actor and sleeps until a running deadline, so a busy or late wake never adds up.
    private nonisolated static func stream(_ pcm: Data, to audio: LiveAudioCoordinator) async throws {
        let clock = ContinuousClock()
        var deadline = clock.now
        for start in stride(from: 0, to: pcm.count, by: frameBytes) {
            try Task.checkCancellation()
            let frame = pcm.subdata(in: start..<min(start + frameBytes, pcm.count))
            let peak = frame.withUnsafeBytes { bytes in
                bytes.bindMemory(to: Float.self).reduce(Float.zero) { max($0, abs($1)) }
            }
            await MainActor.run { audio.receive(frame, level: peak) }
            deadline = deadline.advanced(by: .milliseconds(50))
            try await clock.sleep(until: deadline, tolerance: .zero)
        }
    }
}
#endif
