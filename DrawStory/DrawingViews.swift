import AVFoundation
import DrawStoryCore
import PhotosUI
import SwiftUI
import UIKit

// The parts Quick and Draw share: the tool row, the canvas with what lies under it, and the voice controls.

struct DrawingToolbar: View {
    var editor: EditorModel
    /// Quick and Draw can give the page the whole screen and paint. The scene background editor cannot.
    var canExpand = false
    @State private var settingsShown = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // The brushes get rows of their own: seven of them beside the other tools are wider than the
            // drawing on an 11-inch iPad. Labels never shorten to "Pe...".
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { ToolButtons(editor: editor, kinds: ToolKind.brushes) }
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) { ToolButtons(editor: editor, kinds: Array(ToolKind.brushes.prefix(4))) }
                    HStack(spacing: 8) { ToolButtons(editor: editor, kinds: Array(ToolKind.brushes.dropFirst(4))) }
                }
            }
            if canExpand {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) { ToolButtons(editor: editor, kinds: ToolKind.paints) }
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 8) { ToolButtons(editor: editor, kinds: Array(ToolKind.paints.prefix(3))) }
                        HStack(spacing: 8) { ToolButtons(editor: editor, kinds: Array(ToolKind.paints.dropFirst(3))) }
                    }
                }
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    ToolButtons(editor: editor, kinds: otherTools)
                    undoRedo
                    Spacer(minLength: 8)
                    WidthDots(editor: editor)
                }
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) { ToolButtons(editor: editor, kinds: otherTools) }
                    HStack(spacing: 8) {
                        undoRedo
                        WidthDots(editor: editor)
                    }
                }
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 4) {
                    InkSwatches(editor: editor, own: true)
                    InkPickerButton(editor: editor).padding(.leading, 4)
                    settingsButton.padding(.leading, 4)
                }
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 4) {
                        InkSwatches(editor: editor, own: false)
                        InkPickerButton(editor: editor).padding(.leading, 4)
                        settingsButton.padding(.leading, 4)
                    }
                    HStack(spacing: 4) { InkSwatches(editor: editor, own: true, standard: false) }
                }
            }
        }
    }

    private var otherTools: [ToolKind] {
        ToolKind.others + ToolKind.shapes + (canExpand ? [.fill] : [])
    }

    @ViewBuilder private var undoRedo: some View {
        Button { editor.undo() } label: { Text("Undo").fixedSize() }
            .buttonStyle(FlatButtonStyle())
            .disabled(!editor.canUndo)
        Button { editor.redo() } label: { Text("Redo").fixedSize() }
            .buttonStyle(FlatButtonStyle())
            .disabled(!editor.canRedo)
        if canExpand {
            Button { editor.drawingExpanded.toggle() } label: { Text("Full screen").fixedSize() }
                .buttonStyle(FlatButtonStyle())
                .accessibilityLabel("Full screen: show only the tools and the page")
        }
    }

    /// Opens the open brush's settings over the page. In full screen they are in the column beside it.
    private var settingsButton: some View {
        Button { settingsShown = true } label: { Text("Brush settings").fixedSize() }
            .buttonStyle(FlatButtonStyle())
            .popover(isPresented: $settingsShown) {
                ScrollView {
                    BrushSettings(editor: editor, paints: canExpand)
                        .padding(16)
                }
                .frame(width: 320)
                .frame(maxHeight: 620)
            }
    }
}

/// A button for each of some tools. The chosen tool is dark. While a shape, Fill or the eraser is the tool, the
/// brush whose ink and settings it takes is marked too.
struct ToolButtons: View {
    var editor: EditorModel
    var kinds: [ToolKind]
    var fill = false

    var body: some View {
        ForEach(kinds, id: \.self) { kind in
            Button { editor.choose(kind) } label: { fill ? AnyView(Text(kind.rawValue)) : AnyView(Text(kind.rawValue).fixedSize()) }
                .buttonStyle(FlatButtonStyle(kind: look(of: kind), fill: fill))
        }
    }

    private func look(of kind: ToolKind) -> FlatButtonStyle.Kind {
        if editor.toolKind == kind { return .dark }
        let takes = editor.toolKind.outline != nil || editor.toolKind == .fill
        return takes && editor.settingsKind == kind ? .accent : .plain
    }
}

/// The three quick widths of the open brush.
struct WidthDots: View {
    var editor: EditorModel
    /// How wide and high each button is.
    var side: CGFloat = 44

    var body: some View {
        ForEach(EditorModel.widthNames.indices, id: \.self) { index in
            Button { editor.chooseWidth(index) } label: {
                Circle()
                    .fill(Theme.ink)
                    .frame(width: CGFloat(6 + index * 6), height: CGFloat(6 + index * 6))
                    .frame(width: side, height: side)
                    .background(Color.white)
                    .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(editor.widthIndex == index ? Theme.ink : Theme.line, lineWidth: editor.widthIndex == index ? 2 : 1))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(EditorModel.widthNames[index])
        }
    }
}

/// The six standard inks and the colors picked for this project, newest first. A long press on one of the
/// project's own offers to take it out.
struct InkSwatches: View {
    var editor: EditorModel
    var own: Bool
    var standard = true
    /// The line between the standard inks and the project's own. Left out where the swatches wrap in a grid.
    var divided = true
    /// The side of a swatch's square. Under 30 the swatches are packed for the narrow panel.
    var size: CGFloat = 30

    var body: some View {
        if standard {
            ForEach(EditorModel.palette.indices, id: \.self) { index in
                Button { editor.chooseInk(index) } label: {
                    // The white ink needs an edge to be seen on the white bar; the other inks keep their plain square.
                    swatch(Color(uiColor: EditorModel.palette[index]), edged: index == EditorModel.palette.count - 1, chosen: editor.customInk == nil && editor.colorIndex == index)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(EditorModel.paletteNames[index])
            }
        }
        if own {
            if standard, divided, !editor.project.palette.isEmpty {
                Rectangle().fill(Theme.line).frame(width: 1, height: 30).padding(.horizontal, 4)
            }
            ForEach(editor.project.palette, id: \.self) { color in
                Button { editor.chooseInk(color) } label: {
                    swatch(Color(red: color.red, green: color.green, blue: color.blue, opacity: color.alpha), edged: true, chosen: editor.customInk?.matches(color) == true)
                }
                .buttonStyle(.plain)
                .contextMenu {
                    Button(role: .destructive) { editor.forgetInk(color) } label: { Text("Take this color out") }
                }
                .accessibilityLabel(Text(verbatim: "Project color \(color.hex)"))
            }
        }
    }

    private func swatch(_ color: Color, edged: Bool, chosen: Bool) -> some View {
        RoundedRectangle(cornerRadius: 4)
            .fill(color)
            .frame(width: size, height: size)
            .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(edged ? Theme.lineStrong : Color.clear, lineWidth: 1))
            .padding(size < 30 ? 4 : 5)
            .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(chosen ? Theme.ink : Color.clear, lineWidth: 2))
            // A swatch is 40 pt across. The rows are 44 pt high, so the height makes up the touch target.
            .frame(height: size < 30 ? 36 : 44)
            .contentShape(Rectangle())
    }
}

/// The open brush's settings: size and opacity for every brush, and for a paint brush its flow, spread and grain,
/// what the Pencil's pressure changes, the paper, a steady hand and the mirror.
struct BrushSettings: View {
    var editor: EditorModel
    /// False where only the line brushes are offered.
    var paints = true
    var fontSize: CGFloat = 15

