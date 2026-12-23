import AVFoundation
import AVKit
import DrawStoryCore
import SwiftUI

/// Plays the finished video for "Play all". The file is a temporary copy and is removed on close.
struct PreviewPlayer: View {
    let url: URL
    @Environment(\.dismiss) private var dismiss
    @State private var player: AVPlayer?

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.black.ignoresSafeArea()
            if let player {
                VideoPlayer(player: player)
            }
            Button("Close") { dismiss() }
                .buttonStyle(FlatButtonStyle())
                .padding(20)
        }
        .onAppear {
            try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
            try? AVAudioSession.sharedInstance().setActive(true)
            let player = AVPlayer(url: url)
            self.player = player
            player.play()
        }
        .onDisappear {
            player?.pause()
            try? FileManager.default.removeItem(at: url)
        }
    }
}

/// What the notice after an export shows.
struct ExportNotice: Identifiable {
    let id = UUID()
    var title: String
    var lines: [ExportView.ResultLine]
    /// The exported file, when one was made.
    var file: URL?
}

/// One line of an export's outcome: what was saved or posted, or why not.
struct ExportResultBox: View {
    var line: ExportView.ResultLine

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(line.service)
                .font(.brand(16, .semibold))
                .foregroundStyle(Theme.ink)
            Text(line.message)
                .font(.brand(15))
                .foregroundStyle(line.succeeded ? Theme.ink : Theme.attention)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
            if let link = line.link {
                Link("Open the post", destination: link)
                    .font(.brand(15, .semibold))
                    .frame(minHeight: 44)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white)
        .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(line.succeeded ? Theme.line : Theme.attention, lineWidth: 1))
    }
}

/// Pops up when an export is done: what was made, where it is, and what can be done with it next.
struct ExportNoticeSheet: View {
    var notice: ExportNotice
    var place: ExportPlace
    @Environment(\.dismiss) private var dismiss
    @State private var choosingFolder = false
    @State private var copies: [ExportView.ResultLine] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(notice.title)
                .font(.brand(22, .bold))
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(notice.lines) { ExportResultBox(line: $0) }
                    ForEach(copies) { ExportResultBox(line: $0) }
                }
            }
            // The notice is as tall as its lines, up to a point; a post to many channels scrolls.
            .frame(maxHeight: 340)
            .fixedSize(horizontal: false, vertical: true)
            if let file = notice.file {
                ShareLink(item: file) {
                    Text("Share to another app")
                }
                .buttonStyle(FlatButtonStyle(kind: .dark, height: 48, fill: true))
                Button("Save a copy in another folder") { choosingFolder = true }
                    .buttonStyle(FlatButtonStyle(height: 48, fill: true))
                if let folder = FilesLink.folder(of: file) {
                    Button("Show in Files") { UIApplication.shared.open(folder) }
                        .buttonStyle(FlatButtonStyle(height: 48, fill: true))
                        .accessibilityLabel("Open the folder this export is in, in the Files app")
                }
            }
            Button("Done") { dismiss() }
                .buttonStyle(FlatButtonStyle(kind: .accent, height: 48, fill: true))
            Text("To change where exports go: Export, then Options next to Files.")
                .font(.brand(14))
                .foregroundStyle(Theme.mute)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(24)
        .frame(width: 520)
        .background(Color.white)
        .presentationSizing(.fitted)
        .fileImporter(isPresented: $choosingFolder, allowedContentTypes: [.folder]) { result in
            guard let folder = try? result.get(), let file = notice.file else { return }
            let saved = place.saveCopy(of: file, into: folder)
            copies.append(ExportView.ResultLine(service: "Copy", succeeded: saved.succeeded, message: saved.message, link: nil))
        }
    }
}

/// The link that opens a file's folder in the Files app.
enum FilesLink {
    /// nil for a file outside this app's own Documents folder: Files opens such a link only for a place it
    /// shows under "On My iPad", and an export moved to a folder picked elsewhere is not one.
    static func folder(of file: URL) -> URL? {
        guard file.path.contains("/Documents/"),
              let path = file.deletingLastPathComponent().path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) else { return nil }
        return URL(string: "shareddocuments://" + path)
    }
}
