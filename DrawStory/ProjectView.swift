import DrawStoryCore
import SwiftUI
import UIKit

/// One open project: the top bar with the tabs, and the screen of the chosen tab under it.
struct ProjectView: View {
    @Environment(AppModel.self) private var app
    var editor: EditorModel
    @Environment(AppSettings.self) private var settings
    @State private var settingsShown = false

    var body: some View {
        VStack(spacing: 0) {
            // With the page on the whole screen the tabs are out of the way too. "Back to normal" in the tool
            // bar brings them back.
            if !(editor.drawingExpanded && (editor.tab == .quick || editor.tab == .draw)) {
                topBar
                Divider()
                if settings.showHelp {
                    Text(Self.helpLine(for: editor.tab))
                        .font(.brand(14))
                        .foregroundStyle(Theme.mute)
                        .lineLimit(2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 6)
                        .background(Color.white)
                    Divider()
                }
            }
            Group {
                switch editor.tab {
                case .quick: QuickView(editor: editor)
                case .storyboard: StoryboardView(editor: editor)
                case .draw: DrawView(editor: editor)
                case .mix: MixView(editor: editor)
                case .staging: StagingView(editor: editor)
                case .library: LibraryView(editor: editor)
                case .background: BackgroundView(editor: editor)
                case .export: ExportView(editor: editor)
                case .script: ScriptView(editor: editor)
                case .cards: CardsView(editor: editor)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Theme.ground.ignoresSafeArea())
        .onChange(of: editor.tab) { old, _ in
            // Whatever way the background screen is left (Done, a tab, a link), its drawing is saved and the
            // open panel's frame goes back on the canvas before another screen draws on it.
            if old == .background {
                editor.endBackgroundEditing()
            }
            if editor.tab != .quick, editor.tab != .draw {
                editor.drawingExpanded = false
            }
        }
        .sheet(isPresented: Binding(get: { editor.cutSheetShown }, set: { editor.cutSheetShown = $0 })) {
            VoiceCutSheet(editor: editor)
        }
        .sheet(isPresented: $settingsShown) {
            SettingsSheet()
        }
        .alert("DrawStory", isPresented: Binding(get: { editor.message != nil }, set: { if !$0 { editor.message = nil } })) {
            Button("OK") {}
        } message: {
            Text(editor.message ?? "")
        }
    }

    private var topBar: some View {
        HStack(spacing: 12) {
            Button("Projects") { app.closeEditor() }
                .buttonStyle(FlatButtonStyle(height: 44))
            TextField("Title", text: Binding(get: { editor.project.title }, set: { editor.setTitle($0) }))
                .font(.brand(17, .semibold))
                .foregroundStyle(Theme.ink)
                .textFieldStyle(.plain)
                .frame(minWidth: 60, maxWidth: 260)
                .accessibilityLabel("Project title")
            Spacer(minLength: 8)
            HStack(spacing: 0) {
                ForEach(AppTab.bar, id: \.self) { tab in
                    Button { choose(tab) } label: {
                        Text(tab.rawValue)
                            .font(.brand(16, .semibold))
                            .foregroundStyle(editor.barTab == tab ? Theme.ink : Theme.mute)
                            .lineLimit(1)
                            .fixedSize()
                            .padding(.horizontal, 12)
                            .frame(height: 52)
                            .overlay(alignment: .bottom) {
                                Rectangle().fill(editor.barTab == tab ? Theme.accent : Color.clear).frame(height: 4)
                            }
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(editor.barTab == tab ? .isSelected : [])
                }
            }
            Spacer(minLength: 8)
            // Shown whole or not at all: with five tabs an upright iPad has no room for it.
            ViewThatFits(in: .horizontal) {
                // Nothing asks for a save here, so the bar says when the last one was.
                Text(editor.savedAt.map { "\(summary) · saved \($0.formatted(date: .omitted, time: .shortened))" } ?? summary)
                    .font(.brand(15))
                    .foregroundStyle(Theme.mute)
                    .fixedSize()
                Text(summary)
                    .font(.brand(15))
                    .foregroundStyle(Theme.mute)
                    .fixedSize()
                Color.clear.frame(width: 0, height: 0)
            }
            .layoutPriority(-1)
            .background { shortcuts }
            // Here and not only on the Start screen: the drawing hand or the noise setting is wanted mid-work.
            Button { settingsShown = true } label: { Text("Settings").fixedSize() }
                .buttonStyle(FlatButtonStyle(height: 44))
        }
        .padding(.horizontal, 16)
        .frame(height: 52)
        .background(Color.white)
    }

    private func choose(_ tab: AppTab) {
        guard tab != editor.tab else { return }
        // Leaving a screen ends its recording or playback and saves the drawing.
        editor.pause()
        editor.tab = tab
    }

    private var summary: String {
        let count = editor.project.panels.count
        return "\(count) \(count == 1 ? "panel" : "panels"), \(TimeText.short(editor.project.totalDuration))"
    }
}

/// What to do when the microphone was refused: where to turn it on.
struct MicrophoneHelp: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Microphone access is off for DrawStory.")
                .font(.brand(15))
                .foregroundStyle(Theme.attention)
            if let settings = URL(string: UIApplication.openSettingsURLString) {
                Link("Open Settings, then turn on Microphone", destination: settings)
                    .font(.brand(16, .semibold))
                    .frame(minHeight: 44, alignment: .leading)
            }
            // Settings does not always open on the app's own page.
            Text("If Settings opens somewhere else: Apps, DrawStory, Microphone.")
                .font(.brand(15))
                .foregroundStyle(Theme.mute)
        }
    }
}

