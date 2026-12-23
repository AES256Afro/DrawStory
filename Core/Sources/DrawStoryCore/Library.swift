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

public struct LibraryIndex: Codable, Equatable, Sendable {
    public var stamps: [StampInfo] = []
    public var sounds: [LibrarySound] = []

    public init() {}
}

/// Stamps and sounds shared by every project. Layout under `root` (Library in the app's Documents folder):
///
///     library.json
///     stamps/<id>.drawing   PencilKit data, to place the strokes on a frame
///     stamps/<id>.png       the stamp cropped to its strokes, for lists and cut-outs
///     sounds/<id>.m4a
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
