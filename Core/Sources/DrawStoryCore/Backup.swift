import Foundation

public enum BackupError: Error, LocalizedError, Equatable {
    case notSaved(title: String)
    case insideProject
    case noProjectFile(folder: String)
    case unreadable(folder: String)
    case newerFormat(folder: String)

    public var errorDescription: String? {
        switch self {
        case .notSaved(let title): return "\"\(title)\" has no saved files yet, so there is nothing to back up. Change something in it so it is saved, then try again."
        case .insideProject: return "A backup cannot be kept inside the project's own folder. Choose a folder somewhere else."
        case .noProjectFile(let folder): return "\"\(folder)\" is not a project backup: it has no project.json. Choose the backup folder itself, the one that holds project.json."
        case .unreadable(let folder): return "The project.json in \"\(folder)\" cannot be read. The backup may be damaged or incomplete. Try another copy of it."
        case .newerFormat(let folder): return "\"\(folder)\" was made by a newer version of the app. Update the app, then restore it again."
        }
    }
}

/// A backup is the project's folder copied as it is: plain files that can be read without the app. Both folders may
/// lie outside `root`. On iPad the caller opens a folder picked in Files for access first
/// (`startAccessingSecurityScopedResource`).
public extension ProjectStore {
    /// Copies everything the project keeps on disk into a new folder inside `directory` and returns that folder:
    /// "Title backup 2026-12-22 14.40", then "... 14.40 2". The copy holds what was last saved, so save first.
    func writeBackup(of project: StoryProject, into directory: URL, date: Date = Date()) throws -> URL {
        let fm = FileManager.default
        let source = self.directory(for: project.id)
        guard fm.fileExists(atPath: projectFile(project.id).path) else { throw BackupError.notSaved(title: project.title) }
        guard !BackupFolder.lies(directory, inside: source) else { throw BackupError.insideProject }
        let backup = BackupFolder.unused(named: ProjectStore.safeFileName(project.title), in: directory, date: date)
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        do {
            try fm.copyItem(at: source, to: backup)
        } catch {
            // A folder that was copied only in part would pass for a backup, so it does not stay.
            try? fm.removeItem(at: backup)
            throw error
        }
        return backup
    }

    /// Copies a backup folder in as a project and returns it. When this store already has a project with the same
    /// id, that project is left alone and the copy gets a new id, " (restored)" after its title and the current time
    /// as its change date. Panels, frames, sounds and cut-outs keep their ids, because their files are named by them.
    func restoreBackup(from folder: URL) throws -> StoryProject {
        let fm = FileManager.default
        let name = folder.lastPathComponent
        let file = folder.appendingPathComponent("project.json")
        guard fm.fileExists(atPath: file.path) else { throw BackupError.noProjectFile(folder: name) }
        guard let data = try? Data(contentsOf: file) else { throw BackupError.unreadable(folder: name) }
        // A file from a newer format would load, but the keys this version does not know would be lost on the next save.
        struct Version: Decodable { var formatVersion: Int? }
        if let format = (try? JSONDecoder().decode(Version.self, from: data))?.formatVersion, format > StoryProject.currentFormat {
            throw BackupError.newerFormat(folder: name)
        }
        guard var project = try? ProjectStore.decoder.decode(StoryProject.self, from: data) else {
            throw BackupError.unreadable(folder: name)
        }

        let taken = fm.fileExists(atPath: directory(for: project.id).path)
        if taken {
            project.id = UUID()
            project.title += " (restored)"
            project.updatedAt = Date()
        }
        try fm.createDirectory(at: projectsDirectory, withIntermediateDirectories: true)
        // The copy is made under a name `list()` skips and gets the project's name only once it is complete,
        // so a restore that stops half way never shows up as a project.
        let staging = projectsDirectory.appendingPathComponent("restoring-\(UUID().uuidString)", isDirectory: true)
        do {
            try fm.copyItem(at: folder, to: staging)
            if taken {
                try ProjectStore.encoder.encode(project).write(to: staging.appendingPathComponent("project.json"), options: .atomic)
            }
            // moveItem refuses a name that exists, so a project that appeared in the meantime is not overwritten.
            try fm.moveItem(at: staging, to: directory(for: project.id))
        } catch {
            try? fm.removeItem(at: staging)
            throw error
        }
        return try load(project.id)
    }
}

