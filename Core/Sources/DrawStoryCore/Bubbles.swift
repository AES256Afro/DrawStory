import CoreGraphics
import CoreText
import Foundation

/// Where a panel's bubbles sit and how they look. The video, the GIF, the still picture and the app's preview all
/// paint bubbles through this type, so what shows while editing is what is exported.
public enum BubbleLayout {
    /// The rectangle of a bubble's body in a picture `width` x `height` pixels, measured from the top left, for
    /// telling which bubble a touch is on. For a speech bubble it is the rounded body without the tail; for plain
    /// text it is the block of words with its white edge. An empty text still has a small body.
    public static func bodyRect(of bubble: Bubble, width: Int, height: Int) -> CGRect {
        let picture = CGRect(x: 0, y: 0, width: max(1, width), height: max(1, height))
        let body = shape(of: bubble, in: picture).body
        // Core Graphics counts y from the bottom.
        return CGRect(x: body.minX, y: picture.height - body.maxY, width: body.width, height: body.height)
    }

    /// A see-through picture `width` x `height` pixels that holds only the bubbles, back to front, painted by the
    /// code the video uses. Laid over the panel's picture at the project's size it shows what the export will.
    /// nil when the size is smaller than 1 x 1.
    public static func overlay(bubbles: [Bubble], width: Int, height: Int) -> CGImage? {
        guard width > 0, height > 0, let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        draw(bubbles, in: CGRect(x: 0, y: 0, width: width, height: height), context: context)
        return context.makeImage()
    }

    // MARK: Measures

    // Every measure is a share of one line's height, so a bubble looks the same at any picture size.

    /// Room between the words and the edge of a speech bubble's body, outline included.
    private static let padding = CGSize(width: 0.6, height: 0.42)
    private static let outlineShare: CGFloat = 0.07
    private static let cornerShare: CGFloat = 0.6
    /// Half the width of a tail where it leaves the body.
    private static let tailShare: CGFloat = 0.3
    /// The white edge around the letters of plain text.
    private static let edgeShare: CGFloat = 0.08
    /// The width kept for the words when there are none yet.
    private static let emptyShare: CGFloat = 1.5

    /// A bubble measured for one picture, in the context's coordinates (y from the bottom).
    struct Shape {
        var body: CGRect
        /// Where the words are drawn. Empty when there are none.
        var words: CGRect
        var text: NSAttributedString
        /// The height of one line of text.
        var line: CGFloat
        var fontSize: CGFloat
        /// The point a speech bubble's tail points at.
        var tail: CGPoint
    }

    /// Measures a bubble on a picture that fills `picture` in the context.
    static func shape(of bubble: Bubble, in picture: CGRect) -> Shape {
        let line = max(1, CGFloat(bubble.size) * picture.height)
        // A font's line is higher than its point size. The point size is brought down by that share, so that one
        // line of the bubble's text is `line` high, as the model promises.
        let probe = FramePainter.font(size: line, bold: true)
        let natural = CTFontGetAscent(probe) + CTFontGetDescent(probe) + CTFontGetLeading(probe)
        let fontSize = natural > 0 ? line * line / natural : line

        let words = bubble.text.trimmingCharacters(in: .whitespacesAndNewlines)
        let text = FramePainter.attributed(words, size: fontSize, bold: true, color: FramePainter.ink)
        let room = max(line, CGFloat(bubble.width) * picture.width)
        let fitted = words.isEmpty ? CGSize.zero : FramePainter.size(of: text, width: room)
        let block = CGSize(width: max(fitted.width, line * emptyShare), height: max(fitted.height, line))
        let around = bubble.style == .speech ? CGSize(width: line * padding.width, height: line * padding.height) : CGSize(width: line * edgeShare, height: line * edgeShare)

        let center = CGPoint(x: picture.minX + CGFloat(bubble.x) * picture.width, y: picture.minY + (1 - CGFloat(bubble.y)) * picture.height)
        return Shape(
            body: CGRect(x: center.x - block.width / 2 - around.width, y: center.y - block.height / 2 - around.height, width: block.width + around.width * 2, height: block.height + around.height * 2),
            words: CGRect(x: center.x - fitted.width / 2, y: center.y - fitted.height / 2, width: fitted.width, height: fitted.height),
            text: text,
            line: line,
            fontSize: fontSize,
            tail: CGPoint(x: picture.minX + CGFloat(bubble.tailX) * picture.width, y: picture.minY + (1 - CGFloat(bubble.tailY)) * picture.height)
        )
    }

    // MARK: Painting

