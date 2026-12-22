import DrawStoryCore
import SwiftUI
import UIKit

/// Drawings and sounds to reuse, and earlier versions of the open frame.
struct LibraryView: View {
    var editor: EditorModel
    @Environment(LibraryModel.self) private var library
    @State private var stampName = ""
    @State private var stampToRemove: StampInfo?

    private let columns = [GridItem(.adaptive(minimum: 150, maximum: 220), spacing: 12, alignment: .top)]

    var body: some View {
        HStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 8) {
                        Text("Library")
                            .font(.system(size: 20, weight: .bold))
                            .foregroundStyle(Theme.ink)
                        Spacer(minLength: 8)
                        Button("Back to \(editor.libraryReturn.rawValue)") { editor.tab = editor.libraryReturn }
                            .buttonStyle(FlatButtonStyle(kind: .dark, height: 40, fontSize: 13))
                    }
                    SectionLabel("Stamps")
                    HStack(spacing: 8) {
                        TextField("Name for a new stamp", text: $stampName)
                            .fieldBox()
                            .accessibilityLabel("Name for a new stamp")
                        Button { saveStamp() } label: { Text("Save as a stamp").fixedSize() }
                            .buttonStyle(FlatButtonStyle(kind: .accent, height: 40, fontSize: 13))
                            .disabled(editor.currentIsEmpty)
                    }
                    Text(editor.currentIsEmpty ? "The open frame (panel \(editor.project.label(forPanelAt: editor.selected)), frame \(editor.selectedFrame + 1)) has no drawing to save." : "Saves the drawing on panel \(editor.project.label(forPanelAt: editor.selected)), frame \(editor.selectedFrame + 1), cut to its edges.")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.mute)
                        .fixedSize(horizontal: false, vertical: true)
                    if library.index.stamps.isEmpty {
                        Text("No stamps yet. Draw a character or a prop on its own frame, then save it here. A stamp can be placed on any frame of any project, or laid over a panel as a cut-out in Staging.")
                            .font(.system(size: 13))
                            .foregroundStyle(Theme.mute)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    LazyVGrid(columns: columns, alignment: .leading, spacing: 12) {
                        ForEach(library.index.stamps) { stamp in
                            stampCard(stamp)
                        }
                    }
                    SectionLabel("Sounds").padding(.top, 6)
                    if library.index.sounds.isEmpty {
                        Text("No sounds yet. In Mix, \"Keep in library\" on a sound puts it here for other projects.")
                            .font(.system(size: 13))
                            .foregroundStyle(Theme.mute)
                    }
                    ForEach(library.index.sounds) { sound in
                        soundRow(sound)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            Divider()
            history.frame(width: 280)
        }
        .alert("DrawStory", isPresented: Binding(get: { library.message != nil }, set: { if !$0 { library.message = nil } })) {
            Button("OK") {}
        } message: {
            Text(library.message ?? "")
        }
        .confirmationDialog("Remove \"\(stampToRemove?.name ?? "")\" from the library? Frames and panels that already use it keep their copy.", isPresented: Binding(get: { stampToRemove != nil }, set: { if !$0 { stampToRemove = nil } }), titleVisibility: .visible) {
            Button("Remove stamp", role: .destructive) {
                if let stamp = stampToRemove { library.removeStamp(stamp.id) }
                stampToRemove = nil
            }
            Button("Keep it", role: .cancel) { stampToRemove = nil }
        }
    }

    private func saveStamp() {
        guard let stamp = editor.stampOfCurrentDrawing() else {
            editor.message = "This frame has no drawing to save."
            return
        }
        library.addStamp(name: stampName, drawing: stamp.drawing, image: stamp.image, width: stamp.width, height: stamp.height)
        stampName = ""
    }

    private func stampCard(_ stamp: StampInfo) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ZStack {
                Color.white
                if let image = library.stampImages[stamp.id] {
                    Image(uiImage: image).resizable().scaledToFit().padding(8)
                }
            }
            .frame(height: 110)
            Divider()
            VStack(alignment: .leading, spacing: 6) {
                Text(stamp.name)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                Button("Place on this frame") {
                    if let data = library.stampDrawing(stamp.id) {
                        editor.placeStamp(drawingData: data)
                        editor.toolKind = .select
                        editor.tab = .draw
                    }
                }
                .buttonStyle(FlatButtonStyle(height: 36, fontSize: 12, fill: true))
                .accessibilityLabel("Place \(stamp.name) on this frame")
                Button("Remove") { stampToRemove = stamp }
                    .buttonStyle(FlatButtonStyle(height: 36, fontSize: 12, fill: true))
                    .accessibilityLabel("Remove \(stamp.name)")
            }
            .padding(8)
        }
        .background(Color.white)
        .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Theme.line, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 4))
    }

    private func soundRow(_ sound: LibrarySound) -> some View {
        HStack(spacing: 8) {
            Text("\(sound.name), \(TimeText.short(sound.duration))")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.ink)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button(editor.playback.isPlaying ? "Stop" : "Play") { editor.playSound(file: library.store.soundURL(sound.id)) }
                .buttonStyle(FlatButtonStyle(height: 36, fontSize: 12))
                .accessibilityLabel("Play \(sound.name)")
            Button("Add to panel \(editor.project.label(forPanelAt: editor.selected))") {
                editor.useLibrarySound(sound, file: library.store.soundURL(sound.id), asMusic: false)
            }
            .buttonStyle(FlatButtonStyle(height: 36, fontSize: 12))
            Button("Use as music") {
                editor.useLibrarySound(sound, file: library.store.soundURL(sound.id), asMusic: true)
            }
            .buttonStyle(FlatButtonStyle(height: 36, fontSize: 12))
            Button("Remove") { library.removeSound(sound.id) }
                .buttonStyle(FlatButtonStyle(height: 36, fontSize: 12))
                .accessibilityLabel("Remove \(sound.name)")
        }
        .padding(8)
        .background(Color.white)
        .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Theme.line, lineWidth: 1))
    }

    private var history: some View {
        // Reading the counter makes this list refresh when a version is added.
        let _ = editor.historyChanges
        let snapshots = editor.snapshots
        return ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                SectionLabel("Earlier versions of this frame")
                Text("Panel \(editor.project.label(forPanelAt: editor.selected)), frame \(editor.selectedFrame + 1). A version is kept each time you leave the frame, up to 10.")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.mute)
                    .fixedSize(horizontal: false, vertical: true)
                if snapshots.isEmpty {
                    Text("None yet.")
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.mute)
                }
                ForEach(snapshots) { snapshot in
                    HStack(spacing: 8) {
                        Text(snapshot.date.formatted(date: .abbreviated, time: .standard))
                            .font(.system(size: 13))
                            .foregroundStyle(Theme.ink)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Button("Restore") {
                            editor.restore(snapshot)
                            editor.tab = .draw
                        }
                        .buttonStyle(FlatButtonStyle(height: 36, fontSize: 12))
                    }
                    .padding(8)
                    .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Theme.line, lineWidth: 1))
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Color.white)
    }
}

