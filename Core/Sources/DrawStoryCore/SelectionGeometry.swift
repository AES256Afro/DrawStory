import CoreGraphics
import Foundation

/// The geometry behind Select: what a loop drawn round some strokes takes in, and how a selection is moved,
/// resized and turned about its middle.
public enum SelectionGeometry {
    /// Whether `point` lies inside the closed loop through `loop`. A loop of fewer than three points holds nothing.
    public static func contains(_ point: CGPoint, in loop: [CGPoint]) -> Bool {
        guard loop.count >= 3 else { return false }
        var inside = false
        var before = loop[loop.count - 1]
        for corner in loop {
            // A ray to the right of the point crosses this edge when the edge passes the point's height.
            if (corner.y > point.y) != (before.y > point.y) {
                let crossing = (before.x - corner.x) * (point.y - corner.y) / (before.y - corner.y) + corner.x
                if point.x < crossing {
                    inside.toggle()
                }
            }
            before = corner
        }
        return inside
    }

    /// Whether a stroke with these points counts as inside the loop: at least half of them are. A line that only
    /// passes through the loop stays out, and one that pokes a little over its edge still comes along.
    public static func takesIn(_ points: [CGPoint], loop: [CGPoint]) -> Bool {
        guard !points.isEmpty else { return false }
        let inside = points.filter { contains($0, in: loop) }.count
        return inside * 2 >= points.count
    }

    /// The distance from `point` to the nearest of `points`, or nil for none. For picking the stroke under a tap.
    public static func nearest(_ points: [CGPoint], to point: CGPoint) -> CGFloat? {
        points.map { hypot($0.x - point.x, $0.y - point.y) }.min()
    }

    /// Moves everything by `offset`.
    public static func move(by offset: CGSize) -> CGAffineTransform {
        CGAffineTransform(translationX: offset.width, y: offset.height)
    }

    /// The smallest and largest a selection can be made in one go.
    public static let scales: ClosedRange<CGFloat> = 0.1...10

    /// Makes everything larger or smaller about `middle`, by how much further from it the finger is now than
    /// where it took hold of the corner. Both directions alike, so nothing is stretched out of shape.
    public static func resize(about middle: CGPoint, from start: CGPoint, to now: CGPoint) -> CGAffineTransform {
        let before = hypot(start.x - middle.x, start.y - middle.y)
        guard before > 0.001 else { return .identity }
        let factor = min(max(hypot(now.x - middle.x, now.y - middle.y) / before, scales.lowerBound), scales.upperBound)
        return about(middle, CGAffineTransform(scaleX: factor, y: factor))
    }

    /// Turns everything about `middle` by the angle the finger has gone round it since it took hold.
    public static func turn(about middle: CGPoint, from start: CGPoint, to now: CGPoint) -> CGAffineTransform {
        let angle = atan2(now.y - middle.y, now.x - middle.x) - atan2(start.y - middle.y, start.x - middle.x)
        return about(middle, CGAffineTransform(rotationAngle: angle))
    }

    /// Mirrors everything left to right about `middle`.
    public static func flip(about middle: CGPoint) -> CGAffineTransform {
        about(middle, CGAffineTransform(scaleX: -1, y: 1))
    }

    /// `change` done with `middle` held still.
    private static func about(_ middle: CGPoint, _ change: CGAffineTransform) -> CGAffineTransform {
        CGAffineTransform(translationX: -middle.x, y: -middle.y).concatenating(change).concatenating(CGAffineTransform(translationX: middle.x, y: middle.y))
    }

    /// The points of a straight line, a box or an oval between two corners, close enough together to draw as a
    /// stroke. A box and an oval come back closed: the last point is the first again.
    public static func outline(_ shape: Outline, from: CGPoint, to: CGPoint, spacing: CGFloat = 12) -> [CGPoint] {
        func line(_ a: CGPoint, _ b: CGPoint) -> [CGPoint] {
            let steps = max(1, Int((hypot(b.x - a.x, b.y - a.y) / max(spacing, 1)).rounded(.up)))
            return (0...steps).map { CGPoint(x: a.x + (b.x - a.x) * CGFloat($0) / CGFloat(steps), y: a.y + (b.y - a.y) * CGFloat($0) / CGFloat(steps)) }
        }
        let rect = CGRect(x: min(from.x, to.x), y: min(from.y, to.y), width: abs(to.x - from.x), height: abs(to.y - from.y))
        switch shape {
        case .line:
            return line(from, to)
        case .box:
            let corners = [CGPoint(x: rect.minX, y: rect.minY), CGPoint(x: rect.maxX, y: rect.minY), CGPoint(x: rect.maxX, y: rect.maxY), CGPoint(x: rect.minX, y: rect.maxY)]
            return (0..<4).flatMap { side in Array(line(corners[side], corners[(side + 1) % 4]).dropLast()) } + [corners[0]]
        case .oval:
            // Enough points that the longest step between two of them is about `spacing`.
            let around = CGFloat.pi * (rect.width + rect.height)
            let steps = max(24, Int((around / max(spacing, 1)).rounded(.up)))
            return (0...steps).map { step in
                let angle = 2 * CGFloat.pi * CGFloat(step) / CGFloat(steps)
                return CGPoint(x: rect.midX + rect.width / 2 * cos(angle), y: rect.midY + rect.height / 2 * sin(angle))
            }
        }
    }

    public enum Outline: String, CaseIterable, Sendable {
        case line, box, oval
    }
}
