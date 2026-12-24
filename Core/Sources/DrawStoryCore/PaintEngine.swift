import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// What a paint brush is made to look like. The line brushes are PencilKit's and are not here.
public enum PaintMedium: String, Codable, CaseIterable, Sendable {
    case charcoal, pastel, oil, paint, airbrush, smudge, eraser

    public var label: String {
        switch self {
        case .charcoal: return "Charcoal"
        case .pastel: return "Soft pastel"
        case .oil: return "Oil"
        case .paint: return "Paint"
        case .airbrush: return "Airbrush"
        case .smudge: return "Smudge"
        case .eraser: return "Eraser"
        }
    }

    /// True for the brushes that put no color of their own down.
    public var takesNoColor: Bool {
        self == .smudge || self == .eraser
    }
}

/// One paint brush as it is set.
public struct PaintBrush: Equatable, Codable, Sendable {
    public var medium: PaintMedium
    /// The tip's width in canvas units (the canvas is 1920 wide).
    public var size: Double
    /// The most one stroke covers, 0.05 to 1. Going over a spot again in the same stroke does not pass it.
    public var opacity: Double
    /// How much of that each touch of the tip puts down, 0.05 to 1, so a slow or repeated pass builds up.
    public var flow: Double
    /// How far the marks scatter from the line, as a share of the size, 0 to 1.
    public var spread: Double
    /// How much the paper shows through, 0 to 1.
    public var grain: Double
    /// Whether pressing harder makes the mark wider, and whether it makes it more solid.
    public var pressureSize: Bool
    public var pressureOpacity: Bool

    public static let sizes: ClosedRange<Double> = 2...240
    public static let shares: ClosedRange<Double> = 0.05...1
    public static let amounts: ClosedRange<Double> = 0...1

    public init(medium: PaintMedium, size: Double, opacity: Double, flow: Double, spread: Double, grain: Double, pressureSize: Bool, pressureOpacity: Bool) {
        func inside(_ value: Double, _ range: ClosedRange<Double>, or standard: Double) -> Double {
            value.isFinite ? min(max(value, range.lowerBound), range.upperBound) : standard
        }
        self.medium = medium
        self.size = inside(size, PaintBrush.sizes, or: 24)
        self.opacity = inside(opacity, PaintBrush.shares, or: 1)
        self.flow = inside(flow, PaintBrush.shares, or: 0.5)
        self.spread = inside(spread, PaintBrush.amounts, or: 0)
        self.grain = inside(grain, PaintBrush.amounts, or: 0)
        self.pressureSize = pressureSize
        self.pressureOpacity = pressureOpacity
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let medium = try c.decode(PaintMedium.self, forKey: .medium)
        let standard = PaintBrush.standard(medium)
        self.init(medium: medium,
                  size: try c.decodeIfPresent(Double.self, forKey: .size) ?? standard.size,
                  opacity: try c.decodeIfPresent(Double.self, forKey: .opacity) ?? standard.opacity,
                  flow: try c.decodeIfPresent(Double.self, forKey: .flow) ?? standard.flow,
                  spread: try c.decodeIfPresent(Double.self, forKey: .spread) ?? standard.spread,
                  grain: try c.decodeIfPresent(Double.self, forKey: .grain) ?? standard.grain,
                  pressureSize: try c.decodeIfPresent(Bool.self, forKey: .pressureSize) ?? standard.pressureSize,
                  pressureOpacity: try c.decodeIfPresent(Bool.self, forKey: .pressureOpacity) ?? standard.pressureOpacity)
    }

