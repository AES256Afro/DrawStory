import DrawStoryCore
import SwiftUI

/// Saves the video to Files, always, and posts it to the services that are ticked.
struct ExportView: View {
    var editor: EditorModel
    @Environment(AccountsModel.self) private var accounts
    @Environment(ExportPlace.self) private var place
    @Environment(ExportChoices.self) private var choices

    enum Destination: String, CaseIterable {
        case files = "Files"
        case youtube = "YouTube"
        case discord = "Discord"
        case bluesky = "Bluesky"
        case other = "Other apps"
    }

    struct ResultLine: Identifiable {
        let id = UUID()
        var service: String
        var succeeded: Bool
        var message: String
        var link: URL?
    }

    @State private var selected: Destination = .files
    @State private var postYouTube = false
    @State private var postBluesky = false
    @State private var discordIDs: Set<UUID> = []
    @State private var text = ""
    @State private var altText = ""
    @State private var privacy: YouTubePrivacy = .private
    @State private var madeForKids = false
    @State private var running = false
    @State private var progress = ""
    @State private var results: [ResultLine] = []
    @State private var exported: URL?
    @State private var log: [PostRecord] = []
    @State private var channelName = ""
    @State private var webhook = ""
    @State private var threadID = ""
    @State private var handle = ""
    @State private var appPassword = ""
    @State private var clientID = ""
    @State private var formMessage: String?
    @State private var formBusy = false
    @State private var notice: ExportNotice?
    @State private var choosingFolder = false

