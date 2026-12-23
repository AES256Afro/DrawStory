import Foundation

public enum VoiceEffect: String, Codable, CaseIterable, Sendable {
    case normal, high, low

    /// Pitch shift in cents (100 per semitone).
    public var pitchCents: Float {
        switch self {
        case .normal: return 0
        case .high: return 700
        case .low: return -500
        }
    }

    public var label: String {
        switch self {
        case .normal: return "Normal"
        case .high: return "High"
        case .low: return "Low"
        }
    }
}

public struct StoryScene: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    public var title: String

    public init(id: UUID = UUID(), title: String) {
        self.id = id
        self.title = title
    }
}

/// How a frame's photo is used.
public enum PhotoUse: String, Codable, CaseIterable, Sendable {
    /// The photo is part of the picture and of the exported video.
    case picture
    /// The photo is only shown faintly while drawing and is left out of the video.
    case guide
}

/// One drawing inside a panel. A panel with several frames is a short animation.
public struct PanelFrame: Codable, Identifiable, Equatable, Sendable {
    public static let defaultHold = 2

    public var id: UUID
    /// How many animation steps the drawing stays on screen. One step is 1 / framesPerSecond of the project.
    public var hold: Int
    /// Set when the frame has a photo under its drawing.
    public var photo: PhotoUse?

    public init(id: UUID = UUID(), hold: Int = PanelFrame.defaultHold, photo: PhotoUse? = nil) {
        self.id = id
        self.hold = hold
        self.photo = photo
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        hold = try c.decodeIfPresent(Int.self, forKey: .hold) ?? PanelFrame.defaultHold
        photo = try c.decodeIfPresent(PhotoUse.self, forKey: .photo)
    }
}

/// A slow move across a still picture, so one drawing becomes a moving shot. The picture itself stays flat.
public enum PanelMotion: String, Codable, CaseIterable, Sendable {
    case none, zoomIn, zoomOut, slideLeft, slideRight

    public var label: String {
        switch self {
        case .none: return "None"
        case .zoomIn: return "Zoom in"
        case .zoomOut: return "Zoom out"
        case .slideLeft: return "Slide left"
        case .slideRight: return "Slide right"
        }
    }

    /// The part of the picture that fills the screen at `progress` (0 when the panel starts, 1 when it ends).
    /// A unit rectangle measured from the top left: (0, 0, 1, 1) is the whole picture.
    public func visibleRect(at progress: Double) -> CGRect {
        let p = min(max(progress, 0), 1)
        let whole = CGRect(x: 0, y: 0, width: 1, height: 1)
        let close = CGRect(x: 0.1, y: 0.1, width: 0.8, height: 0.8)
        func between(_ a: CGRect, _ b: CGRect) -> CGRect {
            CGRect(x: a.minX + (b.minX - a.minX) * p, y: a.minY + (b.minY - a.minY) * p, width: a.width + (b.width - a.width) * p, height: a.height + (b.height - a.height) * p)
        }
        switch self {
        case .none: return whole
        case .zoomIn: return between(whole, close)
        case .zoomOut: return between(close, whole)
        case .slideLeft: return between(CGRect(x: 0.15, y: 0.075, width: 0.85, height: 0.85), CGRect(x: 0, y: 0.075, width: 0.85, height: 0.85))
        case .slideRight: return between(CGRect(x: 0, y: 0.075, width: 0.85, height: 0.85), CGRect(x: 0.15, y: 0.075, width: 0.85, height: 0.85))
        }
    }
}

/// A recorded or imported sound: an effect on a panel, or the music under the whole video.
public struct SoundClip: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    public var name: String
    public var duration: Double
    /// 0 to 1.
    public var volume: Double
    /// Seconds after its panel starts. Not used for music.
    public var offset: Double

    public init(id: UUID = UUID(), name: String, duration: Double, volume: Double = 1, offset: Double = 0) {
        self.id = id
        self.name = name
        self.duration = duration
        self.volume = volume
        self.offset = offset
    }
}