    /// Each brush as it comes.
    public static func standard(_ medium: PaintMedium) -> PaintBrush {
        switch medium {
        case .charcoal: return PaintBrush(medium: medium, size: 26, opacity: 0.9, flow: 0.6, spread: 0.08, grain: 0.7, pressureSize: false, pressureOpacity: true)
        case .pastel: return PaintBrush(medium: medium, size: 44, opacity: 0.85, flow: 0.35, spread: 0.1, grain: 0.45, pressureSize: false, pressureOpacity: true)
        case .oil: return PaintBrush(medium: medium, size: 36, opacity: 1, flow: 0.8, spread: 0, grain: 0, pressureSize: true, pressureOpacity: false)
        case .paint: return PaintBrush(medium: medium, size: 30, opacity: 1, flow: 0.9, spread: 0, grain: 0.15, pressureSize: true, pressureOpacity: false)
        case .airbrush: return PaintBrush(medium: medium, size: 90, opacity: 0.8, flow: 0.12, spread: 0.25, grain: 0, pressureSize: false, pressureOpacity: true)
        case .smudge: return PaintBrush(medium: medium, size: 50, opacity: 0.8, flow: 0.7, spread: 0, grain: 0, pressureSize: false, pressureOpacity: true)
        case .eraser: return PaintBrush(medium: medium, size: 40, opacity: 1, flow: 1, spread: 0, grain: 0, pressureSize: true, pressureOpacity: false)
        }
    }
}

/// One reading of the finger or the Pencil on the page, in canvas units.
public struct PaintSample: Equatable, Sendable {
    public var x: Double
    public var y: Double
    /// How hard it presses, 0 to 1. A finger reads as 1.
    public var force: Double
    /// How far the Pencil leans, 0 upright to 1 lying flat. A finger reads as 0.
    public var tilt: Double

    public init(x: Double, y: Double, force: Double = 1, tilt: Double = 0) {
        self.x = x
        self.y = y
        self.force = force.isFinite ? min(max(force, 0), 1) : 1
        self.tilt = tilt.isFinite ? min(max(tilt, 0), 1) : 0
    }
}

/// A rectangle of whole pixels.
public struct PixelRect: Equatable, Sendable {
    public var x: Int
    public var y: Int
    public var width: Int
    public var height: Int

    public static let empty = PixelRect(x: 0, y: 0, width: 0, height: 0)

    public init(x: Int, y: Int, width: Int, height: Int) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    public var isEmpty: Bool { width <= 0 || height <= 0 }

    public func union(_ other: PixelRect) -> PixelRect {
        if isEmpty { return other }
        if other.isEmpty { return self }
        let left = min(x, other.x), top = min(y, other.y)
        let right = max(x + width, other.x + other.width), bottom = max(y + height, other.y + other.height)
        return PixelRect(x: left, y: top, width: right - left, height: bottom - top)
    }

    public func clipped(width limitWidth: Int, height limitHeight: Int) -> PixelRect {
        let left = max(x, 0), top = max(y, 0)
        let right = min(x + width, limitWidth), bottom = min(y + height, limitHeight)
        return right > left && bottom > top ? PixelRect(x: left, y: top, width: right - left, height: bottom - top) : .empty
    }
}

/// The pixels of a paint layer: red, green, blue and how solid, one byte each, the color already multiplied by how
/// solid it is, rows from the top. A paint layer is a picture and not a list of strokes.
public final class PaintSurface {
    public let width: Int
    public let height: Int
    public internal(set) var pixels: [UInt8] {
        didSet { changes &+= 1 }
    }
    /// Counts up whenever the pixels change, so a picture or a file made from them can be told to be out of date.
    public internal(set) var changes = 0
    private var savedPNG: (changes: Int, data: Data)?

    public init(width: Int, height: Int) {
        self.width = max(1, width)
        self.height = max(1, height)
        pixels = [UInt8](repeating: 0, count: self.width * self.height * 4)
    }

