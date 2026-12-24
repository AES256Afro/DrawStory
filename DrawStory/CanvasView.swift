import DrawStoryCore
import PencilKit
import SwiftUI
import UIKit.UIGestureRecognizerSubclass

/// The drawing surface. Strokes are stored in canvas units (1920 x 1080 for a standard project)
/// and the view zooms to fit, so a drawing is the same on every screen size and exports at full size.
/// A pinch zooms in from there, up to `CanvasContainer.closest` times, and two fingers move the page.
struct CanvasView: UIViewRepresentable {
    var drawing: PKDrawing
    var token: UUID
    var tool: PKTool
    var logicalSize: CGSize
    var pencilOnly = false
    var tapToUndo = true
    /// What the Pencil's pressure does to a paint brush: whether it counts, how much, and for how firm a hand.
    var pressure = true
    var strength = 1.0
    var hand = PencilHand.normal
    /// Called with the token of the drawing the canvas was showing when the change happened.
    var onChange: (UUID, PKDrawing) -> Void
    /// Called each time the canvas has been given a drawing, with that drawing's token.
    var onCanvas: (PKCanvasView, UUID) -> Void
    /// True while Select or a shape is the tool. PencilKit then neither draws nor selects, and a drag or a tap
    /// on the page comes to `onToolDrag` and `onToolTap`, in canvas units.
    var ownTool = false
    var onToolDrag: (EditorModel.DragPhase, CGPoint) -> Void = { _, _ in }
    /// The second value is how far from a stroke a tap may land and still pick it, in canvas units.
    var onToolTap: (CGPoint, CGFloat) -> Void = { _, _ in }
    /// True while a paint brush is the tool. The stroke then starts where the finger lands, and every reading the
    /// screen took comes to `onPaint` in canvas units with its pressure and lean.
    var paints = false
    var onPaint: (EditorModel.DragPhase, [PaintSample]) -> Void = { _, _ in }
    /// Called when a pen or the eraser goes down on the page (true) and when it lifts (false).
    var onToolUse: (Bool) -> Void = { _ in }
    /// Undo and Redo, for the taps of two and three fingers and for the iPad's own undo gestures.
    var canUndo = false
    var canRedo = false
    var onUndo: () -> Void = {}
    var onRedo: () -> Void = {}
    /// Called for a double tap on the Pencil's side and for a squeeze of an Apple Pencil Pro, unless the iPad's
    /// Pencil settings turn that gesture off.
    var onPencilTap: () -> Void = {}
    var onPencilSqueeze: () -> Void = {}
    /// Counts up each time the page should go back to fitting the view.
    var fitRequest = 0
    /// Called when the zoom or the place changes: how many times larger than fitted, and how far the page's
    /// top left corner lies outside the view, in points. What is laid under and over the drawing follows these.
    var onView: (CGFloat, CGPoint) -> Void = { _, _ in }

    func makeCoordinator() -> Coordinator {
        Coordinator(onChange: onChange, onView: onView, onToolUse: onToolUse)
    }

    private func passUndo(to container: CanvasContainer) {
        container.onPencilTap = onPencilTap
        container.onPencilSqueeze = onPencilSqueeze
        let steps = container.canvas.steps
        steps.has = (canUndo, canRedo)
        steps.onUndo = onUndo
        steps.onRedo = onRedo
    }

    func makeUIView(context: Context) -> CanvasContainer {
        let container = CanvasContainer(logicalSize: logicalSize)
        container.canvas.delegate = context.coordinator
        container.canvas.drawing = drawing
        container.canvas.tool = tool
        container.apply(pencilOnly: pencilOnly, tapToUndo: tapToUndo, ownTool: ownTool, pressure: pressure, strength: strength, hand: hand)
        container.onToolDrag = onToolDrag
        container.onToolTap = onToolTap
        container.onPaint = onPaint
        container.paints = paints
        passUndo(to: container)
        context.coordinator.token = token
        context.coordinator.fitRequest = fitRequest
        context.coordinator.container = container
        container.onFit = { [weak coordinator = context.coordinator] in coordinator?.report() }
        onCanvas(container.canvas, token)
        return container
    }

