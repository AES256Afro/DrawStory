import CoreGraphics
import CoreText
import Foundation

/// Where a panel's bubbles sit and how they look. The video, the GIF, the still picture and the app's preview all
/// paint bubbles through this type, so what shows while editing is what is exported.
public enum BubbleLayout {
    /// The rectangle of a bubble's body in a picture `width` x `height` pixels, measured from the top left, for
    /// telling which bubble a touch is on. It bounds what the body paints: the rounded body of a speech bubble or
    /// a whisper without the tail, a thought's cloud without its small circles, a shout's burst out to its points
    /// without the tail, a box, and for plain text the block of words with the edge of its letters. An empty text still
    /// has a small body. A tilted bubble has the rectangle it would have upright: its body is painted turned
    /// about this rectangle's center.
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

    /// Room between the words and the edge of a speech bubble's body, outline included. A whisper and a box use it too.
    private static let padding = CGSize(width: 0.6, height: 0.42)
    private static let outlineShare: CGFloat = 0.07
    private static let cornerShare: CGFloat = 0.6
    /// Half the width of a tail where it leaves the body.
    private static let tailShare: CGFloat = 0.3
    /// The edge around the letters of plain text.
    private static let edgeShare: CGFloat = 0.08
    /// The width kept for the words when there are none yet.
    private static let emptyShare: CGFloat = 1.5
    /// A whisper's outline: the length of a dash, then of the space after it.
    private static let dashShares: [CGFloat] = [0.3, 0.22]
    /// Room between the words and the rounded shape a cloud's bumps sit on. The bumps reach inward as well as
    /// outward, so the words need less room here than their distance to the outline suggests.
    private static let cloudPadding = CGSize(width: 0.35, height: 0.22)
    /// The radius of one bump of a cloud.
    private static let bumpShare: CGFloat = 0.45
    /// How far apart the centers of two bumps are, in radii. Under 2, so neighbors overlap and the edge is closed.
    private static let bumpSpacing: CGFloat = 1.4
    /// The radii of the circles that lead from a thought to its point, the one nearest the cloud first.
    private static let thoughtShares: [CGFloat] = [0.26, 0.18, 0.11]
    /// The space kept free before each of those circles.
    private static let thoughtGap: CGFloat = 0.1
    /// Room between the words and the rounded shape a burst's inner corners sit on. More than a speech bubble
    /// has: between two inner corners the burst's edge cuts across that shape's corner.
    private static let burstPadding = CGSize(width: 0.7, height: 0.5)
    /// How far a burst's points reach out from that shape.
    private static let spikeShare: CGFloat = 0.6
    /// About how far apart a burst's points are along its edge.
    private static let spikeSpacing: CGFloat = 1.0
    private static let shoutOutlineShare: CGFloat = 0.12
    /// How far inside a burst its tail begins: past the deepest notch between two points, so the burst covers the
    /// tail's base and no line shows across it.
    private static let burstTailInset: CGFloat = 0.35
    /// The sizes of a cloud's bumps and the reaches of a burst's points in turn, as shares of the full measure.
    /// Uneven, so the outline looks drawn by hand and a flipped bubble is not the same bubble again.
    private static let unevenShares: [CGFloat] = [1, 0.86, 0.95, 0.8, 0.9]
    /// The largest `bodyWidth` and `bodyHeight` that are painted. The smallest is 1, the snug fit.
    private static let largestBody: CGFloat = 4

    // MARK: Colors

    /// The yellow of a comic's narration box: RGB 255, 228, 92, light enough that the dark letters read well on it.
    /// Named in sRGB so that a picture holds these values as they are. `CGColor(red:green:blue:alpha:)` names a
    /// color in Generic RGB, which Core Graphics converts on the way into a picture: on macOS this yellow came
    /// out as 255, 231, 110.
    static let captionYellow = CGColor(srgbRed: 0xFF / 255, green: 0xE4 / 255, blue: 0x5C / 255, alpha: 1)

    /// What a body is filled with. nil for a body that is left open.
    private static func bodyColor(of color: BubbleColor) -> CGColor? {
        switch color {
        case .paper: return FramePainter.white
        case .yellow: return captionYellow
        case .night: return FramePainter.ink
        case .clear: return nil
        }
    }

    /// The color of the line around a body and of the letters.
    private static func inkColor(of color: BubbleColor) -> CGColor {
        color == .night ? FramePainter.white : FramePainter.ink
    }

