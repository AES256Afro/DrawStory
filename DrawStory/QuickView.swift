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
        WorkLayout(expanded: editor.drawingExpanded) {
            drawingColumn
        } side: {
            sidePanel
        } footer: {
            footer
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

    @ViewBuilder private var drawingColumn: some View {
        if editor.drawingExpanded {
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
                DrawingToolbar(editor: editor, canExpand: true)
                CanvasArea(editor: editor, quick: true)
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
                    ForEach(Array(editor.project.panels.enumerated()), id: \.element.id) { index, panel in
                        Button { editor.select(index) } label: {
                            VStack(alignment: .leading, spacing: 0) {
                                ZStack {
                                    Color.white
                                    if let first = panel.frames.first, let thumbnail = editor.thumbnails[first.id] {
                                        Image(uiImage: thumbnail).resizable().scaledToFit()
                                    }
                                }
                                .frame(minWidth: 120, maxWidth: .infinity)
                                .frame(height: 67.5)
                                Text(label(index: index, panel: panel))
                                    .font(.brand(14))
                                    .foregroundStyle(Theme.ink)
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
                }
            }
            .onChange(of: editor.selected) { _, new in
                if editor.project.panels.indices.contains(new) {
                    withAnimation { proxy.scrollTo(editor.project.panels[new].id, anchor: .center) }
                }
            }
        }
        .frame(height: 96)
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

    private var sidePanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionLabel("Panel \(editor.selected + 1)")
            VoiceControls(editor: editor)

            SectionLabel("Panel")
            HStack(spacing: 6) {
                Button("Copy previous") {
                    if editor.currentIsEmpty { editor.copyPreviousPanel() } else { confirmCopy = true }
                }
                .buttonStyle(FlatButtonStyle(fontSize: 15, fill: true))
                .disabled(!editor.canCopyPrevious)
                Button("Delete panel") { confirmDelete = true }
                    .buttonStyle(FlatButtonStyle(fontSize: 15, fill: true))
            }
            MoreScreens(editor: editor, origin: .quick)
            if editor.currentPanel.frames.count > 1 {
                Text("This panel is an animation of \(editor.currentPanel.frames.count) frames. Quick shows frame \(editor.selectedFrame + 1); the Draw tab has them all.")
                    .font(.brand(15))
                    .foregroundStyle(Theme.mute)
                    .fixedSize(horizontal: false, vertical: true)
            }

        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color.white)
    }

    /// Kept under the other controls, in view: the way on to the next panel must not scroll away.
    private var footer: some View {
        VStack(spacing: 8) {
            Button("Next panel") { editor.nextPanel() }
                .buttonStyle(FlatButtonStyle(kind: .dark, height: 64, fontSize: 18, fill: true))
            HStack(spacing: 8) {
                Button(makingPreview ? "Preparing" : "Play all") { playAll() }
                    .buttonStyle(FlatButtonStyle(height: 48, fill: true))
                    .disabled(makingPreview)
                Button("Export") {
                    editor.pause()
                    editor.tab = .export
                }
                .buttonStyle(FlatButtonStyle(kind: .accent, height: 48, fill: true))
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .padding(.bottom, 16)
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
