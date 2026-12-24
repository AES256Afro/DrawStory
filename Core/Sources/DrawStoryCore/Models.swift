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

/// The place a voice seems to be spoken in: its echo is added to the take when it is played and in the video.
public enum VoiceRoom: String, Codable, CaseIterable, Sendable {
    case none, hallway, factory, mall, tiledRoom

    public var label: String {
        switch self {
        case .none: return "No room"
        case .hallway: return "Hallway"
        case .factory: return "Empty factory"
        case .mall: return "Old mall"
        case .tiledRoom: return "Tiled room"
        }
    }

    /// Seconds the room goes on sounding after the take's last word.
    public var tail: Double {
        switch self {
        case .none: return 0
        case .hallway: return 1.2
        case .factory: return 2.6
        case .mall: return 3.0
        case .tiledRoom: return 0.8
        }
    }

    /// A room this version does not know reads as none: the take is then played dry, not lost with its project.
    public init(from decoder: Decoder) throws {
        self = VoiceRoom(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .none
    }
}

/// What a voice seems to come through: a phone, an old radio, a megaphone. It changes the sound of the voice
/// itself, where a room (`VoiceRoom`) adds what comes back from the walls. Both can be on at once.
public enum VoiceSound: String, Codable, CaseIterable, Sendable {
    case none, phone, radio, megaphone, robot, wall, echo

    public var label: String {
        switch self {
        case .none: return "Plain"
        case .phone: return "Phone"
        case .radio: return "Old radio"
        case .megaphone: return "Megaphone"
        case .robot: return "Robot"
        case .wall: return "Behind a wall"
        case .echo: return "Echo"
        }
    }

    /// Seconds the sound goes on after the take's last word. Only the echo adds any.
    public var tail: Double {
        self == .echo ? 1.4 : 0
    }

    /// A sound this version does not know reads as none: the take is then played plain, not lost with its project.
    public init(from decoder: Decoder) throws {
        self = VoiceSound(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .none
    }
}

public struct StoryScene: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    public var title: String
    /// Shows the scene's background (`ProjectStore.backgroundImageURL`) under every panel of the scene, so a place
    /// is drawn once. Without that picture on disk the panels are painted as if this were off.
    public var hasBackground: Bool

    public init(id: UUID = UUID(), title: String, hasBackground: Bool = false) {
        self.id = id
        self.title = title
        self.hasBackground = hasBackground
    }

    // Written by hand so scenes saved before backgrounds existed still load.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        title = try c.decode(String.self, forKey: .title)
        hasBackground = try c.decodeIfPresent(Bool.self, forKey: .hasBackground) ?? false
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
    // The two pans keep the names project files have held since 0.4.0. On screen they are "Pan left" and
    // "Pan right" since 0.15.1, because a slide is now the move from one panel to the next (`PanelSlide`).
    case none, zoomIn, zoomOut, slideLeft, slideRight
    /// The panel shows one part of its picture for its whole length: a close-up taken from a wider drawing.
    case closeUp

    public var label: String {
        switch self {
        case .none: return "None"
        case .zoomIn: return "Zoom in"
        case .zoomOut: return "Zoom out"
        case .slideLeft: return "Pan left"
        case .slideRight: return "Pan right"
        case .closeUp: return "Close-up"
        }
    }

