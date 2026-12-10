import Foundation

@main
struct WidgetLayoutTest {
    static func main() {
        let snapped = WidgetLayout.snap(offset: 20, widths: [100, 100], gap: 10, viewport: 150)
        precondition(snapped == 0, "near the first card")
        let tail = WidgetLayout.snap(offset: 80, widths: [100, 100], gap: 10, viewport: 150)
        precondition(tail == 60, "cannot scroll past the tail")
        let wide = WidgetLayout.cardWidth(span: .wide, unit: 100, gap: 8)
        precondition(wide == 208)
        precondition(WidgetLayout.cardWidth(span: .compact, unit: 100, gap: 8) == 100)

        var board = WidgetBoard.standard
        precondition(board.enabled)
        precondition(board.slots.map(\.id) == ["speech", "clipboard", "calendar", "system"])
        board.slots.append(WidgetSlot(id: "json:deploy", span: .wide, settings: .empty))
        let data = try! JSONEncoder().encode(board)
        let decoded = try! JSONDecoder().decode(WidgetBoard.self, from: data)
        precondition(decoded == board)
        precondition(WidgetID.jsonName("json:deploy") == "deploy")
        precondition(WidgetID.extensionWidget("ext:git/status")?.widget == "status")

        let status = JSONWidgetDocument(
            schemaVersion: 1, template: "status", title: "OK", subtitle: "up", items: nil)
        precondition(status.unsupportedReason == nil)
        let chart = JSONWidgetDocument(
            schemaVersion: 1, template: "charts", title: "CPU", subtitle: nil, items: nil)
        precondition(chart.unsupportedReason != nil)
        print("widget layout: passed")
    }
}
