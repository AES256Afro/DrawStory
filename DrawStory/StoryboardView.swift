import DrawStoryCore
import SwiftUI

/// A panel's picture on its card. A close-up panel shows its close part, as the video does, so the card of a
/// duplicated panel does not look like the wide one it was copied from.
private struct ShotPicture: View {
    var editor: EditorModel
    let panel: Panel
    @State private var close: UIImage?

    /// Changes when the close picture has to be made again: another part, or a new drawing under it.
    private struct Key: Hashable {
        var isCloseUp: Bool
        var x: Double
        var y: Double
        var width: Double
        var drawing: ObjectIdentifier?
    }

    var body: some View {
        let thumbnail = panel.frames.first.flatMap { editor.thumbnails[$0.id] }
        let part = panel.closeRect
        ZStack {
            Color.white
            if panel.motion == .closeUp, let close {
                Image(uiImage: close).resizable().scaledToFit()
            } else if let thumbnail {
                Image(uiImage: thumbnail).resizable().scaledToFit()
            }
        }
        .task(id: Key(isCloseUp: panel.motion == .closeUp, x: part.minX, y: part.minY, width: part.width, drawing: thumbnail.map(ObjectIdentifier.init))) {
            close = panel.motion == .closeUp ? editor.closePicture(of: panel) : nil
        }
    }
}