    var body: some View {
        let kind = editor.settingsKind
        VStack(alignment: .leading, spacing: 10) {
            Text(verbatim: kind.rawValue)
                .font(.brand(17, .semibold))
                .foregroundStyle(Theme.ink)
            sizeGauge(kind)
            if kind == .eraser {
                CheckBox(isOn: editor.eraserPressure, label: "Pressing harder makes it wider") { editor.setEraserPressure(!editor.eraserPressure) }
                Text("On a paint layer. On a line layer the eraser is the iPad's own and keeps one width.")
                    .font(.brand(14))
                    .foregroundStyle(Theme.mute)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !AppSettings.pencilPressureIsOn, kind == .eraser || kind.medium != nil {
                Text("Pressure is turned off in Settings, under Pencil pressure. Pressing does nothing until it is on again.")
                    .font(.brand(14))
                    .foregroundStyle(Theme.mute)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if kind != .eraser {
                let opacity = editor.opacity(of: kind)
                StepGauge(title: "Opacity", value: percent(opacity), share: opacity, fontSize: fontSize, canLess: opacity > 0.101, canMore: opacity < 0.999,
                          less: { editor.setOpacity(stepped(opacity, by: -0.1), of: kind) }, more: { editor.setOpacity(stepped(opacity, by: 0.1), of: kind) })
            }
            if let medium = kind.medium {
                paintGauges(editor.paintBrush(medium))
            }
            if paints {
                CheckBox(isOn: editor.mirror, label: "Mirror: draw on both halves") { editor.mirror.toggle() }
            }
            if editor.brushIsChanged(kind) {
                Button { editor.resetBrush(kind) } label: { Text("Back to how the brush comes") }
                    .buttonStyle(FlatButtonStyle(height: 44, fontSize: fontSize, fill: true))
            }
        }
    }

    /// Size goes up and down by a fifth each step, so a fine brush and a wide one both take about as many steps.
    private func sizeGauge(_ kind: ToolKind) -> some View {
        let size = editor.size(of: kind), range = editor.sizes(of: kind)
        let share = log(size / range.lowerBound) / log(range.upperBound / range.lowerBound)
        return StepGauge(title: "Size", value: size < 10 ? String(format: "%.1f", size) : "\(Int(size.rounded()))", share: Double(share), fontSize: fontSize,
                         canLess: size > range.lowerBound + 0.01, canMore: size < range.upperBound - 0.01,
                         less: { editor.setSize(size / 1.2, of: kind) }, more: { editor.setSize(size * 1.2, of: kind) })
    }

    @ViewBuilder private func paintGauges(_ brush: PaintBrush) -> some View {
        if brush.medium != .eraser {
            StepGauge(title: "Flow: how fast it builds up", value: percent(brush.flow), share: brush.flow, fontSize: fontSize, canLess: brush.flow > 0.051, canMore: brush.flow < 0.999,
                      less: { change(brush) { $0.flow = stepped(brush.flow, by: -0.1) } }, more: { change(brush) { $0.flow = stepped(brush.flow, by: 0.1) } })
            StepGauge(title: "Spread: how far the marks scatter", value: percent(brush.spread), share: brush.spread, fontSize: fontSize, canLess: brush.spread > 0.001, canMore: brush.spread < 0.999,
                      less: { change(brush) { $0.spread = stepped(brush.spread, by: -0.1) } }, more: { change(brush) { $0.spread = stepped(brush.spread, by: 0.1) } })
        }
        if brush.medium == .charcoal || brush.medium == .pastel || brush.medium == .paint || brush.medium == .airbrush {
            StepGauge(title: "Grain: how much paper shows", value: percent(brush.grain), share: brush.grain, fontSize: fontSize, canLess: brush.grain > 0.001, canMore: brush.grain < 0.999,
                      less: { change(brush) { $0.grain = stepped(brush.grain, by: -0.1) } }, more: { change(brush) { $0.grain = stepped(brush.grain, by: 0.1) } })
            Text("Paper")
                .font(.brand(14))
                .foregroundStyle(Theme.mute)
            HStack(spacing: 6) {
                ForEach(PaperGrain.allCases, id: \.self) { paper in
                    Button { editor.setPaper(paper) } label: { Text(paper.label) }
                        .buttonStyle(FlatButtonStyle(kind: editor.paper == paper ? .dark : .plain, height: 44, fontSize: 14, fill: true))
                }
            }
        }
        CheckBox(isOn: brush.pressureSize, label: "Pressing harder makes it wider") { change(brush) { $0.pressureSize.toggle() } }
        CheckBox(isOn: brush.pressureOpacity, label: "Pressing harder makes it more solid") { change(brush) { $0.pressureOpacity.toggle() } }
        StepGauge(title: "Steady hand", value: percent(editor.steady), share: editor.steady, fontSize: fontSize, canLess: editor.steady > 0.001, canMore: editor.steady < 0.999,
                  less: { editor.setSteady(stepped(editor.steady, by: -0.1)) }, more: { editor.setSteady(stepped(editor.steady, by: 0.1)) })
    }

    private func change(_ brush: PaintBrush, _ edit: (inout PaintBrush) -> Void) {
        var changed = brush
        edit(&changed)
        editor.setPaintBrush(changed)
    }

    private func percent(_ value: Double) -> String {
        "\(Int((value * 100).rounded())) %"
    }

    /// Rounded to the step, so ten steps down from 100 percent land on 0 and not just above it.
    private func stepped(_ value: Double, by step: Double) -> Double {
        ((value + step) / abs(step)).rounded() * abs(step)
    }
}

/// The tools down one side of the page while it has the whole screen: every brush, the other tools, the open
/// brush's settings and the colors.
struct StudioColumn: View {
    var editor: EditorModel
    private let two = [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                Button { editor.drawingExpanded = false } label: { Text("Back to normal") }
                    .buttonStyle(FlatButtonStyle(kind: .dark, fill: true))
                    .accessibilityLabel("Back to normal: show the controls and the strip again")
                HStack(spacing: 6) {
                    Button { editor.undo() } label: { Text("Undo") }
                        .buttonStyle(FlatButtonStyle(fill: true))
                        .disabled(!editor.canUndo)
                    Button { editor.redo() } label: { Text("Redo") }
                        .buttonStyle(FlatButtonStyle(fill: true))
                        .disabled(!editor.canRedo)
                }
                SectionLabel("Line")
                LazyVGrid(columns: two, spacing: 6) { ToolButtons(editor: editor, kinds: ToolKind.brushes, fill: true) }
                SectionLabel("Paint")
                LazyVGrid(columns: two, spacing: 6) { ToolButtons(editor: editor, kinds: ToolKind.paints, fill: true) }
                SectionLabel("Tools")
                LazyVGrid(columns: two, spacing: 6) { ToolButtons(editor: editor, kinds: ToolKind.others + ToolKind.shapes + [.fill], fill: true) }
                SectionLabel("Brush")
                BrushSettings(editor: editor)
                SectionLabel("Color")
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 40), spacing: 4)], alignment: .leading, spacing: 4) {
                    InkSwatches(editor: editor, own: true)
                }
                InkPickerButton(editor: editor)
            }
            .padding(14)
        }
        .frame(width: 280)
        .background(Color.white)
    }
}

/// "More colors": opens the system's color picker on the pen's color. The pen follows the picker while it is
/// open, and the color it closes on is kept with the project.
struct InkPickerButton: View {
    var editor: EditorModel
    /// True makes the button as wide as its column and a little lower, for the side panel.
    var fill = false
    @State private var picker = InkPicker()

    var body: some View {
        Button { picker.open(editor: editor) } label: { Text("More colors").fixedSize() }
            .buttonStyle(FlatButtonStyle(height: fill ? 40 : 44, fontSize: fill ? 14 : 15, fill: fill))
            .background(InkPickerAnchor(picker: picker))
    }
}

/// A view of UIKit's under the button, for the picker to point its arrow at.
private struct InkPickerAnchor: UIViewRepresentable {
    var picker: InkPicker

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isUserInteractionEnabled = false
        picker.anchor = view
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {
        picker.anchor = view
    }
}

/// Shows `UIColorPickerViewController` from UIKit. The picker is a view controller of UIKit's and closes itself
/// for its eyedropper, which takes a color from anywhere on the screen.
@MainActor
final class InkPicker: NSObject, UIColorPickerViewControllerDelegate, UIAdaptivePresentationControllerDelegate {
    weak var anchor: UIView?
    private weak var editor: EditorModel?
    private var picked: InkColor?

    func open(editor: EditorModel) {
        guard let anchor, var top = anchor.window?.rootViewController else { return }
        while let over = top.presentedViewController { top = over }
        self.editor = editor
        picked = nil
        let picker = UIColorPickerViewController()
        picker.title = "Pen color"
        picker.supportsAlpha = true
        picker.selectedColor = editor.inkColor
        picker.delegate = self
        picker.modalPresentationStyle = .popover
        picker.popoverPresentationController?.sourceView = anchor
        picker.popoverPresentationController?.sourceRect = anchor.bounds
        picker.presentationController?.delegate = self
        top.present(picker, animated: true)
    }

    func colorPickerViewController(_ viewController: UIColorPickerViewController, didSelect color: UIColor, continuously: Bool) {
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        guard color.getRed(&red, green: &green, blue: &blue, alpha: &alpha) else { return }
        let ink = InkColor(red: red, green: green, blue: blue, alpha: alpha)
        picked = ink
        editor?.chooseInk(ink, keep: false)
    }

    func colorPickerViewControllerDidFinish(_ viewController: UIColorPickerViewController) {
        keep()
    }

    func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
        keep()
    }

    /// Both ways of closing can report, so the second one finds nothing left to keep.
    private func keep() {
        guard let ink = picked else { return }
        picked = nil
        editor?.chooseInk(ink)
    }
}

/// The page: the open frame's photo, the frame before it shown faintly, and the drawing on top, one layer of it live.
struct CanvasArea: View {
    var editor: EditorModel
    /// Quick is the one-drawing-a-panel screen: it shows at most the one frame before, never the frame after.
    var quick = false
    @Environment(AppSettings.self) private var settings
    /// How many times larger than fitted the drawing is shown, and how far the page's corner lies outside the view.
    @State private var zoom: CGFloat = 1
    @State private var pan: CGPoint = .zero
    @State private var fitRequest = 0

