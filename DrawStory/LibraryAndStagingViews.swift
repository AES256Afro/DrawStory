import DrawStoryCore
import PhotosUI
import SwiftUI
import UIKit

/// Drawings and sounds to reuse, and earlier versions of the open frame.
struct LibraryView: View {
    var editor: EditorModel
    @Environment(LibraryModel.self) private var library
    @State private var stampName = ""
    @State private var actionName = ""
    @State private var castName = ""
    @State private var stampToRemove: StampInfo?
    @State private var confirmEmptyTrash = false
    @State private var search = ""

    private let columns = [GridItem(.adaptive(minimum: 150, maximum: 220), spacing: 12, alignment: .top)]

    var body: some View {
        HStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 8) {
                        Text("Library")
                            .font(.brand(20, .bold))
                            .foregroundStyle(Theme.ink)
                        Spacer(minLength: 8)
                        Button("Back to \(editor.libraryReturn.rawValue)") { editor.tab = editor.libraryReturn }
                            .buttonStyle(FlatButtonStyle(kind: .dark, height: 44, fontSize: 15))
                    }
                    // Also while something is typed: removing an item must not hide the field and leave the list filtered.
                    if library.index.stamps.count + library.index.sounds.count > 4 || !search.isEmpty {
                        TextField("Search stamps and sounds by name", text: $search)
                            .autocorrectionDisabled()
                            .fieldBox()
                            .accessibilityLabel("Search stamps and sounds by name")
                    }
                    SectionLabel("Stamps")
                    HStack(spacing: 8) {
                        TextField("Name for a new stamp", text: $stampName)
                            .fieldBox()
                            .accessibilityLabel("Name for a new stamp")
                        Button { saveStamp() } label: { Text("Save as a stamp").fixedSize() }
                            .buttonStyle(FlatButtonStyle(kind: .accent, height: 44, fontSize: 15))
                            .disabled(editor.currentIsEmpty)
                    }
                    Text(editor.currentIsEmpty ? "The open frame (panel \(editor.project.label(forPanelAt: editor.selected)), frame \(editor.selectedFrame + 1)) has no drawing to save." : "Saves the drawing on panel \(editor.project.label(forPanelAt: editor.selected)), frame \(editor.selectedFrame + 1), cut to its edges.")
                        .font(.brand(14))
                        .foregroundStyle(Theme.mute)
                        .fixedSize(horizontal: false, vertical: true)
                    if editor.layers.count > 1 {
                        Button { saveStamp(openLayerOnly: true) } label: { Text("Save only layer \(editor.activeLayer + 1) as a stamp").fixedSize() }
                            .buttonStyle(FlatButtonStyle(height: 44, fontSize: 15))
                            .disabled(editor.openLayerIsEmpty)
                    }
                    Text(editor.layers.count > 1 ? "The frame has \(editor.layers.count) layers. The first button saves all that show as one stamp; this one saves the layer that is open in Draw alone, such as a character or one pose of it, to use in any scene." : "A frame with layers can also save one layer alone: a character, or one pose of it.")
                        .font(.brand(14))
                        .foregroundStyle(Theme.mute)
                        .fixedSize(horizontal: false, vertical: true)
                    if library.index.stamps.isEmpty {
                        Text("No stamps yet. Draw a character or a prop on its own frame, then save it here. A stamp can be placed on any frame of any project, or laid over a panel as a cut-out in Staging.")
                            .font(.brand(15))
                            .foregroundStyle(Theme.mute)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    LazyVGrid(columns: columns, alignment: .leading, spacing: 12) {
                        ForEach(library.index.stamps.filter { matches($0.name) }) { stamp in
                            stampCard(stamp)
                        }
                    }
                    actionsSection
                    castSection
                    SectionLabel("Sounds").padding(.top, 6)
                    if library.index.sounds.isEmpty {
                        Text("No sounds yet. In Play and mix, \"Keep in library\" on a sound puts it here for other projects.")
                            .font(.brand(15))
                            .foregroundStyle(Theme.mute)
                    }
                    ForEach(library.index.sounds.filter { matches($0.name) }) { sound in
                        soundRow(sound)
                    }
                    if !search.trimmingCharacters(in: .whitespaces).isEmpty, !library.index.stamps.contains(where: { matches($0.name) }), !library.index.sounds.contains(where: { matches($0.name) }) {
                        Text(verbatim: "Nothing in the library has \"\(search.trimmingCharacters(in: .whitespaces))\" in its name.")
                            .font(.brand(15))
                            .foregroundStyle(Theme.mute)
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
        .confirmationDialog(editor.trash.count == 1 ? "Empty the trash? The one deleted thing in it cannot be put back afterwards." : "Empty the trash? The \(editor.trash.count) deleted panels, frames and voices in it cannot be put back afterwards.", isPresented: $confirmEmptyTrash, titleVisibility: .visible) {
            Button("Empty the trash", role: .destructive) { editor.emptyTrash() }
            Button("Keep them", role: .cancel) {}
        }
    }

    private func matches(_ name: String) -> Bool {
        let wanted = search.trimmingCharacters(in: .whitespaces)
        return wanted.isEmpty || name.localizedCaseInsensitiveContains(wanted)
    }

    private var panelName: String { "panel \(editor.project.label(forPanelAt: editor.selected))" }

    // MARK: Actions

    @ViewBuilder private var actionsSection: some View {
        let frames = editor.currentPanel.frames.count
        SectionLabel("Actions").padding(.top, 6)
        HStack(spacing: 8) {
            TextField("Name for a new action", text: $actionName)
                .fieldBox()
                .accessibilityLabel("Name for a new action")
            Button {
                guard let kept = editor.keptFrames() else {
                    editor.message = "This panel has no drawing to save."
                    return
                }
                if library.addAction(name: actionName, frames: kept, hold: editor.currentFrame.hold) { actionName = "" }
            } label: { Text("Save the panel's frames as an action").fixedSize() }
                .buttonStyle(FlatButtonStyle(kind: .accent, height: 44, fontSize: 15))
                .disabled(frames < 2)
        }
        Text(frames < 2 ? "An action is a few frames kept under a name: a wave, a nod, a jump. Draw one in Draw as a panel with two or more frames, then save it here. The open panel (\(panelName)) has one frame." : "Saves the \(min(frames, Cutout.mostFrames)) frames of \(panelName) as one action. It can lie over any panel of any project and play there, or its frames can be added to a panel to draw on.")
            .font(.brand(14))
            .foregroundStyle(Theme.mute)
            .fixedSize(horizontal: false, vertical: true)
        LazyVGrid(columns: columns, alignment: .leading, spacing: 12) {
            ForEach(library.index.actions.filter { matches($0.name) }) { action in
                card(picture: library.actionImages[action.id], name: action.name, note: "\(action.frames) pictures") {
                    Button("Lay over \(panelName)") {
                        editor.placeAction(action, from: library.store)
                        editor.tab = .staging
                    }
                    .buttonStyle(FlatButtonStyle(height: 44, fontSize: 14, fill: true))
                    .accessibilityLabel("Lay \(action.name) over \(panelName), where it plays")
                    Button("Add its frames here") {
                        editor.addFrames(of: action, from: library.store)
                        editor.tab = .draw
                    }
                    .buttonStyle(FlatButtonStyle(height: 44, fontSize: 14, fill: true))
                    .accessibilityLabel("Add the frames of \(action.name) to \(panelName)")
                    Button("Remove") { library.removeAction(action.id) }
                        .buttonStyle(FlatButtonStyle(height: 44, fontSize: 14, fill: true))
                        .accessibilityLabel("Remove \(action.name)")
                }
            }
        }
    }

    // MARK: Cast

    @ViewBuilder private var castSection: some View {
        let frames = editor.currentPanel.frames.count
        SectionLabel("Cast").padding(.top, 6)
        HStack(spacing: 8) {
            TextField("Name for a new character", text: $castName)
                .fieldBox()
                .accessibilityLabel("Name for a new character")
            Button {
                guard let kept = editor.keptFrames(most: 3) else {
                    editor.message = "This panel has no drawing to save."
                    return
                }
                if library.addCast(name: castName, frames: kept) { castName = "" }
            } label: { Text("Save the panel as a character").fixedSize() }
                .buttonStyle(FlatButtonStyle(kind: .accent, height: 44, fontSize: 15))
                .disabled(editor.currentPanel.frames.count == 1 && editor.currentIsEmpty)
        }
        Text("A character is drawn once and used in every story. Frame 1 of the open panel is how it looks. Frame 2, when there is one, is the same drawing with the mouth open: it shows while the character's voice is loud. Frame 3 has the eyes shut: it shows for a moment every few seconds. Duplicate frame 1 in Draw to make the other two. \(panelName.prefix(1).uppercased() + panelName.dropFirst()) has \(frames) \(frames == 1 ? "frame" : "frames").")
            .font(.brand(14))
            .foregroundStyle(Theme.mute)
            .fixedSize(horizontal: false, vertical: true)
        LazyVGrid(columns: columns, alignment: .leading, spacing: 12) {
            ForEach(library.index.cast.filter { matches($0.name) }) { member in
                card(picture: library.castImages[member.id], name: member.name, note: [member.hasOpen ? "talks" : nil, member.hasShut ? "blinks" : nil].compactMap { $0 }.joined(separator: ", ")) {
                    Button("Put on \(panelName)") {
                        editor.placeCharacter(member, from: library.store)
                        editor.tab = .staging
                    }
                    .buttonStyle(FlatButtonStyle(height: 44, fontSize: 14, fill: true))
                    // Each of these steps to the next choice: four rows of buttons would not fit a card.
                    Button("Voice: \(member.voiceEffect.label)") { change(member) { $0.voiceEffect = next(after: $0.voiceEffect) } }
                        .buttonStyle(FlatButtonStyle(height: 44, fontSize: 14, fill: true))
                        .accessibilityLabel("Voice of \(member.name): \(member.voiceEffect.label). Tap for the next one")
                    Button("Sound: \(member.voiceSound.label)") { change(member) { $0.voiceSound = next(after: $0.voiceSound) } }
                        .buttonStyle(FlatButtonStyle(height: 44, fontSize: 14, fill: true))
                        .accessibilityLabel("Sound of \(member.name)'s voice: \(member.voiceSound.label). Tap for the next one")
                    Button("Bubble: \(member.bubbleColor.label)") { change(member) { $0.bubbleColor = next(after: $0.bubbleColor) } }
                        .buttonStyle(FlatButtonStyle(height: 44, fontSize: 14, fill: true))
                        .accessibilityLabel("Bubble color of \(member.name): \(member.bubbleColor.label). Tap for the next one")
                    Button("Letters: \(member.bubbleFont.label)") { change(member) { $0.bubbleFont = next(after: $0.bubbleFont) } }
                        .buttonStyle(FlatButtonStyle(height: 44, fontSize: 14, fill: true))
                        .accessibilityLabel("Lettering of \(member.name): \(member.bubbleFont.label). Tap for the next one")
                    Button("Remove") { library.removeCast(member.id) }
                        .buttonStyle(FlatButtonStyle(height: 44, fontSize: 14, fill: true))
                        .accessibilityLabel("Remove \(member.name)")
                }
            }
        }
    }

    private func change(_ member: CastMember, _ change: (inout CastMember) -> Void) {
        var changed = member
        change(&changed)
        library.updateCast(changed)
    }

    private func next<T: CaseIterable & Equatable>(after value: T) -> T {
        let all = Array(T.allCases)
        guard let at = all.firstIndex(of: value) else { return value }
        return all[(at + 1) % all.count]
    }

    private func card<Buttons: View>(picture: UIImage?, name: String, note: String, @ViewBuilder buttons: () -> Buttons) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ZStack {
                Color.white
                if let picture {
                    Image(uiImage: picture).resizable().scaledToFit().padding(8)
                }
            }
            .frame(height: 110)
            Divider()
            VStack(alignment: .leading, spacing: 6) {
                Text(name)
                    .font(.brand(15, .semibold))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                if !note.isEmpty {
                    Text(note)
                        .font(.brand(13))
                        .foregroundStyle(Theme.mute)
                }
                buttons()
            }
            .padding(8)
        }
        .background(Color.white)
        .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Theme.line, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 4))
    }

    private func saveStamp(openLayerOnly: Bool = false) {
        guard let stamp = editor.stampOfCurrentDrawing(openLayerOnly: openLayerOnly) else {
            editor.message = openLayerOnly ? "This layer has no drawing to save." : "This frame has no drawing to save."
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
                    .font(.brand(15, .semibold))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                if library.hasStrokes(stamp.id) {
                    Button("Place on frame") {
                        if let data = library.stampDrawing(stamp.id) {
                            editor.placeStamp(drawingData: data)
                            editor.choose(.select)
                            editor.tab = .draw
                        }
                    }
                    .buttonStyle(FlatButtonStyle(height: 44, fontSize: 14, fill: true))
                    .accessibilityLabel("Place \(stamp.name) on this frame")
                } else {
                    Text("A picture. Add it to a panel under Text and bubbles.")
                        .font(.brand(13))
                        .foregroundStyle(Theme.mute)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(minHeight: 44, alignment: .leading)
                }
                Button("Remove") { stampToRemove = stamp }
                    .buttonStyle(FlatButtonStyle(height: 44, fontSize: 14, fill: true))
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
                .font(.brand(15, .semibold))
                .foregroundStyle(Theme.ink)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button(editor.playback.isPlaying ? "Stop" : "Play") { editor.playSound(file: library.store.soundURL(sound.id)) }
                .buttonStyle(FlatButtonStyle(height: 44, fontSize: 14))
                .accessibilityLabel("Play \(sound.name)")
            Button("Add to panel \(editor.project.label(forPanelAt: editor.selected))") {
                editor.useLibrarySound(sound, file: library.store.soundURL(sound.id), asMusic: false)
            }
            .buttonStyle(FlatButtonStyle(height: 44, fontSize: 14))
            Button("Use as music") {
                editor.useLibrarySound(sound, file: library.store.soundURL(sound.id), asMusic: true)
            }
            .buttonStyle(FlatButtonStyle(height: 44, fontSize: 14))
            Button("Remove") { library.removeSound(sound.id) }
                .buttonStyle(FlatButtonStyle(height: 44, fontSize: 14))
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
                Text("Panel \(editor.project.label(forPanelAt: editor.selected)), frame \(editor.selectedFrame + 1). A version is kept each time you leave the frame after changing it, up to 10.")
                    .font(.brand(14))
                    .foregroundStyle(Theme.mute)
                    .fixedSize(horizontal: false, vertical: true)
                if snapshots.isEmpty {
                    Text("None yet.")
                        .font(.brand(15))
                        .foregroundStyle(Theme.mute)
                }
                ForEach(snapshots) { snapshot in
                    HStack(spacing: 8) {
                        Text(snapshot.date.formatted(date: .abbreviated, time: .standard))
                            .font(.brand(15))
                            .foregroundStyle(Theme.ink)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Button("Restore") {
                            editor.restore(snapshot)
                            editor.tab = .draw
                        }
                        .buttonStyle(FlatButtonStyle(height: 44, fontSize: 14))
                    }
                    .padding(8)
                    .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Theme.line, lineWidth: 1))
                }
                SectionLabel("Trash").padding(.top, 10)
                Text("Deleted panels, frames and voices of this project. The newest 20 are kept, for 30 days.")
                    .font(.brand(14))
                    .foregroundStyle(Theme.mute)
                    .fixedSize(horizontal: false, vertical: true)
                if editor.trash.isEmpty {
                    Text("Empty.")
                        .font(.brand(15))
                        .foregroundStyle(Theme.mute)
                }
                ForEach(editor.trash) { entry in
                    HStack(spacing: 8) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(entry.label)
                                .font(.brand(15, .semibold))
                                .foregroundStyle(Theme.ink)
                                .fixedSize(horizontal: false, vertical: true)
                            Text("Deleted \(entry.date.formatted(date: .abbreviated, time: .shortened))")
                                .font(.brand(14))
                                .foregroundStyle(Theme.mute)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        Button("Put back") {
                            let kind = entry.kind
                            editor.putBack(entry)
                            editor.tab = kind == .frame ? .draw : kind == .voice ? .quick : .storyboard
                        }
                        .buttonStyle(FlatButtonStyle(height: 44, fontSize: 14))
                        .accessibilityLabel("Put back \(entry.label)")
                    }
                    .padding(8)
                    .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Theme.line, lineWidth: 1))
                }
                if !editor.trash.isEmpty {
                    Button("Empty the trash") { confirmEmptyTrash = true }
                        .buttonStyle(FlatButtonStyle(height: 44, fontSize: 14, fill: true))
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Color.white)
    }
}