/// A drawing placed on a panel like a paper cut-out. It can slide to a second position while the panel plays.
public struct Cutout: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    public var name: String
    /// Its center at the start of the panel, as fractions of the picture from the top left.
    public var x: Double
    public var y: Double
    /// Where its center is when the panel ends. nil when it stays where it is.
    public var endX: Double?
    public var endY: Double?
    /// Its picture's size in canvas units at scale 1.
    public var width: Double
    public var height: Double
    public var scale: Double
    public var flipped: Bool

    public init(id: UUID = UUID(), name: String, x: Double = 0.5, y: Double = 0.5, endX: Double? = nil, endY: Double? = nil, width: Double, height: Double, scale: Double = 1, flipped: Bool = false) {
        self.id = id
        self.name = name
        self.x = x
        self.y = y
        self.endX = endX
        self.endY = endY
        self.width = width
        self.height = height
        self.scale = scale
        self.flipped = flipped
    }

    public var moves: Bool {
        endX != nil && endY != nil
    }

    /// Its center at `progress` through the panel (0 at the start, 1 at the end).
    public func center(at progress: Double) -> (x: Double, y: Double) {
        guard let endX, let endY else { return (x, y) }
        let p = min(max(progress, 0), 1)
        return (x + (endX - x) * p, y + (endY - y) * p)
    }
}

public enum BubbleStyle: String, Codable, CaseIterable, Sendable {
    /// Only the words.
    case plain
    /// A bubble with a tail.
    case speech

    public var label: String {
        switch self {
        case .plain: return "Text"
        case .speech: return "Speech bubble"
        }
    }
}

/// Words placed on a panel's picture: on their own, or in a speech bubble.
public struct Bubble: Codable, Identifiable, Equatable, Sendable {
    public static let defaultWidth = 0.32
    public static let defaultSize = 0.055
    /// How far the tail's point starts from the center: a little to the left and below.
    public static let defaultTailOffset = (x: -0.06, y: 0.16)

    public var id: UUID
    public var text: String
    public var style: BubbleStyle
    /// Its center, as fractions of the picture from the top left.
    public var x: Double
    public var y: Double
    /// The widest the text block may be, as a fraction of the picture's width. Longer text wraps.
    public var width: Double
    /// The height of one line of text, as a fraction of the picture's height.
    public var size: Double
    /// The point a speech bubble's tail points at, as fractions of the picture from the top left.
    /// There is no tail while the point is inside the bubble's body.
    public var tailX: Double
    public var tailY: Double

    public init(id: UUID = UUID(), text: String = "", style: BubbleStyle = .speech, x: Double = 0.5, y: Double = 0.5, width: Double = Bubble.defaultWidth, size: Double = Bubble.defaultSize, tailX: Double? = nil, tailY: Double? = nil) {
        self.id = id
        self.text = text
        self.style = style
        self.x = x
        self.y = y
        self.width = width
        self.size = size
        self.tailX = tailX ?? x + Bubble.defaultTailOffset.x
        self.tailY = tailY ?? y + Bubble.defaultTailOffset.y
    }
}

