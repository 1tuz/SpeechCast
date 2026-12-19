import Foundation

@main
struct LiveSpeechTextTests {
    static func main() {
        expect(LiveSpeechText.speech("") == nil)
        expect(LiveSpeechText.speech("  \n\t ") == nil)
        expect(LiveSpeechText.speech("Done.") == "Done.")
        expect(LiveSpeechText.speech("**Bold** and *italic* and `code`") == "Bold and italic and code")
        expect(LiveSpeechText.speech("## Title\n- one\n- two\n3. three") == "Title one two three")
        expect(LiveSpeechText.speech("See [the docs](https://example.com).") == "See the docs.")
        expect(LiveSpeechText.speech("Before\n```swift\nlet x = 1\n```\nAfter") == "Before Code omitted. After")
        expect(LiveSpeechText.speech("Step  done.") == "Step done.")
        let long = String(repeating: "Sentence one here. ", count: 60)
        let cut = LiveSpeechText.speech(long)
        expect(cut?.count ?? 0 <= 500)
        expect(cut?.hasSuffix("Sentence one here.") == true)
        let breathless = String(repeating: "word ", count: 200)
        expect(LiveSpeechText.speech(breathless)?.count ?? 0 <= 500)
        expect(LiveSpeechText.speech(breathless)?.hasPrefix("word word") == true)
        let listening = String(localized: "Speech Runtime transcribes locally until you mute or stop Live.")
        expect(LiveConsent.message(LiveConsent.Request()) == listening)
        let full = LiveConsent.message(
            LiveConsent.Request(agent: "Codex", folder: "/tmp/live", computerUse: "Peekaboo",
                                screenRecording: true, accessibility: false))
        expect(full.hasPrefix(listening + "\nHarness: Codex\nWorking directory: /tmp/live\n"))
        expect(full.contains("Peekaboo"))
        expect(full.contains(String(localized: "Accessibility is still missing, so the backend cannot click or type yet.")))
        let agentOnly = LiveConsent.message(LiveConsent.Request(agent: "Codex", folder: "/tmp/live"))
        expect(agentOnly.components(separatedBy: "\n").count == 3)
        print("Live speech text: passed")
    }

    private static func expect(_ condition: @autoclosure () -> Bool, line: Int = #line) {
        guard condition() else { fatalError("LiveSpeechTextTests failed at line \(line)") }
    }
}
