import CryptoKit
import Foundation

public enum SyncError: Error, LocalizedError, Equatable {
    case cannotReach(folder: String)
    case cannotWrite(folder: String)
    case newerHome(folder: String)
    case unreadableMarker(folder: String)
    case cannotSaveRecord

    public var errorDescription: String? {
        switch self {
        case .cannotReach(let folder): return "The sync folder \"\(folder)\" cannot be reached. Check that this device is online and that the folder is still where it was, then sync again. If the folder was moved or renamed, choose it again."
        case .cannotWrite(let folder): return "Nothing can be written to the sync folder \"\(folder)\". Check that it has free space and that this device may change it, or choose another folder."
        case .newerHome(let folder): return "The sync folder \"\(folder)\" was made by a newer version of the app. Update the app on this device, then sync again. Nothing was changed."
        case .unreadableMarker(let folder): return "The file \"\(SyncEngine.markerName)\" in the sync folder \"\(folder)\" cannot be read. Delete that file, then sync again: the app writes a new one."
        case .cannotSaveRecord: return "This device's own record of the sync cannot be saved. Free some space on this device, then sync again."
        }
    }
}

/// What one run of `SyncEngine` did, in titles and counts the app can show.
public struct SyncReport: Equatable, Sendable {
    /// Titles of projects sent to the sync folder.
    public var pushed: [String] = []
    /// Titles of projects brought to this device.
    public var pulled: [String] = []
    /// Titles of projects that had changed on both sides. The later version is now on both sides, and the other
    /// one is a separate project named as a copy.
    public var keptBoth: [String] = []
    /// Titles of projects removed on another device that are still on this one. They are left as they are.
    public var removedElsewhere: [String] = []
    /// Titles of projects removed on this device whose folder in the sync folder was moved to Removed.
    public var movedToRemoved: [String] = []
    /// Stamps, sounds, actions and characters brought to this device.
    public var stampsAdded = 0
    public var soundsAdded = 0
    public var actionsAdded = 0
    public var castAdded = 0
    /// Stamps, sounds, actions and characters sent to the sync folder.
    public var stampsSent = 0
    public var soundsSent = 0
    public var actionsSent = 0
    public var castSent = 0
    /// Characters whose name, voice or bubble was changed on another device and is now the same here, and
    /// characters changed here whose settings went to the sync folder. No file is copied for either.
    public var castUpdated = 0
    public var castUpdatesSent = 0
    /// Stamps, sounds, actions and characters taken out of this device's library because another device removed them.
    public var stampsRemoved = 0
    public var soundsRemoved = 0
    public var actionsRemoved = 0
    public var castRemoved = 0
    /// Files copied to or from the sync folder, the project.json files included. 0 when nothing had changed.
    public var filesCopied = 0
    /// Plain sentences about what was skipped or failed and what to do about it.
    public var warnings: [String] = []

    public init() {}

    /// True when the run changed this device's library, so the lists on screen have to be read again.
    public var libraryChangedHere: Bool {
        stampsAdded + soundsAdded + actionsAdded + castAdded + castUpdated + stampsRemoved + soundsRemoved + actionsRemoved + castRemoved > 0
    }

    /// One or two sentences for the person: "Sent 2 projects, brought in 1. Nothing else had changed."
    public var summary: String {
        func count(_ number: Int, _ noun: String) -> String {
            "\(number) \(noun)\(number == 1 ? "" : "s")"
        }
        /// "2 stamps and 1 action" or "1 stamp, 1 sound and 1 character", and the "was" or "were" that goes with it.
        func items(_ stamps: Int, _ sounds: Int, _ actions: Int, _ cast: Int) -> (list: String, verb: String)? {
            let parts = [(stamps, "stamp"), (sounds, "sound"), (actions, "action"), (cast, "character")].filter { $0.0 > 0 }.map { count($0.0, $0.1) }
            guard let last = parts.last else { return nil }
            let list = parts.count > 1 ? "\(parts.dropLast().joined(separator: ", ")) and \(last)" : last
            return (list, stamps + sounds + actions + cast == 1 ? "was" : "were")
        }
        var first = ""
        if !pushed.isEmpty, !pulled.isEmpty {
            first = "Sent \(count(pushed.count, "project")), brought in \(pulled.count)."
        } else if !pushed.isEmpty {
            first = "Sent \(count(pushed.count, "project"))."
        } else if !pulled.isEmpty {
            first = "Brought in \(count(pulled.count, "project"))."
        }
        var rest: [String] = []
        if !keptBoth.isEmpty {
            rest.append("both versions of \(count(keptBoth.count, "project")) were kept")
        }
        if !movedToRemoved.isEmpty {
            rest.append("\(count(movedToRemoved.count, "project")) removed on this device \(movedToRemoved.count == 1 ? "was" : "were") moved to Removed in the sync folder")
        }
        if !removedElsewhere.isEmpty {
            rest.append("\(count(removedElsewhere.count, "project")) removed on another device \(removedElsewhere.count == 1 ? "is" : "are") still on this one")
        }
        if let added = items(stampsAdded, soundsAdded, actionsAdded, castAdded) {
            rest.append("\(added.list) \(added.verb) added to the library")
        }
        if let sent = items(stampsSent, soundsSent, actionsSent, castSent) {
            rest.append("\(sent.list) \(sent.verb) sent to the sync folder")
        }
        if castUpdated > 0 {
            rest.append("changes to \(count(castUpdated, "character")) were brought in")
        }
        if castUpdatesSent > 0 {
            rest.append("changes to \(count(castUpdatesSent, "character")) were sent to the sync folder")
        }
        if let gone = items(stampsRemoved, soundsRemoved, actionsRemoved, castRemoved) {
            rest.append("\(gone.list) removed on another device \(gone.verb) taken out of the library")
        }
        if !warnings.isEmpty {
            rest.append("\(count(warnings.count, "thing")) \(warnings.count == 1 ? "needs" : "need") a look")
        }
        if rest.isEmpty {
            return first.isEmpty ? "Nothing had changed." : "\(first) Nothing else had changed."
        }
        let joined = rest.joined(separator: ", ")
        let second = joined.prefix(1).uppercased() + joined.dropFirst() + "."
        return first.isEmpty ? "No projects were sent or brought in. \(second)" : "\(first) \(second)"
    }
}

/// Keeps this device's projects and library the same as one folder somewhere else: iCloud Drive, another app's
/// storage in Files, a server. A second device pointed at the same folder ends up with the same projects.
/// Layout of that folder (the home):
///
///     DrawStory sync.json                  marker: the layout's format and the home's own id
///     Projects/<project id>/...            the same files the device keeps for that project
///     Projects/<project id>/manifest.json  size and SHA-256 of those files as the last push wrote them; never copied to a device
///     Library/library.json, stamps/, sounds/, actions/, cast/
///     removed.json                         projects, stamps, sounds, actions and characters removed on some device, each with id and date
///     Removed/<title> <date>/              a removed project's folder, moved here and kept
///
/// A project counts as changed when the `updatedAt` in its project.json changed, so the app saves a project after
/// changing any of its files. Nothing is ever deleted from a device because another device removed it, and nothing
/// in Removed is ever deleted. On iPad the caller opens a folder picked in Files for access first
/// (`startAccessingSecurityScopedResource`).
public struct SyncEngine: Sendable {
    public static let markerName = "DrawStory sync.json"
    /// The newest layout of the home this version reads and writes. A version that finds a higher number in the
    /// marker refuses the home and changes nothing.
    ///
    /// 2: library.json lists actions and characters, with a character's change date, and removed.json lists
    /// removed ones. The versions that wrote 1 write both files back with the lists they know alone, so they have
    /// to be kept out of a home that holds the others.
    public static let currentFormat = 2