    /// A PNG read into a surface of the picture's own size. nil when the data is no picture.
    public convenience init?(png data: Data) {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil), let image = CGImageSourceCreateImageAtIndex(source, 0, nil), image.width > 0, image.height > 0 else { return nil }
        self.init(width: image.width, height: image.height)
        draw(image)
    }

    /// A PNG read into a surface of the given size. nil when the data is no picture.
    public convenience init?(png data: Data, width: Int, height: Int) {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil), let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
        self.init(width: width, height: height)
        draw(image)
    }

    public func copy() -> PaintSurface {
        let other = PaintSurface(width: width, height: height)
        other.pixels = pixels
        return other
    }

    /// The smallest rectangle that holds everything painted. Empty when nothing is.
    public var inkBounds: PixelRect {
        var left = width, right = -1, top = height, bottom = -1
        for y in 0..<height {
            var index = y * width * 4 + 3
            for x in 0..<width {
                if pixels[index] != 0 {
                    if x < left { left = x }
                    if x > right { right = x }
                    if y < top { top = y }
                    bottom = y
                }
                index += 4
            }
        }
        return right < left ? .empty : PixelRect(x: left, y: top, width: right - left + 1, height: bottom - top + 1)
    }

    /// True when nothing is painted anywhere.
    public var isBlank: Bool {
        var index = 3
        while index < pixels.count {
            if pixels[index] != 0 { return false }
            index += 4
        }
        return true
    }

    public func clear() {
        pixels = [UInt8](repeating: 0, count: pixels.count)
    }

    /// The color at a pixel as it is stored. Outside the surface it is clear.
    public func pixel(x: Int, y: Int) -> (red: UInt8, green: UInt8, blue: UInt8, alpha: UInt8) {
        guard x >= 0, y >= 0, x < width, y < height else { return (0, 0, 0, 0) }
        let at = (y * width + x) * 4
        return (pixels[at], pixels[at + 1], pixels[at + 2], pixels[at + 3])
    }

    private static let colors = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()

    /// Lays a picture over what is painted, stretched to the surface. This is how a line layer is merged into paint.
    public func draw(_ image: CGImage) {
        pixels.withUnsafeMutableBytes { raw in
            guard let context = CGContext(data: raw.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                          space: PaintSurface.colors, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
            context.interpolationQuality = .high
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
    }

    /// The surface as a picture. It holds its own copy of the pixels.
    public func makeImage() -> CGImage? {
        guard let provider = CGDataProvider(data: Data(pixels) as CFData) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4, space: PaintSurface.colors,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue), provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }

    /// The surface as a PNG file's bytes. Asked twice without a change in between, the second answer costs nothing.
    public func pngData() -> Data? {
        if let savedPNG, savedPNG.changes == changes { return savedPNG.data }
        guard let image = makeImage() else { return nil }
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { return nil }
        savedPNG = (changes, data as Data)
        return data as Data
    }

    /// The pixels inside `rect`, row by row, to put back later.
    public func patch(_ rect: PixelRect) -> [UInt8] {
        let area = rect.clipped(width: width, height: height)
        guard !area.isEmpty else { return [] }
        var out = [UInt8]()
        out.reserveCapacity(area.width * area.height * 4)
        for row in area.y..<(area.y + area.height) {
            let start = (row * width + area.x) * 4
            out.append(contentsOf: pixels[start..<(start + area.width * 4)])
        }
        return out
    }

    /// Puts back what `patch` took from the same rectangle.
    public func put(_ patch: [UInt8], in rect: PixelRect) {
        let area = rect.clipped(width: width, height: height)
        guard !area.isEmpty, patch.count == area.width * area.height * 4 else { return }
        for row in 0..<area.height {
            let start = ((area.y + row) * width + area.x) * 4
            pixels.replaceSubrange(start..<(start + area.width * 4), with: patch[(row * area.width * 4)..<((row + 1) * area.width * 4)])
        }
    }

    /// Fills the area around a point with a color, as a paint bucket does. The area is found in `seen`, a picture of
    /// everything that shows on the page (same size, same layout as `pixels`): it runs from the point to wherever
    /// the picture stops looking like the point, so drawn outlines hold the paint in. The color goes onto this
    /// surface, one pixel past the area's edge so no pale seam is left under an outline.
    @discardableResult
    public func fill(x: Int, y: Int, color: InkColor, seen: [UInt8], tolerance: Int = 48) -> PixelRect {
        guard x >= 0, y >= 0, x < width, y < height, seen.count == pixels.count else { return .empty }
        let count = width * height
        var inside = [Bool](repeating: false, count: count)
        let start = (y * width + x) * 4
        let target = (Int(seen[start]), Int(seen[start + 1]), Int(seen[start + 2]), Int(seen[start + 3]))
        func alike(_ at: Int) -> Bool {
            let p = at * 4
            return abs(Int(seen[p]) - target.0) + abs(Int(seen[p + 1]) - target.1) + abs(Int(seen[p + 2]) - target.2) + abs(Int(seen[p + 3]) - target.3) <= tolerance
        }
        // One row at a time: fill a run, then look for runs to start in the rows above and below it.
        var stack: [(Int, Int)] = [(x, y)]
        var left = x, right = x, top = y, bottom = y
        while let (seedX, seedY) = stack.popLast() {
            let row = seedY * width
            guard !inside[row + seedX], alike(row + seedX) else { continue }
            var from = seedX, to = seedX
            while from > 0, !inside[row + from - 1], alike(row + from - 1) { from -= 1 }
            while to < width - 1, !inside[row + to + 1], alike(row + to + 1) { to += 1 }
            for column in from...to { inside[row + column] = true }
            left = min(left, from); right = max(right, to); top = min(top, seedY); bottom = max(bottom, seedY)
            for next in [seedY - 1, seedY + 1] where next >= 0 && next < height {
                var column = from
                while column <= to {
                    if !inside[next * width + column], alike(next * width + column) {
                        stack.append((column, next))
                        while column <= to, !inside[next * width + column], alike(next * width + column) { column += 1 }
                    } else {
                        column += 1
                    }
                }
            }
        }
        let rect = PixelRect(x: left - 1, y: top - 1, width: right - left + 3, height: bottom - top + 3).clipped(width: width, height: height)
        let alpha = min(max(color.alpha, 0), 1)
        let red = UInt8((color.red * alpha * 255).rounded()), green = UInt8((color.green * alpha * 255).rounded())
        let blue = UInt8((color.blue * alpha * 255).rounded()), solid = UInt8((alpha * 255).rounded())
        let keep = 1 - alpha
        for row in rect.y..<(rect.y + rect.height) {
            for column in rect.x..<(rect.x + rect.width) {
                var takes = inside[row * width + column]
                if !takes {
                    // The pixel just past the edge is filled too.
                    takes = (column > 0 && inside[row * width + column - 1]) || (column < width - 1 && inside[row * width + column + 1])
                        || (row > 0 && inside[(row - 1) * width + column]) || (row < height - 1 && inside[(row + 1) * width + column])
                }
                guard takes else { continue }
                let at = (row * width + column) * 4
                pixels[at] = UInt8(min(255, Double(red) + Double(pixels[at]) * keep))
                pixels[at + 1] = UInt8(min(255, Double(green) + Double(pixels[at + 1]) * keep))
                pixels[at + 2] = UInt8(min(255, Double(blue) + Double(pixels[at + 2]) * keep))
                pixels[at + 3] = UInt8(min(255, Double(solid) + Double(pixels[at + 3]) * keep))
            }
        }
        return rect
    }
}

