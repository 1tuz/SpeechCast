import Foundation

@main
struct WidgetCIProbeTests {
    static func main() async {
        guard let insecure = URL(string: "http://127.0.0.1:1/api") else { preconditionFailure("bad fixture") }
        let result = await WidgetCIProbe.fetch(url: insecure, provider: .github, token: "test-token")
        precondition(result.runs.isEmpty)
        precondition(result.error == String(localized: "CI tokens require HTTPS"),
                     "a token must never be transmitted over HTTP")
        print("CI request safety: passed")
    }
}