    public let store: ProjectStore
    public let library: LibraryStore
    public let home: URL
    /// This device's own record: what was the same on both sides after the last run, and the removals not passed on yet.
    public let stateFile: URL
    /// Named in the title of a copy made when a project changed on both sides.
    public let deviceName: String

    public init(store: ProjectStore, library: LibraryStore, home: URL, stateFile: URL, deviceName: String) {
        self.store = store
        self.library = library
        self.home = home
        self.stateFile = stateFile
        self.deviceName = deviceName
    }

    /// The home for a folder a person picked: the folder itself when it already holds the marker, else a
    /// "DrawStory" folder inside it. Picking the top of iCloud Drive then does not scatter folders there, and
    /// picking an existing home or the folder above it both lead to the same home.
    public static func home(in picked: URL) -> URL {
        Coordinated.exists(picked.appendingPathComponent(markerName)) ? picked : picked.appendingPathComponent("DrawStory", isDirectory: true)
    }

    var markerFile: URL { home.appendingPathComponent(SyncEngine.markerName) }
    var projectsDirectory: URL { home.appendingPathComponent("Projects", isDirectory: true) }
    var removedDirectory: URL { home.appendingPathComponent("Removed", isDirectory: true) }
    var libraryDirectory: URL { home.appendingPathComponent("Library", isDirectory: true) }
    var removalsFile: URL { home.appendingPathComponent("removed.json") }

    func directory(for project: UUID) -> URL {
        projectsDirectory.appendingPathComponent(project.uuidString, isDirectory: true)
    }

    func projectFile(_ project: UUID) -> URL {
        directory(for: project).appendingPathComponent("project.json")
    }

    func manifestFile(_ project: UUID) -> URL {
        directory(for: project).appendingPathComponent("manifest.json")
    }

    /// Makes both sides the same and returns what was done. Projects in `skipping`, the ones the app has open,
    /// are left alone on both sides. `now` is the time written into the titles of copies and kept as the time of
    /// the last run. A failure with one project is listed in the report's warnings and the others still sync.
    /// Throws a `SyncError` when the home cannot be used at all. It returns only when everything is copied, and a
    /// read can wait for a download, so it is not for the main thread.
    public func run(skipping: Set<UUID> = [], now: Date = Date(), progress: (@Sendable (String) -> Void)? = nil) throws -> SyncReport {
        // Two runs at once on one device would copy the same files and write over each other's record.
        SyncEngine.running.lock()
        defer { SyncEngine.running.unlock() }
        return try SyncRun(engine: self, skipping: skipping, now: now, progress: progress).perform()
    }

    private static let running = NSLock()
}

// MARK: This device's record

public extension SyncEngine {
    /// Tells the next run that a project was removed on this device, so the removal is passed on and the project
    /// is not brought back. Call it once the project is gone from this device: a run that still finds the project
    /// here takes it for put back and forgets the removal. Without this call the next run brings the project back
    /// from the home. Works before the first run, when the state file does not exist yet.
    static func noteRemoved(project: UUID, date: Date = Date(), stateFile: URL) throws {
        try note(SyncRemoval(id: project, date: date), in: \.projects, stateFile: stateFile)
    }

    /// Tells the next run that a stamp was removed from this device's library. It then goes from the home's library
    /// and from every other device's library too.
    static func noteRemoved(stamp: UUID, date: Date = Date(), stateFile: URL) throws {
        try note(SyncRemoval(id: stamp, date: date), in: \.stamps, stateFile: stateFile)
    }

    /// Tells the next run that a sound was removed from this device's library.
    static func noteRemoved(sound: UUID, date: Date = Date(), stateFile: URL) throws {
        try note(SyncRemoval(id: sound, date: date), in: \.sounds, stateFile: stateFile)
    }

    /// Tells the next run that an action was removed from this device's library.
    static func noteRemoved(action: UUID, date: Date = Date(), stateFile: URL) throws {
        try note(SyncRemoval(id: action, date: date), in: \.actions, stateFile: stateFile)
    }

    /// Tells the next run that a character was removed from this device's library.
    static func noteRemoved(cast: UUID, date: Date = Date(), stateFile: URL) throws {
        try note(SyncRemoval(id: cast, date: date), in: \.cast, stateFile: stateFile)
    }

    /// When the last run finished. nil before the first run.
    static func lastRun(stateFile: URL) -> Date? {
        readState(stateFile)?.lastRun
    }
}

extension SyncEngine {
    private static let stateLock = NSLock()

    private static func note(_ removal: SyncRemoval, in list: WritableKeyPath<SyncRemovals, [SyncRemoval]>, stateFile: URL) throws {
        do {
            try updateState(at: stateFile) { state in
                state.waiting[keyPath: list].removeAll { $0.id == removal.id }
                state.waiting[keyPath: list].append(removal)
            }
        } catch {
            throw SyncError.cannotSaveRecord
        }
    }

    static func readState(_ file: URL) -> SyncState? {
        guard let data = try? Data(contentsOf: file) else { return nil }
        return try? ProjectStore.decoder.decode(SyncState.self, from: data)
    }

    /// Reads the record, changes it and writes it back in one step, and returns it as written. A run goes through
    /// this for every change, so a removal the app notes while a run is under way is not written over.
    @discardableResult
    static func updateState(at file: URL, _ change: (inout SyncState) -> Void) throws -> SyncState {
        stateLock.lock()
        defer { stateLock.unlock() }
        var state = readState(file) ?? SyncState()
        change(&state)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try encoder.encode(state).write(to: file, options: .atomic)
        return state
    }
}

// MARK: Names, dates and hashes

extension SyncEngine {
    /// The file a listing entry stands for. iCloud Drive lists a file that is not on this device yet as
    /// ".<name>.icloud". nil for any other hidden entry, such as .DS_Store: those are not the app's files.
    static func listedName(_ entry: String) -> String? {
        guard entry.hasPrefix(".") else { return entry }
        let ending = ".icloud"
        guard entry.hasSuffix(ending), entry.count > ending.count + 1 else { return nil }
        let name = String(entry.dropFirst().dropLast(ending.count))
        return name.hasPrefix(".") ? nil : name
    }

    /// The name iCloud Drive lists a file under while it is not on this device.
    static func placeholderName(for name: String) -> String {
        ".\(name).icloud"
    }

    /// Dates count as the same within a millisecond. Files keep milliseconds and a Double cannot hold every one
    /// exactly, so the limit sits between one and two milliseconds, where no two stored dates fall.
    static func sameMoment(_ a: Date, _ b: Date) -> Bool {
        abs(a.timeIntervalSince(b)) < 0.0015
    }

    static func later(_ a: Date, than b: Date) -> Bool {
        a > b && !sameMoment(a, b)
    }

