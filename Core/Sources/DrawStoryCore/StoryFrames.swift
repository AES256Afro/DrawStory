import CoreGraphics
import CoreVideo
import Foundation

/// Paints the video's picture for any of its frames. The exporter asks for every frame in order; the playhead in
/// "Play and mix" asks for the one under the finger. Both get the same picture, because both ask here.
///
/// A still picture is painted once and handed out again until something in it changes, so frames asked for in
/// order cost little. One at a time: not for two threads at once.
final class StoryFrames {
    let project: StoryProject
    let store: ProjectStore
    let layout: FramePainter.Layout
    /// Video frames a second.
    let rate: Double
    let timeline: [TimelineEntry]
    /// How many frames the video has.
    let frameCount: Int64
    /// The frame after the title card's last one, 0 without a card.
    private let titleEnd: Int64
    /// The frame after each panel's last one, in the timeline's order.
    private let ends: [Int64]

    /// What is known about the panels' takes, by position in `project.panels`. The exporter hands these in, having
    /// read each take once for the sound. Without them a panel's take is read when the panel is first painted.
    private var voiceLevels: [Int: VoiceLevels]
    private var speech: [Int: ClosedRange<Double>]
    private var asked: Set<Int> = []
    private let known: Bool

    private var titleCard: CVPixelBuffer?
    private var endCard: CVPixelBuffer?

    // The panel that was painted last, and what of it stays the same from frame to frame.
    private var position = -1
    private var background: (scene: UUID?, image: CGImage?)?
    private var behind: CGImage?
    private var line = ""
    private var words: [TimedWord]?
    private var cutoutImages: [CGImage?] = []
    private var actionImages: [[CGImage]] = []
    private var shutImages: [CGImage?] = []
    private var openImages: [CGImage?] = []
    private var mouth: [Bool] = []
    private var first: Int64 = 0
    /// The last picture of the panel before, when this one dissolves out of it or slides in after it.
    private var from: CGImage?
    /// True when this panel and the one before both have a black page, so the strip between them in a slide is black.
    private var darkGap = false
    // One frame's pictures are kept at a time: a long stop-motion panel would not fit in memory otherwise.
    private var shown = -1
    private var drawing: CGImage?
    private var photo: CGImage?
    private var buffer: CVPixelBuffer?
    private var paintedBubbles: [Bubble] = []
    private var paintedOpen = false
    private var paintedCaption = ""

    init(project: StoryProject, store: ProjectStore, layout: FramePainter.Layout, framesPerSecond: Double, voiceLevels: [Int: VoiceLevels]? = nil, speech: [Int: ClosedRange<Double>]? = nil) {
        self.project = project
        self.store = store
        self.layout = layout
        self.rate = framesPerSecond
        self.timeline = project.timeline
        self.voiceLevels = voiceLevels ?? [:]
        self.speech = speech ?? [:]
        self.known = voiceLevels != nil || speech != nil
        titleEnd = project.titleCard.enabled ? Int64((project.leadIn * framesPerSecond).rounded()) : 0
        ends = timeline.map { Int64((($0.start + $0.duration) * framesPerSecond).rounded()) }
        let panelsEnd = ends.last ?? titleEnd
        frameCount = project.endCard.enabled ? max(panelsEnd, Int64((max(project.totalDuration, 0.001) * framesPerSecond).rounded())) : panelsEnd
    }

    /// When a panel's mouths open, for a panel with a talking cut-out whose second picture is on disk.
    static func voiceLevels(of panel: Panel, project: UUID, store: ProjectStore) -> VoiceLevels? {
        let fm = FileManager.default
        let source = store.voiceURL(project: project, panel: panel.id)
        guard panel.voiceDuration != nil, fm.fileExists(atPath: source.path),
              panel.cutouts.contains(where: { $0.talks && fm.fileExists(atPath: store.cutoutOpenURL(project: project, cutout: $0.id).path) }) else { return nil }
        return VoiceLevels(of: source)
    }

    /// The stretch of a panel in which its take sounds, for captions that show one word at a time. A take that
    /// cannot be read or holds no sound gives nil, which leaves the words the whole panel.
    static func speech(of panel: Panel, project: UUID, store: ProjectStore) -> ClosedRange<Double>? {
        let source = store.voiceURL(project: project, panel: panel.id)
        guard panel.voiceDuration != nil, FileManager.default.fileExists(atPath: source.path),
              let parts = try? VoiceSplitter.speechSegments(in: source), let first = parts.first, let last = parts.last else { return nil }
        return first.lowerBound...last.upperBound
    }