/// A square tick box in the app's flat style.
struct CheckBox: View {
    let isOn: Bool
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                RoundedRectangle(cornerRadius: 3)
                    .fill(isOn ? Theme.ink : Color.white)
                    .frame(width: 22, height: 22)
                    .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(isOn ? Theme.ink : Theme.lineStrong, lineWidth: 1.5))
                    .overlay {
                        if isOn {
                            Path { path in
                                path.move(to: CGPoint(x: 5, y: 11.5))
                                path.addLine(to: CGPoint(x: 9.5, y: 16))
                                path.addLine(to: CGPoint(x: 17, y: 6.5))
                            }
                            .stroke(Color.white, style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
                        }
                    }
                Text(label)
                    .font(.brand(16, .semibold))
                    .foregroundStyle(Theme.ink)
                    .multilineTextAlignment(.leading)
            }
            .frame(minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityValue(isOn ? "on" : "off")
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

extension View {
    /// A bordered text box in the app's flat style.
    func fieldBox() -> some View {
        self
            .font(.brand(16))
            .foregroundStyle(Theme.ink)
            .textFieldStyle(.plain)
            .padding(.horizontal, 10)
            .frame(minHeight: 40)
            .background(Color.white)
            .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Theme.lineStrong, lineWidth: 1))
    }
}

/// The drawing and recording settings, opened from inside a project.
extension ProjectView {
    /// Keys for a keyboard: Command Z and Shift Command Z for the drawing, Command [ and ] for the panel before
    /// and after. They carry Command so that typing in a text field never sets one off.
    private var shortcuts: some View {
        Group {
            Button("Undo") { editor.undo() }
                .keyboardShortcut("z", modifiers: .command)
                .disabled(!editor.canUndo || !(editor.tab == .quick || editor.tab == .draw))
            Button("Redo") { editor.redo() }
                .keyboardShortcut("z", modifiers: [.command, .shift])
                .disabled(!editor.canRedo || !(editor.tab == .quick || editor.tab == .draw))
            Button("Panel before") { editor.select(editor.selected - 1) }
                .keyboardShortcut("[", modifiers: .command)
                .disabled(editor.selected == 0)
            Button("Panel after") { editor.select(editor.selected + 1) }
                .keyboardShortcut("]", modifiers: .command)
                .disabled(editor.selected >= editor.project.panels.count - 1)
        }
        .opacity(0)
        .frame(width: 0, height: 0)
        .accessibilityHidden(true)
    }

    /// One line that says what a screen is for and what to do first on it.
    static func helpLine(for tab: AppTab) -> String {
        switch tab {
        case .quick: return "Quick: draw this panel, record its voice, then Next panel. Play all shows the story so far."
        case .storyboard: return "Storyboard: every panel in order. Type what happens, drag to reorder, add scenes."
        case .draw: return "Draw: frames, layers and brushes for the open panel. Add frame and change the drawing a little to make it move."
        case .mix: return "Play and mix: the whole story on a timeline. Set voices, sounds, music, pans, fades and close-ups."
        case .staging: return "Text and bubbles: lay cut-outs, characters, actions and words over the panel, and choose the shot."
        case .library: return "Library: stamps, actions, characters and sounds kept for every project, and this frame's earlier versions."
        case .background: return "Background: one drawing behind every panel of this scene, so a place is drawn once."
        case .export: return "Export: save the video, a GIF or pictures, or post it. Nothing is sent anywhere until you choose where."
        case .script: return "Script: every panel's line in order. Say who speaks, have the iPad speak a line, or turn a voice into text."
        case .cards: return "Cards: the title before the first panel and the words after the last."
        }
    }
}

struct SettingsSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Settings")
                .font(.brand(22, .bold))
                .foregroundStyle(Theme.ink)
            ScrollView {
                WorkSettings()
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            Text("These apply to every project on this iPad. Backups and sync are on the Start screen.")
                .font(.brand(15))
                .foregroundStyle(Theme.mute)
                .fixedSize(horizontal: false, vertical: true)
            Button("Done") { dismiss() }
                .buttonStyle(FlatButtonStyle(kind: .accent, height: 48, fill: true))
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color.white)
    }
}
