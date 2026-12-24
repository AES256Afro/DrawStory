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
    /// The playhead: where it stands, the video's picture there, and playing on from there.
    @State private var player = TimelinePlayer()
    /// Each voiced panel's take as bars, for the Voice row. By panel.
    @State private var waves: [UUID: [Double]] = [:]
    /// What "Make every voice about as loud" last did.
    @State private var evenNote: String?

    var body: some View {
        WorkLayout {
            VStack(spacing: 10) {
                if player.isShowingMoment {
                    moment
                } else {
                    picture
                }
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
        // What the playhead shows and plays is made from the project. Any change to it makes that out of date.
        .onChange(of: editor.project) { _, _ in player.projectChanged(editor: editor) }
        .onDisappear { player.close() }
        .task(id: voiceKey) { await readWaves() }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.audio]) { result in
            guard let url = try? result.get() else { return }
            let asMusic = importAsMusic
            Task { await editor.importSound(from: url, asMusic: asMusic) }
        }
    }

    // MARK: Playhead

    /// The panels that have a take and how long each is: when this changes the bars are read again.
    private var voiceKey: [String] {
        editor.project.panels.compactMap { panel in panel.voiceDuration.map { "\(panel.id.uuidString) \($0)" } }
    }

    private func readWaves() async {
        var read: [UUID: [Double]] = [:]
        for panel in editor.project.panels where panel.voiceDuration != nil {
            let url = editor.store.voiceURL(project: editor.project.id, panel: panel.id)
            read[panel.id] = await Task.detached(priority: .utility) { VoiceLevels(of: url).bars(160) }.value
        }
        waves = read
    }

    /// The position in the project's panels of the panel that shows at `seconds` into the video.
    private func panel(at seconds: Double) -> Int? {
        let timeline = editor.project.timeline
        return (timeline.last { seconds >= $0.start } ?? timeline.first)?.index
    }

    /// 3.46 -> "0:03.4": the playhead's place, to a tenth of a second.
    private func clock(_ seconds: Double) -> String {
        let tenths = max(0, Int((seconds * 10).rounded(.down)))
        return "\(tenths / 600):" + String(format: "%02d.%d", tenths / 10 % 60, tenths % 10)
    }

    /// The video's picture at the playhead, in the place where the open panel's picture is otherwise.
    private var moment: some View {
        let under = panel(at: player.time)
        return Theme.ground
            .aspectRatio(editor.canvasSize.width / editor.canvasSize.height, contentMode: .fit)
            .overlay {
                if let image = player.image {
                    // A video in another shape than the drawing (a short with bands, a cut) keeps its own shape here.
                    Image(uiImage: image).resizable().scaledToFit()
                }
            }
            .overlay(alignment: .topTrailing) {
                if !player.isPlaying, let under {
                    Button {
                        editor.select(under)
                        player.showPanel()
                    } label: { Text("Edit panel \(editor.project.label(forPanelAt: under))").fixedSize() }
                        .buttonStyle(FlatButtonStyle(kind: .dark, height: 44, fontSize: 14))
                        .padding(8)
                }
            }
            .overlay(Rectangle().strokeBorder(Theme.lineStrong, lineWidth: 1))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .accessibilityLabel("The video at \(clock(player.time))")
    }

    /// The marks of the time ruler: whole seconds far enough apart to be read.
    private func marks(total: Double, width: CGFloat) -> [Int] {
        let step = [1, 2, 5, 10, 15, 30, 60, 120, 300].first { Double($0) / total * width >= 64 } ?? 600
        return Array(stride(from: 0, through: Int(total), by: step))
    }

    /// The ruler over the rows. A finger anywhere on it puts the playhead there and shows the video's picture.
    private func ruler(total: Double) -> some View {
        HStack(spacing: 8) {
            Text("TIME")
                .font(.brand(13, .bold))
                .foregroundStyle(Theme.mute)
                .lineLimit(1)
                .frame(width: Self.labelWidth, alignment: .leading)
            GeometryReader { geo in
                ZStack(alignment: .topLeading) {
                    Theme.ground
                    ForEach(marks(total: total, width: geo.size.width), id: \.self) { second in
                        let x = Double(second) / total * geo.size.width
                        Rectangle().fill(Theme.lineStrong).frame(width: 1, height: geo.size.height).offset(x: x)
                        Text(TimeText.short(Double(second)))
                            .font(.brand(13))
                            .foregroundStyle(Theme.mute)
                            .fixedSize()
                            .offset(x: x + 5, y: geo.size.height - 21)
                    }
                    // The playhead's handle: a tab in the upper half, clear of the times below it, and a line down.
                    let at = player.time / total * geo.size.width
                    Rectangle()
                        .fill(Theme.attention)
                        .frame(width: 16, height: 18)
                        .offset(x: min(max(at - 8, 0), geo.size.width - 16))
                    Rectangle()
                        .fill(Theme.attention)
                        .frame(width: 2, height: geo.size.height)
                        .offset(x: min(max(at - 1, 0), geo.size.width - 2))
                }
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            player.move(to: min(max(value.location.x / geo.size.width, 0), 1) * total, editor: editor)
                        }
                        .onEnded { _ in
                            // The side column follows the playhead once the finger lifts, not under it: picking a
                            // panel loads its drawing, which is too much to do for every point of a drag.
                            if let under = panel(at: player.time) { editor.select(under) }
                        }
                )
            }
            .frame(height: 44)
            .accessibilityElement()
            .accessibilityLabel("Playhead")
            .accessibilityValue(clock(player.time))
            .accessibilityAdjustableAction { direction in
                let step = direction == .increment ? 0.5 : -0.5
                player.move(to: min(max(player.time + step, 0), total), editor: editor)
            }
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
        /// A voice's take as bars from 0 to 1. The block then shows these and not its title.
        var bars: [Double]?
    }

    /// A take drawn as bars around the middle line, each as high as the take is loud there.
    private struct Wave: Shape {
        var bars: [Double]

        func path(in rect: CGRect) -> Path {
            var path = Path()
            guard !bars.isEmpty else { return path }
            // As many bars as fit at 3 points each, each as high as the loudest of the stretch it stands for.
            let count = max(1, min(bars.count, Int(rect.width / 3)))
            let step = rect.width / CGFloat(count)
            for bar in 0..<count {
                let from = bar * bars.count / count
                let to = min(max(from + 1, (bar + 1) * bars.count / count), bars.count)
                let level = bars[from..<to].max() ?? 0
                let height = max(2, CGFloat(level) * (rect.height - 8))
                path.addRect(CGRect(x: rect.minX + CGFloat(bar) * step, y: rect.midY - height / 2, width: max(1, step - 1), height: height))
            }
            return path
        }
    }

    /// The width of the names in front of the rows: room for "PANELS" at the largest type the app goes to.
    private static let labelWidth: CGFloat = 66

    private var tracks: some View {
        let timeline = editor.project.timeline
        let total = max(editor.project.totalDuration, 0.1)
        var panels: [Block] = []
        var voices: [Block] = []
        var sounds: [Block] = []
        var actions: [Block] = []
        for entry in timeline {
            let panel = editor.project.panels[entry.index]
            let chosen = entry.index == editor.selected
            let playing = panel.cutouts.filter { $0.extraFrames > 0 }
            if let first = playing.first {
                // One block for a panel's actions, so two on one panel do not lie on top of each other. An action
                // set to play a number of times is as long as that; one that goes over and over fills the panel.
                let lengths = playing.map { cutout in
                    cutout.plays > 0 ? min(cutout.passLength(fps: editor.project.framesPerSecond) * Double(cutout.plays), entry.duration) : entry.duration
                }
                let how = first.plays > 0 ? "\(first.plays) \(first.plays == 1 ? "time" : "times")" : "over and over"
                let title = playing.count == 1 ? "\(first.name), \(how)" : playing.map(\.name).joined(separator: ", ")
                actions.append(Block(start: entry.start, length: lengths.max() ?? entry.duration, title: title, color: Theme.accent, text: Theme.ink, panel: entry.index))
            }
            panels.append(Block(start: entry.start, length: entry.duration, title: editor.project.label(forPanelAt: entry.index), color: chosen ? .white : Theme.line, text: Theme.ink, outlined: chosen, panel: entry.index))
            if let voice = panel.voiceDuration {
                let volume = abs(panel.voiceVolume - 1) > 0.005 ? ", \(Int((panel.voiceVolume * 100).rounded())) percent" : ""
                voices.append(Block(start: entry.start, length: min(voice, entry.duration), title: "Voice" + volume, color: Theme.ink, panel: entry.index, bars: waves[panel.id]))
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
                Button(player.isPreparing ? "Preparing" : (player.isPlaying ? "Pause" : "Play")) {
                    if player.isPlaying {
                        player.pause()
                        if let under = panel(at: player.time) { editor.select(under) }
                    } else {
                        Task { await player.play(editor: editor) }
                    }
                }
                .buttonStyle(FlatButtonStyle(kind: .dark, height: 44))
                .disabled(player.isPreparing || editor.recorder.isRecording)
                .accessibilityLabel(player.isPlaying ? "Pause" : "Play from the playhead")
                Button(makingPreview ? "Preparing" : "Play full screen") {
                    player.pause()
                    play()
                }
                .buttonStyle(FlatButtonStyle(height: 44))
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
                Text(verbatim: "\(clock(player.time)) of \(TimeText.short(total))")
                    .font(.brand(15))
                    .foregroundStyle(Theme.mute)
                    .monospacedDigit()
                    .fixedSize()
            }
            if editor.microphoneDenied {
                MicrophoneHelp()
            }
            if recording {
                LevelMeter(level: editor.recorder.level)
                    .frame(maxWidth: 360)
            }
            ruler(total: total)
            row("Panels", panels, total: total)
            row("Voice", voices, total: total)
            // Only a story that uses actions has this row, so every other one keeps its four.
            if !actions.isEmpty {
                row("Actions", actions, total: total)
            }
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
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(width: Self.labelWidth, alignment: .leading)
            GeometryReader { geo in
                ZStack(alignment: .topLeading) {
                    Theme.ground
                    ForEach(blocks) { block in
                        let width = max(4, block.length / total * geo.size.width)
                        Button {
                            if let panel = block.panel {
                                // Picking a panel shows it for editing and brings the playhead to its start.
                                player.showPanel()
                                editor.select(panel)
                                if let entry = editor.project.timeline.first(where: { $0.index == panel }) {
                                    player.place(at: entry.start)
                                }
                            }
                        } label: {
                            Group {
                                if let bars = block.bars {
                                    Wave(bars: bars).fill(block.text)
                                } else {
                                    Text(block.title)
                                        .font(.brand(13, .semibold))
                                        .foregroundStyle(block.text)
                                        .lineLimit(1)
                                        .padding(.horizontal, 4)
                                }
                            }
                            .frame(width: width, height: geo.size.height, alignment: .leading)
                            .background(block.color)
                            .overlay(Rectangle().strokeBorder(block.outlined ? Theme.ink : Color.white, lineWidth: block.outlined ? 2 : 1))
                        }
                        .buttonStyle(.plain)
                        .allowsHitTesting(block.panel != nil)
                        .offset(x: block.start / total * geo.size.width)
                        .accessibilityLabel("\(name): \(block.title)")
                    }
                    // The playhead's line runs down through every row.
                    Rectangle()
                        .fill(Theme.attention)
                        .frame(width: 2, height: geo.size.height)
                        .offset(x: min(max(player.time / total * geo.size.width - 1, 0), geo.size.width - 2))
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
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
                if panel.voiceDuration != nil {
                    Text(verbatim: "Volume: \(Int((panel.voiceVolume * 100).rounded())) percent of how it was recorded")
                        .font(.brand(15, .semibold))
                        .foregroundStyle(Theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 6) {
                        Button("Quieter") { editor.setVoiceVolume(panel.voiceVolume / 1.25) }
                            .buttonStyle(FlatButtonStyle(fill: true))
                            .disabled(panel.voiceVolume <= Panel.volumes.lowerBound)
                        Button("Louder") { editor.setVoiceVolume(panel.voiceVolume * 1.25) }
                            .buttonStyle(FlatButtonStyle(fill: true))
                            .disabled(panel.voiceVolume >= Panel.volumes.upperBound)
                    }
                    if abs(panel.voiceVolume - 1) > 0.005 {
                        Button("Back to as recorded") { editor.setVoiceVolume(1) }
                            .buttonStyle(FlatButtonStyle(fill: true))
                    }
                    Button { evenNote = editor.evenVoices() } label: { Text("Make every voice about as loud") }
                        .buttonStyle(FlatButtonStyle(fill: true))
                    if let evenNote {
                        Text(evenNote)
                            .font(.brand(14))
                            .foregroundStyle(Theme.mute)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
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
                Text("Sounds that come with the app. A tap adds one to this panel:")
                    .font(.brand(14))
                    .foregroundStyle(Theme.mute)
                    .fixedSize(horizontal: false, vertical: true)
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
                    ForEach(MadeSound.allCases, id: \.self) { sound in
                        Button(sound.label) { editor.addMadeSound(sound) }
                            .buttonStyle(FlatButtonStyle(height: 44, fontSize: 15, fill: true))
                            .accessibilityLabel("Add the sound \(sound.label) to this panel")
                    }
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

                if panel.motion != .none, panel.motion != .closeUp {
                    // A move can start late or end early, and the picture holds before and after it.
                    StepGauge(title: "The move starts", value: panel.moveStart < 0.001 ? "With the panel" : "\(Int((panel.moveStart * 100).rounded())) % in", share: panel.moveStart,
                              lessLabel: "Earlier", moreLabel: "Later", canLess: panel.moveStart > 0.001, canMore: panel.moveStart < panel.moveEnd - Panel.shortestMove - 0.001,
                              less: { editor.setMoveTiming(start: panel.moveStart - 0.1, end: panel.moveEnd) }, more: { editor.setMoveTiming(start: panel.moveStart + 0.1, end: panel.moveEnd) })
                    StepGauge(title: "The move ends", value: panel.moveEnd > 0.999 ? "With the panel" : "\(Int((panel.moveEnd * 100).rounded())) % in", share: panel.moveEnd,
                              lessLabel: "Earlier", moreLabel: "Later", canLess: panel.moveEnd > panel.moveStart + Panel.shortestMove + 0.001, canMore: panel.moveEnd < 0.999,
                              less: { editor.setMoveTiming(start: panel.moveStart, end: panel.moveEnd - 0.1) }, more: { editor.setMoveTiming(start: panel.moveStart, end: panel.moveEnd + 0.1) })
                }
                SectionLabel("Fade, dissolve and slide").padding(.top, 4)
                CheckBox(isOn: panel.dissolveIn, label: "Dissolve out of the panel before") {
                    editor.setDissolve(!panel.dissolveIn)
                }
                .disabled(editor.selected == 0)
                .opacity(editor.selected == 0 ? 0.4 : 1)
                CheckBox(isOn: panel.slideIn != .none, label: "Slide in while the panel before slides out") {
                    editor.setSlide(panel.slideIn == .none ? .fromRight : .none)
                }
                .disabled(editor.selected == 0)
                .opacity(editor.selected == 0 ? 0.4 : 1)
                if panel.slideIn != .none, editor.selected > 0 {
                    Text("This panel comes in from")
                        .font(.brand(15, .semibold))
                        .foregroundStyle(Theme.ink)
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
                        ForEach(PanelSlide.allCases.filter { $0 != .none }, id: \.self) { side in
                            Button(side.label) { editor.setSlide(side) }
                                .buttonStyle(FlatButtonStyle(kind: panel.slideIn == side ? .dark : .plain, height: 44, fontSize: 15, fill: true))
                                .accessibilityLabel("This panel slides in from \(side.label.lowercased())")
                                .accessibilityAddTraits(panel.slideIn == side ? .isSelected : [])
                        }
                    }
                    if editor.project.panels.filter({ $0.sceneID == panel.sceneID }).count > 1 {
                        Button {
                            let done = editor.useSlideOnScene()
                            let kept = done.fading == 0 ? "" : " \(done.fading) that \(done.fading == 1 ? "fades" : "fade") in from black \(done.fading == 1 ? "was" : "were") left as \(done.fading == 1 ? "it is" : "they are")."
                            editor.message = (done.changed == 0
                                ? "Every other panel of this scene that can slide in already does it this way."
                                : "\(done.changed) other \(done.changed == 1 ? "panel" : "panels") of this scene now \(done.changed == 1 ? "slides" : "slide") in from \(panel.slideIn.label.lowercased()).") + kept
                        } label: { Text("Use this slide on the whole scene") }
                            .buttonStyle(FlatButtonStyle(height: 44, fontSize: 15, fill: true))
                            .accessibilityLabel("Make every panel of this scene slide in from the same side as this one")
                    }
                }
                CheckBox(isOn: panel.fadeIn, label: "Fade in from black at the start") {
                    editor.setFade(in: !panel.fadeIn, out: panel.fadeOut)
                }
                CheckBox(isOn: panel.fadeOut, label: "Fade out to black at the end") {
                    editor.setFade(in: panel.fadeIn, out: !panel.fadeOut)
                }
                Text("Each takes 0.6 seconds, or half the panel when the panel is shorter. A dissolve mixes the panel before, as it ended, into this one where there would be a cut. A slide moves both across the screen with a strip of page between them, like going from one panel of a comic page to the next. A panel arrives one way: by a cut, a dissolve, a slide or a fade in, and the first panel has no panel before it. The picture changes; captions, the headline and the sound do not. Play shows it.")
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
                    StepGauge(title: "Under a voice the music keeps", value: "\(Int((editor.project.musicUnderVoice * 100).rounded())) % of its volume", share: editor.project.musicUnderVoice,
                              canLess: editor.project.musicUnderVoice > 0.001, canMore: editor.project.musicUnderVoice < 0.999,
                              less: { editor.changeMusicUnderVoice(by: -0.1) }, more: { editor.changeMusicUnderVoice(by: 0.1) })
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