    var body: some View {
        // The page alone decides the size. Everything else is laid over it, so a photo of another
        // shape cannot stretch the page.
        (editor.pageIsBlack ? Color.black : Color.white)
            .aspectRatio(editor.canvasSize.width / editor.canvasSize.height, contentMode: .fit)
            .overlay {
                if let background = editor.currentBackground {
                    follow(Image(uiImage: background).resizable())
                }
            }
            .overlay {
                if let photo = editor.photoImage {
                    // A guide is a photo to draw over. It is shown faintly and stays out of the video.
                    follow(filling(photo).opacity(editor.currentFrame.photo == .guide ? 0.35 : 1))
                }
            }
            .overlay {
                if showsFrameBefore, let before = editor.onionPhoto {
                    follow(filling(before).opacity(0.25))
                }
            }
            .overlay {
                if editor.editingBackground != nil {
                    // A scene's background is drawn against the scene's first panel, in that panel's own colors.
                    if let onion = editor.onionImage {
                        follow(Image(uiImage: onion).resizable().opacity(0.2))
                    }
                } else {
                    // The furthest frame first, so the nearest lies on top. Each one further back is fainter.
                    ForEach(Array(editor.onionEarlier.prefix(quick ? 1 : 3).enumerated()).reversed(), id: \.offset) { place, earlier in
                        follow(Image(uiImage: earlier).renderingMode(.template).resizable().foregroundStyle(Theme.onionBefore).opacity(CanvasArea.onionFaintness[min(place, 2)]))
                    }
                    if !quick, let later = editor.onionLater {
                        follow(Image(uiImage: later).renderingMode(.template).resizable().foregroundStyle(Theme.onionAfter).opacity(CanvasArea.onionFaintness[0]))
                    }
                }
            }
            .overlay {
                if let below = editor.layersBelow {
                    follow(Image(uiImage: below).resizable())
                }
            }
            .overlay {
                CanvasView(
                    drawing: editor.drawing,
                    token: editor.drawingToken,
                    tool: editor.tool,
                    logicalSize: editor.canvasSize,
                    pencilOnly: settings.pencilOnly,
                    tapToUndo: settings.tapToUndo,
                    pressure: settings.pencilPressure,
                    strength: settings.pencilStrength,
                    hand: settings.pencilHand,
                    onChange: { token, drawing in editor.drawingChanged(drawing, token: token) },
                    onCanvas: { canvas, token in editor.canvasShows(canvas, token: token) },
                    ownTool: editor.usesOwnTool,
                    onToolDrag: { phase, point in editor.toolDrag(phase, at: point) },
                    onToolTap: { point, reach in editor.toolTap(at: point, reach: reach) },
                    paints: editor.paintsPixels,
                    onPaint: { phase, samples in editor.paintTouch(phase, samples) },
                    onToolUse: { began in editor.toolUse(began: began) },
                    canUndo: editor.canUndo,
                    canRedo: editor.canRedo,
                    onUndo: { editor.undo() },
                    onRedo: { editor.redo() },
                    onPencilTap: { editor.pencil(settings.pencilDoubleTap) },
                    onPencilSqueeze: { editor.pencil(settings.pencilSqueeze) },
                    fitRequest: fitRequest,
                    onView: { zoom, pan in
                        // The canvas reports on every step of a pinch. Only a real change redraws the layers.
                        if abs(zoom - self.zoom) > 0.0005 || abs(pan.x - self.pan.x) > 0.25 || abs(pan.y - self.pan.y) > 0.25 {
                            self.zoom = zoom
                            self.pan = pan
                        }
                    }
                )
            }
            .overlay {
                // The open layer's pixels, when it is a paint layer: over the layers under it, under those above.
                if let paint = editor.activePaint {
                    follow(PaintLayerView(surface: paint, tick: editor.paintTick))
                }
            }
            .overlay {
                if let above = editor.layersAbove {
                    follow(Image(uiImage: above).resizable())
                }
            }
            .overlay {
                // The panel's cut-outs where they start, a little see-through: they lie over the drawing in the
                // video, and what is drawn under one should still be seen here. They are placed in Staging.
                if editor.editingBackground == nil, !editor.currentPanel.cutouts.isEmpty {
                    follow(
                        GeometryReader { geo in
                            let scale = geo.size.width / editor.canvasSize.width
                            ForEach(editor.currentPanel.cutouts) { cutout in
                                if let image = editor.cutoutImages[cutout.id] {
                                    Image(uiImage: image)
                                        .resizable()
                                        .scaleEffect(x: cutout.flipped ? -1 : 1, y: 1)
                                        .frame(width: cutout.width * cutout.scale * scale, height: cutout.height * cutout.scale * scale)
                                        .position(x: cutout.x * geo.size.width, y: cutout.y * geo.size.height)
                                }
                            }
                        }
                        .opacity(0.6)
                    )
                }
            }
            .overlay {
                if let words = editor.bubbleOverlay {
                    // Shown so the drawing can leave room for them. They are placed and edited in Staging.
                    follow(Image(uiImage: words).resizable())
                }
            }
            .overlay {
                if editor.videoShape.cutsPicture {
                    follow(TallGuide(share: Double(editor.exportSize.width) / Double(editor.project.width)))
                }
            }
            .overlay {
                GeometryReader { geo in
                    ToolOverlay(editor: editor, scale: geo.size.width / editor.canvasSize.width * zoom, pan: pan)
                }
            }
            .clipped()
            .overlay(Rectangle().strokeBorder(Theme.lineStrong, lineWidth: 1))
            .overlay {
                if settings.guides != .none {
                    follow(PageGuideLines(guides: settings.guides))
                }
            }
            .overlay(alignment: .bottomLeading) {
                ToolNote(editor: editor).padding(8)
            }
            .overlay(alignment: .top) {
                // What the kind of project asks for on this panel, until something is drawn on it.
                if editor.editingBackground == nil, !editor.currentPanel.hint.isEmpty, editor.currentIsEmpty, editor.currentPanel.cutouts.isEmpty, editor.currentPanel.bubbles.isEmpty {
                    Text(editor.currentPanel.hint)
                        .font(.brand(16))
                        .foregroundStyle(Theme.mute)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(Color.white)
                        .overlay(Rectangle().strokeBorder(Theme.line, lineWidth: 1))
                        .padding(12)
                        .allowsHitTesting(false)
                }
            }
            .overlay(alignment: .topTrailing) {
                if zoom > 1.01 {
                    // The way back to the whole page. A double tap cannot be it: with a finger it would draw two dots.
                    Button { fitRequest += 1 } label: { Text(verbatim: "\(Int((zoom * 100).rounded())) %   Show the whole page").fixedSize() }
                        .buttonStyle(FlatButtonStyle(kind: .dark, height: 44, fontSize: 15))
                        .padding(8)
                        .accessibilityLabel("Show the whole page")
                }
            }
            .overlay {
                if editor.referenceShown, let reference = editor.referenceImage {
                    ReferenceInset(image: reference, corner: editor.referenceCorner) {
                        editor.referenceCorner = (editor.referenceCorner + 1) % 4
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// How strongly a faint frame shows: the nearest one, the one beyond it, and the third.
    static let onionFaintness: [Double] = [0.3, 0.18, 0.1]

    /// Moves and sizes a picture with the drawing when the page is zoomed. It never takes a touch from the canvas.
    private func follow<V: View>(_ view: V) -> some View {
        view
            .scaleEffect(zoom, anchor: .topLeading)
            .offset(x: -pan.x, y: -pan.y)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    /// A scene's background is always drawn against the scene's first panel, whatever was chosen for frames.
    private var showsFrameBefore: Bool {
        editor.onionShown || editor.editingBackground != nil
    }

    /// A photo covering the page, cropped where its shape differs, as the video shows it.
    private func filling(_ image: UIImage) -> some View {
        Color.clear
            .overlay(Image(uiImage: image).resizable().scaledToFill())
            .clipped()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// What Select and the shape tools show over the drawing: the loop being drawn, the line or shape being pulled
/// out, and the box round the picked strokes with its handles.
struct ToolOverlay: View {
    var editor: EditorModel
    /// Points on the screen for one canvas unit, and how far the page's corner lies outside the view.
    var scale: CGFloat
    var pan: CGPoint

    private func place(_ point: CGPoint) -> CGPoint {
        CGPoint(x: point.x * scale - pan.x, y: point.y * scale - pan.y)
    }

    private func canvasPoint(_ point: CGPoint) -> CGPoint {
        CGPoint(x: (point.x + pan.x) / max(scale, 0.0001), y: (point.y + pan.y) / max(scale, 0.0001))
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            if editor.lasso.count > 1 {
                dashed(Path { $0.addLines(editor.lasso.map(place)) })
            }
            if let draft = editor.shapeDraft, let outline = editor.toolKind.outline {
                Path { $0.addLines(SelectionGeometry.outline(outline, from: draft.from, to: draft.to, spacing: 10).map(place)) }
                    .stroke(Color(uiColor: editor.inkColor), style: StrokeStyle(lineWidth: max(editor.shapeWidth * scale, 1), lineCap: .round, lineJoin: .round))
                    .allowsHitTesting(false)
            }
            if let selection = editor.selection {
                picked(selection)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .coordinateSpace(name: ToolOverlay.space)
    }

    private static let space = "page"

    /// A dashed dark line on a white one, so it shows on a white page, a black page and over any ink.
    private func dashed(_ path: Path) -> some View {
        ZStack {
            path.stroke(Color.white, lineWidth: 3)
            path.stroke(Theme.ink, style: StrokeStyle(lineWidth: 1.5, dash: [6, 4]))
        }
        .allowsHitTesting(false)
    }

    @ViewBuilder private func picked(_ selection: StrokeSelection) -> some View {
        let change = editor.selectionChange
        let box = selection.bounds
        let corners = [CGPoint(x: box.minX, y: box.minY), CGPoint(x: box.maxX, y: box.minY), CGPoint(x: box.maxX, y: box.maxY), CGPoint(x: box.minX, y: box.maxY)]
            .map { place($0.applying(change)) }
        let middle = place(CGPoint(x: box.midX, y: box.midY).applying(change))
        let turnHandle = turnPlace(corners: corners, middle: middle)

        if !change.isIdentity, let picture = selection.picture {
            // The strokes are off the canvas while the finger holds them. Their picture stands in, changed the
            // way the strokes will be.
            let onScreen = change
                .concatenating(CGAffineTransform(scaleX: scale, y: scale))
                .concatenating(CGAffineTransform(translationX: -pan.x, y: -pan.y))
            Canvas { context, _ in
                context.concatenate(onScreen)
                context.draw(Image(uiImage: picture), in: selection.pictureFrame)
            }
            .allowsHitTesting(false)
        }
        dashed(Path { path in
            path.addLines(corners)
            path.closeSubpath()
            path.move(to: turnHandle.from)
            path.addLine(to: turnHandle.at)
        })
        ForEach(corners.indices, id: \.self) { index in
            handle(round: false)
                .position(corners[index])
                .gesture(
                    DragGesture(minimumDistance: 0, coordinateSpace: .named(ToolOverlay.space))
                        .onChanged { editor.resizeSelection(from: canvasPoint($0.startLocation), to: canvasPoint($0.location)) }
                        .onEnded { _ in editor.commitSelectionChange() }
                )
                .accessibilityLabel("Corner. Drag to make the picked lines larger or smaller.")
        }
        handle(round: true)
            .position(turnHandle.at)
            .gesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .named(ToolOverlay.space))
                    .onChanged { editor.turnSelection(from: canvasPoint($0.startLocation), to: canvasPoint($0.location)) }
                    .onEnded { _ in editor.commitSelectionChange() }
            )
            .accessibilityLabel("Drag to turn the picked lines.")
    }

    /// Where the handle for turning stands: 34 points out from the middle of the box's top side, or out from the
    /// bottom side when that would put it off the top of the page.
    private func turnPlace(corners: [CGPoint], middle: CGPoint) -> (from: CGPoint, at: CGPoint) {
        func out(_ a: CGPoint, _ b: CGPoint) -> (from: CGPoint, at: CGPoint) {
            let side = CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
            let away = CGPoint(x: side.x - middle.x, y: side.y - middle.y)
            let length = max(hypot(away.x, away.y), 0.001)
            return (side, CGPoint(x: side.x + away.x / length * 34, y: side.y + away.y / length * 34))
        }
        let top = out(corners[0], corners[1])
        return top.at.y < 16 ? out(corners[2], corners[3]) : top
    }

    /// A handle is drawn 14 points across and takes a touch 44 points across.
    private func handle(round: Bool) -> some View {
        Group {
            if round {
                Circle().fill(Color.white).overlay(Circle().strokeBorder(Theme.ink, lineWidth: 2))
            } else {
                Rectangle().fill(Color.white).overlay(Rectangle().strokeBorder(Theme.ink, lineWidth: 2))
            }
        }
        .frame(width: 14, height: 14)
        .frame(width: 44, height: 44)
        .contentShape(Rectangle())
    }
}

/// The line under the page for Select and the shape tools: what the tool does, or what can be done with the
/// picked strokes.
/// Lines over the page that help place a drawing. They are never part of a picture or a video.
struct PageGuideLines: View {
    var guides: PageGuides

    var body: some View {
        Canvas { context, size in
            var path = Path()
            func line(_ from: CGPoint, _ to: CGPoint) {
                path.move(to: from)
                path.addLine(to: to)
            }
            switch guides {
            case .none:
                break
            case .thirds:
                for share in [1.0 / 3, 2.0 / 3] {
                    line(CGPoint(x: size.width * share, y: 0), CGPoint(x: size.width * share, y: size.height))
                    line(CGPoint(x: 0, y: size.height * share), CGPoint(x: size.width, y: size.height * share))
                }
            case .phone:
                // What a phone app lays over a short: its header at the top, the title and the sound's name at
                // the bottom, its buttons down the right edge.
                line(CGPoint(x: 0, y: size.height * 0.1), CGPoint(x: size.width, y: size.height * 0.1))
                line(CGPoint(x: 0, y: size.height * 0.78), CGPoint(x: size.width, y: size.height * 0.78))
                line(CGPoint(x: size.width * 0.86, y: 0), CGPoint(x: size.width * 0.86, y: size.height))
            }
            context.stroke(path, with: .color(Theme.accent), style: StrokeStyle(lineWidth: 1.5, dash: [8, 6]))
        }
    }
}

struct ToolNote: View {
    var editor: EditorModel

    var body: some View {
        if let selection = editor.selection {
            HStack(spacing: 6) {
                Text(verbatim: selection.indices.count == 1 ? "1 line picked" : "\(selection.indices.count) lines picked")
                    .font(.brand(15))
                    .foregroundStyle(Theme.ink)
                    .fixedSize()
                    .padding(.horizontal, 6)
                Button { editor.flipSelection() } label: { Text("Flip").fixedSize() }
                    .buttonStyle(FlatButtonStyle())
                Button { editor.duplicateSelection() } label: { Text("Copy").fixedSize() }
                    .buttonStyle(FlatButtonStyle())
                Button { editor.deleteSelection() } label: { Text("Delete").fixedSize() }
                    .buttonStyle(FlatButtonStyle())
                Button { editor.clearSelection() } label: { Text("Let go").fixedSize() }
                    .buttonStyle(FlatButtonStyle(kind: .dark))
            }
            .padding(6)
            .background(Color.white)
            .overlay(Rectangle().strokeBorder(Theme.lineStrong, lineWidth: 1))
        } else if let hint {
            Text(hint)
                .font(.brand(15))
                .foregroundStyle(Theme.ink)
                .padding(.horizontal, 10)
                .frame(minHeight: 36)
                .background(Color.white)
                .overlay(Rectangle().strokeBorder(Theme.lineStrong, lineWidth: 1))
                .allowsHitTesting(false)
        }
    }

    private var hint: String? {
        switch editor.toolKind {
        case .select: return "Draw a loop round lines, or tap one, to pick them."
        case .line: return "Drag on the page for a straight line."
        case .box: return "Drag on the page from one corner of the box to the other."
        case .oval: return "Drag on the page from one corner of the oval to the other."
        case .fill: return "Tap an area to fill it with the color. Lines hold the paint in."
        case .charcoal, .pastel, .oil, .paint, .airbrush, .smudge:
            return "\(editor.toolKind.rawValue), on paint layer \(editor.activeLayer + 1) of \(editor.layers.count)."
        default: return nil
        }
    }
}

/// The reference picture in a corner of the page. A tap moves it to the next corner, out of the way of the drawing.
struct ReferenceInset: View {
    var image: UIImage
    var corner: Int
    var move: () -> Void

    private var alignment: Alignment {
        switch corner {
        case 1: return .bottomTrailing
        case 2: return .bottomLeading
        case 3: return .topLeading
        default: return .topTrailing
        }
    }

    var body: some View {
        GeometryReader { geo in
            Image(uiImage: image)
                .resizable()
                .scaledToFit()
                .frame(maxWidth: geo.size.width * 0.26, maxHeight: geo.size.height * 0.36)
                .background(Color.white)
                .overlay(Rectangle().strokeBorder(Theme.ink, lineWidth: 1.5))
                .onTapGesture(perform: move)
                .padding(8)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: alignment)
        }
        .accessibilityElement()
        .accessibilityLabel("Reference picture. Tap to move it to another corner.")
        .accessibilityAddTraits(.isButton)
    }
}

/// Buttons side by side where their labels fit whole, and one under the other where they do not: the narrow
/// panel beside the page is 212 pt inside, and a label is never cut to make a row fit.
struct FitRow<Content: View>: View {
    var spacing: CGFloat = 6
    @ViewBuilder var content: Content

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: spacing) { content }
            VStack(spacing: spacing) { content }
        }
    }
}

/// The buttons to the library and to Staging, in the controls of Quick and Draw.
struct MoreScreens: View {
    var editor: EditorModel
    var origin: AppTab
    /// Lower buttons, for the side panel that also holds the tools.
    var compact = false

    var body: some View {
        // Side by side only where each gets at least 180 pt: in the 292 pt column beside the drawing the labels
        // were cut to "Stamps and hi...", so there they go one under the other.
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 6) {
                library.frame(minWidth: 180)
                words.frame(minWidth: 180)
            }
            VStack(spacing: compact ? 6 : 8) {
                library
                words
            }
        }
    }

