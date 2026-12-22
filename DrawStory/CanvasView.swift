import PencilKit
import SwiftUI

/// The drawing surface. Strokes are stored in canvas units (1920 x 1080 for a standard project)
/// and the view zooms to fit, so a drawing is the same on every screen size and exports at full size.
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

    func makeCoordinator() -> Coordinator {
        Coordinator(onChange: onChange)
    }

    func makeUIView(context: Context) -> CanvasContainer {
        let container = CanvasContainer(logicalSize: logicalSize)
        container.canvas.delegate = context.coordinator
        container.canvas.drawing = drawing
        container.canvas.tool = tool
        container.apply(pencilOnly: pencilOnly, tapToUndo: tapToUndo)
        context.coordinator.token = token
        onCanvas(container.canvas, token)
        return container
    }

    func updateUIView(_ container: CanvasContainer, context: Context) {
        context.coordinator.onChange = onChange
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
        var token: UUID?

        init(onChange: @escaping (UUID, PKDrawing) -> Void) {
            self.onChange = onChange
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

    init(logicalSize: CGSize) {
        self.logicalSize = logicalSize
        super.init(frame: .zero)
        canvas.backgroundColor = .clear
        canvas.isOpaque = false
        canvas.overrideUserInterfaceStyle = .light
        canvas.contentInsetAdjustmentBehavior = .never
        canvas.isScrollEnabled = false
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
        canvas.frame = bounds
        let scale = bounds.width / logicalSize.width
        if abs(canvas.zoomScale - scale) > 0.0001 {
            // Widen the limits first: zoomScale is clamped to them when set.
            canvas.minimumZoomScale = min(scale, canvas.minimumZoomScale)
            canvas.maximumZoomScale = max(scale, canvas.maximumZoomScale)
            canvas.zoomScale = scale
            // Equal limits turn off pinch zoom.
            canvas.minimumZoomScale = scale
            canvas.maximumZoomScale = scale
        }
        canvas.contentOffset = .zero
    }
}