public struct Panel: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    /// The scene this panel belongs to. nil only in files written by version 0.1; `normalize()` fills it in.
    public var sceneID: UUID?
    /// What happens or is said in the panel, in the author's words. Shown in Storyboard and Script, and as the caption.
    public var text: String
    /// Length of the recorded voice in seconds. nil when the panel has no voice.
    public var voiceDuration: Double?
    public var voiceEffect: VoiceEffect
    /// How long a panel with one frame shows when it has no voice.
    public var stillDuration: Double
    /// The panel's drawings in playing order. Never empty after `normalize()`.
    public var frames: [PanelFrame]
    public var motion: PanelMotion
    /// Sound effects that start with or during the panel.
    public var sounds: [SoundClip]
    /// Cut-outs laid over the picture, back to front.
    public var cutouts: [Cutout]
    /// Text and speech bubbles over the drawing and the cut-outs, back to front.
    public var bubbles: [Bubble]

    public init(id: UUID = UUID(), sceneID: UUID? = nil, text: String = "", voiceDuration: Double? = nil, voiceEffect: VoiceEffect = .normal, stillDuration: Double = Panel.defaultStillDuration, frames: [PanelFrame]? = nil) {
        self.motion = .none
        self.sounds = []
        self.cutouts = []
        self.bubbles = []
        self.id = id
        self.sceneID = sceneID
        self.text = text
        self.voiceDuration = voiceDuration
        self.voiceEffect = voiceEffect
        self.stillDuration = stillDuration
        // The first frame shares the panel's id, so a panel from before frames existed keeps its drawing file.
        self.frames = frames ?? [PanelFrame(id: id)]
    }

    // Written by hand so files from older versions, which lack the newer keys, still load.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        sceneID = try c.decodeIfPresent(UUID.self, forKey: .sceneID)
        text = try c.decodeIfPresent(String.self, forKey: .text) ?? ""
        voiceDuration = try c.decodeIfPresent(Double.self, forKey: .voiceDuration)
        voiceEffect = try c.decodeIfPresent(VoiceEffect.self, forKey: .voiceEffect) ?? .normal
        stillDuration = try c.decodeIfPresent(Double.self, forKey: .stillDuration) ?? Panel.defaultStillDuration
        let saved = try c.decodeIfPresent([PanelFrame].self, forKey: .frames) ?? []
        frames = saved.isEmpty ? [PanelFrame(id: id)] : saved
        motion = try c.decodeIfPresent(PanelMotion.self, forKey: .motion) ?? .none
        sounds = try c.decodeIfPresent([SoundClip].self, forKey: .sounds) ?? []
        cutouts = try c.decodeIfPresent([Cutout].self, forKey: .cutouts) ?? []
        bubbles = try c.decodeIfPresent([Bubble].self, forKey: .bubbles) ?? []
    }

    /// True when the picture changes between video frames even though the drawing does not: a pan or zoom, or a sliding cut-out.
    public var isAnimatedStill: Bool {
        motion != .none || cutouts.contains { $0.moves }
    }

    public static let defaultStillDuration: Double = 2.0
    public static let minimumDuration: Double = 0.5

    /// Seconds for the frames to play through once.
    public func passLength(fps: Int) -> Double {
        Double(frames.reduce(0) { $0 + max(1, $1.hold) }) / Double(max(1, fps))
    }

    /// A panel with a voice lasts as long as the recording. Without one, an animation plays through once
    /// and a single drawing shows for the still length.
    public func duration(fps: Int) -> Double {
        if let voiceDuration {
            return max(voiceDuration, Panel.minimumDuration)
        }
        if frames.count > 1 {
            return max(passLength(fps: fps), Panel.minimumDuration)
        }
        return max(stillDuration, Panel.minimumDuration)
    }

    /// Which frame shows `time` seconds into the panel. The frames repeat for as long as the panel lasts.
    public func frameIndex(at time: Double, fps: Int) -> Int {
        guard frames.count > 1 else { return 0 }
        let rate = Double(max(1, fps))
        let total = frames.reduce(0) { $0 + max(1, $1.hold) }
        // A hair is added before rounding down so a time that sits exactly on a step lands on that step.
        var step = Int((max(0, time) * rate + 0.0001).rounded(.down)) % total
        for (index, frame) in frames.enumerated() {
            step -= max(1, frame.hold)
            if step < 0 { return index }
        }
        return frames.count - 1
    }
}

/// A screen of text before the first panel or after the last.
public struct TextCard: Codable, Equatable, Sendable {
    public var enabled: Bool
    public var text: String
    public var secondLine: String
    public var seconds: Double

    public init(enabled: Bool = false, text: String = "", secondLine: String = "", seconds: Double = 3) {
        self.enabled = enabled
        self.text = text
        self.secondLine = secondLine
        self.seconds = seconds
    }
}