/// The paper under the dry brushes: charcoal and pastel catch on its bumps and leave its hollows empty.
public enum PaperGrain: String, Codable, CaseIterable, Sendable {
    case fine, rough, canvas

    public var label: String {
        switch self {
        case .fine: return "Fine"
        case .rough: return "Rough"
        case .canvas: return "Canvas"
        }
    }

    /// How high the paper is at a pixel, 0 to 1. The same on every device and every run.
    func height(x: Int, y: Int) -> Double {
        switch self {
        case .fine:
            return PaperGrain.noise(x, y)
        case .rough:
            // Bumps four pixels across with fine ones on top.
            return PaperGrain.smooth(Double(x) / 4, Double(y) / 4) * 0.7 + PaperGrain.noise(x, y) * 0.3
        case .canvas:
            // Threads crossing every six pixels.
            let across = abs(Double((x % 6) - 3)) / 3, down = abs(Double((y % 6) - 3)) / 3
            return min(1, max(across, down) * 0.75 + PaperGrain.noise(x, y) * 0.25)
        }
    }

    private static func noise(_ x: Int, _ y: Int) -> Double {
        var h = UInt64(bitPattern: Int64(x)) &* 0x9E3779B97F4A7C15 ^ UInt64(bitPattern: Int64(y)) &* 0xC2B2AE3D27D4EB4F
        h = (h ^ (h >> 29)) &* 0xBF58476D1CE4E5B9
        h = (h ^ (h >> 32))
        return Double(h & 0xFFFF) / 65535
    }

