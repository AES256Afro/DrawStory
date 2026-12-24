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
    /// Shows one line under the tabs that says what the open screen is for.
    private(set) var showHelp: Bool
    /// Goes to the next panel when a voice take ends in Quick, so a story can be recorded in one run.
    private(set) var advanceAfterTake: Bool
    /// Lines over the page that are not part of the drawing.
    private(set) var guides: PageGuides
    /// What a double tap on the Pencil's side does while drawing, and what a squeeze of an Apple Pencil Pro does.
    private(set) var pencilDoubleTap: PencilAction
    private(set) var pencilSqueeze: PencilAction
    /// Pressing the Pencil harder changes the mark. Off: a paint brush paints as if pressed fully and a line
    /// brush leaves one even width.
    private(set) var pencilPressure: Bool
    /// How wide the column of tools and controls beside the page is in Quick and Draw, and the width it opens
    /// to again from the rail.
    private(set) var panelWidth: PanelWidth
    private(set) var panelOpenWidth: PanelWidth
    /// How much pressing changes a paint brush's mark, 1 as the brushes come, and how firmly this hand presses.
    private(set) var pencilStrength: Double
    private(set) var pencilHand: PencilHand

    init() {
        let defaults = UserDefaults.standard
        leftHanded = defaults.bool(forKey: "settings.leftHanded")
        pencilOnly = defaults.bool(forKey: "settings.pencilOnly")
        tapToUndo = defaults.object(forKey: "settings.tapToUndo") as? Bool ?? true
        countIn = defaults.bool(forKey: "settings.countIn")
        reduceNoise = AppSettings.reduceNoiseIsOn
        showHelp = defaults.object(forKey: "settings.showHelp") as? Bool ?? true
        advanceAfterTake = AppSettings.advanceAfterTakeIsOn
        guides = PageGuides(rawValue: defaults.string(forKey: "settings.guides") ?? "") ?? .none
        pencilDoubleTap = PencilAction(rawValue: defaults.string(forKey: "settings.pencilDoubleTap") ?? "") ?? .undo
        pencilSqueeze = PencilAction(rawValue: defaults.string(forKey: "settings.pencilSqueeze") ?? "") ?? .eraser
        pencilPressure = AppSettings.pencilPressureIsOn
        panelWidth = PanelWidth(rawValue: defaults.string(forKey: "settings.panelWidth") ?? "") ?? .narrow
        let open = PanelWidth(rawValue: defaults.string(forKey: "settings.panelOpenWidth") ?? "") ?? .narrow
        panelOpenWidth = open == .rail ? .narrow : open
        pencilStrength = AppSettings.kept(defaults.object(forKey: "settings.pencilStrength") as? Double ?? 1)
        pencilHand = PencilHand(rawValue: defaults.string(forKey: "settings.pencilHand") ?? "") ?? .normal
    }

    /// On until it is turned off. The editor reads it when a line is finished.
    static var pencilPressureIsOn: Bool {
        UserDefaults.standard.object(forKey: "settings.pencilPressure") as? Bool ?? true
    }

    private static func kept(_ strength: Double) -> Double {
        guard strength.isFinite else { return 1 }
        return min(max((strength * 4).rounded() / 4, PencilPressure.strengths.lowerBound), PencilPressure.strengths.upperBound)
    }

    func setPanelWidth(_ width: PanelWidth) {
        guard width != panelWidth else { return }
        panelWidth = width
        UserDefaults.standard.set(width.rawValue, forKey: "settings.panelWidth")
        if width != .rail {
            panelOpenWidth = width
            UserDefaults.standard.set(width.rawValue, forKey: "settings.panelOpenWidth")
        }
    }

    /// Back from the rail to the width the panel had before it was folded.
    func openPanel() {
        setPanelWidth(panelOpenWidth)
    }

    func setPencilPressure(_ on: Bool) {
        pencilPressure = on
        UserDefaults.standard.set(on, forKey: "settings.pencilPressure")
    }

    func setPencilStrength(_ strength: Double) {
        pencilStrength = AppSettings.kept(strength)
        UserDefaults.standard.set(pencilStrength, forKey: "settings.pencilStrength")
    }

    func setPencilHand(_ hand: PencilHand) {
        pencilHand = hand
        UserDefaults.standard.set(hand.rawValue, forKey: "settings.pencilHand")
    }

    func setPencilDoubleTap(_ action: PencilAction) {
        pencilDoubleTap = action
        UserDefaults.standard.set(action.rawValue, forKey: "settings.pencilDoubleTap")
    }

    func setPencilSqueeze(_ action: PencilAction) {
        pencilSqueeze = action
        UserDefaults.standard.set(action.rawValue, forKey: "settings.pencilSqueeze")
    }

    static var advanceAfterTakeIsOn: Bool {
        UserDefaults.standard.bool(forKey: "settings.advanceAfterTake")
    }

    func setAdvanceAfterTake(_ on: Bool) {
        advanceAfterTake = on
        UserDefaults.standard.set(on, forKey: "settings.advanceAfterTake")
    }

    func setGuides(_ guides: PageGuides) {
        self.guides = guides
        UserDefaults.standard.set(guides.rawValue, forKey: "settings.guides")
    }

    func setShowHelp(_ on: Bool) {
        showHelp = on
        UserDefaults.standard.set(on, forKey: "settings.showHelp")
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
    /// The first picture of each action and each cast member's usual picture, for the lists.
    private(set) var actionImages: [UUID: UIImage] = [:]
    private(set) var castImages: [UUID: UIImage] = [:]
    var message: String?
    /// Told when a stamp, sound, action or character is removed here, so the sync can pass the removal on.
    @ObservationIgnored var onRemoveStamp: ((UUID) -> Void)?
    @ObservationIgnored var onRemoveSound: ((UUID) -> Void)?
    @ObservationIgnored var onRemoveAction: ((UUID) -> Void)?
    @ObservationIgnored var onRemoveCast: ((UUID) -> Void)?

    init(root: URL) {
        store = LibraryStore(root: root)
        index = store.load()
        for stamp in index.stamps {
            stampImages[stamp.id] = UIImage(contentsOfFile: store.stampImageURL(stamp.id).path)
        }
        loadActionsAndCast()
    }

    private func loadActionsAndCast() {
        let actions = Set(index.actions.map(\.id)), cast = Set(index.cast.map(\.id))
        for id in actionImages.keys where !actions.contains(id) { actionImages[id] = nil }
        for id in castImages.keys where !cast.contains(id) { castImages[id] = nil }
        for action in index.actions where actionImages[action.id] == nil {
            actionImages[action.id] = UIImage(contentsOfFile: store.actionImageURL(action.id, frame: 0).path)
        }
        for member in index.cast where castImages[member.id] == nil {
            castImages[member.id] = UIImage(contentsOfFile: store.castImageURL(member.id).path)
        }
    }

    /// Keeps frames as an action. False, with a message, when it could not be kept.
    @discardableResult
    func addAction(name: String, frames: KeptFrames, hold: Int) -> Bool {
        do {
            guard try store.addAction(name: name, pictures: frames.pictures, drawings: frames.drawings, width: frames.width, height: frames.height, hold: hold) != nil else {
                message = "An action needs at least two frames. A single drawing is kept as a stamp."
                return false
            }
            index = store.load()
            loadActionsAndCast()
            return true
        } catch {
            message = "The action could not be saved: \(error.localizedDescription)"
            return false
        }
    }

    func removeAction(_ id: UUID) {
        try? store.removeAction(id)
        index = store.load()
        loadActionsAndCast()
        onRemoveAction?(id)
    }

    /// Keeps a panel's frames as a character: frame 1 is how it looks, frame 2 has the mouth open, frame 3 the eyes shut.
    @discardableResult
    func addCast(name: String, frames: KeptFrames) -> Bool {
        guard let picture = frames.pictures.first else { return false }
        do {
            try store.addCast(name: name, picture: picture, open: frames.pictures.count > 1 ? frames.pictures[1] : nil, shut: frames.pictures.count > 2 ? frames.pictures[2] : nil, width: frames.width, height: frames.height)
            index = store.load()
            loadActionsAndCast()
            return true
        } catch {
            message = "The character could not be saved: \(error.localizedDescription)"
            return false
        }
    }

    func updateCast(_ member: CastMember) {
        do {
            try store.updateCast(member)
            index = store.load()
        } catch {
            message = "The character could not be saved: \(error.localizedDescription)"
        }
    }

    func removeCast(_ id: UUID) {
        try? store.removeCast(id)
        index = store.load()
        loadActionsAndCast()
        onRemoveCast?(id)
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
        loadActionsAndCast()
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
        loadActionsAndCast()
        return result
    }
}

/// The widths the column beside the page snaps to in Quick and Draw. The rail holds one short word a button.
enum PanelWidth: String, CaseIterable {
    case rail, narrow, wide

    var points: CGFloat {
        switch self {
        case .rail: return 76
        case .narrow: return 240
        case .wide: return 300
        }
    }

    var label: String {
        switch self {
        case .rail: return "Rail"
        case .narrow: return "Narrow"
        case .wide: return "Wide"
        }
    }
}

/// What a double tap or a squeeze of the Apple Pencil does while drawing.
enum PencilAction: String, CaseIterable {
    case undo, eraser, nothing

    var label: String {
        switch self {
        case .undo: return "Undo"
        case .eraser: return "Eraser"
        case .nothing: return "Nothing"
        }
    }
}

/// Lines shown over the page while drawing. They are never in a picture or a video.
enum PageGuides: String, CaseIterable {
    case none, thirds, phone

    var label: String {
        switch self {
        case .none: return "None"
        case .thirds: return "Thirds"
        case .phone: return "Phone"
        }
    }
}