    /// A bubble measured for one picture, in the context's coordinates (y from the bottom).
    struct Shape {
        /// The bounding rectangle of what the body paints, outline included.
        var body: CGRect
        /// The plain shape inside the outline that the words keep clear of: the rounded body of a speech bubble
        /// or a whisper, the inside of a box, the rounded shape a cloud's bumps or a burst's corners are built on.
        var core: CGRect
        /// Where the words are drawn. Empty when there are none.
        var words: CGRect
        var text: NSAttributedString
        /// The height of one line of text.
        var line: CGFloat
        var fontSize: CGFloat
        /// The width of the line around the body.
        var outline: CGFloat
        /// The point a tail points at, or a thought's small circles lead to. For a tilted bubble it is the stored
        /// point turned back about the body's center by `turn`, so that painted turned the tail ends on the
        /// stored point.
        var tail: CGPoint
        /// The body's outline is mirrored left to right. The words and the tail are not.
        var flipped: Bool
        /// The angle the bubble is painted turned by, about the center of `body`, in radians as a context counts
        /// them: more than 0 is counterclockwise. 0 for an upright bubble. Every other measure here is the upright
        /// bubble's.
        var turn: CGFloat
        var color: BubbleColor
    }

    /// Measures a bubble on a picture that fills `picture` in the context.
    static func shape(of bubble: Bubble, in picture: CGRect) -> Shape {
        let line = max(1, CGFloat(bubble.size) * picture.height)
        // A font's line is higher than its point size. The point size is brought down by that share, so that one
        // line of the bubble's text is `line` high, as the model promises, whatever the face.
        let natural = naturalLine(of: bubble.font, size: line)
        let fontSize = natural > 0 ? line * line / natural : line

        let typed = bubble.text.trimmingCharacters(in: .whitespacesAndNewlines)
        let words = bubble.capitals ? typed.uppercased() : typed
        let text = FramePainter.attributed(words, font: font(bubble.font, size: fontSize), color: inkColor(of: bubble.color))
        let room = max(line, CGFloat(bubble.width) * picture.width)
        let fitted = words.isEmpty ? CGSize.zero : FramePainter.size(of: text, width: room)
        let block = CGSize(width: max(fitted.width, line * emptyShare), height: max(fitted.height, line))

        let center = CGPoint(x: picture.minX + CGFloat(bubble.x) * picture.width, y: picture.minY + (1 - CGFloat(bubble.y)) * picture.height)
        /// The block of words with room on every side, given in shares of a line.
        func around(_ shares: CGSize) -> CGRect {
            let room = CGSize(width: line * shares.width, height: line * shares.height)
            return CGRect(x: center.x - block.width / 2 - room.width, y: center.y - block.height / 2 - room.height, width: block.width + room.width * 2, height: block.height + room.height * 2)
        }
        let outline = line * (bubble.style == .shout ? shoutOutlineShare : outlineShare)
        /// The bounding rectangle of the body painted around `core`.
        func bounding(_ core: CGRect) -> CGRect {
            switch bubble.style {
            case .plain: return core
            case .speech, .whisper, .box: return core.insetBy(dx: -outline, dy: -outline)
            case .thought: return bumps(round: core, line: line).reduce(CGRect.null) { $0.union($1) }.insetBy(dx: -outline, dy: -outline)
            case .shout: return bounds(of: burst(round: core, line: line)).insetBy(dx: -outline, dy: -outline)
            }
        }
        var core: CGRect
        var body: CGRect
        switch bubble.style {
        case .plain:
            core = around(CGSize(width: edgeShare, height: edgeShare))
            body = core
        case .speech, .whisper, .box:
            body = around(padding)
            core = body.insetBy(dx: outline, dy: outline)
        case .thought:
            core = around(cloudPadding)
            body = bounding(core)
        case .shout:
            core = around(burstPadding)
            body = bounding(core)
        }
        let wider = bodyShare(bubble.bodyWidth)
        let higher = bodyShare(bubble.bodyHeight)
        if bubble.style != .plain, wider > 1 || higher > 1 {
            // The room is added to the plain shape in the middle and the outline is built on that again, so bumps,
            // points and dashes keep their size and a larger body gets more of them.
            core = core.insetBy(dx: -body.width * (wider - 1) / 2, dy: -body.height * (higher - 1) / 2)
            body = bounding(core)
        }
        let angle = turn(of: bubble.tilt)
        var tail = CGPoint(x: picture.minX + CGFloat(bubble.tailX) * picture.width, y: picture.minY + (1 - CGFloat(bubble.tailY)) * picture.height)
        // Not done for an upright bubble: adding the center back can move the point by a rounding step, and an
        // upright bubble has to come out exactly as it did before bubbles could tilt.
        if angle != 0 {
            let dx = tail.x - body.midX
            let dy = tail.y - body.midY
            tail = CGPoint(x: body.midX + dx * cos(angle) + dy * sin(angle), y: body.midY - dx * sin(angle) + dy * cos(angle))
        }
        return Shape(
            body: body,
            core: core,
            words: CGRect(x: center.x - fitted.width / 2, y: center.y - fitted.height / 2, width: fitted.width, height: fitted.height),
            text: text,
            line: line,
            fontSize: fontSize,
            outline: outline,
            tail: tail,
            flipped: bubble.flipped,
            turn: angle,
            color: bubble.color
        )
    }