    private static func smooth(_ x: Double, _ y: Double) -> Double {
        let x0 = Int(x.rounded(.down)), y0 = Int(y.rounded(.down))
        let fx = x - Double(x0), fy = y - Double(y0)
        let top = noise(x0, y0) * (1 - fx) + noise(x0 + 1, y0) * fx
        let bottom = noise(x0, y0 + 1) * (1 - fx) + noise(x0 + 1, y0 + 1) * fx
        return top * (1 - fy) + bottom * fy
    }
}

/// One stroke of a paint brush on a surface. Feed it the readings of the finger or the Pencil in order; it puts the
/// tip down along the way and says which pixels it changed. The same readings always paint the same pixels.
public final class PaintStroke {
    public let surface: PaintSurface
    public let brush: PaintBrush
    private let color: InkColor
    private let paper: PaperGrain
    private let mirror: Bool
    /// The surface as it was when the stroke began. The dry brushes paint from it, and Undo goes back to it.
    private let base: [UInt8]
    /// How much this stroke covers each pixel so far, for the brushes that stop at their opacity.
    private var coverage: [UInt8]
    private var last: PaintSample?
    private var carry = 0.0
    private var random: UInt64
    /// What the wet brushes carry: the oil's own color mixed with what it picked up, or what the smudge drags along.
    private var load: (red: Double, green: Double, blue: Double, alpha: Double)
    private var loaded = false
    private var bristles: [Double] = []
    public private(set) var changed = PixelRect.empty

    public init(surface: PaintSurface, brush: PaintBrush, color: InkColor, paper: PaperGrain = .fine, mirror: Bool = false, seed: UInt64 = 1) {
        self.surface = surface
        self.brush = brush
        self.color = color
        self.paper = paper
        self.mirror = mirror
        base = surface.pixels
        coverage = PaintStroke.stopsAtOpacity(brush.medium) ? [UInt8](repeating: 0, count: surface.width * surface.height) : []
        random = seed &* 0x9E3779B97F4A7C15 &+ 0x1234567
        load = (color.red, color.green, color.blue, 1)
        for _ in 0..<48 {
            bristles.append(0.45 + 0.55 * next())
        }
    }

    /// The dry brushes and the paint stop at their opacity inside one stroke. Oil, the smudge and the eraser work
    /// on what is there and go on working as long as the tip moves over it.
    static func stopsAtOpacity(_ medium: PaintMedium) -> Bool {
        switch medium {
        case .charcoal, .pastel, .paint, .airbrush: return true
        case .oil, .smudge, .eraser: return false
        }
    }

    /// How far apart the tip is put down, as a share of its size.
    private var spacing: Double {
        switch brush.medium {
        case .charcoal: return 0.1
        case .pastel: return 0.12
        case .oil: return 0.06
        case .paint: return 0.08
        case .airbrush: return 0.18
        case .smudge: return 0.08
        case .eraser: return 0.1
        }
    }

    /// Where the tip's edge starts to fade, as a share of its radius. 1 is a hard edge.
    private var hardness: Double {
        switch brush.medium {
        case .charcoal: return 0.7
        case .pastel: return 0.35
        case .oil: return 0.85
        case .paint: return 0.9
        case .airbrush: return 0.0
        case .smudge: return 0.3
        case .eraser: return 0.8
        }
    }

    /// How far the tip moves between two touches, in canvas units.
    private var step: Double {
        max(1, brush.size * spacing)
    }

    @discardableResult
    public func begin(_ sample: PaintSample) -> PixelRect {
        last = sample
        carry = 0
        let rect = dab(at: sample, towards: (1, 0))
        changed = changed.union(rect)
        return rect
    }

