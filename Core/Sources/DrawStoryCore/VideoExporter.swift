import AVFoundation
import CoreGraphics
import CoreText
import CoreVideo
import ImageIO

public enum ExportError: Error, LocalizedError {
    case noPanels
    case cannotCreateFrame
    case writerFailed(String)
    case exportFailed(String)

    public var errorDescription: String? {
        switch self {
        case .noPanels: return "There are no panels to export."
        case .cannotCreateFrame: return "A panel could not be turned into a video frame."
        case .writerFailed(let reason): return "The video could not be written: \(reason)"
        case .exportFailed(let reason): return "The video could not be finished: \(reason)"
        }
    }
}

/// The shape of an exported video.
public enum VideoShape: String, CaseIterable, Sendable {
    /// The project's own width and height.
    case asDrawn
    /// 9:16, cut from the middle of each picture: the full height and the middle column. A pan or zoom moves inside
    /// that column, and cards and captions are laid out for its width. A project that is already that narrow is
    /// exported as drawn.
    case tall

    public var label: String {
        switch self {
        case .asDrawn: return "As drawn"
        case .tall: return "Tall 9:16"
        }
    }

    /// The video's size for a project `width` x `height`, before any size limit makes it smaller.
    public func size(width: Int, height: Int) -> (width: Int, height: Int) {
        switch self {
        case .asDrawn:
            return (width, height)
        case .tall:
            // H.264 keeps one color for every two by two pixels, so it needs an even width.
            let column = max(2, 2 * Int((Double(height) * 9 / 32).rounded()))
            return column < width ? (column, height) : (width, height)
        }
    }
}

/// What an export wrote.
public struct ExportedVideo: Equatable, Sendable {
    /// The picture's size in pixels. Smaller than the project's when a size limit asked for it.
    public var width: Int
    public var height: Int
    /// The size of the file.
    public var bytes: Int

    public init(width: Int, height: Int, bytes: Int) {
        self.width = width
        self.height = height
        self.bytes = bytes
    }
}

/// Why a video could not be made to fit `VideoExporter.maxBytes`. All sizes are in bytes.
public enum SizeLimitError: Error, LocalizedError, Equatable {
    /// The sound fills the limit, so nothing is left for the picture. `sound` is 0 for a video without sound.
    case noRoomForPicture(limit: Int, sound: Int)
    /// Every try came out over the limit. `smallest` is the smallest file that was made and `width` x `height` its picture.
    /// Nothing says a smaller one is impossible, only that the encoder did not make one.
    case cannotFit(limit: Int, smallest: Int, width: Int, height: Int)

    public var errorDescription: String? {
        switch self {
        case .noRoomForPicture(let limit, 0):
            return "A limit of \(SizeLimitError.text(limit)) leaves no room for a video. Set a higher limit."
        case .noRoomForPicture(let limit, let sound):
            return "The sound alone takes \(SizeLimitError.text(sound)), which leaves no room for the picture under a limit of \(SizeLimitError.text(limit)). Set a higher limit or make the video shorter."
        case .cannotFit(let limit, let smallest, let width, let height):
            return "The video came out at \(SizeLimitError.text(smallest)) at its smallest (\(width) x \(height)), which is over the limit of \(SizeLimitError.text(limit)). Set a higher limit or make the video shorter."
        }
    }

    /// 640 -> "640 bytes", 143_200 -> "143.2 KB", 10_485_760 -> "10.49 MB".
    static func text(_ bytes: Int) -> String {
        if bytes < 1_000 { return "\(bytes) bytes" }
        if bytes < 1_000_000 { return String(format: "%.1f KB", Double(bytes) / 1_000) }
        return String(format: "%.2f MB", Double(bytes) / 1_000_000)
    }
}

/// Turns a project into an H.264 MP4. The title card comes first when it is on. Then each panel shows for its length:
/// one drawing held, or its frames played and repeated, with any pan, zoom, sliding cut-outs and bubbles. Voices and
/// sound effects start with their panels, music runs under everything, and the end card comes last.
///
/// The sound is mixed into a file of its own first. The picture is then encoded once and the two are joined as they
/// are, so the picture's bitrate is the one asked for here.
public struct VideoExporter: Sendable {
    /// Output frame rate. Services expect a normal rate even when the drawings change far less often.
    public var framesPerSecond: Int32
    /// The project's own shape, or a tall cut from the middle of a wide project.
    public var shape: VideoShape
    /// The most bytes the finished file may have, or nil for no limit. To fit, the picture gets a lower bitrate and,
    /// when that is not enough for its size, fewer pixels in the same shape. The sound is never changed.
    public var maxBytes: Int?
    /// How much of its own volume the music keeps while a voice plays.
    public static let duckedShare = 0.3

