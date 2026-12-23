import Foundation

/// A deleted panel, frame or voice take that can still be put back.
public struct TrashEntry: Codable, Identifiable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable {
        case panel, frame, voice
    }

    public var id: UUID
    /// When it was deleted.
    public var date: Date
    public var kind: Kind
    /// What the app shows for it, in the caller's words: "Panel 2.3" or "Panel 2.3, frame 2".
    public var label: String
    /// The position it had, counted from 0: among the project's panels, or among its panel's frames.
    public var index: Int
    /// The whole panel as it was. Only for a panel.
    public var panel: Panel?
    /// The frame as it was. Only for a frame.
    public var frame: PanelFrame?
    /// The panel the frame or the voice belonged to. Only for a frame and a voice.
    public var panelID: UUID?
    /// How long the take was, in seconds. Only for a voice.
    public var voiceDuration: Double?

    public init(id: UUID = UUID(), date: Date = Date(), kind: Kind, label: String, index: Int, panel: Panel? = nil, frame: PanelFrame? = nil, panelID: UUID? = nil, voiceDuration: Double? = nil) {
        self.id = id
        self.date = date
        self.kind = kind
        self.label = label
        self.index = index
        self.panel = panel
        self.frame = frame
        self.panelID = panelID
        self.voiceDuration = voiceDuration
    }
}

public enum TrashError: Error, LocalizedError, Equatable {
    case notInTrash(label: String)

    public var errorDescription: String? {
        switch self {
        case .notInTrash(let label): return "\"\(label)\" is no longer in the trash, so it cannot be put back. It was put back or removed earlier. Close the trash and open it again to see what it holds now."
        }
    }
}

/// The trash keeps the files of deleted panels and frames inside the project's folder, so they can be put back:
///
///     Projects/<project id>/trash/<entry id>/entry.json
///     Projects/<project id>/trash/<entry id>/panels/...   the files, under the paths they had in the project's folder
///
/// It only moves files. Taking the panel or frame out of the project, putting it back in and saving stay with the caller.
public extension ProjectStore {
    func trashDirectory(_ project: UUID) -> URL {
        directory(for: project).appendingPathComponent("trash", isDirectory: true)
    }

    func trashDirectory(project: UUID, entry: UUID) -> URL {
        trashDirectory(project).appendingPathComponent(entry.uuidString, isDirectory: true)
    }

    /// Moves everything the panel keeps on disk into a new trash entry and returns that entry. `index` is the
    /// panel's position in the project's panels. Files that do not exist are skipped.
    @discardableResult
    func moveToTrash(panel: Panel, index: Int, label: String, project: UUID, date: Date = Date()) throws -> TrashEntry {
        let entry = TrashEntry(date: date, kind: .panel, label: label, index: index, panel: panel)
        return try moveToTrash(panelFiles(project: project, panel: panel), as: entry, project: project)
    }

    /// Moves the frame's drawing, picture, photo and earlier versions into a new trash entry and returns that entry.
    /// `index` is the frame's position in its panel's frames. The panel's voice take stays where it is, also when
    /// the frame has the panel's id.
    @discardableResult
    func moveToTrash(frame: PanelFrame, of panel: UUID, index: Int, label: String, project: UUID, date: Date = Date()) throws -> TrashEntry {
        let entry = TrashEntry(date: date, kind: .frame, label: label, index: index, frame: frame, panelID: panel)
        return try moveToTrash(frameFiles(project: project, frame: frame.id), as: entry, project: project)
    }

    /// Moves a panel's voice take into a new trash entry and returns that entry. `index` is the panel's position in
    /// the project's panels. The panel and everything else it keeps stay where they are.
    @discardableResult
    func moveToTrash(voiceOf panel: UUID, duration: Double, index: Int, label: String, project: UUID, date: Date = Date()) throws -> TrashEntry {
        let entry = TrashEntry(date: date, kind: .voice, label: label, index: index, panelID: panel, voiceDuration: duration)
        return try moveToTrash([voiceURL(project: project, panel: panel)], as: entry, project: project)
    }