    @discardableResult
    public func move(to sample: PaintSample) -> PixelRect {
        guard let from = last else { return begin(sample) }
        let dx = sample.x - from.x, dy = sample.y - from.y
        let length = (dx * dx + dy * dy).squareRoot()
        guard length > 0 else { return .empty }
        let step = self.step
        var rect = PixelRect.empty
        var at = step - carry
        while at <= length {
            let t = at / length
            let point = PaintSample(x: from.x + dx * t, y: from.y + dy * t, force: from.force + (sample.force - from.force) * t, tilt: from.tilt + (sample.tilt - from.tilt) * t)
            rect = rect.union(dab(at: point, towards: (dx / length, dy / length)))
            at += step
        }
        carry = length - (at - step)
        last = sample
        changed = changed.union(rect)
        return rect
    }

    /// What Undo needs to take the stroke back: the rectangle it changed and what was there before.
    public func undoPatch() -> (rect: PixelRect, before: [UInt8]) {
        let rect = changed.clipped(width: surface.width, height: surface.height)
        guard !rect.isEmpty else { return (.empty, []) }
        var before = [UInt8]()
        before.reserveCapacity(rect.width * rect.height * 4)
        for row in rect.y..<(rect.y + rect.height) {
            let start = (row * surface.width + rect.x) * 4
            before.append(contentsOf: base[start..<(start + rect.width * 4)])
        }
        return (rect, before)
    }

    private func next() -> Double {
        random &+= 0x9E3779B97F4A7C15
        var z = random
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        z = z ^ (z >> 31)
        return Double(z >> 11) / Double(1 << 53)
    }

    /// Puts the tip down once, and once more on the other side of the page when the mirror is on.
    private func dab(at sample: PaintSample, towards direction: (Double, Double)) -> PixelRect {
        var x = sample.x, y = sample.y
        if brush.spread > 0 {
            // A point somewhere in a disc around the line.
            let angle = next() * 2 * Double.pi, far = next().squareRoot() * brush.spread * brush.size
            x += cos(angle) * far
            y += sin(angle) * far
        }
        var radius = brush.size / 2
        var strength = brush.flow
        if brush.pressureSize { radius *= 0.35 + 0.65 * sample.force }
        if brush.pressureOpacity { strength *= 0.2 + 0.8 * sample.force }
        if brush.medium == .charcoal || brush.medium == .pastel {
            // The side of the stick: a wider and fainter mark.
            radius *= 1 + sample.tilt * 1.2
            strength *= 1 - sample.tilt * 0.4
        }
        radius = max(radius, 0.75)
        // The tip is put down many times across its own width, more often the wider it is next to the step
        // between two touches. Each touch adds its share, so that one pass at full flow nearly reaches the
        // brush's opacity whatever its width, and a low flow needs several passes. The eraser takes everything
        // at once.
        strength = brush.medium == .eraser ? 1 : min(1, strength * step / (radius * 2) * 2.5)
        var rect = stamp(x: x, y: y, radius: radius, strength: strength, force: sample.force, direction: direction)
        if mirror {
            // The bristles are mirrored too, so the two sides are the same picture turned over.
            rect = rect.union(stamp(x: Double(surface.width) - x, y: y, radius: radius, strength: strength, force: sample.force, direction: (direction.0, -direction.1)))
        }
        return rect
    }