    // Written by hand so a move this version does not know reads as none. The synthesized reading throws,
    // and one unknown word in one panel would then make the whole project unreadable.
    public init(from decoder: Decoder) throws {
        self = PanelMotion(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .none
    }

    /// True for the moves that go to, come from or stay on the panel's close part, which the person places.
    public var usesClosePart: Bool {
        self == .zoomIn || self == .zoomOut || self == .closeUp
    }

    /// The close part a zoom has when nobody placed it: the middle of the picture, eight tenths as wide.
    public static let usualClose = CGRect(x: 0.1, y: 0.1, width: 0.8, height: 0.8)

    /// The part of the picture that fills the screen at `progress` (0 when the panel starts, 1 when it ends).
    /// A unit rectangle measured from the top left: (0, 0, 1, 1) is the whole picture.
    /// `close` is the part a zoom goes to or comes from and a close-up stays on.
    public func visibleRect(at progress: Double, close: CGRect = PanelMotion.usualClose) -> CGRect {
        let p = min(max(progress, 0), 1)
        let whole = CGRect(x: 0, y: 0, width: 1, height: 1)
        func between(_ a: CGRect, _ b: CGRect) -> CGRect {
            CGRect(x: a.minX + (b.minX - a.minX) * p, y: a.minY + (b.minY - a.minY) * p, width: a.width + (b.width - a.width) * p, height: a.height + (b.height - a.height) * p)
        }
        switch self {
        case .none: return whole
        case .zoomIn: return between(whole, close)
        case .zoomOut: return between(close, whole)
        case .slideLeft: return between(CGRect(x: 0.15, y: 0.075, width: 0.85, height: 0.85), CGRect(x: 0, y: 0.075, width: 0.85, height: 0.85))
        case .slideRight: return between(CGRect(x: 0, y: 0.075, width: 0.85, height: 0.85), CGRect(x: 0.15, y: 0.075, width: 0.85, height: 0.85))
        case .closeUp: return close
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
/// A small move a cut-out keeps making for as long as its panel shows.
/// The side a panel's picture slides in from where there would be a cut, while the panel before slides out the
/// other side: the move from one panel of a comic page to the next.
public enum PanelSlide: String, Codable, CaseIterable, Sendable {
    case none, fromRight, fromBelow, fromLeft, fromAbove

    public var label: String {
        switch self {
        case .none: return "None"
        case .fromRight: return "The right"
        case .fromBelow: return "Below"
        case .fromLeft: return "The left"
        case .fromAbove: return "Above"
        }
    }

    /// Where the panel starts from, as steps to the right and down of its own place: 1 and 0 for the right.
    public var start: (right: Double, down: Double) {
        switch self {
        case .none: return (0, 0)
        case .fromRight: return (1, 0)
        case .fromBelow: return (0, 1)
        case .fromLeft: return (-1, 0)
        case .fromAbove: return (0, -1)
        }
    }

    // A side this version does not know reads as none, so one unknown word cannot make a project unreadable.
    public init(from decoder: Decoder) throws {
        self = PanelSlide(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .none
    }
}

public enum CutoutWiggle: String, Codable, CaseIterable, Sendable {
    case none, bob, sway, shake

    public var label: String {
        switch self {
        case .none: return "Still"
        case .bob: return "Bob"
        case .sway: return "Sway"
        case .shake: return "Shake"
        }
    }

    // A move this version does not know reads as none, so one unknown word cannot make a project unreadable.
    public init(from decoder: Decoder) throws {
        self = CutoutWiggle(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .none
    }
}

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
    /// Shows its second picture (`ProjectStore.cutoutOpenURL`) while the panel's voice is loud: an open mouth, or
    /// the whole character drawn a second time. Without that picture on disk it is painted as any other cut-out.
    public var talks: Bool
    /// The second picture's own size in canvas units at scale 1, for one that was drawn apart from the first and
    /// has another shape. With either one nil it is painted at `width` x `height`.
    public var openWidth: Double?
    public var openHeight: Double?
    /// The pictures that follow the first when the cut-out is an action (`ProjectStore.cutoutFrameURL`, numbered
    /// from 1), all the first one's size. 0 for a cut-out with one picture.
    public var extraFrames: Int
    /// How many steps of the project's rate each picture of an action shows.
    public var frameHold: Int
    /// How often an action plays: 0 for over and over, else that many times, after which it stays on its last picture.
    public var plays: Int
    public var wiggle: CutoutWiggle
    /// Shows its eyes-shut picture (`ProjectStore.cutoutShutURL`) for a moment every few seconds.
    public var blinks: Bool
    /// The library's cast member it was placed from, which says whose line a panel's voice is and where a
    /// bubble's tail and a close shot go. nil for any other cut-out.
    public var member: UUID?

    public init(id: UUID = UUID(), name: String, x: Double = 0.5, y: Double = 0.5, endX: Double? = nil, endY: Double? = nil, width: Double, height: Double, scale: Double = 1, flipped: Bool = false, talks: Bool = false, openWidth: Double? = nil, openHeight: Double? = nil, extraFrames: Int = 0, frameHold: Int = 2, plays: Int = 0, wiggle: CutoutWiggle = .none, blinks: Bool = false, member: UUID? = nil) {
        self.extraFrames = max(0, extraFrames)
        self.frameHold = min(max(frameHold, 1), Cutout.longestHold)
        self.plays = min(max(plays, 0), Cutout.mostPlays)
        self.wiggle = wiggle
        self.blinks = blinks
        self.member = member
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
        self.talks = talks
        self.openWidth = openWidth
        self.openHeight = openHeight
    }

    // Written by hand so cut-outs saved before they could talk still load.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        x = try c.decode(Double.self, forKey: .x)
        y = try c.decode(Double.self, forKey: .y)
        endX = try c.decodeIfPresent(Double.self, forKey: .endX)
        endY = try c.decodeIfPresent(Double.self, forKey: .endY)
        width = try c.decode(Double.self, forKey: .width)
        height = try c.decode(Double.self, forKey: .height)
        scale = try c.decode(Double.self, forKey: .scale)
        flipped = try c.decode(Bool.self, forKey: .flipped)
        talks = try c.decodeIfPresent(Bool.self, forKey: .talks) ?? false
        openWidth = try c.decodeIfPresent(Double.self, forKey: .openWidth)
        openHeight = try c.decodeIfPresent(Double.self, forKey: .openHeight)
        extraFrames = max(0, try c.decodeIfPresent(Int.self, forKey: .extraFrames) ?? 0)
        frameHold = min(max(try c.decodeIfPresent(Int.self, forKey: .frameHold) ?? 2, 1), Cutout.longestHold)
        plays = min(max(try c.decodeIfPresent(Int.self, forKey: .plays) ?? 0, 0), Cutout.mostPlays)
        wiggle = try c.decodeIfPresent(CutoutWiggle.self, forKey: .wiggle) ?? .none
        blinks = try c.decodeIfPresent(Bool.self, forKey: .blinks) ?? false
        member = try c.decodeIfPresent(UUID.self, forKey: .member)
    }

    public var moves: Bool {
        endX != nil && endY != nil
    }

    /// The most pictures an action has, the longest one of them shows, and the most times it can be set to play.
    public static let mostFrames = 24
    public static let longestHold = 12
    public static let mostPlays = 9

    /// True when its picture or its place changes while the panel shows, apart from a slide from start to end.
    public var isLively: Bool {
        extraFrames > 0 || wiggle != .none || blinks
    }

    /// Which of an action's pictures shows `time` seconds into the panel: 0 is the first.
    public func actionFrame(at time: Double, fps: Int) -> Int {
        guard extraFrames > 0 else { return 0 }
        let count = extraFrames + 1
        // A hair is added before rounding down so a time that sits exactly on a step lands on that step.
        let step = Int((max(0, time) * Double(max(1, fps)) + 0.0001).rounded(.down)) / max(1, frameHold)
        if plays > 0, step >= count * plays { return count - 1 }
        return step % count
    }

    /// Seconds for an action to play through once.
    public func passLength(fps: Int) -> Double {
        Double((extraFrames + 1) * max(1, frameHold)) / Double(max(1, fps))
    }

    /// How far its wiggle has moved it `time` seconds into the panel: right and down in canvas units, and a turn
    /// about the middle of its lower edge in radians, clockwise as the picture is seen. All three are 0 at the
    /// panel's start, so a still shows it where it was placed.
    public func wiggleOffset(at time: Double) -> (dx: Double, dy: Double, turn: Double) {
        let t = max(0, time)
        switch wiggle {
        case .none:
            return (0, 0, 0)
        case .bob:
            return (0, -sin(2 * Double.pi * t / 1.2) * 0.035 * height * scale, 0)
        case .sway:
            return (0, 0, sin(2 * Double.pi * t / 1.8) * 5 * Double.pi / 180)
        case .shake:
            // A new place twelve times a second, the same on every run.
            let step = Int((t * 12 + 0.0001).rounded(.down))
            guard step > 0 else { return (0, 0, 0) }
            func part(_ salt: UInt64) -> Double {
                var value = UInt64(step) &* 0x9E3779B97F4A7C15 &+ salt
                value ^= value >> 31
                value = value &* 0xBF58476D1CE4E5B9
                value ^= value >> 29
                return Double(value % 2001) / 1000 - 1
            }
            let reach = 0.02 * max(width, height) * scale
            return (part(1) * reach, part(2) * reach, 0)
        }
    }

    /// Seconds from one blink to the next and how long the eyes stay shut.
    public static let blinkEvery = 3.2
    public static let blinkLength = 0.16

    /// True while its eyes are shut `time` seconds into the panel. Never at the panel's start, and each cut-out
    /// at its own moments, so two characters do not blink together.
    public func isBlinking(at time: Double) -> Bool {
        guard blinks else { return false }
        let shift = Double(id.uuid.0 ^ id.uuid.9) / 255 * (Cutout.blinkEvery - 0.6)
        let phase = (max(0, time) + shift).truncatingRemainder(dividingBy: Cutout.blinkEvery)
        return phase >= Cutout.blinkEvery - Cutout.blinkLength
    }

    /// The part of the picture it covers at the panel's start, as a unit rectangle from the top left.
    public func box(canvasWidth: Double, canvasHeight: Double) -> CGRect {
        guard canvasWidth > 0, canvasHeight > 0 else { return .zero }
        let wide = width * scale / canvasWidth, tall = height * scale / canvasHeight
        return CGRect(x: x - wide / 2, y: y - tall / 2, width: wide, height: tall)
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
    /// A cloud, with small circles leading to whoever thinks it.
    case thought
    /// A burst with points all round, a heavy outline and a tail.
    case shout
    /// A speech bubble with a dashed outline.
    case whisper
    /// A rectangle without a tail, for the storyteller's words.
    case box

    public var label: String {
        switch self {
        case .plain: return "Text"
        case .speech: return "Speech bubble"
        case .thought: return "Thought bubble"
        case .shout: return "Shout"
        case .whisper: return "Whisper"
        case .box: return "Box"
        }
    }

    // A file from a newer version can name a kind this version does not know. It is read as a speech bubble: one
    // unknown word must not keep the whole project from loading.
    public init(from decoder: Decoder) throws {
        let name = try decoder.singleValueContainer().decode(String.self)
        self = BubbleStyle(rawValue: name) ?? .speech
    }
}

/// The typeface of a bubble's words. Every face ships with iPadOS and macOS.
public enum BubbleFont: String, Codable, CaseIterable, Sendable {
    /// The system's own face, which bubbles used before they had a choice.
    case standard
    case chalkboard, markerFelt, noteworthy, bradleyHand, chalkduster
    case baskerville, palatino, georgia, timesNewRoman, hoeflerText, cochin, didot, iowanOldStyle, charter
    case americanTypewriter, courier, futura, gillSans, avenirNext, arialRounded, copperplate

    /// The headings a list of faces is shown under.
    public enum Group: String, CaseIterable, Sendable {
        case standard, comic, book, other

        public var label: String {
            switch self {
            case .standard: return "Standard"
            case .comic: return "Comic lettering"
            case .book: return "Book faces"
            case .other: return "Other"
            }
        }
    }

    public var label: String {
        switch self {
        case .standard: return "Standard"
        case .chalkboard: return "Chalkboard"
        case .markerFelt: return "Marker Felt"
        case .noteworthy: return "Noteworthy"
        case .bradleyHand: return "Bradley Hand"
        case .chalkduster: return "Chalkduster"
        case .baskerville: return "Baskerville"
        case .palatino: return "Palatino"
        case .georgia: return "Georgia"
        case .timesNewRoman: return "Times New Roman"
        case .hoeflerText: return "Hoefler Text"
        case .cochin: return "Cochin"
        case .didot: return "Didot"
        case .iowanOldStyle: return "Iowan Old Style"
        case .charter: return "Charter"
        case .americanTypewriter: return "American Typewriter"
        case .courier: return "Courier New"
        case .futura: return "Futura"
        case .gillSans: return "Gill Sans"
        case .avenirNext: return "Avenir Next"
        case .arialRounded: return "Arial Rounded"
        case .copperplate: return "Copperplate"
        }
    }

    public var group: Group {
        switch self {
        case .standard: return .standard
        case .chalkboard, .markerFelt, .noteworthy, .bradleyHand, .chalkduster: return .comic
        case .baskerville, .palatino, .georgia, .timesNewRoman, .hoeflerText, .cochin, .didot, .iowanOldStyle, .charter: return .book
        case .americanTypewriter, .courier, .futura, .gillSans, .avenirNext, .arialRounded, .copperplate: return .other
        }
    }

    /// The PostScript name CoreText is asked for. nil for the standard face, which has no name to ask by.
    public var fontName: String? {
        switch self {
        case .standard: return nil
        case .chalkboard: return "ChalkboardSE-Bold"
        case .markerFelt: return "MarkerFelt-Wide"
        case .noteworthy: return "Noteworthy-Bold"
        case .bradleyHand: return "BradleyHandITCTT-Bold"
        case .chalkduster: return "Chalkduster"
        case .baskerville: return "Baskerville-SemiBold"
        case .palatino: return "Palatino-Roman"
        case .georgia: return "Georgia"
        case .timesNewRoman: return "TimesNewRomanPSMT"
        case .hoeflerText: return "HoeflerText-Regular"
        case .cochin: return "Cochin"
        case .didot: return "Didot"
        case .iowanOldStyle: return "IowanOldStyle-Roman"
        case .charter: return "Charter-Roman"
        case .americanTypewriter: return "AmericanTypewriter"
        case .courier: return "CourierNewPSMT"
        case .futura: return "Futura-Medium"
        case .gillSans: return "GillSans"
        case .avenirNext: return "AvenirNext-DemiBold"
        case .arialRounded: return "ArialRoundedMTBold"
        case .copperplate: return "Copperplate"
        }
    }

    // A face this version does not know, from a file a newer version wrote, is read as the standard one.
    public init(from decoder: Decoder) throws {
        let name = try decoder.singleValueContainer().decode(String.self)
        self = BubbleFont(rawValue: name) ?? .standard
    }
}

/// The colors of a bubble's body, its outline and its letters.
public enum BubbleColor: String, Codable, CaseIterable, Sendable {
    /// A white body with a dark outline and dark letters, which every bubble had before it had a choice.
    case paper
    /// The yellow of a comic's narration box, with a dark outline and dark letters.
    case yellow
    /// A dark body with a white outline and white letters.
    case night
    /// No body: the drawing shows through inside the dark outline. The letters are dark.
    case clear

    public var label: String {
        switch self {
        case .paper: return "White"
        case .yellow: return "Yellow"
        case .night: return "Dark"
        case .clear: return "No fill"
        }
    }

    // Colors this version does not know, from a file a newer version wrote, are read as paper.
    public init(from decoder: Decoder) throws {
        let name = try decoder.singleValueContainer().decode(String.self)
        self = BubbleColor(rawValue: name) ?? .paper
    }
}

/// Words placed on a panel's picture: on their own, or in a bubble or box.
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
    /// The point a bubble's tail points at, or a thought's small circles lead to, as fractions of the picture from
    /// the top left. There is no tail while the point is inside the bubble's body. Plain text and a box have none.
    public var tailX: Double
    public var tailY: Double
    /// Seconds after its panel starts at which it comes into view.
    public var start: Double
    /// How many seconds it stays in view. nil when it stays until the panel ends.
    public var duration: Double?
    public var font: BubbleFont
    /// Paints the words in capitals, the way comics are lettered. `text` stays as it was typed.
    public var capitals: Bool
    /// Mirrors the body's outline left to right: a cloud's bumps, a burst's points, a whisper's dashes. The words
    /// are not mirrored, and the tail still runs to `tailX`, `tailY` as they are stored.
    public var flipped: Bool
    /// How wide and how high the body is, in multiples of the snug fit around the words. More than 1 gives the
    /// words room, the same on both sides. Under 1 is painted as 1, so letters never cross the outline, and over 4
    /// as 4. Plain text has no body and ignores both.
    public var bodyWidth: Double
    public var bodyHeight: Double
    /// How far the bubble is turned about the center of its body, in degrees. Over 0 turns it clockwise as the
    /// picture is seen, so the right end of a line of words sits lower than the left end. The body and the words
    /// turn together, and the tail still runs to `tailX`, `tailY` as they are stored.
    public var tilt: Double
    /// The colors of the body, the outline and the letters. Plain text has no body: its letters are white with a
    /// dark edge for `night`, for a dark picture, and dark with a white edge for every other.
    public var color: BubbleColor
    /// Jumps out when it comes into view: small, then a little too big, then its own size, over three steps of
    /// `Bubble.popStep` seconds. For a POW or a BANG.
    public var pops: Bool

    public init(id: UUID = UUID(), text: String = "", style: BubbleStyle = .speech, x: Double = 0.5, y: Double = 0.5, width: Double = Bubble.defaultWidth, size: Double = Bubble.defaultSize, tailX: Double? = nil, tailY: Double? = nil, start: Double = 0, duration: Double? = nil, font: BubbleFont = .standard, capitals: Bool = false, flipped: Bool = false, bodyWidth: Double = 1, bodyHeight: Double = 1, tilt: Double = 0, color: BubbleColor = .paper) {
        self.id = id
        self.text = text
        self.style = style
        self.x = x
        self.y = y
        self.width = width
        self.size = size
        self.tailX = tailX ?? x + Bubble.defaultTailOffset.x
        self.tailY = tailY ?? y + Bubble.defaultTailOffset.y
        self.start = start
        self.duration = duration
        self.font = font
        self.capitals = capitals
        self.flipped = flipped
        self.bodyWidth = bodyWidth
        self.bodyHeight = bodyHeight
        self.tilt = tilt
        self.color = color
        self.pops = false
    }

    /// Seconds each of a pop's three sizes shows, and the sizes.
    public static let popStep = 1.0 / 12
    public static let popSizes: [Double] = [0.55, 1.25, 1]

    /// The bubble as it is painted `seconds` into its panel: itself, or while it pops a smaller or bigger copy
    /// about the same center. The tail still runs to the same point.
    public func popped(at seconds: Double) -> Bubble {
        guard pops else { return self }
        let step = Int(((seconds - start) / Bubble.popStep + 0.0001).rounded(.down))
        guard step >= 0, step < Bubble.popSizes.count, Bubble.popSizes[step] != 1 else { return self }
        var copy = self
        copy.size = size * Bubble.popSizes[step]
        copy.width = width * Bubble.popSizes[step]
        return copy
    }

    // Written by hand so bubbles saved before they had a start, a length, a typeface, a body size, a tilt and a color still load.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        text = try c.decode(String.self, forKey: .text)
        style = try c.decode(BubbleStyle.self, forKey: .style)
        x = try c.decode(Double.self, forKey: .x)
        y = try c.decode(Double.self, forKey: .y)
        width = try c.decode(Double.self, forKey: .width)
        size = try c.decode(Double.self, forKey: .size)
        tailX = try c.decode(Double.self, forKey: .tailX)
        tailY = try c.decode(Double.self, forKey: .tailY)
        start = try c.decodeIfPresent(Double.self, forKey: .start) ?? 0
        duration = try c.decodeIfPresent(Double.self, forKey: .duration)
        font = try c.decodeIfPresent(BubbleFont.self, forKey: .font) ?? .standard
        capitals = try c.decodeIfPresent(Bool.self, forKey: .capitals) ?? false
        flipped = try c.decodeIfPresent(Bool.self, forKey: .flipped) ?? false
        bodyWidth = try c.decodeIfPresent(Double.self, forKey: .bodyWidth) ?? 1
        bodyHeight = try c.decodeIfPresent(Double.self, forKey: .bodyHeight) ?? 1
        tilt = try c.decodeIfPresent(Double.self, forKey: .tilt) ?? 0
        color = try c.decodeIfPresent(BubbleColor.self, forKey: .color) ?? .paper
        pops = try c.decodeIfPresent(Bool.self, forKey: .pops) ?? false
    }

    /// True while it is in view `seconds` into its panel: from `start` until `start + duration`, the end itself
    /// not included, or until the panel ends when `duration` is nil. A duration of 0 or less never shows.
    public func isVisible(at seconds: Double) -> Bool {
        guard seconds >= start else { return false }
        guard let duration else { return true }
        return duration > 0 && seconds < start + duration
    }
}

public struct Panel: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    /// The scene this panel belongs to. nil only in files written by version 0.1; `normalize()` fills it in.
    public var sceneID: UUID?
    /// What happens or is said in the panel, in the author's words. Shown in Storyboard and Script, and as the caption.
    public var text: String
    /// The stretch of the panel in which its pan or zoom happens, as shares of the panel's length. Before
    /// `moveStart` the picture holds where the move begins, after `moveEnd` where it ends: 0 and 1 make the move
    /// take the whole panel, as every move did before it could be timed.
    public var moveStart: Double
    public var moveEnd: Double
    /// A line that says what to draw here, set by the kind of project it was started as. Shown while the panel
    /// is empty and never in the video.
    public var hint: String
    /// Whose line the panel's text and voice are: a cast member of the library. A cut-out placed from that
    /// member is the one whose mouth moves. nil when nobody in the cast speaks it.
    public var speaker: UUID?
    /// How the line is said, which picks the kind of bubble it is put in.
    public var lineForm: LineForm
    /// Length of the recorded voice in seconds. nil when the panel has no voice.
    public var voiceDuration: Double?
    public var voiceEffect: VoiceEffect
    /// The room the voice sounds in. The take itself is kept as recorded.
    public var voiceRoom: VoiceRoom
    /// How strong the room is next to the voice: 1 is the room as it was built, 0 none of it, up to
    /// `Panel.roomAmounts`' upper end for a voice that is nearly lost in it.
    public var voiceRoomAmount: Double
    /// How long the room rings, as a factor on its own ring time, inside `Panel.roomTails`.
    public var voiceRoomTail: Double
    /// Whether what comes back is duller (toward -1) or brighter (toward 1) than the room as it was built.
    public var voiceRoomTone: Double
    /// What the voice seems to come through. The take itself is kept as recorded.
    public var voiceSound: VoiceSound
    /// How far away the voice sounds, from 0 (close, as recorded) to 1: quieter, with fewer of its high pitches,
    /// and with more of the room when it is in one.
    public var voiceDistance: Double
    /// Bass and treble, each from -1 to 1 with 0 as recorded. A whole step either way is `VoiceTone.shelf` dB.
    public var voiceBass: Double
    public var voiceTreble: Double
    /// True when steady background noise is taken out of the voice (`NoiseCleaner`) when it is played and in the
    /// video. The take itself is kept as recorded, so this can be turned off again.
    public var voiceClean: Bool
    /// How loud the voice plays next to how it was recorded: 1 is as recorded, 2 twice the level. Kept inside
    /// `Panel.volumes`. The take itself is kept as recorded.
    public var voiceVolume: Double
    /// The panel's picture comes up out of the last picture of the panel before it, over its first
    /// `Panel.fadeLength` seconds: a dissolve where there would be a cut. The first panel has nothing to come out of.
    public var dissolveIn: Bool
    /// The panel's picture slides in from this side over its first `Panel.fadeLength` seconds while the last
    /// picture of the panel before slides out the other side, with a strip of page between the two. The first
    /// panel has nothing to slide in after.
    public var slideIn: PanelSlide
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
    /// The position in `frames` where the loop begins. The frames before it play once, as a lead-in; the frames
    /// from it to the last repeat. `frameIndex(at:fps:)` reads a value under 0 as 0 and one past the last frame as
    /// the last frame.
    public var loopStart: Int
    /// True when the panel is painted without its scene's background, in the video and in a still: a close-up that
    /// fills the picture itself and would only be painted over the scene's wide view.
    public var withoutBackground: Bool
    /// The middle of the panel's close part, as shares of the picture: where a zoom goes to or comes from and
    /// what a close-up shows. 0.5 and 0.5 with a width of 0.8 is the zoom every panel had before it could be placed.
    public var zoomX: Double
    public var zoomY: Double
    /// How much of the picture's width the close part shows, from 0.2 (very close) to 0.9.
    public var zoomWidth: Double
    /// True when the panel's page is black, not white: a screen of white words, or a night shot drawn in light
    /// inks. The scene's background, the drawing and everything else are painted over it as on a white page.
    public var blackPage: Bool
    /// The panel's picture comes up out of black over its first `Panel.fadeLength` seconds, as an intro does.
    public var fadeIn: Bool
    /// The panel's picture goes to black over its last `Panel.fadeLength` seconds.
    public var fadeOut: Bool

    public init(id: UUID = UUID(), sceneID: UUID? = nil, text: String = "", voiceDuration: Double? = nil, voiceEffect: VoiceEffect = .normal, stillDuration: Double = Panel.defaultStillDuration, frames: [PanelFrame]? = nil, withoutBackground: Bool = false) {
        self.motion = .none
        self.sounds = []
        self.cutouts = []
        self.bubbles = []
        self.loopStart = 0
        self.withoutBackground = withoutBackground
        self.zoomX = 0.5
        self.zoomY = 0.5
        self.zoomWidth = 0.8
        self.blackPage = false
        self.fadeIn = false
        self.fadeOut = false
        self.moveStart = 0
        self.moveEnd = 1
        self.hint = ""
        self.speaker = nil
        self.lineForm = .said
        self.voiceRoom = .none
        self.voiceRoomAmount = 1
        self.voiceRoomTail = 1
        self.voiceRoomTone = 0
        self.voiceSound = .none
        self.voiceDistance = 0
        self.voiceBass = 0
        self.voiceTreble = 0
        self.voiceClean = false
        self.voiceVolume = 1
        self.dissolveIn = false
        self.slideIn = .none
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
        loopStart = try c.decodeIfPresent(Int.self, forKey: .loopStart) ?? 0
        withoutBackground = try c.decodeIfPresent(Bool.self, forKey: .withoutBackground) ?? false
        zoomX = try c.decodeIfPresent(Double.self, forKey: .zoomX) ?? 0.5
        zoomY = try c.decodeIfPresent(Double.self, forKey: .zoomY) ?? 0.5
        zoomWidth = try c.decodeIfPresent(Double.self, forKey: .zoomWidth) ?? 0.8
        blackPage = try c.decodeIfPresent(Bool.self, forKey: .blackPage) ?? false
        fadeIn = try c.decodeIfPresent(Bool.self, forKey: .fadeIn) ?? false
        fadeOut = try c.decodeIfPresent(Bool.self, forKey: .fadeOut) ?? false
        voiceRoom = try c.decodeIfPresent(VoiceRoom.self, forKey: .voiceRoom) ?? .none
        let mix = RoomMix(amount: try c.decodeIfPresent(Double.self, forKey: .voiceRoomAmount) ?? 1,
                          tail: try c.decodeIfPresent(Double.self, forKey: .voiceRoomTail) ?? 1,
                          tone: try c.decodeIfPresent(Double.self, forKey: .voiceRoomTone) ?? 0)
        voiceRoomAmount = mix.amount
        voiceRoomTail = mix.tail
        voiceRoomTone = mix.tone
        voiceSound = try c.decodeIfPresent(VoiceSound.self, forKey: .voiceSound) ?? .none
        let tone = VoiceTone(bass: try c.decodeIfPresent(Double.self, forKey: .voiceBass) ?? 0,
                             treble: try c.decodeIfPresent(Double.self, forKey: .voiceTreble) ?? 0,
                             distance: try c.decodeIfPresent(Double.self, forKey: .voiceDistance) ?? 0)
        voiceBass = tone.bass
        voiceTreble = tone.treble
        voiceDistance = tone.distance
        voiceClean = try c.decodeIfPresent(Bool.self, forKey: .voiceClean) ?? false
        let volume = try c.decodeIfPresent(Double.self, forKey: .voiceVolume) ?? 1
        voiceVolume = volume.isFinite ? min(max(volume, Panel.volumes.lowerBound), Panel.volumes.upperBound) : 1
        dissolveIn = try c.decodeIfPresent(Bool.self, forKey: .dissolveIn) ?? false
        slideIn = try c.decodeIfPresent(PanelSlide.self, forKey: .slideIn) ?? .none
        speaker = try c.decodeIfPresent(UUID.self, forKey: .speaker)
        hint = try c.decodeIfPresent(String.self, forKey: .hint) ?? ""
        moveStart = try c.decodeIfPresent(Double.self, forKey: .moveStart) ?? 0
        moveEnd = try c.decodeIfPresent(Double.self, forKey: .moveEnd) ?? 1
        lineForm = try c.decodeIfPresent(LineForm.self, forKey: .lineForm) ?? .said
    }

    /// Whether a cut-out's mouth moves with this panel's voice: one that talks, and when the panel has a speaker
    /// and the cut-out is a cast member, only the speaker's.
    public func mouthMoves(for cutout: Cutout) -> Bool {
        guard cutout.talks else { return false }
        guard let speaker, let member = cutout.member else { return true }
        return member == speaker
    }

    /// The quietest and the loudest a voice can be set, as a factor on its recorded level: 12 dB down to 12 dB up.
    public static let volumes: ClosedRange<Double> = 0.25...4

    /// True when the voice is not played as it was recorded: the exporter and the players then render it first.
    public var voiceIsProcessed: Bool {
        voiceEffect != .normal || voiceSound != .none || voiceRoom != .none || voiceClean || abs(voiceVolume - 1) > 0.005 || !voiceTone.isPlain
    }

    /// Bass, treble and distance together, kept inside their limits.
    public var voiceTone: VoiceTone {
        get { VoiceTone(bass: voiceBass, treble: voiceTreble, distance: voiceDistance) }
        set {
            voiceBass = newValue.bass
            voiceTreble = newValue.treble
            voiceDistance = newValue.distance
        }
    }

    /// The limits of the three room settings.
    public static let roomAmounts: ClosedRange<Double> = 0...1.5
    public static let roomTails: ClosedRange<Double> = 0.5...2
    public static let roomTones: ClosedRange<Double> = -1...1

    /// The panel's three room settings together, kept inside their limits.
    public var roomMix: RoomMix {
        get { RoomMix(amount: voiceRoomAmount, tail: voiceRoomTail, tone: voiceRoomTone) }
        set {
            voiceRoomAmount = newValue.amount
            voiceRoomTail = newValue.tail
            voiceRoomTone = newValue.tone
        }
    }

    /// Seconds the voice goes on sounding after its last word: the room's ring, longer when the ring is set
    /// longer, and the echo's repeats.
    public var voiceTail: Double {
        (voiceRoom == .none ? 0 : voiceRoom.tail * max(1, roomMix.tail)) + voiceSound.tail
    }

    /// True when the picture changes between video frames even though the drawing does not: a pan or zoom, a
    /// sliding cut-out, a fade, a dissolve or a slide in.
    public var isAnimatedStill: Bool {
        // A close-up shows one part for its whole length, so its picture does not change either.
        (motion != .none && motion != .closeUp) || fadeIn || fadeOut || dissolveIn || slideIn != .none || cutouts.contains { $0.moves || $0.isLively }
    }

    /// How far the panel still is from its place `time` seconds in, when it slides in: 1 at the cut, where the
    /// panel before fills the screen, and 0 once this one does. The move starts and stops gently, as a page
    /// pushed across a table does. A panel that fades in from black or dissolves does that and does not slide.
    public func slideShare(at time: Double, duration: Double) -> Double {
        guard slideIn != .none, !fadeIn, !dissolveIn, duration > 0 else { return 0 }
        let length = min(Panel.fadeLength, duration / 2)
        let left = min(max(1 - max(time, 0) / length, 0), 1)
        return left * left * (3 - 2 * left)
    }

    /// The strip of page between two panels in a slide, as a share of the picture's side along the move.
    public static let slideGap: Double = 0.04

    /// How much of the panel before still shows over this one `time` seconds in: 1 at the cut, 0 once the
    /// dissolve is over. A panel that also fades in from black does that and does not dissolve.
    public func dissolveShare(at time: Double, duration: Double) -> Double {
        guard dissolveIn, !fadeIn, duration > 0 else { return 0 }
        let length = min(Panel.fadeLength, duration / 2)
        return min(max(1 - max(time, 0) / length, 0), 1)
    }

    /// How long a fade takes, in seconds. A panel too short for it fades over half its own length, so a fade in
    /// and a fade out on one panel never overlap.
    public static let fadeLength: Double = 0.6

    /// How black the picture is `time` seconds into the panel when the panel lasts `duration`: 0 is the picture
    /// as drawn, 1 is all black. `step` is the time between two video frames. The panel's last frame is painted
    /// one step before the panel ends, so a fade out is finished by then: without that it would stop at 94
    /// percent in a video of 30 frames a second, and at 67 percent in a GIF of 5.
    public func shade(at time: Double, duration: Double, step: Double = 0) -> Double {
        guard duration > 0, fadeIn || fadeOut else { return 0 }
        let length = min(Panel.fadeLength, duration / 2)
        var shade = 0.0
        if fadeIn, time < length { shade = 1 - time / length }
        let black = max(duration - max(step, 0), length)
        if fadeOut, time > black - length { shade = max(shade, (time - (black - length)) / length) }
        return min(max(shade, 0), 1)
    }

    /// The closest and the widest a close part can be, as a share of the picture's width.
    public static let closeWidths: ClosedRange<Double> = 0.2...0.9

    /// The panel's close part as a unit rectangle from the top left. It has the picture's own shape and is kept
    /// inside the picture: a spot near an edge gives the part that touches that edge.
    public var closeRect: CGRect {
        let width = min(max(zoomWidth, Panel.closeWidths.lowerBound), Panel.closeWidths.upperBound)
        let x = min(max(zoomX - width / 2, 0), 1 - width)
        let y = min(max(zoomY - width / 2, 0), 1 - width)
        return CGRect(x: x, y: y, width: width, height: width)
    }

    /// The least of a panel a move may take.
    public static let shortestMove = 0.1

    /// How far the pan or zoom has come at `progress` through the panel: 0 until `moveStart`, 1 from `moveEnd`.
    public func moveProgress(at progress: Double) -> Double {
        let from = min(max(moveStart.isFinite ? moveStart : 0, 0), 1 - Panel.shortestMove)
        let to = min(max(moveEnd.isFinite ? moveEnd : 1, from + Panel.shortestMove), 1)
        return min(max((progress - from) / (to - from), 0), 1)
    }

    /// The part of the picture that fills the screen at `progress` through the panel.
    public func visibleRect(at progress: Double) -> CGRect {
        motion.visibleRect(at: moveProgress(at: progress), close: closeRect)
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

    /// Which frame shows `time` seconds into the panel. The frames before `loopStart` play once, then the frames
    /// from `loopStart` to the last repeat for as long as the panel lasts. With `loopStart` on the last frame the
    /// panel plays through once and holds that frame.
    public func frameIndex(at time: Double, fps: Int) -> Int {
        guard frames.count > 1 else { return 0 }
        let rate = Double(max(1, fps))
        let holds = frames.map { max(1, $0.hold) }
        let first = min(max(loopStart, 0), frames.count - 1)
        let leadIn = holds[..<first].reduce(0, +)
        let loop = holds[first...].reduce(0, +)
        // A hair is added before rounding down so a time that sits exactly on a step lands on that step.
        var step = Int((max(0, time) * rate + 0.0001).rounded(.down))
        if step >= leadIn {
            step = leadIn + (step - leadIn) % loop
        }
        for (index, hold) in holds.enumerated() {
            step -= hold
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
    /// White words on a black page, where a card is otherwise dark words on white.
    public var blackPage: Bool

    public init(enabled: Bool = false, text: String = "", secondLine: String = "", seconds: Double = 3, blackPage: Bool = false) {
        self.enabled = enabled
        self.text = text
        self.secondLine = secondLine
        self.seconds = seconds
        self.blackPage = blackPage
    }

    // Written by hand so a card saved before it could be black still loads.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? false
        text = try c.decodeIfPresent(String.self, forKey: .text) ?? ""
        secondLine = try c.decodeIfPresent(String.self, forKey: .secondLine) ?? ""
        seconds = try c.decodeIfPresent(Double.self, forKey: .seconds) ?? 3
        blackPage = try c.decodeIfPresent(Bool.self, forKey: .blackPage) ?? false
    }
}

public struct StoryProject: Codable, Identifiable, Equatable, Sendable {
    // 6 since 0.8.0. Older versions fail on a bubble kind they do not know and drop the keys added since (typeface,
    // loop, talking cut-outs, scene backgrounds, the video's shape, the headline) when they save. Sync and restore
    // leave a file with a higher number alone, so the number has to go up whenever an older version would lose
    // something.
    // 11 since 0.13.0: a frame's drawing file can hold paint, and panels, cut-outs and bubbles have keys an older
    // version would drop (actions, wiggles, cast, speakers, pops, the voice's tone).
    // 12 since 0.15.0: a panel can slide in, which an older version would drop.
    public static let currentFormat = 12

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
    /// Draws each panel's text in the video: over the bottom of its picture, or in the band below the picture when
    /// the video's shape has bands.
    public var showCaptions: Bool
    /// Shows a caption one word at a time, in capitals, in place of the panel's whole text (`CaptionWords`). It
    /// only matters while `showCaptions` is on.
    public var wordCaptions: Bool
    /// A line for the band above the picture, drawn in capitals on every frame of a video whose shape has bands
    /// (`VideoShape.hasBands`). Other shapes do not show it. Empty for none.
    public var headline: String
    /// The colors picked for this project beyond the standard inks, newest first, at most `InkColor.most`.
    public var palette: [InkColor]
    /// Music under the whole video. It repeats to fill the length and gets quieter while a voice plays.
    public var music: SoundClip?
    /// How much of its own volume the music keeps while a voice plays, from 0 (silent under a voice) to 1 (it
    /// does not drop at all).
    public var musicUnderVoice: Double
    /// The shape the person chose for the MP4. It is only kept here: `VideoExporter` takes its shape from the
    /// caller. Saved under `shape` as the case's name.
    public var shape: VideoShape
    public var createdAt: Date
    public var updatedAt: Date

    /// Whether the chosen shape is the 9:16 cut (`VideoShape.tall`). Setting it false changes the shape only when
    /// it was that cut.
    public var tallCut: Bool {
        get { shape == .tall }
        set {
            if newValue {
                shape = .tall
            } else if shape == .tall {
                shape = .asDrawn
            }
        }
    }

    /// Whether the chosen shape is the square cut (`VideoShape.square`). It is set the way `tallCut` is.
    public var squareCut: Bool {
        get { shape == .square }
        set {
            if newValue {
                shape = .square
            } else if shape == .square {
                shape = .asDrawn
            }
        }
    }

    // Files written before `shape` was stored kept the choice as two booleans. They are only read.
    private enum EarlierKeys: String, CodingKey {
        case tallCut, squareCut
    }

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
        self.wordCaptions = false
        self.headline = ""
        self.palette = []
        self.music = nil
        self.musicUnderVoice = VideoExporter.duckedShare
        self.shape = .asDrawn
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
        wordCaptions = try c.decodeIfPresent(Bool.self, forKey: .wordCaptions) ?? false
        headline = try c.decodeIfPresent(String.self, forKey: .headline) ?? ""
        palette = Array((try c.decodeIfPresent([InkColor].self, forKey: .palette) ?? []).prefix(InkColor.most))
        music = try c.decodeIfPresent(SoundClip.self, forKey: .music)
        let under = try c.decodeIfPresent(Double.self, forKey: .musicUnderVoice) ?? VideoExporter.duckedShare
        musicUnderVoice = under.isFinite ? min(max(under, 0), 1) : VideoExporter.duckedShare
        if let saved = try c.decodeIfPresent(VideoShape.self, forKey: .shape) {
            shape = saved
        } else {
            // A file that asked for both cuts was read as square.
            let earlier = try decoder.container(keyedBy: EarlierKeys.self)
            let square = try earlier.decodeIfPresent(Bool.self, forKey: .squareCut) ?? false
            let tall = try earlier.decodeIfPresent(Bool.self, forKey: .tallCut) ?? false
            shape = square ? .square : (tall ? .tall : .asDrawn)
        }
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

    /// Adds a scene at the end that starts with a layout's panels, so one story can hold shots, frames and
    /// pages of words. Returns the position of its first panel.
    @discardableResult
    mutating func addScene(title: String? = nil, layout: ProjectTemplate) -> Int {
        let scene = StoryScene(title: title ?? "Scene \(scenes.count + 1)")
        scenes.append(scene)
        let first = panels.count
        panels.append(contentsOf: layout.panels(sceneID: scene.id))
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
    // The empty project leads. The others are named for what they lay out, not for a kind of story: a name such
    // as "A conversation" read as a limit on what the project could be.
    case blank, talk, fourPanels, loop, tallShort, words, stopMotion

    public var name: String {
        switch self {
        case .blank: return "Empty project"
        case .talk: return "Four shots"
        case .fourPanels: return "Four panels"
        case .loop: return "Frames"
        case .tallShort: return "Tall page"
        case .words: return "Dark pages"
        case .stopMotion: return "Camera frames"
        }
    }

    public var detail: String {
        switch self {
        case .blank: return "One page. Anything goes."
        case .talk: return "Wide, close, close, wide"
        case .fourPanels: return "One beat on each, a slide between"
        case .loop: return "One panel that moves"
        case .tallShort: return "9:16 for a phone, five panels"
        case .words: return "White words on black"
        case .stopMotion: return "A photo per frame"
        }
    }

    /// What each panel a layout starts with asks for, in order. They say what the picture is, not what the
    /// story should do with it.
    public var hints: [String] {
        switch self {
        case .blank:
            return []
        case .talk:
            return ["Wide: the whole place.", "Close: one part of it, or one face.", "Close: another part, or the other face.", "Wide again."]
        case .fourPanels:
            return ["First beat.", "Second beat.", "Third beat.", "Last beat."]
        case .loop:
            return ["Draw, then Add frame in Draw and change it a little. Three frames already move."]
        case .tallShort:
            return ["Five panels of 3 seconds. This is the first picture."]
        case .words:
            return ["Add the words under Text and bubbles.", "The next words.", "The last words."]
        case .stopMotion:
            return ["Take the first photo in Draw, move the thing a little, take the next."]
        }
    }

    /// The layouts that can also start a scene inside a project. The tall page is left out, since a page's shape
    /// belongs to the whole project, and the empty project, since an empty scene is the plain "Add scene".
    public static let sceneLayouts: [ProjectTemplate] = [.talk, .fourPanels, .loop, .words, .stopMotion]

    /// The panels a layout starts with, each with its hint: for a new project, or with `sceneID` for a new scene.
    public func panels(sceneID: UUID? = nil) -> [Panel] {
        let count: Int
        switch self {
        case .blank, .loop, .stopMotion: count = 1
        case .talk, .fourPanels: count = 4
        case .tallShort: count = 5
        case .words: count = 3
        }
        let said = hints
        return (0..<count).map { index in
            var panel = Panel(sceneID: sceneID, stillDuration: self == .tallShort || self == .words ? 3 : Panel.defaultStillDuration)
            panel.blackPage = self == .words
            panel.hint = said.indices.contains(index) ? said[index] : ""
            // A page of panels is read by moving from one to the next. The first has nothing to slide in after.
            if self == .fourPanels, index > 0 { panel.slideIn = .fromRight }
            return panel
        }
    }

    public func make(title: String) -> StoryProject {
        switch self {
        case .tallShort:
            return StoryProject(title: title, width: 1080, height: 1920, panels: panels())
        case .stopMotion:
            return StoryProject(title: title, framesPerSecond: 8, panels: panels())
        case .blank, .talk, .fourPanels, .loop, .words:
            return StoryProject(title: title, panels: panels())
        }
    }
}