    var body: some View {
        HStack(spacing: 0) {
            ScrollView {
                left
                    .padding(.horizontal, 20)
                    .padding(.vertical, 16)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            Divider()
            VStack(spacing: 0) {
                ScrollView {
                    right
                        .padding(16)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                Divider()
                VStack(alignment: .leading, spacing: 8) {
                    if running {
                        HStack(spacing: 10) {
                            ProgressView()
                            Text(progress).font(.brand(15)).foregroundStyle(Theme.ink)
                        }
                    }
                    Button(postCount > 0 ? "Export and post" : "Export to Files") {
                        Task { await run() }
                    }
                    .buttonStyle(FlatButtonStyle(kind: .accent, height: 52, fontSize: 17, fill: true))
                    .disabled(running)
                }
                .padding(16)
            }
            .frame(width: 340)
            .background(Color.white)
        }
        .onAppear {
            log = editor.store.postLog(editor.project.id)
            clientID = accounts.googleClientID
        }
        .sheet(item: $notice) { notice in
            ExportNoticeSheet(notice: notice, place: place)
        }
        .fileImporter(isPresented: $choosingFolder, allowedContentTypes: [.folder]) { result in
            if let folder = try? result.get() { place.choose(folder) }
        }
    }

    /// The scene of the selected panel.
    private var currentScene: StoryScene? {
        let id = editor.currentPanel.sceneID
        return editor.project.scenes.first { $0.id == id }
    }

    private func saveGIF(scene: UUID?) async {
        running = true
        progress = "Making the GIF"
        begin()
        do {
            finish("GIF", noun: "GIF", .success(try await editor.exportGIF(scene: scene)))
        } catch {
            finish("GIF", noun: "GIF", .failure(error))
        }
        running = false
    }

    private func savePicture() {
        begin()
        finish("Picture", noun: "picture", Result { try editor.exportStill() })
    }

    private func saveSubtitles() {
        begin()
        finish("Subtitles", noun: "subtitles file", Result { try editor.exportSubtitles() })
    }

    private func saveSheet() {
        begin()
        finish("Storyboard sheet", noun: "storyboard sheet", Result { try editor.exportStoryboardSheet() }, hint: " To keep a copy in Notes, press \"Share to another app\" and pick Notes.")
    }

    /// Clears the last export's lines and lets go of the folder its file went to.
    private func begin() {
        results = []
        exported = nil
        place.release()
    }

    /// Puts a finished file where exports go and says so, in the list and in the notice that pops up.
    private func finish(_ service: String, noun: String, _ made: Result<URL, Error>, hint: String = "") {
        switch made {
        case .success(let url):
            let put = place.deliver(url)
            exported = put.url
            results = [ResultLine(service: service, succeeded: true, message: saved(put) + hint, link: nil)]
            if let problem = put.problem {
                results.append(ResultLine(service: "Folder", succeeded: false, message: problem, link: nil))
            }
            notice = ExportNotice(title: "The \(noun) is saved", lines: results, file: put.url)
        case .failure(let error):
            results = [ResultLine(service: service, succeeded: false, message: error.localizedDescription, link: nil)]
            notice = ExportNotice(title: "The \(noun) could not be made", lines: results, file: nil)
        }
    }

    /// "Saved as Face 2026-12-23 09.10.mp4 (1.2 MB) in On My iPad / DrawStory / Exports."
    private func saved(_ put: ExportPlace.Delivered, picture: ExportedVideo? = nil) -> String {
        let bytes = ((try? FileManager.default.attributesOfItem(atPath: put.url.path))?[.size] as? NSNumber)?.int64Value ?? 0
        let size = ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
        let what = picture.map { "\($0.width) x \($0.height), \(size)" } ?? size
        return "Saved as \(put.url.lastPathComponent) (\(what)) in \(put.place)."
    }

    private func megabytes(_ bytes: Int) -> String {
        String(format: "%.1f MB", Double(bytes) / 1_048_576)
    }

    /// The picture size of the video that is saved, after the choices under Options for Files.
    private var savedSize: (width: Int, height: Int) {
        choices.preset(for: .files).size(for: editor.exportSize)
    }

    private var postCount: Int {
        (postYouTube ? 1 : 0) + (postBluesky ? 1 : 0) + discordIDs.count
    }

    // MARK: Left: where, results, history

    private var left: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text("Export")
                    .font(.brand(20, .bold))
                    .foregroundStyle(Theme.ink)
                Text(verbatim: "MP4, \(savedSize.width) x \(savedSize.height), \(TimeText.short(editor.project.totalDuration))")
                    .font(.brand(15))
                    .foregroundStyle(Theme.mute)
            }
            SectionLabel("Where")
            ForEach(Destination.allCases, id: \.self) { row($0) }
            Text("Files is always saved. A service is used only when it is ticked.")
                .font(.brand(14))
                .foregroundStyle(Theme.mute)
            if editor.canCut(.tall) {
                SectionLabel("Shape of the video").padding(.top, 8)
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
                    ForEach(VideoShape.allCases.filter { $0 == .asDrawn || editor.canCut($0) }, id: \.self) { shape in
                        Button { editor.setShape(shape) } label: { Text(Self.name(of: shape)).fixedSize() }
                            .buttonStyle(FlatButtonStyle(kind: editor.videoShape == shape ? .dark : .plain, height: 44, fontSize: 15, fill: true))
                            .accessibilityLabel(shape.label)
                    }
                }
            }
            if editor.videoShape.hasBands {
                Text(verbatim: "The MP4 is \(savedSize.width) x \(savedSize.height). The whole picture sits in the middle, with a black band above it for a headline and one below it for the captions. Play all shows it. GIFs and pictures keep the picture alone.")
                    .font(.brand(14))
                    .foregroundStyle(Theme.mute)
                    .fixedSize(horizontal: false, vertical: true)
                TextField("Headline over the picture, for the whole video", text: Binding(get: { editor.project.headline }, set: { editor.setHeadline($0) }), axis: .vertical)
                    .lineLimit(1...3)
                    .padding(.vertical, 8)
                    .fieldBox()
                    .accessibilityLabel("Headline over the picture")
            }
            SectionLabel("In the video").padding(.top, 8)
            if editor.videoShape.cutsPicture {
                Text(verbatim: "The MP4 is \(savedSize.width) x \(savedSize.height). Dashed lines on the drawing show what stays in. Play all shows the cut. GIFs and pictures keep the whole picture.")
                    .font(.brand(14))
                    .foregroundStyle(Theme.mute)
                    .fixedSize(horizontal: false, vertical: true)
            }
            CheckBox(isOn: editor.project.showCaptions, label: "Each panel's text as a caption") {
                editor.setShowCaptions(!editor.project.showCaptions)
            }
            if editor.project.showCaptions {
                CheckBox(isOn: editor.project.wordCaptions, label: "One word at a time, in capitals, in step with the voice") {
                    editor.setWordCaptions(!editor.project.wordCaptions)
                }
                .padding(.leading, 34)
            }
            CheckBox(isOn: editor.project.titleCard.enabled, label: "Title card" + (editor.project.titleCard.text.isEmpty ? "" : ": \(editor.project.titleCard.text)")) {
                var card = editor.project.titleCard
                card.enabled.toggle()
                if card.enabled, card.text.isEmpty { card.text = editor.project.title }
                editor.setTitleCard(card)
            }
            CheckBox(isOn: editor.project.endCard.enabled, label: "End card" + (editor.project.endCard.text.isEmpty ? "" : ": \(editor.project.endCard.text)")) {
                var card = editor.project.endCard
                card.enabled.toggle()
                editor.setEndCard(card)
            }
            Button("Change the cards") { editor.tab = .cards }
                .buttonStyle(FlatButtonStyle(height: 44, fontSize: 15))