    /// The picture of video frame `frame`, counted from 0. A number past the end gives the last frame.
    func buffer(frame asked: Int64) throws -> CVPixelBuffer {
        let frame = min(max(asked, 0), max(frameCount - 1, 0))
        if frame < titleEnd {
            if titleCard == nil {
                titleCard = try FramePainter.card(project.titleCard, headline: project.headline, layout: layout)
            }
            if let titleCard { return titleCard }
        }
        guard let at = ends.firstIndex(where: { frame < $0 }) else {
            if project.endCard.enabled || timeline.isEmpty {
                if endCard == nil {
                    endCard = try FramePainter.card(project.endCard, headline: project.headline, layout: layout)
                }
                if let endCard { return endCard }
            }
            throw ExportError.cannotCreateFrame
        }
        if at != position {
            try enter(at)
        }
        let entry = timeline[at]
        let panel = project.panels[entry.index]
        let time = Double(frame) / rate - entry.start
        let index = panel.frameIndex(at: time, fps: project.framesPerSecond)
        if index != shown {
            (drawing, photo) = FramePainter.pictures(of: panel.frames[index], project: project.id, store: store)
            shown = index
            buffer = nil
        }
        // A panel's first video frame can lie a part of a frame before the panel's start, and a bubble that
        // starts at 0 belongs on it. The hair keeps a video frame that sits exactly on a bubble's start or
        // end on the right side of it when the subtraction above comes out a little under.
        let bubbles = panel.bubbles.filter { $0.isVisible(at: max(0, time) + 0.0001) }.map { $0.popped(at: max(0, time) + 0.0001) }
        let place = Int(frame - first)
        let open = mouth.indices.contains(place) && mouth[place]
        let caption = words.map { CaptionWords.word(in: $0, at: max(0, time))?.uppercased() ?? "" } ?? line
        if bubbles != paintedBubbles || open != paintedOpen || caption != paintedCaption {
            buffer = nil
        }
        // A still picture is painted once and reused until a bubble comes or goes, a mouth opens or closes or
        // the caption's word changes. A pan, zoom, sliding cut-out, fade, dissolve or slide in needs a new
        // painting for every video frame.
        if let buffer, !panel.isAnimatedStill {
            return buffer
        }
        let done = entry.duration > 0 ? min(max(time / entry.duration, 0), 1) : 0
        let placed = FramePainter.placed(panel.cutouts, images: cutoutImages, open: open ? openImages : [], frames: actionImages, shut: shutImages, at: done, time: max(0, time), fps: project.framesPerSecond)
        let made = try FramePainter.frame(
            background: behind, drawing: drawing, photo: photo, cutouts: placed, bubbles: bubbles,
            visible: panel.visibleRect(at: done), ofPicture: panel.motion.usesClosePart, blackPage: panel.blackPage,
            shade: panel.shade(at: time, duration: entry.duration, step: 1 / rate),
            from: from, fromShare: from == nil ? 0 : panel.dissolveShare(at: time, duration: entry.duration),
            slide: panel.slideIn, slideShare: from == nil ? 0 : panel.slideShare(at: time, duration: entry.duration), darkGap: darkGap,
            caption: caption, oneWord: words != nil, headline: project.headline, layout: layout
        )
        buffer = made
        paintedBubbles = bubbles
        paintedOpen = open
        paintedCaption = caption
        return made
    }

