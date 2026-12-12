import Foundation

@main
struct VibeNowPlayingTests {
    static func main() {
        let fields = VibeNowPlayingText.parse(["Океан Ельзи", "Дякую!", "2:25", "0:29"])
        precondition(fields?.title == "Дякую!" && fields?.artist == "Океан Ельзи")
        let combined = VibeNowPlayingText.parse(["Океан Ельзи Дякую! 2:25 0:29"])
        precondition(combined?.title == "Океан Ельзи Дякую!" && combined?.artist == "")
        precondition(VibeNowPlayingText.parse(["0:00", "0:00"]) == nil)
        precondition(VibeNowPlayingText.parse([]) == nil)
        print("Vibe now-playing text tests passed")
    }
}
