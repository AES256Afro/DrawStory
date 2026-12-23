import AVFoundation

public enum VoiceError: Error, LocalizedError {
    case renderFailed(String)

    public var errorDescription: String? {
        switch self {
        case .renderFailed(let reason): return "The voice effect could not be applied: \(reason)"
        }
    }
}

public enum VoiceProcessor {
    /// A panel's voice as its settings make it sound.
    public static func render(input: URL, panel: Panel, output: URL) throws {
        try render(input: input, effect: panel.voiceEffect, sound: panel.voiceSound, tone: panel.voiceTone, room: panel.voiceRoom, mix: panel.roomMix, clean: panel.voiceClean, volume: panel.voiceVolume, output: output)
    }

    /// Length of an audio file in seconds, 0 when it cannot be read.
    public static func duration(of url: URL) -> Double {
        guard let file = try? AVAudioFile(forReading: url), file.fileFormat.sampleRate > 0 else { return 0 }
        return Double(file.length) / file.fileFormat.sampleRate
    }

    /// Writes `input` to `output` (AAC in an .m4a file): steady noise taken out when `clean` is set, then the
    /// effect's pitch shift, then bass and treble, then what the voice comes through (`sound`), then its distance,
    /// then the room as `mix` sets it (with more of the room the further off the voice is), then `volume` times as loud. With a room or an echo the file is longer than the take (`Panel.voiceTail`), so the
    /// ring and the repeats can die away. Runs faster than real time and plays nothing.
    public static func render(input: URL, effect: VoiceEffect, sound: VoiceSound = .none, tone: VoiceTone = .plain, room: VoiceRoom = .none, mix: RoomMix = .standard, clean: Bool = false, volume: Double = 1, output: URL) throws {
        let source = try AVAudioFile(forReading: input)
        let format = source.processingFormat
        guard source.length > 0, let take = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(source.length)) else {
            throw VoiceError.renderFailed("the take is empty")
        }
        try source.read(into: take)
        guard let data = take.floatChannelData else { throw VoiceError.renderFailed("the take is not in a format that can be worked on") }
        var channels = (0..<Int(format.channelCount)).map { Array(UnsafeBufferPointer(start: data[$0], count: Int(take.frameLength))) }

        if clean {
            channels = channels.map { NoiseCleaner.clean($0, sampleRate: format.sampleRate) }
        }
        if effect != .normal {
            channels = try shifted(channels, format: format, cents: effect.pitchCents)
        }
        channels = channels.map { VoiceSounds.shaped($0, bass: tone.bass, treble: tone.treble, sampleRate: format.sampleRate) }
        if sound != .none {
            channels = channels.map { VoiceSounds.apply(sound, to: $0, sampleRate: format.sampleRate) }
        }
        channels = channels.map { VoiceSounds.far($0, distance: tone.distance, sampleRate: format.sampleRate) }
        if room != .none {
            // From far off more of what arrives has come by way of the walls.
            let heard = RoomMix(amount: mix.amount * (1 + tone.distance), tail: mix.tail, tone: mix.tone)
            channels = channels.map { RoomReverb.apply(room, to: $0, sampleRate: format.sampleRate, mix: heard) }
        }
        if abs(volume - 1) > 0.005 {
            channels = louder(channels, by: Float(volume))
        }

