import CoreGraphics
import CoreImage
import Foundation
#if canImport(Vision)
import Vision
#endif

/// Tools that make a picture's background see-through, so it can sit over a drawing as a piece of its own.
enum PictureTools {
    /// True when at least one pixel is not fully opaque.
    static func hasTransparency(_ image: CGImage) -> Bool {
        switch image.alphaInfo {
        case .none, .noneSkipFirst, .noneSkipLast: return false
        default: break
        }
        guard let bitmap = Bitmap(image) else { return false }
        return bitmap.bytes.withUnsafeBufferPointer { bytes in
            var at = 3
            while at < bytes.count {
                if bytes[at] != 255 { return true }
                at += 4
            }
            return false
        }
    }

    /// The picture with its background made see-through. The background is every pixel that can be reached from the
    /// picture's edge through pixels whose color is close to the color of the edge pixel the walk started from.
    /// A hole inside the subject (the white of an eye, a window) is kept, because it does not touch the edge.
    /// `tolerance` is the largest color distance that still counts as background, 0 to 1 (0.12 is a good start).
    /// nil when the picture cannot be read. A picture whose edge is already see-through comes back unchanged.
    static func clearingBackground(of image: CGImage, tolerance: Double = 0.12) -> CGImage? {
        guard var bitmap = Bitmap(image) else { return nil }
        let width = bitmap.width, height = bitmap.height, count = width * height
        guard count <= Int(Int32.max) else { return nil }

        // The distance is the length of the RGB difference divided by sqrt(3), on channels of 0 to 1. Squared and on
        // channels of 0 to 255 that is a whole number to compare with, so the walk needs no square root.
        let reach = min(max(tolerance, 0), 1) * 255
        let limit = Int(reach * reach * 3)

        var marks = [UInt8](repeating: Mark.kept, count: count)
        // A pixel is marked when it is pushed, so it is pushed once and the stack never holds more than every pixel.
        // Left uninitialized so that only the part a walk really uses is ever touched.
        var stack = [Int32](unsafeUninitializedCapacity: count) { _, used in used = count }

        let cleared = bitmap.bytes.withUnsafeMutableBufferPointer { pixels in
            marks.withUnsafeMutableBufferPointer { marks in
                stack.withUnsafeMutableBufferPointer { stack in
                    guard let pixels = pixels.baseAddress, let marks = marks.baseAddress, let stack = stack.baseAddress
                    else { return false }
                    guard markBackground(pixels: pixels, marks: marks, stack: stack, width: width, height: height,
                                         limit: limit)
                    else { return false }
                    clearMarked(pixels: pixels, marks: marks, width: width, height: height)
                    return true
                }
            }
        }
        return cleared ? bitmap.image() : image
    }

