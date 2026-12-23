import DrawStoryCore
import Speech
import SwiftUI
import UniformTypeIdentifiers

/// Turns a recorded voice into text on the device. Nothing is sent anywhere: when this iPad cannot do it
/// on the device for the current language, it says so instead of using a server.
enum Transcriber {
    enum Problem: Error, LocalizedError {
        case notAllowed
        case notOnDevice(String)
        case failed(String)

        var errorDescription: String? {
            switch self {
            case .notAllowed:
                return "Speech recognition is off for DrawStory. Turn it on in Settings, Apps, DrawStory, Speech Recognition."
            case .notOnDevice(let language):
                return "This iPad cannot turn speech into text on the device for \(language) yet. Turning on Dictation in Settings, General, Keyboard lets iPadOS download what it needs. DrawStory does not send recordings to a server."
            case .failed(let reason):
                return "The voice could not be turned into text: \(reason). If this keeps happening, turn on Dictation in Settings, General, Keyboard, so iPadOS can download speech recognition for your language."
            }
        }
    }

    static func text(of url: URL) async throws -> String {
        let status = await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0) }
        }
        guard status == .authorized else { throw Problem.notAllowed }
        let locale = Locale.current
        let language = locale.localizedString(forIdentifier: locale.identifier) ?? locale.identifier
        guard let recognizer = SFSpeechRecognizer(locale: locale), recognizer.isAvailable, recognizer.supportsOnDeviceRecognition else {
            throw Problem.notOnDevice(language)
        }
        let request = SFSpeechURLRecognitionRequest(url: url)
        request.requiresOnDeviceRecognition = true
        request.shouldReportPartialResults = false
        return try await withCheckedThrowingContinuation { continuation in
            var finished = false
            recognizer.recognitionTask(with: request) { result, error in
                guard !finished else { return }
                if let result, result.isFinal {
                    finished = true
                    continuation.resume(returning: result.bestTranscription.formattedString)
                } else if let error {
                    finished = true
                    continuation.resume(throwing: Problem.failed(error.localizedDescription))
                }
            }
        }
    }
}

/// Every panel's text in story order, with voices turned into text and scripts turned into panels.
struct ScriptView: View {
    var editor: EditorModel
    @State private var importing = false
    @State private var working: UUID?
    @Environment(LibraryModel.self) private var library
    @State private var workingAll = false
    @State private var speakingAll = false
    @State private var choosingVoice = false
    /// The panel whose recorded voice "Speak it" would replace, while the question is up.
    @State private var replacing: UUID?

    private var voiceName: String {
        guard let id = editor.speechVoice, let voice = TextSpeaker.voices().first(where: { $0.id == id }) else {
            return "the iPad's usual voice"
        }
        return "\(voice.name), \(voice.language)"
    }