    private func stamp(x: Double, y: Double, radius: Double, strength: Double, force: Double, direction: (Double, Double)) -> PixelRect {
        let width = surface.width, height = surface.height
        let rect = PixelRect(x: Int((x - radius).rounded(.down)) - 1, y: Int((y - radius).rounded(.down)) - 1,
                             width: Int((radius * 2).rounded(.up)) + 3, height: Int((radius * 2).rounded(.up)) + 3).clipped(width: width, height: height)
        guard !rect.isEmpty else { return .empty }
        let medium = brush.medium
        let cap = brush.opacity * min(max(color.alpha, 0), 1)
        let hard = hardness
        let grain = brush.grain
        // Light pressure leaves more of the paper empty.
        let reach = grain * (0.8 - 0.45 * force)

        if medium == .oil || medium == .smudge {
            pickUp(x: x, y: y, radius: radius)
        }
        let red = load.red, green = load.green, blue = load.blue, loadAlpha = load.alpha

        surface.pixels.withUnsafeMutableBufferPointer { pixels in
            for row in rect.y..<(rect.y + rect.height) {
                for column in rect.x..<(rect.x + rect.width) {
                    let dx = Double(column) + 0.5 - x, dy = Double(row) + 0.5 - y
                    let distance = (dx * dx + dy * dy).squareRoot() / radius
                    guard distance < 1 else { continue }
                    var amount = distance <= hard ? 1 : 1 - (distance - hard) / (1 - hard)
                    if medium == .airbrush { amount *= amount }
                    amount *= strength
                    if grain > 0 {
                        let paperHeight = paper.height(x: column, y: row)
                        if medium == .charcoal {
                            // The stick only touches the bumps that stand higher than `reach`.
                            amount *= min(max((paperHeight - reach) / 0.12 + 0.5, 0), 1)
                        } else {
                            amount *= 1 - grain * (1 - paperHeight)
                        }
                    }
                    if medium == .oil || medium == .paint {
                        // Bristles: lines of more and less paint along the way the brush moves.
                        let across = (dx * -direction.1 + dy * direction.0) / radius
                        let bristle = bristles[min(bristles.count - 1, max(0, Int((across * 0.5 + 0.5) * Double(bristles.count))))]
                        amount *= medium == .oil ? bristle : 0.75 + 0.25 * bristle
                    }
                    guard amount > 0.002 else { continue }
                    let at = (row * width + column) * 4
                    switch medium {
                    case .charcoal, .pastel, .paint, .airbrush:
                        let index = row * width + column
                        let covered = Double(coverage[index]) / 255
                        let now = covered + (cap - covered) * min(amount, 1)
                        guard now > covered else { continue }
                        coverage[index] = UInt8(min(255, (now * 255).rounded()))
                        let keep = 1 - now
                        pixels[at] = UInt8(min(255, (color.red * now * 255 + Double(base[at]) * keep).rounded()))
                        pixels[at + 1] = UInt8(min(255, (color.green * now * 255 + Double(base[at + 1]) * keep).rounded()))
                        pixels[at + 2] = UInt8(min(255, (color.blue * now * 255 + Double(base[at + 2]) * keep).rounded()))
                        pixels[at + 3] = UInt8(min(255, (now * 255 + Double(base[at + 3]) * keep).rounded()))
                    case .oil:
                        let put = min(amount, 1) * cap
                        let keep = 1 - put
                        pixels[at] = UInt8(min(255, (red * put * 255 + Double(pixels[at]) * keep).rounded()))
                        pixels[at + 1] = UInt8(min(255, (green * put * 255 + Double(pixels[at + 1]) * keep).rounded()))
                        pixels[at + 2] = UInt8(min(255, (blue * put * 255 + Double(pixels[at + 2]) * keep).rounded()))
                        pixels[at + 3] = UInt8(min(255, (put * 255 + Double(pixels[at + 3]) * keep).rounded()))
                    case .smudge:
                        // What the smudge carries is laid over what is there. It carries nothing over bare paper.
                        let put = min(amount, 1) * cap
                        let keep = 1 - put
                        pixels[at] = UInt8(min(255, (red * loadAlpha * put * 255 + Double(pixels[at]) * keep).rounded()))
                        pixels[at + 1] = UInt8(min(255, (green * loadAlpha * put * 255 + Double(pixels[at + 1]) * keep).rounded()))
                        pixels[at + 2] = UInt8(min(255, (blue * loadAlpha * put * 255 + Double(pixels[at + 2]) * keep).rounded()))
                        pixels[at + 3] = UInt8(min(255, (loadAlpha * put * 255 + Double(pixels[at + 3]) * keep).rounded()))
                    case .eraser:
                        let keep = 1 - min(amount, 1) * cap
                        pixels[at] = UInt8((Double(pixels[at]) * keep).rounded())
                        pixels[at + 1] = UInt8((Double(pixels[at + 1]) * keep).rounded())
                        pixels[at + 2] = UInt8((Double(pixels[at + 2]) * keep).rounded())
                        pixels[at + 3] = UInt8((Double(pixels[at + 3]) * keep).rounded())
                    }
                }
            }
        }
        return rect
    }