    /// The picture's subject cut out by the system (Vision's foreground instance mask), background see-through.
    /// Throws `PictureProblem.notAvailable` where the system cannot do it (the iOS Simulator, an old device) and
    /// `PictureProblem.noSubject` when it finds nothing to lift.
    static func liftingSubject(of image: CGImage) async throws -> CGImage {
        #if targetEnvironment(simulator)
        // The request fails or crashes in the simulator, which has no model to run it with.
        throw PictureProblem.notAvailable
        #elseif canImport(Vision)
        guard #available(iOS 17.0, macCatalyst 17.0, macOS 14.0, tvOS 17.0, visionOS 1.0, *) else {
            throw PictureProblem.notAvailable
        }
        // Vision blocks its thread for as long as the model runs, which would starve Swift's own small pool of
        // threads, so the work goes to a queue that can spare one.
        return try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(with: Result { try lifted(image) })
            }
        }
        #else
        throw PictureProblem.notAvailable
        #endif
    }

    /// The picture cut down to the box of its pixels that are not see-through, so a piece's frame hugs what shows.
    /// nil when nothing shows at all. Unchanged when it already fills its box.
    static func trimmed(_ image: CGImage) -> CGImage? {
        guard let bitmap = Bitmap(image) else { return nil }
        let width = bitmap.width, height = bitmap.height
        let box: (left: Int, top: Int, right: Int, bottom: Int)? = bitmap.bytes.withUnsafeBufferPointer { bytes in
            func shows(_ x: Int, _ y: Int) -> Bool { bytes[(y * width + x) * 4 + 3] != 0 }
            func rowShows(_ y: Int) -> Bool { (0..<width).contains { shows($0, y) } }
            guard let top = (0..<height).first(where: rowShows),
                  let bottom = (top..<height).last(where: rowShows)
            else { return nil }
            func columnShows(_ x: Int) -> Bool { (top...bottom).contains { shows(x, $0) } }
            guard let left = (0..<width).first(where: columnShows),
                  let right = (left..<width).last(where: columnShows)
            else { return nil }
            return (left, top, right, bottom)
        }
        guard let box else { return nil }
        let newWidth = box.right - box.left + 1, newHeight = box.bottom - box.top + 1
        if newWidth == width, newHeight == height { return image }

        var cut = [UInt8](repeating: 0, count: newWidth * newHeight * 4)
        cut.withUnsafeMutableBytes { cut in
            bitmap.bytes.withUnsafeBytes { bytes in
                for row in 0..<newHeight {
                    let from = ((box.top + row) * width + box.left) * 4
                    let to = row * newWidth * 4
                    let source = UnsafeRawBufferPointer(rebasing: bytes[from..<(from + newWidth * 4)])
                    UnsafeMutableRawBufferPointer(rebasing: cut[to..<(to + newWidth * 4)]).copyMemory(from: source)
                }
            }
        }
        return Bitmap(width: newWidth, height: newHeight, bytes: cut).image()
    }

    /// The picture made smaller so that its longer side is at most `maxSide` pixels, keeping its see-through parts.
    /// Unchanged when it is already that small.
    static func scaled(_ image: CGImage, maxSide: Int) -> CGImage? {
        let width = image.width, height = image.height
        let longer = max(width, height)
        guard maxSide > 0, longer > 0 else { return nil }
        if longer <= maxSide { return image }
        let factor = Double(maxSide) / Double(longer)
        let newWidth = max(1, Int((Double(width) * factor).rounded()))
        let newHeight = max(1, Int((Double(height) * factor).rounded()))
        guard let context = CGContext(data: nil, width: newWidth, height: newHeight, bitsPerComponent: 8,
                                      bytesPerRow: newWidth * 4, space: colorSpace,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: newWidth, height: newHeight))
        return context.makeImage()
    }

    // MARK: - The bitmap every tool works on

    fileprivate static let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()

    /// A picture as 8-bit RGBA bytes, alpha last and premultiplied, sRGB, top row first.
    private struct Bitmap {
        let width: Int
        let height: Int
        var bytes: [UInt8]

        init(width: Int, height: Int, bytes: [UInt8]) {
            self.width = width
            self.height = height
            self.bytes = bytes
        }

        init?(_ image: CGImage) {
            let width = image.width, height = image.height
            guard width > 0, height > 0 else { return nil }
            var bytes = [UInt8](repeating: 0, count: width * height * 4)
            let drawn = bytes.withUnsafeMutableBytes { buffer -> Bool in
                guard let context = CGContext(data: buffer.baseAddress, width: width, height: height,
                                              bitsPerComponent: 8, bytesPerRow: width * 4,
                                              space: PictureTools.colorSpace,
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
                else { return false }
                // Copy and no interpolation, so a picture already in this format comes through byte for byte.
                context.setBlendMode(.copy)
                context.interpolationQuality = .none
                context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
                return true
            }
            guard drawn else { return nil }
            self.init(width: width, height: height, bytes: bytes)
        }

        func image() -> CGImage? {
            guard let provider = CGDataProvider(data: Data(bytes) as CFData) else { return nil }
            return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                           bytesPerRow: width * 4, space: PictureTools.colorSpace,
                           bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                           provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
        }
    }

    // MARK: - Clearing a background

    private enum Mark {
        static let kept: UInt8 = 0
        /// Background that was see-through before the walk came through it.
        static let passed: UInt8 = 1
        /// Background that showed and is to be made see-through.
        static let cleared: UInt8 = 2
    }

    /// Marks the background. False when no walk could start, which is when the whole edge is already see-through.
    private static func markBackground(
        pixels: UnsafePointer<UInt8>, marks: UnsafeMutablePointer<UInt8>, stack: UnsafeMutablePointer<Int32>,
        width: Int, height: Int, limit: Int
    ) -> Bool {
        var found = false

        func walk(from seed: Int) {
            // A see-through edge pixel has no color to follow, and it is see-through already, so no walk starts there.
            guard marks[seed] == Mark.kept, pixels[seed * 4 + 3] != 0 else { return }
            let (seedRed, seedGreen, seedBlue) = color(pixels, at: seed)

            func joins(_ pixel: Int) -> Bool {
                guard marks[pixel] == Mark.kept else { return false }
                if pixels[pixel * 4 + 3] == 0 {
                    marks[pixel] = Mark.passed
                    return true
                }
                let (red, green, blue) = color(pixels, at: pixel)
                let byRed = red - seedRed, byGreen = green - seedGreen, byBlue = blue - seedBlue
                guard byRed * byRed + byGreen * byGreen + byBlue * byBlue <= limit else { return false }
                marks[pixel] = Mark.cleared
                return true
            }

            found = true
            marks[seed] = Mark.cleared
            stack[0] = Int32(truncatingIfNeeded: seed)
            var top = 1
            while top > 0 {
                top -= 1
                let pixel = Int(stack[top])
                let x = pixel % width
                if x > 0, joins(pixel - 1) {
                    stack[top] = Int32(truncatingIfNeeded: pixel - 1)
                    top += 1
                }
                if x < width - 1, joins(pixel + 1) {
                    stack[top] = Int32(truncatingIfNeeded: pixel + 1)
                    top += 1
                }
                if pixel >= width, joins(pixel - width) {
                    stack[top] = Int32(truncatingIfNeeded: pixel - width)
                    top += 1
                }
                if pixel < (height - 1) * width, joins(pixel + width) {
                    stack[top] = Int32(truncatingIfNeeded: pixel + width)
                    top += 1
                }
            }
        }

        for x in 0..<width {
            walk(from: x)
            walk(from: (height - 1) * width + x)
        }
        for y in 0..<height {
            walk(from: y * width)
            walk(from: y * width + width - 1)
        }
        return found
    }

    /// A pixel's color as it would be at full alpha, each channel 0 to 255.
    @inline(__always)
    private static func color(_ pixels: UnsafePointer<UInt8>, at pixel: Int) -> (red: Int, green: Int, blue: Int) {
        let at = pixel * 4
        let red = Int(pixels[at]), green = Int(pixels[at + 1]), blue = Int(pixels[at + 2]), alpha = Int(pixels[at + 3])
        if alpha == 255 || alpha == 0 { return (red, green, blue) }
        let half = alpha / 2
        return (min(255, (red * 255 + half) / alpha), min(255, (green * 255 + half) / alpha),
                min(255, (blue * 255 + half) / alpha))
    }

    /// Makes the marked background see-through and halves the alpha of the kept pixels that touch it.
    private static func clearMarked(
        pixels: UnsafeMutablePointer<UInt8>, marks: UnsafePointer<UInt8>, width: Int, height: Int
    ) {
        for y in 0..<height {
            for x in 0..<width {
                let pixel = y * width + x, at = pixel * 4
                let mark = marks[pixel]
                if mark == Mark.cleared {
                    pixels[at] = 0
                    pixels[at + 1] = 0
                    pixels[at + 2] = 0
                    pixels[at + 3] = 0
                } else if mark == Mark.kept, pixels[at + 3] != 0 {
                    // Only pixels cleared just now count, not ones that were see-through before: otherwise clearing
                    // a picture a second time would thin the subject's edge again.
                    let touches = (x > 0 && marks[pixel - 1] == Mark.cleared)
                        || (x < width - 1 && marks[pixel + 1] == Mark.cleared)
                        || (y > 0 && marks[pixel - width] == Mark.cleared)
                        || (y < height - 1 && marks[pixel + width] == Mark.cleared)
                    if touches {
                        // The bytes are premultiplied, so the color channels are halved along with the alpha.
                        // Halves round up, so a faint pixel never drops to nothing.
                        pixels[at] -= pixels[at] / 2
                        pixels[at + 1] -= pixels[at + 1] / 2
                        pixels[at + 2] -= pixels[at + 2] / 2
                        pixels[at + 3] -= pixels[at + 3] / 2
                    }
                }
            }
        }
    }

    // MARK: - Lifting a subject

    #if canImport(Vision) && !targetEnvironment(simulator)
    @available(iOS 17.0, macCatalyst 17.0, macOS 14.0, tvOS 17.0, visionOS 1.0, *)
    private static func lifted(_ image: CGImage) throws -> CGImage {
        let request = VNGenerateForegroundInstanceMaskRequest()
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        do {
            try handler.perform([request])
        } catch {
            throw PictureProblem.notAvailable
        }
        guard let result = request.results?.first, !result.allInstances.isEmpty else { throw PictureProblem.noSubject }
        let buffer = try result.generateMaskedImage(ofInstances: result.allInstances, from: handler,
                                                    croppedToInstancesExtent: false)
        let masked = CIImage(cvPixelBuffer: buffer)
        guard let made = CIContext().createCGImage(masked, from: masked.extent, format: .RGBA8, colorSpace: colorSpace)
        else { throw PictureProblem.notAvailable }
        // Core Image picks the alpha layout of what it makes, so the result is redrawn into the layout the other
        // tools return.
        return Bitmap(made)?.image() ?? made
    }
    #endif
}

/// Why a picture's subject could not be lifted.
enum PictureProblem: LocalizedError {
    case notAvailable, noSubject

    var errorDescription: String? {
        switch self {
        case .notAvailable: return "This device cannot lift the subject out of a picture."
        case .noSubject: return "No subject was found in this picture."
        }
    }
}