    /// The id of the copy that keeps one version of a project when both sides changed. It follows from the project
    /// and the version, so a run that stopped half way finds its copy again and does not make a second one.
    static func copyID(of project: UUID, changed: Date) -> UUID {
        let milliseconds = Int64((changed.timeIntervalSince1970 * 1000).rounded())
        var bytes = Array(SHA256.hash(data: Data("\(project.uuidString) \(milliseconds)".utf8)).prefix(16))
        bytes[6] = (bytes[6] & 0x0F) | 0x50
        bytes[8] = (bytes[8] & 0x3F) | 0x80
        return UUID(uuid: (bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7], bytes[8], bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]))
    }

    static func sha256(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    /// "2026-12-22 14.40", the same date format as `exportURL` and the backups.
    static func minuteStamp(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH.mm"
        return formatter.string(from: date)
    }

    /// True for a path that stays inside the folder it is added to. A manifest comes from the sync folder, and
    /// its paths decide where files are written on this device.
    static func isPlainPath(_ path: String) -> Bool {
        let parts = path.components(separatedBy: "/")
        return !parts.isEmpty && parts.allSatisfy { !$0.isEmpty && !$0.hasPrefix(".") }
    }

    /// The two files at the top of a project's folder that are not copied like the rest: project.json goes last,
    /// and manifest.json stays in the home.
    static let ownFiles: Set<String> = ["project.json", "manifest.json"]

    private static let preciseDate = Date.ISO8601FormatStyle(includingFractionalSeconds: true)

    /// Writes the engine's own files. The dates read back with `ProjectStore.decoder`.
    static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            // The package's date format cuts off after the millisecond, and a date read from a file can sit a hair
            // under its millisecond. Written as it is, it would step back one millisecond each time the record is
            // saved. A quarter of a millisecond on top keeps it where it was.
            let milliseconds = (date.timeIntervalSince1970 * 1000).rounded()
            try container.encode(Date(timeIntervalSince1970: (milliseconds + 0.25) / 1000).formatted(preciseDate))
        }
        return encoder
    }()
}

// MARK: The engine's own files

/// A project, stamp, sound, action or character that was removed, and when.
struct SyncRemoval: Codable, Equatable, Sendable {
    var id: UUID
    var date: Date

    func matches(_ other: SyncRemoval) -> Bool {
        id == other.id && SyncEngine.sameMoment(date, other.date)
    }
}

/// removed.json in the home, and the removals waiting in a device's record.
struct SyncRemovals: Codable, Equatable, Sendable {
    var projects: [SyncRemoval] = []
    var stamps: [SyncRemoval] = []
    var sounds: [SyncRemoval] = []
    var actions: [SyncRemoval] = []
    var cast: [SyncRemoval] = []

    /// The four lists of the library, for the steps that treat them alike.
    static let libraryLists: [WritableKeyPath<SyncRemovals, [SyncRemoval]>] = [\.stamps, \.sounds, \.actions, \.cast]

    init() {}

    // Every list is optional: a file written before actions and the cast synced has no list for them.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        projects = try c.decodeIfPresent([SyncRemoval].self, forKey: .projects) ?? []
        stamps = try c.decodeIfPresent([SyncRemoval].self, forKey: .stamps) ?? []
        sounds = try c.decodeIfPresent([SyncRemoval].self, forKey: .sounds) ?? []
        actions = try c.decodeIfPresent([SyncRemoval].self, forKey: .actions) ?? []
        cast = try c.decodeIfPresent([SyncRemoval].self, forKey: .cast) ?? []
    }
}

/// "DrawStory sync.json" in the home.
struct SyncMarker: Codable, Equatable, Sendable {
    var format: Int
    /// Made once with the home. A device's record names the home it belongs to.
    var id: UUID?
}

/// manifest.json in a project's folder in the home.
struct SyncManifest: Codable, Equatable, Sendable {
    struct Entry: Codable, Equatable, Sendable {
        var size: Int
        var sha256: String
    }

    /// The `updatedAt` of the project.json this list was written for.
    var updatedAt: Date
    /// Every file of the project but project.json and the manifest itself, by its path inside the project's folder.
    var files: [String: Entry]
}

/// A device's own record, at the state file's URL.
struct SyncState: Codable, Equatable, Sendable {
    /// The id of the home the bases belong to.
    var home: UUID?
    /// For each project id: the `updatedAt` the project had on both sides when they were last the same.
    var bases: [String: Date] = [:]
    /// Removals on this device that the next run passes on.
    var waiting = SyncRemovals()
    var lastRun: Date?

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        home = try c.decodeIfPresent(UUID.self, forKey: .home)
        bases = try c.decodeIfPresent([String: Date].self, forKey: .bases) ?? [:]
        waiting = try c.decodeIfPresent(SyncRemovals.self, forKey: .waiting) ?? SyncRemovals()
        lastRun = try c.decodeIfPresent(Date.self, forKey: .lastRun)
    }
}

// MARK: Touching the home

/// A file in a listing of the home. `size` is nil while iCloud Drive has not downloaded it.
private struct ListedFile {
    var size: Int?
}

/// Every read, write, move and listing inside the home goes through a file coordinator. That is how a folder
/// picked in Files is meant to be touched, and a coordinated read waits for a file that is not on the device yet.
/// No call here is made from inside another: a coordinator waits for the one before it, also on the same thread.
private enum Coordinated {
    static func read(_ url: URL) throws -> Data {
        let waiting = (try? reading(url, options: .immediatelyAvailableMetadataOnly) { actual in
            let fm = FileManager.default
            return !fm.fileExists(atPath: actual.path) && fm.fileExists(atPath: placeholder(for: actual).path)
        }) ?? false
        if waiting {
            // Outside iCloud Drive this fails and means nothing.
            try? FileManager.default.startDownloadingUbiquitousItem(at: url)
        }
        return try reading(url) { try Data(contentsOf: $0) }
    }

    static func write(_ data: Data, to url: URL) throws {
        try writing(url, options: .forReplacing) { actual in
            try FileManager.default.createDirectory(at: actual.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: actual, options: .atomic)
        }
    }

    /// True also for a file iCloud Drive has not downloaded yet.
    static func exists(_ url: URL) -> Bool {
        (try? reading(url, options: .immediatelyAvailableMetadataOnly) { actual in
            let fm = FileManager.default
            return fm.fileExists(atPath: actual.path) || fm.fileExists(atPath: placeholder(for: actual).path)
        }) ?? false
    }

    /// What a folder holds directly, without hidden entries.
    static func names(in directory: URL) throws -> [String] {
        try reading(directory, options: .withoutChanges) { actual in
            try FileManager.default.contentsOfDirectory(atPath: actual.path).compactMap { SyncEngine.listedName($0) }
        }
    }

    /// Every file under a folder by its path inside it, without hidden files and folders.
    static func files(under directory: URL) throws -> [String: ListedFile] {
        try reading(directory, options: .withoutChanges) { actual in
            let fm = FileManager.default
            var found: [String: ListedFile] = [:]
            for path in try fm.subpathsOfDirectory(atPath: actual.path) {
                var parts = path.components(separatedBy: "/")
                let last = parts.removeLast()
                guard !parts.contains(where: { $0.hasPrefix(".") }), let name = SyncEngine.listedName(last) else { continue }
                if name != last {
                    let real = (parts + [name]).joined(separator: "/")
                    if found[real] == nil {
                        found[real] = ListedFile(size: nil)
                    }
                    continue
                }
                let attributes = try fm.attributesOfItem(atPath: actual.appendingPathComponent(path).path)
                guard attributes[.type] as? FileAttributeType == .typeRegular else { continue }
                found[path] = ListedFile(size: (attributes[.size] as? NSNumber)?.intValue)
            }
            return found
        }
    }

    static func createDirectory(_ url: URL) throws {
        try writing(url, options: []) { actual in
            try FileManager.default.createDirectory(at: actual, withIntermediateDirectories: true)
        }
    }