    /// Looks at the paint under the middle of the tip. Oil mixes a little of it into its own color, so a stroke
    /// through wet color drags that color along. The smudge takes all of its color from it.
    private func pickUp(x: Double, y: Double, radius: Double) {
        let reach = max(1, Int(radius * 0.35))
        let centerX = Int(x), centerY = Int(y)
        var red = 0.0, green = 0.0, blue = 0.0, alpha = 0.0, count = 0.0
        var row = centerY - reach
        while row <= centerY + reach {
            var column = centerX - reach
            while column <= centerX + reach {
                if column >= 0, row >= 0, column < surface.width, row < surface.height {
                    let at = (row * surface.width + column) * 4
                    red += Double(surface.pixels[at])
                    green += Double(surface.pixels[at + 1])
                    blue += Double(surface.pixels[at + 2])
                    alpha += Double(surface.pixels[at + 3])
                }
                count += 1
                column += max(1, reach / 2)
            }
            row += max(1, reach / 2)
        }
        guard count > 0 else { return }
        let under = alpha / count / 255
        // The color under the tip, taken back out of how solid it is.
        let found = under > 0.001 ? (red / alpha, green / alpha, blue / alpha) : (load.red, load.green, load.blue)
        // How far the tip has come since its last touch, in widths of the brush. What it carries changes by
        // half over a set distance, whatever the size of the brush.
        let travel = step / brush.size
        func share(halfOver widths: Double) -> Double { 1 - pow(0.5, travel / widths) }
        if brush.medium == .smudge {
            if !loaded {
                load = (found.0, found.1, found.2, under)
                loaded = true
            } else {
                // A smudge drags what it holds for about its own width before half of it is gone.
                let take = share(halfOver: 0.8)
                let hue = under > 0.001 ? take : 0
                load = (load.red + (found.0 - load.red) * hue, load.green + (found.1 - load.green) * hue, load.blue + (found.2 - load.blue) * hue, load.alpha + (under - load.alpha) * take)
            }
        } else {
            // Oil takes on what it crosses within half its width,
            let take = share(halfOver: 0.5) * under
            load = (load.red + (found.0 - load.red) * take, load.green + (found.1 - load.green) * take, load.blue + (found.2 - load.blue) * take, 1)
            // and finds its own color again over a width and a half.
            let back = share(halfOver: 1.5)
            load = (load.red + (color.red - load.red) * back, load.green + (color.green - load.green) * back, load.blue + (color.blue - load.blue) * back, 1)
        }
    }
}

/// How firmly a hand presses an Apple Pencil: how much of the Pencil's range counts as pressing fully.
public enum PencilHand: String, CaseIterable, Codable, Sendable {
    case light, normal, firm

    public var label: String {
        switch self {
        case .light: return "Light"
        case .normal: return "Normal"
        case .firm: return "Firm"
        }
    }

    /// The share of the force a Pencil can report at which a paint brush is pressed fully. A hand writes at well
    /// under half of the range, so for most hands that much is the whole of it.
    public var fullAt: Double {
        switch self {
        case .light: return 0.3
        case .normal: return 1 / 2.2
        case .firm: return 0.7
        }
    }
}

public enum PencilPressure {
    /// The lightest a touching Pencil counts as, so that a brush always leaves some mark.
    public static let least = 0.05

    /// How much pressing can be set to change the mark: a quarter of the usual to twice the usual.
    public static let strengths: ClosedRange<Double> = 0.25...2

    /// What a paint brush takes as the pressure of a Pencil that reports `share` of the force it can report:
    /// from `least` to 1. With `on` false every touch presses fully, as a finger's does.
    ///
    /// `strength` bends the way from a light touch to a full one. At 1 it is straight. Above 1 a light touch
    /// counts for less, so the same hand gets thinner and fainter marks out of it; under 1 it counts for more, so
    /// the marks differ less. A full press is a full press at every strength.
    public static func force(share: Double, hand: PencilHand = .normal, strength: Double = 1, on: Bool = true) -> Double {
        guard on, share.isFinite else { return 1 }
        let pressed = min(max(share / hand.fullAt, least), 1)
        let bend = strength.isFinite ? min(max(strength, strengths.lowerBound), strengths.upperBound) : 1
        return max(least, pow(pressed, bend))
    }
}
