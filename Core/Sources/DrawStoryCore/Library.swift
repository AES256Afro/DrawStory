import Foundation

/// A drawing kept for reuse across projects.
public struct StampInfo: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    public var name: String
    /// Size of its picture in canvas units (the canvas is 1920 wide).
    public var width: Double
    public var height: Double

    public init(id: UUID = UUID(), name: String, width: Double, height: Double) {
        self.id = id
        self.name = name
        self.width = width
        self.height = height
    }
}

/// A sound kept for reuse across projects.
public struct LibrarySound: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    public var name: String
    public var duration: Double

    public init(id: UUID = UUID(), name: String, duration: Double) {
        self.id = id
        self.name = name
        self.duration = duration
    }
}

/// A few frames kept under a name: a wave, a blink, a jump. Laid over a panel it plays there as a cut-out
/// does, and its frames can be added to a panel to draw on.
public struct ActionInfo: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    public var name: String
    /// Size of its pictures in canvas units. All of them are cut to the same part of the page.
    public var width: Double
    public var height: Double
    /// How many pictures it has, at least 2.
    public var frames: Int
    /// How many steps of a project's rate each picture shows.
    public var hold: Int

    public init(id: UUID = UUID(), name: String, width: Double, height: Double, frames: Int, hold: Int = 2) {
        self.id = id
        self.name = name
        self.width = width
        self.height = height
        self.frames = frames
        self.hold = hold
    }
}

/// A character kept once and used in every story: its picture, a second one with the mouth open, a third with
/// the eyes shut, and the voice and bubble that go with it.
public struct CastMember: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    public var name: String
    /// Size of its pictures in canvas units. All three are cut to the same part of the page.
    public var width: Double
    public var height: Double
    public var hasOpen: Bool
    public var hasShut: Bool
    public var voiceEffect: VoiceEffect
    public var voiceSound: VoiceSound
    public var bubbleColor: BubbleColor
    public var bubbleFont: BubbleFont
    /// When the name, voice or bubble was last changed. nil while they are as the character was made. The sync
    /// goes by it when two devices hold different settings for one character.
    public var changedAt: Date?

    public init(id: UUID = UUID(), name: String, width: Double, height: Double, hasOpen: Bool = false, hasShut: Bool = false, voiceEffect: VoiceEffect = .normal, voiceSound: VoiceSound = .none, bubbleColor: BubbleColor = .paper, bubbleFont: BubbleFont = .standard, changedAt: Date? = nil) {
        self.id = id
        self.name = name
        self.width = width
        self.height = height
        self.hasOpen = hasOpen
        self.hasShut = hasShut
        self.voiceEffect = voiceEffect
        self.voiceSound = voiceSound
        self.bubbleColor = bubbleColor
        self.bubbleFont = bubbleFont
        self.changedAt = changedAt
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        width = try c.decode(Double.self, forKey: .width)
        height = try c.decode(Double.self, forKey: .height)
        hasOpen = try c.decodeIfPresent(Bool.self, forKey: .hasOpen) ?? false
        hasShut = try c.decodeIfPresent(Bool.self, forKey: .hasShut) ?? false
        voiceEffect = try c.decodeIfPresent(VoiceEffect.self, forKey: .voiceEffect) ?? .normal
        voiceSound = try c.decodeIfPresent(VoiceSound.self, forKey: .voiceSound) ?? .none
        bubbleColor = try c.decodeIfPresent(BubbleColor.self, forKey: .bubbleColor) ?? .paper
        bubbleFont = try c.decodeIfPresent(BubbleFont.self, forKey: .bubbleFont) ?? .standard
        // A date that cannot be read counts as none. Throwing here would fail the whole library.json, and the
        // library would come up empty.
        changedAt = (try? c.decodeIfPresent(Date.self, forKey: .changedAt)) ?? nil
    }

    /// This member with the name, voice, bubble and change date of `other`: everything `LibraryStore.updateCast`
    /// saves. Its pictures and their size stay.
    func withSettings(of other: CastMember) -> CastMember {
        var copy = self
        copy.name = other.name
        copy.voiceEffect = other.voiceEffect
        copy.voiceSound = other.voiceSound
        copy.bubbleColor = other.bubbleColor
        copy.bubbleFont = other.bubbleFont
        copy.changedAt = other.changedAt
        return copy
    }
}

public struct LibraryIndex: Codable, Equatable, Sendable {
    public var stamps: [StampInfo] = []
    public var sounds: [LibrarySound] = []
    public var actions: [ActionInfo] = []
    public var cast: [CastMember] = []

    public init() {}