/// A cut-out (or its end mark), or a bubble (or its tail's point, with `end`), under a finger: which one, and
/// where it is now as fractions of the picture.
private struct Drag: Equatable {
    var id: UUID
    var end: Bool
    var x: Double
    var y: Double
}

private struct Sizing: Equatable {
    var id: UUID
    var factor: Double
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

/// Stamps laid over a panel like paper cut-outs (drag to place, and optionally a second place to slide to), and
/// text and speech bubbles on top of them.
struct StagingView: View {
    var editor: EditorModel
    @Environment(LibraryModel.self) private var library
    @State private var chosen: UUID?
    @State private var preview: PreviewItem?
    @State private var makingPreview = false
    /// Where a cut-out or its end mark is while a finger drags it, before the move is saved.
    @State private var dragging: Drag?
    /// A bubble while its corner handle is under a finger: which one, and how many times its saved size it is now.
    @State private var sizing: Sizing?
    @State private var panelPicture: UIImage?
    /// The cut-out a second picture is being picked for.
    @State private var pickingOpenFor: UUID?
    /// True while the list of typefaces is open in a bubble's controls.
    @State private var pickingFont = false
    @State private var pickedPhoto: PhotosPickerItem?
    @State private var pickingFile = false
    /// The cut-out whose picture was just kept in the library, to say so next to the button.
    @State private var keptInLibrary: UUID?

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
            if let bubble = editor.currentPanel.bubbles.first(where: { $0.id == chosen }) {
                controls(for: bubble)
            } else {
                controls(for: editor.currentPanel.cutouts.first { $0.id == chosen })
            }
        }
        .fullScreenCover(item: $preview) { item in
            PreviewPlayer(url: item.url)
        }
    }

    private func center(chosen: UUID?, dragging: Drag?) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text("Staging: panel \(editor.project.label(forPanelAt: editor.selected))")
                    .font(.brand(20, .bold))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Spacer(minLength: 8)
                Button { play() } label: { Text(makingPreview ? "Preparing" : "Play panel").fixedSize() }
                    .buttonStyle(FlatButtonStyle(height: 44, fontSize: 15))
                    .disabled(makingPreview)
                Button { editor.tab = editor.stagingReturn } label: { Text(editor.stagingReturn == .storyboard ? "Back to panels" : "Back to \(editor.stagingReturn.rawValue)").fixedSize() }
                    .buttonStyle(FlatButtonStyle(kind: .dark, height: 44, fontSize: 15))
            }
            stage(chosen: chosen, dragging: dragging)
            Text("Drag a cut-out or a bubble to place it. When a cut-out slides, drag the dashed copy to where it ends up. Drag a bubble's round handle to aim its tail and its square handle to change its size. Cut-outs sit on top of the drawing, text and bubbles on top of the cut-outs.")
                .font(.brand(14))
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
                if editor.currentPanel.cutouts.isEmpty && editor.currentPanel.bubbles.isEmpty {
                    Text("Nothing yet.")
                        .font(.brand(15))
                        .foregroundStyle(Theme.mute)
                }
                ForEach(editor.currentPanel.cutouts) { cutout in
                    Button { self.chosen = cutout.id } label: {
                        HStack {
                            Text(cutout.name)
                                .font(.brand(15, .semibold))
                                .foregroundStyle(Theme.ink)
                                .lineLimit(1)
                            Spacer(minLength: 4)
                            Text(cutout.extraFrames > 0 ? "action" : cutout.member != nil ? "character" : cutout.moves ? "slides" : cutout.wiggle != .none ? cutout.wiggle.label.lowercased() + "s" : "still")
                                .font(.brand(14))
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
                ForEach(editor.currentPanel.bubbles) { bubble in
                    Button { self.chosen = bubble.id } label: {
                        HStack {
                            Text(bubble.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "No words yet" : bubble.text)
                                .font(.brand(15, .semibold))
                                .foregroundStyle(Theme.ink)
                                .lineLimit(1)
                            Spacer(minLength: 4)
                            Text(Self.shortName(bubble.style).lowercased())
                                .font(.brand(14))
                                .foregroundStyle(Theme.mute)
                        }
                        .padding(.horizontal, 10)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(bubble.id == chosen ? Theme.ground : Color.white)
                        .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(bubble.id == chosen ? Theme.ink : Theme.line, lineWidth: 1))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                SectionLabel("Add words").padding(.top, 6)
                // Every kind is here, so nobody has to add a speech bubble first to find the others.
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
                    ForEach([BubbleStyle.speech, .thought, .shout, .whisper, .box, .plain], id: \.self) { style in
                        Button { self.chosen = editor.addBubble(style) } label: { Text(style == .speech ? "Speech" : style == .thought ? "Thought" : style.label).fixedSize() }
                            .buttonStyle(FlatButtonStyle(height: 44, fontSize: 15, fill: true))
                            .accessibilityLabel("Add: \(style.label)")
                    }
                }
                if !editor.currentPanel.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Button { self.chosen = editor.putLineInBubble(cast: library.index.cast) } label: { Text("Line in a bubble") }
                        .buttonStyle(FlatButtonStyle(height: 44, fontSize: 15, fill: true))
                        .accessibilityLabel("Put this panel's text in a bubble, with its tail on the character who says it")
                }
                SectionLabel("Add a word that jumps out").padding(.top, 6)
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
                    ForEach(["POW!", "BANG!", "ZAP!", "WHAM!"], id: \.self) { word in
                        Button { self.chosen = editor.addImpactWord(word) } label: { Text(word).fixedSize() }
                            .buttonStyle(FlatButtonStyle(height: 44, fontSize: 15, fill: true))
                            .accessibilityLabel("Add the word \(word), which jumps out when it comes into view")
                    }
                }
                SectionLabel("Add a picture").padding(.top, 6)
                // Two across: three across are wider than the column at this type size.
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
                    Button { pastePicture() } label: { Text("Paste").fixedSize() }
                        .buttonStyle(FlatButtonStyle(height: 44, fontSize: 15, fill: true))
                        .keyboardShortcut("v", modifiers: .command)
                        .accessibilityLabel("Paste a picture from the clipboard")
                    PhotosPicker(selection: $pickedPhoto, matching: .images) { Text("Photos").fixedSize() }
                        .buttonStyle(FlatButtonStyle(height: 44, fontSize: 15, fill: true))
                        .accessibilityLabel("Choose a picture from Photos")
                    Button { pickingFile = true } label: { Text("File").fixedSize() }
                        .buttonStyle(FlatButtonStyle(height: 44, fontSize: 15, fill: true))
                        .accessibilityLabel("Choose a picture file")
                }
                .onChange(of: pickedPhoto) { _, picked in
                    guard let picked else { return }
                    Task {
                        if let data = try? await picked.loadTransferable(type: Data.self), let image = UIImage(data: data) {
                            self.chosen = editor.addPictureCutout(image, name: "Picture")
                        } else {
                            editor.message = "That picture could not be read."
                        }
                        pickedPhoto = nil
                    }
                }
                .fileImporter(isPresented: $pickingFile, allowedContentTypes: [.image]) { result in
                    guard case .success(let url) = result else { return }
                    let allowed = url.startAccessingSecurityScopedResource()
                    defer { if allowed { url.stopAccessingSecurityScopedResource() } }
                    if let data = try? Data(contentsOf: url), let image = UIImage(data: data) {
                        self.chosen = editor.addPictureCutout(image, name: url.deletingPathExtension().lastPathComponent)
                    } else {
                        editor.message = "That file could not be read as a picture."
                    }
                }
                Text("A copied picture (Command V with a keyboard), one from Photos, or a PNG, JPEG or GIF file. It lies over the panel as a piece you can move and size. A PNG keeps its see-through parts.")
                    .font(.brand(14))
                    .foregroundStyle(Theme.mute)
                    .fixedSize(horizontal: false, vertical: true)
                if !library.index.cast.isEmpty {
                    SectionLabel("Add a character").padding(.top, 6)
                    ForEach(library.index.cast) { member in
                        libraryRow(picture: library.castImages[member.id], name: member.name) {
                            editor.placeCharacter(member, from: library.store)
                            self.chosen = editor.currentPanel.cutouts.last?.id
                        }
                        .accessibilityLabel("Put \(member.name) on this panel")
                    }
                }
                if !library.index.actions.isEmpty {
                    SectionLabel("Add an action").padding(.top, 6)
                    ForEach(library.index.actions) { action in
                        libraryRow(picture: library.actionImages[action.id], name: action.name) {
                            editor.placeAction(action, from: library.store)
                            self.chosen = editor.currentPanel.cutouts.last?.id
                        }
                        .accessibilityLabel("Lay the action \(action.name) over this panel")
                    }
                }
                SectionLabel("Add from the library").padding(.top, 6)
                if library.index.stamps.isEmpty {
                    Text("The library has no stamps. Save a drawing as a stamp first: Draw, Stamps and history.")
                        .font(.brand(14))
                        .foregroundStyle(Theme.mute)
                        .fixedSize(horizontal: false, vertical: true)
                    Button("Open the library") { editor.openLibrary(from: .staging) }
                        .buttonStyle(FlatButtonStyle(height: 44, fontSize: 15, fill: true))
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
                                .font(.brand(15, .semibold))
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

    private func libraryRow(picture: UIImage?, name: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                ZStack {
                    Color.white
                    if let picture {
                        Image(uiImage: picture).resizable().scaledToFit().padding(3)
                    }
                }
                .frame(width: 44, height: 44)
                .overlay(Rectangle().strokeBorder(Theme.line, lineWidth: 1))
                Text(name)
                    .font(.brand(15, .semibold))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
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
                // The part of the picture a close shot shows, so a shot chosen here can be seen here.
                if editor.currentPanel.motion.usesClosePart {
                    GeometryReader { geo in
                        let part = editor.currentPanel.closeRect
                        Rectangle()
                            .strokeBorder(Theme.accent, style: StrokeStyle(lineWidth: 2, dash: [8, 5]))
                            .frame(width: part.width * geo.size.width, height: part.height * geo.size.height)
                            .position(x: part.midX * geo.size.width, y: part.midY * geo.size.height)
                    }
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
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
            .overlay {
                let shown = bubbles(dragging: dragging)
                if let words = BubbleLayout.overlay(bubbles: shown, width: editor.project.width, height: editor.project.height) {
                    Image(uiImage: UIImage(cgImage: words))
                        .resizable()
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .overlay {
                let shown = bubbles(dragging: dragging)
                GeometryReader { geo in
                    ForEach(shown) { bubble in
                        handle(bubble, size: geo.size, chosen: chosen)
                    }
                    if let bubble = shown.first(where: { $0.id == chosen }) {
                        sizeHandle(bubble, size: geo.size)
                        if Self.hasTail(bubble.style) {
                            tailHandle(bubble, size: geo.size)
                        }
                    }
                }
            }
            .overlay {
                if editor.videoShape.cutsPicture {
                    TallGuide(share: Double(editor.exportSize.width) / Double(editor.project.width))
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
                .strokeBorder(isChosen ? Theme.attention : Color.clear, style: StrokeStyle(lineWidth: 2, dash: end ? [6, 5] : []))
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

    /// Lays the picture on the clipboard over the panel. The system asks the person to allow the paste.
    private func pastePicture() {
        guard UIPasteboard.general.hasImages, let image = UIPasteboard.general.image else {
            editor.message = "There is no picture on the clipboard. Copy one first, in Photos, Safari or Files."
            return
        }
        self.chosen = editor.addPictureCutout(image, name: "Pasted picture")
    }

    // MARK: Bubbles

    /// The panel's bubbles as they are while one of them, or its tail, is under a finger.
    private func bubbles(dragging: Drag?) -> [Bubble] {
        editor.currentPanel.bubbles.map { bubble in
            if let sizing, sizing.id == bubble.id {
                return Self.sized(bubble, by: sizing.factor)
            }
            guard let dragging, dragging.id == bubble.id else { return bubble }
            var moved = bubble
            if dragging.end {
                moved.tailX = dragging.x
                moved.tailY = dragging.y
            } else {
                // The tail's point travels with the bubble, so moving a bubble does not stretch its tail.
                moved.tailX += dragging.x - bubble.x
                moved.tailY += dragging.y - bubble.y
                moved.x = dragging.x
                moved.y = dragging.y
            }
            return moved
        }
    }

    /// The area of a bubble's body that takes the finger. The picture of the bubble itself is drawn underneath.
    private func handle(_ bubble: Bubble, size: CGSize, chosen: UUID?) -> some View {
        let pixels = BubbleLayout.bodyRect(of: bubble, width: editor.project.width, height: editor.project.height)
        let scale = size.width / editor.canvasSize.width
        let saved = editor.currentPanel.bubbles.first { $0.id == bubble.id } ?? bubble
        return Rectangle()
            .strokeBorder(bubble.id == chosen ? Theme.attention : Color.clear, lineWidth: 2)
            .frame(width: max(44, pixels.width * scale), height: max(44, pixels.height * scale))
            .contentShape(Rectangle())
            .rotationEffect(.degrees(bubble.tilt))
            .position(x: pixels.midX * scale, y: pixels.midY * scale)
            .gesture(
                DragGesture(minimumDistance: 2)
                    .onChanged { value in
                        self.chosen = bubble.id
                        self.dragging = Drag(id: bubble.id, end: false, x: min(max(saved.x + value.translation.width / size.width, 0), 1), y: min(max(saved.y + value.translation.height / size.height, 0), 1))
                    }
                    .onEnded { _ in
                        if let moved = self.dragging {
                            editor.updateBubble(bubble.id) { item in
                                item.tailX += moved.x - item.x
                                item.tailY += moved.y - item.y
                                item.x = moved.x
                                item.y = moved.y
                            }
                        }
                        self.dragging = nil
                    }
            )
            .onTapGesture { self.chosen = bubble.id }
            .accessibilityLabel(bubble.text.isEmpty ? bubble.style.label : "\(bubble.style.label): \(bubble.text)")
    }

    /// A bubble with its letters and its lines made larger or smaller together, so it keeps its shape.
    private static func sized(_ bubble: Bubble, by factor: Double) -> Bubble {
        var sized = bubble
        // The same limits the editor keeps, applied to both, so the lines do not go on growing once the letters stop.
        let allowed = min(max(factor, 0.02 / bubble.size, 0.12 / bubble.width), 0.4 / bubble.size, 0.9 / bubble.width)
        sized.size = bubble.size * allowed
        sized.width = bubble.width * allowed
        return sized
    }

    /// The square handle on the lower right corner of the chosen bubble. Dragging it away from the middle makes
    /// the bubble larger, toward the middle smaller.
    private func sizeHandle(_ bubble: Bubble, size: CGSize) -> some View {
        let pixels = BubbleLayout.bodyRect(of: bubble, width: editor.project.width, height: editor.project.height)
        let scale = size.width / editor.canvasSize.width
        let saved = editor.currentPanel.bubbles.first { $0.id == bubble.id } ?? bubble
        let savedPixels = BubbleLayout.bodyRect(of: saved, width: editor.project.width, height: editor.project.height)
        let corner = Self.corner(of: pixels, tilt: bubble.tilt, scale: scale)
        let savedCorner = Self.corner(of: savedPixels, tilt: saved.tilt, scale: scale)
        let center = CGPoint(x: savedPixels.midX * scale, y: savedPixels.midY * scale)
        return Rectangle()
            .fill(Color.white)
            .overlay(Rectangle().strokeBorder(Theme.ink, lineWidth: 2))
            .frame(width: 16, height: 16)
            // A finger needs more than the square to land on.
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
            .position(corner)
            .gesture(
                DragGesture(minimumDistance: 1)
                    .onChanged { value in
                        let start = hypot(savedCorner.x - center.x, savedCorner.y - center.y)
                        let now = hypot(savedCorner.x + value.translation.width - center.x, savedCorner.y + value.translation.height - center.y)
                        guard start > 1 else { return }
                        self.sizing = Sizing(id: bubble.id, factor: now / start)
                    }
                    .onEnded { _ in
                        if let sizing = self.sizing {
                            editor.updateBubble(bubble.id) { item in
                                item = Self.sized(item, by: sizing.factor)
                            }
                        }
                        self.sizing = nil
                    }
            )
            .accessibilityLabel("Size of the bubble")
            .accessibilityHint("Drag away from the middle to make it larger")
    }

    /// Where a body's lower right corner is on screen once the bubble is tilted about its middle.
    private static func corner(of pixels: CGRect, tilt: Double, scale: CGFloat) -> CGPoint {
        let angle = tilt * .pi / 180
        let dx = pixels.width / 2 * scale
        let dy = pixels.height / 2 * scale
        return CGPoint(x: pixels.midX * scale + dx * cos(angle) - dy * sin(angle), y: pixels.midY * scale + dx * sin(angle) + dy * cos(angle))
    }

    private static func colorHint(_ color: BubbleColor) -> String {
        switch color {
        case .paper: return "White bubble, dark letters"
        case .yellow: return "Yellow bubble, dark letters"
        case .night: return "Dark bubble, white letters"
        case .clear: return "No fill, the drawing shows through"
        }
    }

    /// The round handle at the point a speech bubble's tail aims at.
    private func tailHandle(_ bubble: Bubble, size: CGSize) -> some View {
        let saved = editor.currentPanel.bubbles.first { $0.id == bubble.id } ?? bubble
        return Circle()
            .fill(Theme.accent)
            .overlay(Circle().strokeBorder(Theme.ink, lineWidth: 2))
            .frame(width: 22, height: 22)
            // A finger needs more than the dot to land on.
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
            .position(x: bubble.tailX * size.width, y: bubble.tailY * size.height)
            .gesture(
                DragGesture(minimumDistance: 1)
                    .onChanged { value in
                        self.dragging = Drag(id: bubble.id, end: true, x: min(max(saved.tailX + value.translation.width / size.width, 0), 1), y: min(max(saved.tailY + value.translation.height / size.height, 0), 1))
                    }
                    .onEnded { _ in
                        if let moved = self.dragging {
                            editor.updateBubble(bubble.id) { item in
                                item.tailX = moved.x
                                item.tailY = moved.y
                            }
                        }
                        self.dragging = nil
                    }
            )
            .accessibilityLabel("Where the tail points")
    }

    private func controls(for bubble: Bubble) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                SectionLabel(bubble.style.label)
                TextField("What it says", text: Binding(get: { bubble.text }, set: { text in editor.updateBubble(bubble.id) { $0.text = text } }), axis: .vertical)
                    .lineLimit(2...5)
                    .padding(.vertical, 8)
                    .fieldBox()
                    .accessibilityLabel("What it says")
                SectionLabel("Kind").padding(.top, 4)
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
                    ForEach(BubbleStyle.allCases, id: \.self) { style in
                        Button { editor.updateBubble(bubble.id) { $0.style = style } } label: { Text(Self.shortName(style)).fixedSize() }
                            .buttonStyle(FlatButtonStyle(kind: bubble.style == style ? .dark : .plain, fontSize: 15, fill: true))
                            .accessibilityLabel(style.label)
                    }
                }
                if Self.hasTail(bubble.style) {
                    Button {
                        editor.updateBubble(bubble.id) { item in
                            item.flipped.toggle()
                            // The tail's point goes to the other side with the outline, and a tilt leans the other
                            // way, so the bubble turns as a whole, as in a mirror.
                            item.tailX = 2 * item.x - item.tailX
                            item.tilt = -item.tilt
                        }
                    } label: { Text(bubble.flipped ? "Flip back" : "Flip left to right").fixedSize() }
                        .buttonStyle(FlatButtonStyle(fontSize: 15, fill: true))
                }
                SectionLabel(bubble.style == .plain ? "Letters are" : "Colors").padding(.top, 4)
                if bubble.style == .plain {
                    // Words on their own have no body to fill: the choice is dark letters or light ones.
                    HStack(spacing: 6) {
                        Button("Dark") { editor.updateBubble(bubble.id) { $0.color = .paper } }
                            .buttonStyle(FlatButtonStyle(kind: bubble.color != .night ? .dark : .plain, fontSize: 15, fill: true))
                            .accessibilityLabel("Dark letters")
                        Button("Light") { editor.updateBubble(bubble.id) { $0.color = .night } }
                            .buttonStyle(FlatButtonStyle(kind: bubble.color == .night ? .dark : .plain, fontSize: 15, fill: true))
                            .accessibilityLabel("Light letters, for a dark picture")
                    }
                } else {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
                        ForEach(BubbleColor.allCases, id: \.self) { color in
                            Button { editor.updateBubble(bubble.id) { $0.color = color } } label: { Text(color.label).fixedSize() }
                                .buttonStyle(FlatButtonStyle(kind: bubble.color == color ? .dark : .plain, fontSize: 15, fill: true))
                                .accessibilityLabel(Self.colorHint(color))
                        }
                    }
                }
                SectionLabel("Tilt").padding(.top, 4)
                HStack(spacing: 6) {
                    Button("Left") { editor.updateBubble(bubble.id) { $0.tilt -= 5 } }
                        .buttonStyle(FlatButtonStyle(fontSize: 15, fill: true))
                        .disabled(bubble.tilt <= -45)
                        .accessibilityLabel("Tilt to the left")
                    Button("Right") { editor.updateBubble(bubble.id) { $0.tilt += 5 } }
                        .buttonStyle(FlatButtonStyle(fontSize: 15, fill: true))
                        .disabled(bubble.tilt >= 45)
                        .accessibilityLabel("Tilt to the right")
                }
                if bubble.tilt != 0 {
                    Button { editor.updateBubble(bubble.id) { $0.tilt = 0 } } label: {
                        Text(verbatim: "Straight again (\(Int(abs(bubble.tilt).rounded()))° \(bubble.tilt > 0 ? "right" : "left"))").fixedSize()
                    }
                    .buttonStyle(FlatButtonStyle(fontSize: 15, fill: true))
                    .accessibilityLabel("Make it straight again")
                }
                SectionLabel("Typeface").padding(.top, 4)
                Button { pickingFont.toggle() } label: {
                    HStack(spacing: 6) {
                        Text(bubble.font.label)
                            .font(Self.face(bubble.font, size: 16))
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        Text(pickingFont ? "Close" : "Change")
                            .font(.brand(14))
                    }
                    .foregroundStyle(Theme.ink)
                    .padding(.horizontal, 10)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(Color.white)
                    .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Theme.lineStrong, lineWidth: 1))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Typeface: \(bubble.font.label). \(pickingFont ? "Close the list" : "Change it")")
                if pickingFont {
                    ForEach(BubbleFont.Group.allCases, id: \.self) { group in
                        Text(group.label)
                            .font(.brand(13, .semibold))
                            .foregroundStyle(Theme.mute)
                            .padding(.top, 2)
                        ForEach(BubbleFont.allCases.filter { $0.group == group }, id: \.self) { font in
                            Button {
                                editor.updateBubble(bubble.id) { $0.font = font }
                                pickingFont = false
                            } label: {
                                Text(font.label)
                                    .font(Self.face(font, size: 17))
                                    .foregroundStyle(Theme.ink)
                                    .lineLimit(1)
                                    .padding(.horizontal, 10)
                                    .frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
                                    .background(bubble.font == font ? Theme.ground : Color.white)
                                    .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(bubble.font == font ? Theme.ink : Theme.line, lineWidth: 1))
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                CheckBox(isOn: bubble.capitals, label: "All capitals, as comics are lettered") {
                    editor.updateBubble(bubble.id) { $0.capitals.toggle() }
                }
                SectionLabel("Letters").padding(.top, 4)
                // A share of the size each time, so the steps stay useful from tiny notes to a shout across the page.
                HStack(spacing: 6) {
                    Button("Smaller") { editor.updateBubble(bubble.id) { $0.size /= 1.15 } }
                        .buttonStyle(FlatButtonStyle(fontSize: 15, fill: true))
                        .disabled(bubble.size <= 0.02)
                    Button("Larger") { editor.updateBubble(bubble.id) { $0.size *= 1.15 } }
                        .buttonStyle(FlatButtonStyle(fontSize: 15, fill: true))
                        .disabled(bubble.size >= 0.4)
                }
                SectionLabel("Lines").padding(.top, 4)
                HStack(spacing: 6) {
                    Button { editor.updateBubble(bubble.id) { $0.width -= 0.04 } } label: { Text("Shorter").fixedSize() }
                        .buttonStyle(FlatButtonStyle(fontSize: 15, fill: true))
                        .accessibilityLabel("Shorter lines")
                    Button { editor.updateBubble(bubble.id) { $0.width += 0.04 } } label: { Text("Longer").fixedSize() }
                        .buttonStyle(FlatButtonStyle(fontSize: 15, fill: true))
                        .accessibilityLabel("Longer lines")
                }
                if bubble.style != .plain {
                    SectionLabel("Bubble around the words").padding(.top, 4)
                    HStack(spacing: 6) {
                        Button { editor.updateBubble(bubble.id) { $0.bodyWidth -= 0.15 } } label: { Text("Narrower").fixedSize() }
                            .buttonStyle(FlatButtonStyle(fontSize: 15, fill: true))
                            .disabled(bubble.bodyWidth <= 1)
                        Button { editor.updateBubble(bubble.id) { $0.bodyWidth += 0.15 } } label: { Text("Wider").fixedSize() }
                            .buttonStyle(FlatButtonStyle(fontSize: 15, fill: true))
                            .disabled(bubble.bodyWidth >= 4)
                    }
                    HStack(spacing: 6) {
                        Button { editor.updateBubble(bubble.id) { $0.bodyHeight -= 0.15 } } label: { Text("Lower").fixedSize() }
                            .buttonStyle(FlatButtonStyle(fontSize: 15, fill: true))
                            .disabled(bubble.bodyHeight <= 1)
                        Button { editor.updateBubble(bubble.id) { $0.bodyHeight += 0.15 } } label: { Text("Taller").fixedSize() }
                            .buttonStyle(FlatButtonStyle(fontSize: 15, fill: true))
                            .disabled(bubble.bodyHeight >= 4)
                    }
                    Text("At its smallest the bubble fits the words.")
                        .font(.brand(14))
                        .foregroundStyle(Theme.mute)
                }
                CheckBox(isOn: bubble.pops, label: "Jumps out when it appears") {
                    editor.updateBubble(bubble.id) { $0.pops.toggle() }
                }
                SectionLabel("When it shows").padding(.top, 4)
                Text(verbatim: showing(bubble))
                    .font(.brand(14))
                    .foregroundStyle(Theme.mute)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 6) {
                    Button { editor.updateBubble(bubble.id) { $0.start -= 0.25 } } label: { Text("Earlier").fixedSize() }
                        .buttonStyle(FlatButtonStyle(fontSize: 15, fill: true))
                        .disabled(bubble.start <= 0)
                    Button { editor.updateBubble(bubble.id) { $0.start += 0.25 } } label: { Text("Later").fixedSize() }
                        .buttonStyle(FlatButtonStyle(fontSize: 15, fill: true))
                }
                HStack(spacing: 6) {
                    Button { editor.updateBubble(bubble.id) { $0.duration = ($0.duration ?? 1.25) - 0.25 } } label: { Text("Shorter").fixedSize() }
                        .buttonStyle(FlatButtonStyle(fontSize: 15, fill: true))
                    Button { editor.updateBubble(bubble.id) { $0.duration = ($0.duration ?? 0.75) + 0.25 } } label: { Text("Longer").fixedSize() }
                        .buttonStyle(FlatButtonStyle(fontSize: 15, fill: true))
                }
                Button { editor.updateBubble(bubble.id) { $0.duration = nil } } label: { Text("Stay to the end of the panel").fixedSize() }
                    .buttonStyle(FlatButtonStyle(kind: bubble.duration == nil ? .dark : .plain, fontSize: 15, fill: true))
                Text(Self.hint(bubble.style))
                    .font(.brand(14))
                    .foregroundStyle(Theme.mute)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Remove from this panel") {
                    editor.removeBubble(bubble.id)
                    self.chosen = nil
                }
                .buttonStyle(FlatButtonStyle(fontSize: 15, fill: true))
                .padding(.top, 4)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Color.white)
    }

    private static func hasTail(_ style: BubbleStyle) -> Bool {
        style != .plain && style != .box
    }

    /// A kind's name short enough for a button in the narrow column.
    private static func shortName(_ style: BubbleStyle) -> String {
        switch style {
        case .plain: return "Text only"
        case .speech: return "Speech"
        case .thought: return "Thought"
        case .shout: return "Shout"
        case .whisper: return "Whisper"
        case .box: return "Box"
        }
    }

    private static func hint(_ style: BubbleStyle) -> String {
        switch style {
        case .plain: return "Drag the words to move them. They get a white edge so they read on any picture."
        case .box: return "Drag the box to move it. A box has no tail: it is for the storyteller's words, such as \"Later that day\"."
        case .thought: return "Drag the bubble to move it. Drag the round handle to the head of whoever is thinking: small circles lead there."
        case .speech, .shout, .whisper: return "Drag the bubble to move it. Drag the round handle to the mouth of whoever is talking; with the handle inside the bubble there is no tail."
        }
    }

    /// A typeface's name written in that typeface.
    private static func face(_ font: BubbleFont, size: CGFloat) -> Font {
        font.fontName.map { Font.custom($0, fixedSize: size) } ?? .brand(size, .semibold)
    }

    /// When a bubble is on screen, in words. Here on the page it always shows, so it can be placed.
    private func showing(_ bubble: Bubble) -> String {
        let length = editor.project.duration(of: editor.currentPanel)
        let from = String(format: "%.2f", bubble.start)
        var text: String
        if let duration = bubble.duration {
            text = "In the video it shows from \(from) s for \(String(format: "%.2f", duration)) s."
        } else {
            text = bubble.start <= 0 ? "In the video it shows for the whole panel." : "In the video it shows from \(from) s to the end of the panel."
        }
        if bubble.start >= length {
            text += " The panel is only \(String(format: "%.2f", length)) s long, so it never shows."
        }
        return text + " A picture of the panel always has it."
    }

    // MARK: Controls

    private func controls(for selected: Cutout?) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                if let cutout = selected {
                    SectionLabel(cutout.name)
                    Text("Size \(Int((cutout.scale * 100).rounded()))%")
                        .font(.brand(14))
                        .foregroundStyle(Theme.mute)
                    HStack(spacing: 6) {
                        Button("Smaller") { editor.updateCutout(cutout.id) { $0.scale = ($0.scale - 0.1) } }
                            .buttonStyle(FlatButtonStyle(fontSize: 15, fill: true))
                        Button("Larger") { editor.updateCutout(cutout.id) { $0.scale = ($0.scale + 0.1) } }
                            .buttonStyle(FlatButtonStyle(fontSize: 15, fill: true))
                    }
                    Button(cutout.flipped ? "Flip back" : "Flip") { editor.updateCutout(cutout.id) { $0.flipped.toggle() } }
                        .buttonStyle(FlatButtonStyle(fontSize: 15, fill: true))
                    HStack(spacing: 6) {
                        Button("Forward") { editor.reorderCutout(cutout.id, by: 1) }
                            .buttonStyle(FlatButtonStyle(fontSize: 15, fill: true))
                        Button("Back") { editor.reorderCutout(cutout.id, by: -1) }
                            .buttonStyle(FlatButtonStyle(fontSize: 15, fill: true))
                    }
                    lively(cutout)
                    SectionLabel("During the panel").padding(.top, 4)
                    HStack(spacing: 6) {
                        Button("Stays") { editor.updateCutout(cutout.id) { $0.endX = nil; $0.endY = nil } }
                            .buttonStyle(FlatButtonStyle(kind: cutout.moves ? .plain : .dark, fontSize: 15, fill: true))
                        Button("Slides") {
                            editor.updateCutout(cutout.id) { item in
                                guard !item.moves else { return }
                                // The end mark starts a little to the side, on whichever side has room.
                                item.endX = item.x < 0.6 ? item.x + 0.25 : item.x - 0.25
                                item.endY = item.y
                            }
                        }
                        .buttonStyle(FlatButtonStyle(kind: cutout.moves ? .dark : .plain, fontSize: 15, fill: true))
                    }
                    Text(cutout.moves ? "It moves in a straight line from its place to the dashed copy, over the length of the panel (\(TimeText.short(editor.project.duration(of: editor.currentPanel))))." : "It stays where it is for the whole panel.")
                        .font(.brand(14))
                        .foregroundStyle(Theme.mute)
                        .fixedSize(horizontal: false, vertical: true)
                    talking(cutout)
                    SectionLabel("Its background").padding(.top, 4)
                    Button { editor.clearBackground(ofCutout: cutout.id) } label: {
                        Text(editor.canUndoPicture(ofCutout: cutout.id) ? "Clear more of it" : "Clear the background").fixedSize()
                    }
                    .buttonStyle(FlatButtonStyle(fontSize: 15, fill: true))
                    Button { Task { await editor.liftSubject(ofCutout: cutout.id) } } label: {
                        Text(editor.liftingCutout == cutout.id ? "Working" : "Cut out the subject").fixedSize()
                    }
                    .buttonStyle(FlatButtonStyle(fontSize: 15, fill: true))
                    .disabled(editor.liftingCutout != nil)
                    if editor.canUndoPicture(ofCutout: cutout.id) {
                        Button { editor.undoPictureChange(ofCutout: cutout.id) } label: { Text("Put the picture back").fixedSize() }
                            .buttonStyle(FlatButtonStyle(fontSize: 15, fill: true))
                    }
                    Text("Clearing makes see-through what touches the picture's edge and has about the edge's color, such as white paper around a figure; pressed again, it takes off a wider range of colors. Cutting out lets the iPad find the person or thing in a photo, and only works on a real iPad.")
                        .font(.brand(14))
                        .foregroundStyle(Theme.mute)
                        .fixedSize(horizontal: false, vertical: true)
                    SectionLabel("Keep it").padding(.top, 4)
                    Button {
                        if let data = editor.cutoutPictureData(cutout.id) {
                            library.addPicture(name: cutout.name, image: data, width: cutout.width, height: cutout.height)
                            keptInLibrary = cutout.id
                        }
                    } label: { Text(keptInLibrary == cutout.id ? "Kept in the library" : "Keep in the library").fixedSize() }
                    .buttonStyle(FlatButtonStyle(fontSize: 15, fill: true))
                    .disabled(keptInLibrary == cutout.id)
                    Text("It is then under \"Add from the library\" in every project, as it looks now.")
                        .font(.brand(14))
                        .foregroundStyle(Theme.mute)
                        .fixedSize(horizontal: false, vertical: true)
                    if editor.project.panels.count > 1 {
                        SectionLabel("Use it again").padding(.top, 4)
                        Menu {
                            let scene = editor.currentPanel.sceneID
                            let others = editor.project.panels.indices.filter { $0 != editor.selected }
                            let sameScene = others.filter { editor.project.panels[$0].sceneID == scene }
                            if sameScene.count > 1 {
                                Button("Every other panel of this scene") { editor.copyCutout(cutout.id, toPanels: sameScene) }
                            }
                            ForEach(others, id: \.self) { index in
                                Button("Panel \(editor.project.label(forPanelAt: index))") { editor.copyCutout(cutout.id, toPanels: [index]) }
                            }
                        } label: {
                            Text("Copy it onto another panel")
                                .font(.brand(15, .semibold))
                                .foregroundStyle(Theme.ink)
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .background(Color.white)
                                .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Theme.lineStrong, lineWidth: 1))
                        }
                        Text("The copy has this size, place, flip, slide and talking mouth. It is then its own cut-out on that panel.")
                            .font(.brand(14))
                            .foregroundStyle(Theme.mute)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Button("Remove from this panel") {
                        editor.removeCutout(cutout.id)
                        self.chosen = nil
                    }
                    .buttonStyle(FlatButtonStyle(fontSize: 15, fill: true))
                    .padding(.top, 4)
                } else {
                    SectionLabel("Cut-outs and words")
                    Text("Pick a cut-out on the picture or in the list to change its size, turn it round, or make it slide. Pick a bubble to change what it says.")
                        .font(.brand(15))
                        .foregroundStyle(Theme.mute)
                        .fixedSize(horizontal: false, vertical: true)
                    shots
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Color.white)
    }

    /// A small move the cut-out keeps making, how an action's pictures play, and the blink.
    @ViewBuilder private func lively(_ cutout: Cutout) -> some View {
        SectionLabel("Keeps moving").padding(.top, 4)
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
            ForEach(CutoutWiggle.allCases, id: \.self) { wiggle in
                Button(wiggle.label) { editor.updateCutout(cutout.id) { $0.wiggle = wiggle } }
                    .buttonStyle(FlatButtonStyle(kind: cutout.wiggle == wiggle ? .dark : .plain, fontSize: 15, fill: true))
            }
        }
        if cutout.extraFrames > 0 {
            SectionLabel("Action").padding(.top, 4)
            Text("\(cutout.extraFrames + 1) pictures, \(String(format: "%.2f", cutout.passLength(fps: editor.project.framesPerSecond))) s once through. Play the panel to see it move.")
                .font(.brand(14))
                .foregroundStyle(Theme.mute)
                .fixedSize(horizontal: false, vertical: true)
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
                ForEach([(0, "Repeats"), (1, "Once"), (2, "Twice"), (3, "3 times")], id: \.0) { plays, name in
                    Button { editor.updateCutout(cutout.id) { $0.plays = plays } } label: { Text(name) }
                        .buttonStyle(FlatButtonStyle(kind: cutout.plays == plays ? .dark : .plain, fontSize: 15, fill: true))
                }
            }
            StepGauge(title: "Each picture shows for", value: "\(cutout.frameHold) \(cutout.frameHold == 1 ? "step" : "steps")", share: Double(cutout.frameHold) / Double(Cutout.longestHold),
                      lessLabel: "Shorter", moreLabel: "Longer", canLess: cutout.frameHold > 1, canMore: cutout.frameHold < Cutout.longestHold,
                      less: { editor.updateCutout(cutout.id) { $0.frameHold -= 1 } }, more: { editor.updateCutout(cutout.id) { $0.frameHold += 1 } })
        }
        if FileManager.default.fileExists(atPath: editor.store.cutoutShutURL(project: editor.project.id, cutout: cutout.id).path) {
            CheckBox(isOn: cutout.blinks, label: "Blinks every few seconds") {
                editor.updateCutout(cutout.id) { $0.blinks.toggle() }
            }
        }
    }

    /// How the panel is framed around the cast's characters on it, and whether the picture moves in or out.
    @ViewBuilder private var shots: some View {
        let members = editor.membersOnPanel
        if !members.isEmpty {
            let now = editor.shotNow
            SectionLabel("Shot").padding(.top, 8)
            Button { editor.frame(.whole) } label: { Text("The whole place") }
                .buttonStyle(FlatButtonStyle(kind: now == .whole ? .dark : .plain, fontSize: 15, fill: true))
            if members.count > 1 {
                Button { editor.frame(.everyone) } label: { Text(members.count == 2 ? "Both" : "Everyone") }
                    .buttonStyle(FlatButtonStyle(kind: now == .everyone ? .dark : .plain, fontSize: 15, fill: true))
            }
            ForEach(members) { cutout in
                if let member = cutout.member {
                    Button { editor.frame(.member(member)) } label: { Text("Close on \(cutout.name)") }
                        .buttonStyle(FlatButtonStyle(kind: now == .member(member) ? .dark : .plain, fontSize: 15, fill: true))
                }
            }
            if editor.currentPanel.motion.usesClosePart {
                SectionLabel("The picture").padding(.top, 4)
                // One under the other: three across cut "Pull back" short.
                Button { editor.setMotion(.closeUp) } label: { Text("Holds on it") }
                    .buttonStyle(FlatButtonStyle(kind: editor.currentPanel.motion == .closeUp ? .dark : .plain, fontSize: 15, fill: true))
                    .accessibilityLabel("The picture holds on the close part")
                Button { editor.setMotion(.zoomIn) } label: { Text("Push in") }
                    .buttonStyle(FlatButtonStyle(kind: editor.currentPanel.motion == .zoomIn ? .dark : .plain, fontSize: 15, fill: true))
                    .accessibilityLabel("The picture starts wide and pushes in to the close part")
                Button { editor.setMotion(.zoomOut) } label: { Text("Pull back") }
                    .buttonStyle(FlatButtonStyle(kind: editor.currentPanel.motion == .zoomOut ? .dark : .plain, fontSize: 15, fill: true))
                    .accessibilityLabel("The picture starts on the close part and pulls back to the whole place")
                Text("The dashed frame on the picture is the part the video shows up close.")
                    .font(.brand(14))
                    .foregroundStyle(Theme.mute)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// The second picture of a cut-out, shown while the panel's voice is loud.
    @ViewBuilder private func talking(_ cutout: Cutout) -> some View {
        SectionLabel("Talking").padding(.top, 4)
        if cutout.talks, let open = editor.openImages[cutout.id] {
            HStack(spacing: 8) {
                Image(uiImage: open)
                    .resizable()
                    .scaledToFit()
                    .padding(3)
                    .frame(width: 44, height: 44)
                    .background(Color.white)
                    .overlay(Rectangle().strokeBorder(Theme.line, lineWidth: 1))
                    .accessibilityHidden(true)
                Text(editor.currentPanel.voiceDuration == nil ? "This picture takes its place while the panel's voice is loud. The panel has no voice yet, so it never shows." : "This picture takes its place while the panel's voice is loud. Play panel shows it.")
                    .font(.brand(14))
                    .foregroundStyle(Theme.mute)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Button { editor.removeOpenPicture(cutout.id) } label: { Text("Stop talking").fixedSize() }
                .buttonStyle(FlatButtonStyle(fontSize: 15, fill: true))
                .accessibilityLabel("Remove the second picture of \(cutout.name)")
        } else if pickingOpenFor == cutout.id {
            Text("Pick the picture that shows while the voice is loud, such as the open mouth:")
                .font(.brand(14))
                .foregroundStyle(Theme.mute)
                .fixedSize(horizontal: false, vertical: true)
            ForEach(library.index.stamps) { stamp in
                Button {
                    editor.setOpenPicture(cutout.id, image: library.store.stampImageURL(stamp.id), width: stamp.width, height: stamp.height)
                    pickingOpenFor = nil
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
                            .font(.brand(15, .semibold))
                            .foregroundStyle(Theme.ink)
                            .lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Use \(stamp.name) as the second picture")
            }
            Button { pickingOpenFor = nil } label: { Text("Cancel").fixedSize() }
                .buttonStyle(FlatButtonStyle(fontSize: 15, fill: true))
        } else {
            Button { pickingOpenFor = cutout.id } label: { Text("Make it talk").fixedSize() }
                .buttonStyle(FlatButtonStyle(fontSize: 15, fill: true))
                .disabled(library.index.stamps.isEmpty)
            Text("Save the same thing twice as stamps, mouth closed and mouth open. Put the closed one on the panel, then pick the open one here: it shows while the voice is loud.")
                .font(.brand(14))
                .foregroundStyle(Theme.mute)
                .fixedSize(horizontal: false, vertical: true)
        }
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