    /// Fails when something already has the new name, so a folder that appeared in the meantime is not written over.
    static func move(_ source: URL, to target: URL) throws {
        let coordinator = NSFileCoordinator(filePresenter: nil)
        var failure: NSError?
        var outcome: Result<Void, Error>?
        coordinator.coordinate(writingItemAt: source, options: .forMoving, writingItemAt: target, options: .forReplacing, error: &failure) { from, to in
            outcome = Result {
                try FileManager.default.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true)
                try FileManager.default.moveItem(at: from, to: to)
                coordinator.item(at: from, didMoveTo: to)
            }
        }
        if let failure { throw failure }
        guard let outcome else { throw CocoaError(.fileWriteUnknown) }
        try outcome.get()
    }

    static func remove(_ url: URL) throws {
        try writing(url, options: .forDeleting) { actual in
            if FileManager.default.fileExists(atPath: actual.path) {
                try FileManager.default.removeItem(at: actual)
            }
        }
    }

    private static func placeholder(for url: URL) -> URL {
        url.deletingLastPathComponent().appendingPathComponent(SyncEngine.placeholderName(for: url.lastPathComponent))
    }

    private static func reading<T>(_ url: URL, options: NSFileCoordinator.ReadingOptions = [], _ body: (URL) throws -> T) throws -> T {
        var failure: NSError?
        var outcome: Result<T, Error>?
        NSFileCoordinator(filePresenter: nil).coordinate(readingItemAt: url, options: options, error: &failure) { actual in
            outcome = Result { try body(actual) }
        }
        if let failure { throw failure }
        guard let outcome else { throw CocoaError(.fileReadUnknown) }
        return try outcome.get()
    }

    private static func writing(_ url: URL, options: NSFileCoordinator.WritingOptions, _ body: (URL) throws -> Void) throws {
        var failure: NSError?
        var outcome: Result<Void, Error>?
        NSFileCoordinator(filePresenter: nil).coordinate(writingItemAt: url, options: options, error: &failure) { actual in
            outcome = Result { try body(actual) }
        }
        if let failure { throw failure }
        guard let outcome else { throw CocoaError(.fileWriteUnknown) }
        try outcome.get()
    }
}

// MARK: One run

/// A project.json as it was read: the project, the file's bytes, and the date the versions are compared by.
private struct ProjectVersion {
    var project: StoryProject
    var data: Data
    var changed: Date

    init?(_ data: Data) {
        guard let project = try? ProjectStore.decoder.decode(StoryProject.self, from: data) else { return nil }
        struct Dated: Decodable { var updatedAt: String? }
        // A file without updatedAt loads with the current time, which is another one on every read. Two such copies
        // would count as changed on both sides in every run, so they all get the same fixed date.
        let dated = (try? JSONDecoder().decode(Dated.self, from: data))?.updatedAt != nil
        self.project = project
        self.data = data
        self.changed = dated ? project.updatedAt : Date(timeIntervalSince1970: 0)
    }
}

/// What the home holds for a project id.
private enum HomeProject {
    case ready(ProjectVersion)
    case newer(title: String?)
    case unreadable
}

/// Why one project was left for a later run without anything having failed.
private enum SyncProblem: Error {
    /// The files in the home are a mix of two versions: another device is sending the project or stopped half way.
    case halfSent
    /// The project was saved on this device after the run had read it.
    case changedHere
    /// This device has a folder for the project, but no project.json in it that can be read.
    case unreadableHere(folder: String)
}

private final class SyncRun {
    let engine: SyncEngine
    let skipping: Set<UUID>
    let now: Date
    let progress: (@Sendable (String) -> Void)?

    var report = SyncReport()
    var state = SyncState()
    var removals = SyncRemovals()
    /// Ids with a folder in the home's Projects, and with a folder in this device's Projects.
    var homeFolders: Set<UUID> = []
    var localFolders: Set<UUID> = []
    /// What the run is doing to which project, for the warning when it fails.
    var current = (title: "A project", action: "synced")

    init(engine: SyncEngine, skipping: Set<UUID>, now: Date, progress: (@Sendable (String) -> Void)?) {
        self.engine = engine
        self.skipping = skipping
        self.now = now
        self.progress = progress
    }

    func perform() throws -> SyncReport {
        progress?("Checking the sync folder")
        let homeID = try openHome()
        try loadState(home: homeID)
        try loadRemovals()
        try syncProjects()
        syncLibrary()
        let present = Set((homeFolders.union(localFolders).union(skipping)).map(\.uuidString))
        try record { state in
            state.bases = state.bases.filter { present.contains($0.key) }
            state.lastRun = now
        }
        return report
    }

    // MARK: Setting up

    /// Checks the marker before anything is written, then makes what a new home lacks. Returns the home's id.
    private func openHome() throws -> UUID {
        let folder = engine.home.lastPathComponent
        var marker: SyncMarker?
        if Coordinated.exists(engine.markerFile) {
            guard let data = try? Coordinated.read(engine.markerFile) else { throw SyncError.cannotReach(folder: folder) }
            struct Format: Decodable { var format: Int }
            guard let format = (try? JSONDecoder().decode(Format.self, from: data))?.format else { throw SyncError.unreadableMarker(folder: folder) }
            // A newer layout may keep its files in other places, so nothing more is read and nothing is written.
            guard format <= SyncEngine.currentFormat else { throw SyncError.newerHome(folder: folder) }
            marker = (try? JSONDecoder().decode(SyncMarker.self, from: data)) ?? SyncMarker(format: format, id: nil)
        } else if !Coordinated.exists(engine.home) {
            // Only the home's own folder is made. When the folder above it is missing, a drive or server is not
            // connected, and making the whole path would start an empty home in the wrong place.
            guard Coordinated.exists(engine.home.deletingLastPathComponent()) else { throw SyncError.cannotReach(folder: folder) }
        }
        do {
            try Coordinated.createDirectory(engine.projectsDirectory)
            if let marker, let id = marker.id, marker.format == SyncEngine.currentFormat { return id }
            // A home from an older format gets this version's number and keeps its id, so each device's record of
            // it stays good. It is written here, before the run writes anything else: from the first file an older
            // version could damage, that version refuses the home.
            let id = marker?.id ?? UUID()
            try Coordinated.write(SyncEngine.encoder.encode(SyncMarker(format: SyncEngine.currentFormat, id: id)), to: engine.markerFile)
            return id
        } catch {
            throw SyncError.cannotWrite(folder: folder)
        }
    }

    private func loadState(home: UUID) throws {
        if let read = SyncEngine.readState(engine.stateFile) {
            state = read
        } else if FileManager.default.fileExists(atPath: engine.stateFile.path) {
            report.warnings.append("This device's own record of the sync could not be read, so every project was compared from the start. A project that differs between this device and the sync folder is kept in both versions.")
        }
        if state.home != home {
            // The bases describe another folder. With them, a project that differs in this one would pass for
            // changed on one side only, and one version would be written over.
            try record { state in
                state.home = home
                state.bases = [:]
            }
        }
    }

    private func loadRemovals() throws {
        guard Coordinated.exists(engine.removalsFile) else { return }
        guard let data = try? Coordinated.read(engine.removalsFile) else { throw SyncError.cannotReach(folder: engine.home.lastPathComponent) }
        if let read = try? ProjectStore.decoder.decode(SyncRemovals.self, from: data) {
            removals = read
        } else {
            report.warnings.append("The list of removals in the sync folder, removed.json, cannot be read, so it was started again. A project, or something removed from the library on another device, may come back.")
        }
    }

    private func record(_ change: (inout SyncState) -> Void) throws {
        do {
            state = try SyncEngine.updateState(at: engine.stateFile, change)
        } catch {
            throw SyncError.cannotSaveRecord
        }
    }

