import AVFoundation
import DrawStoryCore
import Observation
import PencilKit
import UIKit

enum AppTab: String, CaseIterable {
    case quick = "Quick"
    case storyboard = "Storyboard"
    case draw = "Draw"
    case mix = "Mix"
    case export = "Export"
    // Opened from Storyboard or Draw, not from the tab bar.
    case script = "Script"
    case cards = "Title and end cards"
    case staging = "Staging"
    case library = "Library"

    static let bar: [AppTab] = [.quick, .storyboard, .draw, .mix, .export]

    /// The tab that is marked in the bar while this screen shows.
    var barTab: AppTab {
        switch self {
        case .script, .cards, .staging: return .storyboard
        case .library: return .draw
        default: return self
        }
    }
}

enum ToolKind: String, CaseIterable {
    case pen = "Pen"
    case pencil = "Pencil"
    case eraser = "Eraser"
    /// Circle strokes to pick them up, then drag them. This is how a placed stamp is moved.
    case select = "Select"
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
    /// The open frame's own photo.
    private(set) var photoImage: UIImage?
    /// Small pictures by frame id. A panel's picture is its first frame's.
    private(set) var thumbnails: [UUID: UIImage] = [:]
    private(set) var microphoneDenied = false
    /// The screen the library was opened from, so its Back button returns there.
    private(set) var libraryReturn: AppTab = .draw
    /// The scene being recorded as one take, while that is running.
    private(set) var sceneRecording: UUID?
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