    /// Reads what the panel at `at` in the timeline keeps the same for all its frames.
    private func enter(_ at: Int) throws {
        let entry = timeline[at]
        let panel = project.panels[entry.index]
        // One scene's background is kept at a time, like a frame's pictures. Panels come in scene order, so each
        // background is read once when the frames are asked for in order. A panel that goes without the
        // background does not read it: the next panel of its scene still does.
        if !panel.withoutBackground, background == nil || background?.scene != panel.sceneID {
            background = (panel.sceneID, FramePainter.background(of: panel, in: project, store: store))
        }
        behind = panel.withoutBackground ? nil : background?.image
        if !known, !asked.contains(entry.index) {
            asked.insert(entry.index)
            voiceLevels[entry.index] = StoryFrames.voiceLevels(of: panel, project: project.id, store: store)
            if project.showCaptions, project.wordCaptions {
                speech[entry.index] = StoryFrames.speech(of: panel, project: project.id, store: store)
            }
        }
        line = project.showCaptions ? panel.text.trimmingCharacters(in: .whitespacesAndNewlines) : ""
        words = project.showCaptions && project.wordCaptions ? CaptionWords.timed(line, duration: entry.duration, speech: speech[entry.index]) : nil
        cutoutImages = FramePainter.cutoutImages(of: panel, project: project.id, store: store)
        openImages = FramePainter.openImages(of: panel, project: project.id, store: store)
        actionImages = FramePainter.actionImages(of: panel, project: project.id, store: store)
        shutImages = FramePainter.shutImages(of: panel, project: project.id, store: store)
        first = at == 0 ? titleEnd : ends[at - 1]
        mouth = voiceLevels[entry.index]?.mouthOpen(frames: Int(max(0, ends[at] - first)), framesPerSecond: rate, from: Double(first) / rate - entry.start) ?? []
        from = at > 0 && !panel.fadeIn && (panel.dissolveIn || panel.slideIn != .none) ? try lastPicture(of: at - 1) : nil
        darkGap = at > 0 && panel.blackPage && project.panels[timeline[at - 1].index].blackPage
        shown = -1
        drawing = nil
        photo = nil
        buffer = nil
        paintedBubbles = []
        paintedOpen = false
        paintedCaption = ""
        position = at
    }

    /// The panel at `at` in the timeline as its last video frame shows it, without a caption or a headline: what
    /// the next panel dissolves out of or slides in after. A panel that fades out ends black, so the next one then
    /// comes out of black.
    private func lastPicture(of at: Int) throws -> CGImage? {
        let entry = timeline[at]
        let panel = project.panels[entry.index]
        let time = max(0, entry.duration - 1 / rate)
        let behind = panel.withoutBackground ? nil : FramePainter.background(of: panel, in: project, store: store)
        let pictures = FramePainter.pictures(of: panel.frames[panel.frameIndex(at: time, fps: project.framesPerSecond)], project: project.id, store: store)
        let placed = FramePainter.placed(panel.cutouts, images: FramePainter.cutoutImages(of: panel, project: project.id, store: store), open: [],
                                         frames: FramePainter.actionImages(of: panel, project: project.id, store: store), at: 1, time: time, fps: project.framesPerSecond)
        let made = try FramePainter.frame(
            background: behind, drawing: pictures.drawing, photo: pictures.photo, cutouts: placed,
            bubbles: panel.bubbles.filter { $0.isVisible(at: time + 0.0001) },
            visible: panel.visibleRect(at: 1), ofPicture: panel.motion.usesClosePart, blackPage: panel.blackPage,
            shade: panel.shade(at: time, duration: entry.duration, step: 1 / rate),
            caption: "", headline: "", layout: layout
        )
        return FramePainter.picture(from: made)
    }
}

/// The video's picture at any moment, without making the video: what the playhead in "Play and mix" shows. It is
/// the picture the exported video has at that moment, painted smaller.
public final class StoryMoments: @unchecked Sendable {
    /// The length of the video in seconds.
    public let duration: Double
    private let frames: StoryFrames
    private let lock = NSLock()

    /// `longSide` is the most pixels along the picture's longer side; nil paints at the video's full size.
    public init(project: StoryProject, store: ProjectStore, shape: VideoShape = .asDrawn, longSide: Int? = 960) {
        let exporter = VideoExporter(shape: shape)
        let pixels = VideoExporter.fitted(shape.size(width: project.width, height: project.height), longSide: longSide)
        frames = StoryFrames(project: project, store: store, layout: exporter.layout(for: project, pixels: pixels), framesPerSecond: Double(exporter.framesPerSecond))
        duration = project.totalDuration
    }

    /// The picture `time` seconds into the video. nil for a project without panels or when the picture cannot be painted.
    public func image(at time: Double) -> CGImage? {
        lock.lock()
        defer { lock.unlock() }
        guard frames.frameCount > 0, let buffer = try? frames.buffer(frame: Int64((max(time, 0) * frames.rate).rounded(.down))) else { return nil }
        return FramePainter.picture(from: buffer)
    }
}
