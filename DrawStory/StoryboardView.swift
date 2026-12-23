import DrawStoryCore
import SwiftUI

/// Scenes on the left, the chosen scene's panels as cards: picture, one line of text, length, voice.
struct StoryboardView: View {
    var editor: EditorModel
    @State private var chosenScene: UUID?
    @State private var preview: PreviewItem?
    @State private var makingPreview = false
    @State private var confirmDeleteScene = false
    @State private var panelToDelete: UUID?

    private let columns = [GridItem(.adaptive(minimum: 210, maximum: 300), spacing: 14, alignment: .top)]

    /// The chosen scene, or the scene of the panel open in Quick mode when none was chosen or it is gone.
    private var scene: StoryScene {
        let scenes = editor.project.scenes
        if let chosenScene, let match = scenes.first(where: { $0.id == chosenScene }) { return match }
        if let current = editor.currentPanel.sceneID, let match = scenes.first(where: { $0.id == current }) { return match }
        return scenes[0]
    }

    var body: some View {
        HStack(spacing: 0) {
            sidebar.frame(width: 220)
            Divider()
            main
        }
        .fullScreenCover(item: $preview) { item in
            PreviewPlayer(url: item.url)
        }
        .confirmationDialog("Delete \"\(scene.title)\" with its panels, drawings and voices?", isPresented: $confirmDeleteScene, titleVisibility: .visible) {
            Button("Delete scene", role: .destructive) {
                let id = scene.id
                chosenScene = nil
                editor.deleteScene(id)
            }
            Button("Keep it", role: .cancel) {}
        }
        .confirmationDialog("Delete this panel, its drawings and its voice?", isPresented: Binding(get: { panelToDelete != nil }, set: { if !$0 { panelToDelete = nil } }), titleVisibility: .visible) {
            Button("Delete panel", role: .destructive) {
                if let id = panelToDelete, let index = editor.project.panels.firstIndex(where: { $0.id == id }) {
                    editor.deletePanel(at: index)
                }
                panelToDelete = nil
            }
            Button("Keep it", role: .cancel) { panelToDelete = nil }
        }
    }