    private func saveRemovals() throws {
        try Coordinated.write(SyncEngine.encoder.encode(removals), to: engine.removalsFile)
    }

    // MARK: Projects

    private func syncProjects() throws {
        let names: [String]
        do {
            names = try Coordinated.names(in: engine.projectsDirectory)
        } catch {
            throw SyncError.cannotReach(folder: engine.home.lastPathComponent)
        }
        homeFolders = Set(names.compactMap { SyncRun.projectID($0) })
        let localNames = (try? FileManager.default.contentsOfDirectory(atPath: engine.store.projectsDirectory.path)) ?? []
        localFolders = Set(localNames.compactMap { SyncRun.projectID($0) })

        var order = localFolders.compactMap { localVersion($0) }
            .sorted { ($0.project.title, $0.project.id.uuidString) < ($1.project.title, $1.project.id.uuidString) }
            .map(\.project.id)
        order += homeFolders.subtracting(order).sorted { $0.uuidString < $1.uuidString }
        order += Set(state.waiting.projects.map(\.id)).subtracting(order).sorted { $0.uuidString < $1.uuidString }

        for id in order where !skipping.contains(id) {
            current = (title: "A project", action: "synced")
            do {
                try syncProject(id)
            } catch SyncError.cannotSaveRecord {
                throw SyncError.cannotSaveRecord
            } catch SyncProblem.halfSent {
                report.warnings.append("\"\(current.title)\" is being sent to the sync folder by another device, or that stopped half way. It was left alone and will be brought to this device once that device has synced again.")
            } catch SyncProblem.changedHere {
                report.warnings.append("\"\(current.title)\" was changed on this device while it was syncing, so it was left for the next sync.")
            } catch SyncProblem.unreadableHere(let folder) {
                report.warnings.append("\"\(current.title)\" was not brought to this device: its folder on this device, \(folder) in Projects, has no project.json that can be read. That folder was left as it is.")
            } catch {
                report.warnings.append("\"\(current.title)\" could not be \(current.action): \(error.localizedDescription) It will be tried again on the next sync.")
            }
        }
    }

    /// A folder name that is a project id as the app writes it.
    private static func projectID(_ name: String) -> UUID? {
        guard let id = UUID(uuidString: name), id.uuidString == name else { return nil }
        return id
    }

    private func localVersion(_ id: UUID) -> ProjectVersion? {
        guard let data = try? Data(contentsOf: engine.store.projectFile(id)), let version = ProjectVersion(data), version.project.id == id else { return nil }
        return version
    }

    private func homeProject(_ id: UUID) -> HomeProject {
        guard let data = try? Coordinated.read(engine.projectFile(id)) else { return .unreadable }
        // A file from a newer format would load, but the keys this version does not know would be lost when it
        // is written again, so it is told apart before it is decoded as a project.
        struct Header: Decodable {
            var formatVersion: Int?
            var title: String?
        }
        if let header = try? JSONDecoder().decode(Header.self, from: data), let format = header.formatVersion, format > StoryProject.currentFormat {
            return .newer(title: header.title)
        }
        // The folder is found by the id in its name, so a project.json that names another id is not this project.
        guard let version = ProjectVersion(data), version.project.id == id else { return .unreadable }
        return .ready(version)
    }

    private func syncProject(_ id: UUID) throws {
        let key = id.uuidString
        let mine = localVersion(id)
        let base = state.bases[key]
        let waiting = state.waiting.projects.first { $0.id == id }
        let elsewhere = removals.projects.first { $0.id == id }
        if let mine {
            current.title = mine.project.title
        }

        var theirs: ProjectVersion?
        if homeFolders.contains(id) {
            switch homeProject(id) {
            case .ready(let version):
                theirs = version
                if mine == nil {
                    current.title = version.project.title
                }
            case .newer(let title):
                let name = title ?? mine?.project.title ?? id.uuidString
                report.warnings.append("\"\(name)\" in the sync folder was saved by a newer version of the app, so it was left alone on both sides. Update the app on this device to sync it.")
                return
            case .unreadable:
                if let mine {
                    report.warnings.append("\"\(mine.project.title)\" was not synced: its folder in the sync folder, \(key) in Projects, has no project.json that can be read. That folder was left as it is.")
                } else {
                    report.warnings.append("The folder \(key) in Projects in the sync folder has no project.json that can be read, so it was skipped. Nothing in it was changed.")
                }
                return
            }
        }

        // A project that is on this device is not removed, whatever was noted: it was put back since.
        func dropWaiting() throws {
            guard let waiting else { return }
            try record { state in
                state.waiting.projects.removeAll { $0.matches(waiting) }
            }
        }
        func dropRemoval() throws {
            guard elsewhere != nil else { return }
            removals.projects.removeAll { $0.id == id }
            try saveRemovals()
        }

        switch (mine, theirs) {
        case (nil, nil):
            guard let waiting else { return }
            // The folder is already gone from the home, but devices that still have the project learn of the
            // removal only from removed.json.
            if base != nil, elsewhere == nil {
                removals.projects.append(waiting)
                try saveRemovals()
            }
            try dropWaiting()

        case (let mine?, nil):
            try dropWaiting()
            if let elsewhere {
                guard SyncEngine.later(mine.changed, than: elsewhere.date) else {
                    report.removedElsewhere.append(mine.project.title)
                    return
                }
                try dropRemoval()
            }
            try send(id, over: nil)

        case (nil, let theirs?):
            if let waiting {
                let unchanged = base.map { SyncEngine.sameMoment(theirs.changed, $0) } ?? !SyncEngine.later(theirs.changed, than: waiting.date)
                if unchanged {
                    try moveToRemoved(theirs, removal: waiting, listed: elsewhere != nil)
                    return
                }
                try dropWaiting()
            }
            try dropRemoval()
            try bring(theirs, over: nil)

        case (let mine?, let theirs?):
            try dropWaiting()
            try dropRemoval()
            if SyncEngine.sameMoment(mine.changed, theirs.changed) {
                if base.map({ !SyncEngine.sameMoment($0, theirs.changed) }) ?? true {
                    try record { $0.bases[key] = theirs.changed }
                }
            } else if let base, SyncEngine.sameMoment(mine.changed, base) {
                try bring(theirs, over: mine)
            } else if let base, SyncEngine.sameMoment(theirs.changed, base) {
                try send(id, over: theirs)
            } else {
                try keepBoth(mine: mine, theirs: theirs)
            }
        }
    }

    private func send(_ id: UUID, over theirs: ProjectVersion?) throws {
        current.action = "sent to the sync folder"
        progress?("Sending \"\(current.title)\" to the sync folder")
        let sent = try push(id, over: theirs)
        try record { $0.bases[id.uuidString] = sent.changed }
        report.pushed.append(sent.project.title)
    }

    private func bring(_ theirs: ProjectVersion, over mine: ProjectVersion?) throws {
        current.action = "brought to this device"
        progress?("Bringing \"\(theirs.project.title)\" to this device")
        try pull(theirs, over: mine)
        try record { $0.bases[theirs.project.id.uuidString] = theirs.changed }
        report.pulled.append(theirs.project.title)
    }