public struct StoryProject: Codable, Identifiable, Equatable, Sendable {
    public static let currentFormat = 5

    public var formatVersion: Int
    public var id: UUID
    public var title: String
    public var width: Int
    public var height: Int
    /// Animation steps per second for panels with several frames.
    public var framesPerSecond: Int
    /// Scenes in story order.
    public var scenes: [StoryScene]
    /// Every panel in story order: all of scene 1, then all of scene 2, and so on.
    public var panels: [Panel]
    public var titleCard: TextCard
    public var endCard: TextCard
    /// Draws each panel's text over the bottom of its picture in the video.
    public var showCaptions: Bool
    /// Music under the whole video. It repeats to fill the length and gets quieter while a voice plays.
    public var music: SoundClip?
    public var createdAt: Date
    public var updatedAt: Date

    public init(id: UUID = UUID(), title: String, width: Int = 1920, height: Int = 1080, framesPerSecond: Int = 12, scenes: [StoryScene]? = nil, panels: [Panel]? = nil, createdAt: Date = Date(), updatedAt: Date = Date()) {
        self.formatVersion = StoryProject.currentFormat
        self.id = id
        self.title = title
        self.width = width
        self.height = height
        self.framesPerSecond = framesPerSecond
        self.scenes = scenes ?? [StoryScene(title: "Scene 1")]
        self.panels = panels ?? [Panel()]
        self.titleCard = TextCard()
        self.endCard = TextCard(text: "The end")
        self.showCaptions = false
        self.music = nil
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        normalize()
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        formatVersion = try c.decodeIfPresent(Int.self, forKey: .formatVersion) ?? 1
        id = try c.decode(UUID.self, forKey: .id)
        title = try c.decode(String.self, forKey: .title)
        width = try c.decodeIfPresent(Int.self, forKey: .width) ?? 1920
        height = try c.decodeIfPresent(Int.self, forKey: .height) ?? 1080
        framesPerSecond = try c.decodeIfPresent(Int.self, forKey: .framesPerSecond) ?? 12
        scenes = try c.decodeIfPresent([StoryScene].self, forKey: .scenes) ?? []
        panels = try c.decodeIfPresent([Panel].self, forKey: .panels) ?? []
        titleCard = try c.decodeIfPresent(TextCard.self, forKey: .titleCard) ?? TextCard()
        endCard = try c.decodeIfPresent(TextCard.self, forKey: .endCard) ?? TextCard(text: "The end")
        showCaptions = try c.decodeIfPresent(Bool.self, forKey: .showCaptions) ?? false
        music = try c.decodeIfPresent(SoundClip.self, forKey: .music)
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
        updatedAt = try c.decodeIfPresent(Date.self, forKey: .updatedAt) ?? Date()
        normalize()
    }

    /// Makes the project hold what the rest of the code relies on: at least one scene, every panel in an existing
    /// scene with at least one frame, and panels grouped in scene order. A project from version 0.1 becomes one
    /// scene holding all its panels.
    public mutating func normalize() {
        if scenes.isEmpty {
            scenes = [StoryScene(title: "Scene 1")]
        }
        framesPerSecond = min(max(framesPerSecond, 1), 30)
        let known = Set(scenes.map(\.id))
        let fallback = scenes[0].id
        for index in panels.indices {
            if panels[index].frames.isEmpty {
                panels[index].frames = [PanelFrame(id: panels[index].id)]
            }
            for frame in panels[index].frames.indices where panels[index].frames[frame].hold < 1 {
                panels[index].frames[frame].hold = 1
            }
            if let scene = panels[index].sceneID, known.contains(scene) { continue }
            panels[index].sceneID = fallback
        }
        let order = Dictionary(uniqueKeysWithValues: scenes.enumerated().map { ($0.element.id, $0.offset) })
        panels = panels.enumerated()
            .sorted { a, b in
                let sa = order[a.element.sceneID ?? fallback] ?? 0
                let sb = order[b.element.sceneID ?? fallback] ?? 0
                return sa != sb ? sa < sb : a.offset < b.offset
            }
            .map(\.element)
        formatVersion = StoryProject.currentFormat
    }
}

