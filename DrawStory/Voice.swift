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
    @ObservationIgnored private var partEnd: Task<Void, Never>?

    /// Plays one stretch of a file as it was recorded, without a voice effect.
    func play(url: URL, from start: Double, to end: Double) throws {
        stop()
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playback, mode: .default)
        try session.setActive(true)
        let player = try AVAudioPlayer(contentsOf: url)
        player.delegate = self
        player.currentTime = max(0, start)
        player.play()
        self.player = player
        isPlaying = true
        let length = max(0, end - max(0, start))
        partEnd = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(length * 1_000_000_000))
            guard !Task.isCancelled else { return }
            self?.stop()
        }
    }

    func play(url: URL, effect: VoiceEffect, sound: VoiceSound = .none, tone: VoiceTone = .plain, room: VoiceRoom = .none, mix: RoomMix = .standard, clean: Bool = false, volume: Double = 1) throws {
        stop()
        var source = url
        if effect != .normal || sound != .none || !tone.isPlain || room != .none || clean || abs(volume - 1) > 0.005 {
            let processed = FileManager.default.temporaryDirectory.appendingPathComponent("voice-preview.m4a")
            try VoiceProcessor.render(input: url, effect: effect, sound: sound, tone: tone, room: room, mix: mix, clean: clean, volume: volume, output: processed)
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
        partEnd?.cancel()
        partEnd = nil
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

/// Says a text with the iPad's own speech voice and writes it as a take, for a panel nobody wants to record.
/// It runs on the device; nothing is sent anywhere.
@MainActor
final class TextSpeaker: NSObject, AVSpeechSynthesizerDelegate {
    enum Problem: LocalizedError {
        case nothingSpoken
        case tookTooLong

        var errorDescription: String? {
            switch self {
            case .nothingSpoken: return "The iPad's voice gave no sound for that text."
            case .tookTooLong: return "The iPad's voice did not finish. Try again, or try a shorter text."
            }
        }
    }

    /// What the synthesizer's callbacks share. They arrive on a thread of the synthesizer's own, one at a time.
    private final class Take: @unchecked Sendable {
        let file: URL
        /// The utterance this take is for. The synthesizer's end signals name theirs, and one for an earlier
        /// utterance (a voice that was being tried, or the take before) must not end this take. The object is
        /// held, not its address: a freed utterance's address goes straight to the next one.
        var utterance: AVSpeechUtterance?
        var writer: AVAudioFile?
        var converter: AVAudioConverter?
        var failure: Error?
        var done: CheckedContinuation<Void, Error>?
        let lock = NSLock()

        init(file: URL) {
            self.file = file
        }

        /// Ends the wait once, whichever of the end signals comes first.
        func finish(_ error: Error? = nil) {
            lock.lock()
            let waiting = done
            done = nil
            // Closed here, so the file is whole when it is read right after.
            writer?.close()
            writer = nil
            converter = nil
            let failed = error ?? failure
            lock.unlock()
            if let failed {
                waiting?.resume(throwing: failed)
            } else {
                waiting?.resume()
            }
        }
    }

    /// One of the iPad's speech voices, as the list shows it.
    struct Voice: Identifiable, Hashable {
        /// The system's name for the voice, which is what is kept when it is chosen.
        let id: String
        let name: String
        /// The language as a person reads it, such as "English (United States)".
        let language: String
        /// True for a voice in the language the iPad is set to.
        let isLocal: Bool
    }

    private let synthesizer = AVSpeechSynthesizer()
    private var current: Take?

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    /// Every speech voice on this iPad: the ones in its own language first, then the rest by language and name.
    static func voices() -> [Voice] {
        let own = String(AVSpeechSynthesisVoice.currentLanguageCode().prefix(2))
        return AVSpeechSynthesisVoice.speechVoices()
            .map { voice in
                Voice(id: voice.identifier, name: voice.name, language: Locale.current.localizedString(forIdentifier: voice.language) ?? voice.language, isLocal: voice.language.hasPrefix(own))
            }
            .sorted { a, b in
                if a.isLocal != b.isLocal { return a.isLocal }
                if a.language != b.language { return a.language < b.language }
                return a.name < b.name
            }
    }

    /// The voice with that system name, or the iPad's usual voice when it is nil or no longer installed.
    private static func voice(_ id: String?) -> AVSpeechSynthesisVoice? {
        id.flatMap { AVSpeechSynthesisVoice(identifier: $0) } ?? AVSpeechSynthesisVoice(language: AVSpeechSynthesisVoice.currentLanguageCode())
    }

    /// Says a text out loud, to hear what a voice is like before it is chosen.
    func hear(_ text: String, voice: String?) {
        guard current == nil else { return }
        synthesizer.stopSpeaking(at: .immediate)
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
        try? AVAudioSession.sharedInstance().setActive(true)
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = Self.voice(voice)
        synthesizer.speak(utterance)
    }

    func stopHearing() {
        guard current == nil else { return }
        synthesizer.stopSpeaking(at: .immediate)
    }

    /// Writes `text`, spoken by `voice` (the iPad's usual voice when nil), as an AAC file at `url`.
    func write(_ text: String, voice: String? = nil, to url: URL) async throws {
        synthesizer.stopSpeaking(at: .immediate)
        let raw = FileManager.default.temporaryDirectory.appendingPathComponent("speech-\(UUID().uuidString).m4a")
        defer { try? FileManager.default.removeItem(at: raw) }
        let take = Take(file: raw)
        current = take
        // Also when the wait below throws: a take left behind would keep "Hear it" from speaking.
        defer { if current === take { current = nil } }
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = Self.voice(voice)
        take.utterance = utterance
        // The synthesizer does not promise an end signal for every voice, and a wait without one would never end.
        let limit = Task { [weak take] in
            try? await Task.sleep(nanoseconds: UInt64(20 + text.count / 10) * 1_000_000_000)
            guard !Task.isCancelled else { return }
            take?.finish(Problem.tookTooLong)
        }
        defer { limit.cancel() }
        try await withCheckedThrowingContinuation { (waiting: CheckedContinuation<Void, Error>) in
            take.done = waiting
            // Marked @Sendable so it is not taken for main-actor code: the synthesizer calls it on its own thread.
            synthesizer.write(utterance) { @Sendable buffer in
                guard let sound = buffer as? AVAudioPCMBuffer else { return }
                // An empty buffer is how the synthesizer says the text is finished.
                guard sound.frameLength > 0 else {
                    take.finish()
                    return
                }
                take.lock.lock()
                defer { take.lock.unlock() }
                guard take.done != nil else { return }
                do {
                    try Self.add(sound, to: take)
                } catch {
                    take.failure = error
                }
            }
        }
        guard VoiceProcessor.duration(of: raw) >= 0.2 else { throw Problem.nothingSpoken }
        try? FileManager.default.removeItem(at: url)
        try FileManager.default.moveItem(at: raw, to: url)
    }

    /// Adds one buffer of speech to the take's file, which is made when the first one arrives.
    ///
    /// The voices hand over sound in formats of their own (16-bit or 32-bit whole numbers, interleaved or not), and
    /// an audio file only takes the format it was opened with. So every buffer is first turned into plain
    /// 32-bit floats at the voice's own rate, and the file is an AAC file like a recorded take.
    private nonisolated static func add(_ sound: AVAudioPCMBuffer, to take: Take) throws {
        guard let plain = AVAudioFormat(standardFormatWithSampleRate: sound.format.sampleRate, channels: sound.format.channelCount) else {
            throw Problem.nothingSpoken
        }
        if take.writer == nil {
            // No bit rate is asked for: the rates AAC allows depend on the sample rate, and voices come at several.
            let settings: [String: Any] = [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVSampleRateKey: plain.sampleRate,
                AVNumberOfChannelsKey: plain.channelCount
            ]
            take.writer = try AVAudioFile(forWriting: take.file, settings: settings, commonFormat: .pcmFormatFloat32, interleaved: false)
            if sound.format != plain {
                take.converter = AVAudioConverter(from: sound.format, to: plain)
            }
        }
        guard let converter = take.converter else {
            try take.writer?.write(from: sound)
            return
        }
        guard let converted = AVAudioPCMBuffer(pcmFormat: plain, frameCapacity: sound.frameLength) else {
            throw Problem.nothingSpoken
        }
        try converter.convert(to: converted, from: sound)
        try take.writer?.write(from: converted)
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in
            // A second end signal, for a voice that sends no empty buffer. The wait lets the last sound arrive first.
            try? await Task.sleep(nanoseconds: 300_000_000)
            guard let take = self.current, take.utterance === utterance else { return }
            take.finish()
        }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        Task { @MainActor in
            guard let take = self.current, take.utterance === utterance else { return }
            take.finish(Problem.nothingSpoken)
        }
    }
}