    private func moveToRemoved(_ theirs: ProjectVersion, removal: SyncRemoval, listed: Bool) throws {
        let id = theirs.project.id
        current.action = "moved to Removed in the sync folder"
        progress?("Moving \"\(theirs.project.title)\" to Removed in the sync folder")
        try Coordinated.createDirectory(engine.removedDirectory)
        let taken = Set(try Coordinated.names(in: engine.removedDirectory))
        let base = "\(ProjectStore.safeFileName(theirs.project.title)) \(SyncEngine.minuteStamp(removal.date))"
        var name = base
        var counter = 2
        while taken.contains(name) {
            name = "\(base) \(counter)"
            counter += 1
        }
        try Coordinated.move(engine.directory(for: id), to: engine.removedDirectory.appendingPathComponent(name, isDirectory: true))
        homeFolders.remove(id)
        if !listed {
            removals.projects.append(removal)
        }
        try saveRemovals()
        // The removal stays waiting until removed.json holds it. A run that stops before that finds the folder
        // gone the next time and lists the removal then.
        try record { state in
            state.waiting.projects.removeAll { $0.matches(removal) }
            state.bases[id.uuidString] = nil
        }
        report.movedToRemoved.append(theirs.project.title)
    }

    /// Both sides changed. The later version becomes the project on both sides. The other one stays on this device
    /// as a project of its own and is sent to the home as a new project.
    private func keepBoth(mine: ProjectVersion, theirs: ProjectVersion) throws {
        let id = mine.project.id
        let localWins = mine.changed > theirs.changed
        let other = localWins ? theirs : mine
        let copy = SyncEngine.copyID(of: id, changed: other.changed)
        current.action = "kept in both versions"
        progress?("Keeping both versions of \"\(mine.project.title)\"")

        // The copy is made before anything is written over, so the version that loses is safe first.
        if localVersion(copy) == nil {
            let stamp = SyncEngine.minuteStamp(now)
            if localWins {
                try pull(theirs, over: nil, as: (copy, "\(theirs.project.title) (copy from the sync folder, \(stamp))"))
            } else {
                try duplicate(mine, as: copy, title: "\(mine.project.title) (copy from \(engine.deviceName), \(stamp))")
            }
            localFolders.insert(copy)
        }
        if localWins {
            let sent = try push(id, over: theirs)
            try record { $0.bases[id.uuidString] = sent.changed }
            report.keptBoth.append(sent.project.title)
        } else {
            try pull(theirs, over: mine)
            try record { $0.bases[id.uuidString] = theirs.changed }
            report.keptBoth.append(theirs.project.title)
        }
        // When the home already has the copy, another device made the same one, and the copy syncs like any project.
        if !homeFolders.contains(copy) {
            let sent = try push(copy, over: nil)
            try record { $0.bases[copy.uuidString] = sent.changed }
        }
    }

    /// Copies a project on this device under a new id and title. Panels, frames, sounds and cut-outs keep their
    /// ids, because their files are named by them.
    private func duplicate(_ mine: ProjectVersion, as id: UUID, title: String) throws {
        let fm = FileManager.default
        let store = engine.store
        let staging = store.projectsDirectory.appendingPathComponent("receiving-\(id.uuidString)", isDirectory: true)
        try? fm.removeItem(at: staging)
        do {
            try fm.copyItem(at: store.directory(for: mine.project.id), to: staging)
            var copy = mine.project
            copy.id = id
            copy.title = title
            try ProjectStore.encoder.encode(copy).write(to: staging.appendingPathComponent("project.json"), options: .atomic)
            try fm.moveItem(at: staging, to: store.directory(for: id))
        } catch {
            try? fm.removeItem(at: staging)
            throw error
        }
    }

    // MARK: Copying one project

    /// Sends this device's version of a project to the home and returns the version that was sent. `theirs` is
    /// the home's version, nil when the home has no folder for the project yet.
    private func push(_ id: UUID, over theirs: ProjectVersion?) throws -> ProjectVersion {
        let folder = engine.store.directory(for: id)
        // Read again here and not taken from the comparison, so the project.json that is sent is as new as the files.
        guard let mine = localVersion(id) else { throw SyncProblem.changedHere }
        let here = try SyncRun.localFiles(in: folder).filter { !SyncEngine.ownFiles.contains($0.key) }
        var manifest = SyncManifest(updatedAt: mine.changed, files: [:])
        for path in here.keys {
            let data = try Data(contentsOf: folder.appendingPathComponent(path))
            manifest.files[path] = SyncManifest.Entry(size: data.count, sha256: SyncEngine.sha256(data))
        }
        let paths = here.keys.sorted()
        let list = try SyncEngine.encoder.encode(manifest)

        guard let theirs else {
            // Built under a name no device takes for a project, and moved into place only when complete.
            let staging = engine.projectsDirectory.appendingPathComponent("sending-\(id.uuidString)", isDirectory: true)
            do {
                // A folder of this name is what an earlier try at the same project left behind.
                try Coordinated.remove(staging)
                try Coordinated.createDirectory(staging)
                for path in paths {
                    try copy(folder.appendingPathComponent(path), to: staging.appendingPathComponent(path))
                }
                try Coordinated.write(list, to: staging.appendingPathComponent("manifest.json"))
                try Coordinated.write(mine.data, to: staging.appendingPathComponent("project.json"))
                report.filesCopied += 1
                try Coordinated.move(staging, to: engine.directory(for: id))
            } catch {
                try? Coordinated.remove(staging)
                throw error
            }
            homeFolders.insert(id)
            return mine
        }

        let target = engine.directory(for: id)
        // The home's manifest is believed only when it was written for the project.json that is there, or for the
        // version being sent now: that one is left by a push of this version that stopped before project.json.
        var old: SyncManifest?
        if let data = try? Coordinated.read(engine.manifestFile(id)), let read = try? ProjectStore.decoder.decode(SyncManifest.self, from: data),
           SyncEngine.sameMoment(read.updatedAt, theirs.changed) || SyncEngine.sameMoment(read.updatedAt, mine.changed) {
            old = read
        }
        let there = try Coordinated.files(under: target)
        for path in paths {
            let source = folder.appendingPathComponent(path)
            let entry = manifest.files[path]
            if let listed = there[path] {
                if let old {
                    if old.files[path] == entry, listed.size == nil || listed.size == entry?.size { continue }
                } else if listed.size == entry?.size, let theirData = try? Coordinated.read(target.appendingPathComponent(path)), let myData = try? Data(contentsOf: source), theirData == myData {
                    continue
                }
            }
            try copy(source, to: target.appendingPathComponent(path))
        }
        for path in there.keys where here[path] == nil && !SyncEngine.ownFiles.contains(path) {
            try Coordinated.remove(target.appendingPathComponent(path))
        }
        for emptied in SyncRun.emptiedFolders(before: Array(there.keys), after: paths) {
            try? Coordinated.remove(target.appendingPathComponent(emptied, isDirectory: true))
        }
        try Coordinated.write(list, to: engine.manifestFile(id))
        // project.json goes last: a device that reads the home half way through still sees the old project.
        try Coordinated.write(mine.data, to: engine.projectFile(id))
        report.filesCopied += 1
        return mine
    }

