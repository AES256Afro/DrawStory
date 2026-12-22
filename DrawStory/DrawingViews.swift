import DrawStoryCore
import PhotosUI
import SwiftUI
import UIKit

// The parts Quick and Draw share: the tool row, the canvas with what lies under it, and the voice controls.

struct DrawingToolbar: View {
    var editor: EditorModel

    var body: some View {
        // One row when the screen is wide enough, two when it is not. Labels never shorten to "Pe...".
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

    @ViewBuilder private var tools: some View {
        ForEach(ToolKind.allCases, id: \.self) { kind in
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
        ForEach(EditorModel.widths.indices, id: \.self) { index in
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

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button {
                Task { await editor.toggleRecording() }
            } label: {
                Text(editor.recorder.isRecording ? "Stop  \(TimeText.short(editor.recorder.elapsed))" : "Record voice")
            }
            .buttonStyle(FlatButtonStyle(kind: editor.recorder.isRecording ? .dark : .accent, height: recordHeight, fontSize: recordHeight > 60 ? 20 : 15, fill: true))

            if editor.microphoneDenied {
                MicrophoneHelp()
            }

            if let length = editor.currentPanel.voiceDuration {
                HStack(spacing: 8) {
                    Text("Recorded, \(TimeText.short(length))")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Theme.ink)
                    Spacer()
                    Button(editor.playback.isPlaying ? "Stop" : "Play") { editor.playVoice() }
                        .buttonStyle(FlatButtonStyle(height: 36, fontSize: 13))
                    Button("Delete") { editor.deleteVoice() }
                        .buttonStyle(FlatButtonStyle(height: 36, fontSize: 13))
                }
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
                .font(.system(size: 22, weight: .bold))
                .foregroundStyle(Theme.ink)
            SectionLabel("Use it as")
            HStack(spacing: 6) {
                Button("The frame") { use = .picture }
                    .buttonStyle(FlatButtonStyle(kind: use == .picture ? .dark : .plain, fill: true))
                Button("A guide to draw over") { use = .guide }
                    .buttonStyle(FlatButtonStyle(kind: use == .guide ? .dark : .plain, fill: true))
            }
            Text(use == .picture ? "The picture is part of the video. You can still draw on top of it." : "The picture shows faintly while you draw and is left out of the video.")
                .font(.system(size: 13))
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
                .font(.system(size: 13))
                .foregroundStyle(Theme.mute)
                .fixedSize(horizontal: false, vertical: true)
            if let problem {
                Text(problem)
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.accent)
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
