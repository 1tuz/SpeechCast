import AppKit
import Foundation

/// Reads and controls the system now-playing client through MediaRemote. That framework
/// is private; Spotify, browser tabs, Music and most players publish into it for Control Center.
enum MediaRemoteNowPlaying {
    private typealias GetInfo = @convention(c) (
        DispatchQueue, @escaping @convention(block) (CFDictionary?) -> Void
    ) -> Void
    private typealias SetElapsedTime = @convention(c) (Double) -> Void
    private typealias SendCommand = @convention(c) (Int, NSDictionary?) -> Bool
    private typealias GetPID = @convention(c) (
        DispatchQueue, @escaping @convention(block) (Int32) -> Void
    ) -> Void

    private enum Handles {
        nonisolated(unsafe) static let framework: UnsafeMutableRawPointer? = dlopen(
            "/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_LAZY)
        static let getInfo: GetInfo? = symbol("MRMediaRemoteGetNowPlayingInfo")
        static let sendCommand: SendCommand? = symbol("MRMediaRemoteSendCommand")
        static let setElapsedTime: SetElapsedTime? = symbol("MRMediaRemoteSetElapsedTime")
        static let getPID: GetPID? = symbol("MRMediaRemoteGetNowPlayingApplicationPID")
    }

    private enum Command: Int {
        case play = 0
        case pause = 1
        case togglePlayPause = 2
        case nextTrack = 4
        case previousTrack = 5
    }

    static var isAvailable: Bool { Handles.getInfo != nil && Handles.sendCommand != nil }

  nonisolated static func capture() -> NowPlayingSnapshot {
        let info = Handles.getInfo.map { fetchInfo($0) } ?? [:]
        let title = string(info, keys: ["kMRMediaRemoteNowPlayingInfoTitle", "kMRMediaRemoteNowPlayingTitle", "title"])
        let artist = string(info, keys: ["kMRMediaRemoteNowPlayingInfoArtist", "kMRMediaRemoteNowPlayingArtist", "artist"])
        let rawRate = number(info, keys: [
            "kMRMediaRemoteNowPlayingInfoPlaybackRate", "kMRMediaRemoteNowPlayingPlaybackRate", "playbackRate"])
        let rate = rawRate.flatMap { $0.isFinite && $0 >= 0 ? $0 : nil } ?? 0
        let rawDuration = number(info, keys: ["kMRMediaRemoteNowPlayingInfoDuration", "duration"])
        let duration = rawDuration.flatMap { $0.isFinite && $0 > 0 && $0 < Double(Int.max) ? $0 : nil }
        let elapsed = NowPlayingSnapshot.position(
            elapsed: number(info, keys: ["kMRMediaRemoteNowPlayingInfoElapsedTime", "elapsedTime"]),
            duration: duration, rate: rate,
            timestamp: info["kMRMediaRemoteNowPlayingInfoTimestamp"] as? Date, now: Date())
        let appName = resolveAppName(info: info)
        let hasItem = !title.isEmpty || !artist.isEmpty
        if !hasItem {
            switch VibeNowPlaying.capture() {
            case .track(let fields, let playing):
                return NowPlayingSnapshot(title: fields.title, artist: fields.artist, playing: playing,
                                          hasItem: true, appName: "Vibe")
            case .needsAccessibility:
                return NowPlayingSnapshot(title: "", artist: "", playing: false, hasItem: false,
                                          appName: "Vibe", accessibilityRequired: true)
            case .metadataUnavailable:
                if let movie = QuickTimeNowPlaying.capture() { return movie }
                return NowPlayingSnapshot(title: "", artist: "", playing: false, hasItem: false,
                                          metadataUnavailable: true)
            case .unavailable:
                if let movie = QuickTimeNowPlaying.capture() { return movie }
            }
        }
        return NowPlayingSnapshot(
            title: title, artist: artist, playing: rate > 0, hasItem: hasItem, appName: appName,
            metadataUnavailable: info.isEmpty ? true : nil,
            elapsed: elapsed, duration: duration,
            canSeek: Handles.setElapsedTime != nil && elapsed != nil && duration != nil,
            trackID: string(info, keys: ["kMRMediaRemoteNowPlayingInfoUniqueIdentifier", "uniqueIdentifier"]))
    }

  nonisolated static func seek(_ seconds: Double) {
        guard seconds.isFinite, seconds >= 0 else { return }
        Handles.setElapsedTime?(seconds)
    }

  nonisolated static func togglePlayPause() -> Bool { send(.togglePlayPause) }
  nonisolated static func nextTrack() -> Bool { send(.nextTrack) }
  nonisolated static func previousTrack() -> Bool { send(.previousTrack) }

  nonisolated private static func send(_ command: Command) -> Bool {
        guard let sendCommand = Handles.sendCommand else { return false }
        return sendCommand(command.rawValue, nil)
    }

  nonisolated private static func fetchInfo(_ getInfo: GetInfo) -> [String: Any] {
        let group = DispatchGroup()
        let lock = NSLock()
        var payload: [String: Any] = [:]
        group.enter()
        getInfo(DispatchQueue.global(qos: .userInitiated)) { dict in
            if let dict { lock.withLock { payload = dict as? [String: Any] ?? [:] } }
            group.leave()
        }
        _ = group.wait(timeout: .now() + 0.35)
        return lock.withLock { payload }
    }

  nonisolated private static func resolveAppName(info: [String: Any]) -> String {
        let bundle = string(info, keys: [
            "kMRMediaRemoteNowPlayingApplicationBundleIdentifier", "bundleIdentifier"])
        if !bundle.isEmpty, let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundle).first
        {
            return app.localizedName ?? bundle
        }
        guard let getPID = Handles.getPID else { return "" }
        let group = DispatchGroup()
        let lock = NSLock()
        var pid: Int32 = 0
        group.enter()
        getPID(DispatchQueue.global(qos: .userInitiated)) { value in
            lock.withLock { pid = value }
            group.leave()
        }
        _ = group.wait(timeout: .now() + 0.2)
        let resolvedPID = lock.withLock { pid }
        guard resolvedPID > 0, let app = NSRunningApplication(processIdentifier: resolvedPID) else { return "" }
        return app.localizedName ?? ""
    }

  nonisolated private static func string(_ info: [String: Any], keys: [String]) -> String {
        for key in keys {
            if let text = info[key] as? String, !text.isEmpty { return text }
        }
        return ""
    }

  nonisolated private static func number(_ info: [String: Any], keys: [String]) -> Double? {
        for key in keys {
            if let value = info[key] as? NSNumber, CFGetTypeID(value) != CFBooleanGetTypeID() {
                return value.doubleValue
            }
        }
        return nil
    }

    private static func symbol<T>(_ name: String) -> T? {
        guard let framework = Handles.framework, let pointer = dlsym(framework, name) else { return nil }
        return unsafeBitCast(pointer, to: T.self)
    }
}
