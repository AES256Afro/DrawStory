import DrawStoryCore
import SwiftUI

/// Draw a panel, record its voice, go to the next panel, play it all, export.
struct QuickView: View {
    var editor: EditorModel
    @Environment(AppSettings.self) private var settings
    @State private var preview: PreviewItem?
    @State private var makingPreview = false
    @State private var confirmDelete = false
    @State private var confirmCopy = false

    var body: some View {
        GeometryReader { geo in
            // Held wide, the tools are in the column beside the page. A tall page needs the height, so it gets
            // the column on an upright iPad too. A wide page on an upright iPad has the screen's width, and the
            // tools go under it beside the voice and panel controls.
            let wide = geo.size.width >= geo.size.height || pageIsTall
            let rail = wide && settings.panelWidth == .rail
            WorkLayout(expanded: editor.drawingExpanded, adjustable: true, isFullScreen: editor.drawingExpanded, onFullScreen: { editor.drawingExpanded.toggle() }, beside: wide) {
                drawingColumn(wide: wide)
            } side: {
                if rail {
                    ToolRail(editor: editor)
                } else {
                    sidePanel(wide: wide)
                }
            } footer: {
                if rail {
                    railFooter
                } else {
                    footer(wide: true)
                }
            }
        }
        .fullScreenCover(item: $preview) { item in
            PreviewPlayer(url: item.url)
        }
        .confirmationDialog("Delete this panel, its drawings and its voice?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete panel", role: .destructive) { editor.deleteCurrentPanel() }
            Button("Keep it", role: .cancel) {}
        }
        .confirmationDialog("Replace this drawing with a copy of the previous panel?", isPresented: $confirmCopy, titleVisibility: .visible) {
            Button("Replace drawing", role: .destructive) { editor.copyPreviousPanel() }
            Button("Keep it", role: .cancel) {}
        }
    }

    /// A page taller than it is wide leaves room at its sides, so its strip stands beside it.
    private var pageIsTall: Bool {
        editor.canvasSize.height > editor.canvasSize.width
    }

    @ViewBuilder private func drawingColumn(wide: Bool) -> some View {
        if wide {
            Group {
                if editor.drawingExpanded {
                    CanvasArea(editor: editor, quick: true)
                } else if pageIsTall {
                    // The strip goes on the side the controls are on, so the two are reached together.
                    HStack(spacing: 10) {
                        if settings.leftHanded { strip(upright: true) }
                        CanvasArea(editor: editor, quick: true)
                            .frame(maxWidth: .infinity)
                        if !settings.leftHanded { strip(upright: true) }
                    }
                } else {
                    VStack(spacing: 10) {
                        CanvasArea(editor: editor, quick: true)
                        strip(upright: false)
                    }
                }
            }
            .padding(.horizontal, editor.drawingExpanded ? 14 : 20)
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if editor.drawingExpanded {
            // The page has the whole screen, with every tool down one side: the side the controls are on.
            HStack(spacing: 0) {
                if settings.leftHanded {
                    StudioColumn(editor: editor)
                    Divider()
                }
                CanvasArea(editor: editor, quick: true)
                    .padding(14)
                if !settings.leftHanded {
                    Divider()
                    StudioColumn(editor: editor)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            VStack(spacing: 10) {
                CanvasArea(editor: editor, quick: true)
                strip(upright: false)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    /// The panels to tap between: a row under the page, or a column beside a tall one.
    private func strip(upright: Bool) -> some View {
        // A thumbnail keeps the page's shape. In the row it is 67.5 pt high, in the column 76 pt wide.
        let shape = editor.canvasSize.width / max(editor.canvasSize.height, 1)
        return ScrollViewReader { proxy in
            ScrollView(upright ? .vertical : .horizontal, showsIndicators: false) {
                let cards = ForEach(Array(editor.project.panels.enumerated()), id: \.element.id) { index, panel in
                    Button { editor.select(index) } label: {
                        VStack(alignment: .leading, spacing: 0) {
                            ZStack {
                                Color.white
                                if let first = panel.frames.first, let thumbnail = editor.thumbnails[first.id] {
                                    Image(uiImage: thumbnail).resizable().scaledToFit()
                                }
                            }
                            .frame(minWidth: upright ? 76 : 120, maxWidth: upright ? 76 : .infinity)
                            .frame(height: upright ? min(76 / shape, 150) : 67.5)
                            Text(upright ? "\(index + 1) · \(TimeText.short(editor.project.duration(of: panel)))" : label(index: index, panel: panel))
                                .font(.brand(upright ? 13 : 14))
                                .foregroundStyle(Theme.ink)
                                .lineLimit(1)
                                // In the row a card is as wide as its line, as it always was. In the column the
                                // line is the short one and the card keeps the thumbnail's width.
                                .fixedSize(horizontal: !upright, vertical: false)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 4)
                        }
                        .background(Color.white)
                        .overlay(Rectangle().strokeBorder(index == editor.selected ? Theme.ink : Theme.line, lineWidth: 2))
                    }
                    .buttonStyle(.plain)
                    .id(panel.id)
                    .accessibilityLabel("Panel \(index + 1)")
                }
                if upright {
                    VStack(spacing: 8) { cards }
                } else {
                    HStack(spacing: 8) { cards }
                }
            }
            .onChange(of: editor.selected) { _, new in
                if editor.project.panels.indices.contains(new) {
                    withAnimation { proxy.scrollTo(editor.project.panels[new].id, anchor: .center) }
                }
            }
        }
        .frame(width: upright ? 80 : nil, height: upright ? nil : 96)
    }

    private func label(index: Int, panel: Panel) -> String {
        var text = "\(index + 1) · \(TimeText.short(editor.project.duration(of: panel)))"
        if panel.voiceDuration != nil {
            text += " voice"
        }
        if panel.frames.count > 1 {
            text += " · \(panel.frames.count) frames"
        }
        return text
    }

    /// `wide` is the column beside the page: the tools, then the voice and the panel under them. Under the page,
    /// on an upright iPad, the two stand side by side.
    @ViewBuilder private func sidePanel(wide: Bool) -> some View {
        if wide {
            VStack(alignment: .leading, spacing: 8) {
                ToolPanel(editor: editor)
                Rectangle().fill(Theme.line).frame(height: 1).padding(.vertical, 2)
                panelControls
            }
            .padding(14)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Color.white)
        } else {
            HStack(alignment: .top, spacing: 16) {
                ToolPanel(editor: editor)
                    .frame(width: 300)
                VStack(alignment: .leading, spacing: 8) {
                    panelControls
                    Button { editor.drawingExpanded = true } label: { Text("Full screen") }
                        .buttonStyle(FlatButtonStyle(height: 40, fontSize: 14, fill: true))
                        .accessibilityLabel("Full screen: show only the tools and the page")
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .background(Color.white)
        }
    }

    /// The open panel's voice and what can be done with the panel.
    @ViewBuilder private var panelControls: some View {
        SectionLabel("Panel \(editor.selected + 1)")
        VoiceControls(editor: editor, recordHeight: 46, compact: true)

        SectionLabel("Panel")
        // Side by side where both labels fit whole, which they do not in the narrow panel.
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 6) { panelButtons(wide: true) }
            VStack(spacing: 6) { panelButtons(wide: true) }
        }
        MoreScreens(editor: editor, origin: .quick, compact: true)
        if editor.currentPanel.frames.count > 1 {
            Text("This panel is an animation of \(editor.currentPanel.frames.count) frames. Quick shows frame \(editor.selectedFrame + 1); the Draw tab has them all.")
                .font(.brand(15))
                .foregroundStyle(Theme.mute)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder private func panelButtons(wide: Bool) -> some View {
        Button {
            if editor.currentIsEmpty { editor.copyPreviousPanel() } else { confirmCopy = true }
        } label: { Text("Copy previous").fixedSize() }
            .buttonStyle(FlatButtonStyle(height: wide ? 40 : 44, fontSize: wide ? 14 : 15, fill: true))
            .disabled(!editor.canCopyPrevious)
        Button { confirmDelete = true } label: { Text("Delete panel").fixedSize() }
            .buttonStyle(FlatButtonStyle(height: wide ? 40 : 44, fontSize: wide ? 14 : 15, fill: true))
    }

    /// Kept under the other controls, in view: the way on to the next panel must not scroll away.
    private func footer(wide: Bool) -> some View {
        VStack(spacing: 8) {
            Button("Next panel") { editor.nextPanel() }
                .buttonStyle(FlatButtonStyle(kind: .dark, height: wide ? 46 : 64, fontSize: wide ? 16 : 18, fill: true))
            HStack(spacing: 8) {
                Button(makingPreview ? "Preparing" : "Play all") { playAll() }
                    .buttonStyle(FlatButtonStyle(height: wide ? 40 : 48, fill: true))
                    .disabled(makingPreview)
                Button("Export") {
                    editor.pause()
                    editor.tab = .export
                }
                .buttonStyle(FlatButtonStyle(kind: .accent, height: wide ? 40 : 48, fill: true))
            }
        }
        .padding(.horizontal, wide ? 14 : 16)
        .padding(.top, 10)
        .padding(.bottom, wide ? 14 : 16)
    }

    /// Under the rail's tools: the two things a story is made with, a voice and the next panel.
    private var railFooter: some View {
        VStack(spacing: 6) {
            Button {
                Task { await editor.toggleRecording() }
            } label: {
                Text(editor.countdown.map { "In \($0)" } ?? (editor.recorder.isRecording ? "Stop" : "Record"))
            }
            .buttonStyle(RailButtonStyle(kind: editor.recorder.isRecording || editor.countdown != nil ? .dark : .accent))
            .accessibilityLabel(editor.recorder.isRecording ? "Stop recording" : "Record voice")
            Button { editor.nextPanel() } label: { Text("Next") }
                .buttonStyle(RailButtonStyle(kind: .dark))
                .accessibilityLabel("Next panel")
        }
        .padding(6)
    }

    private func playAll() {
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

struct PreviewItem: Identifiable {
    let id = UUID()
    let url: URL
}