    /// The picture's bitrate when no limit asks for less.
    static let fullBitrate = 6_000_000
    /// The part of a size limit kept free for the MP4's own tables, which come on top of the picture and the sound.
    static let containerShare = 0.04
    /// The sizes tried under a size limit, as parts of the full width and height, largest first.
    static let sizeSteps: [Double] = [1, 0.75, 2.0 / 3.0, 0.5, 1.0 / 3.0, 0.25]
    /// The fewest bits a second each pixel must get before a smaller size is used. Measured with one key frame a
    /// second: asked for less than about 2, the encoder does not hold the bitrate. Line drawings that hold still
    /// came out 20 to 70 percent over what was asked.
    static let bitsPerPixel = 2.0
    /// How many times the picture is encoded at most before giving up on a size limit.
    static let tries = 3
    /// A picture that takes more than this many times its room makes the next try one size smaller as well. Smaller
    /// misses were mended by asking for a lower bitrate. Larger ones were measured where asking for less no longer
    /// made the file smaller at that size.
    static let farOver = 1.15

    public init(framesPerSecond: Int32 = 30, shape: VideoShape = .asDrawn, maxBytes: Int? = nil) {
        self.framesPerSecond = framesPerSecond
        self.shape = shape
        self.maxBytes = maxBytes
    }

