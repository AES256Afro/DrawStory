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

/// Turns a project into an H.264 MP4. The title card comes first when it is on. Then each panel shows for its length:
/// one drawing held, or its frames played and repeated, with any pan, zoom and sliding cut-outs. Voices and sound
/// effects start with their panels, music runs under everything, and the end card comes last.
public struct VideoExporter: Sendable {
    /// Output frame rate. Services expect a normal rate even when the drawings change far less often.
    public var framesPerSecond: Int32
    /// How much of its own volume the music keeps while a voice plays.
    public static let duckedShare = 0.3

    public init(framesPerSecond: Int32 = 30) {
        self.framesPerSecond = framesPerSecond
    }

    public func export(project: StoryProject, store: ProjectStore, to output: URL, progress: (@Sendable (Double) -> Void)? = nil) async throws {
        let timeline = project.timeline
        guard !timeline.isEmpty else { throw ExportError.noPanels }

        let fm = FileManager.default
        let work = fm.temporaryDirectory.appendingPathComponent("drawstory-export-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: work, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: work) }

        let silent = work.appendingPathComponent("video.mp4")
        try await writeFrames(project: project, store: store, timeline: timeline, to: silent, progress: progress)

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

        try fm.createDirectory(at: output.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? fm.removeItem(at: output)
        if voices.isEmpty && effects.isEmpty && music == nil {
            try fm.moveItem(at: silent, to: output)
        } else {
            try await mux(video: silent, voices: voices, effects: effects, music: music, total: total, to: output)
        }
        progress?(1)
    }

    // MARK: Video

    private func writeFrames(project: StoryProject, store: ProjectStore, timeline: [TimelineEntry], to url: URL, progress: (@Sendable (Double) -> Void)?) async throws {
        let width = project.width
        let height = project.height
        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        let settings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: 6_000_000,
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
            let card = try FramePainter.card(project.titleCard, width: width, height: height)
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
                    buffer = try FramePainter.frame(drawing: drawing, photo: photo, cutouts: placed, visible: panel.motion.visibleRect(at: done), caption: caption, width: width, height: height)
                }
                if let buffer {
                    try await append(buffer)
                }
            }
            progress?(min(0.9, (entry.start + entry.duration) / total * 0.9))
        }

        if project.endCard.enabled {
            let card = try FramePainter.card(project.endCard, width: width, height: height)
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

    private func mux(video: URL, voices: [AudioClip], effects: [AudioClip], music: AudioClip?, total: Double, to output: URL) async throws {
        let composition = AVMutableComposition()
        let videoAsset = AVURLAsset(url: video)
        let videoDuration = try await videoAsset.load(.duration)
        guard let sourceVideo = try await videoAsset.loadTracks(withMediaType: .video).first,
              let videoTrack = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) else {
            throw ExportError.exportFailed("no video track")
        }
        try videoTrack.insertTimeRange(CMTimeRange(start: .zero, duration: videoDuration), of: sourceVideo, at: .zero)

        var parameters: [AVMutableAudioMixInputParameters] = []

        /// Puts a clip on a track and returns the stretch of the video it covers.
        func insert(_ clip: AudioClip, into track: AVMutableCompositionTrack, at start: Double? = nil, limit: Double? = nil) async throws -> ClosedRange<Double>? {
            let asset = AVURLAsset(url: clip.url)
            guard let source = try await asset.loadTracks(withMediaType: .audio).first else { return nil }
            let length = min(try await asset.load(.duration).seconds, limit ?? clip.maxDuration)
            guard length > 0.01 else { return nil }
            let begin = start ?? clip.start
            try track.insertTimeRange(CMTimeRange(start: .zero, duration: VideoExporter.time(length)), of: source, at: VideoExporter.time(begin))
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

        guard let session = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetHighestQuality) else {
            throw ExportError.exportFailed("no export session")
        }
        session.shouldOptimizeForNetworkUse = true
        if !parameters.isEmpty {
            let mix = AVMutableAudioMix()
            mix.inputParameters = parameters
            session.audioMix = mix
        }
        do {
            try await session.export(to: output, as: .mp4)
        } catch {
            throw ExportError.exportFailed(error.localizedDescription)
        }
    }
}

