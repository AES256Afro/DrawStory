import DrawStoryCore
import Foundation
import Observation
import UIKit

/// Keeps this device's projects and library the same as one folder picked in Files: a folder in iCloud Drive,
/// in another app's storage, or on a server.
@Observable @MainActor
final class SyncModel {
    enum Status: Equatable {
        /// No folder is picked.
        case off
        case idle
        case running(String)
        case failed(String)
    }

    private(set) var status: Status = .off
    /// The picked folder's name, for the settings.
    private(set) var folderName: String?
    private(set) var lastRun: Date?
    /// What the last run did, in a sentence or two.
    private(set) var lastSummary: String?
    private(set) var warnings: [String] = []

    /// Called after a run brought something to this device, so the lists on screen can be read again.
    @ObservationIgnored var onChange: (() -> Void)?

    @ObservationIgnored private let store: ProjectStore
    @ObservationIgnored private let library: LibraryStore
    @ObservationIgnored private let stateFile: URL
    /// A run was asked for while one was going. It starts when that one ends, so the change that asked for it is not missed.
    @ObservationIgnored private var again = false
    @ObservationIgnored private var lastStart = Date.distantPast
    /// Removals noted while a run is going. The run writes this device's record when it ends and would write
    /// over a removal noted in between, so these wait until then.
    @ObservationIgnored private var waitingNotes: [() -> Void] = []

    private static let bookmarkKey = "sync.bookmark"
    private static let nameKey = "sync.folderName"

    /// True while a folder is picked, also when the last run failed.
    var isOn: Bool {
        folderName != nil
    }

    var isRunning: Bool {
        if case .running = status { return true }
        return false
    }

    init(store: ProjectStore, library: LibraryStore) {
        self.store = store
        self.library = library
        // The record of what was last the same on both sides belongs to this device alone, so it is kept
        // out of Documents, where Files and backups would see it.
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
        stateFile = support.appendingPathComponent("sync-state.json")
        if UserDefaults.standard.data(forKey: Self.bookmarkKey) != nil {
            folderName = UserDefaults.standard.string(forKey: Self.nameKey) ?? "the chosen folder"
            status = .idle
            lastRun = SyncEngine.lastRun(stateFile: stateFile)
        }
    }

    /// Remembers the folder picked in Files and runs for the first time.
    func choose(_ folder: URL) {
        let scoped = folder.startAccessingSecurityScopedResource()
        defer { if scoped { folder.stopAccessingSecurityScopedResource() } }
        do {
            // Access to a folder picked in Files ends with the app. The bookmark is what brings it back at the next launch.
            let bookmark = try folder.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
            UserDefaults.standard.set(bookmark, forKey: Self.bookmarkKey)
            // The name Files shows. The top of "On My iPad" is a folder with another name on disk.
            let name = (try? folder.resourceValues(forKeys: [.localizedNameKey]))?.localizedName ?? folder.lastPathComponent
            UserDefaults.standard.set(name, forKey: Self.nameKey)
            folderName = name
            status = .idle
            lastSummary = nil
            warnings = []
            syncNow()
        } catch {
            status = .failed("That folder cannot be kept for later: \(error.localizedDescription) Choose another folder.")
        }
    }

    /// Forgets the folder. What is in it, and what is on this device, stays as it is.
    func stop() {
        UserDefaults.standard.removeObject(forKey: Self.bookmarkKey)
        UserDefaults.standard.removeObject(forKey: Self.nameKey)
        folderName = nil
        lastSummary = nil
        warnings = []
        again = false
        waitingNotes = []
        status = .off
        // The record says what this device and that folder last agreed on. It means nothing for another folder.
        try? FileManager.default.removeItem(at: stateFile)
        lastRun = nil
    }

    func noteRemoved(project: UUID) {
        let date = Date()
        let stateFile = stateFile
        note { try? SyncEngine.noteRemoved(project: project, date: date, stateFile: stateFile) }
    }