    /// Writes the video to `output`, replacing a file already there, and returns its size. When the export fails,
    /// nothing is written and a file already at `output` stays as it was.
    @discardableResult
    public func export(project: StoryProject, store: ProjectStore, to output: URL, progress: (@Sendable (Double) -> Void)? = nil) async throws -> ExportedVideo {
        let timeline = project.timeline
        guard !timeline.isEmpty else { throw ExportError.noPanels }

        let fm = FileManager.default
        let work = fm.temporaryDirectory.appendingPathComponent("drawstory-export-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: work, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: work) }

        let total = project.totalDuration
        var voices: [AudioClip] = []
        var effects: [AudioClip] = []
        for entry in timeline {
            let panel = project.panels[entry.index]
            if panel.voiceDuration != nil {
                let source = store.voiceURL(project: project.id, panel: panel.id)
                if fm.fileExists(atPath: source.path) {
                    var url = source
                    if panel.voiceEffect != .normal {
                        let processed = work.appendingPathComponent("\(panel.id.uuidString).m4a")
                        try VoiceProcessor.render(input: source, effect: panel.voiceEffect, output: processed)
                        url = processed
                    }
                    voices.append(AudioClip(url: url, start: entry.start, maxDuration: entry.duration, volume: 1))
                }
            }
            for sound in panel.sounds {
                let url = store.soundURL(project: project.id, sound: sound.id)
                let start = entry.start + max(0, sound.offset)
                guard fm.fileExists(atPath: url.path), start < total else { continue }
                // An effect may ring on past its own panel, but not past the end of the video.
                effects.append(AudioClip(url: url, start: start, maxDuration: total - start, volume: sound.volume))
            }
        }
        var music: AudioClip?
        if let track = project.music {
            let url = store.soundURL(project: project.id, sound: track.id)
            if fm.fileExists(atPath: url.path) {
                music = AudioClip(url: url, start: 0, maxDuration: total, volume: track.volume)
            }
        }

        // The sound comes first: under a size limit its size decides how many bytes the picture may take.
        var sound: URL?
        if !(voices.isEmpty && effects.isEmpty && music == nil) {
            let mixed = work.appendingPathComponent("sound.m4a")
            if try await renderSound(voices: voices, effects: effects, music: music, total: total, to: mixed) {
                sound = mixed
            }
        }
        let soundBytes = sound.map(VideoExporter.bytes(of:)) ?? 0

        let full = shape.size(width: project.width, height: project.height)
        var plan = Plan(step: 0, bitrate: VideoExporter.fullBitrate)
        var room = 0.0
        if let maxBytes {
            room = Double(maxBytes) * (1 - VideoExporter.containerShare) - Double(soundBytes)
            guard room > 0 else { throw SizeLimitError.noRoomForPicture(limit: maxBytes, sound: soundBytes) }
            plan = VideoExporter.plan(bitrate: room * 8 / max(total, 0.001), size: full, from: 0)
        }

        let silent = work.appendingPathComponent("video.mp4")
        let joined = work.appendingPathComponent("joined.mp4")
        var smallest: ExportedVideo?
        for attempt in 1...VideoExporter.tries {
            let pixels = VideoExporter.scaled(full, by: VideoExporter.sizeSteps[plan.step])
            let layout = FramePainter.Layout(width: full.width, height: full.height, pictureWidth: project.width, pixelWidth: pixels.width, pixelHeight: pixels.height)
            // The first try moves the bar to 0.9 as an export without a limit does. A later try cannot take it back,
            // so each one moves it half of what is left.
            let reached = attempt == 1 ? 0 : 1 - 0.1 * pow(0.5, Double(attempt - 2))
            let goal = attempt == 1 ? 0.9 : 1 - 0.1 * pow(0.5, Double(attempt - 1))
            try await writeFrames(project: project, store: store, timeline: timeline, layout: layout, bitrate: plan.bitrate, to: silent) { done in
                progress?(reached + (goal - reached) * done)
            }
            var finished = silent
            if let sound {
                try await join(video: silent, sound: sound, to: joined)
                finished = joined
            }
            let made = ExportedVideo(width: pixels.width, height: pixels.height, bytes: VideoExporter.bytes(of: finished))
            guard let maxBytes, made.bytes > maxBytes else {
                try fm.createDirectory(at: output.deletingLastPathComponent(), withIntermediateDirectories: true)
                try? fm.removeItem(at: output)
                try fm.moveItem(at: finished, to: output)
                progress?(1)
                return made
            }
            if made.bytes < smallest?.bytes ?? .max {
                smallest = made
            }
            // The encoder went over what it was asked for. The next try asks for less by the same share and a tenth
            // more, and for at least 15 percent less, so it lands under the limit and not on it.
            let picture = Double(max(1, made.bytes - soundBytes))
            var next = VideoExporter.plan(bitrate: Double(plan.bitrate) * min(0.85, room / picture * 0.9), size: full, from: plan.step)
            if picture > room * VideoExporter.farOver, next.step == plan.step, plan.step < VideoExporter.sizeSteps.count - 1 {
                next.step += 1
            }
            plan = next
            try? fm.removeItem(at: silent)
            try? fm.removeItem(at: joined)
        }
        let best = smallest ?? ExportedVideo(width: full.width, height: full.height, bytes: 0)
        throw SizeLimitError.cannotFit(limit: maxBytes ?? 0, smallest: best.bytes, width: best.width, height: best.height)
    }

    // MARK: Size limit

    /// One way to encode the picture: which of `sizeSteps` and how many bits a second.
    private struct Plan {
        var step: Int
        var bitrate: Int
    }

    /// The plan for a picture that may use `bitrate` bits a second: the largest size, from step `from` down, at which
    /// every pixel still gets `bitsPerPixel`. When no size does, the smallest one is tried anyway: a simple picture
    /// can still fit, and the finished file is checked either way.
    private static func plan(bitrate: Double, size: (width: Int, height: Int), from: Int) -> Plan {
        if bitrate >= Double(fullBitrate) {
            return Plan(step: from, bitrate: fullBitrate)
        }
        let asked = max(1, Int(bitrate))
        for step in from..<sizeSteps.count {
            let pixels = scaled(size, by: sizeSteps[step])
            if bitrate >= bitsPerPixel * Double(pixels.width * pixels.height) {
                return Plan(step: step, bitrate: asked)
            }
        }
        return Plan(step: sizeSteps.count - 1, bitrate: asked)
    }

    /// `size` made smaller by `step` in both directions, which keeps its shape, with both sides even.
    static func scaled(_ size: (width: Int, height: Int), by step: Double) -> (width: Int, height: Int) {
        guard step < 1 else { return size }
        return (max(2, 2 * Int((Double(size.width) * step / 2).rounded())), max(2, 2 * Int((Double(size.height) * step / 2).rounded())))
    }

    private static func bytes(of url: URL) -> Int {
        // Asked of the file system each time: a URL keeps the size it read first, and a second try reuses the path.
        ((try? FileManager.default.attributesOfItem(atPath: url.path))?[.size] as? NSNumber)?.intValue ?? 0
    }

    // MARK: Video

    /// Encodes the picture without sound. `progress` goes from 0 to 1.
    private func writeFrames(project: StoryProject, store: ProjectStore, timeline: [TimelineEntry], layout: FramePainter.Layout, bitrate: Int, to url: URL, progress: (Double) -> Void) async throws {
        let width = layout.pixelWidth
        let height = layout.pixelHeight
        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        let settings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: bitrate,
                AVVideoMaxKeyFrameIntervalKey: Int(framesPerSecond)
            ]
        ]
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
        input.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width,
            kCVPixelBufferHeightKey as String: height
        ])
        guard writer.canAdd(input) else { throw ExportError.writerFailed("video input refused") }
        writer.add(input)
        guard writer.startWriting() else {
            throw ExportError.writerFailed(writer.error?.localizedDescription ?? "could not start")
        }
        writer.startSession(atSourceTime: .zero)

        let rate = Double(framesPerSecond)
        let total = max(project.totalDuration, 0.001)
        var frame: Int64 = 0

        func append(_ buffer: CVPixelBuffer) async throws {
            while !input.isReadyForMoreMediaData {
                try await Task.sleep(nanoseconds: 2_000_000)
            }
            guard adaptor.append(buffer, withPresentationTime: CMTime(value: frame, timescale: framesPerSecond)) else {
                throw ExportError.writerFailed(writer.error?.localizedDescription ?? "frame \(frame) refused")
            }
            frame += 1
        }

        if project.titleCard.enabled {
            let card = try FramePainter.card(project.titleCard, layout: layout)
            let end = Int64((project.leadIn * rate).rounded())
            while frame < end {
                try await append(card)
            }
        }

        for entry in timeline {
            let panel = project.panels[entry.index]
            let caption = project.showCaptions ? panel.text.trimmingCharacters(in: .whitespacesAndNewlines) : ""
            let cutoutImages = FramePainter.cutoutImages(of: panel, project: project.id, store: store)
            let moving = panel.isAnimatedStill
            // One frame's pictures are kept at a time: a long stop-motion panel would not fit in memory otherwise.
            var shown = -1
            var drawing: CGImage?
            var photo: CGImage?
            var buffer: CVPixelBuffer?
            let end = Int64(((entry.start + entry.duration) * rate).rounded())
            while frame < end {
                let time = Double(frame) / rate - entry.start
                let index = panel.frameIndex(at: time, fps: project.framesPerSecond)
                if index != shown {
                    (drawing, photo) = FramePainter.pictures(of: panel.frames[index], project: project.id, store: store)
                    shown = index
                    buffer = nil
                }
                // A still picture is painted once and reused. A pan, zoom or sliding cut-out needs a new painting for every video frame.
                if buffer == nil || moving {
                    let done = entry.duration > 0 ? min(max(time / entry.duration, 0), 1) : 0
                    let placed = FramePainter.placed(panel.cutouts, images: cutoutImages, at: done)
                    buffer = try FramePainter.frame(drawing: drawing, photo: photo, cutouts: placed, bubbles: panel.bubbles, visible: panel.motion.visibleRect(at: done), caption: caption, layout: layout)
                }
                if let buffer {
                    try await append(buffer)
                }
            }
            progress(min(1, (entry.start + entry.duration) / total))
        }

        if project.endCard.enabled {
            let card = try FramePainter.card(project.endCard, layout: layout)
            let end = Int64((total * rate).rounded())
            while frame < end {
                try await append(card)
            }
        }

        input.markAsFinished()
        writer.endSession(atSourceTime: CMTime(value: frame, timescale: framesPerSecond))
        await writer.finishWriting()
        guard writer.status == .completed else {
            throw ExportError.writerFailed(writer.error?.localizedDescription ?? "did not complete")
        }
    }

    // MARK: Audio

    private struct AudioClip {
        var url: URL
        var start: Double
        var maxDuration: Double
        var volume: Double
    }

    private static func time(_ seconds: Double) -> CMTime {
        CMTime(seconds: seconds, preferredTimescale: 600)
    }

    /// Mixes the voices, the effects and the music into one AAC file. Returns false, and writes nothing, when none
    /// of them holds any sound.
    private func renderSound(voices: [AudioClip], effects: [AudioClip], music: AudioClip?, total: Double, to output: URL) async throws -> Bool {
        let composition = AVMutableComposition()
        var parameters: [AVMutableAudioMixInputParameters] = []
        var placed = false

        /// Puts a clip on a track and returns the stretch of the video it covers.
        func insert(_ clip: AudioClip, into track: AVMutableCompositionTrack, at start: Double? = nil, limit: Double? = nil) async throws -> ClosedRange<Double>? {
            let asset = AVURLAsset(url: clip.url)
            guard let source = try await asset.loadTracks(withMediaType: .audio).first else { return nil }
            let length = min(try await asset.load(.duration).seconds, limit ?? clip.maxDuration)
            guard length > 0.01 else { return nil }
            let begin = start ?? clip.start
            try track.insertTimeRange(CMTimeRange(start: .zero, duration: VideoExporter.time(length)), of: source, at: VideoExporter.time(begin))
            placed = true
            return begin...(begin + length)
        }

        // Voices never overlap: each starts with its panel and is cut at the panel's end.
        var spoken: [ClosedRange<Double>] = []
        if !voices.isEmpty, let track = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) {
            for clip in voices {
                if let range = try await insert(clip, into: track) {
                    spoken.append(range)
                }
            }
        }

        // Effects can overlap, so each goes on the first track that is free at its start.
        var effectTracks: [(track: AVMutableCompositionTrack, free: Double, mix: AVMutableAudioMixInputParameters)] = []
        for clip in effects.sorted(by: { $0.start < $1.start }) {
            var slot = effectTracks.firstIndex { $0.free <= clip.start }
            if slot == nil, effectTracks.count < 6, let track = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) {
                effectTracks.append((track, 0, AVMutableAudioMixInputParameters(track: track)))
                slot = effectTracks.count - 1
            }
            guard let slot else { continue }
            if let range = try await insert(clip, into: effectTracks[slot].track) {
                effectTracks[slot].free = range.upperBound
                effectTracks[slot].mix.setVolume(Float(clip.volume), at: VideoExporter.time(range.lowerBound))
            }
        }
        parameters += effectTracks.map(\.mix)

        // Music repeats to the end of the video and steps down while a voice plays.
        if let music, let track = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) {
            var position = 0.0
            while position < total - 0.01 {
                guard let range = try await insert(music, into: track, at: position, limit: total - position) else { break }
                position = range.upperBound
            }
            let mix = AVMutableAudioMixInputParameters(track: track)
            let full = Float(music.volume)
            let low = Float(music.volume * VideoExporter.duckedShare)
            mix.setVolume(full, at: .zero)
            let fade = 0.15
            for range in spoken.sorted(by: { $0.lowerBound < $1.lowerBound }) {
                let down = max(0, range.lowerBound - fade)
                mix.setVolumeRamp(fromStartVolume: full, toEndVolume: low, timeRange: CMTimeRange(start: VideoExporter.time(down), duration: VideoExporter.time(max(0.01, range.lowerBound - down))))
                mix.setVolumeRamp(fromStartVolume: low, toEndVolume: full, timeRange: CMTimeRange(start: VideoExporter.time(range.upperBound), duration: VideoExporter.time(fade)))
            }
            parameters.append(mix)
        }

        guard placed else { return false }
        guard let session = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetAppleM4A) else {
            throw ExportError.exportFailed("no export session for the sound")
        }
        if !parameters.isEmpty {
            let mix = AVMutableAudioMix()
            mix.inputParameters = parameters
            session.audioMix = mix
        }
        do {
            try await session.export(to: output, as: .m4a)
        } catch {
            throw ExportError.exportFailed(error.localizedDescription)
        }
        return true
    }

    /// Puts the encoded picture and the mixed sound into one MP4. Both are copied as they are: encoding the picture
    /// a second time would lose quality and give a file size nobody chose.
    private func join(video: URL, sound: URL, to output: URL) async throws {
        let composition = AVMutableComposition()
        let videoAsset = AVURLAsset(url: video)
        let videoDuration = try await videoAsset.load(.duration)
        guard let sourceVideo = try await videoAsset.loadTracks(withMediaType: .video).first,
              let videoTrack = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) else {
            throw ExportError.exportFailed("no video track")
        }
        try videoTrack.insertTimeRange(CMTimeRange(start: .zero, duration: videoDuration), of: sourceVideo, at: .zero)

        let soundAsset = AVURLAsset(url: sound)
        guard let sourceSound = try await soundAsset.loadTracks(withMediaType: .audio).first,
              let soundTrack = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) else {
            throw ExportError.exportFailed("no sound track")
        }
        try soundTrack.insertTimeRange(CMTimeRange(start: .zero, duration: try await soundAsset.load(.duration)), of: sourceSound, at: .zero)

        guard let session = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetPassthrough) else {
            throw ExportError.exportFailed("no export session")
        }
        session.shouldOptimizeForNetworkUse = true
        do {
            try await session.export(to: output, as: .mp4)
        } catch {
            throw ExportError.exportFailed(error.localizedDescription)
        }
    }
}

