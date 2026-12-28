import SwiftUI
import CoreText

struct AnnotationCanvas: View {
    let image: CGImage
    @Binding var marks: [AnnotationMark]
    @Binding var selected: UUID?
    let tool: AnnotationTool
    let color: CGColor
    let width: CGFloat
    let text: String
    let beforeEdit: () -> Void

    @State private var activeID: UUID?
    @State private var original: AnnotationMark?
    @State private var handle: Int?
    @State private var started = false
    @State private var edited = false
    @State private var canvasSize: CGSize = .zero

    var body: some View {
        GeometryReader { geometry in
            let scale = min(
                geometry.size.width / CGFloat(image.width), geometry.size.height / CGFloat(image.height))
            let size = CGSize(width: CGFloat(image.width) * scale, height: CGFloat(image.height) * scale)
            ZStack(alignment: .topLeading) {
                Image(decorative: image, scale: 1).resizable().frame(width: size.width, height: size.height)
                Canvas { [marks, selected] context, canvasSize in
                    context.withCGContext { AnnotationDrawing.draw(marks, in: $0, size: canvasSize) }
                    if let mark = marks.first(where: { $0.id == selected }), mark.tool != .pen || tool == .select {
                        for point in handles(mark) {
                            let rect = CGRect(
                                x: point.x * canvasSize.width - 4, y: point.y * canvasSize.height - 4,
                                width: 8, height: 8)
                            context.fill(Path(ellipseIn: rect), with: .color(.accentColor))
                            context.stroke(Path(ellipseIn: rect), with: .color(.white), lineWidth: 1.5)
                        }
                    }
                }.frame(width: size.width, height: size.height)
            }
            .onAppear { canvasSize = size }
            .onChange(of: size) { _, value in canvasSize = value }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0).onChanged { value in
                    guard size.width > 0, size.height > 0 else { return }
                    let point = normalized(value.location, size: size)
                    if !started {
                        started = true
                        let grip = marks.first { mark in
                            mark.id == selected && (tool == .select || mark.tool != .pen)
                                && handles(mark).contains { distance($0, point, size: size) < 10 }
                        }
                        if tool == .select || grip != nil {
                            let chosen = grip ?? marks.reversed().first { mark in
                                handles(mark).contains { distance($0, point, size: size) < 12 }
                                    || hit(mark, point: point, size: size)
                            }
                            selected = chosen?.id
                            original = chosen
                            activeID = chosen?.id
                            handle = chosen.flatMap { mark in
                                handles(mark).firstIndex { distance($0, point, size: size) < 12 }
                            }
                        } else if tool != .text || !text.isEmpty {
                            beforeEdit()
                            let mark = AnnotationMark(
                                tool: tool, points: [point], color: color, width: width, text: text)
                            marks.append(mark)
                            activeID = mark.id
                            selected = mark.id
                        }
                    } else if let id = activeID, let index = marks.firstIndex(where: { $0.id == id }) {
                        if let initial = original {
                            if initial.points.isEmpty { return }
                            let start = normalized(value.startLocation, size: size)
                            let dx = point.x - start.x, dy = point.y - start.y
                            var updated = initial
                            if let handle, initial.tool == .text {
                                let rect = bounds(initial)
                                let anchor = handles(initial)[(handle + 2) % 4]
                                let old = handles(initial)[handle]
                                let factor = max(
                                    0.1, abs(point.x - anchor.x) / max(abs(old.x - anchor.x), 0.0001))
                                updated.width = initial.width * factor
                                updated.points = [
                                    CGPoint(
                                        x: clamp(anchor.x + (rect.minX - anchor.x) * factor),
                                        y: clamp(anchor.y + (rect.minY - anchor.y) * factor))
                                ]
                            } else if let handle, initial.points.count >= 2 {
                                if initial.tool == .arrow {
                                    updated.points[handle == 0 ? 0 : initial.points.count - 1] = point
                                } else {
                                    let bounds = bounds(initial)
                                    let opposite = handles(initial)[(handle + 2) % 4]
                                    let old = handles(initial)[handle]
                                    updated.points = initial.points.map { p in
                                        CGPoint(
                                            x: clamp(
                                                opposite.x + (p.x - opposite.x) * (point.x - opposite.x)
                                                    / nonzero(old.x - opposite.x, fallback: bounds.width)),
                                            y: clamp(
                                                opposite.y + (p.y - opposite.y) * (point.y - opposite.y)
                                                    / nonzero(old.y - opposite.y, fallback: bounds.height)))
                                    }
                                }
                            } else {
                                let rect = bounds(initial)
                                let moveX = min(1 - rect.maxX, max(-rect.minX, dx))
                                let moveY = min(1 - rect.maxY, max(-rect.minY, dy))
                                updated.points = initial.points.map {
                                    CGPoint(x: $0.x + moveX, y: $0.y + moveY)
                                }
                            }
                            if value.translation != .zero {
                                if !edited { beforeEdit(); edited = true }
                                marks[index] = updated
                                original = initial
                            }
                        } else if tool == .pen {
                            marks[index].points.append(point)
                        } else if tool != .text {
                            var end = point
                            if tool == .rectangle || tool == .ellipse,
                                NSEvent.modifierFlags.contains(.shift),
                                let start = marks[index].points.first
                            {
                                let dx = (point.x - start.x) * size.width
                                let dy = (point.y - start.y) * size.height
                                let side = min(
                                    max(abs(dx), abs(dy)),
                                    min(
                                        dx >= 0 ? (1 - start.x) * size.width : start.x * size.width,
                                        dy >= 0 ? (1 - start.y) * size.height : start.y * size.height))
                                end = CGPoint(
                                    x: start.x + (dx >= 0 ? side : -side) / size.width,
                                    y: start.y + (dy >= 0 ? side : -side) / size.height)
                            }
                            if marks[index].points.count == 1 {
                                marks[index].points.append(end)
                            } else {
                                marks[index].points[1] = end
                            }
                        }
                    }
                }.onEnded { _ in
                    activeID = nil; original = nil; handle = nil; started = false; edited = false
                }
            )
            .transaction { $0.animation = nil }
            .position(x: geometry.size.width / 2, y: geometry.size.height / 2)
        }
    }

    private func normalized(_ point: CGPoint, size: CGSize) -> CGPoint {
        CGPoint(x: clamp(point.x / size.width), y: clamp(point.y / size.height))
    }
    private func clamp(_ value: CGFloat) -> CGFloat { min(1, max(0, value)) }
    private func nonzero(_ value: CGFloat, fallback: CGFloat) -> CGFloat {
        abs(value) < 0.0001 ? max(fallback, 0.0001) : value
    }
    private func distance(_ a: CGPoint, _ b: CGPoint, size: CGSize) -> CGFloat {
        hypot((a.x - b.x) * size.width, (a.y - b.y) * size.height)
    }
    private func bounds(_ mark: AnnotationMark) -> CGRect {
        guard let first = mark.points.first else { return .zero }
        if mark.tool == .text, canvasSize.width > 0, canvasSize.height > 0 {
            let font = CTFontCreateWithName(
                "Helvetica" as CFString, mark.width * min(canvasSize.width, canvasSize.height) * 7, nil)
            let line = CTLineCreateWithAttributedString(
                NSAttributedString(
                    string: mark.text,
                    attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font]))
            let width = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil)) / canvasSize.width
            let height = (CTFontGetAscent(font) + CTFontGetDescent(font)) / canvasSize.height
            return CGRect(x: first.x, y: first.y, width: width, height: height)
        }
        let xs = mark.points.map(\.x), ys = mark.points.map(\.y)
        return CGRect(
            x: xs.min() ?? first.x, y: ys.min() ?? first.y,
            width: (xs.max() ?? first.x) - (xs.min() ?? first.x),
            height: (ys.max() ?? first.y) - (ys.min() ?? first.y))
    }
    private func handles(_ mark: AnnotationMark) -> [CGPoint] {
        guard !mark.points.isEmpty else { return [] }
        if mark.tool == .arrow, let first = mark.points.first, let last = mark.points.last {
            return [first, last]
        }
        let rect = bounds(mark)
        return [
            CGPoint(x: rect.minX, y: rect.minY), CGPoint(x: rect.maxX, y: rect.minY),
            CGPoint(x: rect.maxX, y: rect.maxY), CGPoint(x: rect.minX, y: rect.maxY)
        ]
    }
    private func hit(_ mark: AnnotationMark, point: CGPoint, size: CGSize) -> Bool {
        let rect = bounds(mark).insetBy(dx: -10 / size.width, dy: -10 / size.height)
        return rect.contains(point)
    }
}
