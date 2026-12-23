import DrawStoryCore
import SwiftUI

/// One panel as a short animation: its frames in a row, each a drawing that is held for a number of steps.
struct DrawView: View {
    var editor: EditorModel
    @Environment(AppSettings.self) private var settings
    @State private var preview: PreviewItem?
    @State private var makingPreview = false
    @State private var pictureShown = false
    @State private var confirmDelete = false
    @State private var confirmDeleteLayer = false

    var body: some View {
        WorkLayout(expanded: editor.drawingExpanded) {
            drawingColumn
        } side: {
            sidePanel
        } footer: {
            footer
        }
        .confirmationDialog("Delete layer \(editor.activeLayer + 1) with what is drawn on it? The frame as it is now is kept under Earlier versions in Stamps and history.", isPresented: $confirmDeleteLayer, titleVisibility: .visible) {
            Button("Delete layer", role: .destructive) { editor.deleteLayer() }
            Button("Keep it", role: .cancel) {}
        }
        .sheet(isPresented: $pictureShown) {
            PictureSheet(editor: editor)
        }
        .fullScreenCover(item: $preview) { item in
            PreviewPlayer(url: item.url)
        }
        .confirmationDialog(editor.currentPanel.frames.count > 1 ? "Delete this frame? It goes to the trash for 30 days." : "Empty this frame? Its drawing and picture go to the trash for 30 days.", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button(editor.currentPanel.frames.count > 1 ? "Delete frame" : "Empty frame", role: .destructive) { editor.deleteFrame() }
            Button("Keep it", role: .cancel) {}
        }
    }