    /// A bubble's tilt as the angle its painting is turned by. A tilt counts clockwise in degrees and a context
    /// counterclockwise in radians, so the sign changes. A tilt that is not a number is painted upright.
    private static func turn(of tilt: Double) -> CGFloat {
        guard tilt.isFinite else { return 0 }
        // Whole turns come off first, so 360 paints exactly as 0 does and a huge value keeps its precision.
        return -CGFloat(tilt.truncatingRemainder(dividingBy: 360)) * .pi / 180
    }

    /// A body's width or height as it is painted, in multiples of the snug fit: never under it, so letters cannot
    /// cross the outline, and never over `largestBody`.
    private static func bodyShare(_ value: Double) -> CGFloat {
        value.isFinite ? min(max(CGFloat(value), 1), largestBody) : 1
    }

    /// How high CoreText sets one line of a face at `size`.
    private static func naturalLine(of face: BubbleFont, size: CGFloat) -> CGFloat {
        let probe = font(face, size: size)
        let measures = CTFontGetAscent(probe) + CTFontGetDescent(probe) + CTFontGetLeading(probe)
        guard face != .standard else { return measures }
        // CoreText sets some faces, Palatino and Hoefler Text among these, with a fifth more room between lines
        // than their own measures add up to, and has no call that says so. The step from one line to the next is
        // read off two lines it has laid out, at a large size because the answer comes in whole points.
        let large: CGFloat = 1_000
        func height(_ words: String) -> CGFloat {
            FramePainter.size(of: FramePainter.attributed(words, font: font(face, size: large), color: FramePainter.ink), width: large * 100).height
        }
        let step = (height("M\nM") - height("M")) / large * size
        // Only a clear difference counts: the measures are exact and the step is rounded.
        return step > measures * 1.05 ? step : measures
    }

    /// The face a bubble's words are painted in. The standard face when the system does not have the chosen one.
    static func font(_ face: BubbleFont, size: CGFloat) -> CTFont {
        font(named: face.fontName, size: size)
    }

    static func font(named name: String?, size: CGFloat) -> CTFont {
        guard let name else { return FramePainter.font(size: size, bold: true) }
        let font = CTFontCreateWithName(name as CFString, size, nil)
        // CoreText answers a name it does not have with another face and no error. The name of the face it hands
        // back is the only sign.
        guard CTFontCopyPostScriptName(font) as String == name else { return FramePainter.font(size: size, bold: true) }
        return font
    }

    // MARK: Outlines

    private static func cornerRadius(of rect: CGRect, line: CGFloat) -> CGFloat {
        max(0, min(line * cornerShare, rect.width / 2, rect.height / 2))
    }

    private static func bounds(of points: [CGPoint]) -> CGRect {
        guard let first = points.first else { return .zero }
        var low = first
        var high = first
        for point in points {
            low = CGPoint(x: min(low.x, point.x), y: min(low.y, point.y))
            high = CGPoint(x: max(high.x, point.x), y: max(high.y, point.y))
        }
        return CGRect(x: low.x, y: low.y, width: high.x - low.x, height: high.y - low.y)
    }

    /// How long the edge of a rectangle with rounded corners is.
    private static func edgeLength(of rect: CGRect, radius: CGFloat) -> CGFloat {
        2 * (rect.width - 2 * radius) + 2 * (rect.height - 2 * radius) + 2 * .pi * radius
    }