public enum LibraryBackupError: Error, LocalizedError, Equatable {
    case insideLibrary
    case noLibraryFile(folder: String)
    case unreadable(folder: String)

    public var errorDescription: String? {
        switch self {
        case .insideLibrary: return "A backup cannot be kept inside the library's own folder. Choose a folder somewhere else."
        case .noLibraryFile(let folder): return "\"\(folder)\" is not a library backup: it has no library.json. Choose the backup folder itself, the one that holds library.json."
        case .unreadable(let folder): return "The library.json in \"\(folder)\" cannot be read. The backup may be damaged or incomplete. Try another copy of it."
        }
    }
}

/// How many stamps and sounds `mergeBackup` brought into the library.
public struct LibraryMergeResult: Equatable, Sendable {
    public let stampsAdded: Int
    public let soundsAdded: Int
    public let actionsAdded: Int
    public let castAdded: Int

    public init(stampsAdded: Int, soundsAdded: Int, actionsAdded: Int = 0, castAdded: Int = 0) {
        self.stampsAdded = stampsAdded
        self.soundsAdded = soundsAdded
        self.actionsAdded = actionsAdded
        self.castAdded = castAdded
    }

    public var total: Int { stampsAdded + soundsAdded + actionsAdded + castAdded }
}

/// The library is shared by every project, so no project backup holds it. Its own backup is the Library folder
/// copied as it is. As with a project backup, the other folder may lie outside `root`, and on iPad the caller opens
/// a folder picked in Files for access first.
public extension LibraryStore {
    /// True for a folder that holds a library.json and no project.json. A person picks one folder to restore from,
    /// and this tells a library backup from a project backup.
    static func isLibraryBackup(_ folder: URL) -> Bool {
        let fm = FileManager.default
        return fm.fileExists(atPath: folder.appendingPathComponent("library.json").path) && !fm.fileExists(atPath: folder.appendingPathComponent("project.json").path)
    }

    /// Copies the whole library into a new folder inside `directory` and returns that folder:
    /// "DrawStory library backup 2026-12-22 14.40", then "... 14.40 2". A library that holds nothing yet gives a
    /// folder with a library.json that lists nothing.
    func writeBackup(into directory: URL, date: Date = Date()) throws -> URL {
        let fm = FileManager.default
        guard !BackupFolder.lies(directory, inside: root) else { throw LibraryBackupError.insideLibrary }
        let backup = BackupFolder.unused(named: "DrawStory library", in: directory, date: date)
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        do {
            if fm.fileExists(atPath: root.path) {
                try fm.copyItem(at: root, to: backup)
            }
            // A library nobody has added to has no library.json, and without one the folder would not pass for a library backup.
            let copy = LibraryStore(root: backup)
            if !fm.fileExists(atPath: copy.indexFile.path) {
                try copy.save(LibraryIndex())
            }
        } catch {
            try? fm.removeItem(at: backup)
            throw error
        }
        return backup
    }

