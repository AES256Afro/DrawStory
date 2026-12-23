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

/// The page: the open frame's photo, the frame before it shown faintly, and the drawing on top.
struct CanvasArea: View {
    var editor: EditorModel
    @Environment(AppSettings.self) private var settings

    var body: some View {
        // The white page alone decides the size. Everything else is laid over it, so a photo of another
        // shape cannot stretch the page.
        Color.white
            .aspectRatio(editor.canvasSize.width / editor.canvasSize.height, contentMode: .fit)
            .overlay {
                if let photo = editor.photoImage {
                    // A guide is a photo to draw over. It is shown faintly and stays out of the video.
                    filling(photo).opacity(editor.currentFrame.photo == .guide ? 0.35 : 1)
                }
            }
            .overlay {
                if let before = editor.onionPhoto {
                    filling(before).opacity(0.25)
                }
            }
            .overlay {
                if let onion = editor.onionImage {
                    Image(uiImage: onion)
                        .resizable()
                        .opacity(0.2)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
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
                    onCanvas: { canvas, token in editor.canvasShows(canvas, token: token) }
                )
            }
            .overlay {
                if let words = editor.bubbleOverlay {
                    // Shown so the drawing can leave room for them. They are placed and edited in Staging.
                    Image(uiImage: words)
                        .resizable()
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .overlay {
                if editor.videoShape == .tall {
                    TallGuide(share: Double(editor.exportSize.width) / Double(editor.project.width))
                }
            }
            .overlay(Rectangle().strokeBorder(Theme.lineStrong, lineWidth: 1))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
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
            .buttonStyle(FlatButtonStyle(fontSize: 13, fill: true))
    }

    private var words: some View {
        Button("Text and bubbles") { editor.tab = .staging }
            .buttonStyle(FlatButtonStyle(fontSize: 13, fill: true))
    }
}

/// Two dashed lines marking the middle column that the tall cut of the video keeps.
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
struct WorkLayout<Main: View, Side: View>: View {
    @Environment(AppSettings.self) private var settings
    @ViewBuilder var main: Main
    @ViewBuilder var side: Side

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
                    // As tall as the controls need, up to half the screen; past that they scroll.
                    ViewThatFits(in: .vertical) {
                        side.fixedSize(horizontal: false, vertical: true)
                        ScrollView { side.fixedSize(horizontal: false, vertical: true) }
                    }
                    .frame(maxHeight: geo.size.height * 0.5)
                    .background(Color.white)
                }
            }
        }
    }

    /// The controls as a full-height column. They scroll when there are more than fit.
    private var column: some View {
        ViewThatFits(in: .vertical) {
            side
            ScrollView { side.fixedSize(horizontal: false, vertical: true) }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Color.white)
    }
}

/// Record, the take that exists, and the voice effect, for the open panel.
struct VoiceControls: View {
    var editor: EditorModel
    var recordHeight: CGFloat = 96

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
                    Text("Background noise is being reduced.")
                        .font(.brand(12))
                        .foregroundStyle(Theme.mute)
                }
            }

            if editor.microphoneDenied {
                MicrophoneHelp()
            }

            if let length = editor.currentPanel.voiceDuration {
                HStack(spacing: 8) {
                    Text("Recorded, \(TimeText.short(length))")
                        .font(.brand(13, .semibold))
                        .foregroundStyle(Theme.ink)
                    Spacer()
                    Button(editor.playback.isPlaying ? "Stop" : "Play") { editor.playVoice() }
                        .buttonStyle(FlatButtonStyle(height: 36, fontSize: 13))
                    Button("Delete") { editor.deleteVoice() }
                        .buttonStyle(FlatButtonStyle(height: 36, fontSize: 13))
                }
                HStack(spacing: 8) {
                    Button("Trim silence") { editor.trimVoice() }
                        .buttonStyle(FlatButtonStyle(height: 36, fontSize: 13, fill: true))
                    if editor.canUndoTrim {
                        Button("Undo trim") { editor.undoTrim() }
                            .buttonStyle(FlatButtonStyle(height: 36, fontSize: 13, fill: true))
                    }
                }
                .disabled(editor.recorder.isRecording)
            }

            SectionLabel("Voice")
            HStack(spacing: 6) {
                ForEach(VoiceEffect.allCases, id: \.self) { effect in
                    Button(effect.label) { editor.setEffect(effect) }
                        .buttonStyle(FlatButtonStyle(kind: editor.currentPanel.voiceEffect == effect ? .dark : .plain, fill: true))
                }
            }
        }
    }
}

/// Choose a picture or take a photo to put under the drawing.
struct PictureSheet: View {
    var editor: EditorModel
    @Environment(\.dismiss) private var dismiss
    @State private var item: PhotosPickerItem?
    @State private var use: PhotoUse = .picture
    @State private var cameraShown = false
    @State private var loading = false
    @State private var problem: String?

    private var cameraAvailable: Bool {
        UIImagePickerController.isSourceTypeAvailable(.camera)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Picture as a frame")
                .font(.brand(22, .bold))
                .foregroundStyle(Theme.ink)
            SectionLabel("Use it as")
            HStack(spacing: 6) {
                Button("The frame") { use = .picture }
                    .buttonStyle(FlatButtonStyle(kind: use == .picture ? .dark : .plain, fill: true))
                Button("A guide to draw over") { use = .guide }
                    .buttonStyle(FlatButtonStyle(kind: use == .guide ? .dark : .plain, fill: true))
            }
            Text(use == .picture ? "The picture is part of the video. You can still draw on top of it." : "The picture shows faintly while you draw and is left out of the video.")
                .font(.brand(13))
                .foregroundStyle(Theme.mute)

            Button(cameraAvailable ? "Take photo" : "Take photo (this device has no camera)") { cameraShown = true }
                .buttonStyle(FlatButtonStyle(kind: .accent, height: 64, fontSize: 17, fill: true))
                .disabled(!cameraAvailable)
            PhotosPicker(selection: $item, matching: .images) {
                Text(loading ? "Loading the picture" : "Choose a photo or screenshot")
            }
            .buttonStyle(FlatButtonStyle(height: 52, fontSize: 15, fill: true))
            .disabled(loading)

            Text("A picture goes on the open frame when that frame is empty. Otherwise it goes on a new frame after it, so one photo after another makes stop motion. Keep the iPad still between photos: a stand, or leaned against books.")
                .font(.brand(13))
                .foregroundStyle(Theme.mute)
                .fixedSize(horizontal: false, vertical: true)
            if let problem {
                Text(problem)
                    .font(.brand(13))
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
                    editor.addPicture(image, use: use)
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
                editor.addPicture(image, use: use)
            }
            .ignoresSafeArea()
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