    private var library: some View {
        Button("Stamps and history") { editor.openLibrary(from: origin) }
            .buttonStyle(FlatButtonStyle(height: compact ? 40 : 44, fontSize: compact ? 14 : 15, fill: true))
    }

    private var words: some View {
        Button("Text and bubbles") { editor.openStaging() }
            .buttonStyle(FlatButtonStyle(height: compact ? 40 : 44, fontSize: compact ? 14 : 15, fill: true))
    }
}

/// Two dashed lines marking the middle column that a tall or a square cut of the video keeps.
struct TallGuide: View {
    /// The column's width as a share of the picture's width.
    var share: Double

    var body: some View {
        GeometryReader { geo in
            let left = geo.size.width * (1 - share) / 2
            let right = geo.size.width * (1 + share) / 2
            Path { path in
                path.move(to: CGPoint(x: left, y: 0))
                path.addLine(to: CGPoint(x: left, y: geo.size.height))
                path.move(to: CGPoint(x: right, y: 0))
                path.addLine(to: CGPoint(x: right, y: geo.size.height))
            }
            .stroke(Theme.attention, style: StrokeStyle(lineWidth: 1.5, dash: [8, 6]))
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The work area beside its controls. Wide screens put them side by side, with the controls on the side the
/// drawing hand does not cover; tall screens put the controls underneath.
struct WorkLayout<Main: View, Side: View, Footer: View>: View {
    @Environment(AppSettings.self) private var settings
    /// True shows the main part alone, without the controls beside or under it.
    var expanded = false
    /// Quick and Draw on a wide screen: the column takes its width from the settings, moves to the other side
    /// when its top bar is dragged there, and snaps between its widths when its inner edge is dragged. The
    /// column then stays beside the page in full screen too.
    var adjustable = false
    /// For an adjustable column: whether the page has the whole screen now, and what its button for that does.
    var isFullScreen = false
    var onFullScreen: (() -> Void)?
    /// Set to put the controls beside the main part whatever the screen's shape. Quick and Draw do for a tall
    /// page on an upright iPad: under four rows of tools and over the controls it was left a few centimeters.
    var beside: Bool?
    @ViewBuilder var main: Main
    @ViewBuilder var side: Side
    /// Controls that stay in view under the others however many those are, such as Next panel. The others
    /// scroll above them when the column runs out of room.
    @ViewBuilder var footer: Footer
    /// While the column's top bar is dragged: true when letting go would put the column on the left.
    @State private var dropLeft: Bool?

    var body: some View {
        GeometryReader { geo in
            let wide = beside ?? (geo.size.width >= geo.size.height)
            if expanded, !(adjustable && wide) {
                main
            } else if wide {
                let adjusts = adjustable
                HStack(spacing: 0) {
                    if settings.leftHanded {
                        column(adjusts: adjusts, total: geo.size.width).frame(width: adjusts ? settings.panelWidth.points : 300)
                        edge(adjusts: adjusts, total: geo.size.width)
                        main
                    } else {
                        main
                        edge(adjusts: adjusts, total: geo.size.width)
                        column(adjusts: adjusts, total: geo.size.width).frame(width: adjusts ? settings.panelWidth.points : 300)
                    }
                }
                .coordinateSpace(name: WorkLayoutSpace.name)
                .overlay(alignment: dropLeft == true ? .leading : .trailing) {
                    // Where the column lands if the finger lifts now.
                    if let dropLeft, dropLeft != settings.leftHanded {
                        Rectangle().fill(Theme.accent).frame(width: 8).allowsHitTesting(false)
                    }
                }
            } else {
                VStack(spacing: 0) {
                    main
                    Divider()
                    // As tall as the controls need, up to half the screen with what is pinned under them; past that
                    // they scroll.
                    ViewThatFits(in: .vertical) {
                        side.fixedSize(horizontal: false, vertical: true)
                        ScrollView { side.fixedSize(horizontal: false, vertical: true) }
                    }
                    .frame(maxHeight: geo.size.height * (Footer.self == EmptyView.self ? 0.5 : 0.38))
                    .background(Color.white)
                    if Footer.self != EmptyView.self {
                        Rectangle().fill(Theme.line).frame(height: 1)
                    }
                    footer
                        .background(Color.white)
                }
            }
        }
    }

    /// The controls as a full-height column. They scroll when there are more than fit.
    private func column(adjusts: Bool, total: CGFloat) -> some View {
        VStack(spacing: 0) {
            if adjusts {
                header(total: total)
                Rectangle().fill(Theme.line).frame(height: 1)
            }
            ViewThatFits(in: .vertical) {
                side
                ScrollView { side.fixedSize(horizontal: false, vertical: true) }
            }
            .frame(maxHeight: .infinity, alignment: .top)
            if Footer.self != EmptyView.self {
                // The controls above can scroll under this edge, so it is drawn.
                Rectangle().fill(Theme.line).frame(height: 1)
            }
            footer
        }
        .background(Color.white)
    }

    /// The column's top bar. Dragging it across the middle of the screen moves the column to that side, which is
    /// the same choice as the drawing hand in Settings.
    private func header(total: CGFloat) -> some View {
        let rail = settings.panelWidth == .rail
        return HStack(spacing: 6) {
            PanelGrip()
                .accessibilityElement()
                .accessibilityLabel("Move the panel to the other side")
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { settings.setLeftHanded(!settings.leftHanded) }
            if !rail {
                Spacer(minLength: 0)
                Button { settings.setPanelWidth(.rail) } label: { Text("Fold").fixedSize() }
                    .buttonStyle(FlatButtonStyle(height: 32, fontSize: 13))
                    .accessibilityLabel("Fold the panel to a narrow rail")
                if let onFullScreen {
                    Button { onFullScreen() } label: { Text(isFullScreen ? "Back" : "Full screen").fixedSize() }
                        .buttonStyle(FlatButtonStyle(kind: isFullScreen ? .dark : .plain, height: 32, fontSize: 13))
                        .accessibilityLabel(isFullScreen ? "Back to normal: show the tabs and the strip again" : "Full screen: hide the tabs and the strip")
                }
            }
        }
        .padding(.horizontal, rail ? 0 : 8)
        .frame(maxWidth: .infinity, minHeight: 44)
        .background(Color.white)
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 8, coordinateSpace: .named(WorkLayoutSpace.name))
                .onChanged { dropLeft = $0.location.x < total / 2 }
                .onEnded { value in
                    let left = value.location.x < total / 2
                    dropLeft = nil
                    if left != settings.leftHanded { settings.setLeftHanded(left) }
                }
        )
    }

    /// The line between the page and the column. On an adjustable column it is also a handle: dragging it snaps
    /// the column to the nearest of its widths.
    @ViewBuilder private func edge(adjusts: Bool, total: CGFloat) -> some View {
        if adjusts {
            Rectangle().fill(Theme.line).frame(width: 1)
                .overlay {
                    // Wider than it looks, so a finger finds it.
                    Color.white.opacity(0.001)
                        .frame(width: 24)
                        .overlay(RoundedRectangle(cornerRadius: 1).fill(Theme.lineStrong).frame(width: 5, height: 48))
                        .contentShape(Rectangle())
                        .gesture(
                            DragGesture(minimumDistance: 3, coordinateSpace: .named(WorkLayoutSpace.name))
                                .onChanged { value in
                                    let wanted = settings.leftHanded ? value.location.x : total - value.location.x
                                    if let nearest = PanelWidth.allCases.min(by: { abs($0.points - wanted) < abs($1.points - wanted) }) {
                                        settings.setPanelWidth(nearest)
                                    }
                                }
                        )
                        .accessibilityElement()
                        .accessibilityLabel("Panel width")
                        .accessibilityValue(settings.panelWidth.label)
                        .accessibilityAdjustableAction { direction in
                            let all = PanelWidth.allCases
                            guard let now = all.firstIndex(of: settings.panelWidth) else { return }
                            let next = direction == .increment ? min(now + 1, all.count - 1) : max(now - 1, 0)
                            settings.setPanelWidth(all[next])
                        }
                }
                .zIndex(1)
        } else {
            Divider()
        }
    }
}

enum WorkLayoutSpace {
    static let name = "work layout"
}

extension WorkLayout where Footer == EmptyView {
    init(expanded: Bool = false, @ViewBuilder main: () -> Main, @ViewBuilder side: () -> Side) {
        self.init(expanded: expanded, main: main, side: side, footer: { EmptyView() })
    }
}

/// Record, the take that exists, and the voice effect, for the open panel.
struct VoiceControls: View {
    var editor: EditorModel
    var recordHeight: CGFloat = 96
    /// Closer together and with lower effect buttons, for the side panel that also holds the tools.
    var compact = false
    @State private var confirmDelete = false

