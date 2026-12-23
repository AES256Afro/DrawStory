import AVFoundation
import DrawStoryCore
import Observation
import UIKit

/// The playhead of "Play and mix": where it stands, the video's picture there, and playing on from there in
/// place, with the sound. The picture comes from the same painter the exporter uses, so a moment looks here as it
/// will in the file.
@Observable @MainActor
final class TimelinePlayer {
    /// Seconds into the video.
    private(set) var time: Double = 0
    /// The video's picture at the playhead. nil while the screen shows the open panel for editing.
    private(set) var image: UIImage?
    private(set) var isPlaying = false
    /// True while the sound is being mixed before the first play.
    private(set) var isPreparing = false
    /// True from the first move of the playhead until the screen goes back to the open panel.
    private(set) var isShowingMoment = false

    @ObservationIgnored private var moments: StoryMoments?
    @ObservationIgnored private var sound: URL?
    @ObservationIgnored private var soundAsked = false
    @ObservationIgnored private var audio: AVAudioPlayer?
    @ObservationIgnored private var ticking: Task<Void, Never>?
    @ObservationIgnored private var painting = false
    @ObservationIgnored private var wanted: Double?

    /// Moves the playhead and shows the video's picture there.
    func move(to seconds: Double, editor: EditorModel) {
        stopPlaying()
        show(seconds, editor: editor)
    }

    /// Puts the playhead somewhere without leaving the open panel's own picture, as when a panel is picked.
    func place(at seconds: Double) {
        stopPlaying()
        time = max(seconds, 0)
    }

    /// Plays on from the playhead: the picture in place, with the sound. At the end of the video it starts again
    /// from the beginning.
    func play(editor: EditorModel) async {
        guard !isPlaying, !isPreparing else { return }
        editor.pause()
        isPreparing = true
        let moments = self.moments ?? editor.makeMoments()
        self.moments = moments
        if !soundAsked {
            soundAsked = true
            do {
                sound = try await editor.mixPreviewSound()
            } catch {
                editor.message = "The sound could not be prepared, so the picture plays without it: \(error.localizedDescription)"
            }
        }
        isPreparing = false
        // The project can have changed while the sound was mixed. What was made is then out of date.
        guard self.moments === moments else { return }
        let start = time >= moments.duration - 0.05 ? 0 : time
        time = start
        isShowingMoment = true
        if let sound, let audio = try? AVAudioPlayer(contentsOf: sound), start < audio.duration {
            try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
            try? AVAudioSession.sharedInstance().setActive(true)
            audio.currentTime = start
            audio.play()
            self.audio = audio
        }
        isPlaying = true
        let began = Date()
        ticking = Task { [weak self] in
            // The playhead goes by the clock and not by the sound: the sound file ends with its last sound,
            // which can be well before the last panel.
            while !Task.isCancelled {
                guard let self else { return }
                let now = start + Date().timeIntervalSince(began)
                if now >= moments.duration {
                    self.time = moments.duration
                    self.paint()
                    self.stopPlaying()
                    return
                }
                self.time = now
                self.paint()
                try? await Task.sleep(nanoseconds: 50_000_000)
            }
        }
    }

    func pause() {
        stopPlaying()
    }

    /// Goes back to showing the open panel for editing. The playhead stays where it is.
    func showPanel() {
        stopPlaying()
        isShowingMoment = false
        image = nil
    }

    /// Called when the project changed: what was painted and mixed no longer matches it.
    func projectChanged(editor: EditorModel) {
        stopPlaying()
        moments = nil
        forgetSound()
        if isShowingMoment {
            show(time, editor: editor)
        }
    }

    /// Called when the screen is left.
    func close() {
        stopPlaying()
        moments = nil
        forgetSound()
    }

    private func show(_ seconds: Double, editor: EditorModel) {
        let moments = self.moments ?? editor.makeMoments()
        self.moments = moments
        time = min(max(seconds, 0), moments.duration)
        isShowingMoment = true
        paint()
    }

    /// Paints the picture at the playhead off the main thread. While one painting runs only the newest wish is
    /// kept, so a fast finger is followed and not queued up behind.
    private func paint() {
        guard let moments else { return }
        wanted = time
        guard !painting else { return }
        painting = true
        Task {
            while let next = wanted {
                wanted = nil
                let made = await Task.detached(priority: .userInitiated) { moments.image(at: next) }.value
                // A project that changed meanwhile has a new painter. An old picture must not land on it.
                if self.moments === moments, isShowingMoment, let made {
                    image = UIImage(cgImage: made)
                }
            }
            painting = false
        }
    }

    private func stopPlaying() {
        ticking?.cancel()
        ticking = nil
        audio?.stop()
        audio = nil
        isPlaying = false
    }

    private func forgetSound() {
        if let sound {
            try? FileManager.default.removeItem(at: sound)
        }
        sound = nil
        soundAsked = false
    }
}