    /// Panels with a line to say and no voice yet.
    private var unvoiced: [UUID] {
        editor.project.panels.filter { $0.voiceDuration == nil && !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.map(\.id)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Text("Script")
                    .font(.brand(20, .bold))
                    .foregroundStyle(Theme.ink)
                Spacer(minLength: 8)
                Button(speakingAll ? "Speaking" : "Speak the panels without a voice") { speakAll() }
                    .buttonStyle(FlatButtonStyle(height: 44, fontSize: 15))
                    .disabled(speakingAll || editor.speakingPanel != nil || unvoiced.isEmpty)
                Button(workingAll ? "Working" : "Turn every voice into text") { transcribeAll() }
                    .buttonStyle(FlatButtonStyle(height: 44, fontSize: 15))
                    .disabled(workingAll || working != nil || !editor.project.panels.contains { $0.voiceDuration != nil })
                Button("Import a script") { importing = true }
                    .buttonStyle(FlatButtonStyle(height: 44, fontSize: 15))
                Button("Paste a script") { pasteScript() }
                    .buttonStyle(FlatButtonStyle(height: 44, fontSize: 15))
                    .accessibilityLabel("Make a new scene from the text on the clipboard")
                Button("Back to panels") { editor.tab = .storyboard }
                    .buttonStyle(FlatButtonStyle(kind: .dark, height: 44, fontSize: 15))
            }
            CheckBox(isOn: editor.project.showCaptions, label: "Show each panel's text as a caption in the video") {
                editor.setShowCaptions(!editor.project.showCaptions)
            }
            HStack(spacing: 8) {
                Text(verbatim: "\"Speak it\" uses: \(voiceName)")
                    .font(.brand(15))
                    .foregroundStyle(Theme.ink)
                Button("Choose a voice") { choosingVoice = true }
                    .buttonStyle(FlatButtonStyle(height: 44, fontSize: 15))
                    .disabled(editor.speakingPanel != nil || speakingAll)
            }
            .sheet(isPresented: $choosingVoice) {
                SpeechVoiceSheet(editor: editor)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(Array(editor.project.scenes.enumerated()), id: \.element.id) { number, scene in
                        Text("\(number + 1)  \(scene.title)".uppercased())
                            .font(.brand(15, .bold))
                            .foregroundStyle(Theme.ink)
                            .padding(.top, number == 0 ? 0 : 10)
                        ForEach(editor.project.panelIndices(in: scene.id), id: \.self) { index in
                            row(index)
                        }
                    }
                    Text("Import takes a text file and makes a new scene with one panel for each paragraph; Paste does the same with copied text. A paragraph that starts with a name and a colon (ANNA: Same time tomorrow?) is that character's line when the library's cast has the name, and (thinks), (shouts) or (whispers) after the name sets how it is said. NARRATOR: or a paragraph in square brackets is narration. Turning a voice into text happens on this iPad and replaces the panel's text. \"Speak it\" has the iPad's own voice say a panel's text and keeps that as the panel's voice; the High and Low voice effects work on it too.")
                        .font(.brand(14))
                        .foregroundStyle(Theme.mute)
                        .padding(.top, 8)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .fileImporter(isPresented: $importing, allowedContentTypes: [.plainText, .text]) { result in
            readScript(result)
        }
        .confirmationDialog("Replace this panel's voice with the iPad's voice saying its text?", isPresented: Binding(get: { replacing != nil }, set: { if !$0 { replacing = nil } }), titleVisibility: .visible) {
            Button("Replace the voice", role: .destructive) {
                if let id = replacing, let index = editor.project.panels.firstIndex(where: { $0.id == id }) {
                    Task { await editor.speakText(at: index) }
                }
                replacing = nil
            }
            Button("Keep it", role: .cancel) { replacing = nil }
        }
    }

    private func row(_ index: Int) -> some View {
        let panel = editor.project.panels[index]
        return HStack(alignment: .top, spacing: 10) {
            Text(editor.project.label(forPanelAt: index))
                .font(.brand(15, .semibold))
                .foregroundStyle(Theme.mute)
                .frame(width: 40, alignment: .leading)
                .padding(.top, 10)
            if let frame = panel.frames.first, let picture = editor.thumbnails[frame.id] {
                // The panel's picture, so a line can be matched to its drawing.
                Button { editor.select(index); editor.tab = .quick } label: {
                    Image(uiImage: picture)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 78, height: 44)
                        .background(Color.white)
                        .overlay(Rectangle().strokeBorder(Theme.line, lineWidth: 1))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Open panel \(editor.project.label(forPanelAt: index)) in Quick")
            }
            Menu {
                Section("Who says it") {
                    Button("Nobody") { editor.setSpeaker(nil, ofPanelAt: index) }
                    ForEach(library.index.cast) { member in
                        Button(member.name) { editor.setSpeaker(member, ofPanelAt: index) }
                    }
                }
                Section("How") {
                    ForEach(LineForm.allCases, id: \.self) { form in
                        Button(form.label) { editor.setLineForm(form, ofPanelAt: index) }
                    }
                }
            } label: {
                Text(speakerLabel(panel)).lineLimit(1).frame(width: 118)
            }
            .buttonStyle(FlatButtonStyle(height: 44, fontSize: 14))
            .accessibilityLabel("Who says the line of panel \(editor.project.label(forPanelAt: index)), and how: \(speakerLabel(panel))")
            TextField("What happens or is said here", text: Binding(get: { panel.text }, set: { editor.setText($0, at: index) }), axis: .vertical)
                .lineLimit(1...4)
                .padding(.vertical, 8)
                .fieldBox()
                .accessibilityLabel("Text for panel \(editor.project.label(forPanelAt: index))")
            if panel.voiceDuration != nil {
                Button(working == panel.id ? "Working" : "Text from the voice") { transcribe(index) }
                    .buttonStyle(FlatButtonStyle(height: 44, fontSize: 15))
                    .disabled(working != nil || workingAll)
                    .accessibilityLabel("Turn the voice of panel \(editor.project.label(forPanelAt: index)) into text")
            }
            if !panel.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Button(editor.speakingPanel == panel.id ? "Speaking" : "Speak it") {
                    if panel.voiceDuration != nil {
                        replacing = panel.id
                    } else {
                        Task { await editor.speakText(at: index) }
                    }
                }
                .buttonStyle(FlatButtonStyle(height: 44, fontSize: 15))
                .disabled(editor.speakingPanel != nil || speakingAll || editor.recorder.isRecording)
                .accessibilityLabel("Have the iPad's voice say the text of panel \(editor.project.label(forPanelAt: index))")
            }
        }
    }