    // Written by hand so a library.json from before actions and the cast still loads: the synthesized reading
    // throws on a missing key, and the library would then come up empty.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        stamps = try c.decodeIfPresent([StampInfo].self, forKey: .stamps) ?? []
        sounds = try c.decodeIfPresent([LibrarySound].self, forKey: .sounds) ?? []
        actions = try c.decodeIfPresent([ActionInfo].self, forKey: .actions) ?? []
        cast = try c.decodeIfPresent([CastMember].self, forKey: .cast) ?? []
    }
}

/// Stamps and sounds shared by every project. Layout under `root` (Library in the app's Documents folder):
///
///     library.json
///     stamps/<id>.drawing   PencilKit data, to place the strokes on a frame
///     stamps/<id>.png       the stamp cropped to its strokes, for lists and cut-outs
///     sounds/<id>.m4a
///     actions/<id>/<n>.png      an action's pictures from 0, each cut to the same part of the page
///     actions/<id>/<n>.drawing  the same frames as they were drawn, to add to a panel
///     cast/<id>.png, <id>.open.png, <id>.shut.png
///
/// A project backup does not hold the library. It has its own backup: `writeBackup(into:date:)` and
/// `mergeBackup(from:)` in Backup.swift.
public struct LibraryStore: Sendable {
    public let root: URL

    public init(root: URL) {
        self.root = root
    }

    public var indexFile: URL { root.appendingPathComponent("library.json") }

    public func stampDrawingURL(_ id: UUID) -> URL {
        root.appendingPathComponent("stamps", isDirectory: true).appendingPathComponent("\(id.uuidString).drawing")
    }

    public func stampImageURL(_ id: UUID) -> URL {
        root.appendingPathComponent("stamps", isDirectory: true).appendingPathComponent("\(id.uuidString).png")
    }

    public func soundURL(_ id: UUID) -> URL {
        root.appendingPathComponent("sounds", isDirectory: true).appendingPathComponent("\(id.uuidString).m4a")
    }

    public func actionDirectory(_ id: UUID) -> URL {
        root.appendingPathComponent("actions", isDirectory: true).appendingPathComponent(id.uuidString, isDirectory: true)
    }

    public func actionImageURL(_ id: UUID, frame: Int) -> URL {
        actionDirectory(id).appendingPathComponent("\(frame).png")
    }

    public func actionDrawingURL(_ id: UUID, frame: Int) -> URL {
        actionDirectory(id).appendingPathComponent("\(frame).drawing")
    }

    public func castImageURL(_ id: UUID) -> URL {
        root.appendingPathComponent("cast", isDirectory: true).appendingPathComponent("\(id.uuidString).png")
    }

    public func castOpenURL(_ id: UUID) -> URL {
        root.appendingPathComponent("cast", isDirectory: true).appendingPathComponent("\(id.uuidString).open.png")
    }

    public func castShutURL(_ id: UUID) -> URL {
        root.appendingPathComponent("cast", isDirectory: true).appendingPathComponent("\(id.uuidString).shut.png")
    }

    /// The most pictures an action is read with. The app keeps `Cutout.mostFrames`; the room above it is for a
    /// later version that keeps more.
    static let mostActionFramesRead = 1_000

    /// Every file an action keeps, and every file a cast member keeps. Nothing for an action whose count of
    /// pictures cannot be right: the count is read from a file, this library's, a backup's or a sync folder's,
    /// and a negative one would end the app at the range.
    func actionFiles(_ action: ActionInfo) -> [URL] {
        guard (1...LibraryStore.mostActionFramesRead).contains(action.frames) else { return [] }
        return (0..<action.frames).flatMap { [actionImageURL(action.id, frame: $0), actionDrawingURL(action.id, frame: $0)] }
    }

    func castFiles(_ member: CastMember) -> [URL] {
        [castImageURL(member.id)] + (member.hasOpen ? [castOpenURL(member.id)] : []) + (member.hasShut ? [castShutURL(member.id)] : [])
    }

