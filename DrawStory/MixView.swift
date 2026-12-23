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
    /// Where the finger went down and where the middle of the close part was then. Kept with the finger's start
    /// so a drag that the system cut off cannot leave its start behind for the next one.
    @State private var closeDrag: (from: CGPoint, middle: CGPoint)?
    /// True while a finger drags the close part. It falls back to false when the drag ends and also when the
    /// system cuts it off, which `onEnded` never hears of.
    @GestureState private var draggingClose = false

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
                        let panel = editor.currentPanel
                        if motion == .closeUp {
                            closeFrame(panel.closeRect, in: geo.size, dashed: false, label: "Close-up")
                        } else {
                            // What the screen shows when the panel starts (solid) and when it ends (dashed).
                            // The close end of a zoom can be dragged; the whole picture and a slide cannot.
                            if motion == .zoomOut {
                                closeFrame(panel.visibleRect(at: 0), in: geo.size, dashed: false, label: "Start")
                            } else {
                                frame(panel.visibleRect(at: 0), in: geo.size, dashed: false, label: "Start")
                            }
                            if motion == .zoomIn {
                                closeFrame(panel.visibleRect(at: 1), in: geo.size, dashed: true, label: "End")
                            } else {
                                frame(panel.visibleRect(at: 1), in: geo.size, dashed: true, label: "End")
                            }
                        }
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
                .font(.brand(14, .bold))
                .foregroundStyle(Theme.attention)
                .padding(4)
                .background(Color.white)
                .padding(4)
        }
        .frame(width: rect.width, height: rect.height)
        .position(x: rect.midX, y: rect.midY)
    }

    /// The frame around the panel's close part. Dragging it anywhere inside moves the part.
    private func closeFrame(_ unit: CGRect, in size: CGSize, dashed: Bool, label: String) -> some View {
        frame(unit, in: size, dashed: dashed, label: label)
            .contentShape(Rectangle())
            // Measured on the screen, not in the frame: the frame moves with the finger, so inside it the finger
            // would seem to stand still.
            .gesture(
                DragGesture(minimumDistance: 2, coordinateSpace: .global)
                    .updating($draggingClose) { _, dragging, _ in dragging = true }
                    .onChanged { value in
                        let panel = editor.currentPanel
                        if closeDrag?.from != value.startLocation {
                            closeDrag = (value.startLocation, CGPoint(x: panel.closeRect.midX, y: panel.closeRect.midY))
                        }
                        guard let start = closeDrag?.middle else { return }
                        editor.setClosePart(x: start.x + value.translation.width / size.width,
                                            y: start.y + value.translation.height / size.height,
                                            width: panel.zoomWidth, done: false)
                    }
            )
            // The place is written to the file once, when the drag is over, however it ended.
            .onChange(of: draggingClose) { _, dragging in
                guard !dragging else { return }
                closeDrag = nil
                let panel = editor.currentPanel
                editor.setClosePart(x: panel.zoomX, y: panel.zoomY, width: panel.zoomWidth)
            }
    }

    /// Size and place of the close part as buttons. VoiceOver reads the picture as one element, so the frame on
    /// it cannot be reached there; these can.
    @ViewBuilder
    private func closePartControls(_ panel: Panel) -> some View {
        let part = panel.closeRect
        let step = 0.05
        SectionLabel("The close part").padding(.top, 4)
        HStack(spacing: 6) {
            Button("Closer") { editor.setClosePart(x: part.midX, y: part.midY, width: part.width - 0.1) }
                .buttonStyle(FlatButtonStyle(fontSize: 15, fill: true))
                .disabled(part.width <= Panel.closeWidths.lowerBound + 0.001)
            Button("Wider") { editor.setClosePart(x: part.midX, y: part.midY, width: part.width + 0.1) }
                .buttonStyle(FlatButtonStyle(fontSize: 15, fill: true))
                .disabled(part.width >= Panel.closeWidths.upperBound - 0.001)
        }
        // Two rows: four words in one row do not fit the side column.
        HStack(spacing: 6) {
            Button("Left") { editor.setClosePart(x: part.midX - step, y: part.midY, width: part.width) }
                .buttonStyle(FlatButtonStyle(fontSize: 15, fill: true))
            Button("Right") { editor.setClosePart(x: part.midX + step, y: part.midY, width: part.width) }
                .buttonStyle(FlatButtonStyle(fontSize: 15, fill: true))
        }
        HStack(spacing: 6) {
            Button("Up") { editor.setClosePart(x: part.midX, y: part.midY - step, width: part.width) }
                .buttonStyle(FlatButtonStyle(fontSize: 15, fill: true))
            Button("Down") { editor.setClosePart(x: part.midX, y: part.midY + step, width: part.width) }
                .buttonStyle(FlatButtonStyle(fontSize: 15, fill: true))
        }
        Text("Shows \(Int((part.width * 100).rounded())) percent of the picture's width. Drag the frame on the picture to place it." + (editor.videoShape.cutsPicture ? " The video's shape is \"\(editor.videoShape.label)\", which cuts every picture to its middle: it shows the middle of the framed part." : ""))
            .font(.brand(14))
            .foregroundStyle(Theme.mute)
            .fixedSize(horizontal: false, vertical: true)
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
                Button(makingPreview ? "Preparing" : "Play the whole story") { play() }
                    .buttonStyle(FlatButtonStyle(kind: .dark, height: 44))
                    .disabled(makingPreview)
                Button(recording ? "Stop  \(TimeText.short(editor.recorder.elapsed))" : "Record a sound") {
                    Task { await editor.toggleSoundRecording() }
                }
                .buttonStyle(FlatButtonStyle(kind: recording ? .dark : .accent, height: 44))
                .disabled((editor.recorder.isRecording && !recording) || editor.countdown != nil)
                Button("Add a sound file") {
                    importAsMusic = false
                    importing = true
                }
                .buttonStyle(FlatButtonStyle(height: 44))
                .accessibilityLabel("Add a sound file to panel \(editor.project.label(forPanelAt: editor.selected))")
                Spacer(minLength: 4)
                Text(TimeText.short(total))
                    .font(.brand(15))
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
                .font(.brand(13, .bold))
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
                                .font(.brand(13, .semibold))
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
            // A block is tapped to open its panel, so a row is as tall as any other button.
            .frame(height: 44)
        }
    }

    // MARK: Side panel

    private var sidePanel: some View {
        let panel = editor.currentPanel
        // Read here, not inside the ForEach closure, so a change redraws the list.
        let kept = kept
        return VStack(alignment: .leading, spacing: 10) {
                Text("Panel \(editor.project.label(forPanelAt: editor.selected))")
                    .font(.brand(16, .bold))
                    .foregroundStyle(Theme.ink)
                SectionLabel("Voice")
                HStack(spacing: 6) {
                    ForEach(VoiceEffect.allCases, id: \.self) { effect in
                        Button(effect.label) { editor.setEffect(effect) }
                            .buttonStyle(FlatButtonStyle(kind: panel.voiceEffect == effect ? .dark : .plain, fontSize: 15, fill: true))
                    }
                }
                VoiceRoomControls(editor: editor)
                Text(panel.voiceDuration.map { "Recorded, \(TimeText.short($0)). Record or change it in Quick or Storyboard." } ?? "No voice on this panel yet. Record one in Quick or Storyboard.")
                    .font(.brand(14))
                    .foregroundStyle(Theme.mute)
                    .fixedSize(horizontal: false, vertical: true)

                SectionLabel("Sounds on this panel").padding(.top, 4)
                if panel.sounds.isEmpty {
                    Text("None. Record a sound or add a sound file (MP3, WAV, M4A), and it starts with this panel.")
                        .font(.brand(14))
                        .foregroundStyle(Theme.mute)
                        .fixedSize(horizontal: false, vertical: true)
                }
                ForEach(panel.sounds) { sound in
                    soundControls(sound, kept: kept.contains(sound.id))
                }

                SectionLabel("Pan, zoom or close-up").padding(.top, 4)
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
                    ForEach(PanelMotion.allCases, id: \.self) { motion in
                        Button(motion.label) { editor.setMotion(motion) }
                            .buttonStyle(FlatButtonStyle(kind: panel.motion == motion ? .dark : .plain, fontSize: 15, fill: true))
                    }
                }
                Text(panel.motion == .closeUp
                     ? "The panel shows only the framed part of its picture, for its whole length. Copy a panel and make the copy a close-up to cut from a wide view to a face."
                     : "The picture stays flat. A move runs for the length of the panel.")
                    .font(.brand(14))
                    .foregroundStyle(Theme.mute)
                    .fixedSize(horizontal: false, vertical: true)
                if panel.motion.usesClosePart {
                    closePartControls(panel)
                }

                SectionLabel("Fade").padding(.top, 4)
                CheckBox(isOn: panel.fadeIn, label: "Fade in from black at the start") {
                    editor.setFade(in: !panel.fadeIn, out: panel.fadeOut)
                }
                CheckBox(isOn: panel.fadeOut, label: "Fade out to black at the end") {
                    editor.setFade(in: panel.fadeIn, out: !panel.fadeOut)
                }
                Text("A fade takes 0.6 seconds, or half the panel when the panel is shorter. The picture fades; captions, the headline and the sound do not. Fade in on a scene's first panel for an intro. Play shows it.")
                    .font(.brand(14))
                    .foregroundStyle(Theme.mute)
                    .fixedSize(horizontal: false, vertical: true)

                CheckBox(isOn: editor.project.showCaptions, label: "Panel text as captions") {
                    editor.setShowCaptions(!editor.project.showCaptions)
                }

                SectionLabel("Music for the whole video").padding(.top, 4)
                if let music = editor.project.music {
                    Text("\(music.name), \(TimeText.short(music.duration)), volume \(Int((music.volume * 100).rounded()))%")
                        .font(.brand(15, .semibold))
                        .foregroundStyle(Theme.ink)
                    HStack(spacing: 6) {
                        Button("Quieter") { editor.changeMusicVolume(by: -0.1) }
                            .buttonStyle(FlatButtonStyle(height: 44, fontSize: 15, fill: true))
                        Button("Louder") { editor.changeMusicVolume(by: 0.1) }
                            .buttonStyle(FlatButtonStyle(height: 44, fontSize: 15, fill: true))
                        Button("Remove") { editor.removeMusic() }
                            .buttonStyle(FlatButtonStyle(height: 44, fontSize: 15, fill: true))
                    }
                } else {
                    Text("None yet. Music repeats to the end of the video and gets quieter while a voice plays.")
                        .font(.brand(14))
                        .foregroundStyle(Theme.mute)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Button(editor.project.music == nil ? "Add a music file" : "Use another music file") {
                    importAsMusic = true
                    importing = true
                }
                .buttonStyle(FlatButtonStyle(height: 44, fontSize: 15, fill: true))
                Button("Sounds in the library") { editor.openLibrary(from: .mix) }
                    .buttonStyle(FlatButtonStyle(height: 44, fontSize: 15, fill: true))
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white)
    }

    private func soundControls(_ sound: SoundClip, kept: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("\(sound.name), \(TimeText.short(sound.duration))")
                .font(.brand(15, .semibold))
                .foregroundStyle(Theme.ink)
            Text("Starts \(String(format: "%.2f", sound.offset)) s into the panel, volume \(Int((sound.volume * 100).rounded()))%")
                .font(.brand(14))
                .foregroundStyle(Theme.mute)
            // Two to a row: the side column is 300 points wide and four labels do not fit across it.
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
                Button("Earlier") { editor.changeSound(sound.id, offsetBy: -0.25) }
                    .buttonStyle(FlatButtonStyle(height: 44, fontSize: 14, fill: true))
                    .disabled(sound.offset <= 0)
                Button("Later") { editor.changeSound(sound.id, offsetBy: 0.25) }
                    .buttonStyle(FlatButtonStyle(height: 44, fontSize: 14, fill: true))
                Button("Quieter") { editor.changeSound(sound.id, volumeBy: -0.1) }
                    .buttonStyle(FlatButtonStyle(height: 44, fontSize: 14, fill: true))
                Button("Louder") { editor.changeSound(sound.id, volumeBy: 0.1) }
                    .buttonStyle(FlatButtonStyle(height: 44, fontSize: 14, fill: true))
                Button(editor.playback.isPlaying ? "Stop" : "Play") { editor.playSound(file: editor.soundFile(sound.id)) }
                    .buttonStyle(FlatButtonStyle(height: 44, fontSize: 14, fill: true))
                Button("Remove") { editor.removeSound(sound.id) }
                    .buttonStyle(FlatButtonStyle(height: 44, fontSize: 14, fill: true))
                Button("Trim silence") { editor.trimSound(sound.id) }
                    .buttonStyle(FlatButtonStyle(height: 44, fontSize: 14, fill: true))
                    .accessibilityLabel("Trim the silence off \(sound.name)")
                if editor.canUndoTrim(sound: sound.id) {
                    Button("Undo trim") { editor.undoTrim(sound: sound.id) }
                        .buttonStyle(FlatButtonStyle(height: 44, fontSize: 14, fill: true))
                }
            }
            Button(kept ? "In the library" : "Keep in library") {
                library.addSound(name: sound.name, copying: editor.soundFile(sound.id), duration: sound.duration)
                self.kept.insert(sound.id)
            }
            .buttonStyle(FlatButtonStyle(height: 44, fontSize: 14, fill: true))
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
