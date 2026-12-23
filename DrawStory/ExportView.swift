import DrawStoryCore
import SwiftUI

/// Saves the video to Files, always, and posts it to the services that are ticked.
struct ExportView: View {
    var editor: EditorModel
    @Environment(AccountsModel.self) private var accounts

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
    /// Make a smaller copy for Discord when the video is over its size limit.
    @AppStorage("export.fitDiscord") private var fitDiscord = true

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
                            Text(progress).font(.brand(13)).foregroundStyle(Theme.ink)
                        }
                    }
                    Button(postCount > 0 ? "Export and post" : "Export to Files") {
                        Task { await run() }
                    }
                    .buttonStyle(FlatButtonStyle(kind: .accent, height: 52, fontSize: 16, fill: true))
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
    }

    /// The scene of the selected panel.
    private var currentScene: StoryScene? {
        let id = editor.currentPanel.sceneID
        return editor.project.scenes.first { $0.id == id }
    }

    private func saveGIF(scene: UUID?) async {
        running = true
        progress = "Making the GIF"
        results = []
        exported = nil
        do {
            let url = try await editor.exportGIF(scene: scene)
            exported = url
            results = [ResultLine(service: "GIF", succeeded: true, message: "Saved as \(url.lastPathComponent) in \(AppModel.filesLocation) / Exports.", link: nil)]
        } catch {
            results = [ResultLine(service: "GIF", succeeded: false, message: error.localizedDescription, link: nil)]
        }
        running = false
    }

    private func savePicture() {
        results = []
        exported = nil
        do {
            let url = try editor.exportStill()
            exported = url
            results = [ResultLine(service: "Picture", succeeded: true, message: "Saved as \(url.lastPathComponent) in \(AppModel.filesLocation) / Exports.", link: nil)]
        } catch {
            results = [ResultLine(service: "Picture", succeeded: false, message: error.localizedDescription, link: nil)]
        }
    }

    private func saveSubtitles() {
        results = []
        exported = nil
        do {
            let url = try editor.exportSubtitles()
            exported = url
            results = [ResultLine(service: "Subtitles", succeeded: true, message: "Saved as \(url.lastPathComponent) in \(AppModel.filesLocation) / Exports.", link: nil)]
        } catch {
            results = [ResultLine(service: "Subtitles", succeeded: false, message: error.localizedDescription, link: nil)]
        }
    }

    private func saveSheet() {
        results = []
        exported = nil
        do {
            let url = try editor.exportStoryboardSheet()
            exported = url
            results = [ResultLine(service: "Storyboard sheet", succeeded: true, message: "Saved as \(url.lastPathComponent) in \(AppModel.filesLocation) / Exports. To keep a copy in Notes, press \"Share to another app\" below and pick Notes.", link: nil)]
        } catch {
            results = [ResultLine(service: "Storyboard sheet", succeeded: false, message: error.localizedDescription, link: nil)]
        }
    }

    private func megabytes(_ bytes: Int) -> String {
        String(format: "%.1f MB", Double(bytes) / 1_048_576)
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
                Text(verbatim: "MP4, \(editor.exportSize.width) x \(editor.exportSize.height), \(TimeText.short(editor.project.totalDuration))")
                    .font(.brand(13))
                    .foregroundStyle(Theme.mute)
            }
            SectionLabel("Where")
            ForEach(Destination.allCases, id: \.self) { row($0) }
            Text("Files is always saved. A service is used only when it is ticked.")
                .font(.brand(12))
                .foregroundStyle(Theme.mute)
            if editor.canCut(.tall) {
                SectionLabel("Shape of the video").padding(.top, 8)
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
                    ForEach(VideoShape.allCases.filter { $0 == .asDrawn || editor.canCut($0) }, id: \.self) { shape in
                        Button { editor.setShape(shape) } label: { Text(Self.name(of: shape)).fixedSize() }
                            .buttonStyle(FlatButtonStyle(kind: editor.videoShape == shape ? .dark : .plain, height: 40, fontSize: 13, fill: true))
                            .accessibilityLabel(shape.label)
                    }
                }
            }
            if editor.videoShape.hasBands {
                Text(verbatim: "The MP4 is \(editor.exportSize.width) x \(editor.exportSize.height). The whole picture sits in the middle, with a black band above it for a headline and one below it for the captions. Play all shows it. GIFs and pictures keep the picture alone.")
                    .font(.brand(12))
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
                Text(verbatim: "The MP4 is \(editor.exportSize.width) x \(editor.exportSize.height). Dashed lines on the drawing show what stays in. Play all shows the cut. GIFs and pictures keep the whole picture.")
                    .font(.brand(12))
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
                .buttonStyle(FlatButtonStyle(height: 40, fontSize: 13))

            SectionLabel("Other formats").padding(.top, 8)
            HStack(spacing: 8) {
                Button("GIF of the whole video") { Task { await saveGIF(scene: nil) } }
                    .buttonStyle(FlatButtonStyle(height: 40, fontSize: 13))
                if editor.project.scenes.count > 1, let scene = currentScene {
                    Button("GIF of scene \"\(scene.title)\"") { Task { await saveGIF(scene: scene.id) } }
                        .buttonStyle(FlatButtonStyle(height: 40, fontSize: 13))
                }
                Button("Picture of panel \(editor.project.label(forPanelAt: editor.selected))") { savePicture() }
                    .buttonStyle(FlatButtonStyle(height: 40, fontSize: 13))
                Button("Subtitles file") { saveSubtitles() }
                    .buttonStyle(FlatButtonStyle(height: 40, fontSize: 13))
                Button("Storyboard sheet (PDF)") { saveSheet() }
                    .buttonStyle(FlatButtonStyle(height: 40, fontSize: 13))
            }
            .disabled(running)
            Text("Saved in \(AppModel.filesLocation) / Exports. A GIF has no sound. Up to 30 seconds it is 480 pixels wide at 10 pictures a second; up to 1:30 it is 360 pixels wide at 5 pictures a second. The picture is a PNG at full size. The subtitles file (.srt) holds each panel's text with its time; YouTube takes it under Subtitles when you edit the video there. The storyboard sheet is a PDF with every panel's picture, text and length, scene by scene: a copy to read or print, or to share to Notes.")
                .font(.brand(12))
                .foregroundStyle(Theme.mute)
                .fixedSize(horizontal: false, vertical: true)

            if !results.isEmpty {
                SectionLabel("This export").padding(.top, 8)
                ForEach(results) { line in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(line.service)
                            .font(.brand(14, .semibold))
                            .foregroundStyle(Theme.ink)
                        Text(line.message)
                            .font(.brand(13))
                            .foregroundStyle(line.succeeded ? Theme.ink : Theme.attention)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                        if let link = line.link {
                            Link("Open the post", destination: link)
                                .font(.brand(13, .semibold))
                                .frame(minHeight: 32)
                        }
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.white)
                    .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(line.succeeded ? Theme.line : Theme.attention, lineWidth: 1))
                }
                if let exported {
                    ShareLink(item: exported) {
                        Text("Share to another app")
                    }
                    .buttonStyle(FlatButtonStyle(kind: .dark, height: 44))
                }
            }

            if !log.isEmpty {
                SectionLabel("Past posts").padding(.top, 8)
                ForEach(log.prefix(12)) { record in
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text(record.date.formatted(date: .abbreviated, time: .shortened))
                            .font(.brand(12))
                            .foregroundStyle(Theme.mute)
                            .frame(width: 120, alignment: .leading)
                        Text(record.target.isEmpty ? record.service : "\(record.service), \(record.target)")
                            .font(.brand(13, .semibold))
                            .foregroundStyle(Theme.ink)
                            .frame(width: 100, alignment: .leading)
                        Text(record.message)
                            .font(.brand(13))
                            .foregroundStyle(record.succeeded ? Theme.ink : Theme.attention)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        if let link = record.link {
                            Link("Open", destination: link)
                                .font(.brand(13, .semibold))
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
                    .font(.brand(14, .semibold))
                    .foregroundStyle(Theme.ink)
                    .frame(width: 140, alignment: .leading)
                    .frame(minHeight: 44)
            } else {
                CheckBox(isOn: isOn(destination), label: destination.rawValue) { toggle(destination) }
                    .frame(width: 140, alignment: .leading)
            }
            Text(status(destination))
                .font(.brand(13))
                .foregroundStyle(needsSetup(destination) ? Theme.attention : Theme.mute)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button("Options") {
                selected = destination
                formMessage = nil
            }
            .buttonStyle(FlatButtonStyle(kind: selected == destination ? .dark : .plain, height: 40, fontSize: 13))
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
            return "\(AppModel.filesLocation) / Exports"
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
                    .font(.brand(13))
                    .foregroundStyle(Theme.attention)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func label(_ text: String) -> some View {
        Text(text).font(.brand(12)).foregroundStyle(Theme.mute)
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(.brand(13))
            .foregroundStyle(Theme.mute)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func help(_ title: String, _ address: String) -> some View {
        Group {
            if let url = URL(string: address) {
                Link(destination: url) {
                    Text(title)
                        .font(.brand(13, .semibold))
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
                }
            }
        }
    }

    private var filesOptions: some View {
        note("Every export is saved as an MP4 in \(AppModel.filesLocation) / Exports. Nothing else is needed.")
    }

    @ViewBuilder
    private var youTubeOptions: some View {
        if accounts.googleSignedIn {
            note("Signed in to Google. The video goes to that account's YouTube channel.")
            label("Visibility")
            HStack(spacing: 6) {
                ForEach(YouTubePrivacy.allCases, id: \.self) { choice in
                    Button(choice.label) { privacy = choice }
                        .buttonStyle(FlatButtonStyle(kind: privacy == choice ? .dark : .plain, height: 40, fontSize: 13, fill: true))
                }
            }
            CheckBox(isOn: madeForKids, label: "Made for kids") { madeForKids.toggle() }
            note("YouTube allows 100 uploads a day through one Google Cloud project.")
            Button("Sign out of Google") {
                accounts.signOutOfGoogle()
                postYouTube = false
            }
            .buttonStyle(FlatButtonStyle(height: 40, fontSize: 13))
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
                .buttonStyle(FlatButtonStyle(height: 36, fontSize: 13))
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
        CheckBox(isOn: fitDiscord, label: "Shrink the video when it is over 20 MB") {
            fitDiscord.toggle()
        }
        note("Discord refuses files over 20 MB unless the server is boosted. With this ticked, a second, smaller copy is made for Discord and saved in Exports too: first at a lower quality, then at a smaller picture size if needed. The full-size video in Files stays as it is.")
        note("Anyone who has a webhook address can post to that channel, so it is kept in this iPad's keychain.")
    }

    @ViewBuilder
    private var blueskyOptions: some View {
        if let account = accounts.bluesky {
            note("Signed in as \(account.handle).")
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
            .buttonStyle(FlatButtonStyle(height: 40, fontSize: 13))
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
        results = []
        exported = nil
        var records: [PostRecord] = []
        func add(_ service: String, target: String = "", _ succeeded: Bool, _ message: String, link: URL? = nil) {
            results.append(ResultLine(service: target.isEmpty ? service : "\(service), \(target)", succeeded: succeeded, message: message, link: link))
            records.append(PostRecord(service: service, target: target, succeeded: succeeded, message: message, link: link))
        }

        progress = "Making the video"
        do {
            let url = try await editor.exportVideo()
            exported = url
            add("Files", true, "Saved to \(AppModel.filesLocation) / Exports / \(url.lastPathComponent)")

            if postYouTube {
                progress = "Uploading to YouTube"
                do {
                    let token = try await accounts.freshGoogleAccessToken()
                    let outcome = try await YouTubeUploader().upload(video: url, title: title, description: text, privacy: privacy, madeForKids: madeForKids, accessToken: token)
                    add("YouTube", true, outcome.message, link: outcome.link)
                } catch {
                    add("YouTube", false, error.localizedDescription)
                }
            }
            var discordVideo = url
            let limit = DiscordPoster.defaultLimitBytes
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            if !discordIDs.isEmpty, fitDiscord, size > limit {
                progress = "Making a smaller copy for Discord"
                do {
                    // A little under the limit: the post carries the text and the form's own lines as well.
                    let small = try await editor.exportVideo(fitting: limit - 256 * 1024, note: "for Discord")
                    discordVideo = small.url
                    add("Files", true, "The video is \(megabytes(size)), over Discord's 20 MB. Made a smaller copy for Discord: \(small.made.width) x \(small.made.height), \(megabytes(small.made.bytes)), saved as \(small.url.lastPathComponent).")
                } catch {
                    add("Files", false, "A smaller copy for Discord could not be made: \(error.localizedDescription)")
                }
            }
            for target in accounts.discordTargets where discordIDs.contains(target.id) {
                progress = "Posting to Discord, \(target.name)"
                do {
                    let outcome = try await DiscordPoster().post(video: discordVideo, text: text, target: target)
                    add("Discord", target: target.name, true, outcome.message)
                } catch {
                    add("Discord", target: target.name, false, error.localizedDescription)
                }
            }
            if postBluesky, let account = accounts.bluesky {
                progress = "Posting to Bluesky. Its video processing can take a minute."
                do {
                    let outcome = try await BlueskyPoster().post(video: url, text: text, alt: altText.isEmpty ? title : altText, width: editor.project.width, height: editor.project.height, account: account)
                    add("Bluesky", target: account.handle, true, outcome.message, link: outcome.link)
                } catch {
                    add("Bluesky", target: account.handle, false, error.localizedDescription)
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
    }
}