/// Scenes on the left, the chosen scene's panels as cards: picture, one line of text, length, voice.
struct StoryboardView: View {
    var editor: EditorModel
    @State private var chosenScene: UUID?
    @State private var preview: PreviewItem?
    @State private var makingPreview = false
    @State private var confirmDeleteScene = false
    @State private var panelToDelete: UUID?
    /// The panel card or scene row a dragged panel is over.
    @State private var dropTarget: UUID?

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
        .confirmationDialog("Delete \"\(scene.title)\"? Its panels go to the trash for 30 days.", isPresented: $confirmDeleteScene, titleVisibility: .visible) {
            Button("Delete scene", role: .destructive) {
                let id = scene.id
                chosenScene = nil
                editor.deleteScene(id)
            }
            Button("Keep it", role: .cancel) {}
        }
        .confirmationDialog("Delete this panel? It goes to the trash for 30 days, with its drawings and voice.", isPresented: Binding(get: { panelToDelete != nil }, set: { if !$0 { panelToDelete = nil } }), titleVisibility: .visible) {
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
                                    .font(.brand(16, .semibold))
                                    .foregroundStyle(Theme.ink)
                                    .lineLimit(1)
                                Text(sceneDetail(item.id))
                                    .font(.brand(14))
                                    .foregroundStyle(Theme.mute)
                            }
                            .padding(10)
                            .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                            .background(item.id == scene.id ? Theme.ground : Color.white)
                            .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(dropTarget == item.id ? Theme.accent : (item.id == scene.id ? Theme.ink : Theme.line), lineWidth: dropTarget == item.id ? 3 : 1))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Scene \(number + 1), \(item.title)")
                        .dropDestination(for: String.self) { items, _ in
                            guard let dragged = items.first.flatMap(UUID.init(uuidString:)) else { return false }
                            editor.movePanel(dragged, toScene: item.id)
                            return true
                        } isTargeted: { over in
                            if over {
                                dropTarget = item.id
                            } else if dropTarget == item.id {
                                dropTarget = nil
                            }
                        }
                    }
                }
            }
            // The layouts a project can start with are here too, so one story can hold shots, frames and pages of words.
            Menu {
                Button("Empty scene") { chosenScene = editor.addScene() }
                Section("Or with panels laid out") {
                    ForEach(ProjectTemplate.sceneLayouts, id: \.self) { layout in
                        Button { chosenScene = editor.addScene(layout: layout) } label: {
                            Text(layout.name)
                            Text(layout.detail)
                        }
                    }
                }
            } label: {
                Text("Add scene")
            }
            .buttonStyle(FlatButtonStyle(fill: true))
            .accessibilityLabel("Add scene: empty, or with panels laid out")
            SectionLabel("More screens").padding(.top, 6)
            Button("Script") { editor.tab = .script }
                .buttonStyle(FlatButtonStyle(fill: true))
            Button("Title and end cards") { editor.tab = .cards }
                .buttonStyle(FlatButtonStyle(fill: true))
            Button("Staging for panel \(editor.project.label(forPanelAt: editor.selected))") { editor.openStaging() }
                .buttonStyle(FlatButtonStyle(fontSize: 15, fill: true))
            if !editor.trash.isEmpty {
                Button("Trash (\(editor.trash.count))") { editor.openLibrary(from: .storyboard) }
                    .buttonStyle(FlatButtonStyle(fontSize: 15, fill: true))
                    .accessibilityLabel(editor.trash.count == 1 ? "Trash, 1 deleted panel or frame" : "Trash, \(editor.trash.count) deleted panels and frames")
            }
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
        let countingScene = editor.countdown != nil && editor.countingScene == scene.id
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                TextField("Scene title", text: Binding(get: { scene.title }, set: { editor.renameScene(scene.id, to: $0) }))
                    .font(.brand(20, .bold))
                    .foregroundStyle(Theme.ink)
                    .textFieldStyle(.plain)
                    .frame(maxWidth: 280)
                    .accessibilityLabel("Scene title")
                Spacer(minLength: 8)
                Button(makingPreview ? "Preparing" : "Play scene") { playScene() }
                    .buttonStyle(FlatButtonStyle(height: 44))
                    .disabled(makingPreview || indices.isEmpty)
                Button(recordingScene ? "Stop  \(TimeText.short(editor.recorder.elapsed))" : (countingScene ? "Starting in \(editor.countdown ?? 1)" : "Record whole scene")) {
                    Task { await editor.toggleSceneRecording(scene.id) }
                }
                .buttonStyle(FlatButtonStyle(kind: recordingScene || countingScene ? .dark : .accent, height: 44))
                .disabled(indices.isEmpty || (editor.recorder.isRecording && !recordingScene) || (editor.countdown != nil && !countingScene))
                Button("Add panel") { editor.addPanel(inScene: scene.id) }
                    .buttonStyle(FlatButtonStyle(kind: .dark, height: 44))
            }
            if recordingScene {
                LevelMeter(level: editor.recorder.level)
                    .frame(maxWidth: 360)
                Text("Say each panel's line and pause for a moment between panels. Stop splits the take at the pauses.")
                    .font(.brand(15))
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
                        .font(.brand(16))
                        .foregroundStyle(Theme.mute)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                HStack(spacing: 12) {
                    Text("Tap a picture to draw it in Quick. Hold a picture, then drag it onto another panel or onto a scene in the list to move the panel.")
                        .font(.brand(14))
                        .foregroundStyle(Theme.mute)
                    Spacer()
                    Button { editor.editBackground(of: scene.id) } label: { Text(scene.hasBackground ? "Change the scene's background" : "Draw a background for the scene").fixedSize() }
                        .buttonStyle(FlatButtonStyle(height: 44, fontSize: 15))
                        .disabled(editor.recorder.isRecording)
                    if editor.project.scenes.count > 1 {
                        Button("Delete scene") { confirmDeleteScene = true }
                            .buttonStyle(FlatButtonStyle(height: 44, fontSize: 15))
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
        let countingThis = editor.countdown != nil && editor.countingScene == nil && editor.selected == index
        let playingThis = editor.playback.isPlaying && editor.selected == index
        return VStack(alignment: .leading, spacing: 0) {
            Button {
                editor.select(index)
                editor.tab = .quick
            } label: {
                ShotPicture(editor: editor, panel: panel)
                    .aspectRatio(editor.canvasSize.width / editor.canvasSize.height, contentMode: .fit)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Open panel \(editor.project.label(forPanelAt: index)) in Quick")
            .draggable(panel.id.uuidString) {
                ZStack {
                    Color.white
                    if let first = panel.frames.first, let thumbnail = editor.thumbnails[first.id] {
                        Image(uiImage: thumbnail).resizable().scaledToFit()
                    }
                }
                .frame(width: 160, height: 160 * editor.canvasSize.height / editor.canvasSize.width)
                .overlay(Rectangle().strokeBorder(Theme.ink, lineWidth: 2))
            }
            Divider()
            VStack(alignment: .leading, spacing: 8) {
                TextField(panel.hint.isEmpty ? "What happens here" : panel.hint, text: Binding(get: { panel.text }, set: { editor.setText($0, at: index) }), axis: .vertical)
                    .lineLimit(2...3)
                    .font(.brand(16))
                    .foregroundStyle(Theme.ink)
                    .textFieldStyle(.plain)
                    .accessibilityLabel("Text for panel \(editor.project.label(forPanelAt: index))")
                let length = Text("\(editor.project.label(forPanelAt: index)) · \(TimeText.short(editor.project.duration(of: panel)))" + (panel.frames.count > 1 ? " · \(panel.frames.count) frames" : "") + (panel.voiceDuration != nil ? " · voice" : ""))
                    .font(.brand(14))
                    .foregroundStyle(Theme.mute)
                    .lineLimit(1)
                    .fixedSize()
                let buttons = HStack(spacing: 6) {
                    if recordingThis || countingThis {
                        Button(recordingThis ? "Stop  \(TimeText.short(editor.recorder.elapsed))" : "Starting in \(editor.countdown ?? 1)") { Task { await editor.toggleRecording(at: index) } }
                            .buttonStyle(FlatButtonStyle(kind: .dark, height: 44, fontSize: 15))
                    } else if panel.voiceDuration != nil {
                        Button(playingThis ? "Stop" : "Play voice") { editor.playVoice(at: index) }
                            .buttonStyle(FlatButtonStyle(height: 44, fontSize: 15))
                            .disabled(editor.recorder.isRecording)
                    } else {
                        Button("Record") { Task { await editor.toggleRecording(at: index) } }
                            .buttonStyle(FlatButtonStyle(kind: .accent, height: 44, fontSize: 15))
                            .disabled(editor.recorder.isRecording || editor.countdown != nil)
                    }
                    Menu {
                        Button("Move earlier") { editor.movePanel(at: index, by: -1) }.disabled(first)
                        Button("Move later") { editor.movePanel(at: index, by: 1) }.disabled(last)
                        Button("Duplicate panel") { editor.duplicatePanel(at: index) }
                        Button(panel.blackPage ? "Make the page white" : "Make the page black") {
                            editor.setBlackPage(!panel.blackPage, at: index)
                        }
                        if editor.project.scenes.first(where: { $0.id == panel.sceneID })?.hasBackground == true {
                            Button(panel.withoutBackground ? "Show the scene's background here" : "Leave out the scene's background here") {
                                editor.setWithoutBackground(!panel.withoutBackground, at: index)
                            }
                        }
                        if panel.voiceDuration != nil {
                            Button("Record the voice again") { Task { await editor.toggleRecording(at: index) } }
                            Button("Delete the voice", role: .destructive) { editor.deleteVoice(at: index) }
                        } else if !panel.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            // Only without a take: replacing a recorded voice is asked about first, in Script.
                            Button("Have the iPad speak the text") { Task { await editor.speakText(at: index) } }
                        }
                        if panel.voiceDuration == nil, panel.frames.count == 1 {
                            Button("Show half a second longer") { editor.changeStillLength(by: 0.5, at: index) }
                            Button("Show half a second shorter") { editor.changeStillLength(by: -0.5, at: index) }
                        }
                        Button("Delete panel", role: .destructive) { panelToDelete = panel.id }
                    } label: {
                        Text("More")
                            .font(.brand(15, .semibold))
                            .foregroundStyle(Theme.ink)
                            .padding(.horizontal, 10)
                            .frame(minHeight: 44)
                            .background(Color.white)
                            .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Theme.lineStrong, lineWidth: 1))
                    }
                    .disabled(editor.recorder.isRecording)
                    .accessibilityLabel("More for panel \(editor.project.label(forPanelAt: index))")
                }
                // Always two rows. One row when it fitted gave cards of two heights side by side, since
                // "Play voice" needs more room than "Record".
                VStack(alignment: .leading, spacing: 6) {
                    length
                    buttons
                }
                if recordingThis {
                    LevelMeter(level: editor.recorder.level)
                }
            }
            .padding(10)
        }
        .background(Color.white)
        .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(dropTarget == panel.id ? Theme.accent : (index == editor.selected ? Theme.ink : Theme.line), lineWidth: dropTarget == panel.id ? 4 : (index == editor.selected ? 2 : 1)))
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .dropDestination(for: String.self) { items, _ in
            guard let dragged = items.first.flatMap(UUID.init(uuidString:)) else { return false }
            editor.movePanel(dragged, toPlaceOf: panel.id)
            return true
        } isTargeted: { over in
            if over {
                dropTarget = panel.id
            } else if dropTarget == panel.id {
                dropTarget = nil
            }
        }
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