    /// "Anna says", "Ben thinks", "Narration", or "Who?" while nobody is set.
    private func speakerLabel(_ panel: Panel) -> String {
        if panel.lineForm == .told { return "Narration" }
        // A speaker who is no longer in the cast still has a name on the panel's own cut-out.
        guard let name = library.index.cast.first(where: { $0.id == panel.speaker })?.name ?? panel.cutouts.first(where: { $0.member != nil && $0.member == panel.speaker })?.name else {
            return panel.lineForm == .said ? "Who?" : panel.lineForm.label
        }
        return "\(name) \(panel.lineForm.label.lowercased())"
    }

    private func pasteScript() {
        guard let text = UIPasteboard.general.string, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            editor.message = "The clipboard has no text. Copy the script in another app first."
            return
        }
        let made = editor.importScript(text, title: "Pasted script", cast: library.index.cast)
        if made > 0 {
            editor.message = "Made a new scene with \(made) \(made == 1 ? "panel" : "panels")."
        }
    }

    private func speakAll() {
        speakingAll = true
        let ids = unvoiced
        Task {
            for id in ids {
                guard let index = editor.project.panels.firstIndex(where: { $0.id == id }) else { continue }
                // The first problem is likely the same for every panel (no voice on this iPad), so stop there.
                // A panel that was recorded while this ran keeps its recording.
                guard await editor.speakText(at: index, replacing: false) else { break }
            }
            speakingAll = false
        }
    }

    private func transcribe(_ index: Int) {
        let panel = editor.project.panels[index]
        working = panel.id
        Task {
            do {
                let text = try await Transcriber.text(of: editor.voiceURL(at: index))
                if let now = editor.project.panels.firstIndex(where: { $0.id == panel.id }) {
                    editor.setText(text, at: now)
                }
            } catch {
                editor.message = error.localizedDescription
            }
            working = nil
        }
    }

    private func transcribeAll() {
        workingAll = true
        let ids = editor.project.panels.filter { $0.voiceDuration != nil }.map(\.id)
        Task {
            for id in ids {
                guard let index = editor.project.panels.firstIndex(where: { $0.id == id }) else { continue }
                do {
                    let text = try await Transcriber.text(of: editor.voiceURL(at: index))
                    if let now = editor.project.panels.firstIndex(where: { $0.id == id }) {
                        editor.setText(text, at: now)
                    }
                } catch {
                    // The first problem is the same for every panel (not allowed, not available), so stop there.
                    editor.message = error.localizedDescription
                    break
                }
            }
            workingAll = false
        }
    }

    private func readScript(_ result: Result<URL, Error>) {
        do {
            let url = try result.get()
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            let data = try Data(contentsOf: url)
            guard let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else {
                editor.message = "That file is not text."
                return
            }
            let made = editor.importScript(text, title: url.deletingPathExtension().lastPathComponent, cast: library.index.cast)
            if made > 0 {
                editor.message = "Made a new scene with \(made) \(made == 1 ? "panel" : "panels")."
            }
        } catch {
            editor.message = "The file could not be read: \(error.localizedDescription)"
        }
    }
}

