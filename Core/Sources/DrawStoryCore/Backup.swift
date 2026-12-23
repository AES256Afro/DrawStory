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
        // Copying a folder into itself nests copy inside copy until the path is too long, and that leftover could not
        // always be removed again. Only the part of `directory` that exists is compared, because links can only be
        // resolved for folders that exist.
        var existing = directory
        while !fm.fileExists(atPath: existing.path), existing.pathComponents.count > 1 {
            existing = existing.deletingLastPathComponent()
        }
        let target = existing.resolvingSymlinksInPath().path
        let own = source.resolvingSymlinksInPath().path
        guard target != own, !target.hasPrefix(own + "/") else { throw BackupError.insideProject }
        // The same date format as `exportURL`, so a backup and a video made in the same minute carry the same stamp.
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH.mm"
        let base = "\(ProjectStore.safeFileName(project.title)) backup \(formatter.string(from: date))"
        var backup = directory.appendingPathComponent(base, isDirectory: true)
        var counter = 2
        while fm.fileExists(atPath: backup.path) {
            backup = directory.appendingPathComponent("\(base) \(counter)", isDirectory: true)
            counter += 1
        }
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
