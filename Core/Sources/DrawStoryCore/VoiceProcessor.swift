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
    /// Length of an audio file in seconds, 0 when it cannot be read.
    public static func duration(of url: URL) -> Double {
        guard let file = try? AVAudioFile(forReading: url), file.fileFormat.sampleRate > 0 else { return 0 }
        return Double(file.length) / file.fileFormat.sampleRate
    }

    /// Writes `input` to `output` (AAC in an .m4a file): steady noise taken out when `clean` is set, then the
    /// effect's pitch shift, then the room, then `volume` times as loud. With a room the file is longer than the
    /// take by `room.tail`, so the ring can die away. Runs faster than real time and plays nothing.
    public static func render(input: URL, effect: VoiceEffect, room: VoiceRoom = .none, clean: Bool = false, volume: Double = 1, output: URL) throws {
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
        if room != .none {
            channels = channels.map { RoomReverb.apply(room, to: $0, sampleRate: format.sampleRate) }
        }
        if abs(volume - 1) > 0.005 {
            channels = louder(channels, by: Float(volume))
        }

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

    /// The same sound higher or lower, at the same speed and length.
    private static func shifted(_ channels: [[Float]], format: AVAudioFormat, cents: Float) throws -> [[Float]] {
        let length = channels.map(\.count).min() ?? 0
        guard length > 0, let take = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(length)), let data = take.floatChannelData else {
            throw VoiceError.renderFailed("no buffer")
        }
        take.frameLength = AVAudioFrameCount(length)
        for (index, samples) in channels.enumerated() {
            samples.withUnsafeBufferPointer { data[index].update(from: $0.baseAddress!, count: length) }
        }

        let engine = AVAudioEngine()
        let player = AVAudioPlayerNode()
        let pitch = AVAudioUnitTimePitch()
        pitch.pitch = cents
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