    private var recordLabel: String {
        if let count = editor.countdown {
            return "Starting in \(count)"
        }
        return editor.recorder.isRecording ? "Stop  \(TimeText.short(editor.recorder.elapsed))" : "Record voice"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 8 : 12) {
            Button {
                Task { await editor.toggleRecording() }
            } label: {
                Text(recordLabel)
            }
            .buttonStyle(FlatButtonStyle(kind: editor.recorder.isRecording || editor.countdown != nil ? .dark : .accent, height: recordHeight, fontSize: recordHeight > 60 ? 20 : 15, fill: true))

            if editor.recorder.isRecording {
                LevelMeter(level: editor.recorder.level)
                if editor.recorder.reducingNoise {
                    Text("Background noise is being reduced. For the strongest setting, open the microphone modes and pick Voice Isolation.")
                        .font(.brand(14))
                        .foregroundStyle(Theme.mute)
                        .fixedSize(horizontal: false, vertical: true)
                    // The system only offers its microphone modes while an app is listening with voice processing on.
                    Button("Microphone modes") { AVCaptureDevice.showSystemUserInterface(.microphoneModes) }
                        .buttonStyle(FlatButtonStyle(height: 44, fontSize: 15, fill: true))
                }
            }

            if editor.microphoneDenied {
                MicrophoneHelp()
            }

            if let length = editor.currentPanel.voiceDuration {
                // The length on a line of its own: beside two buttons of full height it broke in two.
                Text("Recorded, \(TimeText.short(length))")
                    .font(.brand(15, .semibold))
                    .foregroundStyle(Theme.ink)
                HStack(spacing: 8) {
                    Button(editor.playback.isPlaying ? "Stop" : "Play") { editor.playVoice() }
                        .buttonStyle(FlatButtonStyle(height: 44, fontSize: 15, fill: true))
                    Button("Delete") { confirmDelete = true }
                        .buttonStyle(FlatButtonStyle(height: 44, fontSize: 15, fill: true))
                        .confirmationDialog("Delete this voice? It goes to the trash for 30 days.", isPresented: $confirmDelete, titleVisibility: .visible) {
                            Button("Delete the voice", role: .destructive) { editor.deleteVoice() }
                            Button("Keep it", role: .cancel) {}
                        }
                }
                FitRow(spacing: 8) {
                    Button { editor.trimVoice() } label: { Text("Trim silence").fixedSize() }
                        .buttonStyle(FlatButtonStyle(height: 44, fontSize: 15, fill: true))
                    if editor.canUndoTrim {
                        Button { editor.undoTrim() } label: { Text("Take as recorded").fixedSize() }
                            .buttonStyle(FlatButtonStyle(height: 44, fontSize: 15, fill: true))
                    }
                }
                .disabled(editor.recorder.isRecording)
                FitRow(spacing: 8) {
                    Button { editor.shortenVoice(atStart: true) } label: { Text("Start: cut 0.1 s").fixedSize() }
                        .buttonStyle(FlatButtonStyle(height: 44, fontSize: 14, fill: true))
                        .accessibilityLabel("Cut a tenth of a second off the start of the take")
                    Button { editor.shortenVoice(atStart: false) } label: { Text("End: cut 0.1 s").fixedSize() }
                        .buttonStyle(FlatButtonStyle(height: 44, fontSize: 14, fill: true))
                        .accessibilityLabel("Cut a tenth of a second off the end of the take")
                }
                .disabled(editor.recorder.isRecording)
                Button { editor.cutSheetShown = true } label: { Text("Cut a part out").fixedSize() }
                    .buttonStyle(FlatButtonStyle(height: 44, fontSize: 15, fill: true))
                    .disabled(editor.recorder.isRecording)
                // These make a new take of another length, so they sit with the cuts and "Undo trim" takes them back.
                FitRow(spacing: 8) {
                    Button { editor.remakeVoice(speed: 0.8) } label: { Text("Slower").fixedSize() }
                        .buttonStyle(FlatButtonStyle(height: 44, fontSize: 14, fill: true))
                        .accessibilityLabel("Make the take slower at the same pitch")
                    Button { editor.remakeVoice(speed: 1.25) } label: { Text("Faster").fixedSize() }
                        .buttonStyle(FlatButtonStyle(height: 44, fontSize: 14, fill: true))
                        .accessibilityLabel("Make the take faster at the same pitch")
                    Button { editor.remakeVoice(backwards: true) } label: { Text("Backwards").fixedSize() }
                        .buttonStyle(FlatButtonStyle(height: 44, fontSize: 14, fill: true))
                        .accessibilityLabel("Turn the take back to front")
                }
                .disabled(editor.recorder.isRecording)
            }

            SectionLabel("Voice")
            HStack(spacing: 6) {
                ForEach(VoiceEffect.allCases, id: \.self) { effect in
                    Button(effect.label) { editor.setEffect(effect) }
                        .buttonStyle(FlatButtonStyle(kind: editor.currentPanel.voiceEffect == effect ? .dark : .plain, height: compact ? 38 : 44, fontSize: compact ? 14 : 15, fill: true))
                }
            }
            VoiceRoomControls(editor: editor, fontSize: compact ? 14 : 15)
        }
    }
}

