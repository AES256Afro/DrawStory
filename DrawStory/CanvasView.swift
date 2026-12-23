import PencilKit
import SwiftUI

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
    /// Called with the token of the drawing the canvas was showing when the change happened.
    var onChange: (UUID, PKDrawing) -> Void
    /// Called each time the canvas has been given a drawing, with that drawing's token.
    var onCanvas: (PKCanvasView, UUID) -> Void
    /// Counts up each time the page should go back to fitting the view.
    var fitRequest = 0
    /// Called when the zoom or the place changes: how many times larger than fitted, and how far the page's
    /// top left corner lies outside the view, in points. What is laid under and over the drawing follows these.
    var onView: (CGFloat, CGPoint) -> Void = { _, _ in }

    func makeCoordinator() -> Coordinator {
        Coordinator(onChange: onChange, onView: onView)
    }

    func makeUIView(context: Context) -> CanvasContainer {
        let container = CanvasContainer(logicalSize: logicalSize)
        container.canvas.delegate = context.coordinator
        container.canvas.drawing = drawing
        container.canvas.tool = tool
        container.apply(pencilOnly: pencilOnly, tapToUndo: tapToUndo)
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
        if context.coordinator.fitRequest != fitRequest {
            context.coordinator.fitRequest = fitRequest
            container.fit()
        }
        if context.coordinator.token != token {
            context.coordinator.token = token
            container.canvas.drawing = drawing
            // Undo must not reach back into the panel that was open before.
            container.canvas.undoManager?.removeAllActions()
            onCanvas(container.canvas, token)
        }
        container.canvas.tool = tool
        container.apply(pencilOnly: pencilOnly, tapToUndo: tapToUndo)
    }

    final class Coordinator: NSObject, PKCanvasViewDelegate {
        var onChange: (UUID, PKDrawing) -> Void
        var onView: (CGFloat, CGPoint) -> Void
        var token: UUID?
        var fitRequest = 0
        weak var container: CanvasContainer?

        init(onChange: @escaping (UUID, PKDrawing) -> Void, onView: @escaping (CGFloat, CGPoint) -> Void) {
            self.onChange = onChange
            self.onView = onView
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
    let canvas = PKCanvasView()
    private let logicalSize: CGSize
    /// How many times larger than fitted the drawing can be made.
    static let closest: CGFloat = 4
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
    }

    private let undoTap = UITapGestureRecognizer()
    private let redoTap = UITapGestureRecognizer()

    /// The settings from the Start screen: who may draw, and whether taps undo.
    func apply(pencilOnly: Bool, tapToUndo: Bool) {
        canvas.drawingPolicy = pencilOnly ? .pencilOnly : .anyInput
        undoTap.isEnabled = tapToUndo
        redoTap.isEnabled = tapToUndo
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