/// The card before the first panel and the card after the last.
struct CardsView: View {
    var editor: EditorModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 8) {
                    Text("Title and end cards")
                        .font(.brand(20, .bold))
                        .foregroundStyle(Theme.ink)
                    Spacer(minLength: 8)
                    Button("Back to panels") { editor.tab = .storyboard }
                        .buttonStyle(FlatButtonStyle(kind: .dark, height: 44, fontSize: 15))
                }
                HStack(alignment: .top, spacing: 20) {
                    card(name: "Title card", hint: "Shown before the first panel.", card: editor.project.titleCard, titlePlaceholder: editor.project.title) { editor.setTitleCard($0) }
                    card(name: "End card", hint: "Shown after the last panel.", card: editor.project.endCard, titlePlaceholder: "The end") { editor.setEndCard($0) }
                }
                Text("Cards are plain type on a white page. They are left out when you play a single scene or panel.")
                    .font(.brand(14))
                    .foregroundStyle(Theme.mute)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func card(name: String, hint: String, card: TextCard, titlePlaceholder: String, save: @escaping (TextCard) -> Void) -> some View {
        func changed(_ change: (inout TextCard) -> Void) {
            var copy = card
            change(&copy)
            save(copy)
        }
        return VStack(alignment: .leading, spacing: 8) {
            CheckBox(isOn: card.enabled, label: "\(name), \(Int(card.seconds)) seconds") {
                changed {
                    $0.enabled.toggle()
                    // A card switched on with no text would be a blank white screen.
                    if $0.enabled, $0.text.isEmpty { $0.text = titlePlaceholder }
                }
            }
            // The white page sets the size, as in the video; the text is laid over it.
            Color.white
                .aspectRatio(editor.canvasSize.width / editor.canvasSize.height, contentMode: .fit)
                .overlay {
                    VStack(spacing: 10) {
                        Text(card.text.isEmpty ? " " : card.text)
                            .font(.brand(26, .bold))
                            .foregroundStyle(card.blackPage ? Color.white : Theme.ink)
                            .multilineTextAlignment(.center)
                        if !card.secondLine.isEmpty {
                            Text(card.secondLine)
                                .font(.brand(15))
                                .foregroundStyle(card.blackPage ? Color.white : Theme.ink)
                                .multilineTextAlignment(.center)
                        }
                    }
                    .padding(16)
                }
                .overlay(Rectangle().strokeBorder(Theme.lineStrong, lineWidth: 1))
                .opacity(card.enabled ? 1 : 0.45)
                .accessibilityHidden(true)
            TextField(titlePlaceholder, text: Binding(get: { card.text }, set: { new in changed { $0.text = new } }))
                .fieldBox()
                .accessibilityLabel("\(name) text")
            TextField("Second line (optional)", text: Binding(get: { card.secondLine }, set: { new in changed { $0.secondLine = new } }))
                .fieldBox()
                .accessibilityLabel("\(name) second line")
            CheckBox(isOn: card.blackPage, label: "White words on a black page") {
                changed { $0.blackPage.toggle() }
            }
            HStack(spacing: 6) {
                Button("Shorter") { changed { $0.seconds = max(1, $0.seconds - 1) } }
                    .buttonStyle(FlatButtonStyle(height: 44, fontSize: 15, fill: true))
                    .disabled(card.seconds <= 1)
                Button("Longer") { changed { $0.seconds = min(10, $0.seconds + 1) } }
                    .buttonStyle(FlatButtonStyle(height: 44, fontSize: 15, fill: true))
                    .disabled(card.seconds >= 10)
            }
            Text(hint)
                .font(.brand(14))
                .foregroundStyle(Theme.mute)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The iPad's speech voices, to pick the one "Speak it" uses. Each can be heard first.
struct SpeechVoiceSheet: View {
    var editor: EditorModel
    @Environment(\.dismiss) private var dismiss
    @State private var voices: [TextSpeaker.Voice] = []
    @State private var everyLanguage = false

    /// What a voice says when it is tried: the open panel's own line when it has one.
    private var sample: String {
        let line = editor.currentPanel.text.trimmingCharacters(in: .whitespacesAndNewlines)
        return line.isEmpty ? "This is how I sound." : line
    }

    private var shown: [TextSpeaker.Voice] {
        everyLanguage ? voices : voices.filter(\.isLocal)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Choose a voice")
                .font(.brand(22, .bold))
                .foregroundStyle(Theme.ink)
            Text("These are the speech voices on this iPad. \"Speak it\" uses the one that is dark here. Change it between panels to give each character a voice of its own; the takes already made stay as they are.")
                .font(.brand(15))
                .foregroundStyle(Theme.mute)
                .fixedSize(horizontal: false, vertical: true)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 6) {
                    row(id: nil, name: "The iPad's usual voice", language: "")
                    ForEach(shown) { voice in
                        row(id: voice.id, name: voice.name, language: voice.language)
                    }
                    if shown.isEmpty {
                        Text("This iPad has no speech voice in its own language. Show every language to see the others.")
                            .font(.brand(15))
                            .foregroundStyle(Theme.attention)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            CheckBox(isOn: everyLanguage, label: "Show the voices of every language") {
                everyLanguage.toggle()
            }
            VoiceHelp()
            Button("Done") { dismiss() }
                .buttonStyle(FlatButtonStyle(height: 48, fill: true))
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color.white)
        .presentationDetents([.large])
        .onAppear {
            voices = TextSpeaker.voices()
            // A chosen voice of another language is shown from the start, so the dark row is in view.
            if let id = editor.speechVoice, let chosen = voices.first(where: { $0.id == id }), !chosen.isLocal {
                everyLanguage = true
            }
        }
        .onDisappear { editor.stopHearingSpeechVoice() }
    }

    private func row(id: String?, name: String, language: String) -> some View {
        HStack(spacing: 6) {
            Button { editor.setSpeechVoice(id) } label: {
                HStack(spacing: 8) {
                    Text(verbatim: name)
                    if !language.isEmpty {
                        Text(verbatim: language)
                            .font(.brand(14))
                            .opacity(0.75)
                    }
                    Spacer(minLength: 0)
                }
            }
            .buttonStyle(FlatButtonStyle(kind: editor.speechVoice == id ? .dark : .plain, height: 44, fontSize: 15, fill: true))
            .accessibilityLabel(language.isEmpty ? name : "\(name), \(language)")
            Button("Hear it") { editor.hearSpeechVoice(id, saying: sample) }
                .buttonStyle(FlatButtonStyle(height: 44, fontSize: 15))
                .accessibilityLabel("Hear \(name)")
        }
    }
}

/// Where more speech voices come from. They are added in the iPad's settings, not in the app.
private struct VoiceHelp: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("More voices, and better-sounding versions of these, are added in the iPad's settings: Settings, Accessibility, Read & Speak, Voices (on iPadOS 18 it is Spoken Content in place of Read & Speak). They are in this list the next time it opens.")
                .font(.brand(14))
                .foregroundStyle(Theme.mute)
                .fixedSize(horizontal: false, vertical: true)
            // Opened on 2026-12-22: its part "Change how spoken content sounds" names the Voices setting.
            Link("Apple: Hear iPad speak the screen, selected text, and typing feedback", destination: URL(string: "https://support.apple.com/guide/ipad/hear-whats-on-the-screen-or-typed-ipad9a247097/ipados")!)
                .font(.brand(14))
        }
    }
}