/// Where the open panel's voice seems to be spoken, and whether its background noise is taken out.
/// Both are added when the voice plays and in the video; the take itself stays as it was recorded.
struct VoiceRoomControls: View {
    var editor: EditorModel
    var fontSize: CGFloat = 15

    var body: some View {
        // Nothing to put in a room until the panel has a voice.
        if editor.currentPanel.voiceDuration != nil {
            SectionLabel("Sound")
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
                ForEach(VoiceSound.allCases, id: \.self) { sound in
                    Button { editor.setSound(sound) } label: { Text(sound.label) }
                        .buttonStyle(FlatButtonStyle(kind: editor.currentPanel.voiceSound == sound ? .dark : .plain, height: 44, fontSize: fontSize, fill: true))
                }
            }
            toneSettings
            SectionLabel("Room")
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
                ForEach(VoiceRoom.allCases, id: \.self) { room in
                    // In the narrow panel a cell is 103 pt, and the longest name gets a little smaller to stay whole.
                    Button { editor.setRoom(room) } label: { Text(room.label).fixedSize(horizontal: fontSize >= 15, vertical: false) }
                        .buttonStyle(FlatButtonStyle(kind: editor.currentPanel.voiceRoom == room ? .dark : .plain, height: 44, fontSize: fontSize, fill: true))
                }
            }
            if editor.currentPanel.voiceRoom != .none {
                roomSettings
            }
            if editor.project.panels.filter({ $0.sceneID == editor.currentPanel.sceneID }).count > 1 {
                Button {
                    let changed = editor.useRoomOnScene()
                    editor.message = changed == 0 ? "Every panel of this scene already has this room." : "\(changed) other \(changed == 1 ? "panel" : "panels") of this scene now \(changed == 1 ? "has" : "have") this room, its settings and this distance."
                } label: { Text("Use this room on the whole scene") }
                    .buttonStyle(FlatButtonStyle(height: 44, fontSize: fontSize, fill: true))
                    .accessibilityLabel("Give every panel of this scene this panel's room, room settings and distance")
            }
            if editor.currentPanel.voiceIsProcessed {
                // The quickest way to hear what the settings do: the same take with none of them.
                Button { editor.playVoice(asRecorded: true) } label: { Text(editor.playback.isPlaying ? "Stop" : "Play it as recorded") }
                    .buttonStyle(FlatButtonStyle(height: 44, fontSize: fontSize, fill: true))
                    .disabled(editor.recorder.isRecording)
            }
            CheckBox(isOn: editor.currentPanel.voiceClean, label: "Take out background noise") {
                editor.setVoiceClean(!editor.currentPanel.voiceClean)
            }
            Text("Takes out a steady sound behind the voice, such as a fan, hiss or a hum. Play the voice to hear it with and without.")
                .font(.brand(14))
                .foregroundStyle(Theme.mute)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

extension VoiceRoomControls {
    /// How strong the room is, how long it rings and how bright it is, each with a gauge and a step either way.
    @ViewBuilder fileprivate var roomSettings: some View {
        let mix = editor.currentPanel.roomMix
        StepGauge(title: "How much of the room", value: "\(Int((mix.amount * 100).rounded())) %", share: mix.amount / Panel.roomAmounts.upperBound, fontSize: fontSize,
                  canLess: mix.amount > Panel.roomAmounts.lowerBound + 0.001, canMore: mix.amount < Panel.roomAmounts.upperBound - 0.001,
                  less: { step(mix, amount: -0.1) }, more: { step(mix, amount: 0.1) })
        StepGauge(title: "How long it rings", value: "\(Int((mix.tail * 100).rounded())) %", share: (mix.tail - Panel.roomTails.lowerBound) / (Panel.roomTails.upperBound - Panel.roomTails.lowerBound), fontSize: fontSize,
                  canLess: mix.tail > Panel.roomTails.lowerBound + 0.001, canMore: mix.tail < Panel.roomTails.upperBound - 0.001,
                  less: { step(mix, tail: -0.25) }, more: { step(mix, tail: 0.25) })
        StepGauge(title: "Dull or bright", value: toneName(mix.tone), share: (mix.tone + 1) / 2, fontSize: fontSize, lessLabel: "Duller", moreLabel: "Brighter",
                  canLess: mix.tone > Panel.roomTones.lowerBound + 0.001, canMore: mix.tone < Panel.roomTones.upperBound - 0.001,
                  less: { step(mix, tone: -0.25) }, more: { step(mix, tone: 0.25) })
        if mix != .standard {
            Button { editor.setRoomMix(.standard) } label: { Text("Back to the room as built") }
                .buttonStyle(FlatButtonStyle(height: 44, fontSize: fontSize, fill: true))
        }
    }