/// Paints one video frame into a pixel buffer: the page, an optional photo, the drawing, cut-outs, bubbles, an optional caption.
enum FramePainter {
    static let ink = CGColor(red: 0x1B / 255, green: 0x1F / 255, blue: 0x24 / 255, alpha: 1)
    static let white = CGColor(red: 1, green: 1, blue: 1, alpha: 1)

    /// The sizes a frame is painted for.
    struct Layout: Equatable {
        /// The frame that everything is laid out in, in the project's units.
        var width: Int
        var height: Int
        /// The whole picture's width in the same units. Wider than the frame for a tall cut, which shows the
        /// picture's middle column.
        var pictureWidth: Int
        /// The pixels that are painted. Fewer than the frame's units when a size limit makes the video smaller.
        var pixelWidth: Int
        var pixelHeight: Int

        /// The whole picture at its own size.
        init(width: Int, height: Int) {
            self.init(width: width, height: height, pictureWidth: width, pixelWidth: width, pixelHeight: height)
        }

        init(width: Int, height: Int, pictureWidth: Int, pixelWidth: Int, pixelHeight: Int) {
            self.width = width
            self.height = height
            self.pictureWidth = pictureWidth
            self.pixelWidth = pixelWidth
            self.pixelHeight = pixelHeight
        }

