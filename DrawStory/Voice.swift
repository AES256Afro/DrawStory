import AVFoundation
import DrawStoryCore
import Observation

enum RecorderError: Error, LocalizedError {
    case couldNotStart

    var errorDescription: String? {
        "The microphone did not start."
    }
}

/// Records one take to an AAC .m4a file, and reports how loud the microphone is while it runs.
@Observable @MainActor
final class VoiceRecorder {
    private(set) var isRecording = false
    private(set) var elapsed: Double = 0
    /// How loud the microphone is right now, from 0 to 1.
    private(set) var level: Double = 0
    /// True while the running take goes through the system's voice processing.
    private(set) var reducingNoise = false
    @ObservationIgnored private var recorder: AVAudioRecorder?
    @ObservationIgnored private var engine: AVAudioEngine?
    @ObservationIgnored private var startedAt = Date()
    @ObservationIgnored private var timer: Timer?

    func requestPermission() async -> Bool {
        await AVAudioApplication.requestRecordPermission()
    }

    /// Starts a take. With `reduceNoise` the microphone goes through the system's voice processing, which takes out
    /// steady background noise and echo. It is tuned for speech, so sound effects are recorded without it.
    func start(to url: URL, reduceNoise: Bool = false) throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker])
        try session.setActive(true)
        try? FileManager.default.removeItem(at: url)
        reducingNoise = false
        if reduceNoise {
            // Voice processing is not there on every device or route. A take without it beats no take.
            do {
                try startProcessed(to: url)
                reducingNoise = true
            } catch {
                stopEngine()
                try? FileManager.default.removeItem(at: url)
            }
        }
        if !reducingNoise {
            try startPlain(to: url)
        }
        isRecording = true
        elapsed = 0
        level = 0
        startedAt = Date()
        timer = Timer.scheduledTimer(withTimeInterval: 0.08, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.isRecording else { return }
                if let recorder = self.recorder {
                    self.elapsed = recorder.currentTime
                    recorder.updateMeters()
                    // The meter reads in decibels below full scale. 50 dB of range fills the bar.
                    self.level = Double(min(max((recorder.averagePower(forChannel: 0) + 50) / 50, 0), 1))
                } else {
                    self.elapsed = Date().timeIntervalSince(self.startedAt)
                }
            }
        }
    }

    private func startPlain(to url: URL) throws {
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: 44_100,
            AVNumberOfChannelsKey: 1,
            AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue
        ]
        let recorder = try AVAudioRecorder(url: url, settings: settings)
        recorder.isMeteringEnabled = true
        guard recorder.record() else { throw RecorderError.couldNotStart }
        self.recorder = recorder
    }

    private func startProcessed(to url: URL) throws {
        let engine = AVAudioEngine()
        let input = engine.inputNode
        try input.setVoiceProcessingEnabled(true)
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { throw RecorderError.couldNotStart }
        // The file takes the microphone's own rate and channel count, so each buffer can be written as it comes.
        let file = try AVAudioFile(forWriting: url, settings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: format.sampleRate,
            AVNumberOfChannelsKey: format.channelCount,
            AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue
        ])
        input.installTap(onBus: 0, bufferSize: 2048, format: format) { [weak self] buffer, _ in
            try? file.write(from: buffer)
            guard let samples = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return }
            var sum: Float = 0
            for i in 0..<Int(buffer.frameLength) {
                sum += samples[i] * samples[i]
            }
            let decibels = 20 * log10(max((sum / Float(buffer.frameLength)).squareRoot(), 0.000_001))
            let level = Double(min(max((decibels + 50) / 50, 0), 1))
            Task { @MainActor in
                self?.level = level
            }
        }
        engine.prepare()
        try engine.start()
        self.engine = engine
    }

    private func stopEngine() {
        guard let engine else { return }
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        try? engine.inputNode.setVoiceProcessingEnabled(false)
        self.engine = nil
    }

    func stop() {
        recorder?.stop()
        recorder = nil
        stopEngine()
        timer?.invalidate()
        timer = nil
        isRecording = false
        level = 0
    }
}

/// Plays one take, with its voice effect applied first when it has one.
@Observable @MainActor
final class VoicePlayback: NSObject, AVAudioPlayerDelegate {
    private(set) var isPlaying = false
    @ObservationIgnored private var player: AVAudioPlayer?

    func play(url: URL, effect: VoiceEffect) throws {
        stop()
        var source = url
        if effect != .normal {
            let processed = FileManager.default.temporaryDirectory.appendingPathComponent("voice-preview.m4a")
            try VoiceProcessor.render(input: url, effect: effect, output: processed)
            source = processed
        }
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playback, mode: .default)
        try session.setActive(true)
        let player = try AVAudioPlayer(contentsOf: source)
        player.delegate = self
        player.play()
        self.player = player
        isPlaying = true
    }

    func stop() {
        player?.stop()
        player = nil
        isPlaying = false
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in
            self.isPlaying = false
        }
    }
}