    /// Brings the home's version of a project to this device. `mine` is this device's version as it was compared,
    /// nil when the device has none. With `copy`, the project arrives under another id and title and nothing that
    /// is on the device is touched.
    private func pull(_ theirs: ProjectVersion, over mine: ProjectVersion?, as copy: (id: UUID, title: String)? = nil) throws {
        let fm = FileManager.default
        let store = engine.store
        let source = engine.directory(for: theirs.project.id)
        let id = copy?.id ?? theirs.project.id
        let target = store.directory(for: id)

        let manifest = try usableManifest(for: theirs)
        // A folder someone copied into the home by hand has no manifest: its files are listed and compared byte for byte.
        let listed = manifest == nil ? try Coordinated.files(under: source) : [:]
        let paths = (manifest.map { Array($0.files.keys) } ?? Array(listed.keys)).filter { !SyncEngine.ownFiles.contains($0) }.sorted()
        let existing = fm.fileExists(atPath: target.path)
        // A folder without a project.json that can be read may hold drawings nothing lists any more. Bringing the
        // project in would write over them or remove them.
        if existing, mine == nil { throw SyncProblem.unreadableHere(folder: id.uuidString) }
        let here = existing ? try SyncRun.localFiles(in: target) : [:]

        var json = theirs.data
        if let copy {
            var project = theirs.project
            project.id = copy.id
            project.title = copy.title
            json = try ProjectStore.encoder.encode(project)
        }

        // Everything is fetched into a folder `list()` skips first. A new project gets its name only once it is
        // complete, and a project that is already here is touched only after every file has arrived.
        let staging = store.projectsDirectory.appendingPathComponent("receiving-\(id.uuidString)", isDirectory: true)
        try? fm.removeItem(at: staging)
        do {
            try fm.createDirectory(at: staging, withIntermediateDirectories: true)
            var fetched: [String] = []
            for path in paths {
                let local = target.appendingPathComponent(path)
                let data: Data
                if let entry = manifest?.files[path] {
                    if here[path] == entry.size, let same = try? Data(contentsOf: local), SyncEngine.sha256(same) == entry.sha256 { continue }
                    data = try Coordinated.read(source.appendingPathComponent(path))
                    // A file that differs from its entry was replaced after the manifest was written.
                    guard data.count == entry.size, SyncEngine.sha256(data) == entry.sha256 else { throw SyncProblem.halfSent }
                } else {
                    data = try Coordinated.read(source.appendingPathComponent(path))
                    if here[path] == data.count, (try? Data(contentsOf: local)) == data { continue }
                }
                let staged = staging.appendingPathComponent(path)
                try fm.createDirectory(at: staged.deletingLastPathComponent(), withIntermediateDirectories: true)
                try data.write(to: staged)
                fetched.append(path)
                report.filesCopied += 1
            }

            if !existing {
                try json.write(to: staging.appendingPathComponent("project.json"), options: .atomic)
                // moveItem refuses a name that exists, so a project that appeared in the meantime is not written over.
                try fm.moveItem(at: staging, to: target)
            } else {
                // The app may have saved the project since the run compared it. Writing over it now would lose that.
                if let mine, (try? Data(contentsOf: store.projectFile(id))) != mine.data { throw SyncProblem.changedHere }
                for path in fetched {
                    let place = target.appendingPathComponent(path)
                    try fm.createDirectory(at: place.deletingLastPathComponent(), withIntermediateDirectories: true)
                    if fm.fileExists(atPath: place.path) {
                        try fm.removeItem(at: place)
                    }
                    try fm.moveItem(at: staging.appendingPathComponent(path), to: place)
                }
                let wanted = Set(paths)
                for path in here.keys where !wanted.contains(path) && !SyncEngine.ownFiles.contains(path) {
                    try fm.removeItem(at: target.appendingPathComponent(path))
                }
                for emptied in SyncRun.emptiedFolders(before: Array(here.keys), after: paths) {
                    try? fm.removeItem(at: target.appendingPathComponent(emptied, isDirectory: true))
                }
                // project.json goes last, so a pull that stops half way leaves the project as it loaded before.
                try json.write(to: store.projectFile(id), options: .atomic)
                try? fm.removeItem(at: staging)
            }
            report.filesCopied += 1
            localFolders.insert(id)
        } catch {
            try? fm.removeItem(at: staging)
            throw error
        }
    }

    /// The home's file list for a version of a project. nil when there is none that can be used.
    private func usableManifest(for theirs: ProjectVersion) throws -> SyncManifest? {
        let file = engine.manifestFile(theirs.project.id)
        guard Coordinated.exists(file), let data = try? Coordinated.read(file), let manifest = try? ProjectStore.decoder.decode(SyncManifest.self, from: data),
              manifest.files.keys.allSatisfy(SyncEngine.isPlainPath) else { return nil }
        // The manifest is written before project.json. One made for another version means the files in the folder
        // belong to that version, or to a mix of the two.
        guard SyncEngine.sameMoment(manifest.updatedAt, theirs.changed) else { throw SyncProblem.halfSent }
        return manifest
    }

    private func copy(_ source: URL, to target: URL) throws {
        try Coordinated.write(Data(contentsOf: source), to: target)
        report.filesCopied += 1
    }

    /// Every file under a folder on this device with its size, by its path inside the folder. Hidden files and
    /// folders are left out: the app makes none, so they are not the project's.
    private static func localFiles(in folder: URL) throws -> [String: Int] {
        let fm = FileManager.default
        var found: [String: Int] = [:]
        for path in try fm.subpathsOfDirectory(atPath: folder.path) where SyncEngine.isPlainPath(path) {
            let attributes = try fm.attributesOfItem(atPath: folder.appendingPathComponent(path).path)
            guard attributes[.type] as? FileAttributeType == .typeRegular else { continue }
            found[path] = (attributes[.size] as? NSNumber)?.intValue ?? 0
        }
        return found
    }

    /// The folders that held files before and hold none after, without the ones inside another of them.
    private static func emptiedFolders(before: [String], after: [String]) -> [String] {
        func folders(of paths: [String]) -> Set<String> {
            var all: Set<String> = []
            for path in paths {
                var parts = path.components(separatedBy: "/").dropLast()
                while !parts.isEmpty {
                    all.insert(parts.joined(separator: "/"))
                    parts = parts.dropLast()
                }
            }
            return all
        }
        let gone = folders(of: before).subtracting(folders(of: after))
        return gone.filter { !gone.contains(($0 as NSString).deletingLastPathComponent) }.sorted()
    }

    // MARK: Library