        /// Where the whole picture lies in the frame: centered, so a narrower frame cuts the same from both sides.
        func picture(in full: CGRect) -> CGRect {
            CGRect(x: full.midX - CGFloat(pictureWidth) / 2, y: full.minY, width: CGFloat(pictureWidth), height: full.height)
        }
    }

    /// A cut-out ready to paint: its picture, its center as fractions from the top left, and its size in canvas units.
    struct Placed {
        var image: CGImage
        var x: Double
        var y: Double
        var width: Double
        var height: Double
        var flipped: Bool
    }

    /// A white frame with the photo filling the picture, the drawing on top scaled to fit, the cut-outs over that, then
    /// the bubbles, and the caption over the bottom. `visible` is the part of the frame that fills the screen (a unit
    /// rectangle from the top left); the caption is not moved by it. In a tall cut the frame is the picture's middle
    /// column, so a pan or zoom moves inside that column, and the caption is laid out for the column's width.
    /// Missing pictures are skipped, so a panel nobody drew on comes out blank.
    static func frame(drawing: CGImage?, photo: CGImage?, cutouts: [Placed] = [], bubbles: [Bubble] = [], visible: CGRect = CGRect(x: 0, y: 0, width: 1, height: 1), caption: String, layout: Layout) throws -> CVPixelBuffer {
        try paint(layout) { context, full in
            let picture = layout.picture(in: full)
            context.saveGState()
            if visible.width > 0, visible.width < 1 || visible.minX != 0 || visible.minY != 0 {
                // Scale the picture up and shift it so the visible part covers the frame. Core Graphics counts y from the bottom.
                let scale = 1 / visible.width
                context.translateBy(x: -visible.minX * full.width * scale, y: -(1 - visible.maxY) * full.height * scale)
                context.scaleBy(x: scale, y: scale)
            }
            if let photo {
                // Fill the picture and crop what does not fit, so a photo never leaves empty bars.
                let scale = max(picture.width / CGFloat(photo.width), picture.height / CGFloat(photo.height))
                let size = CGSize(width: CGFloat(photo.width) * scale, height: CGFloat(photo.height) * scale)
                context.draw(photo, in: CGRect(x: picture.midX - size.width / 2, y: picture.midY - size.height / 2, width: size.width, height: size.height))
            }
            if let drawing {
                let scale = min(picture.width / CGFloat(drawing.width), picture.height / CGFloat(drawing.height))
                let size = CGSize(width: CGFloat(drawing.width) * scale, height: CGFloat(drawing.height) * scale)
                context.draw(drawing, in: CGRect(x: picture.midX - size.width / 2, y: picture.midY - size.height / 2, width: size.width, height: size.height))
            }
            for cutout in cutouts {
                let rect = CGRect(
                    x: picture.minX + cutout.x * picture.width - cutout.width / 2,
                    y: picture.minY + (1 - cutout.y) * picture.height - cutout.height / 2,
                    width: cutout.width,
                    height: cutout.height
                )
                if cutout.flipped {
                    context.saveGState()
                    context.translateBy(x: rect.midX, y: 0)
                    context.scaleBy(x: -1, y: 1)
                    context.translateBy(x: -rect.midX, y: 0)
                    context.draw(cutout.image, in: rect)
                    context.restoreGState()
                } else {
                    context.draw(cutout.image, in: rect)
                }
            }
            BubbleLayout.draw(bubbles, in: picture, context: context)
            context.restoreGState()
            if !caption.isEmpty {
                let text = attributed(caption, size: full.height * 0.045, bold: true, color: white)
                let padding = CGSize(width: full.height * 0.03, height: full.height * 0.016)
                let fitted = size(of: text, width: full.width * 0.8)
                let bar = CGRect(
                    x: (full.width - fitted.width) / 2 - padding.width,
                    y: full.height * 0.06,
                    width: fitted.width + padding.width * 2,
                    height: fitted.height + padding.height * 2
                )
                context.setFillColor(ink)
                context.fill(bar)
                draw(text, in: bar.insetBy(dx: padding.width, dy: padding.height), context: context)
            }
        }
    }

