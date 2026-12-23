import AVFoundation
import DrawStoryCore
import PhotosUI
import SwiftUI
import UIKit

// The parts Quick and Draw share: the tool row, the canvas with what lies under it, and the voice controls.

struct DrawingToolbar: View {
    var editor: EditorModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // The brushes get a row of their own: seven of them beside the other tools are wider than the
            // drawing on an 11-inch iPad. Labels never shorten to "Pe...".
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { brushes(ToolKind.brushes) }
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) { brushes(Array(ToolKind.brushes.prefix(4))) }
                    HStack(spacing: 8) { brushes(Array(ToolKind.brushes.dropFirst(4))) }
                }
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    tools
                    Spacer(minLength: 8)
                    inks
                }
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) { tools }
                    HStack(spacing: 8) { inks }
                }
            }
        }
    }

    private func brushes(_ kinds: [ToolKind]) -> some View {
        ForEach(kinds, id: \.self) { kind in
            Button { editor.toolKind = kind } label: { Text(kind.rawValue).fixedSize() }
                .buttonStyle(FlatButtonStyle(kind: editor.toolKind == kind ? .dark : .plain))
        }
    }

    @ViewBuilder private var tools: some View {
        ForEach(ToolKind.others, id: \.self) { kind in
            Button { editor.toolKind = kind } label: { Text(kind.rawValue).fixedSize() }
                .buttonStyle(FlatButtonStyle(kind: editor.toolKind == kind ? .dark : .plain))
        }
        Button { editor.undo() } label: { Text("Undo").fixedSize() }
            .buttonStyle(FlatButtonStyle())
        Button { editor.redo() } label: { Text("Redo").fixedSize() }
            .buttonStyle(FlatButtonStyle())
    }

    @ViewBuilder private var inks: some View {
        ForEach(EditorModel.palette.indices, id: \.self) { index in
            Button { editor.colorIndex = index } label: {
                RoundedRectangle(cornerRadius: 4)
                    .fill(Color(uiColor: EditorModel.palette[index]))
                    .frame(width: 30, height: 30)
                    // The white ink needs an edge to be seen on the white bar; the other inks keep their plain square.
                    .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(index == EditorModel.palette.count - 1 ? Theme.lineStrong : Color.clear, lineWidth: 1))
                    .padding(5)
                    .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(editor.colorIndex == index ? Theme.ink : Color.clear, lineWidth: 2))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(EditorModel.paletteNames[index])
        }
        ForEach(EditorModel.widthNames.indices, id: \.self) { index in
            Button { editor.widthIndex = index } label: {
                Circle()
                    .fill(Theme.ink)
                    .frame(width: CGFloat(6 + index * 6), height: CGFloat(6 + index * 6))
                    .frame(width: 40, height: 40)
                    .background(Color.white)
                    .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(editor.widthIndex == index ? Theme.ink : Theme.line, lineWidth: editor.widthIndex == index ? 2 : 1))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(EditorModel.widthNames[index])
        }
    }
}

/// The page: the open frame's photo, the frame before it shown faintly, and the drawing on top, one layer of it live.
struct CanvasArea: View {
    var editor: EditorModel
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
                if showsFrameBefore, let onion = editor.onionImage {
                    follow(Image(uiImage: onion).resizable().opacity(0.2))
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
                    onChange: { token, drawing in editor.drawingChanged(drawing, token: token) },
                    onCanvas: { canvas, token in editor.canvasShows(canvas, token: token) },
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
            .clipped()
            .overlay(Rectangle().strokeBorder(Theme.lineStrong, lineWidth: 1))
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

/// The buttons to the library and to Staging, in the controls of Quick and Draw.
struct MoreScreens: View {
    var editor: EditorModel
    var origin: AppTab

    var body: some View {
        // Side by side only where each gets at least 180 pt: in the 292 pt column beside the drawing the labels
        // were cut to "Stamps and hi...", so there they go one under the other.
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 6) {
                library.frame(minWidth: 180)
                words.frame(minWidth: 180)
            }
            VStack(spacing: 8) {
                library
                words
            }
        }
    }

    private var library: some View {
        Button("Stamps and history") { editor.openLibrary(from: origin) }
            .buttonStyle(FlatButtonStyle(fontSize: 15, fill: true))
    }

    private var words: some View {
        Button("Text and bubbles") { editor.openStaging() }
            .buttonStyle(FlatButtonStyle(fontSize: 15, fill: true))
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
    @ViewBuilder var main: Main
    @ViewBuilder var side: Side
    /// Controls that stay in view under the others however many those are, such as Next panel. The others
    /// scroll above them when the column runs out of room.
    @ViewBuilder var footer: Footer

    var body: some View {
        GeometryReader { geo in
            if geo.size.width >= geo.size.height {
                HStack(spacing: 0) {
                    if settings.leftHanded {
                        column.frame(width: 300)
                        Divider()
                        main
                    } else {
                        main
                        Divider()
                        column.frame(width: 300)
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
    private var column: some View {
        VStack(spacing: 0) {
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
}

extension WorkLayout where Footer == EmptyView {
    init(@ViewBuilder main: () -> Main, @ViewBuilder side: () -> Side) {
        self.init(main: main, side: side, footer: { EmptyView() })
    }
}

/// Record, the take that exists, and the voice effect, for the open panel.
struct VoiceControls: View {
    var editor: EditorModel
    var recordHeight: CGFloat = 96
    @State private var confirmDelete = false

    private var recordLabel: String {
        if let count = editor.countdown {
            return "Starting in \(count)"
        }
        return editor.recorder.isRecording ? "Stop  \(TimeText.short(editor.recorder.elapsed))" : "Record voice"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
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
                HStack(spacing: 8) {
                    Button("Trim silence") { editor.trimVoice() }
                        .buttonStyle(FlatButtonStyle(height: 44, fontSize: 15, fill: true))
                    if editor.canUndoTrim {
                        Button("Undo trim") { editor.undoTrim() }
                            .buttonStyle(FlatButtonStyle(height: 44, fontSize: 15, fill: true))
                    }
                }
                .disabled(editor.recorder.isRecording)
                HStack(spacing: 8) {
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
            }

            SectionLabel("Voice")
            HStack(spacing: 6) {
                ForEach(VoiceEffect.allCases, id: \.self) { effect in
                    Button(effect.label) { editor.setEffect(effect) }
                        .buttonStyle(FlatButtonStyle(kind: editor.currentPanel.voiceEffect == effect ? .dark : .plain, fill: true))
                }
            }
            VoiceRoomControls(editor: editor)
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
            SectionLabel("Room")
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
                ForEach(VoiceRoom.allCases, id: \.self) { room in
                    Button { editor.setRoom(room) } label: { Text(room.label).fixedSize() }
                        .buttonStyle(FlatButtonStyle(kind: editor.currentPanel.voiceRoom == room ? .dark : .plain, height: 44, fontSize: fontSize, fill: true))
                }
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
