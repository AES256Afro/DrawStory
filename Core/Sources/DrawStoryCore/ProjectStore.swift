import Foundation

/// File layout under `root` (the app's Documents folder, visible in Files):
///
///     Projects/<project id>/project.json
///     Projects/<project id>/panels/<frame id>.drawing   PencilKit data, for editing. The app writes a frame that has
///                                                       layers as JSON holding each layer's PencilKit data; this
///                                                       package only ever copies and moves the file.
///     Projects/<project id>/panels/<frame id>.png       the drawing as a picture
///     Projects/<project id>/panels/<frame id>.photo.jpg a photo under the drawing, when the frame has one
///     Projects/<project id>/panels/<panel id>.m4a       the panel's voice take
///     Projects/<project id>/sounds/<sound id>.m4a       a sound effect or the music
///     Projects/<project id>/cutouts/<cut-out id>.png    a cut-out's picture
///     Projects/<project id>/cutouts/<cut-out id>.open.png a talking cut-out's second picture, shown while the voice is loud
///     Projects/<project id>/backgrounds/<scene id>.drawing a scene's background, PencilKit data, for editing
///     Projects/<project id>/backgrounds/<scene id>.png  the background as a picture, painted under every panel of the scene
///     Projects/<project id>/history/<frame id>/*.drawing earlier versions of a frame's drawing
///     Projects/<project id>/trash/<entry id>/           a deleted panel or frame: entry.json and its files
///     Projects/<project id>/reference.jpg               a picture to look at while drawing; the app writes it, the video never has it
///
/// A panel's first frame has the panel's own id.
///     Exports/<title> <date>.mp4
public struct ProjectStore: Sendable {
    public let root: URL

    public init(root: URL) {
        self.root = root
    }

    public var projectsDirectory: URL { root.appendingPathComponent("Projects", isDirectory: true) }
    public var exportsDirectory: URL { root.appendingPathComponent("Exports", isDirectory: true) }

    public func directory(for project: UUID) -> URL {
        projectsDirectory.appendingPathComponent(project.uuidString, isDirectory: true)
    }

    public func projectFile(_ project: UUID) -> URL {
        directory(for: project).appendingPathComponent("project.json")
    }

    public func panelsDirectory(_ project: UUID) -> URL {
        directory(for: project).appendingPathComponent("panels", isDirectory: true)
    }

    public func drawingURL(project: UUID, panel: UUID) -> URL {
        panelsDirectory(project).appendingPathComponent("\(panel.uuidString).drawing")
    }

    public func imageURL(project: UUID, panel: UUID) -> URL {
        panelsDirectory(project).appendingPathComponent("\(panel.uuidString).png")
    }

    public func photoURL(project: UUID, frame: UUID) -> URL {
        panelsDirectory(project).appendingPathComponent("\(frame.uuidString).photo.jpg")
    }

    public func soundURL(project: UUID, sound: UUID) -> URL {
        directory(for: project).appendingPathComponent("sounds", isDirectory: true).appendingPathComponent("\(sound.uuidString).m4a")
    }

    public func cutoutURL(project: UUID, cutout: UUID) -> URL {
        directory(for: project).appendingPathComponent("cutouts", isDirectory: true).appendingPathComponent("\(cutout.uuidString).png")
    }

    public func cutoutOpenURL(project: UUID, cutout: UUID) -> URL {
        directory(for: project).appendingPathComponent("cutouts", isDirectory: true).appendingPathComponent("\(cutout.uuidString).open.png")
    }

    /// One of an action's pictures after the first, numbered from 1.
    public func cutoutFrameURL(project: UUID, cutout: UUID, index: Int) -> URL {
        directory(for: project).appendingPathComponent("cutouts", isDirectory: true).appendingPathComponent("\(cutout.uuidString).f\(index).png")
    }

    public func cutoutShutURL(project: UUID, cutout: UUID) -> URL {
        directory(for: project).appendingPathComponent("cutouts", isDirectory: true).appendingPathComponent("\(cutout.uuidString).shut.png")
    }