    /// Bass, treble and how far away the voice is, each with a gauge and a step either way.
    @ViewBuilder fileprivate var toneSettings: some View {
        let tone = editor.currentPanel.voiceTone
        StepGauge(title: "Bass", value: shelfName(tone.bass), share: (tone.bass + 1) / 2, fontSize: fontSize,
                  canLess: tone.bass > -0.999, canMore: tone.bass < 0.999,
                  less: { editor.setTone(VoiceTone(bass: stepped(tone.bass, by: -0.25), treble: tone.treble, distance: tone.distance)) },
                  more: { editor.setTone(VoiceTone(bass: stepped(tone.bass, by: 0.25), treble: tone.treble, distance: tone.distance)) })
        StepGauge(title: "Treble", value: shelfName(tone.treble), share: (tone.treble + 1) / 2, fontSize: fontSize,
                  canLess: tone.treble > -0.999, canMore: tone.treble < 0.999,
                  less: { editor.setTone(VoiceTone(bass: tone.bass, treble: stepped(tone.treble, by: -0.25), distance: tone.distance)) },
                  more: { editor.setTone(VoiceTone(bass: tone.bass, treble: stepped(tone.treble, by: 0.25), distance: tone.distance)) })
        StepGauge(title: "How far away", value: distanceName(tone.distance), share: tone.distance, fontSize: fontSize, lessLabel: "Closer", moreLabel: "Further",
                  canLess: tone.distance > 0.001, canMore: tone.distance < 0.999,
                  less: { editor.setTone(VoiceTone(bass: tone.bass, treble: tone.treble, distance: stepped(tone.distance, by: -0.25))) },
                  more: { editor.setTone(VoiceTone(bass: tone.bass, treble: tone.treble, distance: stepped(tone.distance, by: 0.25))) })
    }

    private func stepped(_ value: Double, by step: Double) -> Double {
        ((value + step) / abs(step)).rounded() * abs(step)
    }

    private func shelfName(_ value: Double) -> String {
        let dB = Int((value * VoiceTone.shelf).rounded())
        return dB == 0 ? "As recorded" : (dB > 0 ? "+\(dB) dB" : "\(dB) dB")
    }

    private func distanceName(_ distance: Double) -> String {
        switch Int((distance * 4).rounded()) {
        case 0: return "Close"
        case 1: return "A few steps"
        case 2: return "Across the room"
        case 3: return "Down the street"
        default: return "Far off"
        }
    }

    private func step(_ mix: RoomMix, amount: Double = 0, tail: Double = 0, tone: Double = 0) {
        // Rounded to the step, so ten steps down from 100 percent land on 0 and not just above it.
        func stepped(_ value: Double, by step: Double) -> Double { step == 0 ? value : ((value + step) / abs(step)).rounded() * abs(step) }
        editor.setRoomMix(RoomMix(amount: stepped(mix.amount, by: amount), tail: stepped(mix.tail, by: tail), tone: stepped(mix.tone, by: tone)))
    }

    private func toneName(_ tone: Double) -> String {
        let steps = Int((abs(tone) * 4).rounded())
        if steps == 0 { return "As built" }
        return tone < 0 ? "Duller, \(steps) of 4" : "Brighter, \(steps) of 4"
    }
}

/// One setting with a name, its value on a bar, and a step down and a step up.
struct StepGauge: View {
    var title: String
    var value: String
    /// How full the bar is, 0 to 1.
    var share: Double
    var fontSize: CGFloat = 15
    var lessLabel = "Less"
    var moreLabel = "More"
    var canLess = true
    var canMore = true
    var less: () -> Void
    var more: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.brand(14))
                .foregroundStyle(Theme.mute)
            HStack(spacing: 6) {
                Button(action: less) { Text(lessLabel).fixedSize() }
                    .buttonStyle(FlatButtonStyle(height: 44, fontSize: fontSize))
                    .disabled(!canLess)
                    .accessibilityLabel("\(title): \(lessLabel)")
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Rectangle().fill(Color.white)
                        Rectangle().fill(Theme.accent).frame(width: geo.size.width * min(max(share, 0), 1))
                        Text(verbatim: value)
                            .font(.brand(fontSize, .semibold))
                            .foregroundStyle(Theme.ink)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                            .frame(maxWidth: .infinity)
                    }
                }
                .frame(height: 44)
                .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Theme.lineStrong, lineWidth: 1))
                .clipShape(RoundedRectangle(cornerRadius: 4))
                .accessibilityElement()
                .accessibilityLabel(title)
                .accessibilityValue(value)
                Button(action: more) { Text(moreLabel).fixedSize() }
                    .buttonStyle(FlatButtonStyle(height: 44, fontSize: fontSize))
                    .disabled(!canMore)
                    .accessibilityLabel("\(title): \(moreLabel)")
            }
        }
    }
}

/// Shows the open panel's take as bars and cuts a marked stretch out of it, for a cough or a false start.
struct VoiceCutSheet: View {
    var editor: EditorModel
    @Environment(\.dismiss) private var dismiss
    @State private var bars: [Double] = []
    @State private var length: Double = 0
    /// The stretch to cut out, in seconds from the start of the take.
    @State private var from: Double = 0
    @State private var to: Double = 0

    private static let barCount = 160
    /// The shortest stretch the markers can close to, in seconds.
    private static let least = 0.05

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Cut a part out")
                .font(.brand(22, .bold))
                .foregroundStyle(Theme.ink)
            Text("The bars are the take from start to end, taller where it is louder. Drag the two markers around the part to take out, such as a cough or a false start. What is left is joined.")
                .font(.brand(15))
                .foregroundStyle(Theme.mute)
                .fixedSize(horizontal: false, vertical: true)

            GeometryReader { geo in
                let width = max(geo.size.width, 1)
                let scale = width / max(length, 0.001)
                ZStack(alignment: .topLeading) {
                    Theme.ground
                    Rectangle()
                        .fill(Theme.accent)
                        .frame(width: max(2, (to - from) * scale))
                        .offset(x: from * scale)
                    Canvas { context, size in
                        guard !bars.isEmpty else { return }
                        let step = size.width / CGFloat(bars.count)
                        for (index, bar) in bars.enumerated() {
                            let height = max(2, CGFloat(bar) * (size.height - 8))
                            let rect = CGRect(x: CGFloat(index) * step, y: (size.height - height) / 2, width: max(1, step - 1), height: height)
                            context.fill(Path(rect), with: .color(Theme.ink))
                        }
                    }
                    .allowsHitTesting(false)
                    marker(at: from * scale, label: "Start of the part") { x in
                        from = min(max(x / scale, 0), to - Self.least)
                    }
                    marker(at: to * scale, label: "End of the part") { x in
                        to = max(min(x / scale, length), from + Self.least)
                    }
                }
                .coordinateSpace(name: "take")
            }
            .frame(height: 140)
            .overlay(Rectangle().strokeBorder(Theme.lineStrong, lineWidth: 1))
            .accessibilityElement(children: .contain)

