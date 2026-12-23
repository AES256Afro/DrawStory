import AVFoundation
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Reads a picture, an animated picture or a video from a file as frames for a panel.
enum FrameImport {
    /// One picture and how many animation steps it is held for.
    struct Frame { let image: CGImage; let hold: Int }

    enum Kind { case picture, animation, video, other }

    struct Result {
        let frames: [Frame]
        /// True when the file held more than `limit` frames' worth and the rest was left out.
        let cutShort: Bool
    }

    enum Problem: LocalizedError {
        case unreadable, noFrames

        var errorDescription: String? {
            switch self {
            case .unreadable: return "This file is not a picture or a video that this device can read."
            case .noFrames: return "No picture could be read from this file."
            }
        }
    }

    /// The content types the file picker should offer: pictures (PNG, JPEG, HEIC, GIF, TIFF, WebP where the
    /// system reads it) and videos (MPEG-4, QuickTime, MPEG).
    static let pickerTypes: [UTType] = {
        var types: [UTType] = [.png, .jpeg, .heic, .gif, .tiff]
        let readable = CGImageSourceCopyTypeIdentifiers() as? [String] ?? []
        if readable.contains(UTType.webP.identifier) { types.append(.webP) }
        return types + [.mpeg4Movie, .quickTimeMovie, .mpeg]
    }()

    /// What a file is: a still picture, a picture with more than one frame (an animated GIF or PNG), a video, or
    /// something this app cannot use. Decided by looking into the file, not only at its name.
    ///
    /// A file whose type is a movie counts as a video when AVFoundation can open it, even if it holds only sound;
    /// `frames(from:stepsPerSecond:limit:maxSide:)` then throws `Problem.noFrames`.
    static func kind(of url: URL) -> Kind {
        if contentType(of: url)?.conforms(to: .movie) == true {
            return (try? AVAssetReader(asset: AVURLAsset(url: url))) == nil ? .other : .video
        }
        guard let source = imageSource(for: url) else { return .other }
        return CGImageSourceGetCount(source) > 1 ? .animation : .picture
    }

    /// The file's frames, ready for a project that runs at `stepsPerSecond`, at most `limit` of them, none larger
    /// than `maxSide` pixels on its longer side.
    ///
    /// A still picture is one frame held for 2 steps. An animated picture gives one frame for each of its own, held
    /// for its delay in steps. A video gives one frame for each step of its length, each held for 1 step.
    ///
    /// Every frame comes back decoded: 120 frames of 1920 x 1080 are about 1 GB. Write each frame to disk and let
    /// go of it (and of the `Result`) before decoding or drawing anything else large.
    ///
    /// Throws `Problem`, or `CancellationError` when the task is canceled.
    static func frames(from url: URL, stepsPerSecond: Int, limit: Int = 120, maxSide: Int = 1920) async throws -> Result {
        let steps = max(1, stepsPerSecond)
        let limit = max(1, limit)
        let maxSide = max(1, maxSide)
        switch kind(of: url) {
        case .picture, .animation:
            return try pictureFrames(from: url, stepsPerSecond: steps, limit: limit, maxSide: maxSide)
        case .video:
            return try await videoFrames(from: url, stepsPerSecond: steps, limit: limit, maxSide: maxSide)
        case .other:
            throw Problem.unreadable
        }
    }

    // MARK: - Pictures

    private static let stillHold = 2
    private static let defaultDelay = 0.1

    private static func contentType(of url: URL) -> UTType? {
        (try? url.resourceValues(forKeys: [.contentTypeKey]).contentType) ?? UTType(filenameExtension: url.pathExtension)
    }