            SectionLabel("Other formats").padding(.top, 8)
            // As many across as fit: with a second scene there are five, which one row does not hold.
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 8)], alignment: .leading, spacing: 8) {
                Button("GIF of the whole video") { Task { await saveGIF(scene: nil) } }
                    .buttonStyle(FlatButtonStyle(height: 44, fontSize: 15, fill: true))
                if editor.project.scenes.count > 1, let scene = currentScene {
                    Button("GIF of scene \"\(scene.title)\"") { Task { await saveGIF(scene: scene.id) } }
                        .buttonStyle(FlatButtonStyle(height: 44, fontSize: 15, fill: true))
                }
                Button("Picture of panel \(editor.project.label(forPanelAt: editor.selected))") { savePicture() }
                    .buttonStyle(FlatButtonStyle(height: 44, fontSize: 15, fill: true))
                Button("Subtitles file") { saveSubtitles() }
                    .buttonStyle(FlatButtonStyle(height: 44, fontSize: 15, fill: true))
                Button("Storyboard sheet (PDF)") { saveSheet() }
                    .buttonStyle(FlatButtonStyle(height: 44, fontSize: 15, fill: true))
            }
            .disabled(running)
            Text("Saved in \(place.text). A GIF has no sound. Up to 30 seconds it is 480 pixels wide at 10 pictures a second; up to 1:30 it is 360 pixels wide at 5 pictures a second. The picture is a PNG at full size. The subtitles file (.srt) holds each panel's text with its time; YouTube takes it under Subtitles when you edit the video there. The storyboard sheet is a PDF with every panel's picture, text and length, scene by scene: a copy to read or print, or to share to Notes.")
                .font(.brand(14))
                .foregroundStyle(Theme.mute)
                .fixedSize(horizontal: false, vertical: true)

            if !results.isEmpty {
                SectionLabel("This export").padding(.top, 8)
                ForEach(results) { ExportResultBox(line: $0) }
                if let exported {
                    ShareLink(item: exported) {
                        Text("Share to another app")
                    }
                    .buttonStyle(FlatButtonStyle(kind: .dark, height: 44))
                    if let files = FilesLink.folder(of: exported) {
                        Button("Show in Files") { UIApplication.shared.open(files) }
                            .buttonStyle(FlatButtonStyle(height: 44))
                            .accessibilityLabel("Open the folder this export is in, in the Files app")
                    }
                }
            }

            if !log.isEmpty {
                SectionLabel("Past posts").padding(.top, 8)
                ForEach(log.prefix(12)) { record in
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text(record.date.formatted(date: .abbreviated, time: .shortened))
                            .font(.brand(14))
                            .foregroundStyle(Theme.mute)
                            .frame(width: 120, alignment: .leading)
                        Text(record.target.isEmpty ? record.service : "\(record.service), \(record.target)")
                            .font(.brand(15, .semibold))
                            .foregroundStyle(Theme.ink)
                            .frame(width: 100, alignment: .leading)
                        Text(record.message)
                            .font(.brand(15))
                            .foregroundStyle(record.succeeded ? Theme.ink : Theme.attention)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        if let link = record.link {
                            Link("Open", destination: link)
                                .font(.brand(15, .semibold))
                        }
                    }
                    .padding(.vertical, 6)
                    Divider()
                }
            }
        }
    }

    /// A short name for a shape, to fit a button. The full one is read out.
    private static func name(of shape: VideoShape) -> String {
        switch shape {
        case .asDrawn: return "As drawn"
        case .tall: return "Tall, cut"
        case .square: return "Square, cut"
        case .tallBands: return "Tall, with bands"
        case .squareBands: return "Square, with bands"
        }
    }

    private func row(_ destination: Destination) -> some View {
        HStack(spacing: 12) {
            if destination == .other {
                Text(destination.rawValue)
                    .font(.brand(16, .semibold))
                    .foregroundStyle(Theme.ink)
                    .frame(width: 140, alignment: .leading)
                    .frame(minHeight: 44)
            } else {
                CheckBox(isOn: isOn(destination), label: destination.rawValue) { toggle(destination) }
                    .frame(width: 140, alignment: .leading)
            }
            Text(status(destination))
                .font(.brand(15))
                .foregroundStyle(needsSetup(destination) ? Theme.attention : Theme.mute)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button("Options") {
                selected = destination
                formMessage = nil
            }
            .buttonStyle(FlatButtonStyle(kind: selected == destination ? .dark : .plain, height: 44, fontSize: 15))
            .accessibilityLabel("Options for \(destination.rawValue)")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 4)
        .background(Color.white)
        .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(isOn(destination) ? Theme.ink : Theme.line, lineWidth: isOn(destination) ? 2 : 1))
    }

    private func isOn(_ destination: Destination) -> Bool {
        switch destination {
        case .files: return true
        case .youtube: return postYouTube
        case .discord: return !discordIDs.isEmpty
        case .bluesky: return postBluesky
        case .other: return false
        }
    }

    private func needsSetup(_ destination: Destination) -> Bool {
        switch destination {
        case .youtube: return !accounts.googleSignedIn
        case .discord: return accounts.discordTargets.isEmpty
        case .bluesky: return accounts.bluesky == nil
        case .files, .other: return false
        }
    }

    private func status(_ destination: Destination) -> String {
        switch destination {
        case .files:
            return place.title
        case .youtube:
            return accounts.googleSignedIn ? "Signed in. Uploads as \(privacy.label.lowercased())." : "Needs a Google sign-in. See Options."
        case .discord:
            let total = accounts.discordTargets.count
            return total == 0 ? "Needs a webhook address. See Options." : "\(discordIDs.count) of \(total) \(total == 1 ? "channel" : "channels") ticked"
        case .bluesky:
            return accounts.bluesky.map { "Signed in as \($0.handle)." } ?? "Needs an app password. See Options."
        case .other:
            return "After the export, Share hands the video to any installed app, such as Facebook or X."
        }
    }

    private func toggle(_ destination: Destination) {
        formMessage = nil
        switch destination {
        case .files, .other:
            selected = destination
        case .youtube:
            if accounts.googleSignedIn { postYouTube.toggle() } else { selected = .youtube }
        case .bluesky:
            if accounts.bluesky != nil { postBluesky.toggle() } else { selected = .bluesky }
        case .discord:
            if accounts.discordTargets.isEmpty {
                selected = .discord
            } else {
                discordIDs = discordIDs.isEmpty ? Set(accounts.discordTargets.map(\.id)) : []
            }
        }
    }

    // MARK: Right: text and the chosen destination's options

    private var right: some View {
        VStack(alignment: .leading, spacing: 10) {
            label("Title")
            TextField("Title", text: Binding(get: { editor.project.title }, set: { editor.setTitle($0) }))
                .fieldBox()
            label("Text posted with it (\(text.count) characters)")
            TextField("Optional", text: $text, axis: .vertical)
                .lineLimit(2...4)
                .padding(.vertical, 8)
                .fieldBox()
            Divider().padding(.vertical, 4)
            SectionLabel("Options: \(selected.rawValue)")
            switch selected {
            case .files: filesOptions
            case .youtube: youTubeOptions
            case .discord: discordOptions
            case .bluesky: blueskyOptions
            case .other: note("Export first. Then \"Share to another app\" opens the share sheet with the video, and the app you pick does the posting.")
            }
            if let formMessage {
                Text(formMessage)
                    .font(.brand(15))
                    .foregroundStyle(Theme.attention)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func label(_ text: String) -> some View {
        Text(text).font(.brand(14)).foregroundStyle(Theme.mute)
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(.brand(15))
            .foregroundStyle(Theme.mute)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func help(_ title: String, _ address: String) -> some View {
        Group {
            if let url = URL(string: address) {
                Link(destination: url) {
                    Text(title)
                        .font(.brand(15, .semibold))
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                }
            }
        }
    }

    /// Picture size, quality and file size of the video made for one place.
    @ViewBuilder
    private func presetControls(_ target: ExportTarget) -> some View {
        let preset = choices.preset(for: target)
        let size = preset.size(for: editor.exportSize)
        label(target == .files ? "The saved video" : "The video made for \(target.label)")
        Text(verbatim: "\(size.width) x \(size.height), \(preset.quality.label.lowercased()) quality, " + (preset.megabytes.map { "at most \($0) MB" } ?? "no size limit"))
            .font(.brand(16, .semibold))
            .foregroundStyle(Theme.ink)
            .fixedSize(horizontal: false, vertical: true)
        label("Picture size, along the longer side")
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 4), spacing: 6) {
            ForEach(ExportPreset.longSides, id: \.self) { side in
                Button {
                    var next = preset
                    next.longSide = side
                    choices.set(next, for: target)
                } label: { Text(verbatim: side.map { "\($0)" } ?? "Full").fixedSize() }
                    .buttonStyle(FlatButtonStyle(kind: preset.longSide == side ? .dark : .plain, height: 44, fontSize: 15, fill: true))
                    .accessibilityLabel(Text(verbatim: side.map { "Picture size \($0) pixels" } ?? "Picture size as drawn"))
            }
        }
        label("Quality")
        HStack(spacing: 6) {
            ForEach(ExportQuality.allCases, id: \.self) { quality in
                Button(quality.label) {
                    var next = preset
                    next.quality = quality
                    choices.set(next, for: target)
                }
                .buttonStyle(FlatButtonStyle(kind: preset.quality == quality ? .dark : .plain, height: 44, fontSize: 15, fill: true))
                .accessibilityLabel("\(quality.label) quality")
            }
        }
        label("File size, at most")
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3), spacing: 6) {
            ForEach(ExportPreset.limits, id: \.self) { limit in
                Button {
                    var next = preset
                    next.megabytes = limit
                    choices.set(next, for: target)
                } label: { Text(verbatim: limit.map { "\($0) MB" } ?? "No limit").fixedSize() }
                    .buttonStyle(FlatButtonStyle(kind: preset.megabytes == limit ? .dark : .plain, height: 44, fontSize: 15, fill: true))
                    .accessibilityLabel(Text(verbatim: limit.map { "File size at most \($0) megabytes" } ?? "No file size limit"))
            }
        }
        if preset != target.usual {
            Button(target == .files ? "Back to full size and quality" : "Back to the usual for \(target.label)") { choices.set(target.usual, for: target) }
                .buttonStyle(FlatButtonStyle(height: 44, fontSize: 15, fill: true))
        }
    }

    @ViewBuilder
    private var filesOptions: some View {
        // Where the file goes comes first: it is the first thing asked about an export.
        label("Exported files go to")
        Text(place.title)
            .font(.brand(16, .semibold))
            .foregroundStyle(Theme.ink)
            .fixedSize(horizontal: false, vertical: true)
        Button(place.folderName == nil ? "Choose another folder" : "Choose a different folder") { choosingFolder = true }
            .buttonStyle(FlatButtonStyle(fill: true))
        if place.folderName != nil {
            Button("Back to the app's own folder") { place.useAppFolder() }
                .buttonStyle(FlatButtonStyle(fill: true))
        }
        if let problem = place.problem {
            Text(problem)
                .font(.brand(15))
                .foregroundStyle(Theme.attention)
                .fixedSize(horizontal: false, vertical: true)
        }
        note("Any folder in Files works: iCloud Drive, On My iPad, another app's storage such as Google Drive. With a folder chosen, exports are moved there when they are done and nothing stays in \(ExportPlace.appFolder). A file that is already there is never replaced.")
        Divider().padding(.vertical, 4)
        presetControls(.files)
        label("Make the saved video like the one for")
        // Two across: four names side by side are wider than the column once the type is turned up.
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
            ForEach([ExportTarget.youtube, .discord, .bluesky, .x], id: \.self) { target in
                Button { choices.set(choices.preset(for: target), for: .files) } label: { Text(target.label).fixedSize() }
                    .buttonStyle(FlatButtonStyle(kind: choices.preset(for: .files) == choices.preset(for: target) ? .dark : .plain, height: 44, fontSize: 15, fill: true))
            }
        }
        note("For a file you post yourself, through \"Share to another app\" or from Files. X has no direct posting here, so this is how a video is made for it.")
    }

    @ViewBuilder
    private var youTubeOptions: some View {
        if accounts.googleSignedIn {
            note("Signed in to Google. The video goes to that account's YouTube channel.")
            presetControls(.youtube)
            note("YouTube makes its own smaller versions of an upload, so it gets the video at full size unless you choose less.")
            label("Visibility")
            HStack(spacing: 6) {
                ForEach(YouTubePrivacy.allCases, id: \.self) { choice in
                    Button(choice.label) { privacy = choice }
                        .buttonStyle(FlatButtonStyle(kind: privacy == choice ? .dark : .plain, height: 44, fontSize: 15, fill: true))
                }
            }
            CheckBox(isOn: madeForKids, label: "Made for kids") { madeForKids.toggle() }
            note("YouTube allows 100 uploads a day through one Google Cloud project.")
            Button("Sign out of Google") {
                accounts.signOutOfGoogle()
                postYouTube = false
            }
            .buttonStyle(FlatButtonStyle(height: 44, fontSize: 15))
        } else {
            note("YouTube takes uploads only from an app registered with Google. That registration is yours, is free, and is done once:")
            help("1. Turn on \"YouTube Data API v3\" in a Google Cloud project", "https://console.cloud.google.com/apis/library/youtube.googleapis.com")
            help("2. Create an OAuth client: Application type iOS, Bundle ID \(Bundle.main.bundleIdentifier ?? "com.drawstory.app")", "https://console.cloud.google.com/auth/clients")
            help("3. While the project is in Testing, add your own Google account as a test user", "https://console.cloud.google.com/auth/audience")
            note("4. Copy the client ID (it ends in .apps.googleusercontent.com) and paste it here.")
            TextField("Client ID", text: $clientID)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .fieldBox()
            Button(formBusy ? "Waiting for Google" : "Sign in with Google") {
                Task { await signInToGoogle() }
            }
            .buttonStyle(FlatButtonStyle(kind: .dark, fill: true))
            .disabled(formBusy || GoogleOAuth.redirectScheme(clientID: clientID) == nil)
            help("Google's guide to these steps", "https://developers.google.com/youtube/data/guides/authentication")
        }
    }

    @ViewBuilder
    private var discordOptions: some View {
        presetControls(.discord)
        help("Discord takes files up to 20 MB without Nitro (its File Attachments FAQ, read on 2026-12-23)", "https://support.discord.com/hc/en-us/articles/25444343291031-File-Attachments-FAQ")
        note("The video for Discord is made on its own, at the size, quality and file size above, and is saved next to the full one. A small file plays at once and keeps the channel light. To fit the file size, the picture first gets a lower quality and then, if needed, fewer pixels; the sound stays as it is.")
        Divider().padding(.vertical, 4)
        ForEach(accounts.discordTargets) { target in
            HStack(spacing: 8) {
                CheckBox(isOn: discordIDs.contains(target.id), label: target.name) {
                    if discordIDs.contains(target.id) { discordIDs.remove(target.id) } else { discordIDs.insert(target.id) }
                }
                Spacer(minLength: 4)
                Button("Remove") {
                    discordIDs.remove(target.id)
                    accounts.removeDiscordTarget(target.id)
                }
                .buttonStyle(FlatButtonStyle(height: 44, fontSize: 15))
                .accessibilityLabel("Remove \(target.name)")
            }
        }
        label(accounts.discordTargets.isEmpty ? "Add a channel" : "Add another channel")
        TextField("Name to show here, such as #animation", text: $channelName)
            .autocorrectionDisabled()
            .fieldBox()
        TextField("Webhook address", text: $webhook)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .keyboardType(.URL)
            .fieldBox()
        TextField("Thread ID (optional)", text: $threadID)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .fieldBox()
        Button("Save channel") { saveChannel() }
            .buttonStyle(FlatButtonStyle(kind: .dark, fill: true))
            .disabled(webhook.trimmingCharacters(in: .whitespaces).isEmpty)
        help("Where to get a webhook address: in Discord open Server Settings, Integrations, Webhooks, New Webhook, pick the channel, Copy Webhook URL", "https://support.discord.com/hc/en-us/articles/228383668-Intro-to-Webhooks")
        note("Anyone who has a webhook address can post to that channel, so it is kept in this iPad's keychain.")
    }

    @ViewBuilder
    private var blueskyOptions: some View {
        if let account = accounts.bluesky {
            note("Signed in as \(account.handle).")
            presetControls(.bluesky)
            note("Bluesky checks a video's length and size itself. If it refuses one, choose a smaller file size here.")
            label("Description of the video for people who cannot see it")
            TextField("Optional", text: $altText, axis: .vertical)
                .lineLimit(1...3)
                .padding(.vertical, 8)
                .fieldBox()
            note("Bluesky allows 300 characters of text. The account needs a confirmed email address to post video.")
            Button("Remove this account") {
                accounts.removeBluesky()
                postBluesky = false
            }
            .buttonStyle(FlatButtonStyle(height: 44, fontSize: 15))
        } else {
            note("Bluesky posts with an app password: a separate password for one app, which you can delete again at any time.")
            help("Make an app password at Bluesky: Settings, Privacy and security, App passwords, Add App Password", "https://bsky.app/settings/app-passwords")
            TextField("Handle, such as you.bsky.social", text: $handle)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .fieldBox()
            SecureField("App password", text: $appPassword)
                .fieldBox()
            Button(formBusy ? "Checking" : "Save and check") {
                Task { await saveBluesky() }
            }
            .buttonStyle(FlatButtonStyle(kind: .dark, fill: true))
            .disabled(formBusy || handle.isEmpty || appPassword.isEmpty)
            note("Use an app password here, not the account's main password. It is kept in this iPad's keychain.")
        }
    }

    // MARK: Account actions

    private func saveChannel() {
        do {
            try accounts.addDiscordTarget(name: channelName, webhook: webhook, threadID: threadID)
            if let added = accounts.discordTargets.last {
                discordIDs.insert(added.id)
            }
            channelName = ""
            webhook = ""
            threadID = ""
            formMessage = nil
        } catch {
            formMessage = error.localizedDescription
        }
    }

    private func saveBluesky() async {
        formBusy = true
        formMessage = nil
        do {
            try await accounts.saveBluesky(handle: handle, appPassword: appPassword)
            handle = ""
            appPassword = ""
            postBluesky = true
        } catch {
            formMessage = error.localizedDescription
        }
        formBusy = false
    }

    private func signInToGoogle() async {
        formBusy = true
        formMessage = nil
        accounts.setGoogleClientID(clientID)
        do {
            try await accounts.signInToGoogle()
            postYouTube = true
        } catch {
            formMessage = error.localizedDescription
        }
        formBusy = false
    }

    // MARK: Export

    private func run() async {
        formMessage = nil
        let title = editor.project.title
        if postBluesky, text.count > BlueskyPoster.textLimit {
            selected = .bluesky
            formMessage = "The text is \(text.count) characters. Bluesky allows \(BlueskyPoster.textLimit). Shorten it or untick Bluesky."
            return
        }
        if postYouTube, title.count > YouTubeUploader.titleLimit {
            selected = .youtube
            formMessage = "The title is \(title.count) characters. YouTube allows \(YouTubeUploader.titleLimit)."
            return
        }

        running = true
        begin()
        var made = false
        var records: [PostRecord] = []
        func add(_ service: String, target: String = "", _ succeeded: Bool, _ message: String, link: URL? = nil) {
            results.append(ResultLine(service: target.isEmpty ? service : "\(service), \(target)", succeeded: succeeded, message: message, link: link))
            records.append(PostRecord(service: service, target: target, succeeded: succeeded, message: message, link: link))
        }

        // One file for each different way of making the video. Two places with the same choices share a file.
        var files: [(preset: ExportPreset, url: URL, made: ExportedVideo)] = []
        func file(for target: ExportTarget) async throws -> (url: URL, made: ExportedVideo) {
            let preset = choices.preset(for: target)
            if let have = files.first(where: { $0.preset == preset }) { return (have.url, have.made) }
            progress = target == .files ? "Making the video" : "Making the video for \(target.label)"
            let new = try await editor.exportVideo(preset: preset, note: target == .files ? nil : "for \(target.label)")
            files.append((preset, new.url, new.made))
            if target != .files {
                add("Files", true, "Made for \(target.label): \(new.made.width) x \(new.made.height), \(megabytes(new.made.bytes)), saved as \(new.url.lastPathComponent).")
            }
            return new
        }

        do {
            let main = try await file(for: .files)
            exported = main.url
            made = true

            if postYouTube {
                do {
                    let video = try await file(for: .youtube)
                    progress = "Uploading to YouTube"
                    let token = try await accounts.freshGoogleAccessToken()
                    let outcome = try await YouTubeUploader().upload(video: video.url, title: title, description: text, privacy: privacy, madeForKids: madeForKids, accessToken: token)
                    add("YouTube", true, outcome.message, link: outcome.link)
                } catch {
                    add("YouTube", false, error.localizedDescription)
                }
            }
            if !discordIDs.isEmpty {
                do {
                    let video = try await file(for: .discord)
                    for target in accounts.discordTargets where discordIDs.contains(target.id) {
                        progress = "Posting to Discord, \(target.name)"
                        do {
                            let outcome = try await DiscordPoster().post(video: video.url, text: text, target: target)
                            add("Discord", target: target.name, true, outcome.message)
                        } catch {
                            add("Discord", target: target.name, false, error.localizedDescription)
                        }
                    }
                } catch {
                    add("Discord", false, "The video for Discord could not be made. \(error.localizedDescription)")
                }
            }
            if postBluesky, let account = accounts.bluesky {
                do {
                    let video = try await file(for: .bluesky)
                    progress = "Posting to Bluesky. Its video processing can take a minute."
                    let outcome = try await BlueskyPoster().post(video: video.url, text: text, alt: altText.isEmpty ? title : altText, width: video.made.width, height: video.made.height, account: account)
                    add("Bluesky", target: account.handle, true, outcome.message, link: outcome.link)
                } catch {
                    add("Bluesky", target: account.handle, false, error.localizedDescription)
                }
            }
            // The posts read the files from the app's own folder. They go to the picked folder once the posts are done.
            let put = place.deliver(main.url)
            exported = put.url
            results.insert(ResultLine(service: "Files", succeeded: true, message: saved(put, picture: main.made), link: nil), at: 0)
            records.insert(PostRecord(service: "Files", target: "", succeeded: true, message: saved(put, picture: main.made), link: nil), at: 0)
            if let problem = put.problem {
                add("Folder", false, problem)
            } else {
                for extra in files.dropFirst() {
                    _ = place.deliver(extra.url)
                }
            }
        } catch {
            add("Files", false, "The video could not be made: \(error.localizedDescription)")
        }

        do {
            try editor.store.appendToPostLog(records, project: editor.project.id)
            editor.touch()
        } catch {
            formMessage = "The history could not be saved: \(error.localizedDescription)"
        }
        log = editor.store.postLog(editor.project.id)
        running = false
        let outcome: String
        if !made {
            outcome = "The video could not be made"
        } else if results.contains(where: { !$0.succeeded }) {
            outcome = "The video is saved, but not everything worked"
        } else {
            outcome = results.count > 1 ? "The video is saved and posted" : "The video is saved"
        }
        notice = ExportNotice(title: outcome, lines: results, file: made ? exported : nil)
    }
}