public struct TimelineEntry: Equatable, Sendable {
    public var index: Int
    public var start: Double
    public var duration: Double
}

public extension StoryProject {
    func duration(of panel: Panel) -> Double {
        panel.duration(fps: framesPerSecond)
    }

    /// Seconds the title card takes before the first panel.
    var leadIn: Double {
        titleCard.enabled ? max(0.5, titleCard.seconds) : 0
    }

    /// Seconds the end card takes after the last panel.
    var leadOut: Double {
        endCard.enabled ? max(0.5, endCard.seconds) : 0
    }

    /// When each panel starts and how long it lasts. Starts come after the title card.
    var timeline: [TimelineEntry] {
        var start = leadIn
        var entries: [TimelineEntry] = []
        for (index, panel) in panels.enumerated() {
            let length = duration(of: panel)
            entries.append(TimelineEntry(index: index, start: start, duration: length))
            start += length
        }
        return entries
    }

    /// Length of the whole video: title card, panels, end card.
    var totalDuration: Double {
        guard !panels.isEmpty else { return 0 }
        return leadIn + panels.reduce(0) { $0 + duration(of: $1) } + leadOut
    }
}

public enum TimeText {
    /// 4.2 -> "0:04", 112 -> "1:52".
    public static func short(_ seconds: Double) -> String {
        let total = max(0, Int(seconds.rounded()))
        return "\(total / 60):" + String(format: "%02d", total % 60)
    }
}

// MARK: Scenes

public extension StoryProject {
    /// Positions in `panels` of the scene's panels, in order.
    func panelIndices(in scene: UUID) -> [Int] {
        panels.indices.filter { panels[$0].sceneID == scene }
    }

    func duration(ofScene scene: UUID) -> Double {
        panels.filter { $0.sceneID == scene }.reduce(0) { $0 + duration(of: $1) }
    }

    /// "2.3" for the third panel of the second scene.
    func label(forPanelAt index: Int) -> String {
        guard panels.indices.contains(index), let scene = panels[index].sceneID, let sceneNumber = scenes.firstIndex(where: { $0.id == scene }) else { return "" }
        let position = panelIndices(in: scene).firstIndex(of: index) ?? 0
        return "\(sceneNumber + 1).\(position + 1)"
    }

    /// Adds a scene at the end with one empty panel. Returns the position of that panel.
    @discardableResult
    mutating func addScene(title: String? = nil) -> Int {
        addScene(title: title, texts: [""])
    }

    /// Adds a scene at the end with one panel for each text. Returns the position of its first panel.
    @discardableResult
    mutating func addScene(title: String? = nil, texts: [String]) -> Int {
        let scene = StoryScene(title: title ?? "Scene \(scenes.count + 1)")
        scenes.append(scene)
        let first = panels.count
        for text in texts.isEmpty ? [""] : texts {
            panels.append(Panel(sceneID: scene.id, text: text))
        }
        return first
    }

    /// Adds an empty panel at the end of the scene. Returns its position.
    @discardableResult
    mutating func addPanel(inScene scene: UUID) -> Int {
        let panel = Panel(sceneID: scene)
        if let last = panelIndices(in: scene).last {
            panels.insert(panel, at: last + 1)
            return last + 1
        }
        // An empty scene: the panel goes before the first panel of any later scene.
        let sceneNumber = scenes.firstIndex(where: { $0.id == scene }) ?? scenes.count
        let later = Set(scenes.dropFirst(sceneNumber + 1).map(\.id))
        let position = panels.firstIndex(where: { later.contains($0.sceneID ?? scene) }) ?? panels.count
        panels.insert(panel, at: position)
        return position
    }

    /// Adds an empty panel right after the one at `index`, in the same scene. Returns its position.
    @discardableResult
    mutating func insertPanel(after index: Int) -> Int {
        let scene = panels.indices.contains(index) ? panels[index].sceneID : scenes.last?.id
        panels.insert(Panel(sceneID: scene), at: min(index + 1, panels.count))
        return min(index + 1, panels.count - 1)
    }