    func updateUIView(_ container: CanvasContainer, context: Context) {
        context.coordinator.onChange = onChange
        context.coordinator.onView = onView
        context.coordinator.onToolUse = onToolUse
        passUndo(to: container)
        if context.coordinator.fitRequest != fitRequest {
            context.coordinator.fitRequest = fitRequest
            container.fit()
        }
        if context.coordinator.token != token {
            context.coordinator.token = token
            container.canvas.drawing = drawing
            onCanvas(container.canvas, token)
        }
        container.canvas.tool = tool
        container.apply(pencilOnly: pencilOnly, tapToUndo: tapToUndo, ownTool: ownTool, pressure: pressure, strength: strength, hand: hand)
        container.onToolDrag = onToolDrag
        container.onToolTap = onToolTap
        container.onPaint = onPaint
        container.paints = paints
    }

    final class Coordinator: NSObject, PKCanvasViewDelegate {
        var onChange: (UUID, PKDrawing) -> Void
        var onView: (CGFloat, CGPoint) -> Void
        var onToolUse: (Bool) -> Void
        var token: UUID?
        var fitRequest = 0
        weak var container: CanvasContainer?

        init(onChange: @escaping (UUID, PKDrawing) -> Void, onView: @escaping (CGFloat, CGPoint) -> Void, onToolUse: @escaping (Bool) -> Void) {
            self.onChange = onChange
            self.onView = onView
            self.onToolUse = onToolUse
        }

        func canvasViewDidBeginUsingTool(_ canvasView: PKCanvasView) {
            onToolUse(true)
        }

        func canvasViewDidEndUsingTool(_ canvasView: PKCanvasView) {
            onToolUse(false)
        }

        func scrollViewDidZoom(_ scrollView: UIScrollView) {
            container?.zoomChanged()
            report()
        }

        func scrollViewDidScroll(_ scrollView: UIScrollView) {
            report()
        }

        func scrollViewDidEndZooming(_ scrollView: UIScrollView, with view: UIView?, atScale scale: CGFloat) {
            container?.zoomChanged()
            report()
        }

        /// Tells the views laid under and over the drawing where the page is now.
        func report() {
            guard let container, container.fitScale > 0 else { return }
            let canvas = container.canvas
            onView(max(1, canvas.zoomScale / container.fitScale), canvas.contentOffset)
        }

        func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
            guard let token else { return }
            onChange(token, canvasView.drawing)
        }
    }
}

final class CanvasContainer: UIView {
    let canvas = DrawingCanvas()
    private let logicalSize: CGSize
    /// How many times larger than fitted the drawing can be made.
    static let closest: CGFloat = 10
    /// The zoom at which the whole page fills the view.
    private(set) var fitScale: CGFloat = 0
    /// Called after the page was put back to fitting the view, which the canvas does not always report itself.
    var onFit: () -> Void = {}