    /// Paints the bubbles, back to front, on a picture that fills `picture` in the context.
    static func draw(_ bubbles: [Bubble], in picture: CGRect, context: CGContext) {
        guard !bubbles.isEmpty else { return }
        context.saveGState()
        defer { context.restoreGState() }
        context.setLineJoin(.round)
        for bubble in bubbles {
            let measured = shape(of: bubble, in: picture)
            switch bubble.style {
            case .speech: paintSpeech(measured, in: context)
            case .plain: paintPlain(measured, in: context)
            }
        }
    }

    private static func paintSpeech(_ shape: Shape, in context: CGContext) {
        let outline = shape.line * outlineShare
        let inner = shape.body.insetBy(dx: outline, dy: outline)
        let radius = max(0, min(shape.line * cornerShare, inner.width / 2, inner.height / 2))
        let body = CGPath(roundedRect: inner, cornerWidth: radius, cornerHeight: radius, transform: nil)
        let tail = shape.body.contains(shape.tail) ? nil : tailPath(from: inner, radius: radius, to: shape.tail, line: shape.line, outline: outline)

        // The ink goes down first, twice as wide as the outline, and the white goes over it. What stays in view is
        // an even line around the body and the tail together, with no line where the two meet.
        context.setStrokeColor(FramePainter.ink)
        context.setLineWidth(outline * 2)
        context.addPath(body)
        if let tail {
            context.addPath(tail)
        }
        context.strokePath()
        context.setFillColor(FramePainter.white)
        // Filled one after the other: as one path, the part where the two overlap could be left open.
        for path in [body, tail].compactMap({ $0 }) {
            context.addPath(path)
            context.fillPath()
        }
        if !shape.words.isEmpty {
            FramePainter.draw(shape.text, in: shape.words, context: context)
        }
    }

    /// The tail as a triangle from just inside the body's edge to the point it points at. nil when the point is at
    /// the body's center.
    private static func tailPath(from body: CGRect, radius: CGFloat, to point: CGPoint, line: CGFloat, outline: CGFloat) -> CGPath? {
        let center = CGPoint(x: body.midX, y: body.midY)
        let dx = point.x - center.x
        let dy = point.y - center.y
        let length = hypot(dx, dy)
        guard length > 0 else { return nil }
        let toward = CGPoint(x: dx / length, y: dy / length)
        // The tail starts where the line from the center to the point leaves the body: at the nearer of the side
        // and the top or bottom it is heading for.
        let edge = length * min(dx != 0 ? body.width / 2 / abs(dx) : .infinity, dy != 0 ? body.height / 2 / abs(dy) : .infinity)

        let half = min(line * tailShare, min(body.width, body.height) / 4)
        let start = max(0, edge - half)
        let base = CGPoint(x: center.x + toward.x * start, y: center.y + toward.y * start)
        // A corner's curve cuts 0.293 of its radius off the diagonal (1 - 1/√2), so every point of this rectangle is
        // inside the rounded body. With both ends of the tail's base kept in it, the body covers the base.
        let covered = body.insetBy(dx: radius * 0.3, dy: radius * 0.3)
        func kept(_ corner: CGPoint) -> CGPoint {
            CGPoint(x: min(max(corner.x, covered.minX), covered.maxX), y: min(max(corner.y, covered.minY), covered.maxY))
        }
        // The outline's round corner reaches past the tip by its own width, so the tip stops that much short.
        let stop = max(edge, length - outline)

        let path = CGMutablePath()
        path.move(to: kept(CGPoint(x: base.x - toward.y * half, y: base.y + toward.x * half)))
        path.addLine(to: CGPoint(x: center.x + toward.x * stop, y: center.y + toward.y * stop))
        path.addLine(to: kept(CGPoint(x: base.x + toward.y * half, y: base.y - toward.x * half)))
        path.closeSubpath()
        return path
    }

    private static func paintPlain(_ shape: Shape, in context: CGContext) {
        guard !shape.words.isEmpty else { return }
        // The white edge is the letters' outline, stroked under the letters themselves. Core Text takes the width
        // as a percentage of the font size and centers the stroke on the outline, so twice the edge is asked for
        // and the ink covers the inner half.
        let edged = NSMutableAttributedString(attributedString: shape.text)
        edged.addAttributes([
            NSAttributedString.Key(kCTStrokeWidthAttributeName as String): 2 * shape.line * edgeShare / shape.fontSize * 100,
            NSAttributedString.Key(kCTStrokeColorAttributeName as String): FramePainter.white
        ], range: NSRange(location: 0, length: edged.length))
        FramePainter.draw(edged, in: shape.words, context: context)
        FramePainter.draw(shape.text, in: shape.words, context: context)
    }
}
