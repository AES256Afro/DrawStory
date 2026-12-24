import DrawStoryCore
import SwiftUI

// The drawing tools as part of the column beside the page, in Quick and Draw on a wide screen. They used to be
// four rows above the page, which took a fifth of the screen's height from it.

/// Every brush in one menu, for the panel and for the rail. A brush that is the tool is checked.
struct BrushMenu<Face: View>: View {
    var editor: EditorModel
    /// False where paint is not offered: the scene's background is lines only.
    var paints = true
    @ViewBuilder var label: Face

    var body: some View {
        Menu {
            Section("Line") {
                ForEach(ToolKind.brushes, id: \.self) { kind in row(kind) }
            }
            if paints {
                Section("Paint") {
                    ForEach(ToolKind.paints, id: \.self) { kind in row(kind) }
                }
            }
        } label: {
            label
        }
    }

    private func row(_ kind: ToolKind) -> some View {
        Button { editor.choose(kind) } label: {
            if editor.toolKind == kind {
                Label(kind.rawValue, systemImage: "checkmark")
            } else {
                Text(kind.rawValue)
            }
        }
    }
}

/// The tools as a block for the side panel: the brush, its sizes and settings, the other tools, Undo and the
/// colors.
struct ToolPanel: View {
    var editor: EditorModel
    @State private var settingsShown = false
    private let three = [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)]

    /// The brush the menu names: the tool when it is a brush, and otherwise the brush used last on this kind of
    /// layer, which is the one a shape or Fill takes its ink from.
    private var brush: ToolKind {
        if editor.toolKind.ink != nil || editor.toolKind.medium != nil { return editor.toolKind }
        return editor.openLayerIsPaint ? editor.lastPaint : editor.lastBrush
    }

    private var brushLook: FlatButtonStyle.Kind {
        if editor.toolKind == brush { return .dark }
        return editor.toolKind.outline != nil || editor.toolKind == .fill ? .accent : .plain
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionLabel("Brush")
            BrushMenu(editor: editor) {
                HStack(spacing: 6) {
                    Text(brush.rawValue)
                    Spacer(minLength: 4)
                    Text("Change").font(.brand(13)).opacity(0.75)
                }
            }
            .buttonStyle(FlatButtonStyle(kind: brushLook, height: 42, fill: true))
            .accessibilityLabel("Brush: \(brush.rawValue). Opens the list of brushes")
            // The three widths sit right under the brush they belong to.
            ViewThatFits(in: .horizontal) {
                sizes(settings: "Brush settings")
                sizes(settings: "Settings")
            }
            LazyVGrid(columns: three, spacing: 6) {
                ForEach([ToolKind.eraser, .select, .fill] + ToolKind.shapes, id: \.self) { kind in
                    Button { editor.choose(kind) } label: { Text(kind.rawValue) }
                        .buttonStyle(FlatButtonStyle(kind: editor.toolKind == kind ? .dark : .plain, height: 40, fontSize: 14, fill: true))
                }
            }
            HStack(spacing: 6) {
                Button { editor.undo() } label: { Text("Undo") }
                    .buttonStyle(FlatButtonStyle(height: 40, fontSize: 14, fill: true))
                    .disabled(!editor.canUndo)
                Button { editor.redo() } label: { Text("Redo") }
                    .buttonStyle(FlatButtonStyle(height: 40, fontSize: 14, fill: true))
                    .disabled(!editor.canRedo)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 32), spacing: 2)], alignment: .leading, spacing: 2) {
                InkSwatches(editor: editor, own: true, divided: false, size: 24)
            }
            InkPickerButton(editor: editor, fill: true)
        }
    }

    private func sizes(settings title: String) -> some View {
        HStack(spacing: 6) {
            WidthDots(editor: editor, side: 40)
            Button { settingsShown = true } label: { Text(title).fixedSize() }
                .buttonStyle(FlatButtonStyle(height: 40, fontSize: 14, fill: true))
                .accessibilityLabel("Brush settings")
                .popover(isPresented: $settingsShown) {
                    ScrollView {
                        BrushSettings(editor: editor, paints: true)
                            .padding(16)
                    }
                    .frame(width: 320)
                    .frame(maxHeight: 620)
                }
        }
    }
}

/// The tools when the panel is folded to a rail: one short word each, with the brushes, the brush's settings, the
/// colors and the rarer tools behind a tap.
struct ToolRail: View {
    var editor: EditorModel
    @Environment(AppSettings.self) private var settings
    @State private var settingsShown = false
    @State private var colorsShown = false

    private var brushIsTool: Bool {
        editor.toolKind.ink != nil || editor.toolKind.medium != nil
    }

