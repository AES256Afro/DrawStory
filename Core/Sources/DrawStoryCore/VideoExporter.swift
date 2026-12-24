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
public enum VideoShape: String, CaseIterable, Codable, Sendable {
    /// The project's own width and height.
    case asDrawn
    /// 9:16, cut from the middle of each picture: the full height and the middle column. A pan or zoom moves inside
    /// that column, and cards and captions are laid out for its width. A project that is already that narrow is
    /// exported as drawn.
    case tall
    /// 1:1, cut from the middle of each picture the way the tall cut is: the full height and a middle column as
    /// wide as the picture is high. A project that is not wider than it is high is exported as drawn.
    case square
    /// 9:16 with nothing cut: the video is as wide as the picture is high, the whole picture is scaled to that width
    /// and sits in the middle, and the frame above and below it is black. The band above can carry the project's
    /// headline and the one below the captions. A project that is not wider than it is high is exported as drawn.
    case tallBands
    /// 1:1 with the whole picture between two black bands, laid out the way `tallBands` is.
    case squareBands

    public var label: String {
        switch self {
        case .asDrawn: return "As drawn"
        case .tall: return "Tall 9:16"
        case .square: return "Square 1:1"
        case .tallBands: return "Tall 9:16 with bands"
        case .squareBands: return "Square with bands"
        }
    }

    /// True for the shapes that fit the whole picture between a black band above and one below.
    public var hasBands: Bool {
        self == .tallBands || self == .squareBands
    }

    /// True for the shapes that show only the middle column of a wide picture.
    public var cutsPicture: Bool {
        self == .tall || self == .square
    }

