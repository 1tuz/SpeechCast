import AppKit
import ScriptingBridge

// ScriptingBridge implements the selectors from QuickTimePlayerX.sdef at runtime.
@objc private protocol QuickTimeScripting {
    @objc(windows) func movieWindows() -> SBElementArray?
    @objc(id) func movieWindowID() -> Int
    @objc(document) func movieDocument() -> SBObject?
    @objc(name) func movieName() -> String?
    @objc(playing) func moviePlaying() -> Bool
    @objc(duration) func movieDuration() -> Double
    @objc(currentTime) func movieTime() -> Double
    @objc(setCurrentTime:) func seekMovie(_ seconds: Double)
    @objc(play) func playMovie()
    @objc(pause) func pauseMovie()
}

nonisolated enum QuickTimeNowPlaying {
    private static let bundleID = "com.apple.QuickTimePlayerX"

    private static func application(_ player: NSRunningApplication, ask: Bool) -> SBApplication? {
        let target = NSAppleEventDescriptor(processIdentifier: player.processIdentifier)
        guard AEDeterminePermissionToAutomateTarget(target.aeDesc, typeWildCard, typeWildCard, ask) == noErr,
              let app = SBApplication(processIdentifier: player.processIdentifier) else { return nil }
        app.timeout = 20
        return app
    }

    static func requestAccess() -> Bool {
        guard let player = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first else { return true }
        return application(player, ask: true) != nil
    }

    static func capture(control: ((NowPlayingSnapshot, AnyObject) -> Void)? = nil) -> NowPlayingSnapshot? {
        guard let player = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first else { return nil }
        guard let app = application(player, ask: false) else {
            return NowPlayingSnapshot(title: "", artist: "", playing: false, hasItem: false,
                                      appName: "QuickTime Player", quickTimeAccessRequired: true)
        }
        guard let windows = (app as AnyObject).movieWindows(), windows.count == 1 else { return nil }
        let windowID = (windows.object(at: 0) as AnyObject).movieWindowID()
        guard windowID > 0, let document = document(in: windows, id: windowID),
              let name = document.movieName(), !name.isEmpty else { return nil }
        let duration = document.movieDuration()
        let time = document.movieTime()
        guard duration.isFinite, duration > 0, duration < Double(Int.max), time.isFinite, time >= 0 else { return nil }
        let snapshot = NowPlayingSnapshot(
            title: name, artist: "QuickTime Player", playing: document.moviePlaying(), hasItem: true,
            appName: "QuickTime Player", elapsed: min(time, duration), duration: duration, canSeek: true,
            trackID: String(player.processIdentifier), quickTimeWindow: windowID)
        control?(snapshot, document)
        return snapshot
    }

    private static func document(in windows: SBElementArray, id: Int) -> AnyObject? {
        let window = windows.object(withID: NSNumber(value: id)) as AnyObject
        return window.movieDocument()
    }

    static func control(_ track: NowPlayingSnapshot, seek: Double? = nil) {
        _ = capture { current, document in
            guard !Task.isCancelled, current.sameTrack(as: track) else { return }
            if let seek {
                guard seek.isFinite, let duration = current.duration else { return }
                document.seekMovie(min(max(0, seek), duration))
            } else if current.playing {
                document.pauseMovie()
            } else {
                document.playMovie()
            }
        }
    }
}