    private var otherIsTool: Bool {
        editor.toolKind == .select || editor.toolKind == .fill || editor.toolKind.outline != nil
    }

    var body: some View {
        VStack(spacing: 6) {
            Button { settings.openPanel() } label: { Text("Open") }
                .buttonStyle(RailButtonStyle())
                .accessibilityLabel("Open the panel: show every control again")
            BrushMenu(editor: editor) { Text("Brush") }
                .buttonStyle(RailButtonStyle(kind: brushIsTool ? .dark : .plain))
                .accessibilityLabel("Brush: opens the list of brushes")
            Button { settingsShown = true } label: { Text("Size") }
                .buttonStyle(RailButtonStyle())
                .accessibilityLabel("Brush settings: size, opacity and what pressing changes")
                .popover(isPresented: $settingsShown) {
                    ScrollView {
                        BrushSettings(editor: editor, paints: true)
                            .padding(16)
                    }
                    .frame(width: 320)
                    .frame(maxHeight: 620)
                }
            Button { editor.toggleEraser() } label: { Text("Eraser") }
                .buttonStyle(RailButtonStyle(kind: editor.toolKind == .eraser ? .dark : .plain))
            Button { editor.undo() } label: { Text("Undo") }
                .buttonStyle(RailButtonStyle())
                .disabled(!editor.canUndo)
            Button { editor.redo() } label: { Text("Redo") }
                .buttonStyle(RailButtonStyle())
                .disabled(!editor.canRedo)
            Button { colorsShown = true } label: {
                RoundedRectangle(cornerRadius: 4)
                    .fill(Color(uiColor: editor.inkColor))
                    .frame(width: 30, height: 30)
                    .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Theme.lineStrong, lineWidth: 1))
                    .frame(maxWidth: .infinity, minHeight: 40)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Color: opens the colors")
            .popover(isPresented: $colorsShown) {
                VStack(alignment: .leading, spacing: 8) {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 40), spacing: 4)], alignment: .leading, spacing: 4) {
                        InkSwatches(editor: editor, own: true, divided: false)
                    }
                    InkPickerButton(editor: editor, fill: true)
                }
                .padding(16)
                .frame(width: 300)
            }
            Menu {
                ForEach([ToolKind.select, .fill] + ToolKind.shapes, id: \.self) { kind in
                    Button { editor.choose(kind) } label: {
                        if editor.toolKind == kind {
                            Label(kind.rawValue, systemImage: "checkmark")
                        } else {
                            Text(kind.rawValue)
                        }
                    }
                }
            } label: {
                Text("Tools")
            }
            .buttonStyle(RailButtonStyle(kind: otherIsTool ? .dark : .plain))
            .accessibilityLabel("Tools: Select, Fill, Line, Box and Oval")
            Button { editor.drawingExpanded.toggle() } label: { Text(editor.drawingExpanded ? "Back" : "Full") }
                .buttonStyle(RailButtonStyle(kind: editor.drawingExpanded ? .dark : .plain))
                .accessibilityLabel(editor.drawingExpanded ? "Back to normal: show the tabs and the strip again" : "Full screen: hide the tabs and the strip")
        }
        .padding(.horizontal, 6)
        .padding(.top, 6)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Color.white)
    }
}

/// A button of the rail: as wide as the rail allows, with a short word that is never cut.
struct RailButtonStyle: ButtonStyle {
    var kind: FlatButtonStyle.Kind = .plain

    func makeBody(configuration: Configuration) -> some View {
        RailButtonBody(configuration: configuration, kind: kind)
    }
}

private struct RailButtonBody: View {
    let configuration: ButtonStyleConfiguration
    let kind: FlatButtonStyle.Kind
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        configuration.label
            .font(.brand(13, .semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            // The flat button's 12 pt at each side would leave a word 40 pt in a rail of 76.
            .padding(.horizontal, 3)
            .frame(maxWidth: .infinity, minHeight: 40)
            .foregroundStyle(kind == .plain ? Theme.ink : (kind == .dark ? Color.white : Theme.onAccent))
            .background(kind == .plain ? Color.white : (kind == .dark ? Theme.ink : Theme.accent))
            .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(kind == .plain ? Theme.lineStrong : Color.clear, lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: 4))
            .opacity(isEnabled ? (configuration.isPressed ? 0.7 : 1) : 0.4)
            .contentShape(Rectangle())
    }
}

/// Three short lines: the mark of something that can be dragged.
struct PanelGrip: View {
    var body: some View {
        VStack(spacing: 3) {
            ForEach(0..<3, id: \.self) { _ in
                Rectangle().fill(Theme.lineStrong).frame(width: 22, height: 2)
            }
        }
        .frame(width: 44, height: 32)
        .contentShape(Rectangle())
    }
}
