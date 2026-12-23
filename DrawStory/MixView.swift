import DrawStoryCore
import SwiftUI
import UniformTypeIdentifiers

/// Sound and movement over the panels: voices, sound effects, music, and a slow pan or zoom on a picture.
struct MixView: View {
    var editor: EditorModel
    @Environment(LibraryModel.self) private var library
    @State private var preview: PreviewItem?
    @State private var makingPreview = false
    @State private var importing = false
    @State private var importAsMusic = false
    /// Sounds copied to the library from this screen, so their button can say so.
    @State private var kept: Set<UUID> = []
    @State private var panelPicture: UIImage?

    var body: some View {
        WorkLayout {
            VStack(spacing: 10) {
                picture
                tracks
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } side: {
            sidePanel
        }
        .fullScreenCover(item: $preview) { item in
            PreviewPlayer(url: item.url)
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.audio]) { result in
            guard let url = try? result.get() else { return }
            let asMusic = importAsMusic
            Task { await editor.importSound(from: url, asMusic: asMusic) }
        }
    }

    // MARK: Picture

    private var picture: some View {
        let motion = editor.currentPanel.motion
        return Color.white
            .aspectRatio(editor.canvasSize.width / editor.canvasSize.height, contentMode: .fit)
            .overlay {
                if let image = panelPicture {
                    Image(uiImage: image).resizable().scaledToFit()
                }
            }
            .overlay {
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
            }
            .overlay {
                if let words = editor.bubbleOverlay {
                    Image(uiImage: words).resizable().accessibilityHidden(true)
                }
            }
            .clipped()
            .overlay {
                if motion != .none {
                    GeometryReader { geo in
                        // What the screen shows when the panel starts (solid) and when it ends (dashed).
                        frame(motion.visibleRect(at: 0), in: geo.size, dashed: false, label: "Start")
                        frame(motion.visibleRect(at: 1), in: geo.size, dashed: true, label: "End")
                    }
                }
            }
            .overlay(Rectangle().strokeBorder(Theme.lineStrong, lineWidth: 1))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .accessibilityLabel("Picture of panel \(editor.project.label(forPanelAt: editor.selected))")
            .task(id: editor.currentPanel.frames.first?.id) { panelPicture = editor.panelPicture() }
    }

    private func frame(_ unit: CGRect, in size: CGSize, dashed: Bool, label: String) -> some View {
        let rect = CGRect(x: unit.minX * size.width, y: unit.minY * size.height, width: unit.width * size.width, height: unit.height * size.height).insetBy(dx: 2, dy: 2)
        return ZStack(alignment: .topLeading) {
            Rectangle()
                .strokeBorder(Theme.attention, style: StrokeStyle(lineWidth: 2, dash: dashed ? [8, 6] : []))
            Text(label)
                .font(.brand(12, .bold))
                .foregroundStyle(Theme.attention)
                .padding(4)
                .background(Color.white)
                .padding(4)
        }
        .frame(width: rect.width, height: rect.height)
        .position(x: rect.midX, y: rect.midY)
    }

    // MARK: Tracks

    private struct Block: Identifiable {
        let id = UUID()
        var start: Double
        var length: Double
        var title: String
        var color: Color
        var text: Color = .white
        var outlined = false
        var panel: Int?
    }