/// A cut-out (or its end mark) under a finger: which one, and where it is now as fractions of the picture.
private struct Drag: Equatable {
    var id: UUID
    var end: Bool
    var x: Double
    var y: Double
}

/// Places the three parts of Staging: side by side when the screen is wide, the picture on top when it is tall.
private struct StagingLayout<ListPart: View, CenterPart: View, ControlsPart: View>: View {
    @ViewBuilder var list: ListPart
    @ViewBuilder var center: CenterPart
    @ViewBuilder var controls: ControlsPart
    @Environment(AppSettings.self) private var settings

    var body: some View {
        GeometryReader { geo in
            if geo.size.width >= geo.size.height {
                // The controls go on the side the drawing hand does not cover while it drags on the picture.
                HStack(spacing: 0) {
                    if settings.leftHanded {
                        controls.frame(width: 240)
                        Divider()
                        center
                        Divider()
                        list.frame(width: 220)
                    } else {
                        list.frame(width: 220)
                        Divider()
                        center
                        Divider()
                        controls.frame(width: 240)
                    }
                }
            } else {
                // Held upright there is no room for three columns: the picture gets the full width.
                VStack(spacing: 0) {
                    center
                    Divider()
                    HStack(spacing: 0) {
                        list
                        Divider()
                        controls
                    }
                    .frame(height: geo.size.height * 0.42)
                }
            }
        }
    }
}

/// Stamps laid over a panel like paper cut-outs: drag to place, and optionally a second place to slide to.
struct StagingView: View {
    var editor: EditorModel
    @Environment(LibraryModel.self) private var library
    @State private var chosen: UUID?
    @State private var preview: PreviewItem?
    @State private var makingPreview = false
    /// Where a cut-out or its end mark is while a finger drags it, before the move is saved.
    @State private var dragging: Drag?
    @State private var panelPicture: UIImage?

    var body: some View {
        // The selection and the drag are read here and handed down. When they were read only inside a
        // GeometryReader closure, changing them did not redraw the screen (seen on iOS 27).
        let chosen = chosen
        let dragging = dragging
        StagingLayout {
            list(chosen: chosen)
        } center: {
            center(chosen: chosen, dragging: dragging)
        } controls: {
            controls(for: editor.currentPanel.cutouts.first { $0.id == chosen })
        }
        .fullScreenCover(item: $preview) { item in
            PreviewPlayer(url: item.url)
        }
    }

