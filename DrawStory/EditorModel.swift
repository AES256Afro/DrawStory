import AVFoundation
import DrawStoryCore
import Observation
import PencilKit
import UIKit

enum AppTab: String, CaseIterable {
    case quick = "Quick"
    case storyboard = "Storyboard"
    case draw = "Draw"
    // Named for what people come here to do: watch the whole story run, and set its sounds.
    case mix = "Play and mix"
    case export = "Export"
    // Opened from Storyboard or Draw, not from the tab bar.
    case script = "Script"
    case cards = "Title and end cards"
    case staging = "Staging"
    case library = "Library"
    case background = "Scene background"

    static let bar: [AppTab] = [.quick, .storyboard, .draw, .mix, .export]

    /// The tab that is marked in the bar while this screen shows.
    var barTab: AppTab {
        switch self {
        case .script, .cards, .staging, .background: return .storyboard
        case .library: return .draw
        default: return self
        }
    }
}

enum ToolKind: String, CaseIterable {
    case pen = "Pen"
    case pencil = "Pencil"
    case marker = "Marker"
    case crayon = "Crayon"
    case watercolor = "Watercolor"
    case fountain = "Fountain pen"
    case fine = "Fine line"
    case eraser = "Eraser"
    /// Circle strokes to pick them up, then drag them. This is how a placed stamp is moved.
    case select = "Select"

    static let brushes: [ToolKind] = [.pen, .pencil, .marker, .crayon, .watercolor, .fountain, .fine]
    static let others: [ToolKind] = [.eraser, .select]

    /// PencilKit's ink for a brush. nil for the eraser and Select.
    var ink: PKInkingTool.InkType? {
        switch self {
        case .pen: return .pen
        case .pencil: return .pencil
        case .marker: return .marker
        case .crayon: return .crayon
        case .watercolor: return .watercolor
        case .fountain: return .fountainPen
        case .fine: return .monoline
        case .eraser, .select: return nil
        }
    }

    /// The thin, medium and thick line of a brush, in canvas units (the canvas is 1920 wide), so they look the
    /// same on every iPad size. Each ink has its own range (a marker starts at 7.5 and a fine line ends at 4), so
    /// one list for all of them would give three equal lines on some brushes.
    var widths: [CGFloat] {
        switch self {
        case .pen: return [4, 9, 18]
        case .pencil: return [4, 9, 16]
        case .marker: return [10, 22, 44]
        case .crayon: return [12, 26, 50]
        case .watercolor: return [16, 36, 72]
        case .fountain: return [3, 7, 14]
        case .fine: return [1.5, 2.5, 4]
        case .eraser: return [16, 36, 72]
        case .select: return [0, 0, 0]
        }
    }
}

/// One open project: the selected panel and frame, its drawing, its voice, and saving.
@Observable @MainActor
final class EditorModel: Identifiable {
    let id = UUID()
    let store: ProjectStore
    private(set) var project: StoryProject
    /// Position of the open panel in `project.panels`.
    private(set) var selected: Int
    /// Position of the open frame in that panel's `frames`.
    private(set) var selectedFrame = 0
    /// Changes when the model replaces the drawing itself (panel or frame switch, copy, delete), so the canvas reloads it.
    private(set) var drawingToken = UUID()
    /// The drawing shown faintly under the open frame: the frame before it, or the last frame of the panel before.
    private(set) var onionImage: UIImage?
    /// The photo of that same earlier frame, when it has one. Stop motion lines up against it.
    private(set) var onionPhoto: UIImage?
    /// Whether the frame before shows faintly under the one being drawn. A choice for this iPad, kept between launches.
    private(set) var onionShown = UserDefaults.standard.object(forKey: "draw.onion") as? Bool ?? true
    /// The open frame's own photo.
    private(set) var photoImage: UIImage?
    /// Small pictures by frame id. A panel's picture is its first frame's.
    private(set) var thumbnails: [UUID: UIImage] = [:]
    private(set) var microphoneDenied = false
    /// The screen the library was opened from, so its Back button returns there.
    private(set) var libraryReturn: AppTab = .draw
    /// The tab Staging was opened from: Quick, Storyboard or Draw.
    private(set) var stagingReturn: AppTab = .storyboard
    /// The scene being recorded as one take, while that is running.
    private(set) var sceneRecording: UUID?
    /// The number showing during the count before a voice recording starts. nil when no count is running.
    private(set) var countdown: Int?
    /// The scene a count is running for, when it is for a whole-scene take.
    private(set) var countingScene: UUID?
    /// Deleted panels and frames that can still be put back, newest first.
    private(set) var trash: [TrashEntry] = []
    /// The open panel's text and bubbles as a see-through picture the size of the page, drawn by the code the video uses.
    private(set) var bubbleOverlay: UIImage?
    @ObservationIgnored private var thumbnailTask: Task<Void, Never>?
    /// The scene whose background is on the canvas while it is being drawn. nil while a panel's frame is open.
    private(set) var editingBackground: UUID?
    /// Each scene's background as a picture, by the scene's id.
    private(set) var backgroundImages: [UUID: UIImage] = [:]
    /// The second picture of a talking cut-out, by the cut-out's id.
    private(set) var openImages: [UUID: UIImage] = [:]
    /// A picture to look at while drawing. It sits in a corner of the page on every panel and is never in the video.
    private(set) var referenceImage: UIImage?
    var referenceShown = true
    /// The corner the reference sits in: 0 is the top right, then clockwise.
    var referenceCorner = 0
    @ObservationIgnored private var countCancelled = false
    /// A take or a sound as it was before it was cut, by the panel's or the sound's id, until the app closes or it is replaced.
    @ObservationIgnored private var untrimmed: [UUID: URL] = [:]
    /// True while the recorder is taking a sound effect, not a voice.
    private(set) var soundRecording = false
    /// Cut-out pictures by cut-out id.
    private(set) var cutoutImages: [UUID: UIImage] = [:]
    /// True once the open frame's drawing has been saved since it was opened. Leaving it then keeps a version.
    private var savedSinceLoad = false
    /// Counts changes to the open frame's history, so lists of it refresh.
    private(set) var historyChanges = 0
    var tab: AppTab = .quick
    var toolKind: ToolKind = .pen
    var colorIndex = 0
    var widthIndex = 1
    var message: String?
    let recorder = VoiceRecorder()
    let playback = VoicePlayback()
    /// A cut-out's picture as it was before its background was changed, until the app closes.
    @ObservationIgnored private var cutoutOriginals: [UUID: Data] = [:]
    /// How wide a range of colors was last taken off a cut-out's background.
    @ObservationIgnored private var cutoutTolerance: [UUID: Double] = [:]
    /// The cut-out whose subject the system is cutting out, while that runs.
    private(set) var liftingCutout: UUID?
    @ObservationIgnored private let speaker = TextSpeaker()
    /// The panel whose text the iPad's voice is turning into a take, while that runs.
    private(set) var speakingPanel: UUID?
    /// True while the sheet that cuts a part out of the open panel's take is up. Kept here and shown from the
    /// project's own view: the controls that open it are rebuilt when the iPad is turned, which closed a sheet
    /// they owned.
    var cutSheetShown = false
    /// The speech voice "Speak it" uses, by its system name. nil is the iPad's usual voice. A choice for this
    /// iPad, kept between launches; the takes it made are sound files and do not depend on it.
    private(set) var speechVoice: String? = UserDefaults.standard.string(forKey: "speech.voice")

    /// The strokes on the canvas: the open layer of the open frame, or a scene's background.
    @ObservationIgnored private(set) var drawing = PKDrawing()
    /// The open frame's layers, bottom first. The open layer's entry catches up with `drawing` when the frame is saved.
    private(set) var layers: [FrameLayer] = [FrameLayer()]
    /// Position of the layer that is on the canvas.
    private(set) var activeLayer = 0
    /// The layers that show under and over the open one, as pictures. The canvas itself only holds one layer's strokes.
    private(set) var layersBelow: UIImage?
    private(set) var layersAbove: UIImage?
    @ObservationIgnored private weak var canvas: PKCanvasView?
    @ObservationIgnored private var canvasToken: UUID?
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    @ObservationIgnored private var dirty = false
    @ObservationIgnored private var pendingTake: URL?

    static let palette: [UIColor] = [
        UIColor(red: 0x1B / 255, green: 0x1F / 255, blue: 0x24 / 255, alpha: 1),
        UIColor(red: 0xC6 / 255, green: 0x28 / 255, blue: 0x28 / 255, alpha: 1),
        UIColor(red: 0x1D / 255, green: 0x4E / 255, blue: 0xD8 / 255, alpha: 1),
        UIColor(red: 0x1F / 255, green: 0x6B / 255, blue: 0x3A / 255, alpha: 1),
        UIColor(red: 0xE0 / 255, green: 0x9F / 255, blue: 0x00 / 255, alpha: 1),
        // For a black page, and to paint over a line on a white one.
        UIColor(red: 1, green: 1, blue: 1, alpha: 1)
    ]
    static let paletteNames = ["Black", "Red", "Blue", "Green", "Yellow", "White"]
    static let widthNames = ["Thin line", "Medium line", "Thick line"]
    static let maxHold = 48

    /// A project opened again starts on its last panel, where the work stopped. A new one starts on its first.
    init(project: StoryProject, store: ProjectStore, isNew: Bool = false) {
        self.project = project
        self.store = store
        self.selected = isNew ? 0 : max(0, project.panels.count - 1)
        // Before the small pictures: they show the scene's background.
        for scene in project.scenes where scene.hasBackground {
            backgroundImages[scene.id] = UIImage(contentsOfFile: store.backgroundImageURL(project: project.id, scene: scene.id).path)
        }
        for panel in project.panels {
            // Before the small pictures: they show the cut-outs.
            for cutout in panel.cutouts {
                cutoutImages[cutout.id] = UIImage(contentsOfFile: store.cutoutURL(project: project.id, cutout: cutout.id).path)
                if cutout.talks {
                    openImages[cutout.id] = UIImage(contentsOfFile: store.cutoutOpenURL(project: project.id, cutout: cutout.id).path)
                }
            }
            for frame in panel.frames {
                thumbnails[frame.id] = makeThumbnail(for: frame)
            }
        }
        store.pruneTrash(project: project.id)
        trash = store.trash(project: project.id)
        // Version 0.6 kept this choice in the app's settings. It moves into the project the first time the project opens.
        if UserDefaults.standard.bool(forKey: tallCutKey) {
            UserDefaults.standard.removeObject(forKey: tallCutKey)
            if !self.project.tallCut {
                self.project.tallCut = true
                persist()
            }
        }
        referenceImage = UIImage(contentsOfFile: referenceURL.path)
        loadCurrent()
    }

    private var referenceURL: URL {
        store.directory(for: project.id).appendingPathComponent("reference.jpg")
    }

    func setReference(_ image: UIImage) {
        // A reference is looked at small, so it is stored small.
        let limit: CGFloat = 1600
        let scale = min(1, limit / max(image.size.width, image.size.height, 1))
        let size = CGSize(width: max(1, (image.size.width * scale).rounded()), height: max(1, (image.size.height * scale).rounded()))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let upright = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        guard let data = upright.jpegData(compressionQuality: 0.85) else {
            message = "That picture could not be read."
            return
        }
        do {
            try FileManager.default.createDirectory(at: store.directory(for: project.id), withIntermediateDirectories: true)
            try data.write(to: referenceURL, options: .atomic)
            referenceImage = upright
            referenceShown = true
            // The sync goes by the project's change date, and this changes only a file.
            persist()
        } catch {
            message = "The reference picture could not be saved: \(error.localizedDescription)"
        }
    }

    func removeReference() {
        try? FileManager.default.removeItem(at: referenceURL)
        referenceImage = nil
        persist()
    }

    private var tallCutKey: String {
        "export.tall.\(project.id.uuidString)"
    }

    /// False for a cut that would take nothing off this project: a 9:16 project has no tall cut, and neither a
    /// 9:16 nor a square one has a square cut.
    func canCut(_ shape: VideoShape) -> Bool {
        shape.size(width: project.width, height: project.height).width < project.width
    }

    /// The shape of the MP4 that Export makes: the cut that was chosen, when this project can be cut that way.
    var videoShape: VideoShape {
        canCut(project.shape) ? project.shape : .asDrawn
    }

    /// Width and height of the MP4 that Export makes.
    var exportSize: (width: Int, height: Int) {
        videoShape.size(width: project.width, height: project.height)
    }

    func setShape(_ shape: VideoShape) {
        guard shape != project.shape else { return }
        project.shape = shape
        persist()
    }

    private func refreshBubbleOverlay(thumbnails: Bool = false) {
        if thumbnails {
            refreshPanelThumbnailsSoon()
        }
        let bubbles = currentPanel.bubbles
        bubbleOverlay = bubbles.isEmpty ? nil : BubbleLayout.overlay(bubbles: bubbles, width: project.width, height: project.height).map { UIImage(cgImage: $0) }
    }

    var canvasSize: CGSize {
        CGSize(width: project.width, height: project.height)
    }

    var currentPanel: Panel {
        project.panels[selected]
    }

    var currentFrame: PanelFrame {
        let frames = currentPanel.frames
        return frames[min(selectedFrame, frames.count - 1)]
    }