    /// Both libraries end up with every stamp, sound, action and character either has, less the removed ones.
    /// Their files never change after they are made, so an item is copied once, with all of them. A character's
    /// name, voice and bubble can change, and `settleCastSettings` carries those. A failure is a warning: it
    /// does not undo what the projects did.
    private func syncLibrary() {
        progress?("Checking the library")
        let theirStore = LibraryStore(root: engine.libraryDirectory)
        var theirs = LibraryIndex()
        if Coordinated.exists(theirStore.indexFile) {
            guard let data = try? Coordinated.read(theirStore.indexFile), let index = try? JSONDecoder().decode(LibraryIndex.self, from: data) else {
                report.warnings.append("The library in the sync folder cannot be read, so the library was not synced. If this stays, delete library.json from Library in the sync folder and sync again: this device then sends its own library.")
                return
            }
            theirs = index
        }
        let listedThere = theirs
        var mine = engine.library.load()
        var listedHere = mine
        var leftovers: [URL] = []
        var stampsSent = 0
        var soundsSent = 0
        var actionsSent = 0
        var castSent = 0
        var castTaken = 0
        var castGiven = 0

        func persist() throws {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            // Each index is written after its files, so it never lists a file that is not there.
            if theirs != listedThere {
                try Coordinated.write(encoder.encode(theirs), to: theirStore.indexFile)
            }
            if mine != listedHere {
                try engine.library.save(mine)
            }
            for file in leftovers {
                try? Coordinated.remove(file)
            }
            report.stampsAdded = mine.stamps.count - listedHere.stamps.count
            report.soundsAdded = mine.sounds.count - listedHere.sounds.count
            report.actionsAdded = mine.actions.count - listedHere.actions.count
            report.castAdded = mine.cast.count - listedHere.cast.count
            report.stampsSent = stampsSent
            report.soundsSent = soundsSent
            report.actionsSent = actionsSent
            report.castSent = castSent
            report.castUpdated = castTaken
            report.castUpdatesSent = castGiven
        }

        do {
            try passOnLibraryRemovals(mine)
            let goneStamps = Set(removals.stamps.map(\.id))
            let goneSounds = Set(removals.sounds.map(\.id))
            let goneActions = Set(removals.actions.map(\.id))
            let goneCast = Set(removals.cast.map(\.id))
            // Taking an item out of the library loses nothing in a project: a panel that used a stamp has its own
            // copy of the drawing, and a panel an action or a character was laid over has its own copy of the pictures.
            for stamp in mine.stamps where goneStamps.contains(stamp.id) {
                try engine.library.removeStamp(stamp.id)
                report.stampsRemoved += 1
            }
            for sound in mine.sounds where goneSounds.contains(sound.id) {
                try engine.library.removeSound(sound.id)
                report.soundsRemoved += 1
            }
            for action in mine.actions where goneActions.contains(action.id) {
                try engine.library.removeAction(action.id)
                report.actionsRemoved += 1
            }
            for member in mine.cast where goneCast.contains(member.id) {
                try engine.library.removeCast(member.id)
                report.castRemoved += 1
            }
            mine = engine.library.load()
            listedHere = mine
            for stamp in theirs.stamps where goneStamps.contains(stamp.id) {
                leftovers += [theirStore.stampDrawingURL(stamp.id), theirStore.stampImageURL(stamp.id)]
            }
            for sound in theirs.sounds where goneSounds.contains(sound.id) {
                leftovers.append(theirStore.soundURL(sound.id))
            }
            for action in theirs.actions where goneActions.contains(action.id) {
                leftovers.append(theirStore.actionDirectory(action.id))
            }
            for member in theirs.cast where goneCast.contains(member.id) {
                leftovers += [theirStore.castImageURL(member.id), theirStore.castOpenURL(member.id), theirStore.castShutURL(member.id)]
            }
            theirs.stamps.removeAll { goneStamps.contains($0.id) }
            theirs.sounds.removeAll { goneSounds.contains($0.id) }
            theirs.actions.removeAll { goneActions.contains($0.id) }
            theirs.cast.removeAll { goneCast.contains($0.id) }

            // Before the files: the settings live in the two indexes alone, so they still arrive when a copy fails.
            settleCastSettings(&mine.cast, with: &theirs.cast, taken: &castTaken, given: &castGiven)
            try exchange(&mine.stamps, with: &theirs.stamps, sent: &stampsSent, in: theirStore) { [$0.stampDrawingURL($1.id), $0.stampImageURL($1.id)] }
            try exchange(&mine.sounds, with: &theirs.sounds, sent: &soundsSent, in: theirStore) { [$0.soundURL($1.id)] }
            try exchange(&mine.actions, with: &theirs.actions, sent: &actionsSent, in: theirStore) { $0.actionFiles($1) }
            try exchange(&mine.cast, with: &theirs.cast, sent: &castSent, in: theirStore) { $0.castFiles($1) }
            try persist()
        } catch SyncError.cannotSaveRecord {
            report.warnings.append("The library was not synced, because this device's own record of the sync cannot be saved. Free some space on this device, then sync again.")
        } catch {
            // What was copied in full before the failure is listed, so neither library holds files its index does not know.
            try? persist()
            report.warnings.append("Not everything in the library could be synced: \(error.localizedDescription) The rest will be tried again on the next sync.")
        }
    }

    /// A removal that waits on this device goes into removed.json. From there every device, this one included,
    /// takes the item out of the home's library and out of its own.
    private func passOnLibraryRemovals(_ mine: LibraryIndex) throws {
        let waiting = state.waiting
        let here: [Set<UUID>] = [Set(mine.stamps.map(\.id)), Set(mine.sounds.map(\.id)), Set(mine.actions.map(\.id)), Set(mine.cast.map(\.id))]
        let lists = Array(zip(SyncRemovals.libraryLists, here))
        guard lists.contains(where: { !waiting[keyPath: $0.0].isEmpty }) else { return }
        var listed = false
        for (list, present) in lists {
            // An item that is in this device's library again was put back after the removal, so it stays.
            let new = waiting[keyPath: list].filter { removal in !present.contains(removal.id) && !removals[keyPath: list].contains { $0.id == removal.id } }
            removals[keyPath: list] += new
            listed = listed || !new.isEmpty
        }
        if listed {
            try saveRemovals()
        }
        try record { state in
            for list in SyncRemovals.libraryLists {
                state.waiting[keyPath: list].removeAll { removal in waiting[keyPath: list].contains { $0.matches(removal) } }
            }
        }
    }

    /// A character's pictures never change, but its name, voice and bubble can (`LibraryStore.updateCast`).
    /// Where the two sides differ in those, the side with the later change date gives them to the other. A
    /// character never changed counts as earliest. With the same date on both sides the home's settings stay,
    /// so that every device ends on the same ones. Only the settings and their date go across: which pictures a
    /// character has is left as each side lists it, so no picture is lost and none is listed without its file.
    /// Unlike a project's changes this goes by the devices' clocks. A clock that is wrong can cost a name or a
    /// choice of voice or bubble, never a drawing.
    private func settleCastSettings(_ here: inout [CastMember], with there: inout [CastMember], taken: inout Int, given: inout Int) {
        for index in here.indices {
            guard let at = there.firstIndex(where: { $0.id == here[index].id }) else { continue }
            let mine = here[index]
            let theirs = there[at]
            if mine.withSettings(of: theirs) == mine { continue }
            if let changed = mine.changedAt, theirs.changedAt.map({ SyncEngine.later(changed, than: $0) }) ?? true {
                there[at] = theirs.withSettings(of: mine)
                given += 1
            } else {
                here[index] = mine.withSettings(of: theirs)
                taken += 1
            }
        }
    }

    /// Sends what only this device has and fetches what only the home has, each item with its files. An item
    /// whose files are missing on the side that lists it, or that has no files to list, is left out.
    private func exchange<Item: Identifiable>(_ here: inout [Item], with there: inout [Item], sent: inout Int, in theirStore: LibraryStore, files: (LibraryStore, Item) -> [URL]) throws where Item.ID == UUID {
        let fm = FileManager.default
        let incoming = there.filter { item in !here.contains { $0.id == item.id } }
        let outgoing = here.filter { item in !there.contains { $0.id == item.id } }
        for item in outgoing {
            let sources = files(engine.library, item)
            guard !sources.isEmpty, sources.allSatisfy({ fm.fileExists(atPath: $0.path) }) else { continue }
            for (source, target) in zip(sources, files(theirStore, item)) {
                try copy(source, to: target)
            }
            there.append(item)
            sent += 1
        }
        for item in incoming {
            let sources = files(theirStore, item)
            guard !sources.isEmpty, sources.allSatisfy({ Coordinated.exists($0) }) else { continue }
            let targets = files(engine.library, item)
            do {
                for (source, target) in zip(sources, targets) {
                    let data = try Coordinated.read(source)
                    try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
                    try data.write(to: target, options: .atomic)
                    report.filesCopied += 1
                }
            } catch {
                // The index does not list the item yet, so a file left here would belong to nothing.
                for target in targets {
                    try? fm.removeItem(at: target)
                }
                throw error
            }
            here.append(item)
        }
    }
}
