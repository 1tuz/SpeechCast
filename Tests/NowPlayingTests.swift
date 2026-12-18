import Foundation

@main
struct NowPlayingTests {
    static func main() {
        let now = Date(timeIntervalSince1970: 100)
        let timestamp = Date(timeIntervalSince1970: 90)
        func position(_ elapsed: Double?, _ duration: Double?, _ rate: Double?, _ date: Date?) -> Double? {
            NowPlayingSnapshot.position(elapsed: elapsed, duration: duration, rate: rate, timestamp: date, now: now)
        }
        precondition(position(20, 100, 1, timestamp) == 30)
        precondition(position(20, 100, 0, timestamp) == 20)
        precondition(position(95, 100, 1, timestamp) == 100)
        precondition(position(20, 100, .nan, timestamp) == 20)
        precondition(position(20, 100, 1, now.addingTimeInterval(1)) == 20)
        precondition(position(.infinity, 100, 1, timestamp) == nil)
        precondition(position(-1, 100, 1, timestamp) == nil)
        precondition(position(1, 0, 1, timestamp) == nil)
        let track = NowPlayingSnapshot(title: "A", artist: "Artist", playing: true, hasItem: true)
        var changed = track
        precondition(track.sameTrack(as: changed))
        changed.title = "B"
        precondition(!track.sameTrack(as: changed))
        changed = track
        changed.trackID = "other"
        precondition(!track.sameTrack(as: changed))
        var movie = track
        movie.quickTimeWindow = 42
        changed = movie
        changed.quickTimeWindow = 43
        precondition(!movie.sameTrack(as: changed))
        precondition(!movie.sameTrack(as: track))
    }
}