        try write(channels, format: format, to: output)
    }

    /// The speeds a take can be remade at. Above 1 is faster and shorter.
    public static let speeds: ClosedRange<Double> = 0.5...2

    /// Writes `input` to `output` played `speed` times as fast at the same pitch, and back to front when
    /// `backwards` is set. Unlike `render` this is a new take: its length is the old one divided by `speed`.
    public static func remake(input: URL, speed: Double = 1, backwards: Bool = false, output: URL) throws {
        let source = try AVAudioFile(forReading: input)
        let format = source.processingFormat
        guard source.length > 0, let take = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(source.length)) else {
            throw VoiceError.renderFailed("the take is empty")
        }
        try source.read(into: take)
        guard let data = take.floatChannelData else { throw VoiceError.renderFailed("the take is not in a format that can be worked on") }
        var channels = (0..<Int(format.channelCount)).map { Array(UnsafeBufferPointer(start: data[$0], count: Int(take.frameLength))) }
        if backwards {
            channels = channels.map { Array($0.reversed()) }
        }
        let rate = min(max(speed, speeds.lowerBound), speeds.upperBound)
        if abs(rate - 1) > 0.005 {
            channels = try shifted(channels, format: format, cents: 0, rate: Float(rate))
        }
        try write(channels, format: format, to: output)
    }

    private static func write(_ channels: [[Float]], format: AVAudioFormat, to output: URL) throws {
        let frames = AVAudioFrameCount(channels.map(\.count).min() ?? 0)
        guard frames > 0, let made = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames), let target = made.floatChannelData else {
            throw VoiceError.renderFailed("no buffer")
        }
        made.frameLength = frames
        for (index, samples) in channels.enumerated() {
            samples.withUnsafeBufferPointer { target[index].update(from: $0.baseAddress!, count: Int(frames)) }
        }
        try? FileManager.default.removeItem(at: output)
        let destination = try AVAudioFile(forWriting: output, settings: VoiceSplitter.aacSettings(for: format), commonFormat: format.commonFormat, interleaved: format.isInterleaved)
        try destination.write(from: made)
    }

    /// The same sound `gain` times as loud. Where that would pass full level the whole take is held just under
    /// it, so a quiet take made louder is never clipped.
    static func louder(_ channels: [[Float]], by gain: Float) -> [[Float]] {
        let peak = channels.reduce(Float(0)) { most, samples in max(most, samples.reduce(0) { max($0, abs($1)) }) }
        guard peak > 0 else { return channels }
        let applied = min(gain, 0.98 / peak)
        return channels.map { samples in samples.map { $0 * applied } }
    }

    /// The same sound higher or lower by `cents`, and `rate` times as fast: at a rate of 1 it keeps its length.
    private static func shifted(_ channels: [[Float]], format: AVAudioFormat, cents: Float, rate: Float = 1) throws -> [[Float]] {
        let taken = channels.map(\.count).min() ?? 0
        let length = Int((Double(taken) / Double(max(rate, 0.01))).rounded())
        guard taken > 0, length > 0, let take = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(taken)), let data = take.floatChannelData else {
            throw VoiceError.renderFailed("no buffer")
        }
        take.frameLength = AVAudioFrameCount(taken)
        for (index, samples) in channels.enumerated() {
            samples.withUnsafeBufferPointer { data[index].update(from: $0.baseAddress!, count: taken) }
        }

        let engine = AVAudioEngine()
        let player = AVAudioPlayerNode()
        let pitch = AVAudioUnitTimePitch()
        pitch.pitch = cents
        pitch.rate = rate
        engine.attach(player)
        engine.attach(pitch)
        engine.connect(player, to: pitch, format: format)
        engine.connect(pitch, to: engine.mainMixerNode, format: format)

        try engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: 4096)
        try engine.start()
        player.scheduleBuffer(take, at: nil)
        player.play()
        defer {
            player.stop()
            engine.stop()
        }
        guard let buffer = AVAudioPCMBuffer(pcmFormat: engine.manualRenderingFormat, frameCapacity: engine.manualRenderingMaximumFrameCount) else {
            throw VoiceError.renderFailed("no buffer")
        }

        var result = [[Float]](repeating: [], count: channels.count)
        for index in result.indices { result[index].reserveCapacity(length) }
        while engine.manualRenderingSampleTime < AVAudioFramePosition(length) {
            let remaining = AVAudioFramePosition(length) - engine.manualRenderingSampleTime
            let frames = AVAudioFrameCount(min(Int64(buffer.frameCapacity), remaining))
            let status = try engine.renderOffline(frames, to: buffer)
            switch status {
            case .success:
                guard let rendered = buffer.floatChannelData else { throw VoiceError.renderFailed("render error") }
                for index in result.indices {
                    result[index] += UnsafeBufferPointer(start: rendered[min(index, Int(buffer.format.channelCount) - 1)], count: Int(buffer.frameLength))
                }
            case .insufficientDataFromInputNode, .cannotDoInCurrentContext:
                continue
            case .error:
                throw VoiceError.renderFailed("render error")
            @unknown default:
                throw VoiceError.renderFailed("unknown render status")
            }
        }
        // The engine's mixer takes 3 dB off a take with one channel. Put back, a high or low voice is as loud as a normal one.
        let makeup: Float = format.channelCount == 1 ? Float(2).squareRoot() : 1
        return result.map { samples in samples.map { min(max($0 * makeup, -1), 1) } }
    }
}