    /// Every picture a cut-out keeps on disk, whether or not it shows them now.
    public func cutoutFiles(project: UUID, cutout: Cutout) -> [URL] {
        [cutoutURL(project: project, cutout: cutout.id), cutoutOpenURL(project: project, cutout: cutout.id), cutoutShutURL(project: project, cutout: cutout.id)]
            + (0..<cutout.extraFrames).map { cutoutFrameURL(project: project, cutout: cutout.id, index: $0 + 1) }
    }

    public func backgroundDrawingURL(project: UUID, scene: UUID) -> URL {
        directory(for: project).appendingPathComponent("backgrounds", isDirectory: true).appendingPathComponent("\(scene.uuidString).drawing")
    }

    public func backgroundImageURL(project: UUID, scene: UUID) -> URL {
        directory(for: project).appendingPathComponent("backgrounds", isDirectory: true).appendingPathComponent("\(scene.uuidString).png")
    }

    public func historyDirectory(project: UUID, frame: UUID) -> URL {
        directory(for: project).appendingPathComponent("history", isDirectory: true).appendingPathComponent(frame.uuidString, isDirectory: true)
    }

    public func voiceURL(project: UUID, panel: UUID) -> URL {
        panelsDirectory(project).appendingPathComponent("\(panel.uuidString).m4a")
    }

    // MARK: Projects

    public func create(title: String) throws -> StoryProject {
        let project = StoryProject(title: title)
        try save(project)
        return project
    }

    /// Writes project.json. Returns the project as written: normalized, with `updatedAt` set to now.
    @discardableResult
    public func save(_ project: StoryProject) throws -> StoryProject {
        var copy = project
        // What is written must equal what loads back, so a panel added without a scene gets one here.
        copy.normalize()
        copy.updatedAt = Date()
        try FileManager.default.createDirectory(at: panelsDirectory(copy.id), withIntermediateDirectories: true)
        let data = try ProjectStore.encoder.encode(copy)
        try data.write(to: projectFile(copy.id), options: .atomic)
        return copy
    }

    public func load(_ id: UUID) throws -> StoryProject {
        let data = try Data(contentsOf: projectFile(id))
        return try ProjectStore.decoder.decode(StoryProject.self, from: data)
    }

    /// Every readable project, most recently changed first. Folders without a valid project.json are skipped.
    public func list() -> [StoryProject] {
        let fm = FileManager.default
        guard let names = try? fm.contentsOfDirectory(atPath: projectsDirectory.path) else { return [] }
        return names
            .compactMap { UUID(uuidString: $0) }
            .compactMap { try? load($0) }
            .sorted { ($0.updatedAt, $0.id.uuidString) > ($1.updatedAt, $1.id.uuidString) }
    }

    /// Makes a second project of one that is on disk: every drawing, voice, sound and picture, under a new id
    /// and `title`. The two share nothing afterwards.
    public func duplicate(_ id: UUID, title: String, date: Date = Date()) throws -> StoryProject {
        var copy = try load(id)
        let twin = UUID()
        try FileManager.default.createDirectory(at: directory(for: twin).deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: directory(for: id), to: directory(for: twin))
        copy.id = twin
        copy.title = title
        copy.createdAt = date
        return try save(copy)
    }

    public func delete(_ id: UUID) throws {
        let dir = directory(for: id)
        if FileManager.default.fileExists(atPath: dir.path) {
            try FileManager.default.removeItem(at: dir)
        }
    }

    // Deleting and moving to the trash both go through these two lists, so neither can miss a kind of file the other handles.

    /// What a frame keeps on disk: its drawing, picture, photo and the folder of earlier versions.
    func frameFiles(project: UUID, frame: UUID) -> [URL] {
        [drawingURL(project: project, panel: frame), imageURL(project: project, panel: frame), photoURL(project: project, frame: frame), historyDirectory(project: project, frame: frame)]
    }

    /// What a panel keeps on disk: every frame's files, the voice take, the sounds and the cut-out pictures.
    func panelFiles(project: UUID, panel: Panel) -> [URL] {
        var files = panel.frames.flatMap { frameFiles(project: project, frame: $0.id) }
        files.append(voiceURL(project: project, panel: panel.id))
        files += panel.sounds.map { soundURL(project: project, sound: $0.id) }
        // The second picture is listed whether or not the cut-out talks now: turning talking off leaves the file in place.
        files += panel.cutouts.flatMap { cutoutFiles(project: project, cutout: $0) }
        return files
    }

