import AVFoundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

public enum GIFError: Error, LocalizedError, Equatable {
    case cannotReadPictures(String)
    case cannotWrite

    public var errorDescription: String? {
        switch self {
        case .cannotReadPictures(let reason): return "The pictures for the GIF could not be read back from the video: \(reason)"
        case .cannotWrite: return "The GIF could not be written. Check that there is free space, or make a shorter or smaller GIF."
        }
    }
}

/// Turns a project into an animated GIF that repeats forever. A GIF has no sound. For a part of the story, pass
/// `project.onlyScene(_:)` or `project.onlyPanel(_:)`.
///
/// ImageIO keeps every picture in memory until the file is finished and gives them all one table of 256 colors.
/// Measured at 480 x 270: about 0.9 MB for each picture, which is 9 MB for each second of story at 10 pictures a
/// second. So a GIF is for a panel or a scene, not for a long story.
public struct GIFExporter: Sendable {
    /// The most pixels across. The height follows the project's shape. A project that is narrower keeps its own size.
    public var maxWidth: Int
    /// Pictures per second, 1 to 50. A GIF stores the time between two pictures in whole hundredths of a second, so
    /// the rate used is the nearest one that fits: 10, 20, 25 and 50 stay as they are, 12 becomes 12.5, 30 becomes 33.3.
    public var framesPerSecond: Int
    // Tests point this at a folder of their own to check that nothing is left behind.
    var temporaryDirectory = FileManager.default.temporaryDirectory

    public init(maxWidth: Int = 480, framesPerSecond: Int = 10) {
        self.maxWidth = maxWidth
        self.framesPerSecond = framesPerSecond
    }

    /// Hundredths of a second from one picture to the next.
    var frameHundredths: Int {
        // Browsers play a delay under 0.02 s as 0.1 s, so 2 is the shortest step that plays at its real speed.
        min(100, max(2, Int((100 / Double(max(1, framesPerSecond))).rounded())))
    }

    /// How many pictures the GIF of `project` holds.
    func frameCount(for project: StoryProject) -> Int {
        max(1, Int((project.totalDuration * 100 / Double(frameHundredths)).rounded()))
    }

    /// Writes the GIF to `url`, replacing a file already there. `progress` goes from 0 to 1.
    public func export(project: StoryProject, store: ProjectStore, to url: URL, progress: (@Sendable (Double) -> Void)? = nil) async throws {
        let fm = FileManager.default
        let work = temporaryDirectory.appendingPathComponent("drawstory-gif-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: work, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: work) }

        let step = frameHundredths
        // The video is made at the GIF's own rate when that is a whole number, so no picture is painted and encoded
        // only to be skipped when reading back.
        let rate = 100 % step == 0 ? Int32(100 / step) : VideoExporter().framesPerSecond
        let video = work.appendingPathComponent("video.mp4")
        try await VideoExporter(framesPerSecond: rate).export(project: project, store: store, to: video) { progress?($0 * GIFExporter.videoShare) }

        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: video))
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        generator.appliesPreferredTrackTransform = true
        // Only the width limits the size: the box is taller than a picture of the project's shape can get.
        let width = CGFloat(max(1, maxWidth))
        generator.maximumSize = CGSize(width: width, height: (width * CGFloat(project.height) / CGFloat(max(1, project.width))).rounded(.up) + 1)

        let count = frameCount(for: project)
        // The GIF is built in the work folder and moved when it is complete, so a failure leaves nothing at `url`.
        let unfinished = work.appendingPathComponent("story.gif")
        guard let destination = CGImageDestinationCreateWithURL(unfinished as CFURL, UTType.gif.identifier as CFString, count, nil) else {
            throw GIFError.cannotWrite
        }
        CGImageDestinationSetProperties(destination, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
        let timing = [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: Double(step) / 100]] as CFDictionary
        let times = (0..<count).map { CMTime(value: Int64($0 * step), timescale: 100) }
        var added = 0
        // Asking for all the times at once lets the generator decode the video in one pass, which measured 2.5 times
        // faster than one call for each picture. Each picture is handed on as soon as it arrives, so none pile up here.
        for await result in generator.images(for: times) {
            try Task.checkCancellation()
            let picture: CGImage
            do {
                picture = try result.image
            } catch {
                throw GIFError.cannotReadPictures(error.localizedDescription)
            }
            CGImageDestinationAddImage(destination, picture, timing)
            added += 1
            progress?(GIFExporter.videoShare + (0.95 - GIFExporter.videoShare) * Double(added) / Double(count))
        }
        try Task.checkCancellation()
        guard added == count else { throw GIFError.cannotReadPictures("only \(added) of \(count) arrived") }
        guard CGImageDestinationFinalize(destination) else { throw GIFError.cannotWrite }

        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? fm.removeItem(at: url)
        try fm.moveItem(at: unfinished, to: url)
        progress?(1)
    }

    /// The part of `progress` that making the video takes. The rest is reading the pictures back and writing the file.
    private static let videoShare = 0.5
}