    var tool: PKTool {
        let color = EditorModel.palette[colorIndex]
        let width = toolKind.widths[widthIndex]
        if let ink = toolKind.ink {
            return PKInkingTool(ink, color: color, width: EditorModel.clamp(width, to: ink.validWidthRange))
        }
        return toolKind == .eraser ? PKEraserTool(.bitmap, width: width) : PKLassoTool()
    }

    private static func clamp(_ value: CGFloat, to range: ClosedRange<CGFloat>) -> CGFloat {
        min(max(value, range.lowerBound), range.upperBound)
    }

    // MARK: Drawing

    /// `token` names the drawing the canvas was showing. A change that arrives after the model has moved to
    /// another frame, but before the canvas has caught up, belongs to the old frame and must not be saved into the new one.
    func drawingChanged(_ new: PKDrawing, token: UUID) {
        // PencilKit also reports after the canvas was handed a drawing. That is not an edit and must not cause a save.
        guard token == drawingToken, new != drawing else { return }
        drawing = new
        dirty = true
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 600_000_000)
            guard !Task.isCancelled else { return }
            self?.saveNow()
        }
    }

    func canvasShows(_ canvas: PKCanvasView, token: UUID) {
        self.canvas = canvas
        canvasToken = token
    }

    func undo() {
        canvas?.undoManager?.undo()
    }

    func redo() {
        canvas?.undoManager?.redo()
    }

    /// Writes the open frame's drawing and picture if it changed since the last save.
    func saveNow() {
        saveTask?.cancel()
        saveTask = nil
        // PencilKit reports a finished stroke a moment after the Pencil lifts. Reading the canvas here keeps a stroke
        // that was finished just before a button press (Pencil in one hand, finger on Next panel).
        // Only while the canvas shows this frame: right after a switch it still holds the old one.
        if let canvas, canvasToken == drawingToken, canvas.drawing != drawing {
            drawing = canvas.drawing
            dirty = true
        }
        guard dirty else { return }
        dirty = false
        savedSinceLoad = true
        if let scene = editingBackground {
            saveBackground(scene)
            return
        }
        let frame = currentFrame
        if layers.indices.contains(activeLayer) {
            layers[activeLayer].drawing = drawing
        }
        let stack = FrameLayers(layers: layers, active: activeLayer)
        do {
            try FileManager.default.createDirectory(at: store.panelsDirectory(project.id), withIntermediateDirectories: true)
            try stack.data().write(to: store.drawingURL(project: project.id, panel: frame.id), options: .atomic)
            let rect = CGRect(origin: .zero, size: canvasSize)
            // The frame's picture is what its layers show together. The video, the GIF and the small pictures use it.
            let shown = stack.visible
            var picture: UIImage?
            // PencilKit swaps dark and light ink in dark mode. Pictures are always rendered for a white page.
            UITraitCollection(userInterfaceStyle: .light).performAsCurrent {
                picture = shown.image(from: rect, scale: 1)
            }
            if let data = picture?.pngData() {
                try data.write(to: store.imageURL(project: project.id, panel: frame.id), options: .atomic)
            }
            thumbnails[frame.id] = makeThumbnail(for: frame)
            persist()
        } catch {
            message = "The drawing could not be saved: \(error.localizedDescription)"
        }
    }

    /// Saves the open frame and keeps a copy of its drawing in the frame's history. Called when moving away from it.
    private func leave() {
        saveNow()
        // A scene's background keeps no earlier versions.
        guard editingBackground == nil else { return }
        // Only when the frame was changed while it was open: looking at a frame must not use up its 10 versions.
        guard savedSinceLoad else { return }
        savedSinceLoad = false
        keepVersion()
        // The sync goes by the project's change date, and the version was written after the last save.
        persist()
    }

    /// Saves the project file again so its change date moves. The sync goes by that date, and the post history
    /// changes without the project itself changing.
    func touch() {
        persist()
    }

    private func persist() {
        do {
            project = try store.save(project)
        } catch {
            message = "The project could not be saved: \(error.localizedDescription)"
        }
    }

    /// A small picture of a frame as the video shows it: the photo when it is part of the picture, then the drawing.
    /// With `overlays` the panel's cut-outs (where they start) and its text and bubbles are painted on top, as the
    /// video shows the panel. Mix and Staging ask without them, because they lay their own movable ones over it.
    private func makeThumbnail(for frame: PanelFrame, width: CGFloat = 384, overlays: Bool = true) -> UIImage? {
        let size = CGSize(width: width, height: width * canvasSize.height / max(canvasSize.width, 1))
        let drawn = UIImage(contentsOfFile: store.imageURL(project: project.id, panel: frame.id).path)
        let photo = frame.photo == .picture ? UIImage(contentsOfFile: store.photoURL(project: project.id, frame: frame.id).path) : nil
        let panel = overlays ? project.panels.first(where: { $0.frames.contains(where: { $0.id == frame.id }) }) : nil
        let cutouts = panel?.cutouts ?? []
        let bubbles = panel?.bubbles ?? []
        // The scene's background belongs to the picture itself, so Mix and Staging get it too.
        let owner = panel ?? project.panels.first(where: { $0.frames.contains(where: { $0.id == frame.id }) })
        let backdrop = owner?.withoutBackground == true ? nil : owner?.sceneID.flatMap { backgroundImages[$0] }
        // An empty white page has no picture; an empty black one does, or its card would show white.
        let black = owner?.blackPage == true
        guard black || drawn != nil || photo != nil || backdrop != nil || !cutouts.isEmpty || !bubbles.isEmpty else { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            (black ? UIColor.black : UIColor.white).setFill()
            UIRectFill(CGRect(origin: .zero, size: size))
            backdrop?.draw(in: CGRect(origin: .zero, size: size))
            if let photo, photo.size.width > 0, photo.size.height > 0 {
                let scale = max(size.width / photo.size.width, size.height / photo.size.height)
                let fitted = CGSize(width: photo.size.width * scale, height: photo.size.height * scale)
                photo.draw(in: CGRect(x: (size.width - fitted.width) / 2, y: (size.height - fitted.height) / 2, width: fitted.width, height: fitted.height))
            }
            drawn?.draw(in: CGRect(origin: .zero, size: size))
            let scale = size.width / max(canvasSize.width, 1)
            for cutout in cutouts {
                guard let image = cutoutImages[cutout.id], let context = UIGraphicsGetCurrentContext() else { continue }
                let rect = CGRect(x: cutout.x * size.width - cutout.width * cutout.scale * scale / 2, y: cutout.y * size.height - cutout.height * cutout.scale * scale / 2, width: cutout.width * cutout.scale * scale, height: cutout.height * cutout.scale * scale)
                context.saveGState()
                if cutout.flipped {
                    context.translateBy(x: rect.midX * 2, y: 0)
                    context.scaleBy(x: -1, y: 1)
                }
                image.draw(in: rect)
                context.restoreGState()
            }
            if !bubbles.isEmpty, let words = BubbleLayout.overlay(bubbles: bubbles, width: project.width, height: project.height) {
                UIImage(cgImage: words).draw(in: CGRect(origin: .zero, size: size))
            }
        }
    }

    // MARK: Scene background

    /// The background of the open panel's scene, to show under the drawing. nil while a background is being drawn.
    var currentBackground: UIImage? {
        guard editingBackground == nil, !currentPanel.withoutBackground, let scene = currentPanel.sceneID else { return nil }
        return backgroundImages[scene]
    }

    /// Puts a scene's background on the canvas to draw it. It shows under every panel of that scene.
    func editBackground(of scene: UUID) {
        guard project.scenes.contains(where: { $0.id == scene }) else { return }
        stopAudio()
        leave()
        editingBackground = scene
        loadCurrent()
        tab = .background
    }

    /// Saves the background and goes back to the open panel's frame. Called when the background screen is left.
    func endBackgroundEditing() {
        guard let scene = editingBackground else { return }
        saveNow()
        editingBackground = nil
        for panel in project.panels where panel.sceneID == scene {
            for frame in panel.frames {
                thumbnails[frame.id] = makeThumbnail(for: frame)
            }
        }
        loadCurrent()
    }

    /// Removes a scene's background.
    func clearBackground() {
        guard let scene = editingBackground else { return }
        saveTask?.cancel()
        saveTask = nil
        dirty = false
        removeBackgroundFiles(of: scene)
        persist()
        loadCurrent()
    }

    private func removeBackgroundFiles(of scene: UUID) {
        store.deleteBackgroundFiles(project: project.id, scene: scene)
        backgroundImages[scene] = nil
        if let index = project.scenes.firstIndex(where: { $0.id == scene }) {
            project.scenes[index].hasBackground = false
        }
    }

    private func saveBackground(_ scene: UUID) {
        guard let index = project.scenes.firstIndex(where: { $0.id == scene }) else { return }
        // A background with nothing drawn is no background: its files go, so it costs nothing in the video.
        guard !drawing.strokes.isEmpty else {
            removeBackgroundFiles(of: scene)
            persist()
            return
        }
        do {
            let file = store.backgroundDrawingURL(project: project.id, scene: scene)
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try drawing.dataRepresentation().write(to: file, options: .atomic)
            let rect = CGRect(origin: .zero, size: canvasSize)
            var picture: UIImage?
            // PencilKit swaps dark and light ink in dark mode. Pictures are always rendered for a white page.
            UITraitCollection(userInterfaceStyle: .light).performAsCurrent {
                picture = drawing.image(from: rect, scale: 1)
            }
            if let data = picture?.pngData() {
                try data.write(to: store.backgroundImageURL(project: project.id, scene: scene), options: .atomic)
            }
            backgroundImages[scene] = picture
            project.scenes[index].hasBackground = true
            persist()
        } catch {
            message = "The background could not be saved: \(error.localizedDescription)"
        }
    }

    /// Makes the small pictures of the open panel again, a moment after its cut-outs or words changed.
    /// Waiting keeps typing in a bubble from redrawing them on every letter.
    private func refreshPanelThumbnailsSoon() {
        thumbnailTask?.cancel()
        let panel = currentPanel.id
        thumbnailTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 400_000_000)
            guard let self, !Task.isCancelled, let at = self.project.panels.firstIndex(where: { $0.id == panel }) else { return }
            for frame in self.project.panels[at].frames {
                self.thumbnails[frame.id] = self.makeThumbnail(for: frame)
            }
        }
    }

    /// The same strokes as a drawing with a new identity.
    /// PencilKit treats two drawings with one identity as versions of one document: handed the second, the canvas
    /// puts back the strokes drawn in it since the first. Frames made with "Copy previous" or Duplicate, and the
    /// earlier versions of a frame, share an identity on disk, so the next stroke after switching between them
    /// brought the other frame's strokes along. A drawing is therefore never shown with the identity it was read with.
    private static func fresh(_ drawing: PKDrawing) -> PKDrawing {
        PKDrawing(strokes: drawing.strokes)
    }

    private func loadCurrent() {
        selectedFrame = min(max(selectedFrame, 0), currentPanel.frames.count - 1)
        // Every way to another panel, another frame or the scene's background comes through here.
        penFollowsPage()
        if let scene = editingBackground {
            if let data = try? Data(contentsOf: store.backgroundDrawingURL(project: project.id, scene: scene)), let loaded = try? PKDrawing(data: data) {
                drawing = Self.fresh(loaded)
            } else {
                drawing = PKDrawing()
            }
            layers = [FrameLayer(drawing: drawing)]
            activeLayer = 0
            layersBelow = nil
            layersAbove = nil
            dirty = false
            savedSinceLoad = false
            drawingToken = UUID()
            photoImage = nil
            onionPhoto = nil
            bubbleOverlay = nil
            // The scene's first panel shows faintly on top, so the background can be drawn to fit it.
            let first = project.panels.first(where: { $0.sceneID == scene })?.frames.first
            onionImage = first.flatMap { UIImage(contentsOfFile: store.imageURL(project: project.id, panel: $0.id).path) }
            return
        }
        refreshBubbleOverlay()
        let frame = currentFrame
        let stack = (try? Data(contentsOf: store.drawingURL(project: project.id, panel: frame.id))).flatMap { FrameLayers(data: $0) } ?? FrameLayers()
        put(stack)
        dirty = false
        savedSinceLoad = false
        photoImage = frame.photo == nil ? nil : UIImage(contentsOfFile: store.photoURL(project: project.id, frame: frame.id).path)
        refreshOnion()
    }

    private func refreshOnion() {
        var before: PanelFrame?
        if selectedFrame > 0 {
            before = currentPanel.frames[selectedFrame - 1]
        } else if selected > 0 {
            before = project.panels[selected - 1].frames.last
        }
        guard let before else {
            onionImage = nil
            onionPhoto = nil
            return
        }
        onionImage = UIImage(contentsOfFile: store.imageURL(project: project.id, panel: before.id).path)
        onionPhoto = before.photo == nil ? nil : UIImage(contentsOfFile: store.photoURL(project: project.id, frame: before.id).path)
    }

    // MARK: Panels

    func select(_ index: Int) {
        guard index != selected, project.panels.indices.contains(index) else { return }
        stopAudio()
        leave()
        selected = index
        selectedFrame = 0
        loadCurrent()
    }

    /// Moves to the next panel. On the last panel it adds a new empty one first.
    func nextPanel() {
        stopAudio()
        leave()
        if selected == project.panels.count - 1 {
            // The new panel joins the scene of the panel it follows.
            project.insertPanel(after: selected)
            persist()
        }
        selected += 1
        selectedFrame = 0
        loadCurrent()
    }

    var canCopyPrevious: Bool {
        selected > 0
    }

    var currentIsEmpty: Bool {
        layerStack.isEmpty
    }

    /// True when the open layer has nothing drawn on it.
    var openLayerIsEmpty: Bool {
        drawing.strokes.isEmpty
    }

    /// Replaces the open frame's drawing with a copy of the last drawing of the panel before.
    func copyPreviousPanel() {
        guard selected > 0, let source = project.panels[selected - 1].frames.last else { return }
        guard let data = try? Data(contentsOf: store.drawingURL(project: project.id, panel: source.id)), let copy = FrameLayers(data: data) else {
            message = "The previous panel has no drawing to copy."
            return
        }
        // New ids: the copy is another frame's layers from here on.
        put(FrameLayers(layers: copy.layers.map { FrameLayer(drawing: $0.drawing, hidden: $0.hidden) }, active: copy.active))
        dirty = true
        saveNow()
    }

    func deleteCurrentPanel() {
        stopAudio()
        // Saved first, so the panel in the trash holds the last strokes too.
        saveNow()
        let panel = currentPanel
        guard trashFiles(of: panel, at: selected, label: "Panel \(project.label(forPanelAt: selected))", orDelete: false) else { return }
        for frame in panel.frames {
            thumbnails[frame.id] = nil
        }
        for cutout in panel.cutouts {
            cutoutImages[cutout.id] = nil
        }
        if project.panels.count == 1 {
            project.panels = [Panel(sceneID: panel.sceneID)]
            selected = 0
        } else {
            project.panels.remove(at: selected)
            selected = min(selected, project.panels.count - 1)
        }
        selectedFrame = 0
        persist()
        refreshTrash()
        loadCurrent()
    }

    // MARK: Trash

    private func isBlank(_ frame: PanelFrame) -> Bool {
        guard frame.photo == nil else { return false }
        guard let data = try? Data(contentsOf: store.drawingURL(project: project.id, panel: frame.id)), let stack = FrameLayers(data: data) else { return true }
        return stack.isEmpty
    }

    /// True when a panel holds nothing a person made. Such a panel is not worth a place in the trash.
    private func isBlank(_ panel: Panel) -> Bool {
        guard panel.voiceDuration == nil, panel.sounds.isEmpty, panel.cutouts.isEmpty, panel.bubbles.isEmpty,
              panel.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        return panel.frames.allSatisfy { isBlank($0) }
    }

    private func refreshTrash() {
        trash = store.trash(project: project.id)
    }

    /// Moves a panel's files to the trash. False when that failed and the panel has to stay.
    /// With `orDelete` a failed move deletes the files instead, for a scene that is already being removed.
    private func trashFiles(of panel: Panel, at index: Int, label: String, orDelete: Bool) -> Bool {
        if isBlank(panel) {
            store.deletePanelFiles(project: project.id, panel: panel)
            return true
        }
        do {
            _ = try store.moveToTrash(panel: panel, index: index, label: label, project: project.id)
            return true
        } catch {
            if orDelete {
                store.deletePanelFiles(project: project.id, panel: panel)
                return true
            }
            message = "The panel could not be moved to the trash, so it was kept: \(error.localizedDescription)"
            return false
        }
    }

    /// Puts a deleted panel, frame or voice back where it was and opens it.
    func putBack(_ entry: TrashEntry) {
        stopAudio()
        saveNow()
        do {
            switch entry.kind {
            case .panel:
                guard var panel = entry.panel else { return }
                try store.restoreFiles(of: entry, project: project.id)
                // The app can stop between moving the files and saving the project without the panel. The panel is
                // then still in the project, and the files going back is all that was missing.
                guard !project.panels.contains(where: { $0.id == panel.id }) else { break }
                // Its scene may have been deleted since. The first scene takes it then.
                if !project.scenes.contains(where: { $0.id == panel.sceneID }) {
                    panel.sceneID = project.scenes[0].id
                }
                project.panels.insert(panel, at: min(max(entry.index, 0), project.panels.count))
                project.normalize()
                for cutout in panel.cutouts {
                    cutoutImages[cutout.id] = UIImage(contentsOfFile: store.cutoutURL(project: project.id, cutout: cutout.id).path)
                }
                for frame in panel.frames {
                    thumbnails[frame.id] = makeThumbnail(for: frame)
                }
                selected = project.panels.firstIndex(where: { $0.id == panel.id }) ?? selected
                selectedFrame = 0
            case .frame:
                guard let frame = entry.frame, let owner = entry.panelID else { return }
                guard let at = project.panels.firstIndex(where: { $0.id == owner }) else {
                    message = "The panel this frame belonged to was deleted. Put the panel back first, then the frame."
                    return
                }
                if let place = project.panels[at].frames.firstIndex(where: { $0.id == frame.id }) {
                    // A panel's only frame is emptied, not removed, so it is still there. What was drawn on it
                    // since goes to the trash in its place.
                    let now = project.panels[at].frames[place]
                    if isBlank(now) {
                        store.deleteFrameFiles(project: project.id, frame: now.id)
                    } else {
                        _ = try store.moveToTrash(frame: now, of: owner, index: place, label: "Panel \(project.label(forPanelAt: at)), frame \(place + 1), as it was before putting one back", project: project.id)
                    }
                    try store.restoreFiles(of: entry, project: project.id)
                    project.panels[at].frames[place] = frame
                    selectedFrame = place
                } else {
                    try store.restoreFiles(of: entry, project: project.id)
                    let place = min(max(entry.index, 0), project.panels[at].frames.count)
                    project.panels[at].frames.insert(frame, at: place)
                    selectedFrame = place
                }
                thumbnails[frame.id] = makeThumbnail(for: frame)
                selected = at
            case .voice:
                guard let owner = entry.panelID else { return }
                guard let at = project.panels.firstIndex(where: { $0.id == owner }) else {
                    message = "The panel this voice belonged to was deleted. Put the panel back first, then the voice."
                    return
                }
                if let length = project.panels[at].voiceDuration {
                    // The panel got another take since. That one goes to the trash in its place, so neither is lost.
                    _ = try store.moveToTrash(voiceOf: owner, duration: length, index: at, label: "Panel \(project.label(forPanelAt: at)), voice, as it was before putting one back", project: project.id)
                }
                try store.restoreFiles(of: entry, project: project.id)
                project.panels[at].voiceDuration = entry.voiceDuration ?? VoiceProcessor.duration(of: store.voiceURL(project: project.id, panel: owner))
                forgetUntrimmed(owner)
                selected = at
            }
        } catch {
            message = "It could not be put back: \(error.localizedDescription)"
            refreshTrash()
            return
        }
        persist()
        refreshTrash()
        loadCurrent()
    }

    func emptyTrash() {
        do {
            try store.emptyTrash(project: project.id)
        } catch {
            message = "The trash could not be emptied: \(error.localizedDescription)"
        }
        // The sync goes by the project's change date, and emptying the trash changes only files.
        persist()
        refreshTrash()
    }

    // MARK: Moving panels by drag

    /// Moves a panel to the place of another one, into that panel's scene.
    func movePanel(_ id: UUID, toPlaceOf target: UUID) {
        guard id != target, let from = project.panels.firstIndex(where: { $0.id == id }), let to = project.panels.firstIndex(where: { $0.id == target }) else { return }
        stopAudio()
        saveNow()
        let current = currentPanel.id
        var panel = project.panels.remove(at: from)
        panel.sceneID = project.panels[from < to ? to - 1 : to].sceneID
        // The old position of the target: after it when the panel came from before, in front of it when it came from after.
        project.panels.insert(panel, at: to)
        project.normalize()
        persist()
        selected = project.panels.firstIndex(where: { $0.id == current }) ?? selected
        refreshOnion()
    }

    /// Moves a panel to the end of another scene.
    func movePanel(_ id: UUID, toScene scene: UUID) {
        guard let from = project.panels.firstIndex(where: { $0.id == id }), project.panels[from].sceneID != scene,
              project.scenes.contains(where: { $0.id == scene }) else { return }
        stopAudio()
        saveNow()
        let current = currentPanel.id
        var panel = project.panels.remove(at: from)
        panel.sceneID = scene
        // `normalize` keeps the order inside a scene, so a panel added at the very end lands at the end of its scene.
        project.panels.append(panel)
        project.normalize()
        persist()
        selected = project.panels.firstIndex(where: { $0.id == current }) ?? selected
        refreshOnion()
    }

    func setTitle(_ title: String) {
        guard title != project.title else { return }
        project.title = title
        persist()
    }

    // MARK: Frames

    func selectFrame(_ index: Int) {
        guard index != selectedFrame, currentPanel.frames.indices.contains(index) else { return }
        stopAudio()
        leave()
        selectedFrame = index
        loadCurrent()
    }

    /// Adds an empty frame after the open one and opens it.
    func addFrame() {
        stopAudio()
        saveNow()
        project.panels[selected].frames.insert(PanelFrame(hold: currentFrame.hold), at: selectedFrame + 1)
        persist()
        selectedFrame += 1
        // An empty frame still shows the scene's background, the cut-outs and the words in its small picture.
        thumbnails[currentFrame.id] = makeThumbnail(for: currentFrame)
        loadCurrent()
    }

    /// Adds a copy of the open frame after it and opens the copy.
    func duplicateFrame() {
        stopAudio()
        saveNow()
        let source = currentFrame
        let copy = PanelFrame(hold: source.hold, photo: source.photo)
        let fm = FileManager.default
        let pairs = [
            (store.drawingURL(project: project.id, panel: source.id), store.drawingURL(project: project.id, panel: copy.id)),
            (store.imageURL(project: project.id, panel: source.id), store.imageURL(project: project.id, panel: copy.id)),
            (store.photoURL(project: project.id, frame: source.id), store.photoURL(project: project.id, frame: copy.id))
        ]
        for (from, to) in pairs where fm.fileExists(atPath: from.path) {
            try? fm.copyItem(at: from, to: to)
        }
        project.panels[selected].frames.insert(copy, at: selectedFrame + 1)
        persist()
        thumbnails[copy.id] = makeThumbnail(for: copy)
        selectedFrame += 1
        loadCurrent()
    }

    /// Removes the open frame. A panel's only frame is emptied instead.
    func deleteFrame() {
        stopAudio()
        saveNow()
        let frame = currentFrame
        if isBlank(frame) {
            store.deleteFrameFiles(project: project.id, frame: frame.id)
        } else {
            do {
                _ = try store.moveToTrash(frame: frame, of: currentPanel.id, index: selectedFrame, label: "Panel \(project.label(forPanelAt: selected)), frame \(selectedFrame + 1)", project: project.id)
            } catch {
                message = "The frame could not be moved to the trash, so it was kept: \(error.localizedDescription)"
                return
            }
        }
        thumbnails[frame.id] = nil
        if currentPanel.frames.count == 1 {
            project.panels[selected].frames[0].photo = nil
            // The frame stays, empty. On a black page that is a black picture, not none.
            thumbnails[frame.id] = makeThumbnail(for: currentPanel.frames[0])
        } else {
            project.panels[selected].frames.remove(at: selectedFrame)
            selectedFrame = min(selectedFrame, currentPanel.frames.count - 1)
        }
        persist()
        refreshTrash()
        loadCurrent()
    }

    /// Moves the open frame one place earlier (-1) or later (1) in its panel.
    func moveFrame(by step: Int) {
        let target = selectedFrame + step
        guard currentPanel.frames.indices.contains(target) else { return }
        stopAudio()
        saveNow()
        project.panels[selected].frames.swapAt(selectedFrame, target)
        selectedFrame = target
        persist()
        refreshOnion()
    }

    func toggleOnion() {
        onionShown.toggle()
        UserDefaults.standard.set(onionShown, forKey: "draw.onion")
    }

    /// Makes the panel's loop start at a frame. The frames before it play once. 0 makes all frames loop.
    func setLoopStart(_ index: Int) {
        let start = min(max(index, 0), max(currentPanel.frames.count - 1, 0))
        guard start != currentPanel.loopStart else { return }
        project.panels[selected].loopStart = start
        persist()
    }

    /// Makes the open frame stay on screen for more or fewer animation steps.
    func changeHold(by steps: Int) {
        let hold = min(max(currentFrame.hold + steps, 1), EditorModel.maxHold)
        guard hold != currentFrame.hold else { return }
        project.panels[selected].frames[selectedFrame].hold = hold
        persist()
    }

    // MARK: Pictures

    /// Puts a photo or screenshot under a drawing. It goes on the open frame when that frame is empty,
    /// otherwise on a new frame after it, so taking photo after photo builds a stop-motion sequence.
    func addPicture(_ image: UIImage, use: PhotoUse) {
        stopAudio()
        saveNow()
        if !(layerStack.isEmpty && currentFrame.photo == nil) {
            project.panels[selected].frames.insert(PanelFrame(hold: currentFrame.hold), at: selectedFrame + 1)
            selectedFrame += 1
        }
        let frame = currentFrame
        // Drawn into a new bitmap so the saved file is upright whatever way the camera was held, and no larger than needed.
        let limit: CGFloat = 2560
        let scale = min(1, limit / max(image.size.width, image.size.height, 1))
        let size = CGSize(width: max(1, (image.size.width * scale).rounded()), height: max(1, (image.size.height * scale).rounded()))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let upright = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        do {
            guard let data = upright.jpegData(compressionQuality: 0.85) else { throw CocoaError(.fileWriteUnknown) }
            try FileManager.default.createDirectory(at: store.panelsDirectory(project.id), withIntermediateDirectories: true)
            try data.write(to: store.photoURL(project: project.id, frame: frame.id), options: .atomic)
            project.panels[selected].frames[selectedFrame].photo = use
            persist()
            thumbnails[frame.id] = makeThumbnail(for: currentFrame)
        } catch {
            message = "The picture could not be saved: \(error.localizedDescription)"
            persist()
        }
        loadCurrent()
    }

    /// The picture the next stop-motion photo is lined up against: the open frame as the video shows it, or the
    /// frame before it while the open frame is still empty. nil when there is nothing yet.
    func pictureToLineUpWith() -> UIImage? {
        saveNow()
        var frame: PanelFrame? = currentFrame
        if layerStack.isEmpty && currentFrame.photo == nil {
            if selectedFrame > 0 {
                frame = currentPanel.frames[selectedFrame - 1]
            } else if selected > 0 {
                frame = project.panels[selected - 1].frames.last
            } else {
                frame = nil
            }
        }
        return frame.flatMap { makeThumbnail(for: $0, width: 1280, overlays: false) }
    }

    /// Adds the frames of an animated picture or a video after the open frame, each as that frame's picture and
    /// held for its own number of steps. The first goes on the open frame when that is still empty.
    func addFrames(_ frames: [FrameImport.Frame], use: PhotoUse) {
        guard !frames.isEmpty else { return }
        stopAudio()
        saveNow()
        let fm = FileManager.default
        try? fm.createDirectory(at: store.panelsDirectory(project.id), withIntermediateDirectories: true)
        var position = selectedFrame
        var onOpenFrame = layerStack.isEmpty && currentFrame.photo == nil
        var written: [PanelFrame] = []
        for item in frames {
            // A photo file is a JPEG, which has no see-through parts: they are painted white, as the page is.
            let size = CGSize(width: item.image.width, height: item.image.height)
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            format.opaque = true
            let flat = UIGraphicsImageRenderer(size: size, format: format).image { context in
                UIColor.white.setFill()
                context.fill(CGRect(origin: .zero, size: size))
                UIImage(cgImage: item.image).draw(in: CGRect(origin: .zero, size: size))
            }
            guard let data = flat.jpegData(compressionQuality: 0.85) else { continue }
            var frame = onOpenFrame ? currentPanel.frames[position] : PanelFrame()
            frame.hold = min(max(item.hold, 1), EditorModel.maxHold)
            frame.photo = use
            do {
                try data.write(to: store.photoURL(project: project.id, frame: frame.id), options: .atomic)
            } catch {
                message = "A frame could not be saved: \(error.localizedDescription)"
                break
            }
            if onOpenFrame {
                project.panels[selected].frames[position] = frame
                onOpenFrame = false
            } else {
                position += 1
                project.panels[selected].frames.insert(frame, at: position)
            }
            written.append(frame)
        }
        guard !written.isEmpty else { return }
        persist()
        for frame in written {
            thumbnails[frame.id] = makeThumbnail(for: frame)
        }
        selectedFrame = position
        loadCurrent()
    }

    func setPhotoUse(_ use: PhotoUse) {
        guard currentFrame.photo != nil, currentFrame.photo != use else { return }
        project.panels[selected].frames[selectedFrame].photo = use
        persist()
        thumbnails[currentFrame.id] = makeThumbnail(for: currentFrame)
    }

    func removePicture() {
        guard currentFrame.photo != nil else { return }
        try? FileManager.default.removeItem(at: store.photoURL(project: project.id, frame: currentFrame.id))
        project.panels[selected].frames[selectedFrame].photo = nil
        persist()
        photoImage = nil
        thumbnails[currentFrame.id] = makeThumbnail(for: currentFrame)
    }

    // MARK: Storyboard and Script

    func setText(_ text: String, at index: Int) {
        guard project.panels.indices.contains(index), project.panels[index].text != text else { return }
        project.panels[index].text = text
        persist()
    }

    func addPanel(inScene scene: UUID) {
        stopAudio()
        saveNow()
        selected = project.addPanel(inScene: scene)
        selectedFrame = 0
        persist()
        loadCurrent()
    }

    /// Adds a scene with one empty panel and returns the scene's id.
    @discardableResult
    func addScene() -> UUID? {
        stopAudio()
        saveNow()
        selected = project.addScene()
        selectedFrame = 0
        persist()
        loadCurrent()
        return currentPanel.sceneID
    }

    /// Adds a scene with one panel for each paragraph of the text. Returns how many panels it made.
    @discardableResult
    func importScript(_ text: String, title: String) -> Int {
        let blocks = ScriptText.blocks(from: text)
        guard !blocks.isEmpty else {
            message = "That file has no text to turn into panels."
            return 0
        }
        stopAudio()
        saveNow()
        selected = project.addScene(title: title, texts: blocks)
        selectedFrame = 0
        persist()
        loadCurrent()
        return blocks.count
    }

    func renameScene(_ scene: UUID, to title: String) {
        guard let index = project.scenes.firstIndex(where: { $0.id == scene }), project.scenes[index].title != title else { return }
        project.scenes[index].title = title
        persist()
    }

    /// Removes a scene with its panels, drawings and voices. The last scene stays.
    func deleteScene(_ scene: UUID) {
        guard project.scenes.count > 1 else { return }
        stopAudio()
        let current = currentPanel
        saveNow()
        let title = project.scenes.first(where: { $0.id == scene })?.title ?? ""
        let places = project.panelIndices(in: scene)
        let labels = places.map { "Panel \(project.label(forPanelAt: $0)) of \"\(title)\"" }
        store.deleteBackgroundFiles(project: project.id, scene: scene)
        backgroundImages[scene] = nil
        for (offset, panel) in project.removeScene(scene).enumerated() {
            _ = trashFiles(of: panel, at: offset < places.count ? places[offset] : 0, label: offset < labels.count ? labels[offset] : "Panel", orDelete: true)
            for frame in panel.frames {
                thumbnails[frame.id] = nil
            }
            for cutout in panel.cutouts {
                cutoutImages[cutout.id] = nil
            }
        }
        persist()
        refreshTrash()
        if let kept = project.panels.firstIndex(where: { $0.id == current.id }) {
            selected = kept
        } else {
            selected = min(selected, project.panels.count - 1)
            selectedFrame = 0
        }
        loadCurrent()
    }

    /// Moves a panel one place earlier (-1) or later (+1) inside its scene.
    func movePanel(at index: Int, by step: Int) {
        stopAudio()
        saveNow()
        let current = currentPanel.id
        guard project.movePanel(at: index, by: step) != nil else { return }
        persist()
        selected = project.panels.firstIndex(where: { $0.id == current }) ?? selected
        refreshOnion()
    }

    func deletePanel(at index: Int) {
        select(index)
        deleteCurrentPanel()
    }

    /// Adds a copy of a panel right after it and opens the copy: its frames with their drawings, layers and
    /// photos, its cut-outs, its words, its text and its pan or zoom. The voice and the sounds stay with the
    /// original; a copy that said the same thing again would only have to be cleared.
    func duplicatePanel(at index: Int) {
        guard project.panels.indices.contains(index) else { return }
        stopAudio()
        leave()
        let source = project.panels[index]
        let fm = FileManager.default
        var copy = source
        copy.id = UUID()
        copy.voiceDuration = nil
        copy.sounds = []
        var files: [(URL, URL)] = []
        copy.frames = source.frames.enumerated().map { position, frame in
            // A panel's first frame carries the panel's own id, as in every panel the app makes.
            let twin = PanelFrame(id: position == 0 ? copy.id : UUID(), hold: frame.hold, photo: frame.photo)
            files.append((store.drawingURL(project: project.id, panel: frame.id), store.drawingURL(project: project.id, panel: twin.id)))
            files.append((store.imageURL(project: project.id, panel: frame.id), store.imageURL(project: project.id, panel: twin.id)))
            files.append((store.photoURL(project: project.id, frame: frame.id), store.photoURL(project: project.id, frame: twin.id)))
            return twin
        }
        copy.cutouts = source.cutouts.map { cutout in
            var twin = cutout
            twin.id = UUID()
            files.append((store.cutoutURL(project: project.id, cutout: cutout.id), store.cutoutURL(project: project.id, cutout: twin.id)))
            files.append((store.cutoutOpenURL(project: project.id, cutout: cutout.id), store.cutoutOpenURL(project: project.id, cutout: twin.id)))
            cutoutImages[twin.id] = cutoutImages[cutout.id]
            openImages[twin.id] = openImages[cutout.id]
            return twin
        }
        copy.bubbles = source.bubbles.map { bubble in
            var twin = bubble
            twin.id = UUID()
            return twin
        }
        do {
            for (from, to) in files where fm.fileExists(atPath: from.path) {
                try fm.copyItem(at: from, to: to)
            }
        } catch {
            for (_, to) in files {
                try? fm.removeItem(at: to)
            }
            message = "The panel could not be copied: \(error.localizedDescription)"
            return
        }
        project.panels.insert(copy, at: index + 1)
        persist()
        for frame in copy.frames {
            thumbnails[frame.id] = makeThumbnail(for: frame)
        }
        selected = index + 1
        selectedFrame = 0
        loadCurrent()
    }

    func setTitleCard(_ card: TextCard) {
        guard card != project.titleCard else { return }
        project.titleCard = card
        persist()
    }

    func setEndCard(_ card: TextCard) {
        guard card != project.endCard else { return }
        project.endCard = card
        persist()
    }

    func setShowCaptions(_ on: Bool) {
        guard on != project.showCaptions else { return }
        project.showCaptions = on
        persist()
    }

    func setWordCaptions(_ on: Bool) {
        guard on != project.wordCaptions else { return }
        project.wordCaptions = on
        persist()
    }

    /// The line that stays over the picture for the whole video, in a shape that has bands.
    func setHeadline(_ text: String) {
        guard text != project.headline else { return }
        project.headline = text
        persist()
    }

    /// Leaves a panel out of its scene's background, or puts it back in: a close-up does not want the wide
    /// background of its scene under it.
    /// Makes a panel's page black or white again. A black page is for a screen of white words or a night shot.
    func setBlackPage(_ black: Bool, at index: Int) {
        guard project.panels.indices.contains(index), project.panels[index].blackPage != black else { return }
        project.panels[index].blackPage = black
        persist()
        for frame in project.panels[index].frames {
            thumbnails[frame.id] = makeThumbnail(for: frame)
        }
        if index == selected { penFollowsPage() }
    }

    /// Keeps the pen out of the page's own color whenever a page comes up: black ink on a black page and white
    /// ink on a white one leave marks nobody can see. Picking that color afterwards still works, to paint over a
    /// line; it lasts until another page comes up.
    private func penFollowsPage() {
        let white = EditorModel.palette.count - 1
        if pageIsBlack, colorIndex == 0 { colorIndex = white }
        if !pageIsBlack, colorIndex == white { colorIndex = 0 }
    }

    /// The color of the open panel's page. The scene background is always drawn on white.
    var pageIsBlack: Bool {
        editingBackground == nil && currentPanel.blackPage
    }

    func setWithoutBackground(_ off: Bool, at index: Int) {
        guard project.panels.indices.contains(index), project.panels[index].withoutBackground != off else { return }
        project.panels[index].withoutBackground = off
        persist()
        for frame in project.panels[index].frames {
            thumbnails[frame.id] = makeThumbnail(for: frame)
        }
    }

    func toggleRecording(at index: Int) async {
        if countdown != nil {
            countCancelled = true
            return
        }
        if recorder.isRecording {
            stopAudio()
            return
        }
        select(index)
        await toggleRecording()
    }

    func playVoice(at index: Int) {
        if playback.isPlaying, index == selected {
            playback.stop()
            return
        }
        select(index)
        playVoice()
    }

    func deleteVoice(at index: Int) {
        select(index)
        deleteVoice()
    }

    /// Starts or stops one take for a whole scene. On stop the take is split at its pauses,
    /// and the parts go to the scene's panels in order.
    func toggleSceneRecording(_ scene: UUID) async {
        if countdown != nil {
            countCancelled = true
            return
        }
        if recorder.isRecording {
            stopAudio()
            return
        }
        playback.stop()
        guard await recorder.requestPermission() else {
            microphoneDenied = true
            return
        }
        microphoneDenied = false
        countingScene = scene
        let go = await countIn()
        countingScene = nil
        guard go else { return }
        let take = FileManager.default.temporaryDirectory.appendingPathComponent("scene-take-\(UUID().uuidString).m4a")
        do {
            try recorder.start(to: take, reduceNoise: reduceNoise)
            pendingTake = take
            sceneRecording = scene
        } catch {
            message = "Recording could not start: \(error.localizedDescription)"
        }
    }

    private func finishSceneRecording() {
        recorder.stop()
        guard let take = pendingTake, let scene = sceneRecording else { return }
        pendingTake = nil
        sceneRecording = nil
        defer { try? FileManager.default.removeItem(at: take) }
        do {
            let indices = project.panelIndices(in: scene)
            let parts = VoiceSplitter.assign(try VoiceSplitter.speechSegments(in: take), toPanels: indices.count)
            guard !parts.isEmpty else {
                message = "No speech was found in that take. Nothing was changed."
                return
            }
            try FileManager.default.createDirectory(at: store.panelsDirectory(project.id), withIntermediateDirectories: true)
            let targets = Array(indices.prefix(parts.count))
            let outputs = targets.map { store.voiceURL(project: project.id, panel: project.panels[$0].id) }
            try VoiceSplitter.cut(take, ranges: parts, to: outputs)
            for (offset, index) in targets.enumerated() {
                project.panels[index].voiceDuration = VoiceProcessor.duration(of: outputs[offset])
                project.panels[index].voiceClean = reduceNoise
            }
            persist()
            if parts.count < indices.count {
                message = "Found \(parts.count) spoken \(parts.count == 1 ? "part" : "parts") for \(indices.count) panels. The first \(parts.count == 1 ? "panel" : "\(parts.count) panels") got a voice; pause longer between panels to split more."
            }
        } catch {
            message = "The take could not be split: \(error.localizedDescription)"
        }
    }

    // MARK: Voice

    var voiceURL: URL {
        store.voiceURL(project: project.id, panel: currentPanel.id)
    }

    func voiceURL(at index: Int) -> URL {
        store.voiceURL(project: project.id, panel: project.panels[index].id)
    }

    /// Counts 3, 2, 1 before a voice recording when that setting is on. False when the count was called off.
    private func countIn() async -> Bool {
        guard UserDefaults.standard.bool(forKey: "settings.countIn") else { return true }
        countCancelled = false
        for number in [3, 2, 1] {
            countdown = number
            try? await Task.sleep(nanoseconds: 700_000_000)
            if countCancelled { break }
        }
        countdown = nil
        return !countCancelled
    }

    /// Whether voice takes go through the system's noise reduction. Sound effects never do: it is tuned for speech.
    private var reduceNoise: Bool {
        AppSettings.reduceNoiseIsOn
    }

    func toggleRecording() async {
        if countdown != nil {
            countCancelled = true
            return
        }
        if recorder.isRecording {
            stopAudio()
            return
        }
        playback.stop()
        guard await recorder.requestPermission() else {
            microphoneDenied = true
            return
        }
        microphoneDenied = false
        guard await countIn() else { return }
        let take = FileManager.default.temporaryDirectory.appendingPathComponent("take-\(UUID().uuidString).m4a")
        do {
            try recorder.start(to: take, reduceNoise: reduceNoise)
            pendingTake = take
        } catch {
            message = "Recording could not start: \(error.localizedDescription)"
        }
    }

    private func finishRecording() {
        recorder.stop()
        guard let take = pendingTake else { return }
        pendingTake = nil
        let fm = FileManager.default
        let length = VoiceProcessor.duration(of: take)
        guard length >= 0.2 else {
            try? fm.removeItem(at: take)
            message = "That take was too short to keep."
            return
        }
        do {
            try fm.createDirectory(at: store.panelsDirectory(project.id), withIntermediateDirectories: true)
            try? fm.removeItem(at: voiceURL)
            try fm.moveItem(at: take, to: voiceURL)
            project.panels[selected].voiceDuration = length
            // The system's noise reduction works while the take is made. The clean-up works on what is left, and
            // is all there is where the system's is missing, so a new take starts with it when noise is to be reduced.
            project.panels[selected].voiceClean = reduceNoise
            forgetUntrimmed(currentPanel.id)
            persist()
        } catch {
            message = "The take could not be saved: \(error.localizedDescription)"
        }
    }

    /// Has the iPad's own voice say a panel's text and keeps that as the panel's take.
    /// True when the panel got a voice.
    /// With `replacing` false a panel that has a voice, or gets one while the iPad speaks, keeps it.
    @discardableResult
    func speakText(at index: Int, replacing: Bool = true) async -> Bool {
        guard project.panels.indices.contains(index), speakingPanel == nil, !recorder.isRecording else { return false }
        if !replacing, project.panels[index].voiceDuration != nil { return true }
        let panel = project.panels[index].id
        let text = project.panels[index].text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            message = "This panel has no text to speak. Type its line first."
            return false
        }
        stopAudio()
        speakingPanel = panel
        defer { speakingPanel = nil }
        let fm = FileManager.default
        let spoken = fm.temporaryDirectory.appendingPathComponent("spoken-\(UUID().uuidString).m4a")
        do {
            try await speaker.write(text, voice: speechVoice, to: spoken)
            // The project can change while the voice speaks: the panel is found again by its id.
            guard let now = project.panels.firstIndex(where: { $0.id == panel }) else {
                try? fm.removeItem(at: spoken)
                return false
            }
            if !replacing, project.panels[now].voiceDuration != nil {
                try? fm.removeItem(at: spoken)
                return true
            }
            let file = store.voiceURL(project: project.id, panel: panel)
            try fm.createDirectory(at: store.panelsDirectory(project.id), withIntermediateDirectories: true)
            try? fm.removeItem(at: file)
            try fm.moveItem(at: spoken, to: file)
            project.panels[now].voiceDuration = VoiceProcessor.duration(of: file)
            // The iPad's own voice comes without a room around it.
            project.panels[now].voiceClean = false
            forgetUntrimmed(panel)
            persist()
            return true
        } catch {
            try? fm.removeItem(at: spoken)
            message = "The text could not be spoken: \(error.localizedDescription)"
            return false
        }
    }

    func setSpeechVoice(_ id: String?) {
        speechVoice = id
        if let id {
            UserDefaults.standard.set(id, forKey: "speech.voice")
        } else {
            UserDefaults.standard.removeObject(forKey: "speech.voice")
        }
    }

    /// Says a short text out loud in one of the speech voices, to try it.
    func hearSpeechVoice(_ id: String?, saying text: String) {
        guard speakingPanel == nil, !recorder.isRecording else { return }
        stopAudio()
        speaker.hear(text, voice: id)
    }

    func stopHearingSpeechVoice() {
        speaker.stopHearing()
    }

    func playVoice() {
        guard currentPanel.voiceDuration != nil else { return }
        if playback.isPlaying {
            playback.stop()
            return
        }
        do {
            try playback.play(url: voiceURL, effect: currentPanel.voiceEffect, room: currentPanel.voiceRoom, clean: currentPanel.voiceClean, volume: currentPanel.voiceVolume)
        } catch {
            message = "The voice could not be played: \(error.localizedDescription)"
        }
    }

    /// Moves the open panel's take to the trash, where it stays for 30 days as a deleted panel does.
    func deleteVoice() {
        playback.stop()
        guard let length = currentPanel.voiceDuration else { return }
        do {
            _ = try store.moveToTrash(voiceOf: currentPanel.id, duration: length, index: selected, label: "Panel \(project.label(forPanelAt: selected)), voice", project: project.id)
        } catch {
            message = "The voice could not be moved to the trash, so it was kept: \(error.localizedDescription)"
            return
        }
        project.panels[selected].voiceDuration = nil
        forgetUntrimmed(currentPanel.id)
        persist()
        refreshTrash()
    }

    // MARK: Trimming a take or a sound

    /// True when the open panel's take can go back to what it was before it was cut.
    var canUndoTrim: Bool {
        untrimmed[currentPanel.id] != nil
    }

    func canUndoTrim(sound: UUID) -> Bool {
        untrimmed[sound] != nil
    }

    private func forgetUntrimmed(_ id: UUID) {
        if let kept = untrimmed.removeValue(forKey: id) {
            try? FileManager.default.removeItem(at: kept)
        }
    }

    /// Replaces an audio file by one stretch of itself. The file as it was before the first cut is kept aside
    /// for undo, outside the project so no stray file is left in it.
    private func cut(_ file: URL, to range: ClosedRange<Double>, keeping id: UUID) throws {
        try cut(file, toParts: [range], keeping: id)
    }

    /// Replaces a recording with the given stretches of it, joined. The recording as it was is kept for Undo.
    private func cut(_ file: URL, toParts ranges: [ClosedRange<Double>], keeping id: UUID) throws {
        let fm = FileManager.default
        let trimmed = fm.temporaryDirectory.appendingPathComponent("trim-\(UUID().uuidString).m4a")
        try VoiceSplitter.join(file, ranges: ranges, to: trimmed)
        if untrimmed[id] == nil {
            let kept = fm.temporaryDirectory.appendingPathComponent("untrimmed-\(id.uuidString).m4a")
            try? fm.removeItem(at: kept)
            try fm.moveItem(at: file, to: kept)
            untrimmed[id] = kept
        } else {
            try fm.removeItem(at: file)
        }
        try fm.moveItem(at: trimmed, to: file)
    }

    /// The stretch of a recording from its first sound to its last. nil, with a message, when cutting to it would change nothing.
    private func soundingRange(of file: URL) throws -> ClosedRange<Double>? {
        let segments = try VoiceSplitter.speechSegments(in: file)
        guard let first = segments.first, let last = segments.last else {
            message = "It is quiet all the way through, so there is nothing to trim to."
            return nil
        }
        let length = VoiceProcessor.duration(of: file)
        let range = first.lowerBound...last.upperBound
        // Less than this is not worth a second encode.
        guard range.lowerBound + (length - range.upperBound) >= 0.15 else {
            message = "It already starts and ends with sound, so there is nothing to trim."
            return nil
        }
        return range
    }

    /// Cuts the quiet stretch before the first sound and after the last one off the open panel's take.
    func trimVoice() {
        guard currentPanel.voiceDuration != nil else { return }
        playback.stop()
        do {
            guard let range = try soundingRange(of: voiceURL) else { return }
            try cut(voiceURL, to: range, keeping: currentPanel.id)
            project.panels[selected].voiceDuration = VoiceProcessor.duration(of: voiceURL)
            persist()
        } catch {
            message = "The take could not be trimmed: \(error.localizedDescription)"
        }
    }

    /// Cuts a tenth of a second off the start or the end of the open panel's take, for a click or a breath
    /// that "Trim silence" counts as sound.
    func shortenVoice(atStart: Bool) {
        guard currentPanel.voiceDuration != nil else { return }
        playback.stop()
        let length = VoiceProcessor.duration(of: voiceURL)
        guard length > 0.4 else {
            message = "The take is too short to cut more off it."
            return
        }
        do {
            try cut(voiceURL, to: atStart ? 0.1...length : 0...(length - 0.1), keeping: currentPanel.id)
            project.panels[selected].voiceDuration = VoiceProcessor.duration(of: voiceURL)
            persist()
        } catch {
            message = "The take could not be cut: \(error.localizedDescription)"
        }
    }

    /// The open panel's take as bars from 0 to 1 for drawing it, and its length in seconds.
    func voiceBars(_ count: Int) -> (bars: [Double], length: Double) {
        (VoiceLevels(of: voiceURL).bars(count), VoiceProcessor.duration(of: voiceURL))
    }

    /// Plays one stretch of the open panel's take, to hear what a cut would take out.
    func playVoicePart(_ part: ClosedRange<Double>) {
        guard currentPanel.voiceDuration != nil else { return }
        if playback.isPlaying {
            playback.stop()
            return
        }
        do {
            try playback.play(url: voiceURL, from: part.lowerBound, to: part.upperBound)
        } catch {
            message = "The voice could not be played: \(error.localizedDescription)"
        }
    }

    /// Cuts a stretch out of the open panel's take and joins what is left, for a cough or a false start in the
    /// middle. False, with a message, when nothing was cut.
    @discardableResult
    func cutOutOfVoice(_ part: ClosedRange<Double>) -> Bool {
        guard currentPanel.voiceDuration != nil else { return false }
        playback.stop()
        let length = VoiceProcessor.duration(of: voiceURL)
        let from = min(max(part.lowerBound, 0), length)
        let to = min(max(part.upperBound, from), length)
        // A hair under the 0.05 s the markers stop at, which does not always survive the arithmetic as 0.05.
        guard to - from >= 0.045 else {
            message = "Mark a longer part to cut out."
            return false
        }
        guard length - (to - from) >= 0.3 else {
            message = "That would leave almost nothing of the take. Delete the take instead."
            return false
        }
        var kept: [ClosedRange<Double>] = []
        if from > 0.01 {
            kept.append(0...from)
        }
        if length - to > 0.01 {
            kept.append(to...length)
        }
        do {
            try cut(voiceURL, toParts: kept, keeping: currentPanel.id)
            project.panels[selected].voiceDuration = VoiceProcessor.duration(of: voiceURL)
            persist()
            return true
        } catch {
            message = "The part could not be cut out: \(error.localizedDescription)"
            return false
        }
    }

    /// Puts the open panel's take back as it was recorded.
    func undoTrim() {
        let panel = currentPanel.id
        guard let kept = untrimmed[panel] else { return }
        playback.stop()
        let fm = FileManager.default
        do {
            try? fm.removeItem(at: voiceURL)
            try fm.moveItem(at: kept, to: voiceURL)
            untrimmed[panel] = nil
            project.panels[selected].voiceDuration = VoiceProcessor.duration(of: voiceURL)
            persist()
        } catch {
            message = "The take could not be put back: \(error.localizedDescription)"
        }
    }

    /// Cuts the quiet stretch before and after a sound of the open panel.
    func trimSound(_ id: UUID) {
        guard let index = currentPanel.sounds.firstIndex(where: { $0.id == id }) else { return }
        playback.stop()
        let file = store.soundURL(project: project.id, sound: id)
        do {
            guard let range = try soundingRange(of: file) else { return }
            try cut(file, to: range, keeping: id)
            project.panels[selected].sounds[index].duration = VoiceProcessor.duration(of: file)
            persist()
        } catch {
            message = "The sound could not be trimmed: \(error.localizedDescription)"
        }
    }

    func undoTrim(sound id: UUID) {
        guard let kept = untrimmed[id], let index = currentPanel.sounds.firstIndex(where: { $0.id == id }) else { return }
        playback.stop()
        let fm = FileManager.default
        let file = store.soundURL(project: project.id, sound: id)
        do {
            try? fm.removeItem(at: file)
            try fm.moveItem(at: kept, to: file)
            untrimmed[id] = nil
            project.panels[selected].sounds[index].duration = VoiceProcessor.duration(of: file)
            persist()
        } catch {
            message = "The sound could not be put back: \(error.localizedDescription)"
        }
    }

    func setEffect(_ effect: VoiceEffect) {
        guard effect != currentPanel.voiceEffect else { return }
        playback.stop()
        project.panels[selected].voiceEffect = effect
        persist()
    }

    /// Puts the open panel's voice in a room. The take is kept as recorded; the room is added when it plays.
    func setRoom(_ room: VoiceRoom) {
        guard room != currentPanel.voiceRoom else { return }
        playback.stop()
        project.panels[selected].voiceRoom = room
        persist()
    }

    /// Takes steady background noise out of the open panel's voice, or leaves it in.
    func setVoiceClean(_ on: Bool) {
        guard on != currentPanel.voiceClean else { return }
        playback.stop()
        project.panels[selected].voiceClean = on
        persist()
    }

    private func stopAudio() {
        if countdown != nil {
            countCancelled = true
        }
        if recorder.isRecording {
            if sceneRecording != nil {
                finishSceneRecording()
            } else if soundRecording {
                finishSoundRecording()
            } else {
                finishRecording()
            }
        }
        playback.stop()
    }

    // MARK: Sounds, music and movement

    func setMotion(_ motion: PanelMotion) {
        guard motion != currentPanel.motion else { return }
        project.panels[selected].motion = motion
        persist()
    }

    /// Sets whether the open panel's picture comes up out of black at its start and goes to black at its end.
    func setFade(in fadeIn: Bool, out fadeOut: Bool) {
        guard fadeIn != currentPanel.fadeIn || fadeOut != currentPanel.fadeOut else { return }
        project.panels[selected].fadeIn = fadeIn
        project.panels[selected].fadeOut = fadeOut
        // A panel comes up out of black or out of the panel before it, not both.
        if fadeIn { project.panels[selected].dissolveIn = false }
        persist()
    }

    /// Makes the open panel's picture come up out of the last picture of the panel before it, where there
    /// would be a cut.
    func setDissolve(_ on: Bool) {
        guard on != currentPanel.dissolveIn else { return }
        project.panels[selected].dissolveIn = on
        if on { project.panels[selected].fadeIn = false }
        persist()
    }

    /// Sets how loud the open panel's voice plays, as a factor on how it was recorded.
    func setVoiceVolume(_ volume: Double) {
        let wanted = (min(max(volume, Panel.volumes.lowerBound), Panel.volumes.upperBound) * 100).rounded() / 100
        guard abs(wanted - currentPanel.voiceVolume) > 0.001 else { return }
        playback.stop()
        project.panels[selected].voiceVolume = wanted
        persist()
    }

    /// Sets every voice's volume so that all of them play at about one level, and says what it did.
    func evenVoices() -> String {
        playback.stop()
        let voiced = project.panels.indices.filter { project.panels[$0].voiceDuration != nil }
        guard voiced.count > 1 else {
            return voiced.isEmpty ? "No panel has a voice yet." : "Only one panel has a voice, so there is nothing to even out."
        }
        let volumes = VoiceLoudness.evened(voiced.map { VoiceLoudness(of: store.voiceURL(project: project.id, panel: project.panels[$0].id)) })
        var changed = 0
        for (place, index) in voiced.enumerated() where abs(project.panels[index].voiceVolume - volumes[place]) > 0.001 {
            project.panels[index].voiceVolume = volumes[place]
            changed += 1
        }
        guard changed > 0 else { return "The \(voiced.count) voices already play at one level." }
        persist()
        let lowest = Int(((volumes.min() ?? 1) * 100).rounded())
        let highest = Int(((volumes.max() ?? 1) * 100).rounded())
        return "Set \(changed) of \(voiced.count) voices. Their volumes now run from \(lowest) to \(highest) percent of how they were recorded."
    }

    /// A painter for the video's picture at any moment, as the project is now. The open drawing is saved first,
    /// since the painter reads the drawings from disk.
    func makeMoments() -> StoryMoments {
        saveNow()
        return StoryMoments(project: project, store: store, shape: videoShape)
    }

    /// The video's sound alone, in a temporary file, for playing under the playhead. nil when the project has no sound.
    func mixPreviewSound() async throws -> URL? {
        saveNow()
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("timeline-sound-\(UUID().uuidString).m4a")
        return try await VideoExporter(shape: videoShape).mixSound(project: project, store: store, to: url) ? url : nil
    }

    /// Places the open panel's close part: the part a close-up shows and a zoom goes to or comes from. `x` and `y`
    /// are its middle and `width` its size, all as shares of the picture. `done` is false while a finger still
    /// drags it, so the project file is written once, when the finger lifts.
    func setClosePart(x: Double, y: Double, width: Double, done: Bool = true) {
        let width = min(max(width, Panel.closeWidths.lowerBound), Panel.closeWidths.upperBound)
        // The middle is kept where the part fits in the picture. Left further out it would show the same part,
        // and the next drag back would do nothing until the finger had covered the difference.
        project.panels[selected].zoomX = min(max(x, width / 2), 1 - width / 2)
        project.panels[selected].zoomY = min(max(y, width / 2), 1 - width / 2)
        project.panels[selected].zoomWidth = width
        if done { persist() }
    }

    /// Starts or stops recording a sound effect for the open panel.
    func toggleSoundRecording() async {
        guard countdown == nil else { return }
        if recorder.isRecording {
            stopAudio()
            return
        }
        playback.stop()
        guard await recorder.requestPermission() else {
            microphoneDenied = true
            return
        }
        microphoneDenied = false
        let take = FileManager.default.temporaryDirectory.appendingPathComponent("sound-\(UUID().uuidString).m4a")
        do {
            try recorder.start(to: take)
            pendingTake = take
            soundRecording = true
        } catch {
            message = "Recording could not start: \(error.localizedDescription)"
        }
    }

    private func finishSoundRecording() {
        recorder.stop()
        soundRecording = false
        guard let take = pendingTake else { return }
        pendingTake = nil
        let length = VoiceProcessor.duration(of: take)
        guard length >= 0.2 else {
            try? FileManager.default.removeItem(at: take)
            message = "That take was too short to keep."
            return
        }
        addSound(file: take, name: "Sound \(currentPanel.sounds.count + 1)", duration: length, move: true)
    }

    /// Puts an audio file on the open panel as a sound effect.
    private func addSound(file: URL, name: String, duration: Double, move: Bool) {
        let clip = SoundClip(name: name, duration: duration)
        let target = store.soundURL(project: project.id, sound: clip.id)
        do {
            try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            if move {
                try FileManager.default.moveItem(at: file, to: target)
            } else {
                try FileManager.default.copyItem(at: file, to: target)
            }
            project.panels[selected].sounds.append(clip)
            persist()
        } catch {
            message = "The sound could not be saved: \(error.localizedDescription)"
        }
    }

    /// Puts an audio file under the whole video as its music, replacing any music there was.
    private func setMusic(file: URL, name: String, duration: Double, move: Bool) {
        let clip = SoundClip(name: name, duration: duration, volume: 0.5)
        let target = store.soundURL(project: project.id, sound: clip.id)
        do {
            try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            if move {
                try FileManager.default.moveItem(at: file, to: target)
            } else {
                try FileManager.default.copyItem(at: file, to: target)
            }
            if let old = project.music {
                try? FileManager.default.removeItem(at: store.soundURL(project: project.id, sound: old.id))
            }
            project.music = clip
            persist()
        } catch {
            message = "The music could not be saved: \(error.localizedDescription)"
        }
    }

    /// Brings in a sound file from Files (MP3, WAV, M4A and so on) as an effect for the open panel or as the music.
    /// The file is rewritten as AAC so every sound in a project is the same kind of file.
    func importSound(from url: URL, asMusic: Bool) async {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let converted = FileManager.default.temporaryDirectory.appendingPathComponent("import-\(UUID().uuidString).m4a")
        do {
            let asset = AVURLAsset(url: url)
            guard let session = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetAppleM4A) else {
                message = "That file is not a sound this iPad can read."
                return
            }
            try await session.export(to: converted, as: .m4a)
            let name = url.deletingPathExtension().lastPathComponent
            let length = VoiceProcessor.duration(of: converted)
            if asMusic {
                setMusic(file: converted, name: name, duration: length, move: true)
            } else {
                addSound(file: converted, name: name, duration: length, move: true)
            }
        } catch {
            message = "That file could not be read as a sound: \(error.localizedDescription)"
        }
    }

    /// Uses a sound from the shared library as an effect for the open panel or as the music.
    func useLibrarySound(_ sound: LibrarySound, file: URL, asMusic: Bool) {
        if asMusic {
            setMusic(file: file, name: sound.name, duration: sound.duration, move: false)
        } else {
            addSound(file: file, name: sound.name, duration: sound.duration, move: false)
        }
    }

    func soundFile(_ id: UUID) -> URL {
        store.soundURL(project: project.id, sound: id)
    }

    func changeSound(_ id: UUID, volumeBy volume: Double = 0, offsetBy offset: Double = 0) {
        guard let index = currentPanel.sounds.firstIndex(where: { $0.id == id }) else { return }
        var clip = currentPanel.sounds[index]
        clip.volume = min(max(clip.volume + volume, 0.1), 1)
        clip.offset = min(max(clip.offset + offset, 0), 60)
        guard clip != currentPanel.sounds[index] else { return }
        project.panels[selected].sounds[index] = clip
        persist()
    }

    func removeSound(_ id: UUID) {
        guard currentPanel.sounds.contains(where: { $0.id == id }) else { return }
        try? FileManager.default.removeItem(at: store.soundURL(project: project.id, sound: id))
        project.panels[selected].sounds.removeAll { $0.id == id }
        forgetUntrimmed(id)
        persist()
    }

    func changeMusicVolume(by step: Double) {
        guard var music = project.music else { return }
        music.volume = min(max(music.volume + step, 0.1), 1)
        guard music != project.music else { return }
        project.music = music
        persist()
    }

    func removeMusic() {
        guard let music = project.music else { return }
        try? FileManager.default.removeItem(at: store.soundURL(project: project.id, sound: music.id))
        project.music = nil
        persist()
    }

    func playSound(file: URL) {
        if playback.isPlaying {
            playback.stop()
            return
        }
        do {
            try playback.play(url: file, effect: .normal)
        } catch {
            message = "The sound could not be played: \(error.localizedDescription)"
        }
    }

    // MARK: Stamps and history

    /// Opens Staging for the open panel and remembers the screen it was opened from, to go back there.
    func openStaging() {
        pause()
        if AppTab.bar.contains(tab) { stagingReturn = tab }
        tab = .staging
    }

    func openLibrary(from origin: AppTab) {
        pause()
        libraryReturn = origin
        tab = .library
    }

    /// The tab that is marked in the bar while the open screen shows.
    var barTab: AppTab {
        switch tab {
        case .library: return libraryReturn.barTab
        case .staging: return stagingReturn
        default: return tab.barTab
        }
    }

    /// The open frame's drawing cropped to its strokes, for saving as a stamp. nil when nothing is drawn.
    /// With `openLayerOnly` it is the open layer alone, hidden or not: one character or one pose of it, without
    /// the rest of the frame.
    func stampOfCurrentDrawing(openLayerOnly: Bool = false) -> (drawing: Data, image: Data, width: Double, height: Double)? {
        saveNow()
        // Otherwise a stamp is the frame as it shows: every layer that is not hidden, as one drawing.
        let shown = openLayerOnly ? drawing : layerStack.visible
        guard !shown.strokes.isEmpty else { return nil }
        let bounds = shown.bounds.insetBy(dx: -6, dy: -6).intersection(CGRect(origin: .zero, size: canvasSize))
        guard bounds.width > 1, bounds.height > 1 else { return nil }
        var picture: UIImage?
        UITraitCollection(userInterfaceStyle: .light).performAsCurrent {
            picture = shown.image(from: bounds, scale: 1)
        }
        guard let png = picture?.pngData() else { return nil }
        return (shown.dataRepresentation(), png, Double(bounds.width), Double(bounds.height))
    }

    /// Adds a stamp's strokes to the open layer of the open frame, where they were drawn. The Select tool moves them.
    func placeStamp(drawingData: Data) {
        guard let stamp = try? PKDrawing(data: drawingData) else {
            message = "That stamp could not be read."
            return
        }
        saveNow()
        var combined = drawing
        combined.append(stamp)
        drawing = combined
        drawingToken = UUID()
        dirty = true
        saveNow()
    }

    var snapshots: [ProjectStore.Snapshot] {
        store.snapshots(project: project.id, frame: currentFrame.id)
    }

    /// Puts an earlier version of the open frame's drawing back. The drawing it replaces goes into the history first.
    func restore(_ snapshot: ProjectStore.Snapshot) {
        guard let data = try? Data(contentsOf: snapshot.url), let earlier = FrameLayers(data: data) else {
            message = "That earlier version could not be read."
            return
        }
        leave()
        put(earlier)
        dirty = true
        saveNow()
    }

    // MARK: Layers

    /// The open frame's layers with the canvas's strokes in place.
    private var layerStack: FrameLayers {
        var all = layers
        if all.indices.contains(activeLayer) {
            all[activeLayer].drawing = drawing
        }
        return FrameLayers(layers: all, active: activeLayer)
    }

    /// Makes a set of layers the open frame's and shows its open layer on the canvas.
    private func put(_ stack: FrameLayers) {
        layers = stack.layers
        show(layer: stack.active)
    }

    /// Shows a layer on the canvas. A layer that is drawn on cannot stay hidden.
    private func show(layer index: Int) {
        activeLayer = min(max(index, 0), layers.count - 1)
        layers[activeLayer].hidden = false
        drawing = Self.fresh(layers[activeLayer].drawing)
        drawingToken = UUID()
        refreshLayerPictures()
    }

    private func refreshLayerPictures() {
        layersBelow = picture(of: layers[..<activeLayer])
        layersAbove = picture(of: layers[(activeLayer + 1)...])
    }

    private func picture(of part: ArraySlice<FrameLayer>) -> UIImage? {
        let shown = part.filter { !$0.hidden && !$0.drawing.strokes.isEmpty }
        guard !shown.isEmpty else { return nil }
        var picture: UIImage?
        UITraitCollection(userInterfaceStyle: .light).performAsCurrent {
            picture = FrameLayers.merged(shown).image(from: CGRect(origin: .zero, size: canvasSize), scale: 1)
        }
        return picture
    }

    /// Keeps the open frame as it is now among its earlier versions.
    private func keepVersion() {
        let stack = layerStack
        guard !stack.isEmpty, let data = try? stack.data() else { return }
        try? store.addSnapshot(project: project.id, frame: currentFrame.id, drawing: data)
        historyChanges += 1
    }

    var canAddLayer: Bool {
        editingBackground == nil && layers.count < FrameLayers.most
    }

    func selectLayer(_ index: Int) {
        guard editingBackground == nil, index != activeLayer, layers.indices.contains(index) else { return }
        saveNow()
        // Opening another layer is written down, but it is no change to the drawing: it must not use up a version.
        let changed = savedSinceLoad
        show(layer: index)
        dirty = true
        saveNow()
        savedSinceLoad = changed
    }

    /// Adds an empty layer over the open one and opens it.
    func addLayer() {
        guard canAddLayer else { return }
        saveNow()
        layers.insert(FrameLayer(), at: activeLayer + 1)
        show(layer: activeLayer + 1)
        dirty = true
        saveNow()
    }

    /// Adds a copy of the open layer over it and opens the copy, so the same drawing can be changed while the first
    /// stays as it was. The first is hidden: with both showing, whatever is rubbed out or moved on the copy would
    /// still show from underneath.
    func duplicateLayer() {
        guard canAddLayer else { return }
        saveNow()
        let original = activeLayer
        layers.insert(FrameLayer(drawing: PKDrawing(strokes: layers[original].drawing.strokes)), at: original + 1)
        show(layer: original + 1)
        layers[original].hidden = true
        refreshLayerPictures()
        dirty = true
        saveNow()
    }

    /// Hides or shows a layer that is not the open one. A hidden layer keeps its strokes and stays out of the video.
    func setLayerHidden(_ index: Int, _ hidden: Bool) {
        guard editingBackground == nil, layers.indices.contains(index), index != activeLayer, layers[index].hidden != hidden else { return }
        saveNow()
        layers[index].hidden = hidden
        refreshLayerPictures()
        dirty = true
        saveNow()
    }

    /// Moves the open layer one place up (1) or down (-1) in the pile.
    func moveLayer(by step: Int) {
        let target = activeLayer + step
        guard editingBackground == nil, layers.indices.contains(target) else { return }
        saveNow()
        layers.swapAt(activeLayer, target)
        activeLayer = target
        refreshLayerPictures()
        dirty = true
        saveNow()
    }

    /// Puts the open layer's strokes onto the layer under it and removes the open layer.
    /// The frame as it was is kept among its earlier versions first.
    func mergeLayerDown() {
        guard editingBackground == nil, activeLayer > 0 else { return }
        saveNow()
        keepVersion()
        layers[activeLayer - 1].drawing = FrameLayers.merged(Array(layers[(activeLayer - 1)...activeLayer]))
        layers.remove(at: activeLayer)
        show(layer: activeLayer - 1)
        dirty = true
        saveNow()
    }

    /// Removes the open layer with its strokes. The frame as it was is kept among its earlier versions first.
    func deleteLayer() {
        guard editingBackground == nil, layers.count > 1 else { return }
        saveNow()
        keepVersion()
        layers.remove(at: activeLayer)
        show(layer: max(activeLayer - 1, 0))
        dirty = true
        saveNow()
    }

    // MARK: Cut-outs

    /// Lays a stamp's picture over the open panel as a cut-out, in the middle.
    func addCutout(name: String, image: URL, width: Double, height: Double) {
        let cutout = Cutout(name: name, width: width, height: height)
        let target = store.cutoutURL(project: project.id, cutout: cutout.id)
        do {
            try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            try FileManager.default.copyItem(at: image, to: target)
            cutoutImages[cutout.id] = UIImage(contentsOfFile: target.path)
            project.panels[selected].cutouts.append(cutout)
            persist()
            refreshPanelThumbnailsSoon()
        } catch {
            message = "The cut-out could not be added: \(error.localizedDescription)"
        }
    }

    func updateCutout(_ id: UUID, _ change: (inout Cutout) -> Void) {
        guard let index = currentPanel.cutouts.firstIndex(where: { $0.id == id }) else { return }
        var cutout = currentPanel.cutouts[index]
        change(&cutout)
        cutout.x = min(max(cutout.x, 0), 1)
        cutout.y = min(max(cutout.y, 0), 1)
        cutout.endX = cutout.endX.map { min(max($0, 0), 1) }
        cutout.endY = cutout.endY.map { min(max($0, 0), 1) }
        cutout.scale = min(max(cutout.scale, 0.2), 4)
        guard cutout != currentPanel.cutouts[index] else { return }
        project.panels[selected].cutouts[index] = cutout
        persist()
        refreshPanelThumbnailsSoon()
    }

    /// Moves a cut-out one place toward the front (+1) or the back (-1).
    func reorderCutout(_ id: UUID, by step: Int) {
        guard let index = currentPanel.cutouts.firstIndex(where: { $0.id == id }) else { return }
        let target = index + step
        guard currentPanel.cutouts.indices.contains(target) else { return }
        project.panels[selected].cutouts.swapAt(index, target)
        persist()
        refreshPanelThumbnailsSoon()
    }

    /// Gives a cut-out a second picture that shows while the panel's voice is loud: an open mouth for a closed
    /// one, or a whole character drawn twice. `width` and `height` are the picture's size in canvas units.
    func setOpenPicture(_ id: UUID, image: URL, width: Double, height: Double) {
        guard let index = currentPanel.cutouts.firstIndex(where: { $0.id == id }) else { return }
        let fm = FileManager.default
        let target = store.cutoutOpenURL(project: project.id, cutout: id)
        do {
            try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? fm.removeItem(at: target)
            try fm.copyItem(at: image, to: target)
            openImages[id] = UIImage(contentsOfFile: target.path)
            project.panels[selected].cutouts[index].talks = true
            project.panels[selected].cutouts[index].openWidth = width
            project.panels[selected].cutouts[index].openHeight = height
            persist()
        } catch {
            message = "The second picture could not be added: \(error.localizedDescription)"
        }
    }

    func removeOpenPicture(_ id: UUID) {
        guard let index = currentPanel.cutouts.firstIndex(where: { $0.id == id }) else { return }
        try? FileManager.default.removeItem(at: store.cutoutOpenURL(project: project.id, cutout: id))
        openImages[id] = nil
        project.panels[selected].cutouts[index].talks = false
        project.panels[selected].cutouts[index].openWidth = nil
        project.panels[selected].cutouts[index].openHeight = nil
        persist()
    }

    // MARK: Pictures as cut-outs

    /// The same picture upright and no larger than `maxSide` pixels, with its see-through parts kept.
    private static func upright(_ image: UIImage, maxSide: CGFloat) -> UIImage {
        let pixels = CGSize(width: image.size.width * image.scale, height: image.size.height * image.scale)
        let scale = min(1, maxSide / max(pixels.width, pixels.height, 1))
        let size = CGSize(width: max(1, (pixels.width * scale).rounded()), height: max(1, (pixels.height * scale).rounded()))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
    }

    /// Lays a pasted or imported picture over the open panel as a cut-out, in the middle. Returns its id.
    @discardableResult
    func addPictureCutout(_ image: UIImage, name: String) -> UUID? {
        let picture = Self.upright(image, maxSide: 1920)
        guard let data = picture.pngData() else {
            message = "That picture could not be read."
            return nil
        }
        // At first it takes up to half the page's width and six tenths of its height; Larger and Smaller change that.
        let fit = min(1, canvasSize.width * 0.5 / picture.size.width, canvasSize.height * 0.6 / picture.size.height)
        let cutout = Cutout(name: name, width: Double(picture.size.width * fit), height: Double(picture.size.height * fit))
        let target = store.cutoutURL(project: project.id, cutout: cutout.id)
        do {
            try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: target, options: .atomic)
            cutoutImages[cutout.id] = picture
            project.panels[selected].cutouts.append(cutout)
            persist()
            refreshPanelThumbnailsSoon()
            return cutout.id
        } catch {
            message = "The picture could not be added: \(error.localizedDescription)"
            return nil
        }
    }

    /// A cut-out's picture as a PNG, to keep it in the library.
    func cutoutPictureData(_ id: UUID) -> Data? {
        try? Data(contentsOf: store.cutoutURL(project: project.id, cutout: id))
    }

    func canUndoPicture(ofCutout id: UUID) -> Bool {
        cutoutOriginals[id] != nil
    }

    /// Writes a changed picture for a cut-out. The picture it had first is kept for Undo until the app closes.
    private func setPicture(ofCutout id: UUID, to image: CGImage) {
        let file = store.cutoutURL(project: project.id, cutout: id)
        let picture = UIImage(cgImage: image)
        guard let data = picture.pngData() else {
            message = "The picture could not be changed."
            return
        }
        do {
            if cutoutOriginals[id] == nil {
                cutoutOriginals[id] = try Data(contentsOf: file)
            }
            try data.write(to: file, options: .atomic)
            cutoutImages[id] = picture
            // Only a file changed, and the sync goes by the project's change date.
            persist()
            refreshPanelThumbnailsSoon()
        } catch {
            message = "The picture could not be changed: \(error.localizedDescription)"
        }
    }

    /// Makes the plain background of a cut-out's picture see-through: what touches the picture's edge and has
    /// about the edge's color. Asked again, it starts from the first picture and takes off a wider range of colors.
    func clearBackground(ofCutout id: UUID) {
        guard currentPanel.cutouts.contains(where: { $0.id == id }) else { return }
        let source = cutoutOriginals[id].flatMap { UIImage(data: $0) } ?? cutoutImages[id]
        guard let start = source?.cgImage else { return }
        let tolerance = min((cutoutTolerance[id] ?? 0.06) + 0.06, 0.42)
        guard let cleared = PictureTools.clearingBackground(of: start, tolerance: tolerance), PictureTools.hasTransparency(cleared) else {
            message = "Nothing at the picture's edge could be taken for a background."
            return
        }
        cutoutTolerance[id] = tolerance
        setPicture(ofCutout: id, to: cleared)
    }

    /// Has the system cut the subject out of a cut-out's picture. That only works on a real iPad.
    func liftSubject(ofCutout id: UUID) async {
        guard liftingCutout == nil, currentPanel.cutouts.contains(where: { $0.id == id }) else { return }
        let source = cutoutOriginals[id].flatMap { UIImage(data: $0) } ?? cutoutImages[id]
        guard let start = source?.cgImage else { return }
        liftingCutout = id
        defer { liftingCutout = nil }
        do {
            let lifted = try await PictureTools.liftingSubject(of: start)
            guard currentPanel.cutouts.contains(where: { $0.id == id }) else { return }
            setPicture(ofCutout: id, to: lifted)
        } catch {
            message = error.localizedDescription
        }
    }

    /// Puts a cut-out's picture back as it was before its background was changed.
    func undoPictureChange(ofCutout id: UUID) {
        guard let original = cutoutOriginals[id], let picture = UIImage(data: original) else { return }
        do {
            try original.write(to: store.cutoutURL(project: project.id, cutout: id), options: .atomic)
            cutoutImages[id] = picture
            cutoutOriginals[id] = nil
            cutoutTolerance[id] = nil
            persist()
            refreshPanelThumbnailsSoon()
        } catch {
            message = "The picture could not be put back: \(error.localizedDescription)"
        }
    }

    /// Puts a copy of one of the open panel's cut-outs on other panels, as it is here: its size, place, flip,
    /// slide and talking mouth. This is how a character set up once is used again in later shots.
    func copyCutout(_ id: UUID, toPanels indices: [Int]) {
        guard let source = currentPanel.cutouts.first(where: { $0.id == id }) else { return }
        let fm = FileManager.default
        var copied = 0
        for index in indices where project.panels.indices.contains(index) && index != selected {
            var twin = source
            twin.id = UUID()
            do {
                try fm.copyItem(at: store.cutoutURL(project: project.id, cutout: source.id), to: store.cutoutURL(project: project.id, cutout: twin.id))
                let mouth = store.cutoutOpenURL(project: project.id, cutout: source.id)
                if fm.fileExists(atPath: mouth.path) {
                    try fm.copyItem(at: mouth, to: store.cutoutOpenURL(project: project.id, cutout: twin.id))
                }
            } catch {
                try? fm.removeItem(at: store.cutoutURL(project: project.id, cutout: twin.id))
                message = "The cut-out could not be copied: \(error.localizedDescription)"
                break
            }
            cutoutImages[twin.id] = cutoutImages[source.id]
            openImages[twin.id] = openImages[source.id]
            project.panels[index].cutouts.append(twin)
            for frame in project.panels[index].frames {
                thumbnails[frame.id] = makeThumbnail(for: frame)
            }
            copied += 1
        }
        guard copied > 0 else { return }
        persist()
    }

    func removeCutout(_ id: UUID) {
        guard currentPanel.cutouts.contains(where: { $0.id == id }) else { return }
        try? FileManager.default.removeItem(at: store.cutoutURL(project: project.id, cutout: id))
        try? FileManager.default.removeItem(at: store.cutoutOpenURL(project: project.id, cutout: id))
        cutoutImages[id] = nil
        openImages[id] = nil
        project.panels[selected].cutouts.removeAll { $0.id == id }
        persist()
        refreshPanelThumbnailsSoon()
    }

    // MARK: Text and speech bubbles

    /// Adds a bubble to the open panel, in the upper middle where it covers the least. Returns its id.
    @discardableResult
    func addBubble(_ style: BubbleStyle) -> UUID {
        // Each new one sits a little lower than the last, so two added in a row do not hide each other.
        let step = Double(currentPanel.bubbles.count % 4) * 0.12
        var bubble = Bubble(text: "", style: style, x: 0.5, y: 0.22 + step)
        // Words without a box are dark by default, which a black page would swallow.
        if currentPanel.blackPage, style == .plain { bubble.color = .night }
        project.panels[selected].bubbles.append(bubble)
        persist()
        refreshBubbleOverlay(thumbnails: true)
        return bubble.id
    }

    func updateBubble(_ id: UUID, _ change: (inout Bubble) -> Void) {
        guard let index = currentPanel.bubbles.firstIndex(where: { $0.id == id }) else { return }
        var bubble = currentPanel.bubbles[index]
        change(&bubble)
        bubble.x = min(max(bubble.x, 0), 1)
        bubble.y = min(max(bubble.y, 0), 1)
        bubble.tailX = min(max(bubble.tailX, 0), 1)
        bubble.tailY = min(max(bubble.tailY, 0), 1)
        bubble.width = min(max(bubble.width, 0.12), 0.9)
        bubble.size = min(max(bubble.size, 0.02), 0.4)
        bubble.bodyWidth = min(max(bubble.bodyWidth, 1), 4)
        bubble.bodyHeight = min(max(bubble.bodyHeight, 1), 4)
        bubble.tilt = min(max(bubble.tilt, -45), 45)
        bubble.start = min(max(bubble.start, 0), 60)
        bubble.duration = bubble.duration.map { max($0, 0.25) }
        guard bubble != currentPanel.bubbles[index] else { return }
        project.panels[selected].bubbles[index] = bubble
        persist()
        refreshBubbleOverlay(thumbnails: true)
    }

    func removeBubble(_ id: UUID) {
        guard currentPanel.bubbles.contains(where: { $0.id == id }) else { return }
        project.panels[selected].bubbles.removeAll { $0.id == id }
        persist()
        refreshBubbleOverlay(thumbnails: true)
    }

    /// The open panel's first frame as a picture large enough to fill the screen, for Mix and Staging.
    /// Reads the files, so views keep the result instead of asking on every redraw.
    func panelPicture() -> UIImage? {
        guard let first = currentPanel.frames.first else { return nil }
        return makeThumbnail(for: first, width: 1280, overlays: false)
    }

    /// The close part of a panel's first frame as a picture, for its Storyboard card and the storyboard sheet.
    /// Made from a wide rendering, since the usual thumbnail cut down to a fifth of its width would be a blur.
    func closePicture(of panel: Panel) -> UIImage? {
        guard let first = panel.frames.first, let whole = makeThumbnail(for: first, width: 1600)?.cgImage else { return nil }
        let part = panel.closeRect
        let rect = CGRect(x: part.minX * CGFloat(whole.width), y: part.minY * CGFloat(whole.height),
                          width: part.width * CGFloat(whole.width), height: part.height * CGFloat(whole.height)).integral
        return whole.cropping(to: rect).map { UIImage(cgImage: $0) }
    }

    /// Called when the app leaves the foreground, the tab changes or the project closes.
    func pause() {
        stopAudio()
        leave()
    }

    // MARK: Video

    /// Saves an MP4 into Exports (visible in Files) and returns where it went.
    /// The video in Exports, made as `preset` says: picture size, quality and the most bytes the file may have.
    /// `note` goes into the file name, as in "Kite day for Discord".
    func exportVideo(preset: ExportPreset, note: String? = nil) async throws -> (url: URL, made: ExportedVideo) {
        pause()
        let url = store.exportURL(title: note.map { "\(project.title) \($0)" } ?? project.title)
        let made = try await VideoExporter(shape: videoShape, preset: preset).export(project: project, store: store, to: url)
        return (url, made)
    }

    struct NoSubtitles: LocalizedError {
        var errorDescription: String? {
            "No panel has text, so a subtitles file would be empty. Type each panel's text in Storyboard or Script first."
        }
    }

    /// A SubRip (.srt) file in Exports with each panel's text at the time the panel shows.
    func exportSubtitles() throws -> URL {
        pause()
        guard project.panels.contains(where: { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) else { throw NoSubtitles() }
        try FileManager.default.createDirectory(at: store.exportsDirectory, withIntermediateDirectories: true)
        let url = store.exportURL(title: project.title, fileExtension: "srt")
        try Subtitles.write(project: project, to: url)
        return url
    }

    /// Writes the whole storyboard as a PDF sheet: scene by scene, each panel's picture with its number, its
    /// length and its text. A copy to read, print or keep somewhere else, such as Notes; it cannot be opened as a
    /// project again.
    func exportStoryboardSheet() throws -> URL {
        pause()
        saveNow()
        try FileManager.default.createDirectory(at: store.exportsDirectory, withIntermediateDirectories: true)
        let url = store.exportURL(title: "\(project.title) storyboard", fileExtension: "pdf")
        // US Letter held sideways, in points. A wide picture gets three across, a tall one five.
        let page = CGRect(x: 0, y: 0, width: 792, height: 612)
        let margin: CGFloat = 36
        let gap: CGFloat = 14
        let aspect = canvasSize.width / max(canvasSize.height, 1)
        let columns = aspect >= 1 ? 3 : 5
        let cellWidth = (page.width - margin * 2 - gap * CGFloat(columns - 1)) / CGFloat(columns)
        let pictureHeight = cellWidth / aspect
        let textHeight: CGFloat = 54
        let cellHeight = pictureHeight + 16 + textHeight
        let ink = UIColor(red: 0x16 / 255, green: 0x18 / 255, blue: 0x1D / 255, alpha: 1)
        let gray = UIColor(white: 0.35, alpha: 1)
        let heading: [NSAttributedString.Key: Any] = [.font: UIFont.boldSystemFont(ofSize: 18), .foregroundColor: ink]
        let sceneStyle: [NSAttributedString.Key: Any] = [.font: UIFont.boldSystemFont(ofSize: 12), .foregroundColor: ink]
        let labelStyle: [NSAttributedString.Key: Any] = [.font: UIFont.boldSystemFont(ofSize: 9), .foregroundColor: gray]
        let wrapped = NSMutableParagraphStyle()
        wrapped.lineBreakMode = .byTruncatingTail
        let textStyle: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 10), .foregroundColor: ink, .paragraphStyle: wrapped]
        let dated = DateFormatter()
        dated.dateStyle = .medium
        dated.timeStyle = .short

        try UIGraphicsPDFRenderer(bounds: page).writePDF(to: url) { context in
            var y = margin
            var column = 0
            func newPage() {
                context.beginPage()
                y = margin
                column = 0
            }
            newPage()
            (project.title as NSString).draw(at: CGPoint(x: margin, y: y), withAttributes: heading)
            let summary = "\(project.panels.count) \(project.panels.count == 1 ? "panel" : "panels"), \(TimeText.short(project.totalDuration)). Saved \(dated.string(from: Date()))."
            (summary as NSString).draw(at: CGPoint(x: margin, y: y + 24), withAttributes: labelStyle)
            y += 46
            for (number, scene) in project.scenes.enumerated() {
                let indices = project.panelIndices(in: scene.id)
                guard !indices.isEmpty else { continue }
                // A scene's name is never left alone at the foot of a page.
                if column != 0 {
                    y += cellHeight + gap
                    column = 0
                }
                if y + 20 + cellHeight > page.height - margin {
                    newPage()
                }
                ("\(number + 1)  \(scene.title)" as NSString).draw(at: CGPoint(x: margin, y: y), withAttributes: sceneStyle)
                y += 20
                for index in indices {
                    if column == 0, y + cellHeight > page.height - margin {
                        newPage()
                    }
                    let panel = project.panels[index]
                    let x = margin + CGFloat(column) * (cellWidth + gap)
                    let frame = CGRect(x: x, y: y, width: cellWidth, height: pictureHeight)
                    UIColor.white.setFill()
                    context.fill(frame)
                    if panel.motion == .closeUp, let picture = closePicture(of: panel) {
                        picture.draw(in: frame)
                    } else if let first = panel.frames.first, let picture = makeThumbnail(for: first, width: 640) {
                        picture.draw(in: frame)
                    }
                    UIColor(white: 0.6, alpha: 1).setStroke()
                    context.stroke(frame.insetBy(dx: 0.25, dy: 0.25))
                    var label = "\(project.label(forPanelAt: index))  \(TimeText.short(project.duration(of: panel)))"
                    if panel.voiceDuration != nil { label += "  voice" }
                    if panel.frames.count > 1 { label += "  \(panel.frames.count) frames" }
                    (label as NSString).draw(at: CGPoint(x: x, y: frame.maxY + 3), withAttributes: labelStyle)
                    (panel.text as NSString).draw(in: CGRect(x: x, y: frame.maxY + 16, width: cellWidth, height: textHeight), withAttributes: textStyle)
                    column += 1
                    if column == columns {
                        column = 0
                        y += cellHeight + gap
                    }
                }
            }
        }
        return url
    }

    /// The longest GIF the app makes, in seconds. The system's GIF writer keeps every picture in memory until the
    /// file is finished, about 0.9 MB each at 480 pixels wide (measured: 550 MB for 60 seconds), so a long one
    /// could run the iPad out of memory.
    nonisolated static let gifLimit: Double = 90
    /// Up to this length a GIF is 480 pixels wide at 10 pictures a second. A longer one is 360 pixels wide at
    /// 5 pictures a second, which keeps the pictures held in memory under what 30 seconds at full size take.
    nonisolated static let gifFullQualityLimit: Double = 30

    struct GIFTooLong: LocalizedError {
        var seconds: Double
        var errorDescription: String? {
            "A GIF can be at most \(TimeText.short(EditorModel.gifLimit)) long and this would be \(TimeText.short(seconds)). Make a GIF of one scene, or export the video."
        }
    }

    /// An animated GIF in Exports: the whole video, or one scene. A GIF has no sound.
    func exportGIF(scene: UUID?) async throws -> URL {
        pause()
        var name = project.title
        var source = project
        if let scene, let found = project.scenes.first(where: { $0.id == scene }) {
            name += " " + found.title
            source = project.onlyScene(scene)
        }
        guard source.totalDuration <= Self.gifLimit else {
            throw GIFTooLong(seconds: source.totalDuration)
        }
        let url = store.exportURL(title: name, fileExtension: "gif")
        let exporter = source.totalDuration <= Self.gifFullQualityLimit ? GIFExporter() : GIFExporter(maxWidth: 360, framesPerSecond: 5)
        try await exporter.export(project: source, store: store, to: url)
        return url
    }

    /// A PNG of the open frame in Exports, as the video shows it when the panel starts.
    func exportStill() throws -> URL {
        pause()
        let url = store.exportURL(title: "\(project.title) panel \(project.label(forPanelAt: selected))", fileExtension: "png")
        try StillExporter.export(project: project, store: store, panel: selected, frame: selectedFrame, caption: project.showCaptions, to: url)
        return url
    }

    /// Makes the same MP4 in the temporary folder, for Play all. With a scene, only that scene.
    func previewVideo(scene: UUID? = nil) async throws -> URL {
        pause()
        return try await preview(scene.map { project.onlyScene($0) } ?? project)
    }

    /// The open panel alone, played through as the video will show it.
    func previewPanel() async throws -> URL {
        pause()
        return try await preview(project.onlyPanel(currentPanel.id))
    }

    private func preview(_ source: StoryProject) async throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("preview-\(UUID().uuidString).mp4")
        var exporter = VideoExporter()
        exporter.shape = videoShape
        try await exporter.export(project: source, store: store, to: url)
        return url
    }
}