    @ViewBuilder private var drawingColumn: some View {
        if editor.drawingExpanded {
            // The page has the whole screen, with every tool down one side: the side the controls are on.
            HStack(spacing: 0) {
                if settings.leftHanded {
                    StudioColumn(editor: editor)
                    Divider()
                }
                CanvasArea(editor: editor)
                    .padding(14)
                if !settings.leftHanded {
                    Divider()
                    StudioColumn(editor: editor)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            VStack(spacing: 10) {
                DrawingToolbar(editor: editor, canExpand: true)
                CanvasArea(editor: editor)
                strip
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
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
                                Text(verbatim: (editor.currentPanel.frames.count == 1 ? "\(index + 1)" : "\(index + 1) · \(String(format: "%.2f", Double(frame.hold) / Double(editor.project.framesPerSecond))) s") + (index < editor.currentPanel.loopStart && editor.currentPanel.frames.count > 1 ? " · once" : ""))
                                    .font(.brand(14))
                                    .foregroundStyle(Theme.ink)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 4)
                            }
                            .background(Color.white)
                            .overlay(Rectangle().strokeBorder(index == editor.selectedFrame ? Theme.ink : Theme.line, lineWidth: 2))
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
            if frames.count == 1 {
                // A still has no steps to hold: its length is the panel's, in half seconds, until it has a voice.
                HStack(spacing: 6) {
                    Button("Show shorter") { editor.changeStillLength(by: -0.5) }
                        .buttonStyle(FlatButtonStyle(fontSize: 15, fill: true))
                        .disabled(editor.currentPanel.voiceDuration != nil || editor.currentPanel.stillDuration <= Panel.minimumDuration)
                    Button("Show longer") { editor.changeStillLength(by: 0.5) }
                        .buttonStyle(FlatButtonStyle(fontSize: 15, fill: true))
                        .disabled(editor.currentPanel.voiceDuration != nil || editor.currentPanel.stillDuration >= EditorModel.longestStill)
                }
            } else {
                HStack(spacing: 6) {
                    Button("Show shorter") { editor.changeHold(by: -1) }
                        .buttonStyle(FlatButtonStyle(fontSize: 15, fill: true))
                        .disabled(frame.hold <= 1)
                    Button("Show longer") { editor.changeHold(by: 1) }
                        .buttonStyle(FlatButtonStyle(fontSize: 15, fill: true))
                        .disabled(frame.hold >= EditorModel.maxHold)
                }
            }
            if frames.count > 1 {
                HStack(spacing: 6) {
                    Button { editor.moveFrame(by: -1) } label: { Text("Move earlier").fixedSize() }
                        .buttonStyle(FlatButtonStyle(fontSize: 15, fill: true))
                        .disabled(editor.selectedFrame == 0)
                        .accessibilityLabel("Move this frame earlier")
                    Button { editor.moveFrame(by: 1) } label: { Text("Move later").fixedSize() }
                        .buttonStyle(FlatButtonStyle(fontSize: 15, fill: true))
                        .disabled(editor.selectedFrame >= frames.count - 1)
                        .accessibilityLabel("Move this frame later")
                }
            }
            Text(timing(frame: frame, count: frames.count))
                .font(.brand(15))
                .foregroundStyle(Theme.mute)
                .fixedSize(horizontal: false, vertical: true)
            if editor.canReplay {
                Button { editor.makeReplay() } label: { Text("Make it draw itself") }
                    .buttonStyle(FlatButtonStyle(height: 44, fontSize: 15, fill: true))
                    .accessibilityLabel("Make it draw itself: add frames before this one that draw its lines a few at a time")
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("Frames before, shown faintly")
                    .font(.brand(15))
                    .foregroundStyle(Theme.mute)
                HStack(spacing: 6) {
                    ForEach(0...3, id: \.self) { count in
                        Button { editor.setOnionBefore(count) } label: { Text(verbatim: count == 0 ? "None" : "\(count)").fixedSize() }
                            .buttonStyle(FlatButtonStyle(kind: editor.onionBefore == count ? .dark : .plain, height: 44, fontSize: 15, fill: true))
                            .accessibilityLabel(count == 0 ? "No frames before" : (count == 1 ? "1 frame before" : "\(count) frames before"))
                    }
                }
                Button { editor.setOnionAfter(!editor.onionAfter) } label: { Text(editor.onionAfter ? "Hide the frame after" : "Show the frame after too").fixedSize() }
                    .buttonStyle(FlatButtonStyle(height: 44, fontSize: 15, fill: true))
            }

            layerControls

            if frames.count > 1 {
                let loop = min(editor.currentPanel.loopStart, frames.count - 1)
                SectionLabel("Loop")
                HStack(spacing: 6) {
                    Button { editor.setLoopStart(editor.selectedFrame) } label: { Text("Loop from this frame") }
                        .buttonStyle(FlatButtonStyle(kind: loop == editor.selectedFrame && loop > 0 ? .dark : .plain, fontSize: 15, fill: true))
                        .disabled(editor.selectedFrame == 0)
                    Button { editor.setLoopStart(0) } label: { Text("All loop") }
                        .buttonStyle(FlatButtonStyle(kind: loop == 0 ? .dark : .plain, fontSize: 15, fill: true))
                        .accessibilityLabel("All frames loop")
                }
                Text(loop == 0 ? "All \(frames.count) frames repeat while the panel lasts." : "\(loop == 1 ? "Frame 1 plays" : "Frames 1 to \(loop) play") once, then \(loop == frames.count - 1 ? "frame \(loop + 1) stays" : "frames \(loop + 1) to \(frames.count) repeat").")
                    .font(.brand(14))
                    .foregroundStyle(Theme.mute)
                    .fixedSize(horizontal: false, vertical: true)
            }

            SectionLabel("Picture")
            if editor.referenceImage != nil {
                HStack(spacing: 6) {
                    Button { editor.referenceShown.toggle() } label: { Text(editor.referenceShown ? "Hide reference" : "Show reference").fixedSize() }
                        .buttonStyle(FlatButtonStyle(fontSize: 15, fill: true))
                    Button { editor.removeReference() } label: { Text("Remove it").fixedSize() }
                        .buttonStyle(FlatButtonStyle(fontSize: 15, fill: true))
                        .accessibilityLabel("Remove the reference picture")
                }
            }
            if frame.photo != nil {
                HStack(spacing: 6) {
                    Button { editor.setPhotoUse(.picture) } label: { Text("The frame").fixedSize() }
                        .buttonStyle(FlatButtonStyle(kind: frame.photo == .picture ? .dark : .plain, fontSize: 14, fill: true))
                    Button { editor.setPhotoUse(.guide) } label: { Text("A guide").fixedSize() }
                        .buttonStyle(FlatButtonStyle(kind: frame.photo == .guide ? .dark : .plain, fontSize: 14, fill: true))
                    Button { editor.removePicture() } label: { Text("Remove").fixedSize() }
                        .buttonStyle(FlatButtonStyle(fontSize: 14, fill: true))
                }
            }
            Button(frame.photo == nil ? "Add a photo or picture" : "Add another as the next frame") { pictureShown = true }
                .buttonStyle(FlatButtonStyle(fill: true))

            MoreScreens(editor: editor, origin: .draw)

            VoiceControls(editor: editor, recordHeight: 52)
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color.white)
    }

    /// Kept under the other controls, in view.
    private var footer: some View {
        HStack(spacing: 8) {
            Button(editor.currentPanel.frames.count > 1 ? "Delete frame" : "Empty frame") { confirmDelete = true }
                .buttonStyle(FlatButtonStyle(height: 48, fontSize: 15, fill: true))
            Button(makingPreview ? "Preparing" : "Play panel") { play() }
                .buttonStyle(FlatButtonStyle(kind: .dark, height: 48, fill: true))
                .disabled(makingPreview)
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .padding(.bottom, 16)
    }

    /// What a layer's row says: its place, whether it holds lines or paint, and whether it is open or hidden.
    private func layerName(_ index: Int, _ layer: FrameLayer) -> String {
        let name = "Layer \(index + 1), \(layer.isPaint ? "paint" : "lines")"
        if index == editor.activeLayer { return name + ", open" }
        return layer.hidden ? name + ", hidden" : name
    }

    /// "Add a layer" and "Copy as a layer". `first` is true while the frame has only the one layer.
    @ViewBuilder private func newLayerButtons(first: Bool) -> some View {
        Button { editor.addLayer() } label: { Text(first ? "Add a layer" : "Add layer").fixedSize() }
            .buttonStyle(FlatButtonStyle(height: 44, fontSize: 15, fill: true))
            .disabled(!editor.canAddLayer)
            .accessibilityLabel("Add a layer for lines")
        Button { editor.duplicateLayer() } label: { Text(first ? "Copy as a layer" : "Copy layer").fixedSize() }
            .buttonStyle(FlatButtonStyle(height: 44, fontSize: 15, fill: true))
            .disabled(!editor.canAddLayer)
            .accessibilityLabel("Copy this layer as a new layer")
    }

    /// The frame's layers, top first as they lie on the page, and what can be done with the open one.
    @ViewBuilder private var layerControls: some View {
        let layers = editor.layers
        SectionLabel(layers.count == 1 ? "Layers" : "Layers, top first")
        if layers.count > 1 {
            ForEach(Array(layers.enumerated()).reversed(), id: \.element.id) { index, layer in
                HStack(spacing: 6) {
                    Button { editor.selectLayer(index) } label: {
                        Text(verbatim: layerName(index, layer))
                            .fixedSize()
                    }
                    .buttonStyle(FlatButtonStyle(kind: index == editor.activeLayer ? .dark : .plain, height: 44, fontSize: 15, fill: true))
                    if index != editor.activeLayer {
                        Button(layer.hidden ? "Show" : "Hide") { editor.setLayerHidden(index, !layer.hidden) }
                            .buttonStyle(FlatButtonStyle(height: 44, fontSize: 15))
                            .accessibilityLabel(layer.hidden ? "Show layer \(index + 1)" : "Hide layer \(index + 1)")
                    }
                }
            }
            HStack(spacing: 6) {
                Button("Up") { editor.moveLayer(by: 1) }
                    .buttonStyle(FlatButtonStyle(height: 44, fontSize: 15, fill: true))
                    .disabled(editor.activeLayer >= layers.count - 1)
                    .accessibilityLabel("Move this layer up")
                Button("Down") { editor.moveLayer(by: -1) }
                    .buttonStyle(FlatButtonStyle(height: 44, fontSize: 15, fill: true))
                    .disabled(editor.activeLayer == 0)
                    .accessibilityLabel("Move this layer down")
                Button { editor.mergeLayerDown() } label: { Text("Merge down").fixedSize() }
                    .buttonStyle(FlatButtonStyle(height: 44, fontSize: 15, fill: true))
                    .disabled(editor.activeLayer == 0)
                    .accessibilityLabel("Merge this layer into the one under it")
            }
        }
        // Side by side where both labels fit whole, one under the other where they do not (large text sizes).
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 6) { newLayerButtons(first: layers.count == 1) }
            VStack(spacing: 6) { newLayerButtons(first: layers.count == 1) }
        }
        Button { editor.addLayer(paint: true) } label: { Text("Add a paint layer") }
            .buttonStyle(FlatButtonStyle(height: 44, fontSize: 15, fill: true))
            .disabled(!editor.canAddLayer)
        if layers.count > 1 {
            Button { confirmDeleteLayer = true } label: { Text("Delete layer").fixedSize() }
                .buttonStyle(FlatButtonStyle(height: 44, fontSize: 15, fill: true))
        }
        Text(layers.count == 1 ? "A layer is a sheet of its own on this frame, such as rough lines under clean ones, or color under ink. \"Copy as a layer\" puts the same drawing on a new sheet to change, and hides the first so it stays as it was. Up to \(FrameLayers.most)." : "The pen, the eraser and Select only touch the layer you are drawing on. A hidden layer stays out of the video. A copied layer hides the one it came from. Undo starts again when you change layers.")
            .font(.brand(14))
            .foregroundStyle(Theme.mute)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func timing(frame: PanelFrame, count: Int) -> String {
        let rate = editor.project.framesPerSecond
        let seconds = String(format: "%.2f", Double(frame.hold) / Double(rate))
        if count == 1 {
            if editor.currentPanel.voiceDuration != nil {
                return "This panel has one frame, so it is a still: it shows for as long as its voice."
            }
            return "This panel has one frame, so it is a still. It shows for \(String(format: "%.1f", editor.currentPanel.stillDuration)) s until it has a voice, then for as long as the voice."
        }
        return "This frame shows for \(seconds) s (\(frame.hold) of the project's \(rate) steps a second). The \(count) frames play in order for as long as the panel lasts (\(TimeText.short(editor.project.duration(of: editor.currentPanel)))). Loop says which of them repeat."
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

/// Draws the picture that shows under every panel of one scene, so the place is drawn once.
struct BackgroundView: View {
    var editor: EditorModel
    @State private var confirmClear = false

    private var sceneTitle: String {
        editor.project.scenes.first { $0.id == editor.editingBackground }?.title ?? ""
    }

    var body: some View {
        WorkLayout {
            VStack(spacing: 10) {
                DrawingToolbar(editor: editor)
                CanvasArea(editor: editor)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } side: {
            VStack(alignment: .leading, spacing: 12) {
                SectionLabel("Scene background")
                Text(verbatim: "Background of \"\(sceneTitle)\"")
                    .font(.brand(18, .bold))
                    .foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                Text("What you draw here shows under every panel of this scene, in the app and in the video. Draw the place once; each panel then only needs what changes. The scene's first panel shows faintly, so the background can be drawn to fit it.")
                    .font(.brand(15))
                    .foregroundStyle(Theme.mute)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Clear the background") { confirmClear = true }
                    .buttonStyle(FlatButtonStyle(fontSize: 15, fill: true))
                Spacer(minLength: 0)
                // Leaving this screen is what saves the background and puts the panel's frame back on the canvas.
                Button("Done") { editor.tab = .storyboard }
                    .buttonStyle(FlatButtonStyle(kind: .dark, height: 64, fontSize: 18, fill: true))
            }
            .padding(16)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Color.white)
        }
        .confirmationDialog("Clear the background of this scene? Its drawing is removed from every panel of the scene.", isPresented: $confirmClear, titleVisibility: .visible) {
            Button("Clear the background", role: .destructive) { editor.clearBackground() }
            Button("Keep it", role: .cancel) {}
        }
    }
}