    /// Removes a frame's drawing, picture, photo and earlier versions for good. `moveToTrash` keeps them instead.
    public func deleteFrameFiles(project: UUID, frame: UUID) {
        for url in frameFiles(project: project, frame: frame) {
            try? FileManager.default.removeItem(at: url)
        }
    }

    /// Removes everything a panel keeps on disk for good: every frame's files, the voice take, the sounds and the cut-out pictures.
    public func deletePanelFiles(project: UUID, panel: Panel) {
        for url in panelFiles(project: project, panel: panel) {
            try? FileManager.default.removeItem(at: url)
        }
    }

    /// Removes a scene's background for good: the drawing and its picture.
    public func deleteBackgroundFiles(project: UUID, scene: UUID) {
        for url in [backgroundDrawingURL(project: project, scene: scene), backgroundImageURL(project: project, scene: scene)] {
            try? FileManager.default.removeItem(at: url)
        }
    }

    // MARK: History

    public struct Snapshot: Identifiable, Equatable, Sendable {
        public var date: Date
        public var url: URL
        public var id: URL { url }
    }

    private static let snapshotName: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "yyyyMMdd-HHmmss-SSS"
        return formatter
    }()

    /// Earlier versions of a frame's drawing, newest first.
    public func snapshots(project: UUID, frame: UUID) -> [Snapshot] {
        let directory = historyDirectory(project: project, frame: frame)
        let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        return names
            .filter { $0.hasSuffix(".drawing") }
            .compactMap { name -> Snapshot? in
                guard let date = ProjectStore.snapshotName.date(from: String(name.dropLast(".drawing".count))) else { return nil }
                return Snapshot(date: date, url: directory.appendingPathComponent(name))
            }
            .sorted { $0.date > $1.date }
    }

    /// Keeps a copy of a drawing as it was. Only the newest `keep` copies stay. A copy equal to the newest one is not stored twice.
    public func addSnapshot(project: UUID, frame: UUID, drawing: Data, date: Date = Date(), keep: Int = 10) throws {
        let existing = snapshots(project: project, frame: frame)
        if let newest = existing.first, (try? Data(contentsOf: newest.url)) == drawing { return }
        let directory = historyDirectory(project: project, frame: frame)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try drawing.write(to: directory.appendingPathComponent(ProjectStore.snapshotName.string(from: date) + ".drawing"), options: .atomic)
        for old in snapshots(project: project, frame: frame).dropFirst(max(1, keep)) {
            try? FileManager.default.removeItem(at: old.url)
        }
    }

    // MARK: Exports

    /// A file name in Exports that does not exist yet: "Title 2026-12-22 14.40.mp4", then "... 14.40 2.mp4".
    public func exportURL(title: String, date: Date = Date(), fileExtension: String = "mp4") -> URL {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH.mm"
        let base = "\(ProjectStore.safeFileName(title)) \(formatter.string(from: date))"
        let fm = FileManager.default
        var candidate = exportsDirectory.appendingPathComponent("\(base).\(fileExtension)")
        var counter = 2
        while fm.fileExists(atPath: candidate.path) {
            candidate = exportsDirectory.appendingPathComponent("\(base) \(counter).\(fileExtension)")
            counter += 1
        }
        return candidate
    }

    public static func safeFileName(_ title: String) -> String {
        let banned = CharacterSet(charactersIn: "/\\:?%*|\"<>").union(.newlines).union(.controlCharacters)
        let cleaned = title.unicodeScalars.map { banned.contains($0) ? " " : String($0) }.joined()
        let collapsed = cleaned.split(separator: " ", omittingEmptySubsequences: true).joined(separator: " ")
        return collapsed.isEmpty ? "Untitled" : String(collapsed.prefix(80))
    }

    // MARK: Coding

    // Dates carry milliseconds: with whole seconds, two projects saved in the same second sort in no fixed order.
    private static let preciseDate = Date.ISO8601FormatStyle(includingFractionalSeconds: true)

    static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(date.formatted(preciseDate))
        }
        return encoder
    }()

    static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let text = try container.decode(String.self)
            if let date = try? Date(text, strategy: preciseDate) { return date }
            if let date = try? Date(text, strategy: .iso8601) { return date }
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Not an ISO 8601 date: \(text)")
        }
        return decoder
    }()
}