    @ObservationIgnored private(set) var drawing = PKDrawing()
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
        UIColor(red: 0xE0 / 255, green: 0x9F / 255, blue: 0x00 / 255, alpha: 1)
    ]
    static let paletteNames = ["Black", "Red", "Blue", "Green", "Yellow"]
    /// Line widths in canvas units (the canvas is 1920 wide), so they look the same on every iPad size.
    static let widths: [CGFloat] = [4, 9, 18]
    static let widthNames = ["Thin line", "Medium line", "Thick line"]
    static let maxHold = 48

    /// A project opened again starts on its last panel, where the work stopped. A new one starts on its first.
    init(project: StoryProject, store: ProjectStore, isNew: Bool = false) {
        self.project = project
        self.store = store
        self.selected = isNew ? 0 : max(0, project.panels.count - 1)
        for panel in project.panels {
            for frame in panel.frames {
                thumbnails[frame.id] = makeThumbnail(for: frame)
            }
            for cutout in panel.cutouts {
                cutoutImages[cutout.id] = UIImage(contentsOfFile: store.cutoutURL(project: project.id, cutout: cutout.id).path)
            }
        }
        loadCurrent()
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
        let width = EditorModel.widths[widthIndex]
        switch toolKind {
        case .pen:
            return PKInkingTool(.pen, color: color, width: EditorModel.clamp(width, to: PKInkingTool.InkType.pen.validWidthRange))
        case .pencil:
            return PKInkingTool(.pencil, color: color, width: EditorModel.clamp(width, to: PKInkingTool.InkType.pencil.validWidthRange))
        case .eraser:
            return PKEraserTool(.bitmap, width: width * 4)
        case .select:
            return PKLassoTool()
        }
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
        let frame = currentFrame
        do {
            try FileManager.default.createDirectory(at: store.panelsDirectory(project.id), withIntermediateDirectories: true)
            try drawing.dataRepresentation().write(to: store.drawingURL(project: project.id, panel: frame.id), options: .atomic)
            let rect = CGRect(origin: .zero, size: canvasSize)
            var picture: UIImage?
            // PencilKit swaps dark and light ink in dark mode. Pictures are always rendered for a white page.
            UITraitCollection(userInterfaceStyle: .light).performAsCurrent {
                picture = drawing.image(from: rect, scale: 1)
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
        // Only when the frame was changed while it was open: looking at a frame must not use up its 10 versions.
        guard savedSinceLoad, !drawing.strokes.isEmpty else { return }
        savedSinceLoad = false
        try? store.addSnapshot(project: project.id, frame: currentFrame.id, drawing: drawing.dataRepresentation())
        historyChanges += 1
    }

    private func persist() {
        do {
            project = try store.save(project)
        } catch {
            message = "The project could not be saved: \(error.localizedDescription)"
        }
    }

    /// A small picture of a frame as the video shows it: the photo when it is part of the picture, then the drawing.
    private func makeThumbnail(for frame: PanelFrame, width: CGFloat = 384) -> UIImage? {
        let size = CGSize(width: width, height: width * canvasSize.height / max(canvasSize.width, 1))
        let drawn = UIImage(contentsOfFile: store.imageURL(project: project.id, panel: frame.id).path)
        let photo = frame.photo == .picture ? UIImage(contentsOfFile: store.photoURL(project: project.id, frame: frame.id).path) : nil
        guard drawn != nil || photo != nil else { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            UIColor.white.setFill()
            UIRectFill(CGRect(origin: .zero, size: size))
            if let photo, photo.size.width > 0, photo.size.height > 0 {
                let scale = max(size.width / photo.size.width, size.height / photo.size.height)
                let fitted = CGSize(width: photo.size.width * scale, height: photo.size.height * scale)
                photo.draw(in: CGRect(x: (size.width - fitted.width) / 2, y: (size.height - fitted.height) / 2, width: fitted.width, height: fitted.height))
            }
            drawn?.draw(in: CGRect(origin: .zero, size: size))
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
        let frame = currentFrame
        if let data = try? Data(contentsOf: store.drawingURL(project: project.id, panel: frame.id)), let loaded = try? PKDrawing(data: data) {
            drawing = Self.fresh(loaded)
        } else {
            drawing = PKDrawing()
        }
        dirty = false
        savedSinceLoad = false
        drawingToken = UUID()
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
        drawing.strokes.isEmpty
    }

    /// Replaces the open frame's drawing with a copy of the last drawing of the panel before.
    func copyPreviousPanel() {
        guard selected > 0, let source = project.panels[selected - 1].frames.last else { return }
        guard let data = try? Data(contentsOf: store.drawingURL(project: project.id, panel: source.id)), let copy = try? PKDrawing(data: data) else {
            message = "The previous panel has no drawing to copy."
            return
        }
        drawing = Self.fresh(copy)
        drawingToken = UUID()
        dirty = true
        saveNow()
    }

    func deleteCurrentPanel() {
        stopAudio()
        saveTask?.cancel()
        saveTask = nil
        dirty = false
        let panel = currentPanel
        store.deletePanelFiles(project: project.id, panel: panel)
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
        loadCurrent()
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
        saveTask?.cancel()
        saveTask = nil
        dirty = false
        let frame = currentFrame
        store.deleteFrameFiles(project: project.id, frame: frame.id)
        thumbnails[frame.id] = nil
        if currentPanel.frames.count == 1 {
            project.panels[selected].frames[0].photo = nil
        } else {
            project.panels[selected].frames.remove(at: selectedFrame)
            selectedFrame = min(selectedFrame, currentPanel.frames.count - 1)
        }
        persist()
        loadCurrent()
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
        if !(drawing.strokes.isEmpty && currentFrame.photo == nil) {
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
        if current.sceneID == scene {
            saveTask?.cancel()
            saveTask = nil
            dirty = false
        } else {
            saveNow()
        }
        for panel in project.removeScene(scene) {
            store.deletePanelFiles(project: project.id, panel: panel)
            for frame in panel.frames {
                thumbnails[frame.id] = nil
            }
            for cutout in panel.cutouts {
                cutoutImages[cutout.id] = nil
            }
        }
        persist()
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

    func toggleRecording(at index: Int) async {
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
        let take = FileManager.default.temporaryDirectory.appendingPathComponent("scene-take-\(UUID().uuidString).m4a")
        do {
            try recorder.start(to: take)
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

    func toggleRecording() async {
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
        let take = FileManager.default.temporaryDirectory.appendingPathComponent("take-\(UUID().uuidString).m4a")
        do {
            try recorder.start(to: take)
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
            persist()
        } catch {
            message = "The take could not be saved: \(error.localizedDescription)"
        }
    }

    func playVoice() {
        guard currentPanel.voiceDuration != nil else { return }
        if playback.isPlaying {
            playback.stop()
            return
        }
        do {
            try playback.play(url: voiceURL, effect: currentPanel.voiceEffect)
        } catch {
            message = "The voice could not be played: \(error.localizedDescription)"
        }
    }

    func deleteVoice() {
        playback.stop()
        try? FileManager.default.removeItem(at: voiceURL)
        project.panels[selected].voiceDuration = nil
        persist()
    }

    func setEffect(_ effect: VoiceEffect) {
        guard effect != currentPanel.voiceEffect else { return }
        playback.stop()
        project.panels[selected].voiceEffect = effect
        persist()
    }

    private func stopAudio() {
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

    /// Starts or stops recording a sound effect for the open panel.
    func toggleSoundRecording() async {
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

    func openLibrary(from origin: AppTab) {
        pause()
        libraryReturn = origin
        tab = .library
    }

    /// The tab that is marked in the bar while the open screen shows.
    var barTab: AppTab {
        tab == .library ? libraryReturn.barTab : tab.barTab
    }

    /// The open frame's drawing cropped to its strokes, for saving as a stamp. nil when nothing is drawn.
    func stampOfCurrentDrawing() -> (drawing: Data, image: Data, width: Double, height: Double)? {
        saveNow()
        guard !drawing.strokes.isEmpty else { return nil }
        let bounds = drawing.bounds.insetBy(dx: -6, dy: -6).intersection(CGRect(origin: .zero, size: canvasSize))
        guard bounds.width > 1, bounds.height > 1 else { return nil }
        var picture: UIImage?
        UITraitCollection(userInterfaceStyle: .light).performAsCurrent {
            picture = drawing.image(from: bounds, scale: 1)
        }
        guard let png = picture?.pngData() else { return nil }
        return (drawing.dataRepresentation(), png, Double(bounds.width), Double(bounds.height))
    }

    /// Adds a stamp's strokes to the open frame, where they were drawn. The Select tool moves them.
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
        guard let data = try? Data(contentsOf: snapshot.url), let earlier = try? PKDrawing(data: data) else {
            message = "That earlier version could not be read."
            return
        }
        leave()
        drawing = Self.fresh(earlier)
        drawingToken = UUID()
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
    }

    /// Moves a cut-out one place toward the front (+1) or the back (-1).
    func reorderCutout(_ id: UUID, by step: Int) {
        guard let index = currentPanel.cutouts.firstIndex(where: { $0.id == id }) else { return }
        let target = index + step
        guard currentPanel.cutouts.indices.contains(target) else { return }
        project.panels[selected].cutouts.swapAt(index, target)
        persist()
    }

    func removeCutout(_ id: UUID) {
        guard currentPanel.cutouts.contains(where: { $0.id == id }) else { return }
        try? FileManager.default.removeItem(at: store.cutoutURL(project: project.id, cutout: id))
        cutoutImages[id] = nil
        project.panels[selected].cutouts.removeAll { $0.id == id }
        persist()
    }

    /// The open panel's first frame as a picture large enough to fill the screen, for Mix and Staging.
    /// Reads the files, so views keep the result instead of asking on every redraw.
    func panelPicture() -> UIImage? {
        guard let first = currentPanel.frames.first else { return nil }
        return makeThumbnail(for: first, width: 1280)
    }

    /// Called when the app leaves the foreground, the tab changes or the project closes.
    func pause() {
        stopAudio()
        leave()
    }

    // MARK: Video

    /// Saves an MP4 into Exports (visible in Files) and returns where it went.
    func exportVideo() async throws -> URL {
        pause()
        let url = store.exportURL(title: project.title)
        try await VideoExporter().export(project: project, store: store, to: url)
        return url
    }

    /// The longest GIF the app makes, in seconds. The system's GIF writer keeps every picture in memory until the
    /// file is finished, about 0.9 MB each at 480 pixels wide (measured: 550 MB for 60 seconds), so a long one
    /// could run the iPad out of memory.
    nonisolated static let gifLimit: Double = 30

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
        try await GIFExporter().export(project: source, store: store, to: url)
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
        try await VideoExporter().export(project: source, store: store, to: url)
        return url
    }
}