    /// Brings in every stamp and sound of a backup that this library does not have yet, by id, with its files.
    /// What the library already has is left as it is, also when the backup's copy differs. A stamp or sound whose
    /// files are not in the backup is left out and not counted.
    func mergeBackup(from folder: URL) throws -> LibraryMergeResult {
        let name = folder.lastPathComponent
        let backup = LibraryStore(root: folder)
        guard FileManager.default.fileExists(atPath: backup.indexFile.path) else { throw LibraryBackupError.noLibraryFile(folder: name) }
        guard let data = try? Data(contentsOf: backup.indexFile), let theirs = try? JSONDecoder().decode(LibraryIndex.self, from: data) else {
            throw LibraryBackupError.unreadable(folder: name)
        }
        let before = load()
        var index = before
        do {
            for stamp in theirs.stamps where !index.stamps.contains(where: { $0.id == stamp.id }) {
                if try copyIn([(backup.stampDrawingURL(stamp.id), stampDrawingURL(stamp.id)), (backup.stampImageURL(stamp.id), stampImageURL(stamp.id))]) {
                    index.stamps.append(stamp)
                }
            }
            for sound in theirs.sounds where !index.sounds.contains(where: { $0.id == sound.id }) {
                if try copyIn([(backup.soundURL(sound.id), soundURL(sound.id))]) {
                    index.sounds.append(sound)
                }
            }
            for action in theirs.actions where !index.actions.contains(where: { $0.id == action.id }) {
                if try copyIn(zip(backup.actionFiles(action), actionFiles(action)).map { ($0, $1) }) {
                    index.actions.append(action)
                }
            }
            for member in theirs.cast where !index.cast.contains(where: { $0.id == member.id }) {
                if try copyIn(zip(backup.castFiles(member), castFiles(member)).map { ($0, $1) }) {
                    index.cast.append(member)
                }
            }
        } catch {
            // What was copied in full before the failure is listed, so the library never holds files its index does not know.
            if index != before { try? save(index) }
            throw error
        }
        if index != before { try save(index) }
        return LibraryMergeResult(stampsAdded: index.stamps.count - before.stamps.count, soundsAdded: index.sounds.count - before.sounds.count,
                                  actionsAdded: index.actions.count - before.actions.count, castAdded: index.cast.count - before.cast.count)
    }

    /// Copies the files of one stamp or sound in. Returns false and copies nothing when the backup lacks one of
    /// them, or when there are none: `actionFiles` lists nothing for an action whose count of pictures is wrong.
    private func copyIn(_ files: [(from: URL, to: URL)]) throws -> Bool {
        let fm = FileManager.default
        guard !files.isEmpty, files.allSatisfy({ fm.fileExists(atPath: $0.from.path) }) else { return false }
        do {
            for file in files {
                try fm.createDirectory(at: file.to.deletingLastPathComponent(), withIntermediateDirectories: true)
                // The index does not list this id, so a file already here was left by a merge that stopped half way.
                // copyItem refuses a name that exists.
                try? fm.removeItem(at: file.to)
                try fm.copyItem(at: file.from, to: file.to)
            }
        } catch {
            for file in files {
                try? fm.removeItem(at: file.to)
            }
            throw error
        }
        return true
    }
}

/// What the project backup and the library backup share.
private enum BackupFolder {
    /// True when `directory` is `folder` or lies inside it. Copying a folder into itself nests copy inside copy
    /// until the path is too long, and that leftover could not always be removed again.
    static func lies(_ directory: URL, inside folder: URL) -> Bool {
        let fm = FileManager.default
        // Only the part of `directory` that exists is compared, because links can only be resolved for folders that exist.
        var existing = directory
        while !fm.fileExists(atPath: existing.path), existing.pathComponents.count > 1 {
            existing = existing.deletingLastPathComponent()
        }
        let target = existing.resolvingSymlinksInPath().path
        let own = folder.resolvingSymlinksInPath().path
        return target == own || target.hasPrefix(own + "/")
    }

    /// A folder in `directory` that does not exist yet: "<name> backup 2026-12-22 14.40", then "... 14.40 2".
    static func unused(named name: String, in directory: URL, date: Date) -> URL {
        // The same date format as `exportURL`, so a backup and a video made in the same minute carry the same stamp.
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH.mm"
        let base = "\(name) backup \(formatter.string(from: date))"
        var backup = directory.appendingPathComponent(base, isDirectory: true)
        var counter = 2
        while FileManager.default.fileExists(atPath: backup.path) {
            backup = directory.appendingPathComponent("\(base) \(counter)", isDirectory: true)
            counter += 1
        }
        return backup
    }
}