    /// A white frame with the card's text in the middle.
    static func card(_ card: TextCard, layout: Layout) throws -> CVPixelBuffer {
        try paint(layout) { context, full in
            let title = attributed(card.text, size: full.height * 0.09, bold: true, color: ink)
            let second = attributed(card.secondLine, size: full.height * 0.04, bold: false, color: ink)
            let room = full.width * 0.84
            let titleSize = card.text.isEmpty ? .zero : size(of: title, width: room)
            let secondSize = card.secondLine.isEmpty ? .zero : size(of: second, width: room)
            let gap = (titleSize.height > 0 && secondSize.height > 0) ? full.height * 0.03 : 0
            let top = (full.height + titleSize.height + gap + secondSize.height) / 2
            if titleSize.height > 0 {
                draw(title, in: CGRect(x: (full.width - room) / 2, y: top - titleSize.height, width: room, height: titleSize.height), context: context)
            }
            if secondSize.height > 0 {
                draw(second, in: CGRect(x: (full.width - room) / 2, y: top - titleSize.height - gap - secondSize.height, width: room, height: secondSize.height), context: context)
            }
        }
    }

    private static func paint(_ layout: Layout, _ body: (CGContext, CGRect) -> Void) throws -> CVPixelBuffer {
        let width = layout.pixelWidth
        let height = layout.pixelHeight
        var created: CVPixelBuffer?
        let attributes: [CFString: Any] = [
            kCVPixelBufferCGImageCompatibilityKey: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey: true,
            kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary
        ]
        let status = CVPixelBufferCreate(kCFAllocatorDefault, width, height, kCVPixelFormatType_32BGRA, attributes as CFDictionary, &created)
        guard status == kCVReturnSuccess, let buffer = created else { throw ExportError.cannotCreateFrame }

        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let context = CGContext(
            data: CVPixelBufferGetBaseAddress(buffer),
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        ) else { throw ExportError.cannotCreateFrame }

        context.setFillColor(white)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.interpolationQuality = .high
        // Everything is laid out in the frame's own units and scaled as it is painted, so a smaller video shows
        // the same picture with the same line breaks.
        if layout.pixelWidth != layout.width || layout.pixelHeight != layout.height {
            context.scaleBy(x: CGFloat(layout.pixelWidth) / CGFloat(layout.width), y: CGFloat(layout.pixelHeight) / CGFloat(layout.height))
        }
        body(context, CGRect(x: 0, y: 0, width: layout.width, height: layout.height))
        return buffer
    }

