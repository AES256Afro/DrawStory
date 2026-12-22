import DrawStoryCore
import Foundation
import Observation

@Observable @MainActor
final class AppModel {
    let store: ProjectStore
    let library: LibraryModel
    private(set) var projects: [StoryProject] = []
    private(set) var editor: EditorModel?
    var errorMessage: String?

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
        // Both folders exist from first launch so the app shows up in Files with something in it.
        try? FileManager.default.createDirectory(at: store.projectsDirectory, withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(at: store.exportsDirectory, withIntermediateDirectories: true)
        reload()
    }

    func reload() {
        projects = store.list()
    }

    func newProject(template: ProjectTemplate = .blank) {
        do {
            let project = try store.save(template.make(title: "Untitled"))
            editor = EditorModel(project: project, store: store, isNew: true)
        } catch {
            errorMessage = "The project could not be created: \(error.localizedDescription)"
        }
    }

    func open(_ project: StoryProject) {
        editor = EditorModel(project: project, store: store)
    }

    func closeEditor() {
        editor?.pause()
        editor = nil
        reload()
    }

    func delete(_ project: StoryProject) {
        do {
            try store.delete(project.id)
        } catch {
            errorMessage = "The project could not be deleted: \(error.localizedDescription)"
        }
        reload()
    }
}