    // A file from a newer version can name a shape this version does not know. It is read as drawn: one unknown
    // word must not keep the whole project from loading.
    public init(from decoder: Decoder) throws {
        let name = try decoder.singleValueContainer().decode(String.self)
        self = VideoShape(rawValue: name) ?? .asDrawn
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
        case .square:
            let column = max(2, 2 * (height / 2))
            return column < width ? (column, height) : (width, height)
        case .tallBands:
            let side = max(2, 2 * (height / 2))
            return side < width ? (side, 2 * Int((Double(side) * 16 / 18).rounded())) : (width, height)
        case .squareBands:
            let side = max(2, 2 * (height / 2))
            return side < width ? (side, side) : (width, height)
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
/// one drawing held, or its frames played and repeated from the panel's `loopStart`, with any pan, zoom and sliding
/// cut-outs, over its scene's background when the scene has one and the panel keeps it. A bubble is painted only while it is visible
/// (`Bubble.isVisible(at:)`), and a talking cut-out shows its second picture while the panel's voice is loud
/// (`VoiceLevels`). Voices and sound effects start with their panels, music runs under everything, and the end card
/// comes last.
///
/// In a shape with bands (`VideoShape.hasBands`) the picture sits between two black bands. The project's `headline`
/// is in the top band on every frame, the cards' too, and the captions are in the bottom band. With
/// `StoryProject.wordCaptions` a caption is one word at a time (`CaptionWords`), spread over the part of the panel
/// in which its voice sounds.
///
/// The sound is mixed into a file of its own first. The picture is then encoded once and the two are joined as they
/// are, so the picture's bitrate is the one asked for here.
public struct VideoExporter: Sendable {
    /// Output frame rate. Services expect a normal rate even when the drawings change far less often.
    public var framesPerSecond: Int32
    /// The project's own shape, a cut from the middle of a wide project, or the whole picture between two bands.
    public var shape: VideoShape
    /// The most bytes the finished file may have, or nil for no limit. To fit, the picture gets a lower bitrate and,
    /// when that is not enough for its size, fewer pixels in the same shape. The sound is never changed.
    public var maxBytes: Int?
    /// The most pixels along the picture's longer side, or nil for the project's own size. The shape stays.
    public var maxLongSide: Int?
    /// How many bits a second the picture may use when no size limit asks for less.
    public var quality: ExportQuality
    /// How much of its own volume the music keeps while a voice plays, until the project says otherwise
    /// (`StoryProject.musicUnderVoice`).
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

    public init(framesPerSecond: Int32 = 30, shape: VideoShape = .asDrawn, maxBytes: Int? = nil, maxLongSide: Int? = nil, quality: ExportQuality = .high) {
        self.framesPerSecond = framesPerSecond
        self.shape = shape
        self.maxBytes = maxBytes
        self.maxLongSide = maxLongSide
        self.quality = quality
    }

    /// A video made as `preset` says, in `shape`.
    public init(shape: VideoShape, preset: ExportPreset) {
        self.init(shape: shape, maxBytes: preset.maxBytes, maxLongSide: preset.longSide, quality: preset.quality)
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
        // The sound comes first: under a size limit its size decides how many bytes the picture may take.
        let mixed = work.appendingPathComponent("sound.m4a")
        let heard = try await mix(project: project, store: store, timeline: timeline, work: work, to: mixed)
        let sound: URL? = heard.made ? mixed : nil
        let voiceLevels = heard.voiceLevels
        let speech = heard.speech
        let soundBytes = sound.map(VideoExporter.bytes(of:)) ?? 0

        let full = VideoExporter.fitted(shape.size(width: project.width, height: project.height), longSide: maxLongSide)
        let top = quality.bitrate(width: full.width, height: full.height)
        var plan = Plan(step: 0, bitrate: top)
        var room = 0.0
        if let maxBytes {
            room = Double(maxBytes) * (1 - VideoExporter.containerShare) - Double(soundBytes)
            guard room > 0 else { throw SizeLimitError.noRoomForPicture(limit: maxBytes, sound: soundBytes) }
            plan = VideoExporter.plan(bitrate: room * 8 / max(total, 0.001), size: full, from: 0, top: top)
        }

        let silent = work.appendingPathComponent("video.mp4")
        let joined = work.appendingPathComponent("joined.mp4")
        var smallest: ExportedVideo?
        for attempt in 1...VideoExporter.tries {
            let pixels = VideoExporter.scaled(full, by: VideoExporter.sizeSteps[plan.step])
            let layout = self.layout(for: project, pixels: pixels)
            // The first try moves the bar to 0.9 as an export without a limit does. A later try cannot take it back,
            // so each one moves it half of what is left.
            let reached = attempt == 1 ? 0 : 1 - 0.1 * pow(0.5, Double(attempt - 2))
            let goal = attempt == 1 ? 0.9 : 1 - 0.1 * pow(0.5, Double(attempt - 1))
            try await writeFrames(project: project, store: store, voiceLevels: voiceLevels, speech: speech, layout: layout, bitrate: plan.bitrate, to: silent) { done in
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
            var next = VideoExporter.plan(bitrate: Double(plan.bitrate) * min(0.85, room / picture * 0.9), size: full, from: plan.step, top: top)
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

    /// The video's sound alone, as an .m4a file at `output`: every voice as it will play (clean-up, pitch, room,
    /// volume), the effects and the music. "Play and mix" plays it under the playhead. Returns false, and writes
    /// nothing, when the project holds no sound.
    public func mixSound(project: StoryProject, store: ProjectStore, to output: URL) async throws -> Bool {
        let timeline = project.timeline
        guard !timeline.isEmpty else { return false }
        let fm = FileManager.default
        let work = fm.temporaryDirectory.appendingPathComponent("drawstory-sound-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: work, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: work) }
        try fm.createDirectory(at: output.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? fm.removeItem(at: output)
        return try await mix(project: project, store: store, timeline: timeline, work: work, to: output).made
    }

    /// Gathers the voices, effects and music and mixes them into `output`. Processed voices are made in `work`.
    /// Also returns what the pictures need from the takes, by position in `project.panels`, so each take is read
    /// once: when a talking cut-out's mouth opens, and the stretch in which a voice sounds, for captions that
    /// show one word at a time.
    private func mix(project: StoryProject, store: ProjectStore, timeline: [TimelineEntry], work: URL, to output: URL) async throws -> (made: Bool, voiceLevels: [Int: VoiceLevels], speech: [Int: ClosedRange<Double>]) {
        let fm = FileManager.default
        let total = project.totalDuration
        var voices: [AudioClip] = []
        var effects: [AudioClip] = []
        var voiceLevels: [Int: VoiceLevels] = [:]
        var speech: [Int: ClosedRange<Double>] = [:]
        let wordCaptions = project.showCaptions && project.wordCaptions
        for entry in timeline {
            let panel = project.panels[entry.index]
            if panel.voiceDuration != nil {
                let source = store.voiceURL(project: project.id, panel: panel.id)
                if fm.fileExists(atPath: source.path) {
                    var url = source
                    if panel.voiceIsProcessed {
                        let processed = work.appendingPathComponent("\(panel.id.uuidString).m4a")
                        try VoiceProcessor.render(input: source, panel: panel, output: processed)
                        url = processed
                    }
                    // A room or an echo goes on sounding into the next panel, as it would in a film, but not past the end of the video.
                    let ringing = min(entry.duration + panel.voiceTail, total - entry.start)
                    voices.append(AudioClip(url: url, start: entry.start, maxDuration: ringing, volume: 1, spoken: entry.duration))
                    // The effects keep the take's timing, so the take as recorded is loud at the same times.
                    if let levels = StoryFrames.voiceLevels(of: panel, project: project.id, store: store) {
                        voiceLevels[entry.index] = levels
                    }
                    if wordCaptions, let range = StoryFrames.speech(of: panel, project: project.id, store: store) {
                        speech[entry.index] = range
                    }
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
        guard !(voices.isEmpty && effects.isEmpty && music == nil) else { return (false, voiceLevels, speech) }
        let made = try await renderSound(voices: voices, effects: effects, music: music, musicUnderVoice: project.musicUnderVoice, total: total, to: output)
        return (made, voiceLevels, speech)
    }

    /// The sizes the frames of `project` are painted for in this shape, with `pixels` the video's size after any
    /// size limit. A shape with bands lays the picture out at the project's own size and scales it into the middle
    /// of the frame. A project such a shape exports as drawn gets no bands.
    func layout(for project: StoryProject, pixels: (width: Int, height: Int)) -> FramePainter.Layout {
        let full = shape.size(width: project.width, height: project.height)
        let banded = shape.hasBands && full.width < project.width
        return FramePainter.Layout(width: full.width, height: full.height, pictureWidth: project.width, pixelWidth: pixels.width, pixelHeight: pixels.height, canvas: banded ? CGSize(width: project.width, height: project.height) : nil)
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
    private static func plan(bitrate: Double, size: (width: Int, height: Int), from: Int, top: Int) -> Plan {
        if bitrate >= Double(top) {
            return Plan(step: from, bitrate: top)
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

    /// `size` made to fit `longSide` pixels along its longer side: the same shape, both sides even, never larger.
    static func fitted(_ size: (width: Int, height: Int), longSide: Int?) -> (width: Int, height: Int) {
        let longer = max(size.width, size.height)
        guard let longSide, longSide > 0, longer > longSide else { return size }
        return scaled(size, by: Double(longSide) / Double(longer))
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

    /// Encodes the picture without sound. `voiceLevels` holds the take of each panel whose cut-outs talk and `speech`
    /// the stretch in which each voiced panel's take sounds, both by the panel's position in the project.
    /// `progress` goes from 0 to 1.
    private func writeFrames(project: StoryProject, store: ProjectStore, voiceLevels: [Int: VoiceLevels], speech: [Int: ClosedRange<Double>], layout: FramePainter.Layout, bitrate: Int, to url: URL, progress: (Double) -> Void) async throws {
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

        // Every frame comes from `StoryFrames`, which the playhead in the app asks too, so a moment looks the same
        // under the playhead as in the file.
        let frames = StoryFrames(project: project, store: store, layout: layout, framesPerSecond: Double(framesPerSecond), voiceLevels: voiceLevels, speech: speech)
        let count = frames.frameCount
        var frame: Int64 = 0
        while frame < count {
            let buffer = try frames.buffer(frame: frame)
            while !input.isReadyForMoreMediaData {
                try await Task.sleep(nanoseconds: 2_000_000)
            }
            guard adaptor.append(buffer, withPresentationTime: CMTime(value: frame, timescale: framesPerSecond)) else {
                throw ExportError.writerFailed(writer.error?.localizedDescription ?? "frame \(frame) refused")
            }
            frame += 1
            if frame % 15 == 0 || frame == count {
                progress(min(1, Double(frame) / Double(max(count, 1))))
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
        /// For a voice: the seconds in which it speaks, without its room's tail. The music steps down for these.
        var spoken: Double?
    }

    private static func time(_ seconds: Double) -> CMTime {
        CMTime(seconds: seconds, preferredTimescale: 600)
    }

    /// Mixes the voices, the effects and the music into one AAC file. Returns false, and writes nothing, when none
    /// of them holds any sound.
    private func renderSound(voices: [AudioClip], effects: [AudioClip], music: AudioClip?, musicUnderVoice: Double, total: Double, to output: URL) async throws -> Bool {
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

        // A voice starts with its panel and its words end with it. Its room's tail can run into the next panel's
        // voice, so each voice goes on the first track that is free at its start, as the effects do below.
        var spoken: [ClosedRange<Double>] = []
        var voiceTracks: [(track: AVMutableCompositionTrack, free: Double)] = []
        for clip in voices.sorted(by: { $0.start < $1.start }) {
            var slot = voiceTracks.firstIndex { $0.free <= clip.start }
            if slot == nil, voiceTracks.count < 4, let track = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) {
                voiceTracks.append((track, 0))
                slot = voiceTracks.count - 1
            }
            // With every track still ringing, the tail that ends first is cut short for the new voice.
            let chosen = slot ?? voiceTracks.indices.min { voiceTracks[$0].free < voiceTracks[$1].free }
            guard let chosen else { continue }
            if voiceTracks[chosen].free > clip.start {
                voiceTracks[chosen].track.removeTimeRange(CMTimeRange(start: VideoExporter.time(clip.start), end: VideoExporter.time(voiceTracks[chosen].free)))
            }
            if let range = try await insert(clip, into: voiceTracks[chosen].track) {
                voiceTracks[chosen].free = range.upperBound
                // The ranges the music steps down for must not overlap, so each ends with its panel.
                spoken.append(range.lowerBound...min(range.upperBound, range.lowerBound + (clip.spoken ?? clip.maxDuration)))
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
            let low = Float(music.volume * min(max(musicUnderVoice, 0), 1))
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

/// Paints one video frame into a pixel buffer: the page, an optional scene background, an optional photo, the drawing,
/// cut-outs, bubbles, an optional caption. A frame with bands also gets its two black bands and an optional headline.
enum FramePainter {
    static let ink = CGColor(red: 0x1B / 255, green: 0x1F / 255, blue: 0x24 / 255, alpha: 1)
    static let white = CGColor(red: 1, green: 1, blue: 1, alpha: 1)
    static let black = CGColor(red: 0, green: 0, blue: 0, alpha: 1)

    /// The sizes a frame is painted for.
    struct Layout: Equatable {
        /// The frame that everything is laid out in, in the project's units. With bands the units are the video's
        /// own pixels before any size limit.
        var width: Int
        var height: Int
        /// The whole picture's width in the same units. Wider than the frame for a tall cut, which shows the
        /// picture's middle column. With bands it is the project's width.
        var pictureWidth: Int
        /// The pixels that are painted. Fewer than the frame's units when a size limit makes the video smaller.
        var pixelWidth: Int
        var pixelHeight: Int
        /// The project's own size when the frame has a black band above and below the picture, nil when it has
        /// none. The picture is then laid out at this size, as it is for a video as drawn, and scaled into `stage`.
        var canvas: CGSize?

        /// The whole picture at its own size.
        init(width: Int, height: Int) {
            self.init(width: width, height: height, pictureWidth: width, pixelWidth: width, pixelHeight: height)
        }

        init(width: Int, height: Int, pictureWidth: Int, pixelWidth: Int, pixelHeight: Int, canvas: CGSize? = nil) {
            self.width = width
            self.height = height
            self.pictureWidth = pictureWidth
            self.pixelWidth = pixelWidth
            self.pixelHeight = pixelHeight
            self.canvas = canvas
        }

        /// Where the picture sits in a frame with bands, in the frame's units: across its whole width and in the
        /// middle of its height. nil for a frame without bands.
        var stage: CGRect? {
            guard let canvas, canvas.width > 0 else { return nil }
            // An even height leaves both bands the same whole number of pixels.
            let high = min(CGFloat(height), max(2, 2 * (CGFloat(width) * canvas.height / canvas.width / 2).rounded()))
            return CGRect(x: 0, y: (CGFloat(height) - high) / 2, width: CGFloat(width), height: high)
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
        /// A wiggle's move right and down in the frame's units, and its turn about the middle of the lower edge
        /// in radians, clockwise as the picture is seen.
        var dx: Double = 0
        var dy: Double = 0
        var turn: Double = 0
    }

    /// `shade` from 0 to 1 darkens the picture toward black, for a fade.
    /// `ofPicture` says that `visible` is a share of the whole picture and not of the frame: true for a close part.
    /// A white frame (black with `blackPage`) with the scene's background scaled to fit, the photo filling the picture, the drawing on top
    /// scaled to fit, the cut-outs over that, then the bubbles, and the caption over the bottom. `visible` is the
    /// part of the frame that fills the screen (a unit rectangle from the top left); the caption is not moved by it.
    /// In a tall cut the frame is the picture's middle column, so a pan or zoom moves inside that column, and the
    /// caption is laid out for the column's width. The background belongs to the picture: a pan, a zoom and a tall
    /// cut treat it as they treat the drawing.
    /// Missing pictures are skipped, so a panel nobody drew on comes out blank.
    ///
    /// In a frame with bands (`layout.canvas`) all of that is scaled into the picture's place between the bands and
    /// cut at its edges, so a pan or zoom stays off the bands. The caption goes into the band below the picture,
    /// white on its black: large when it is `oneWord`, smaller and wrapped when it is a whole line. `headline` goes
    /// into the band above, in capitals. Without bands there is no headline and `oneWord` changes nothing.
    ///
    /// `from` is the panel before as it ended, a whole frame without words. With `fromShare` it lies over this
    /// panel and thins out: a dissolve. With `slide` and `slideShare` it is on its way out one side while this
    /// panel comes in from the other, `slideShare` of the way still to go, with a strip of page between the two:
    /// white with a line along each panel's edge, or black with `darkGap` for two black pages. A slide stays
    /// inside the picture's place, so the bands and their words do not move.
    static func frame(background: CGImage? = nil, drawing: CGImage?, photo: CGImage?, cutouts: [Placed] = [], bubbles: [Bubble] = [], visible: CGRect = CGRect(x: 0, y: 0, width: 1, height: 1), ofPicture: Bool = false, blackPage: Bool = false, shade: Double = 0, from: CGImage? = nil, fromShare: Double = 0, slide: PanelSlide = .none, slideShare: Double = 0, darkGap: Bool = false, caption: String, oneWord: Bool = false, headline: String = "", layout: Layout) throws -> CVPixelBuffer {
        try paint(layout) { context, full in
            let stage = layout.stage ?? full
            let sliding = from != nil && slide != .none && slideShare > 0
            // How far apart the two panels' places are: a picture's side and the strip between them.
            let travel = CGSize(width: stage.width * (1 + Panel.slideGap), height: stage.height * (1 + Panel.slideGap))
            // This panel's distance from its place. The context's y runs up, a slide's `down` runs down.
            let arriving = CGVector(dx: slide.start.right * travel.width * min(slideShare, 1), dy: -slide.start.down * travel.height * min(slideShare, 1))
            withPage(layout, in: full, context: context) { page in
                let picture = layout.picture(in: page)
                if sliding {
                    if darkGap {
                        // Black under everything: where two black pages and the strip meet between two pixels,
                        // the white under them would show as a thin gray line.
                        context.setFillColor(black)
                        context.fill(page)
                    }
                    context.saveGState()
                    // With bands `page` is in the project's units, and the move is in the frame's.
                    context.translateBy(x: arriving.dx * page.width / stage.width, y: arriving.dy * page.height / stage.height)
                    // A photo that fills the picture and a zoomed picture are painted past the page's edges, where
                    // the frame's own edge cuts them off. In a slide the strip and the panel before lie there.
                    context.clip(to: page)
                }
                if blackPage {
                    // Before the zoom, so the page is black to its edges whatever part of it shows.
                    context.setFillColor(black)
                    context.fill(page)
                }
                context.saveGState()
                if visible.width > 0, visible.width < 1 || visible.minX != 0 || visible.minY != 0 {
                    // Scale the picture up and shift it so the visible part covers the frame. Core Graphics counts y from the bottom.
                    let scale = 1 / visible.width
                    // A placed close part is a share of the whole picture, which in the shapes that cut the
                    // picture is wider or taller than the frame. The part takes the picture's place and the frame
                    // then shows its middle, as it shows the middle of every panel. A slide stays a share of
                    // the frame, as it always was. Where frame and picture are the same, so are the two.
                    let whole = ofPicture ? picture : page
                    context.translateBy(x: whole.minX - (whole.minX + visible.minX * whole.width) * scale,
                                        y: whole.minY - (whole.minY + (1 - visible.maxY) * whole.height) * scale)
                    context.scaleBy(x: scale, y: scale)
                }
                if let background {
                    // The app saves it from a canvas of the project's size, as it saves a frame's drawing, so it is fitted the same way.
                    let scale = min(picture.width / CGFloat(background.width), picture.height / CGFloat(background.height))
                    let size = CGSize(width: CGFloat(background.width) * scale, height: CGFloat(background.height) * scale)
                    context.draw(background, in: CGRect(x: picture.midX - size.width / 2, y: picture.midY - size.height / 2, width: size.width, height: size.height))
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
                    // The context's y runs up, the picture's down.
                    let rect = CGRect(
                        x: picture.minX + cutout.x * picture.width - cutout.width / 2 + cutout.dx,
                        y: picture.minY + (1 - cutout.y) * picture.height - cutout.height / 2 - cutout.dy,
                        width: cutout.width,
                        height: cutout.height
                    )
                    if cutout.flipped || cutout.turn != 0 {
                        context.saveGState()
                        if cutout.turn != 0 {
                            context.translateBy(x: rect.midX, y: rect.minY)
                            context.rotate(by: -cutout.turn)
                            context.translateBy(x: -rect.midX, y: -rect.minY)
                        }
                        if cutout.flipped {
                            context.translateBy(x: rect.midX, y: 0)
                            context.scaleBy(x: -1, y: 1)
                            context.translateBy(x: -rect.midX, y: 0)
                        }
                        context.draw(cutout.image, in: rect)
                        context.restoreGState()
                    } else {
                        context.draw(cutout.image, in: rect)
                    }
                }
                BubbleLayout.draw(bubbles, in: picture, context: context)
                context.restoreGState()
                if shade > 0 {
                    // A fade darkens the picture and what lies on it. The caption and the headline are painted
                    // after this, so they stay readable through the fade, as subtitles do in a film.
                    context.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: min(shade, 1)))
                    context.fill(page)
                }
                if sliding {
                    context.restoreGState()
                }
            }
            if let from, sliding {
                // The panel before is one place further along the way this panel is going.
                let here = stage.offsetBy(dx: arriving.dx, dy: arriving.dy)
                let there = here.offsetBy(dx: -slide.start.right * travel.width, dy: slide.start.down * travel.height)
                let sideways = slide.start.right != 0
                let gap = sideways
                    ? CGRect(x: min(here.maxX, there.maxX), y: stage.minY, width: stage.width * Panel.slideGap, height: stage.height)
                    : CGRect(x: stage.minX, y: min(here.maxY, there.maxY), width: stage.width, height: stage.height * Panel.slideGap)
                context.saveGState()
                context.clip(to: stage)
                context.setFillColor(darkGap ? black : white)
                context.fill(gap)
                if !darkGap {
                    // Two white pages side by side would read as one picture. A line along each panel's edge
                    // makes them two panels on a page.
                    let line = max(2, min(stage.width, stage.height) * 0.005)
                    context.setFillColor(ink)
                    if sideways {
                        context.fill(CGRect(x: gap.minX, y: gap.minY, width: line, height: gap.height))
                        context.fill(CGRect(x: gap.maxX - line, y: gap.minY, width: line, height: gap.height))
                    } else {
                        context.fill(CGRect(x: gap.minX, y: gap.minY, width: gap.width, height: line))
                        context.fill(CGRect(x: gap.minX, y: gap.maxY - line, width: gap.width, height: line))
                    }
                }
                // `from` is a whole frame. Only its picture moves: with bands, what would come along is cut off.
                context.clip(to: there)
                context.draw(from, in: full.offsetBy(dx: there.minX - stage.minX, dy: there.minY - stage.minY))
                context.restoreGState()
            } else if let from, fromShare > 0 {
                // A dissolve: the panel before, as it ended, lies over this one and thins out. `from` is a whole
                // frame without words. It is painted before the caption and the headline, which change with the cut.
                context.saveGState()
                context.setAlpha(min(fromShare, 1))
                context.draw(from, in: full)
                context.restoreGState()
            }
            if let stage = layout.stage {
                drawBandTexts(headline: headline, caption: caption, oneWord: oneWord, stage: stage, full: full, context: context)
            } else if !caption.isEmpty {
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

    /// A white frame with the card's text in the middle. In a frame with bands the card takes the picture's place
    /// between them, laid out as it is for a video as drawn, and `headline` is in the band above it.
    static func card(_ card: TextCard, headline: String = "", layout: Layout) throws -> CVPixelBuffer {
        try paint(layout) { context, full in
            withPage(layout, in: full, context: context) { page in
                if card.blackPage {
                    context.setFillColor(ink)
                    context.fill(page)
                }
                let title = attributed(card.text, size: page.height * 0.09, bold: true, color: card.blackPage ? white : ink)
                let second = attributed(card.secondLine, size: page.height * 0.04, bold: false, color: card.blackPage ? white : ink)
                let room = page.width * 0.84
                let titleSize = card.text.isEmpty ? .zero : size(of: title, width: room)
                let secondSize = card.secondLine.isEmpty ? .zero : size(of: second, width: room)
                let gap = (titleSize.height > 0 && secondSize.height > 0) ? page.height * 0.03 : 0
                let top = (page.height + titleSize.height + gap + secondSize.height) / 2
                if titleSize.height > 0 {
                    draw(title, in: CGRect(x: (page.width - room) / 2, y: top - titleSize.height, width: room, height: titleSize.height), context: context)
                }
                if secondSize.height > 0 {
                    draw(second, in: CGRect(x: (page.width - room) / 2, y: top - titleSize.height - gap - secondSize.height, width: room, height: secondSize.height), context: context)
                }
            }
            if let stage = layout.stage {
                drawBandTexts(headline: headline, caption: "", oneWord: false, stage: stage, full: full, context: context)
            }
        }
    }

    /// Runs `body` with the rectangle the picture is laid out in. Without bands that is the whole frame. With bands
    /// the frame is black but for the picture's place in its middle, and `body` paints there in the project's own
    /// units and cannot paint outside it.
    private static func withPage(_ layout: Layout, in full: CGRect, context: CGContext, _ body: (CGRect) -> Void) {
        guard let canvas = layout.canvas, let stage = layout.stage else {
            body(full)
            return
        }
        context.setFillColor(black)
        context.fill(full)
        context.setFillColor(white)
        context.fill(stage)
        context.saveGState()
        context.clip(to: stage)
        context.translateBy(x: stage.minX, y: stage.minY)
        context.scaleBy(x: stage.width / canvas.width, y: stage.height / canvas.height)
        body(CGRect(origin: .zero, size: canvas))
        context.restoreGState()
    }

    /// The headline in the band above the picture and the caption in the band below it, white on the bands' black.
    /// The headline is drawn in capitals on up to 3 lines. A caption of one word gets letters a third of its band's
    /// height, or smaller when the word is too long for the band's width. A whole line gets letters a seventh of
    /// the band's height at most and up to 4 lines.
    private static func drawBandTexts(headline: String, caption: String, oneWord: Bool, stage: CGRect, full: CGRect, context: CGContext) {
        let title = headline.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if !title.isEmpty {
            let band = CGRect(x: full.minX, y: stage.maxY, width: full.width, height: full.maxY - stage.maxY)
            draw(title, inBand: band, largest: band.height / 4, lines: 3, context: context)
        }
        if !caption.isEmpty {
            let band = CGRect(x: full.minX, y: full.minY, width: full.width, height: stage.minY - full.minY)
            draw(caption, inBand: band, largest: band.height / (oneWord ? 3 : 7), lines: oneWord ? 1 : 4, context: context)
        }
    }

    /// Draws `text` white and bold in the middle of `band`, at the largest letter size from `largest` down at which
    /// it fits on `lines` lines with a margin around it and no word broken.
    private static func draw(_ text: String, inBand band: CGRect, largest: CGFloat, lines: Int, context: CGContext) {
        let room = CGSize(width: band.width * 0.9, height: band.height * 0.84)
        guard room.width > 0, room.height > 0 else { return }
        var letters = largest
        var drawn = attributed(text, size: letters, bold: true, color: white)
        // Text that fits at no size stops shrinking at a twentieth of the largest and is cut at the band's edge.
        while !fits(drawn, lines: lines, in: room), letters > largest / 20 {
            letters *= 0.92
            drawn = attributed(text, size: letters, bold: true, color: white)
        }
        let needed = size(of: drawn, width: room.width)
        context.saveGState()
        context.clip(to: band)
        draw(drawn, in: CGRect(x: band.midX - room.width / 2, y: band.midY - needed.height / 2, width: room.width, height: needed.height), context: context)
        context.restoreGState()
    }

    /// True when `text`, wrapped to `room`'s width, takes at most `lines` lines and `room`'s height, and every line
    /// but the last ends at a space or a hyphen.
    private static func fits(_ text: NSAttributedString, lines: Int, in room: CGSize) -> Bool {
        let needed = size(of: text, width: room.width)
        guard needed.height <= room.height else { return false }
        let setter = CTFramesetterCreateWithAttributedString(text)
        let frame = CTFramesetterCreateFrame(setter, CFRange(location: 0, length: 0), CGPath(rect: CGRect(x: 0, y: 0, width: room.width, height: needed.height), transform: nil), nil)
        guard let laid = CTFrameGetLines(frame) as? [CTLine], laid.count <= lines else { return false }
        let string = text.string as NSString
        for line in laid.dropLast() {
            let range = CTLineGetStringRange(line)
            guard range.length > 0, let last = UnicodeScalar(string.character(at: range.location + range.length - 1)) else { return false }
            // A line that ends anywhere else was too long for the room and has been broken inside a word.
            guard CharacterSet.whitespacesAndNewlines.contains(last) || last == "-" else { return false }
        }
        return true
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

    /// The background of the scene a panel belongs to. nil when the scene has none, its picture is missing or the
    /// panel goes without it (`Panel.withoutBackground`).
    static func background(of panel: Panel, in project: StoryProject, store: ProjectStore) -> CGImage? {
        guard !panel.withoutBackground, let scene = project.scenes.first(where: { $0.id == panel.sceneID }), scene.hasBackground else { return nil }
        return image(at: store.backgroundImageURL(project: project.id, scene: scene.id))
    }

    /// The pictures of a panel's cut-outs, in the panel's order. nil where the file is missing.
    static func cutoutImages(of panel: Panel, project: UUID, store: ProjectStore) -> [CGImage?] {
        panel.cutouts.map { image(at: store.cutoutURL(project: project, cutout: $0.id)) }
    }

    /// The second pictures of a panel's talking cut-outs, in the panel's order. nil where the cut-out does not talk,
    /// the file is missing, or the panel's line is another character's.
    static func openImages(of panel: Panel, project: UUID, store: ProjectStore) -> [CGImage?] {
        panel.cutouts.map { panel.mouthMoves(for: $0) ? image(at: store.cutoutOpenURL(project: project, cutout: $0.id)) : nil }
    }

    /// The eyes-shut pictures of a panel's blinking cut-outs, in the panel's order.
    static func shutImages(of panel: Panel, project: UUID, store: ProjectStore) -> [CGImage?] {
        panel.cutouts.map { $0.blinks ? image(at: store.cutoutShutURL(project: project, cutout: $0.id)) : nil }
    }

    /// The pictures after the first of a panel's actions, in the panel's order. Empty for a cut-out with one
    /// picture, and cut short at the first file that is missing.
    static func actionImages(of panel: Panel, project: UUID, store: ProjectStore) -> [[CGImage]] {
        panel.cutouts.map { cutout in
            var pictures: [CGImage] = []
            for index in 0..<cutout.extraFrames {
                guard let picture = image(at: store.cutoutFrameURL(project: project, cutout: cutout.id, index: index + 1)) else { break }
                pictures.append(picture)
            }
            return pictures
        }
    }

    /// The cut-outs where they are at `progress` through the panel (0 at the start, 1 at the end). A cut-out without a picture is skipped.
    /// `open` is for a video frame on which the mouths are open: the panel's `openImages`, each of which takes its
    /// cut-out's usual picture's place, centered on the same point. It is painted at the cut-out's `openWidth` x
    /// `openHeight` when both are set and at the usual picture's size otherwise. Without `open` every cut-out
    /// shows its usual picture.
    /// `time` is seconds into the panel, for what changes by the clock: an action shows the picture of `frames`
    /// that is due (and never an open mouth or shut eyes), a blinking cut-out shows its picture of `shut` while
    /// its eyes are shut, and a wiggle moves or turns the cut-out.
    static func placed(_ cutouts: [Cutout], images: [CGImage?], open: [CGImage?] = [], frames: [[CGImage]] = [], shut: [CGImage?] = [], at progress: Double, time: Double = 0, fps: Int = 12) -> [Placed] {
        var placed: [Placed] = []
        for (index, (cutout, image)) in zip(cutouts, images).enumerated() {
            guard let image else { continue }
            let center = cutout.center(at: progress)
            var shown = image
            var size = (width: cutout.width, height: cutout.height)
            if cutout.extraFrames > 0 {
                let due = cutout.actionFrame(at: time, fps: fps)
                if due > 0, frames.indices.contains(index), !frames[index].isEmpty {
                    shown = frames[index][min(due, frames[index].count) - 1]
                }
            } else if cutout.isBlinking(at: time), shut.indices.contains(index), let closed = shut[index] {
                shown = closed
            } else if open.indices.contains(index), let second = open[index] {
                shown = second
                if let width = cutout.openWidth, let height = cutout.openHeight {
                    size = (width, height)
                }
            }
            let move = cutout.wiggleOffset(at: time)
            placed.append(Placed(image: shown, x: center.x, y: center.y, width: size.width * cutout.scale, height: size.height * cutout.scale, flipped: cutout.flipped, dx: move.dx, dy: move.dy, turn: move.turn))
        }
        return placed
    }

    // MARK: Text

    static func font(size: CGFloat, bold: Bool) -> CTFont {
        CTFontCreateUIFontForLanguage(bold ? .emphasizedSystem : .system, size, nil) ?? CTFontCreateWithName("Helvetica" as CFString, size, nil)
    }

    static func attributed(_ text: String, size: CGFloat, bold: Bool, color: CGColor) -> NSAttributedString {
        attributed(text, font: font(size: size, bold: bold), color: color)
    }

    static func attributed(_ text: String, font: CTFont, color: CGColor) -> NSAttributedString {
        var alignment = CTTextAlignment.center
        let style = withUnsafePointer(to: &alignment) { pointer in
            CTParagraphStyleCreate([CTParagraphStyleSetting(spec: .alignment, valueSize: MemoryLayout<CTTextAlignment>.size, value: pointer)], 1)
        }
        return NSAttributedString(string: text, attributes: [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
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