/// Paints one video frame into a pixel buffer: the page, an optional photo, the drawing, cut-outs, an optional caption.
enum FramePainter {
    static let ink = CGColor(red: 0x1B / 255, green: 0x1F / 255, blue: 0x24 / 255, alpha: 1)
    static let white = CGColor(red: 1, green: 1, blue: 1, alpha: 1)

    /// A cut-out ready to paint: its picture, its center as fractions from the top left, and its size in canvas units.
    struct Placed {
        var image: CGImage
        var x: Double
        var y: Double
        var width: Double
        var height: Double
        var flipped: Bool
    }

    /// A white frame with the photo filling it, the drawing on top scaled to fit, the cut-outs over that, and the caption
    /// over the bottom. `visible` is the part of the picture that fills the screen (a unit rectangle from the top left);
    /// the caption is not moved by it. Missing pictures are skipped, so a panel nobody drew on comes out blank.
    static func frame(drawing: CGImage?, photo: CGImage?, cutouts: [Placed] = [], visible: CGRect = CGRect(x: 0, y: 0, width: 1, height: 1), caption: String, width: Int, height: Int) throws -> CVPixelBuffer {
        try paint(width: width, height: height) { context, full in
            context.saveGState()
            if visible.width > 0, visible.width < 1 || visible.minX != 0 || visible.minY != 0 {
                // Scale the picture up and shift it so the visible part covers the frame. Core Graphics counts y from the bottom.
                let scale = 1 / visible.width
                context.translateBy(x: -visible.minX * full.width * scale, y: -(1 - visible.maxY) * full.height * scale)
                context.scaleBy(x: scale, y: scale)
            }
            if let photo {
                // Fill the frame and crop what does not fit, so a photo never leaves empty bars.
                let scale = max(full.width / CGFloat(photo.width), full.height / CGFloat(photo.height))
                let size = CGSize(width: CGFloat(photo.width) * scale, height: CGFloat(photo.height) * scale)
                context.draw(photo, in: CGRect(x: (full.width - size.width) / 2, y: (full.height - size.height) / 2, width: size.width, height: size.height))
            }
            if let drawing {
                let scale = min(full.width / CGFloat(drawing.width), full.height / CGFloat(drawing.height))
                let size = CGSize(width: CGFloat(drawing.width) * scale, height: CGFloat(drawing.height) * scale)
                context.draw(drawing, in: CGRect(x: (full.width - size.width) / 2, y: (full.height - size.height) / 2, width: size.width, height: size.height))
            }
            for cutout in cutouts {
                let rect = CGRect(
                    x: cutout.x * full.width - cutout.width / 2,
                    y: (1 - cutout.y) * full.height - cutout.height / 2,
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
    static func card(_ card: TextCard, width: Int, height: Int) throws -> CVPixelBuffer {
        try paint(width: width, height: height) { context, full in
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

    private static func paint(width: Int, height: Int, _ body: (CGContext, CGRect) -> Void) throws -> CVPixelBuffer {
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

        let full = CGRect(x: 0, y: 0, width: width, height: height)
        context.setFillColor(white)
        context.fill(full)
        context.interpolationQuality = .high
        body(context, full)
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

    private static func attributed(_ text: String, size: CGFloat, bold: Bool, color: CGColor) -> NSAttributedString {
        let font = CTFontCreateUIFontForLanguage(bold ? .emphasizedSystem : .system, size, nil) ?? CTFontCreateWithName("Helvetica" as CFString, size, nil)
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

    private static func size(of text: NSAttributedString, width: CGFloat) -> CGSize {
        let setter = CTFramesetterCreateWithAttributedString(text)
        let fitted = CTFramesetterSuggestFrameSizeWithConstraints(setter, CFRange(location: 0, length: 0), nil, CGSize(width: width, height: .greatestFiniteMagnitude), nil)
        return CGSize(width: fitted.width.rounded(.up), height: fitted.height.rounded(.up))
    }

    private static func draw(_ text: NSAttributedString, in rect: CGRect, context: CGContext) {
        let setter = CTFramesetterCreateWithAttributedString(text)
        let frame = CTFramesetterCreateFrame(setter, CFRange(location: 0, length: 0), CGPath(rect: rect, transform: nil), nil)
        context.textMatrix = .identity
        CTFrameDraw(frame, context)
    }
}
