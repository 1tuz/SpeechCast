import Foundation

@main
struct WidgetLayoutTest {
    static func main() throws {
        let snapped = WidgetLayout.snap(offset: 20, widths: [100, 100], gap: 10, viewport: 150)
        precondition(snapped == 0, "near the first card")
        let tail = WidgetLayout.snap(offset: 80, widths: [100, 100], gap: 10, viewport: 150)
        precondition(tail == 60, "cannot scroll past the tail")
        let shortTail = WidgetLayout.snap(offset: 18, widths: [100, 100], gap: 10, viewport: 190)
        precondition(shortTail == 20, "the end of a short overflow is a snap target")
        let padded = WidgetLayout.snap(offset: 69, widths: [100, 100], gap: 10, viewport: 150, inset: 8)
        precondition(padded == 76, "the final snap accounts for both content insets")
        let mixed = WidgetLayout.snap(offset: 320, widths: [100, 208, 100, 100], gap: 8, viewport: 180)
        precondition(mixed == 324, "wide cards use their full width to locate the next snap")
        let wide = WidgetLayout.cardWidth(span: .wide, unit: 100, gap: 8)
        precondition(wide == 208)
        precondition(WidgetLayout.cardWidth(span: .compact, unit: 100, gap: 8) == 100)

        let widths: [CGFloat] = [100, 208, 100, 100]
        precondition(WidgetLayout.step(offset: 108, widths: widths, gap: 8, viewport: 180, inset: 36, forward: true) == 324)
        precondition(WidgetLayout.step(offset: 324, widths: widths, gap: 8, viewport: 180, inset: 36, forward: false) == 108)
        precondition(WidgetLayout.step(offset: 0, widths: [100], gap: 8, viewport: 200, inset: 36, forward: true) == 0)
        precondition(WidgetLayout.step(offset: 400, widths: widths, gap: 8, viewport: 180, inset: 36, forward: true) == 424)

        var board = WidgetBoard.standard
        precondition(board.enabled)
        precondition(board.slots.map(\.id) == ["speech", "clipboard", "calendar", "system"])
        board.slots.append(WidgetSlot(id: "json:deploy", span: .wide, settings: .empty))
        let data = try JSONEncoder().encode(board)
        let decoded = try JSONDecoder().decode(WidgetBoard.self, from: data)
        precondition(decoded == board)
        let oldBoard = Data(#"{"enabled":true,"slots":[],"scrollOffset":0}"#.utf8)
        let decodedOldBoard = try JSONDecoder().decode(WidgetBoard.self, from: oldBoard)
        precondition(decodedOldBoard.scrollDirection == nil)
        board.scrollDirection = .vertical
        let verticalBoard = try JSONDecoder().decode(WidgetBoard.self, from: JSONEncoder().encode(board))
        precondition(verticalBoard.scrollDirection == .vertical)
        precondition(WidgetID.jsonName("json:deploy") == "deploy")
        precondition(WidgetID.extensionWidget("ext:git/status")?.widget == "status")

        let status = JSONWidgetDocument(
            schemaVersion: 1, template: "status", title: "OK", subtitle: "up", items: nil)
        precondition(status.unsupportedReason == nil)
        let legacy = Data(#"{"schemaVersion":1,"template":"status","title":"OK","subtitle":"up"}"#.utf8)
        let legacyDocument = try JSONDecoder().decode(JSONWidgetDocument.self, from: legacy)
        precondition(legacyDocument == status)
        for template in ["stats", "chart", "media", "timer", "controls"] {
            let json = Data("{\"schemaVersion\":1,\"template\":\"\(template)\",\"title\":\"Test\"}".utf8)
            let document = try JSONDecoder().decode(JSONWidgetDocument.self, from: json)
            precondition(document.unsupportedReason == nil, "declared template must be supported")
        }
        let chartJSON = Data(#"""
            {"schemaVersion":1,"template":"chart","title":"Load","value":"42",
             "samples":[1,2,3],"url":"https://example.com"}
            """#.utf8)
        let chartDocument = try JSONDecoder().decode(JSONWidgetDocument.self, from: chartJSON)
        precondition(chartDocument.samples == [1, 2, 3] && chartDocument.value == "42")
        let detailsJSON = Data(#"""
            {"schemaVersion":1,"template":"stats","title":"Load","value":"42",
             "expanded":{"template":"list","items":[{"title":"Build"}]}}
            """#.utf8)
        let details = try JSONDecoder().decode(JSONWidgetDocument.self, from: detailsJSON)
        precondition(details.detailDocument.template == "list" && details.detailDocument.items?.first?.title == "Build")
        precondition(details.detailDocument.value == "42")
        let chartRoundTrip = try JSONDecoder().decode(JSONWidgetDocument.self, from: JSONEncoder().encode(chartDocument))
        precondition(chartRoundTrip == chartDocument)
        let controlsJSON = Data(#"""
            {"schemaVersion":1,"template":"controls","title":"Apps",
             "items":[{"title":"Mail","appBundleID":"com.apple.mail"}]}
            """#.utf8)
        let controlsDocument = try JSONDecoder().decode(JSONWidgetDocument.self, from: controlsJSON)
        precondition(controlsDocument.items?.first?.appBundleID == "com.apple.mail")
        let switchJSON = Data(#"""
            {"schemaVersion":1,"template":"controls","title":"Lights",
             "items":[{"id":"light","title":"Lamp","isOn":false,
                       "onURL":"https://example.com/on","offURL":"https://example.com/off"}]}
            """#.utf8)
        let switchDocument = try JSONDecoder().decode(JSONWidgetDocument.self, from: switchJSON)
        precondition(switchDocument.items?.first?.isOn == false)
        precondition(switchDocument.items?.first?.onURL == "https://example.com/on")
        precondition(switchDocument.items?.first?.offURL == "https://example.com/off")
        precondition(JSONWidgetAction.webURL("https://example.com/status") != nil)
        precondition(JSONWidgetAction.webURL("file:///etc/passwd") == nil)
        precondition(JSONWidgetAction.webURL("javascript:alert(1)") == nil)
        let invalid = JSONWidgetDocument(
            schemaVersion: 1, template: "unknown", title: "CPU", subtitle: nil, items: nil)
        precondition(invalid.unsupportedReason != nil)
        print("widget layout: passed")
    }
}