    /// The point `distance` along the edge of a rectangle with rounded corners, starting at the middle of its top
    /// side and going round once. Two points half the edge apart lie opposite each other, and a point as far
    /// before the start as another is after it mirrors that one.
    private static func point(on rect: CGRect, radius: CGFloat, at distance: CGFloat) -> CGPoint {
        let flat = CGSize(width: rect.width - 2 * radius, height: rect.height - 2 * radius)
        let arc = radius * .pi / 2
        func corner(_ x: CGFloat, _ y: CGFloat, _ from: CGFloat, _ along: CGFloat) -> CGPoint {
            let angle = from - (radius > 0 ? along / radius : 0)
            return CGPoint(x: x + radius * cos(angle), y: y + radius * sin(angle))
        }
        let parts: [(length: CGFloat, place: (CGFloat) -> CGPoint)] = [
            (flat.width / 2, { CGPoint(x: rect.midX + $0, y: rect.maxY) }),
            (arc, { corner(rect.maxX - radius, rect.maxY - radius, .pi / 2, $0) }),
            (flat.height, { CGPoint(x: rect.maxX, y: rect.maxY - radius - $0) }),
            (arc, { corner(rect.maxX - radius, rect.minY + radius, 0, $0) }),
            (flat.width, { CGPoint(x: rect.maxX - radius - $0, y: rect.minY) }),
            (arc, { corner(rect.minX + radius, rect.minY + radius, -.pi / 2, $0) }),
            (flat.height, { CGPoint(x: rect.minX, y: rect.minY + radius + $0) }),
            (arc, { corner(rect.minX + radius, rect.maxY - radius, .pi, $0) }),
            (flat.width / 2, { CGPoint(x: rect.minX + radius + $0, y: rect.maxY) })
        ]
        var left = distance
        for part in parts {
            if left <= part.length { return part.place(left) }
            left -= part.length
        }
        return CGPoint(x: rect.midX, y: rect.maxY)
    }

    /// The share of the full measure that bump or point `index` of `count` has. The second half of the round
    /// repeats the first, so each one has its like on the opposite side: the outline's bounding rectangle stays
    /// centered on the words while its left is not the mirror of its right.
    private static func uneven(_ index: Int, of count: Int) -> CGFloat {
        unevenShares[index % max(1, count / 2) % unevenShares.count]
    }

    /// The squares that hold a cloud's bumps: circles of uneven size, evenly spaced round the edge of `core`.
    private static func bumps(round core: CGRect, line: CGFloat) -> [CGRect] {
        let radius = cornerRadius(of: core, line: line)
        let length = edgeLength(of: core, radius: radius)
        let full = line * bumpShare
        // An even count, so that every bump has one opposite it.
        let count = max(8, 2 * Int((length / (full * bumpSpacing) / 2).rounded()))
        return (0..<count).map { index in
            let center = point(on: core, radius: radius, at: length * CGFloat(index) / CGFloat(count))
            let bump = full * uneven(index, of: count)
            return CGRect(x: center.x - bump, y: center.y - bump, width: bump * 2, height: bump * 2)
        }
    }

    /// The corners of a burst, going round once: an inner corner on the edge of `core`, then a point reaching out,
    /// and so on. The points reach out unevenly.
    private static func burst(round core: CGRect, line: CGFloat) -> [CGPoint] {
        let radius = cornerRadius(of: core, line: line)
        let length = edgeLength(of: core, radius: radius)
        // An even count, so that every point has one opposite it.
        let count = max(8, 2 * Int((length / (line * spikeSpacing) / 2).rounded()))
        var corners: [CGPoint] = []
        for index in 0..<count {
            corners.append(point(on: core, radius: radius, at: length * CGFloat(index) / CGFloat(count)))
            let base = point(on: core, radius: radius, at: length * (CGFloat(index) + 0.5) / CGFloat(count))
            // Away from the center, measured as if the shape were as high as it is wide. Measured as it is, the
            // points along the top of a wide burst would lie nearly flat toward its ends.
            let away = CGPoint(x: (base.x - core.midX) / max(1, core.width), y: (base.y - core.midY) / max(1, core.height))
            let far = max(hypot(away.x, away.y), 0.0001)
            let reach = line * spikeShare * uneven(index, of: count)
            corners.append(CGPoint(x: base.x + away.x / far * reach, y: base.y + away.y / far * reach))
        }
        return corners
    }

    /// A part of the body's outline where it is painted: as built, or mirrored left to right about the body's
    /// middle when the bubble is flipped. Tails and a thought's small circles do not go through here, because they
    /// follow the point that is stored.
    private static func placed(_ path: CGPath, in shape: Shape) -> CGPath {
        guard shape.flipped else { return path }
        var mirror = CGAffineTransform(translationX: shape.core.midX * 2, y: 0).scaledBy(x: -1, y: 1)
        return path.copy(using: &mirror) ?? path
    }