    func noteRemoved(stamp: UUID) {
        let date = Date()
        let stateFile = stateFile
        note { try? SyncEngine.noteRemoved(stamp: stamp, date: date, stateFile: stateFile) }
    }

    func noteRemoved(sound: UUID) {
        let date = Date()
        let stateFile = stateFile
        note { try? SyncEngine.noteRemoved(sound: sound, date: date, stateFile: stateFile) }
    }

    func noteRemoved(action: UUID) {
        let date = Date()
        let stateFile = stateFile
        note { try? SyncEngine.noteRemoved(action: action, date: date, stateFile: stateFile) }
    }

    func noteRemoved(cast: UUID) {
        let date = Date()
        let stateFile = stateFile
        note { try? SyncEngine.noteRemoved(cast: cast, date: date, stateFile: stateFile) }
    }

    private func note(_ write: @escaping () -> Void) {
        guard isOn else { return }
        if isRunning {
            waitingNotes.append(write)
            again = true
        } else {
            write()
        }
    }

    /// Runs when the app comes to the front, but not more often than once a minute.
    func syncIfDue() {
        guard isOn, !isRunning, Date().timeIntervalSince(lastStart) > 60 else { return }
        syncNow()
    }

    func syncNow() {
        guard isOn else { return }
        if isRunning {
            again = true
            return
        }
        guard let folder = resolveFolder() else {
            status = .failed("The sync folder cannot be found any more. It may have been moved or renamed, or its app was removed. Choose it again.")
            return
        }
        status = .running("Starting")
        lastStart = Date()
        let store = store
        let library = library
        let stateFile = stateFile
        let device = UIDevice.current.name
        Task {
            let outcome: Result<SyncReport, Error> = await Task.detached(priority: .utility) {
                let scoped = folder.startAccessingSecurityScopedResource()
                defer { if scoped { folder.stopAccessingSecurityScopedResource() } }
                do {
                    let engine = SyncEngine(store: store, library: library, home: SyncEngine.home(in: folder), stateFile: stateFile, deviceName: device)
                    let report = try engine.run { step in
                        Task { @MainActor in
                            if self.isRunning { self.status = .running(step) }
                        }
                    }
                    return .success(report)
                } catch {
                    return .failure(error)
                }
            }.value
            finish(outcome)
        }
    }

    private func finish(_ outcome: Result<SyncReport, Error>) {
        switch outcome {
        case .success(let report):
            status = .idle
            lastRun = Date()
            lastSummary = report.summary
            var notes = report.warnings
            if !report.removedElsewhere.isEmpty {
                let names = report.removedElsewhere.map { "\"\($0)\"" }.joined(separator: ", ")
                notes.append("Removed on another device and still here: \(names). Delete it here too, or change it and it goes back to the folder.")
            }
            warnings = notes
            if !report.pulled.isEmpty || !report.keptBoth.isEmpty || report.libraryChangedHere {
                onChange?()
            }
        case .failure(let error):
            status = .failed(error.localizedDescription)
        }
        for write in waitingNotes {
            write()
        }
        waitingNotes = []
        if again, isOn {
            again = false
            syncNow()
        }
    }

    private func resolveFolder() -> URL? {
        guard let bookmark = UserDefaults.standard.data(forKey: Self.bookmarkKey) else { return nil }
        var stale = false
        guard let folder = try? URL(resolvingBookmarkData: bookmark, options: [], relativeTo: nil, bookmarkDataIsStale: &stale) else { return nil }
        if stale {
            // The system asks for a fresh bookmark after the folder moved. Without one the next launch may not find it.
            let scoped = folder.startAccessingSecurityScopedResource()
            if let fresh = try? folder.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil) {
                UserDefaults.standard.set(fresh, forKey: Self.bookmarkKey)
            }
            if scoped { folder.stopAccessingSecurityScopedResource() }
        }
        return folder
    }
}