    init(logicalSize: CGSize) {
        self.logicalSize = logicalSize
        super.init(frame: .zero)
        canvas.backgroundColor = .clear
        canvas.isOpaque = false
        canvas.overrideUserInterfaceStyle = .light
        canvas.contentInsetAdjustmentBehavior = .never
        // Scrolling is turned on only while the page is zoomed in (`zoomChanged`): two fingers then move it,
        // and one finger and the Pencil draw, as PencilKit sorts them.
        canvas.isScrollEnabled = false
        canvas.bounces = false
        canvas.showsVerticalScrollIndicator = false
        canvas.showsHorizontalScrollIndicator = false
        canvas.bouncesZoom = false
        canvas.contentSize = logicalSize
        addSubview(canvas)
        undoTap.numberOfTouchesRequired = 2
        redoTap.numberOfTouchesRequired = 3
        undoTap.addTarget(self, action: #selector(undoTapped))
        redoTap.addTarget(self, action: #selector(redoTapped))
        addGestureRecognizer(undoTap)
        addGestureRecognizer(redoTap)
        toolTouch.onDrag = { [weak self] phase, place in
            guard let self else { return }
            self.onToolDrag(phase, self.canvasUnits(self.convert(place, to: self.canvas)))
        }
        toolTouch.onTap = { [weak self] place in
            guard let self else { return }
            self.onToolTap(self.canvasUnits(self.convert(place, to: self.canvas)), 22 / max(self.canvas.zoomScale, 0.0001))
        }
        toolTouch.onReadings = { [weak self] phase, readings in
            guard let self else { return }
            self.onPaint(phase, readings.map { reading in
                let point = self.canvasUnits(self.convert(reading.place, to: self.canvas))
                return PaintSample(x: point.x, y: point.y, force: reading.force, tilt: reading.tilt)
            })
        }
        toolTouch.isEnabled = false
        addGestureRecognizer(toolTouch)
        let pencil = UIPencilInteraction()
        pencil.delegate = self
        addInteraction(pencil)
    }

    var onPencilTap: () -> Void = {}
    var onPencilSqueeze: () -> Void = {}

    private let undoTap = UITapGestureRecognizer()
    private let redoTap = UITapGestureRecognizer()
    private let toolTouch = ToolTouchRecognizer()
    var onToolDrag: (EditorModel.DragPhase, CGPoint) -> Void = { _, _ in }
    var onToolTap: (CGPoint, CGFloat) -> Void = { _, _ in }
    var onPaint: (EditorModel.DragPhase, [PaintSample]) -> Void = { _, _ in }
    var paints: Bool {
        get { toolTouch.paints }
        set { toolTouch.paints = newValue }
    }

    /// The settings from the Start screen (who may draw, and whether taps undo) and whether one of the app's own
    /// tools is chosen.
    func apply(pencilOnly: Bool, tapToUndo: Bool, ownTool: Bool = false, pressure: Bool = true, strength: Double = 1, hand: PencilHand = .normal) {
        toolTouch.usesPressure = pressure
        toolTouch.strength = strength
        toolTouch.hand = hand
        canvas.drawingPolicy = pencilOnly ? .pencilOnly : .anyInput
        undoTap.isEnabled = tapToUndo
        redoTap.isEnabled = tapToUndo
        canvas.drawingGestureRecognizer.isEnabled = !ownTool
        if toolTouch.isEnabled != ownTool {
            toolTouch.isEnabled = ownTool
        }
        // With "Only the Apple Pencil draws" a finger keeps moving the page and only the Pencil uses a tool.
        toolTouch.pencilOnly = pencilOnly
    }

    /// `place` is in the canvas view's own coordinates, which grow with the zoom. The result is in canvas units.
    private func canvasUnits(_ place: CGPoint) -> CGPoint {
        let zoom = max(canvas.zoomScale, 0.0001)
        return CGPoint(x: place.x / zoom, y: place.y / zoom)
    }

    @objc private func undoTapped() {
        canvas.undoManager?.undo()
    }

    @objc private func redoTapped() {
        canvas.undoManager?.redo()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 0, logicalSize.width > 0 else { return }
        let scale = bounds.width / logicalSize.width
        let sameSize = canvas.frame == bounds && abs(fitScale - scale) < 0.0001
        // A page the person has zoomed stays where they put it through a layout pass for any other reason.
        // Only a new size of the view puts it back to fitting.
        if sameSize, isZoomedIn { return }
        canvas.frame = bounds
        if !sameSize || abs(canvas.zoomScale - scale) > 0.0001 {
            fitScale = scale
            // Widen the limits first: zoomScale is clamped to them when set.
            canvas.minimumZoomScale = min(scale, canvas.minimumZoomScale)
            canvas.maximumZoomScale = max(scale * CanvasContainer.closest, canvas.maximumZoomScale)
            canvas.zoomScale = scale
            canvas.minimumZoomScale = scale
            canvas.maximumZoomScale = scale * CanvasContainer.closest
            zoomChanged()
        }
        canvas.contentOffset = .zero
        reportFit()
    }

    /// Tells the owner the page fits again, a moment later: both callers can run inside a SwiftUI update, where
    /// a change of state is dropped, and the pictures over the drawing would stay at the old zoom.
    private func reportFit() {
        DispatchQueue.main.async { [weak self] in self?.onFit() }
    }

    /// True while the page is shown larger than fitted.
    var isZoomedIn: Bool {
        fitScale > 0 && canvas.zoomScale > fitScale * 1.001
    }

    /// Called whenever the zoom changes. A fitted page has nowhere to scroll to, and with scrolling left on the
    /// canvas painted only part of a fitted drawing when it was first shown.
    func zoomChanged() {
        let wanted = isZoomedIn
        if canvas.isScrollEnabled != wanted {
            canvas.isScrollEnabled = wanted
        }
    }

    /// Shows the whole page again. Not animated: the pictures under and over the drawing follow what the canvas
    /// reports, and it reports nothing while it animates.
    func fit() {
        guard fitScale > 0 else { return }
        canvas.setZoomScale(fitScale, animated: false)
        canvas.contentOffset = .zero
        zoomChanged()
        reportFit()
    }
}

/// One finger or the Pencil dragging or tapping on the page while one of the app's own tools is chosen: Select, a
/// shape, Fill or a paint brush. It acts on the touches as they arrive: the system holds the action of a pan back
/// for about a third of a second on this view, and a line has to start where the finger went down and follow it
/// from the first moment. Two fingers are left to the canvas, for the zoom and for moving a zoomed page.
final class ToolTouchRecognizer: UIGestureRecognizer {
    /// One reading of a touch: where it is in the recognizer's view, how hard it presses (0 to 1) and how far the
    /// Pencil leans (0 upright to 1 flat).
    struct Reading {
        var place: CGPoint
        var force: Double
        var tilt: Double
    }

    /// Both in the coordinates of the view the recognizer is on.
    var onDrag: (EditorModel.DragPhase, CGPoint) -> Void = { _, _ in }
    var onTap: (CGPoint) -> Void = { _ in }
    /// For a paint brush: every reading since the last call, oldest first.
    var onReadings: (EditorModel.DragPhase, [Reading]) -> Void = { _, _ in }
    /// True while a paint brush is the tool. A stroke then begins the moment the finger lands, so a tap leaves a
    /// dot, and nothing waits to see whether the touch turns into a drag.
    var paints = false
    var pencilOnly = false
    var usesPressure = true
    var strength = 1.0
    var hand = PencilHand.normal

    private weak var tracked: UITouch?
    private var down = CGPoint.zero
    private var dragging = false
    /// How far a touch may move and still be a tap.
    private static let slack: CGFloat = 8

    private func reading(_ touch: UITouch) -> Reading {
        let place = touch.location(in: view)
        guard touch.type == .pencil else { return Reading(place: place, force: 1, tilt: 0) }
        let force = touch.maximumPossibleForce > 0
            ? PencilPressure.force(share: Double(touch.force / touch.maximumPossibleForce), hand: hand, strength: strength, on: usesPressure)
            : 1
        // A quarter turn is upright. A hand holds the Pencil short of that, so the lean only counts once it is
        // laid down further than writing lays it.
        let tilt = (0.9 - Double(touch.altitudeAngle)) / 0.6
        return Reading(place: place, force: force, tilt: min(max(tilt, 0), 1))
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        let all = event.allTouches?.filter { $0.phase != .ended && $0.phase != .cancelled }.count ?? touches.count
        guard tracked == nil, all == 1, let touch = touches.first, !pencilOnly || touch.type == .pencil else {
            // A second finger: this is a pinch or a move of the page, not a use of the tool.
            giveUp()
            return
        }
        tracked = touch
        down = touch.location(in: view)
        dragging = false
        if paints {
            dragging = true
            state = .began
            onReadings(.began, [reading(touch)])
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let touch = tracked, touches.contains(touch) else { return }
        if paints {
            guard dragging else { return }
            state = .changed
            // The screen reads the Pencil more often than it draws. Every reading is used, so a fast curve stays round.
            onReadings(.changed, (event.coalescedTouches(for: touch) ?? [touch]).map(reading))
            return
        }
        let place = touch.location(in: view)
        if dragging {
            state = .changed
            onDrag(.changed, place)
        } else if hypot(place.x - down.x, place.y - down.y) > ToolTouchRecognizer.slack {
            dragging = true
            state = .began
            onDrag(.began, down)
            onDrag(.changed, place)
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let touch = tracked, touches.contains(touch) else { return }
        if dragging {
            // Cleared first: `reset` follows and must not take this for a drag the system cut short.
            dragging = false
            if paints {
                onReadings(.ended, [reading(touch)])
            } else {
                onDrag(.ended, touch.location(in: view))
            }
            state = .ended
        } else {
            onTap(down)
            state = .failed
        }
        tracked = nil
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        giveUp()
    }

    private func giveUp() {
        if dragging {
            dragging = false
            if paints {
                onReadings(.cancelled, [])
            } else {
                onDrag(.cancelled, down)
            }
            state = .cancelled
        } else {
            state = .failed
        }
        tracked = nil
    }

    // The tool never takes a touch away from the canvas's own gestures and is never held back by them: a pinch or
    // a two-finger tap has to work while a brush is chosen, and this recognizer stops by itself when a second
    // finger lands.
    override func canPrevent(_ preventedGestureRecognizer: UIGestureRecognizer) -> Bool {
        false
    }

    override func canBePrevented(by preventingGestureRecognizer: UIGestureRecognizer) -> Bool {
        false
    }

    override func reset() {
        super.reset()
        // The system can end the gesture without a last touch, when another gesture takes the touch over.
        if dragging {
            if paints {
                onReadings(.cancelled, [])
            } else {
                onDrag(.cancelled, down)
            }
        }
        dragging = false
        tracked = nil
    }
}

/// The open paint layer's pixels on the page. It is a plain layer whose picture is replaced whenever the pixels
/// change, and it is moved and sized with the drawing like the other pictures under and over it.
struct PaintLayerView: UIViewRepresentable {
    var surface: PaintSurface
    /// Counts up when the pixels changed.
    var tick: Int

    final class Coordinator {
        var shown: (surface: ObjectIdentifier, changes: Int)?
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isUserInteractionEnabled = false
        view.backgroundColor = .clear
        view.layer.contentsGravity = .resize
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {
        let now = (ObjectIdentifier(surface), surface.changes)
        if let shown = context.coordinator.shown, shown == now { return }
        context.coordinator.shown = now
        view.layer.contents = surface.makeImage()
    }
}

/// The PencilKit canvas with the app's Undo in place of its own. PencilKit's history loses its place as soon as
/// a drawing is handed to the canvas, so the editor keeps the steps and this passes Undo and Redo on to it,
/// from the taps of two and three fingers and from the iPad's own undo gestures alike.
final class DrawingCanvas: PKCanvasView {
    let steps = StepsUndoManager()

    override var undoManager: UndoManager? { steps }
}

/// An undo manager that records nothing itself and asks the editor instead.
final class StepsUndoManager: UndoManager {
    var has = (undo: false, redo: false)
    var onUndo: () -> Void = {}
    var onRedo: () -> Void = {}

    override init() {
        super.init()
        // What PencilKit registers here is dropped.
        disableUndoRegistration()
    }

    override var canUndo: Bool { has.undo }
    override var canRedo: Bool { has.redo }

    override func undo() {
        onUndo()
    }

    override func redo() {
        onRedo()
    }
}

extension CanvasContainer: UIPencilInteractionDelegate {
    /// A double tap on the Pencil's side. What it does is the app's own setting. The iPad's Pencil settings name
    /// actions this app does not have (a color palette, a shortcut), so of those only "Off" is followed.
    func pencilInteraction(_ interaction: UIPencilInteraction, didReceiveTap tap: UIPencilInteraction.Tap) {
        guard UIPencilInteraction.preferredTapAction != .ignore else { return }
        onPencilTap()
    }

    /// A squeeze of an Apple Pencil Pro. It is reported from the moment the fingers press until they let go, and
    /// acted on once, when they let go.
    func pencilInteraction(_ interaction: UIPencilInteraction, didReceiveSqueeze squeeze: UIPencilInteraction.Squeeze) {
        guard squeeze.phase == .ended, UIPencilInteraction.preferredSqueezeAction != .ignore else { return }
        onPencilSqueeze()
    }
}