    private func center(chosen: UUID?, dragging: Drag?) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text("Staging: panel \(editor.project.label(forPanelAt: editor.selected))")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Spacer(minLength: 8)
                Button { play() } label: { Text(makingPreview ? "Preparing" : "Play panel").fixedSize() }
                    .buttonStyle(FlatButtonStyle(height: 40, fontSize: 13))
                    .disabled(makingPreview)
                Button { editor.tab = .storyboard } label: { Text("Back to panels").fixedSize() }
                    .buttonStyle(FlatButtonStyle(kind: .dark, height: 40, fontSize: 13))
            }
            stage(chosen: chosen, dragging: dragging)
            Text("Drag a cut-out to place it. When it slides, drag the dashed copy to where it ends up. Cut-outs sit on top of the panel's drawing.")
                .font(.system(size: 12))
                .foregroundStyle(Theme.mute)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    // MARK: List

    private func list(chosen: UUID?) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                SectionLabel("On this panel")
                if editor.currentPanel.cutouts.isEmpty {
                    Text("Nothing yet.")
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.mute)
                }
                ForEach(editor.currentPanel.cutouts) { cutout in
                    Button { self.chosen = cutout.id } label: {
                        HStack {
                            Text(cutout.name)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(Theme.ink)
                                .lineLimit(1)
                            Spacer(minLength: 4)
                            Text(cutout.moves ? "slides" : "still")
                                .font(.system(size: 12))
                                .foregroundStyle(Theme.mute)
                        }
                        .padding(.horizontal, 10)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(cutout.id == chosen ? Theme.ground : Color.white)
                        .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(cutout.id == chosen ? Theme.ink : Theme.line, lineWidth: 1))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                SectionLabel("Add from the library").padding(.top, 6)
                if library.index.stamps.isEmpty {
                    Text("The library has no stamps. Save a drawing as a stamp first: Draw, Stamps and history.")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.mute)
                        .fixedSize(horizontal: false, vertical: true)
                    Button("Open the library") { editor.openLibrary(from: .staging) }
                        .buttonStyle(FlatButtonStyle(height: 40, fontSize: 13, fill: true))
                }
                ForEach(library.index.stamps) { stamp in
                    Button {
                        editor.addCutout(name: stamp.name, image: library.store.stampImageURL(stamp.id), width: stamp.width, height: stamp.height)
                        self.chosen = editor.currentPanel.cutouts.last?.id
                    } label: {
                        HStack(spacing: 8) {
                            ZStack {
                                Color.white
                                if let image = library.stampImages[stamp.id] {
                                    Image(uiImage: image).resizable().scaledToFit().padding(3)
                                }
                            }
                            .frame(width: 44, height: 44)
                            .overlay(Rectangle().strokeBorder(Theme.line, lineWidth: 1))
                            Text(stamp.name)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(Theme.ink)
                                .lineLimit(1)
                            Spacer(minLength: 0)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Add \(stamp.name) to this panel")
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Color.white)
    }

    // MARK: Stage

    private func stage(chosen: UUID?, dragging: Drag?) -> some View {
        Color.white
            .aspectRatio(editor.canvasSize.width / editor.canvasSize.height, contentMode: .fit)
            .overlay {
                if let picture = panelPicture {
                    Image(uiImage: picture).resizable().scaledToFit()
                }
            }
            .overlay {
                GeometryReader { geo in
                    let scale = geo.size.width / editor.canvasSize.width
                    ForEach(editor.currentPanel.cutouts) { cutout in
                        if cutout.moves {
                            piece(cutout, end: true, scale: scale, size: geo.size, chosen: chosen, dragging: dragging)
                        }
                        piece(cutout, end: false, scale: scale, size: geo.size, chosen: chosen, dragging: dragging)
                    }
                }
            }
            .clipped()
            .overlay(Rectangle().strokeBorder(Theme.lineStrong, lineWidth: 1))
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .task(id: editor.currentPanel.frames.first?.id) { panelPicture = editor.panelPicture() }
    }

    /// A cut-out at its start, or the dashed copy that marks where it ends.
    private func piece(_ cutout: Cutout, end: Bool, scale: CGFloat, size: CGSize, chosen: UUID?, dragging: Drag?) -> some View {
        var x = end ? (cutout.endX ?? cutout.x) : cutout.x
        var y = end ? (cutout.endY ?? cutout.y) : cutout.y
        if let dragging, dragging.id == cutout.id, dragging.end == end {
            x = dragging.x
            y = dragging.y
        }
        let width = max(24, cutout.width * cutout.scale * scale)
        let height = max(24, cutout.height * cutout.scale * scale)
        let isChosen = cutout.id == chosen
        return ZStack {
            if let image = editor.cutoutImages[cutout.id] {
                Image(uiImage: image)
                    .resizable()
                    .scaleEffect(x: cutout.flipped ? -1 : 1, y: 1)
                    .opacity(end ? 0.35 : 1)
            }
            Rectangle()
                .strokeBorder(isChosen ? Theme.accent : Color.clear, style: StrokeStyle(lineWidth: 2, dash: end ? [6, 5] : []))
        }
        .frame(width: width, height: height)
        .contentShape(Rectangle())
        .position(x: x * size.width, y: y * size.height)
        .gesture(
            DragGesture(minimumDistance: 2)
                .onChanged { value in
                    self.chosen = cutout.id
                    let startX = end ? (cutout.endX ?? cutout.x) : cutout.x
                    let startY = end ? (cutout.endY ?? cutout.y) : cutout.y
                    self.dragging = Drag(id: cutout.id, end: end, x: min(max(startX + value.translation.width / size.width, 0), 1), y: min(max(startY + value.translation.height / size.height, 0), 1))
                }
                .onEnded { _ in
                    if let moved = self.dragging {
                        editor.updateCutout(cutout.id) { item in
                            if end {
                                item.endX = moved.x
                                item.endY = moved.y
                            } else {
                                item.x = moved.x
                                item.y = moved.y
                            }
                        }
                    }
                    self.dragging = nil
                }
        )
        .onTapGesture { self.chosen = cutout.id }
        .accessibilityLabel(end ? "\(cutout.name), where it ends" : cutout.name)
    }

    // MARK: Controls

    private func controls(for selected: Cutout?) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                if let cutout = selected {
                    SectionLabel(cutout.name)
                    Text("Size \(Int((cutout.scale * 100).rounded()))%")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.mute)
                    HStack(spacing: 6) {
                        Button("Smaller") { editor.updateCutout(cutout.id) { $0.scale = ($0.scale - 0.1) } }
                            .buttonStyle(FlatButtonStyle(fontSize: 13, fill: true))
                        Button("Larger") { editor.updateCutout(cutout.id) { $0.scale = ($0.scale + 0.1) } }
                            .buttonStyle(FlatButtonStyle(fontSize: 13, fill: true))
                    }
                    Button(cutout.flipped ? "Flip back" : "Flip") { editor.updateCutout(cutout.id) { $0.flipped.toggle() } }
                        .buttonStyle(FlatButtonStyle(fontSize: 13, fill: true))
                    HStack(spacing: 6) {
                        Button("Forward") { editor.reorderCutout(cutout.id, by: 1) }
                            .buttonStyle(FlatButtonStyle(fontSize: 13, fill: true))
                        Button("Back") { editor.reorderCutout(cutout.id, by: -1) }
                            .buttonStyle(FlatButtonStyle(fontSize: 13, fill: true))
                    }
                    SectionLabel("During the panel").padding(.top, 4)
                    HStack(spacing: 6) {
                        Button("Stays") { editor.updateCutout(cutout.id) { $0.endX = nil; $0.endY = nil } }
                            .buttonStyle(FlatButtonStyle(kind: cutout.moves ? .plain : .dark, fontSize: 13, fill: true))
                        Button("Slides") {
                            editor.updateCutout(cutout.id) { item in
                                guard !item.moves else { return }
                                // The end mark starts a little to the side, on whichever side has room.
                                item.endX = item.x < 0.6 ? item.x + 0.25 : item.x - 0.25
                                item.endY = item.y
                            }
                        }
                        .buttonStyle(FlatButtonStyle(kind: cutout.moves ? .dark : .plain, fontSize: 13, fill: true))
                    }
                    Text(cutout.moves ? "It moves in a straight line from its place to the dashed copy, over the length of the panel (\(TimeText.short(editor.project.duration(of: editor.currentPanel))))." : "It stays where it is for the whole panel.")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.mute)
                        .fixedSize(horizontal: false, vertical: true)
                    Button("Remove from this panel") {
                        editor.removeCutout(cutout.id)
                        self.chosen = nil
                    }
                    .buttonStyle(FlatButtonStyle(fontSize: 13, fill: true))
                    .padding(.top, 4)
                } else {
                    SectionLabel("Cut-out")
                    Text("Pick a cut-out on the picture or in the list to change its size, turn it round, or make it slide.")
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.mute)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Color.white)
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
