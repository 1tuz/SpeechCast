import CoreGraphics
import CoreText
import Foundation
import ImageIO
import UniformTypeIdentifiers

nonisolated enum AnnotationTool: String, CaseIterable, Sendable {
    case select, pen, arrow, ellipse, rectangle, text
}

nonisolated struct AnnotationMark: Sendable, Identifiable {
    let id = UUID()
    var tool: AnnotationTool
    var points: [CGPoint]
    var color: CGColor
    var width: CGFloat
    var text: String
}

nonisolated enum AnnotationDrawing {
    static func draw(_ marks: [AnnotationMark], in context: CGContext, size: CGSize) {
        let shortSide = min(size.width, size.height)
        for mark in marks {
            guard let first = mark.points.first else { continue }
            let start = CGPoint(x: first.x * size.width, y: first.y * size.height)
            let endPoint = mark.points.last ?? first
            let end = CGPoint(x: endPoint.x * size.width, y: endPoint.y * size.height)
            let width = max(mark.width * shortSide, 0.1)
            context.saveGState()
            context.setStrokeColor(mark.color)
            context.setFillColor(mark.color)
            context.setLineWidth(width)
            context.setLineCap(.round)
            context.setLineJoin(.round)
            switch mark.tool {
            case .select: break
            case .pen:
                context.move(to: start)
                for point in mark.points.dropFirst() {
                    context.addLine(to: CGPoint(x: point.x * size.width, y: point.y * size.height))
                }
                if mark.points.count == 1 { context.addLine(to: start) }
                context.strokePath()
            case .arrow:
                let angle = atan2(end.y - start.y, end.x - start.x)
                let length = width * 5
                context.move(to: start)
                context.addLine(to: end)
                context.move(
                    to: CGPoint(
                        x: end.x - length * cos(angle - .pi / 6), y: end.y - length * sin(angle - .pi / 6)))
                context.addLine(to: end)
                context.addLine(
                    to: CGPoint(
                        x: end.x - length * cos(angle + .pi / 6), y: end.y - length * sin(angle + .pi / 6)))
                context.strokePath()
            case .ellipse, .rectangle:
                let rect = CGRect(
                    x: min(start.x, end.x), y: min(start.y, end.y),
                    width: abs(end.x - start.x), height: abs(end.y - start.y))
                if mark.tool == .ellipse { context.strokeEllipse(in: rect) } else { context.stroke(rect) }
            case .text:
                let font = CTFontCreateWithName("Helvetica" as CFString, width * 7, nil)
                let attributes: [NSAttributedString.Key: Any] = [
                    NSAttributedString.Key(kCTFontAttributeName as String): font,
                    NSAttributedString.Key(kCTForegroundColorAttributeName as String): mark.color
                ]
                let line = CTLineCreateWithAttributedString(
                    NSAttributedString(string: mark.text, attributes: attributes))
                context.translateBy(x: start.x, y: start.y + CTFontGetAscent(font))
                context.scaleBy(x: 1, y: -1)
                context.textPosition = .zero
                CTLineDraw(line, context)
            }
            context.restoreGState()
        }
    }

    static func png(_ image: CGImage, marks: [AnnotationMark]) -> Data? {
        let width = image.width
        let height = image.height
        guard
            let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8,
                bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: 1, y: -1)
        draw(marks, in: context, size: CGSize(width: width, height: height))
        guard let result = context.makeImage() else { return nil }
        let data = NSMutableData()
        guard
            let destination = CGImageDestinationCreateWithData(
                data, UTType.png.identifier as CFString, 1, nil)
        else { return nil }
        CGImageDestinationAddImage(destination, result, nil)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return data as Data
    }
}