            Text(verbatim: summary)
                .font(.brand(15, .semibold))
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 6) {
                Button { from = max(0, from - 0.05) } label: { Text("Start earlier").fixedSize() }
                    .buttonStyle(FlatButtonStyle(height: 44, fontSize: 15, fill: true))
                Button { from = min(from + 0.05, to - Self.least) } label: { Text("Start later").fixedSize() }
                    .buttonStyle(FlatButtonStyle(height: 44, fontSize: 15, fill: true))
                Button { to = max(to - 0.05, from + Self.least) } label: { Text("End earlier").fixedSize() }
                    .buttonStyle(FlatButtonStyle(height: 44, fontSize: 15, fill: true))
                Button { to = min(length, to + 0.05) } label: { Text("End later").fixedSize() }
                    .buttonStyle(FlatButtonStyle(height: 44, fontSize: 15, fill: true))
            }

            HStack(spacing: 8) {
                Button(editor.playback.isPlaying ? "Stop" : "Play the part") { editor.playVoicePart(from...to) }
                    .buttonStyle(FlatButtonStyle(height: 52, fontSize: 16, fill: true))
                Button("Cut it out") {
                    if editor.cutOutOfVoice(from...to) {
                        load()
                    }
                }
                .buttonStyle(FlatButtonStyle(kind: .accent, height: 52, fontSize: 16, fill: true))
            }
            if editor.canUndoTrim {
                Button("Put the take back as it was recorded") {
                    editor.undoTrim()
                    load()
                }
                .buttonStyle(FlatButtonStyle(height: 44, fontSize: 15, fill: true))
            }
            if let message = editor.message {
                Text(message)
                    .font(.brand(15))
                    .foregroundStyle(Theme.attention)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            Button("Done") { dismiss() }
                .buttonStyle(FlatButtonStyle(height: 48, fill: true))
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color.white)
        .presentationDetents([.large])
        .onAppear { load() }
        .onDisappear { editor.playback.stop() }
    }

    private var summary: String {
        let cut = to - from
        return String(format: "From %.2f s to %.2f s. %.2f s to cut, %.2f s of %.2f s left.", from, to, cut, max(0, length - cut), length)
    }

    /// Reads the take again and puts the markers around its middle fifth.
    private func load() {
        let take = editor.voiceBars(Self.barCount)
        bars = take.bars
        length = take.length
        from = length * 0.4
        to = max(length * 0.6, from + Self.least)
    }

    /// A line down the bars with a square to hold it by. `move` gets the finger's place along the take in points.
    private func marker(at x: CGFloat, label: String, move: @escaping (CGFloat) -> Void) -> some View {
        VStack(spacing: 0) {
            Rectangle()
                .fill(Color.white)
                .overlay(Rectangle().strokeBorder(Theme.ink, lineWidth: 2))
                .frame(width: 18, height: 18)
            Rectangle()
                .fill(Theme.ink)
                .frame(width: 2)
        }
        // A finger needs more than the line to land on.
        .frame(width: 44)
        .contentShape(Rectangle())
        .offset(x: x - 22)
        .gesture(
            DragGesture(minimumDistance: 0, coordinateSpace: .named("take"))
                .onChanged { value in move(value.location.x) }
        )
        .accessibilityLabel(label)
    }
}

/// Choose a picture or take a photo to put under the drawing.
struct PictureSheet: View {
    var editor: EditorModel
    @Environment(\.dismiss) private var dismiss
    @State private var item: PhotosPickerItem?
    @State private var use: PhotoUse = .picture
    /// The picture becomes the project's reference in a corner of the page, not a frame.
    @State private var asReference = false
    @State private var cameraShown = false
    @State private var stopMotionShown = false
    @State private var pickingFile = false
    /// The picture the stop motion camera shows faintly over its live view: the last frame so far.
    @State private var lineUp: UIImage?
    @State private var loading = false
    @State private var problem: String?

    private var cameraAvailable: Bool {
        UIImagePickerController.isSourceTypeAvailable(.camera)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Add a picture")
                .font(.brand(22, .bold))
                .foregroundStyle(Theme.ink)
            SectionLabel("Use it as")
            HStack(spacing: 6) {
                Button("The frame") {
                    use = .picture
                    asReference = false
                }
                .buttonStyle(FlatButtonStyle(kind: !asReference && use == .picture ? .dark : .plain, fill: true))
                Button("A guide to draw over") {
                    use = .guide
                    asReference = false
                }
                .buttonStyle(FlatButtonStyle(kind: !asReference && use == .guide ? .dark : .plain, fill: true))
                Button("A reference") { asReference = true }
                    .buttonStyle(FlatButtonStyle(kind: asReference ? .dark : .plain, fill: true))
            }
            Text(asReference ? "The picture sits in a corner of the page on every panel of this project, to look at while you draw. It is left out of the video. A tap on it moves it to another corner." : (use == .picture ? "The picture is part of the video. You can still draw on top of it." : "The picture shows faintly while you draw and is left out of the video."))
                .font(.brand(15))
                .foregroundStyle(Theme.mute)
                .fixedSize(horizontal: false, vertical: true)

            Button(cameraAvailable ? "Take photo" : "Take photo (this device has no camera)") { cameraShown = true }
                .buttonStyle(FlatButtonStyle(kind: .accent, height: 64, fontSize: 18, fill: true))
                .disabled(!cameraAvailable)
            Button {
                lineUp = editor.pictureToLineUpWith()
                stopMotionShown = true
            } label: {
                Text(StopMotionCamera.isAvailable ? "Stop motion camera" : "Stop motion camera (this device has no camera)").fixedSize()
            }
            .buttonStyle(FlatButtonStyle(height: 52, fontSize: 16, fill: true))
            // Its photos are frames of the video. A guide or a reference is one picture, taken with Take photo.
            .disabled(!StopMotionCamera.isAvailable || asReference || use != .picture)
            .fullScreenCover(isPresented: $stopMotionShown) {
                StopMotionCamera(
                    aspect: editor.canvasSize.width / max(editor.canvasSize.height, 1),
                    previous: lineUp,
                    onPhoto: { image in
                        editor.addPicture(image, use: .picture)
                        lineUp = editor.pictureToLineUpWith()
                    },
                    onDone: { stopMotionShown = false }
                )
            }
            PhotosPicker(selection: $item, matching: .images) {
                Text(loading ? "Loading the picture" : "Choose a photo or screenshot")
            }
            .buttonStyle(FlatButtonStyle(height: 52, fontSize: 16, fill: true))
            .disabled(loading)
            HStack(spacing: 8) {
                Button {
                    if UIPasteboard.general.hasImages, let image = UIPasteboard.general.image {
                        place(image)
                        dismiss()
                    } else {
                        problem = "There is no picture on the clipboard. Copy one first, in Photos, Safari or Files."
                    }
                } label: { Text("Paste a picture").fixedSize() }
                .buttonStyle(FlatButtonStyle(height: 48, fontSize: 15, fill: true))
                .keyboardShortcut("v", modifiers: .command)
                Button { pickingFile = true } label: { Text(loading ? "Reading the file" : "Choose a file: picture, GIF or video").fixedSize() }
                    .buttonStyle(FlatButtonStyle(height: 48, fontSize: 15, fill: true))
                    .disabled(loading)
            }
            .fileImporter(isPresented: $pickingFile, allowedContentTypes: FrameImport.pickerTypes) { result in
                guard case .success(let url) = result else { return }
                readFile(url)
            }

            Text("A picture goes on the open frame when that frame is empty. Otherwise it goes on a new frame after it, so one photo after another makes stop motion. The stop motion camera stays open between photos and shows the last frame faintly over the live picture, so the next photo can be lined up with it. Keep the iPad still between photos: a stand, or leaned against books.")
                .font(.brand(15))
                .foregroundStyle(Theme.mute)
                .fixedSize(horizontal: false, vertical: true)
            if let problem {
                Text(problem)
                    .font(.brand(15))
                    .foregroundStyle(Theme.attention)
            }
            Spacer(minLength: 0)
            Button("Done") { dismiss() }
                .buttonStyle(FlatButtonStyle(height: 48, fill: true))
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color.white)
        .presentationDetents([.large])
        .onChange(of: item) { _, picked in
            guard let picked else { return }
            loading = true
            problem = nil
            Task {
                if let data = try? await picked.loadTransferable(type: Data.self), let image = UIImage(data: data) {
                    place(image)
                    dismiss()
                } else {
                    problem = "That picture could not be read."
                }
                loading = false
                item = nil
            }
        }
        .fullScreenCover(isPresented: $cameraShown) {
            CameraPicker { image in
                place(image)
            }
            .ignoresSafeArea()
        }
    }

    private func place(_ image: UIImage) {
        if asReference {
            editor.setReference(image)
        } else {
            editor.addPicture(image, use: use)
        }
    }

    /// A still picture goes where a photo goes. An animated GIF or a video comes in as frames of this panel.
    private func readFile(_ url: URL) {
        loading = true
        problem = nil
        let reference = asReference
        let chosenUse = use
        Task {
            let allowed = url.startAccessingSecurityScopedResource()
            defer {
                if allowed { url.stopAccessingSecurityScopedResource() }
                loading = false
            }
            do {
                // Smaller and fewer than the reader's own limits: every frame is held in memory until it is saved.
                let read = try await FrameImport.frames(from: url, stepsPerSecond: editor.project.framesPerSecond, limit: 96, maxSide: 1280)
                guard let first = read.frames.first else { throw FrameImport.Problem.noFrames }
                if reference || read.frames.count == 1 {
                    place(UIImage(cgImage: first.image))
                } else {
                    editor.addFrames(read.frames, use: chosenUse)
                    if read.cutShort {
                        editor.message = "The file was longer than \(read.frames.count) frames, so only its first \(read.frames.count) came in."
                    }
                }
                dismiss()
            } catch {
                problem = error.localizedDescription
            }
        }
    }
}

/// The system camera. The photo comes back through `onPhoto`; closing without a photo changes nothing.
struct CameraPicker: UIViewControllerRepresentable {
    var onPhoto: (UIImage) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: CameraPicker

        init(_ parent: CameraPicker) {
            self.parent = parent
        }

        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let image = info[.originalImage] as? UIImage {
                parent.onPhoto(image)
            }
            parent.dismiss()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            parent.dismiss()
        }
    }
}
