import DrawStoryCore
import Foundation
import Observation

@Observable @MainActor
final class AppModel {
    let store: ProjectStore
    let library: LibraryModel
    let sync: SyncModel
    let exportPlace: ExportPlace
    let exportChoices = ExportChoices()
    private(set) var projects: [StoryProject] = []
    private(set) var editor: EditorModel?
    var message: String?

    /// Where the store's root shows up for the person using the app.
    static var filesLocation: String {
        #if targetEnvironment(macCatalyst)
        return "Documents / DrawStory"
        #else
        return "On My iPad / DrawStory"
        #endif
    }

    init() {
        var documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        #if targetEnvironment(macCatalyst)
        // On the Mac this is the person's own Documents folder, so everything goes into one DrawStory folder inside it.
        documents.appendPathComponent("DrawStory", isDirectory: true)
        #endif
        store = ProjectStore(root: documents)
        library = LibraryModel(root: documents.appendingPathComponent("Library", isDirectory: true))
        sync = SyncModel(store: store, library: library.store)
        exportPlace = ExportPlace(appExports: store.exportsDirectory)
        // Both folders exist from first launch so the app shows up in Files with something in it.
        try? FileManager.default.createDirectory(at: store.projectsDirectory, withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(at: store.exportsDirectory, withIntermediateDirectories: true)
        reload()
        sync.onChange = { [weak self] in
            self?.reload()
            self?.library.reload()
        }
        library.onRemoveStamp = { [weak self] id in self?.sync.noteRemoved(stamp: id) }
        library.onRemoveSound = { [weak self] id in self?.sync.noteRemoved(sound: id) }
        library.onRemoveAction = { [weak self] id in self?.sync.noteRemoved(action: id) }
        library.onRemoveCast = { [weak self] id in self?.sync.noteRemoved(cast: id) }
        sync.syncNow()
    }

    func reload() {
        projects = store.list()
    }

    func newProject(template: ProjectTemplate = .blank) {
        do {
            let project = try store.save(template.make(title: "Untitled"))
            editor = EditorModel(project: project, store: store, isNew: true)
        } catch {
            message = "The project could not be created: \(error.localizedDescription)"
        }
    }

    /// Makes one of the sample stories as a project of its own and opens it. Each one made is a separate copy.
    func newSample(_ sample: SampleStory) {
        do {
            let project = try SampleBuilder(store: store, library: library.store).make(sample)
            // The talk's two characters join the cast the first time it is made.
            library.reload()
            editor = EditorModel(project: project, store: store, isNew: true)
        } catch {
            message = "The sample could not be made: \(error.localizedDescription)"
        }
    }

    func open(_ project: StoryProject) {
        // A run may be writing this very project's files. They are read when it has finished.
        guard !sync.isRunning else {
            message = "The sync is still running. Open the project when it has finished."
            return
        }
        // The list on screen can be older than the files when a sync brought in a newer version.
        editor = EditorModel(project: (try? store.load(project.id)) ?? project, store: store)
    }

    func closeEditor() {
        editor?.pause()
        editor = nil
        reload()
        sync.syncNow()
    }

    func delete(_ project: StoryProject) {
        do {
            try store.delete(project.id)
            sync.noteRemoved(project: project.id)
            sync.syncNow()
        } catch {
            message = "The project could not be deleted: \(error.localizedDescription)"
        }
        reload()
    }

    /// Copies a project's folder into a folder the person chose in Files: iCloud Drive, another app's storage, a server.
    /// Makes a second project of one in the list, named after it with the first number that is free.
    func duplicate(_ project: StoryProject) {
        let taken = Set(projects.map(\.title))
        var number = 2
        while taken.contains("\(project.title) \(number)") { number += 1 }
        do {
            _ = try store.duplicate(project.id, title: "\(project.title) \(number)")
            sync.syncNow()
        } catch {
            message = "The copy could not be made: \(error.localizedDescription)"
        }
        reload()
    }

    func rename(_ project: StoryProject, to title: String) {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, title != project.title else { return }
        do {
            // Read from disk first: the list on screen can be older than the files.
            var current = (try? store.load(project.id)) ?? project
            current.title = title
            _ = try store.save(current)
            sync.syncNow()
        } catch {
            message = "The project could not be renamed: \(error.localizedDescription)"
        }
        reload()
    }

    func backUp(_ project: StoryProject, into folder: URL) {
        let scoped = folder.startAccessingSecurityScopedResource()
        defer { if scoped { folder.stopAccessingSecurityScopedResource() } }
        do {
            let made = try store.writeBackup(of: project, into: folder)
            message = "Saved the backup as \"\(made.lastPathComponent)\" in the place you picked."
        } catch {
            message = "The backup could not be saved: \(error.localizedDescription)"
        }
    }

    /// Copies the shared library (stamps and sounds) into a folder the person chose in Files.
    func backUpLibrary(into folder: URL) {
        let scoped = folder.startAccessingSecurityScopedResource()
        defer { if scoped { folder.stopAccessingSecurityScopedResource() } }
        do {
            let name = try library.backUp(into: folder)
            message = "Saved the library backup as \"\(name)\" in the place you picked."
        } catch {
            message = "The library backup could not be saved: \(error.localizedDescription)"
        }
    }

    /// Brings a backup folder in: a project backup as a project, a library backup into the library.
    /// A project, stamp or sound that is already here is never replaced.
    func restoreBackup(from folder: URL) {
        let scoped = folder.startAccessingSecurityScopedResource()
        defer { if scoped { folder.stopAccessingSecurityScopedResource() } }
        if LibraryStore.isLibraryBackup(folder) {
            do {
                let added = try library.merge(from: folder)
                if added.total == 0 {
                    message = "Everything in that library backup is already in the library."
                } else {
                    func count(_ number: Int, _ one: String, _ many: String) -> String { "\(number) \(number == 1 ? one : many)" }
                    message = "Added to the library: \(count(added.stampsAdded, "stamp", "stamps")), \(count(added.soundsAdded, "sound", "sounds")), \(count(added.actionsAdded, "action", "actions")) and \(count(added.castAdded, "character", "characters"))."
                }
            } catch {
                message = "That library backup could not be opened: \(error.localizedDescription)"
            }
            return
        }
        do {
            let project = try store.restoreBackup(from: folder)
            reload()
            message = "\"\(project.title)\" is in the project list."
        } catch {
            message = "That folder could not be opened as a backup: \(error.localizedDescription)"
        }
    }
}