    /// A name that no entry of `taken` has: `name`, or `name` with the first number from 2 that is free.
    static func free(_ name: String, fallback: String, taken: [String]) -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let wanted = trimmed.isEmpty ? fallback : trimmed
        guard taken.contains(wanted) else { return wanted }
        var number = 2
        while taken.contains("\(wanted) \(number)") { number += 1 }
        return "\(wanted) \(number)"
    }

    /// Keeps frames as an action. `pictures` are PNGs cut to the same part of the page; `drawings` are the same
    /// frames as they were drawn, one for each picture. Fewer than 2 pictures are not an action.
    @discardableResult
    public func addAction(name: String, pictures: [Data], drawings: [Data], width: Double, height: Double, hold: Int = 2) throws -> ActionInfo? {
        guard pictures.count >= 2, pictures.count == drawings.count else { return nil }
        var index = load()
        let action = ActionInfo(name: LibraryStore.free(name, fallback: "Action \(index.actions.count + 1)", taken: index.actions.map(\.name)), width: width, height: height, frames: pictures.count, hold: min(max(hold, 1), Cutout.longestHold))
        try FileManager.default.createDirectory(at: actionDirectory(action.id), withIntermediateDirectories: true)
        for (frame, picture) in pictures.enumerated() {
            try picture.write(to: actionImageURL(action.id, frame: frame), options: .atomic)
            try drawings[frame].write(to: actionDrawingURL(action.id, frame: frame), options: .atomic)
        }
        index.actions.append(action)
        try save(index)
        return action
    }

    public func removeAction(_ id: UUID) throws {
        var index = load()
        index.actions.removeAll { $0.id == id }
        try save(index)
        try? FileManager.default.removeItem(at: actionDirectory(id))
    }

    /// Keeps a character: its picture, and when there are any the one with the mouth open and the one with the
    /// eyes shut, all cut to the same part of the page.
    @discardableResult
    public func addCast(name: String, picture: Data, open: Data? = nil, shut: Data? = nil, width: Double, height: Double) throws -> CastMember {
        var index = load()
        let member = CastMember(name: LibraryStore.free(name, fallback: "Character \(index.cast.count + 1)", taken: index.cast.map(\.name)), width: width, height: height, hasOpen: open != nil, hasShut: shut != nil)
        try FileManager.default.createDirectory(at: castImageURL(member.id).deletingLastPathComponent(), withIntermediateDirectories: true)
        try picture.write(to: castImageURL(member.id), options: .atomic)
        try open?.write(to: castOpenURL(member.id), options: .atomic)
        try shut?.write(to: castShutURL(member.id), options: .atomic)
        index.cast.append(member)
        try save(index)
        return member
    }

    /// Saves a cast member's name, voice and bubble, with `date` as the time of the change. Its pictures stay.
    public func updateCast(_ member: CastMember, date: Date = Date()) throws {
        var index = load()
        guard let at = index.cast.firstIndex(where: { $0.id == member.id }) else { return }
        var kept = index.cast[at].withSettings(of: member)
        let trimmed = kept.name.trimmingCharacters(in: .whitespacesAndNewlines)
        kept.name = trimmed.isEmpty ? index.cast[at].name : trimmed
        // The sync gives every device the settings with the latest date, so a save that changes nothing must
        // not move the date: it would put this device's settings over a real change made elsewhere.
        kept.changedAt = index.cast[at].changedAt
        guard kept != index.cast[at] else { return }
        kept.changedAt = date
        index.cast[at] = kept
        try save(index)
    }

    public func removeCast(_ id: UUID) throws {
        var index = load()
        index.cast.removeAll { $0.id == id }
        try save(index)
        for url in [castImageURL(id), castOpenURL(id), castShutURL(id)] {
            try? FileManager.default.removeItem(at: url)
        }
    }

    /// An unreadable or missing index gives an empty library.
    public func load() -> LibraryIndex {
        guard let data = try? Data(contentsOf: indexFile), let index = try? JSONDecoder().decode(LibraryIndex.self, from: data) else { return LibraryIndex() }
        return index
    }

    func save(_ index: LibraryIndex) throws {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(index).write(to: indexFile, options: .atomic)
    }

    @discardableResult
    public func addStamp(name: String, drawing: Data, image: Data, width: Double, height: Double) throws -> StampInfo {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        var index = load()
        let stamp = StampInfo(name: trimmed.isEmpty ? "Stamp \(index.stamps.count + 1)" : trimmed, width: width, height: height)
        try FileManager.default.createDirectory(at: stampDrawingURL(stamp.id).deletingLastPathComponent(), withIntermediateDirectories: true)
        try drawing.write(to: stampDrawingURL(stamp.id), options: .atomic)
        try image.write(to: stampImageURL(stamp.id), options: .atomic)
        index.stamps.append(stamp)
        try save(index)
        return stamp
    }

    public func removeStamp(_ id: UUID) throws {
        var index = load()
        index.stamps.removeAll { $0.id == id }
        try save(index)
        try? FileManager.default.removeItem(at: stampDrawingURL(id))
        try? FileManager.default.removeItem(at: stampImageURL(id))
    }

    @discardableResult
    public func addSound(name: String, copying source: URL, duration: Double) throws -> LibrarySound {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        var index = load()
        let sound = LibrarySound(name: trimmed.isEmpty ? "Sound \(index.sounds.count + 1)" : trimmed, duration: duration)
        try FileManager.default.createDirectory(at: soundURL(sound.id).deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: source, to: soundURL(sound.id))
        index.sounds.append(sound)
        try save(index)
        return sound
    }

    public func removeSound(_ id: UUID) throws {
        var index = load()
        index.sounds.removeAll { $0.id == id }
        try save(index)
        try? FileManager.default.removeItem(at: soundURL(id))
    }
}