    /// A painted frame as a picture, for saving it to a file.
    static func picture(from buffer: CVPixelBuffer) -> CGImage? {
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(buffer) else { return nil }
        let bytesPerRow = CVPixelBufferGetBytesPerRow(buffer)
        let height = CVPixelBufferGetHeight(buffer)
        // The bytes are copied because the buffer's memory may only be read while it is locked.
        guard let provider = CGDataProvider(data: Data(bytes: base, count: bytesPerRow * height) as CFData) else { return nil }
        // paint() covers the whole frame with white first, so no pixel is see-through and the picture needs no alpha.
        let layout = CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        return CGImage(width: CVPixelBufferGetWidth(buffer), height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: bytesPerRow, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: layout, provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }

    static func image(at url: URL) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil), let image = CGImageSourceCreateImageAtIndex(source, 0, nil), image.width > 0, image.height > 0 else { return nil }
        return image
    }

    // MARK: Pictures of a panel

    /// A frame's drawing and photo from the project's folder. A photo that is only a guide for drawing is left out.
    static func pictures(of frame: PanelFrame, project: UUID, store: ProjectStore) -> (drawing: CGImage?, photo: CGImage?) {
        let drawing = image(at: store.imageURL(project: project, panel: frame.id))
        let photo = frame.photo == .picture ? image(at: store.photoURL(project: project, frame: frame.id)) : nil
        return (drawing, photo)
    }

    /// The pictures of a panel's cut-outs, in the panel's order. nil where the file is missing.
    static func cutoutImages(of panel: Panel, project: UUID, store: ProjectStore) -> [CGImage?] {
        panel.cutouts.map { image(at: store.cutoutURL(project: project, cutout: $0.id)) }
    }

    /// The cut-outs where they are at `progress` through the panel (0 at the start, 1 at the end). A cut-out without a picture is skipped.
    static func placed(_ cutouts: [Cutout], images: [CGImage?], at progress: Double) -> [Placed] {
        var placed: [Placed] = []
        for (cutout, image) in zip(cutouts, images) {
            guard let image else { continue }
            let center = cutout.center(at: progress)
            placed.append(Placed(image: image, x: center.x, y: center.y, width: cutout.width * cutout.scale, height: cutout.height * cutout.scale, flipped: cutout.flipped))
        }
        return placed
    }

    // MARK: Text

    static func font(size: CGFloat, bold: Bool) -> CTFont {
        CTFontCreateUIFontForLanguage(bold ? .emphasizedSystem : .system, size, nil) ?? CTFontCreateWithName("Helvetica" as CFString, size, nil)
    }

    static func attributed(_ text: String, size: CGFloat, bold: Bool, color: CGColor) -> NSAttributedString {
        var alignment = CTTextAlignment.center
        let style = withUnsafePointer(to: &alignment) { pointer in
            CTParagraphStyleCreate([CTParagraphStyleSetting(spec: .alignment, valueSize: MemoryLayout<CTTextAlignment>.size, value: pointer)], 1)
        }
        return NSAttributedString(string: text, attributes: [
            NSAttributedString.Key(kCTFontAttributeName as String): font(size: size, bold: bold),
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): color,
            NSAttributedString.Key(kCTParagraphStyleAttributeName as String): style
        ])
    }

    static func size(of text: NSAttributedString, width: CGFloat) -> CGSize {
        let setter = CTFramesetterCreateWithAttributedString(text)
        let fitted = CTFramesetterSuggestFrameSizeWithConstraints(setter, CFRange(location: 0, length: 0), nil, CGSize(width: width, height: .greatestFiniteMagnitude), nil)
        return CGSize(width: fitted.width.rounded(.up), height: fitted.height.rounded(.up))
    }

    static func draw(_ text: NSAttributedString, in rect: CGRect, context: CGContext) {
        let setter = CTFramesetterCreateWithAttributedString(text)
        let frame = CTFramesetterCreateFrame(setter, CFRange(location: 0, length: 0), CGPath(rect: rect, transform: nil), nil)
        context.textMatrix = .identity
        CTFrameDraw(frame, context)
    }
}
