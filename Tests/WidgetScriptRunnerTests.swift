import Foundation

@main
struct WidgetScriptRunnerTests {
    static func main() {
        let valid = WidgetScriptRunner.evaluate(source: "return {schemaVersion: 1, template: 'status', title: 'OK'}")
        guard case .success = valid else { fatalError("A valid widget must run") }
        let start = ContinuousClock.now
        let endless = WidgetScriptRunner.evaluate(source: "while (true) {}")
        guard case .failure = endless else { fatalError("An endless widget must fail") }
        precondition(ContinuousClock.now - start < .seconds(3), "An endless widget must be interrupted")
        print("Widget script tests passed")
    }
}