    private var tracks: some View {
        let timeline = editor.project.timeline
        let total = max(editor.project.totalDuration, 0.1)
        var panels: [Block] = []
        var voices: [Block] = []
        var sounds: [Block] = []
        for entry in timeline {
            let panel = editor.project.panels[entry.index]
            let chosen = entry.index == editor.selected
            panels.append(Block(start: entry.start, length: entry.duration, title: editor.project.label(forPanelAt: entry.index), color: chosen ? .white : Theme.line, text: Theme.ink, outlined: chosen, panel: entry.index))
            if let voice = panel.voiceDuration {
                voices.append(Block(start: entry.start, length: min(voice, entry.duration), title: "Voice", color: Theme.ink, panel: entry.index))
            }
            for sound in panel.sounds {
                let start = entry.start + sound.offset
                sounds.append(Block(start: start, length: min(sound.duration, max(0.1, total - start)), title: sound.name, color: Theme.mute, panel: entry.index))
            }
        }
        var music: [Block] = []
        if let track = editor.project.music {
            music.append(Block(start: 0, length: total, title: "\(track.name), repeating, quieter under voices", color: Theme.mute))
        }
        let recording = editor.recorder.isRecording && editor.soundRecording
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Button(makingPreview ? "Preparing" : "Play") { play() }
                    .buttonStyle(FlatButtonStyle(kind: .dark, height: 40))
                    .disabled(makingPreview)
                Button(recording ? "Stop  \(TimeText.short(editor.recorder.elapsed))" : "Record a sound") {
                    Task { await editor.toggleSoundRecording() }
                }
                .buttonStyle(FlatButtonStyle(kind: recording ? .dark : .accent, height: 40))
                .disabled((editor.recorder.isRecording && !recording) || editor.countdown != nil)
                Button("Add a sound file") {
                    importAsMusic = false
                    importing = true
                }
                .buttonStyle(FlatButtonStyle(height: 40))
                .accessibilityLabel("Add a sound file to panel \(editor.project.label(forPanelAt: editor.selected))")
                Spacer(minLength: 4)
                Text(TimeText.short(total))
                    .font(.brand(13))
                    .foregroundStyle(Theme.mute)
            }
            if editor.microphoneDenied {
                MicrophoneHelp()
            }
            if recording {
                LevelMeter(level: editor.recorder.level)
                    .frame(maxWidth: 360)
            }
            row("Panels", panels, total: total)
            row("Voice", voices, total: total)
            row("Sounds", sounds, total: total)
            row("Music", music, total: total)
        }
        .padding(12)
        .background(Color.white)
        .overlay(Rectangle().strokeBorder(Theme.line, lineWidth: 1))
    }

    private func row(_ name: String, _ blocks: [Block], total: Double) -> some View {
        HStack(spacing: 8) {
            Text(name.uppercased())
                .font(.brand(11, .bold))
                .foregroundStyle(Theme.mute)
                .frame(width: 56, alignment: .leading)
            GeometryReader { geo in
                ZStack(alignment: .topLeading) {
                    Theme.ground
                    ForEach(blocks) { block in
                        let width = max(4, block.length / total * geo.size.width)
                        Button {
                            if let panel = block.panel { editor.select(panel) }
                        } label: {
                            Text(block.title)
                                .font(.brand(11, .semibold))
                                .foregroundStyle(block.text)
                                .lineLimit(1)
                                .padding(.horizontal, 4)
                                .frame(width: width, height: geo.size.height, alignment: .leading)
                                .background(block.color)
                                .overlay(Rectangle().strokeBorder(block.outlined ? Theme.ink : Color.white, lineWidth: block.outlined ? 2 : 1))
                        }
                        .buttonStyle(.plain)
                        .allowsHitTesting(block.panel != nil)
                        .offset(x: block.start / total * geo.size.width)
                        .accessibilityLabel("\(name): \(block.title)")
                    }
                }
            }
            .frame(height: 32)
        }
    }

    // MARK: Side panel

    private var sidePanel: some View {
        let panel = editor.currentPanel
        // Read here, not inside the ForEach closure, so a change redraws the list.
        let kept = kept
        return VStack(alignment: .leading, spacing: 10) {
                Text("Panel \(editor.project.label(forPanelAt: editor.selected))")
                    .font(.brand(15, .bold))
                    .foregroundStyle(Theme.ink)
                SectionLabel("Voice")
                HStack(spacing: 6) {
                    ForEach(VoiceEffect.allCases, id: \.self) { effect in
                        Button(effect.label) { editor.setEffect(effect) }
                            .buttonStyle(FlatButtonStyle(kind: panel.voiceEffect == effect ? .dark : .plain, fontSize: 13, fill: true))
                    }
                }
                Text(panel.voiceDuration.map { "Recorded, \(TimeText.short($0)). Record or change it in Quick or Storyboard." } ?? "No voice on this panel yet. Record one in Quick or Storyboard.")
                    .font(.brand(12))
                    .foregroundStyle(Theme.mute)
                    .fixedSize(horizontal: false, vertical: true)

                SectionLabel("Sounds on this panel").padding(.top, 4)
                if panel.sounds.isEmpty {
                    Text("None. Record a sound or add a sound file (MP3, WAV, M4A), and it starts with this panel.")
                        .font(.brand(12))
                        .foregroundStyle(Theme.mute)
                        .fixedSize(horizontal: false, vertical: true)
                }
                ForEach(panel.sounds) { sound in
                    soundControls(sound, kept: kept.contains(sound.id))
                }

                SectionLabel("Pan or zoom").padding(.top, 4)
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
                    ForEach(PanelMotion.allCases, id: \.self) { motion in
                        Button(motion.label) { editor.setMotion(motion) }
                            .buttonStyle(FlatButtonStyle(kind: panel.motion == motion ? .dark : .plain, fontSize: 13, fill: true))
                    }
                }
                Text("The picture stays flat. The move runs for the length of the panel.")
                    .font(.brand(12))
                    .foregroundStyle(Theme.mute)
                    .fixedSize(horizontal: false, vertical: true)

                CheckBox(isOn: editor.project.showCaptions, label: "Panel text as captions") {
                    editor.setShowCaptions(!editor.project.showCaptions)
                }

                SectionLabel("Music for the whole video").padding(.top, 4)
                if let music = editor.project.music {
                    Text("\(music.name), \(TimeText.short(music.duration)), volume \(Int((music.volume * 100).rounded()))%")
                        .font(.brand(13, .semibold))
                        .foregroundStyle(Theme.ink)
                    HStack(spacing: 6) {
                        Button("Quieter") { editor.changeMusicVolume(by: -0.1) }
                            .buttonStyle(FlatButtonStyle(height: 40, fontSize: 13, fill: true))
                        Button("Louder") { editor.changeMusicVolume(by: 0.1) }
                            .buttonStyle(FlatButtonStyle(height: 40, fontSize: 13, fill: true))
                        Button("Remove") { editor.removeMusic() }
                            .buttonStyle(FlatButtonStyle(height: 40, fontSize: 13, fill: true))
                    }
                } else {
                    Text("None yet. Music repeats to the end of the video and gets quieter while a voice plays.")
                        .font(.brand(12))
                        .foregroundStyle(Theme.mute)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Button(editor.project.music == nil ? "Add a music file" : "Use another music file") {
                    importAsMusic = true
                    importing = true
                }
                .buttonStyle(FlatButtonStyle(height: 40, fontSize: 13, fill: true))
                Button("Sounds in the library") { editor.openLibrary(from: .mix) }
                    .buttonStyle(FlatButtonStyle(height: 40, fontSize: 13, fill: true))
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white)
    }

    private func soundControls(_ sound: SoundClip, kept: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("\(sound.name), \(TimeText.short(sound.duration))")
                .font(.brand(13, .semibold))
                .foregroundStyle(Theme.ink)
            Text("Starts \(String(format: "%.2f", sound.offset)) s into the panel, volume \(Int((sound.volume * 100).rounded()))%")
                .font(.brand(12))
                .foregroundStyle(Theme.mute)
            // Two to a row: the side column is 300 points wide and four labels do not fit across it.
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
                Button("Earlier") { editor.changeSound(sound.id, offsetBy: -0.25) }
                    .buttonStyle(FlatButtonStyle(height: 36, fontSize: 12, fill: true))
                    .disabled(sound.offset <= 0)
                Button("Later") { editor.changeSound(sound.id, offsetBy: 0.25) }
                    .buttonStyle(FlatButtonStyle(height: 36, fontSize: 12, fill: true))
                Button("Quieter") { editor.changeSound(sound.id, volumeBy: -0.1) }
                    .buttonStyle(FlatButtonStyle(height: 36, fontSize: 12, fill: true))
                Button("Louder") { editor.changeSound(sound.id, volumeBy: 0.1) }
                    .buttonStyle(FlatButtonStyle(height: 36, fontSize: 12, fill: true))
                Button(editor.playback.isPlaying ? "Stop" : "Play") { editor.playSound(file: editor.soundFile(sound.id)) }
                    .buttonStyle(FlatButtonStyle(height: 36, fontSize: 12, fill: true))
                Button("Remove") { editor.removeSound(sound.id) }
                    .buttonStyle(FlatButtonStyle(height: 36, fontSize: 12, fill: true))
            }
            Button(kept ? "In the library" : "Keep in library") {
                library.addSound(name: sound.name, copying: editor.soundFile(sound.id), duration: sound.duration)
                self.kept.insert(sound.id)
            }
            .buttonStyle(FlatButtonStyle(height: 36, fontSize: 12, fill: true))
            .disabled(kept)
        }
        .padding(10)
        .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Theme.line, lineWidth: 1))
    }

    private func play() {
        makingPreview = true
        Task {
            do {
                preview = PreviewItem(url: try await editor.previewVideo())
            } catch {
                editor.message = error.localizedDescription
            }
            makingPreview = false
        }
    }
}
