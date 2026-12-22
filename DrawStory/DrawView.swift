import DrawStoryCore
import SwiftUI

/// One panel as a short animation: its frames in a row, each a drawing that is held for a number of steps.
struct DrawView: View {
    var editor: EditorModel
    @State private var preview: PreviewItem?
    @State private var makingPreview = false
    @State private var pictureShown = false
    @State private var confirmDelete = false

    var body: some View {
        WorkLayout {
            drawingColumn
        } side: {
            sidePanel
        }
        .sheet(isPresented: $pictureShown) {
            PictureSheet(editor: editor)
        }
        .fullScreenCover(item: $preview) { item in
            PreviewPlayer(url: item.url)
        }
        .confirmationDialog(editor.currentPanel.frames.count > 1 ? "Delete this frame and its drawing?" : "Empty this frame? Its drawing and picture are removed.", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button(editor.currentPanel.frames.count > 1 ? "Delete frame" : "Empty frame", role: .destructive) { editor.deleteFrame() }
            Button("Keep it", role: .cancel) {}
        }
    }

    private var drawingColumn: some View {
        VStack(spacing: 10) {
            DrawingToolbar(editor: editor)
            CanvasArea(editor: editor)
            strip
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var strip: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(Array(editor.currentPanel.frames.enumerated()), id: \.element.id) { index, frame in
                        Button { editor.selectFrame(index) } label: {
                            VStack(alignment: .leading, spacing: 0) {
                                ZStack {
                                    Color.white
                                    if let thumbnail = editor.thumbnails[frame.id] {
                                        Image(uiImage: thumbnail).resizable().scaledToFit()
                                    }
                                }
                                .frame(width: 120, height: 67.5)
                                Text("\(index + 1) · held \(frame.hold)")
                                    .font(.system(size: 12))
                                    .foregroundStyle(Theme.ink)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 4)
                            }
                            .background(Color.white)
                            .overlay(Rectangle().strokeBorder(index == editor.selectedFrame ? Theme.accent : Theme.line, lineWidth: 2))
                        }
                        .buttonStyle(.plain)
                        .id(frame.id)
                        .accessibilityLabel("Frame \(index + 1)")
                    }
                }
            }
            .onChange(of: editor.selectedFrame) { _, new in
                let frames = editor.currentPanel.frames
                if frames.indices.contains(new) {
                    withAnimation { proxy.scrollTo(frames[new].id, anchor: .center) }
                }
            }
        }
        .frame(height: 96)
    }

    private var sidePanel: some View {
        let frames = editor.currentPanel.frames
        let frame = editor.currentFrame
        return VStack(alignment: .leading, spacing: 10) {
            SectionLabel("Panel \(editor.project.label(forPanelAt: editor.selected)), frame \(editor.selectedFrame + 1) of \(frames.count)")
            HStack(spacing: 6) {
                Button("Add frame") { editor.addFrame() }
                    .buttonStyle(FlatButtonStyle(kind: .dark, fill: true))
                Button("Duplicate") { editor.duplicateFrame() }
                    .buttonStyle(FlatButtonStyle(fill: true))
            }
            HStack(spacing: 6) {
                Button("Held shorter") { editor.changeHold(by: -1) }
                    .buttonStyle(FlatButtonStyle(fontSize: 13, fill: true))
                    .disabled(frame.hold <= 1)
                Button("Held longer") { editor.changeHold(by: 1) }
                    .buttonStyle(FlatButtonStyle(fontSize: 13, fill: true))
                    .disabled(frame.hold >= EditorModel.maxHold)
            }
            Text(timing(frame: frame, count: frames.count))
                .font(.system(size: 13))
                .foregroundStyle(Theme.mute)
                .fixedSize(horizontal: false, vertical: true)

            SectionLabel("Picture")
            if frame.photo != nil {
                HStack(spacing: 6) {
                    Button("The frame") { editor.setPhotoUse(.picture) }
                        .buttonStyle(FlatButtonStyle(kind: frame.photo == .picture ? .dark : .plain, fontSize: 13, fill: true))
                    Button("A guide") { editor.setPhotoUse(.guide) }
                        .buttonStyle(FlatButtonStyle(kind: frame.photo == .guide ? .dark : .plain, fontSize: 13, fill: true))
                    Button("Remove") { editor.removePicture() }
                        .buttonStyle(FlatButtonStyle(fontSize: 13, fill: true))
                }
            }
            Button(frame.photo == nil ? "Add a photo or picture" : "Add another as the next frame") { pictureShown = true }
                .buttonStyle(FlatButtonStyle(fill: true))

            Button("Stamps and history") { editor.openLibrary(from: .draw) }
            .buttonStyle(FlatButtonStyle(fontSize: 13, fill: true))

            VoiceControls(editor: editor, recordHeight: 52)

            Spacer(minLength: 0)

            HStack(spacing: 8) {
                Button(frames.count > 1 ? "Delete frame" : "Empty frame") { confirmDelete = true }
                    .buttonStyle(FlatButtonStyle(height: 48, fontSize: 13, fill: true))
                Button(makingPreview ? "Preparing" : "Play panel") { play() }
                    .buttonStyle(FlatButtonStyle(kind: .dark, height: 48, fill: true))
                    .disabled(makingPreview)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color.white)
    }

    private func timing(frame: PanelFrame, count: Int) -> String {
        let rate = editor.project.framesPerSecond
        let seconds = String(format: "%.2f", Double(frame.hold) / Double(rate))
        let held = "Held for \(frame.hold) of \(rate) steps a second (\(seconds) s)."
        if count == 1 {
            return held + " With one frame the panel is a still: it lasts as long as its voice, or 2 seconds."
        }
        return held + " The \(count) frames play in order and repeat for as long as the panel lasts (\(TimeText.short(editor.project.duration(of: editor.currentPanel))))."
    }

    private func play() {
        makingPreview = true
        Task {
            do {
                preview = PreviewItem(url: try await editor.previewPanel())
            } catch {
                editor.message = error.localizedDescription
            }
            makingPreview = false
        }
    }
}