    /// How far from the center of `body` the line toward a point `(dx, dy)` away leaves it.
    private static func exit(from body: CGRect, dx: CGFloat, dy: CGFloat, length: CGFloat) -> CGFloat {
        length * min(dx != 0 ? body.width / 2 / abs(dx) : .infinity, dy != 0 ? body.height / 2 / abs(dy) : .infinity)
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
        let edge = exit(from: body, dx: dx, dy: dy, length: length)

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

    /// The small circles that lead from a thought's cloud to its point, the largest next to the cloud. Three when
    /// there is room for them between the body's rectangle and the point, fewer when the point is close, and none
    /// when it is inside the rectangle.
    private static func thoughtCircles(from body: CGRect, to point: CGPoint, line: CGFloat, outline: CGFloat) -> [CGPath] {
        guard !body.contains(point) else { return [] }
        let center = CGPoint(x: body.midX, y: body.midY)
        let dx = point.x - center.x
        let dy = point.y - center.y
        let length = hypot(dx, dy)
        guard length > 0 else { return [] }
        let toward = CGPoint(x: dx / length, y: dy / length)
        let edge = exit(from: body, dx: dx, dy: dy, length: length)
        // The outline reaches past a circle by its own width, so the last circle stops that much short of the point.
        let room = length - outline - edge
        let gap = line * thoughtGap
        var radii = thoughtShares.map { $0 * line }
        // The largest go first when room is short, so what is left still gets smaller toward the point.
        while !radii.isEmpty, radii.reduce(0, { $0 + 2 * $1 + gap }) > room {
            radii.removeFirst()
        }
        guard let nearest = radii.first, let last = radii.last else { return [] }
        let from = edge + gap + nearest
        let to = length - outline - last
        return radii.enumerated().map { index, radius in
            let along = radii.count > 1 ? from + (to - from) * CGFloat(index) / CGFloat(radii.count - 1) : to
            return CGPath(ellipseIn: CGRect(x: center.x + toward.x * along - radius, y: center.y + toward.y * along - radius, width: radius * 2, height: radius * 2), transform: nil)
        }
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
            // An upright bubble goes straight into the context, as it did before bubbles could tilt, so its
            // pixels stay what they were.
            let turned = measured.turn != 0
            if turned {
                context.saveGState()
                context.translateBy(x: measured.body.midX, y: measured.body.midY)
                context.rotate(by: measured.turn)
                context.translateBy(x: -measured.body.midX, y: -measured.body.midY)
            }
            switch bubble.style {
            case .plain: paintPlain(measured, in: context)
            case .speech: paintSpeech(measured, in: context)
            case .whisper: paintSpeech(measured, dash: dashShares.map { $0 * measured.line }, in: context)
            case .thought: paintThought(measured, in: context)
            case .shout: paintShout(measured, in: context)
            case .box: paintBox(measured, in: context)
            }
            if turned {
                context.restoreGState()
            }
        }
    }

    /// Paints shapes as one body with one line around all of them together, in the colors of `shape`.
    private static func paint(_ parts: [CGPath], of shape: Shape, dash: [CGFloat] = [], in context: CGContext) {
        let body = bodyColor(of: shape.color)
        if body == nil {
            // An open body has no fill to cover the inner half of the line, or the lines where two shapes meet.
            // So the line goes onto a layer of its own and the shapes are taken out of that layer again, which
            // leaves the picture underneath as it is. Clipping the shapes out would do the same, but a cloud is
            // dozens of shapes, and with a clip for each it took up to ten times as long to paint. The layer ends
            // one line's height past the outline: far enough to cut nothing off, and much smaller than the
            // picture, which every frame of a video would pay for.
            let reach = shape.outline + shape.line
            context.saveGState()
            context.beginTransparencyLayer(in: parts.reduce(CGRect.null) { $0.union($1.boundingBoxOfPath) }.insetBy(dx: -reach, dy: -reach), auxiliaryInfo: nil)
        }
        // The line goes down first, twice as wide as the outline, and the body goes over it. What stays in view is
        // an even line around the shapes together, with no line where two of them meet.
        context.setStrokeColor(inkColor(of: shape.color))
        context.setLineWidth(shape.outline * 2)
        context.setLineDash(phase: 0, lengths: dash)
        for part in parts {
            context.addPath(part)
        }
        context.strokePath()
        context.setLineDash(phase: 0, lengths: [])
        if let body {
            context.setFillColor(body)
        } else {
            // With this blend mode a fill paints nothing and takes away what it covers. Its color only has to be opaque.
            context.setFillColor(FramePainter.white)
            context.setBlendMode(.destinationOut)
        }
        // Filled one after the other: as one path, the part where two overlap could be left open.
        for part in parts {
            context.addPath(part)
            context.fillPath()
        }
        if body == nil {
            context.endTransparencyLayer()
            context.restoreGState()
        }
    }

