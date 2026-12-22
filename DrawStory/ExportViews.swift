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
