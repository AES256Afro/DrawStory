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

    /// Writes `input` to `output` (AAC in an .m4a file) with the effect's pitch shift applied.
    /// Runs faster than real time and plays nothing.
    public static func render(input: URL, effect: VoiceEffect, output: URL) throws {
        let source = try AVAudioFile(forReading: input)
        let format = source.processingFormat

        let engine = AVAudioEngine()
        let player = AVAudioPlayerNode()
        let pitch = AVAudioUnitTimePitch()
        pitch.pitch = effect.pitchCents
        engine.attach(player)
        engine.attach(pitch)
        engine.connect(player, to: pitch, format: format)
        engine.connect(pitch, to: engine.mainMixerNode, format: format)

        try engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: 4096)
        try engine.start()
        player.scheduleFile(source, at: nil)
        player.play()
        defer {
            player.stop()
            engine.stop()
        }

        try? FileManager.default.removeItem(at: output)
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: format.sampleRate,
            AVNumberOfChannelsKey: format.channelCount,
            AVEncoderBitRateKey: 96_000
        ]
        let destination = try AVAudioFile(forWriting: output, settings: settings, commonFormat: format.commonFormat, interleaved: format.isInterleaved)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: engine.manualRenderingFormat, frameCapacity: engine.manualRenderingMaximumFrameCount) else {
            throw VoiceError.renderFailed("no buffer")
        }

        while engine.manualRenderingSampleTime < source.length {
            let remaining = source.length - engine.manualRenderingSampleTime
            let frames = AVAudioFrameCount(min(Int64(buffer.frameCapacity), remaining))
            let status = try engine.renderOffline(frames, to: buffer)
            switch status {
            case .success:
                try destination.write(from: buffer)
            case .insufficientDataFromInputNode, .cannotDoInCurrentContext:
                continue
            case .error:
                throw VoiceError.renderFailed("render error")
            @unknown default:
                throw VoiceError.renderFailed("unknown render status")
            }
        }
    }
}