    private static func paintWords(_ shape: Shape, in context: CGContext) {
        if !shape.words.isEmpty {
            FramePainter.draw(shape.text, in: shape.words, context: context)
        }
    }

    /// A rounded body with a tail. `dash` makes the outline a whisper's.
    private static func paintSpeech(_ shape: Shape, dash: [CGFloat] = [], in context: CGContext) {
        let radius = cornerRadius(of: shape.core, line: shape.line)
        // Mirrored, a whisper's dashes run the other way round. A speech bubble's body is the same either way.
        let body = placed(CGPath(roundedRect: shape.core, cornerWidth: radius, cornerHeight: radius, transform: nil), in: shape)
        let tail = shape.body.contains(shape.tail) ? nil : tailPath(from: shape.core, radius: radius, to: shape.tail, line: shape.line, outline: shape.outline)
        paint([body, tail].compactMap { $0 }, of: shape, dash: dash, in: context)
        paintWords(shape, in: context)
    }

    private static func paintThought(_ shape: Shape, in context: CGContext) {
        let radius = cornerRadius(of: shape.core, line: shape.line)
        // The rounded shape in the middle fills the cloud. Its own outline is hidden: every part of it lies under
        // a bump.
        var parts = [CGPath(roundedRect: shape.core, cornerWidth: radius, cornerHeight: radius, transform: nil)]
        parts += bumps(round: shape.core, line: shape.line).map { placed(CGPath(ellipseIn: $0, transform: nil), in: shape) }
        parts += thoughtCircles(from: shape.body, to: shape.tail, line: shape.line, outline: shape.outline)
        paint(parts, of: shape, in: context)
        paintWords(shape, in: context)
    }

    private static func paintShout(_ shape: Shape, in context: CGContext) {
        let points = CGMutablePath()
        points.addLines(between: burst(round: shape.core, line: shape.line))
        points.closeSubpath()
        let inset = shape.line * burstTailInset
        let tail = shape.body.contains(shape.tail) ? nil : tailPath(from: shape.core.insetBy(dx: inset, dy: inset), radius: 0, to: shape.tail, line: shape.line, outline: shape.outline)
        paint([placed(points, in: shape), tail].compactMap { $0 }, of: shape, in: context)
        paintWords(shape, in: context)
    }

    private static func paintBox(_ shape: Shape, in context: CGContext) {
        // Filled rectangles and no stroked line: a stroke would round the corners, as the others' joins are round.
        context.setFillColor(inkColor(of: shape.color))
        if let body = bodyColor(of: shape.color) {
            context.fill(shape.body)
            context.setFillColor(body)
            context.fill(shape.core)
        } else {
            // An open box is the frame alone. The inside is clipped out of the outer rectangle, not left out of
            // one path with both: that way the frame's inner edge has the same soft pixels as under a filled body.
            context.saveGState()
            context.addRect(context.boundingBoxOfClipPath)
            context.addRect(shape.core)
            context.clip(using: .evenOdd)
            context.fill(shape.body)
            context.restoreGState()
        }
        paintWords(shape, in: context)
    }

    private static func paintPlain(_ shape: Shape, in context: CGContext) {
        guard !shape.words.isEmpty else { return }
        // The edge is the letters' outline, stroked under the letters themselves. Core Text takes the width
        // as a percentage of the font size and centers the stroke on the outline, so twice the edge is asked for
        // and the letters cover the inner half. Dark letters have a white edge and white letters a dark one, so
        // either can be read on any picture.
        let edged = NSMutableAttributedString(attributedString: shape.text)
        edged.addAttributes([
            NSAttributedString.Key(kCTStrokeWidthAttributeName as String): 2 * shape.line * edgeShare / shape.fontSize * 100,
            NSAttributedString.Key(kCTStrokeColorAttributeName as String): shape.color == .night ? FramePainter.ink : FramePainter.white
        ], range: NSRange(location: 0, length: edged.length))
        FramePainter.draw(edged, in: shape.words, context: context)
        FramePainter.draw(shape.text, in: shape.words, context: context)
    }
}
