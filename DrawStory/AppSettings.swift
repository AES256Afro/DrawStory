import DrawStoryCore
import Foundation
import Observation
import UIKit

/// Choices that hold for every project on this iPad.
@Observable @MainActor
final class AppSettings {
    /// Controls on the left and the drawing on the right, so the drawing hand does not cover them.
    private(set) var leftHanded: Bool
    /// Only the Apple Pencil draws; a finger does not leave marks.
    private(set) var pencilOnly: Bool
    /// A two-finger tap on the drawing undoes, a three-finger tap redoes.
    private(set) var tapToUndo: Bool
    /// Voice recordings start after a count of 3, 2, 1.
    private(set) var countIn: Bool
    /// Voice recordings go through the system's voice processing, which takes out steady background noise.
    private(set) var reduceNoise: Bool

    init() {
        let defaults = UserDefaults.standard
        leftHanded = defaults.bool(forKey: "settings.leftHanded")
        pencilOnly = defaults.bool(forKey: "settings.pencilOnly")
        tapToUndo = defaults.object(forKey: "settings.tapToUndo") as? Bool ?? true
        countIn = defaults.bool(forKey: "settings.countIn")
        reduceNoise = AppSettings.reduceNoiseIsOn
    }

    func setLeftHanded(_ on: Bool) {
        leftHanded = on
        UserDefaults.standard.set(on, forKey: "settings.leftHanded")
    }

    func setPencilOnly(_ on: Bool) {
        pencilOnly = on
        UserDefaults.standard.set(on, forKey: "settings.pencilOnly")
    }

    func setTapToUndo(_ on: Bool) {
        tapToUndo = on
        UserDefaults.standard.set(on, forKey: "settings.tapToUndo")
    }

    func setCountIn(_ on: Bool) {
        countIn = on
        UserDefaults.standard.set(on, forKey: "settings.countIn")
    }

    /// On until it is turned off: a voice recorded in a room with a fan or a street outside needs it more often than not.
    static var reduceNoiseIsOn: Bool {
        UserDefaults.standard.object(forKey: "settings.reduceNoise") as? Bool ?? true
    }

    func setReduceNoise(_ on: Bool) {
        reduceNoise = on
        UserDefaults.standard.set(on, forKey: "settings.reduceNoise")
    }
}

/// The stamps and sounds shared by every project.
@Observable @MainActor
final class LibraryModel {
    let store: LibraryStore
    private(set) var index: LibraryIndex
    private(set) var stampImages: [UUID: UIImage] = [:]
    var message: String?
    /// Told when a stamp or sound is removed here, so the sync can pass the removal on.
    @ObservationIgnored var onRemoveStamp: ((UUID) -> Void)?
    @ObservationIgnored var onRemoveSound: ((UUID) -> Void)?

    init(root: URL) {
        store = LibraryStore(root: root)
        index = store.load()
        for stamp in index.stamps {
            stampImages[stamp.id] = UIImage(contentsOfFile: store.stampImageURL(stamp.id).path)
        }
    }

    func addStamp(name: String, drawing: Data, image: Data, width: Double, height: Double) {
        do {
            let stamp = try store.addStamp(name: name, drawing: drawing, image: image, width: width, height: height)
            stampImages[stamp.id] = UIImage(data: image)
            index = store.load()
        } catch {
            message = "The stamp could not be saved: \(error.localizedDescription)"
        }
    }

    /// False for a stamp that is only a picture: one pasted or imported and kept from Staging. It has no strokes to
    /// place on a frame, and it is added to a panel as a cut-out.
    func hasStrokes(_ id: UUID) -> Bool {
        let size = (try? FileManager.default.attributesOfItem(atPath: store.stampDrawingURL(id).path)[.size] as? Int) ?? 0
        return size > 0
    }

    /// Keeps a picture in the library, to lay over any panel of any project again.
    func addPicture(name: String, image: Data, width: Double, height: Double) {
        addStamp(name: freeName(name), drawing: Data(), image: image, width: width, height: height)
    }

    /// `name`, or `name` with the first number from 2 that no stamp has. A cut-out that came from the library
    /// carries its stamp's name, so keeping it again would put two entries with one name in the list.
    func freeName(_ name: String) -> String {
        // The store trims a name before it saves it, so the comparison has to be with the trimmed one.
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let taken = Set(index.stamps.map(\.name))
        guard taken.contains(name) else { return name }
        var number = 2
        while taken.contains("\(name) \(number)") { number += 1 }
        return "\(name) \(number)"
    }

    func removeStamp(_ id: UUID) {
        try? store.removeStamp(id)
        stampImages[id] = nil
        index = store.load()
        onRemoveStamp?(id)
    }

    /// Reads the library from disk again, after a sync changed it.
    func reload() {
        index = store.load()
        let known = Set(index.stamps.map(\.id))
        for id in stampImages.keys where !known.contains(id) {
            stampImages[id] = nil
        }
        for stamp in index.stamps where stampImages[stamp.id] == nil {
            stampImages[stamp.id] = UIImage(contentsOfFile: store.stampImageURL(stamp.id).path)
        }
    }

    func stampDrawing(_ id: UUID) -> Data? {
        try? Data(contentsOf: store.stampDrawingURL(id))
    }

    func addSound(name: String, copying file: URL, duration: Double) {
        do {
            try store.addSound(name: name, copying: file, duration: duration)
            index = store.load()
        } catch {
            message = "The sound could not be saved to the library: \(error.localizedDescription)"
        }
    }

    func removeSound(_ id: UUID) {
        try? store.removeSound(id)
        index = store.load()
        onRemoveSound?(id)
    }

    /// Copies the whole library into a folder the person chose. Returns the name of the folder it made.
    func backUp(into folder: URL) throws -> String {
        try store.writeBackup(into: folder).lastPathComponent
    }

    /// Adds the stamps and sounds of a library backup that are not here yet.
    func merge(from folder: URL) throws -> LibraryMergeResult {
        let result = try store.mergeBackup(from: folder)
        index = store.load()
        for stamp in index.stamps where stampImages[stamp.id] == nil {
            stampImages[stamp.id] = UIImage(contentsOfFile: store.stampImageURL(stamp.id).path)
        }
        return result
    }
}
