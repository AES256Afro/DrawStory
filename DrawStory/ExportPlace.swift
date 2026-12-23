import DrawStoryCore
import Foundation
import Observation

/// Where finished exports go: the app's own Exports folder, or a folder picked once in Files.
@Observable @MainActor
final class ExportPlace {
    private static let bookmarkKey = "export.folderBookmark"
    private static let nameKey = "export.folderName"

    /// What became of one finished export.
    struct Delivered {
        /// Where the file is now.
        var url: URL
        /// That place in words, to finish "Saved in".
        var place: String
        /// Why the file is not in the picked folder, when it should be.
        var problem: String?
    }

    /// The picked folder's name as Files shows it. Nil while exports stay in the app's own folder.
    private(set) var folderName: String?
    /// Why the folder just picked could not be kept.
    private(set) var problem: String?

    private let appExports: URL
    /// The picked folder while it is held open, so the file just moved there can still be shared or copied.
    private var held: URL?
    private var heldScoped = false

    /// The app's own folder, as Files shows it.
    static var appFolder: String { "\(AppModel.filesLocation) / Exports" }

    init(appExports: URL) {
        self.appExports = appExports
        if UserDefaults.standard.data(forKey: Self.bookmarkKey) != nil {
            folderName = UserDefaults.standard.string(forKey: Self.nameKey) ?? "the chosen folder"
        }
    }

    /// Where exports go, to finish "Saved in".
    var text: String {
        folderName.map { "your folder \"\($0)\"" } ?? Self.appFolder
    }

    /// The same, to stand on its own line.
    var title: String {
        folderName.map { "Your folder \"\($0)\"" } ?? Self.appFolder
    }

    /// Remembers a folder picked in Files. Exports made from now on are moved there.
    func choose(_ folder: URL) {
        // Moving a file into the folder it is already in would only give it a second name.
        if folder.resolvingSymlinksInPath().path == appExports.resolvingSymlinksInPath().path {
            useAppFolder()
            return
        }
        release()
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
            problem = nil
        } catch {
            problem = "That folder cannot be kept for later: \(error.localizedDescription) Choose another folder."
        }
    }

    /// Goes back to the app's own Exports folder. Files already in the picked folder stay there.
    func useAppFolder() {
        release()
        UserDefaults.standard.removeObject(forKey: Self.bookmarkKey)
        UserDefaults.standard.removeObject(forKey: Self.nameKey)
        folderName = nil
        problem = nil
    }

    /// Moves a finished export to the picked folder. With no folder picked, or one that cannot be reached,
    /// the file stays in the app's own Exports folder and nothing is lost.
    func deliver(_ file: URL) -> Delivered {
        guard let name = folderName else { return Delivered(url: file, place: Self.appFolder) }
        guard let folder = openFolder() else {
            return Delivered(url: file, place: Self.appFolder, problem: "Your folder \"\(name)\" could not be found, so the file is in \(Self.appFolder). Choose the folder again under Options for Files.")
        }
        do {
            return Delivered(url: try ExportDelivery.move(file, into: folder), place: text)
        } catch {
            return Delivered(url: file, place: Self.appFolder, problem: "The file could not be put in your folder \"\(name)\", so it is in \(Self.appFolder). \(error.localizedDescription)")
        }
    }

    /// Copies an exported file into another folder picked in Files, this one time.
    func saveCopy(of file: URL, into folder: URL) -> (succeeded: Bool, message: String) {
        let scoped = folder.startAccessingSecurityScopedResource()
        defer { if scoped { folder.stopAccessingSecurityScopedResource() } }
        let name = (try? folder.resourceValues(forKeys: [.localizedNameKey]))?.localizedName ?? folder.lastPathComponent
        do {
            let copy = try ExportDelivery.copy(file, into: folder)
            return (true, "A copy is in \"\(name)\" as \(copy.lastPathComponent).")
        } catch {
            return (false, "The copy could not be saved in \"\(name)\": \(error.localizedDescription)")
        }
    }

    /// Lets go of the picked folder before the next export or a new choice.
    func release() {
        if let held, heldScoped { held.stopAccessingSecurityScopedResource() }
        held = nil
        heldScoped = false
    }

    private func openFolder() -> URL? {
        if let held { return held }
        guard let bookmark = UserDefaults.standard.data(forKey: Self.bookmarkKey) else { return nil }
        var stale = false
        guard let folder = try? URL(resolvingBookmarkData: bookmark, options: [], relativeTo: nil, bookmarkDataIsStale: &stale) else { return nil }
        // Stays open until `release()`: sharing the moved file needs the folder's permission as much as writing it did.
        heldScoped = folder.startAccessingSecurityScopedResource()
        if stale, let fresh = try? folder.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil) {
            // The system asks for a fresh bookmark after the folder moved. Without one the next launch may not find it.
            UserDefaults.standard.set(fresh, forKey: Self.bookmarkKey)
        }
        held = folder
        return folder
    }
}

/// What the video is made like for each place it goes: picture size, quality and file size. Kept between launches.
@Observable @MainActor
final class ExportChoices {
    private var changed: [ExportTarget: ExportPreset] = [:]

    init() {
        for target in ExportTarget.allCases {
            if let data = UserDefaults.standard.data(forKey: Self.key(target)), let preset = try? JSONDecoder().decode(ExportPreset.self, from: data) {
                changed[target] = preset
            }
        }
    }

    func preset(for target: ExportTarget) -> ExportPreset {
        changed[target] ?? target.usual
    }

    func set(_ preset: ExportPreset, for target: ExportTarget) {
        if preset == target.usual {
            // Not stored, so a later version that changes the usual one reaches everybody who never chose.
            changed[target] = nil
            UserDefaults.standard.removeObject(forKey: Self.key(target))
        } else {
            changed[target] = preset
            UserDefaults.standard.set(try? JSONEncoder().encode(preset), forKey: Self.key(target))
        }
    }

    private static func key(_ target: ExportTarget) -> String {
        "export.preset.\(target.rawValue)"
    }
}