    /// Moves a panel one place earlier (-1) or later (+1) inside its scene. Returns its new position, or nil when it is already at that end.
    @discardableResult
    mutating func movePanel(at index: Int, by step: Int) -> Int? {
        guard panels.indices.contains(index), step == 1 || step == -1 else { return nil }
        let target = index + step
        guard panels.indices.contains(target), panels[target].sceneID == panels[index].sceneID else { return nil }
        panels.swapAt(index, target)
        return target
    }

    /// Removes a scene and its panels and returns the removed panels, so their files can be deleted.
    /// The last scene cannot be removed.
    @discardableResult
    mutating func removeScene(_ scene: UUID) -> [Panel] {
        guard scenes.count > 1, scenes.contains(where: { $0.id == scene }) else { return [] }
        let removed = panels.filter { $0.sceneID == scene }
        panels.removeAll { $0.sceneID == scene }
        scenes.removeAll { $0.id == scene }
        if panels.isEmpty, let first = scenes.first {
            panels = [Panel(sceneID: first.id)]
        }
        return removed
    }

    /// The same project holding only one scene's panels and no cards, for playing a single scene.
    func onlyScene(_ scene: UUID) -> StoryProject {
        var copy = self
        copy.scenes = scenes.filter { $0.id == scene }
        copy.panels = panels.filter { $0.sceneID == scene }
        copy.titleCard.enabled = false
        copy.endCard.enabled = false
        return copy
    }

    /// The same project holding only one panel and no cards, for playing a single panel's animation.
    func onlyPanel(_ panel: UUID) -> StoryProject {
        var copy = self
        copy.panels = panels.filter { $0.id == panel }
        copy.scenes = scenes.filter { scene in copy.panels.contains { $0.sceneID == scene.id } }
        copy.titleCard.enabled = false
        copy.endCard.enabled = false
        return copy
    }
}

/// Turns a pasted or imported script into one text per panel.
public enum ScriptText {
    /// One block per paragraph. Paragraphs are separated by blank lines; a text without blank lines gives one block per line.
    public static func blocks(from text: String) -> [String] {
        let unified = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        var paragraphs: [[String]] = [[]]
        for line in unified.components(separatedBy: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty {
                if !(paragraphs.last ?? []).isEmpty { paragraphs.append([]) }
            } else {
                paragraphs[paragraphs.count - 1].append(trimmed)
            }
        }
        let filled = paragraphs.filter { !$0.isEmpty }
        if filled.count == 1 {
            return filled[0]
        }
        return filled.map { $0.joined(separator: " ") }
    }
}

/// A starting point for a new project. It only sets the shape, the panel count and the timing; all of it can be changed later.
public enum ProjectTemplate: String, CaseIterable, Sendable {
    case blank, fourPanels, tallShort, stopMotion

    public var name: String {
        switch self {
        case .blank: return "Blank"
        case .fourPanels: return "Four-panel gag"
        case .tallShort: return "15-second short"
        case .stopMotion: return "Stop motion"
        }
    }

    public var detail: String {
        switch self {
        case .blank: return "One empty panel, wide"
        case .fourPanels: return "Four panels, each as long as its voice"
        case .tallShort: return "Tall 9:16, five panels of 3 seconds"
        case .stopMotion: return "Photos as frames, 8 steps a second"
        }
    }

    public func make(title: String) -> StoryProject {
        switch self {
        case .blank:
            return StoryProject(title: title)
        case .fourPanels:
            return StoryProject(title: title, panels: (0..<4).map { _ in Panel() })
        case .tallShort:
            return StoryProject(title: title, width: 1080, height: 1920, panels: (0..<5).map { _ in Panel(stillDuration: 3) })
        case .stopMotion:
            return StoryProject(title: title, framesPerSecond: 8)
        }
    }
}