    private static func imageSource(for url: URL) -> CGImageSource? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil), CGImageSourceGetCount(source) > 0,
              let identifier = CGImageSourceGetType(source) as String?,
              // ImageIO also opens PDFs, one "frame" a page.
              UTType(identifier)?.conforms(to: .image) == true
        else { return nil }
        return source
    }

    private static func pictureFrames(from url: URL, stepsPerSecond: Int, limit: Int, maxSide: Int) throws -> Result {
        guard let source = imageSource(for: url) else { throw Problem.unreadable }
        let total = CGImageSourceGetCount(source)
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxSide,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        var frames: [Frame] = []
        // Steps owed to (or by) the frames so far from rounding, so the holds add up to the animation's length: a
        // GIF at 10 frames a second in a project at 12 steps a second gets holds of 1, 1, 2, 1, 1 and not all 1.
        var carry = 0.0
        for index in 0..<min(total, limit) {
            try Task.checkCancellation()
            // ImageIO leaves autoreleased buffers behind for each frame, and nothing drains them inside this loop.
            let image = autoreleasepool { CGImageSourceCreateThumbnailAtIndex(source, index, options as CFDictionary) }
            guard let image else { break }
            guard total > 1 else {
                frames.append(Frame(image: image, hold: stillHold))
                break
            }
            let exact = delay(of: source, at: index) * Double(stepsPerSecond) + carry
            let hold = max(1, Int(exact.rounded()))
            // A frame shorter than one step is still held for one. That extra time is not taken back from the
            // frames after it, or one fast stretch would shorten the rest of the animation.
            carry = max(-0.5, exact - Double(hold))
            frames.append(Frame(image: image, hold: hold))
        }
        guard !frames.isEmpty else { throw Problem.noFrames }
        return Result(frames: frames, cutShort: total > limit)
    }

    /// Seconds the frame at `index` shows for.
    private static func delay(of source: CGImageSource, at index: Int) -> Double {
        let keys: [(dictionary: CFString, unclamped: CFString, clamped: CFString)] = [
            (kCGImagePropertyGIFDictionary, kCGImagePropertyGIFUnclampedDelayTime, kCGImagePropertyGIFDelayTime),
            (kCGImagePropertyPNGDictionary, kCGImagePropertyAPNGUnclampedDelayTime, kCGImagePropertyAPNGDelayTime),
            (kCGImagePropertyWebPDictionary, kCGImagePropertyWebPUnclampedDelayTime, kCGImagePropertyWebPDelayTime),
            (kCGImagePropertyHEICSDictionary, kCGImagePropertyHEICSUnclampedDelayTime, kCGImagePropertyHEICSDelayTime),
        ]
        guard let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any] else {
            return defaultDelay
        }
        for key in keys {
            guard let format = properties[key.dictionary] as? [CFString: Any] else { continue }
            let delay = (format[key.unclamped] as? Double) ?? (format[key.clamped] as? Double) ?? defaultDelay
            // Browsers play a delay under 20 ms at 100 ms, and GIFs are made expecting that. Compared in whole
            // milliseconds because a stored 0.02 can read back a hair under it.
            return (delay * 1000).rounded() < 20 ? defaultDelay : delay
        }
        return defaultDelay
    }

    // MARK: - Videos

    private static func videoFrames(from url: URL, stepsPerSecond: Int, limit: Int, maxSide: Int) async throws -> Result {
        let asset = AVURLAsset(url: url)
        let range: CMTimeRange
        do {
            guard let track = try await asset.loadTracks(withMediaType: .video).first else { throw Problem.noFrames }
            range = try await track.load(.timeRange)
        } catch let problem as Problem {
            throw problem
        } catch {
            try Task.checkCancellation()
            throw Problem.unreadable
        }

        // Counted from the video track's own start and length, not the file's: sound can run on after the picture
        // ends, and a track that starts late has no frame at time 0.
        var times: [CMTime] = []
        var cutShort = false
        while true {
            let offset = CMTime(value: CMTimeValue(times.count), timescale: CMTimeScale(stepsPerSecond))
            guard offset < range.duration else { break }
            guard times.count < limit else {
                cutShort = true
                break
            }
            times.append(range.start + offset)
        }

        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: maxSide, height: maxSide)
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero

        var frames: [Frame] = []
        for await result in generator.images(for: times) {
            // The last step or two can fall after the last frame the decoder gives. That ends the run.
            guard let image = try? result.image else { break }
            frames.append(Frame(image: image, hold: 1))
        }
        generator.cancelAllCGImageGeneration()
        try Task.checkCancellation()
        guard !frames.isEmpty else { throw Problem.noFrames }
        return Result(frames: frames, cutShort: cutShort)
    }
}