    /// What is in the project's trash, newest first. A folder whose entry.json is missing or cannot be read is
    /// skipped. Its files stay on disk until the trash is emptied.
    func trash(project: UUID) -> [TrashEntry] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: trashDirectory(project).path)) ?? []
        return names
            .compactMap { name -> TrashEntry? in
                guard let id = UUID(uuidString: name), let data = try? Data(contentsOf: entryFile(project: project, entry: id)), let entry = try? ProjectStore.decoder.decode(TrashEntry.self, from: data) else { return nil }
                // The folder is found by the entry's id, so an entry.json that names another id could not be put back or removed.
                return entry.id == id ? entry : nil
            }
            .sorted { ($0.date, $0.id.uuidString) > ($1.date, $1.id.uuidString) }
    }

    /// Moves the entry's files back to where they were and removes the entry. A file that is already at its old
    /// place is kept as it is, and the copy in the trash is dropped with the entry.
    func restoreFiles(of entry: TrashEntry, project: UUID) throws {
        let fm = FileManager.default
        let folder = trashDirectory(project: project, entry: entry.id)
        guard fm.fileExists(atPath: folder.path) else { throw TrashError.notInTrash(label: entry.label) }
        // The folder is walked and not rebuilt from the entry, so a file is put back even when a later version of
        // the app trashed a kind of file this version does not know.
        for path in try fm.subpathsOfDirectory(atPath: folder.path) where path != "entry.json" {
            let source = folder.appendingPathComponent(path)
            let target = directory(for: project).appendingPathComponent(path)
            var isDirectory: ObjCBool = false
            guard fm.fileExists(atPath: source.path, isDirectory: &isDirectory), !isDirectory.boolValue, !fm.fileExists(atPath: target.path) else { continue }
            try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            try fm.moveItem(at: source, to: target)
        }
        try fm.removeItem(at: folder)
    }

    /// Removes everything in the project's trash for good, also folders that `trash(project:)` skips.
    func emptyTrash(project: UUID) throws {
        let folder = trashDirectory(project)
        if FileManager.default.fileExists(atPath: folder.path) {
            try FileManager.default.removeItem(at: folder)
        }
    }

    /// Removes for good every entry after the newest `keep`, and every entry deleted more than `olderThanDays` days
    /// before `now`. An entry that cannot be removed stays until the next time.
    func pruneTrash(project: UUID, keep: Int = 20, olderThanDays: Int = 30, now: Date = Date()) {
        let oldest = now.addingTimeInterval(-Double(olderThanDays) * 86_400)
        for (position, entry) in trash(project: project).enumerated() where position >= max(0, keep) || entry.date < oldest {
            try? FileManager.default.removeItem(at: trashDirectory(project: project, entry: entry.id))
        }
    }

    private func entryFile(project: UUID, entry: UUID) -> URL {
        trashDirectory(project: project, entry: entry).appendingPathComponent("entry.json")
    }

    private func moveToTrash(_ files: [URL], as entry: TrashEntry, project: UUID) throws -> TrashEntry {
        let fm = FileManager.default
        let home = directory(for: project)
        let folder = trashDirectory(project: project, entry: entry.id)
        var moved: [(from: URL, to: URL)] = []
        do {
            try fm.createDirectory(at: folder, withIntermediateDirectories: true)
            // entry.json is written before any file moves, so whatever reaches the trash can be listed and put
            // back, even when the app stops half way.
            let data = try ProjectStore.encoder.encode(entry)
            try data.write(to: entryFile(project: project, entry: entry.id), options: .atomic)
            // Dates lose everything after the millisecond on disk. The entry is returned as it reads back, so it
            // equals the one `trash(project:)` lists.
            let written = try ProjectStore.decoder.decode(TrashEntry.self, from: data)
            for file in files where fm.fileExists(atPath: file.path) {
                // Every file lies under the project's folder, so what follows that folder's path is its path inside it.
                let target = folder.appendingPathComponent(String(file.path.dropFirst(home.path.count + 1)))
                try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
                try fm.moveItem(at: file, to: target)
                moved.append((file, target))
            }
            return written
        } catch {
            // A panel with half its files in the trash would show up with pictures missing, so a failed move puts back what it took.
            var allBack = true
            for pair in moved.reversed() {
                do {
                    try fm.moveItem(at: pair.to, to: pair.from)
                } catch {
                    allBack = false
                }
            }
            // A file that could not go back stays in the entry, where it is still listed and can be put back later.
            // Removing the folder would delete it for good.
            if allBack {
                try? fm.removeItem(at: folder)
            }
            throw error
        }
    }
}