    // MARK: Scenes

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel("Scenes")
            ScrollView {
                VStack(spacing: 8) {
                    ForEach(Array(editor.project.scenes.enumerated()), id: \.element.id) { number, item in
                        Button { chosenScene = item.id } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                Text("\(number + 1)  \(item.title)")
                                    .font(.brand(14, .semibold))
                                    .foregroundStyle(Theme.ink)
                                    .lineLimit(1)
                                Text(sceneDetail(item.id))
                                    .font(.brand(12))
                                    .foregroundStyle(Theme.mute)
                            }
                            .padding(10)
                            .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                            .background(item.id == scene.id ? Theme.ground : Color.white)
                            .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(item.id == scene.id ? Theme.ink : Theme.line, lineWidth: 1))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Scene \(number + 1), \(item.title)")
                    }
                }
            }
            Button("Add scene") { chosenScene = editor.addScene() }
                .buttonStyle(FlatButtonStyle(fill: true))
            SectionLabel("Also").padding(.top, 6)
            Button("Script") { editor.tab = .script }
                .buttonStyle(FlatButtonStyle(fill: true))
            Button("Title and end cards") { editor.tab = .cards }
                .buttonStyle(FlatButtonStyle(fill: true))
            Button("Staging for panel \(editor.project.label(forPanelAt: editor.selected))") { editor.tab = .staging }
                .buttonStyle(FlatButtonStyle(fontSize: 13, fill: true))
        }
        .padding(14)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Color.white)
    }

    private func sceneDetail(_ id: UUID) -> String {
        let count = editor.project.panelIndices(in: id).count
        return "\(count) \(count == 1 ? "panel" : "panels"), \(TimeText.short(editor.project.duration(ofScene: id)))"
    }

    // MARK: Panels

    private var main: some View {
        let indices = editor.project.panelIndices(in: scene.id)
        let recordingScene = editor.recorder.isRecording && editor.sceneRecording == scene.id
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                TextField("Scene title", text: Binding(get: { scene.title }, set: { editor.renameScene(scene.id, to: $0) }))
                    .font(.brand(20, .bold))
                    .foregroundStyle(Theme.ink)
                    .textFieldStyle(.plain)
                    .frame(maxWidth: 280)
                    .accessibilityLabel("Scene title")
                Spacer(minLength: 8)
                Button(makingPreview ? "Preparing" : "Play") { playScene() }
                    .buttonStyle(FlatButtonStyle(height: 40))
                    .disabled(makingPreview || indices.isEmpty)
                Button(recordingScene ? "Stop  \(TimeText.short(editor.recorder.elapsed))" : "Record whole scene") {
                    Task { await editor.toggleSceneRecording(scene.id) }
                }
                .buttonStyle(FlatButtonStyle(kind: recordingScene ? .dark : .accent, height: 40))
                .disabled(indices.isEmpty || (editor.recorder.isRecording && !recordingScene))
                Button("Add panel") { editor.addPanel(inScene: scene.id) }
                    .buttonStyle(FlatButtonStyle(kind: .dark, height: 40))
            }
            if recordingScene {
                Text("Say each panel's line and pause for a moment between panels. Stop splits the take at the pauses.")
                    .font(.brand(13))
                    .foregroundStyle(Theme.ink)
            }
            if editor.microphoneDenied {
                MicrophoneHelp()
            }
            ScrollView {
                LazyVGrid(columns: columns, alignment: .leading, spacing: 14) {
                    ForEach(indices, id: \.self) { index in
                        card(index: index, first: index == indices.first, last: index == indices.last)
                    }
                }
                if indices.isEmpty {
                    Text("This scene has no panels. Add panel makes the first one.")
                        .font(.brand(14))
                        .foregroundStyle(Theme.mute)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                HStack(spacing: 12) {
                    Text("Tap a picture to draw it in Quick. More moves or deletes a panel.")
                        .font(.brand(12))
                        .foregroundStyle(Theme.mute)
                    Spacer()
                    if editor.project.scenes.count > 1 {
                        Button("Delete scene") { confirmDeleteScene = true }
                            .buttonStyle(FlatButtonStyle(height: 36, fontSize: 13))
                    }
                }
                .padding(.top, 8)
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func card(index: Int, first: Bool, last: Bool) -> some View {
        let panel = editor.project.panels[index]
        let recordingThis = editor.recorder.isRecording && editor.sceneRecording == nil && editor.selected == index
        let playingThis = editor.playback.isPlaying && editor.selected == index
        return VStack(alignment: .leading, spacing: 0) {
            Button {
                editor.select(index)
                editor.tab = .quick
            } label: {
                ZStack {
                    Color.white
                    if let first = panel.frames.first, let thumbnail = editor.thumbnails[first.id] {
                        Image(uiImage: thumbnail).resizable().scaledToFit()
                    }
                }
                .aspectRatio(editor.canvasSize.width / editor.canvasSize.height, contentMode: .fit)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Open panel \(editor.project.label(forPanelAt: index)) in Quick")
            Divider()
            VStack(alignment: .leading, spacing: 8) {
                TextField("What happens here", text: Binding(get: { panel.text }, set: { editor.setText($0, at: index) }), axis: .vertical)
                    .lineLimit(2...3)
                    .font(.brand(14))
                    .foregroundStyle(Theme.ink)
                    .textFieldStyle(.plain)
                    .accessibilityLabel("Text for panel \(editor.project.label(forPanelAt: index))")
                let length = Text("\(editor.project.label(forPanelAt: index)) · \(TimeText.short(editor.project.duration(of: panel)))" + (panel.frames.count > 1 ? " · \(panel.frames.count) frames" : ""))
                    .font(.brand(12))
                    .foregroundStyle(Theme.mute)
                    .lineLimit(1)
                    .fixedSize()
                let buttons = HStack(spacing: 6) {
                    if recordingThis {
                        Button("Stop  \(TimeText.short(editor.recorder.elapsed))") { Task { await editor.toggleRecording(at: index) } }
                            .buttonStyle(FlatButtonStyle(kind: .dark, height: 36, fontSize: 13))
                    } else if panel.voiceDuration != nil {
                        Button(playingThis ? "Stop" : "Play voice") { editor.playVoice(at: index) }
                            .buttonStyle(FlatButtonStyle(height: 36, fontSize: 13))
                            .disabled(editor.recorder.isRecording)
                    } else {
                        Button("Record") { Task { await editor.toggleRecording(at: index) } }
                            .buttonStyle(FlatButtonStyle(kind: .accent, height: 36, fontSize: 13))
                            .disabled(editor.recorder.isRecording)
                    }
                    Menu {
                        Button("Move earlier") { editor.movePanel(at: index, by: -1) }.disabled(first)
                        Button("Move later") { editor.movePanel(at: index, by: 1) }.disabled(last)
                        if panel.voiceDuration != nil {
                            Button("Record the voice again") { Task { await editor.toggleRecording(at: index) } }
                            Button("Delete the voice", role: .destructive) { editor.deleteVoice(at: index) }
                        }
                        Button("Delete panel", role: .destructive) { panelToDelete = panel.id }
                    } label: {
                        Text("More")
                            .font(.brand(13, .semibold))
                            .foregroundStyle(Theme.ink)
                            .padding(.horizontal, 10)
                            .frame(minHeight: 36)
                            .background(Color.white)
                            .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Theme.lineStrong, lineWidth: 1))
                    }
                    .disabled(editor.recorder.isRecording)
                    .accessibilityLabel("More for panel \(editor.project.label(forPanelAt: index))")
                }
                // One row when the card is wide enough, two when it is not: four cards across left no room and the labels were cut to "Rec...".
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 6) {
                        length
                        Spacer(minLength: 4)
                        buttons
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        length
                        buttons
                    }
                }
            }
            .padding(10)
        }
        .background(Color.white)
        .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(index == editor.selected ? Theme.ink : Theme.line, lineWidth: index == editor.selected ? 2 : 1))
        .clipShape(RoundedRectangle(cornerRadius: 4))
    }

    private func playScene() {
        makingPreview = true
        let id = scene.id
        Task {
            do {
                preview = PreviewItem(url: try await editor.previewVideo(scene: id))
            } catch {
                editor.message = error.localizedDescription
            }
            makingPreview = false
        }
    }
}
