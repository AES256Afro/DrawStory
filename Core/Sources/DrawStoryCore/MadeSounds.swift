import AVFoundation

/// Short sounds the app makes itself, sample by sample, so it ships none as files and each is the same on
/// every device.
public enum MadeSound: String, CaseIterable, Sendable {
    case pop, whoosh, thud, ding, buzz, click, boing, knock

    public var label: String {
        switch self {
        case .pop: return "Pop"
        case .whoosh: return "Whoosh"
        case .thud: return "Thud"
        case .ding: return "Ding"
        case .buzz: return "Buzz"
        case .click: return "Click"
        case .boing: return "Boing"
        case .knock: return "Knock"
        }
    }
}

public enum SoundMaker {
    public static let sampleRate = 44_100.0

    /// The sound as samples from -1 to 1, never past 0.9, ending at silence.
    public static func samples(_ sound: MadeSound, sampleRate: Double = SoundMaker.sampleRate) -> [Float] {
        func make(_ seconds: Double, _ value: (Double, Double) -> Double) -> [Float] {
            let count = max(1, Int(seconds * sampleRate))
            return (0..<count).map { Float(value(Double($0) / sampleRate, Double($0) / Double(count))) }
        }
        // The same hiss on every run.
        var state: UInt64 = 0x2545F4914F6CDD1D
        func hiss() -> Double {
            state ^= state << 13
            state ^= state >> 7
            state ^= state << 17
            return Double(state % 20001) / 10000 - 1
        }
        var out: [Float]
        switch sound {
        case .pop:
            // A pitch that jumps up as it dies away.
            var phase = 0.0
            out = make(0.11) { _, share in
                phase += 2 * Double.pi * (380 + 620 * share) / sampleRate
                return sin(phase) * exp(-share * 5)
            }
        case .whoosh:
            // Hiss through a band that sweeps up and back, loudest in the middle.
            var low = 0.0, band = 0.0
            out = make(0.55) { _, share in
                let center = 500 + 3200 * sin(share * Double.pi)
                let f = 2 * sin(Double.pi * center / sampleRate)
                let high = hiss() - low - 0.6 * band
                band += f * high
                low += f * band
                return band * pow(sin(share * Double.pi), 2) * 0.9
            }
        case .thud:
            var phase = 0.0
            out = make(0.32) { time, share in
                phase += 2 * Double.pi * (95 - 45 * share) / sampleRate
                return sin(phase) * exp(-time * 16) + hiss() * exp(-time * 240) * 0.4
            }
        case .ding:
            out = make(1.0) { time, _ in
                (sin(2 * Double.pi * 1320 * time) + 0.4 * sin(2 * Double.pi * 2640 * time) + 0.2 * sin(2 * Double.pi * 3960 * time)) * exp(-time * 5) * 0.6
            }
        case .buzz:
            out = make(0.45) { time, _ in
                var value = 0.0
                for harmonic in stride(from: 1.0, through: 9.0, by: 2.0) {
                    value += sin(2 * Double.pi * 110 * harmonic * time) / harmonic
                }
                return value * 0.6
            }
        case .click:
            out = make(0.03) { time, _ in hiss() * exp(-time * 320) }
        case .boing:
            // A spring: a pitch that wobbles, the wobble slowing as it dies.
            var phase = 0.0
            out = make(0.8) { time, share in
                phase += 2 * Double.pi * (190 + 70 * sin(2 * Double.pi * (16 - 9 * share) * time)) / sampleRate
                return sin(phase) * exp(-time * 4.5)
            }
        case .knock:
            out = make(0.42) { time, _ in
                var value = 0.0
                for start in [0.0, 0.17] where time >= start {
                    let since = time - start
                    value += sin(2 * Double.pi * 210 * since) * exp(-since * 55) + hiss() * exp(-since * 400) * 0.3
                }
                return value
            }
        }
        // Brought to one level, with the last hundredth of a second faded so no sound ends on a step.
        let peak = out.reduce(Float(0)) { max($0, abs($1)) }
        let gain: Float = peak > 0 ? 0.9 / peak : 1
        let fade = min(out.count, Int(0.01 * sampleRate))
        for index in out.indices {
            let left = out.count - index
            out[index] *= gain * (left <= fade ? Float(left - 1) / Float(max(1, fade)) : 1)
        }
        return out
    }

    /// Writes the sound as an AAC file (.m4a) and returns its length in seconds.
    @discardableResult
    public static func write(_ sound: MadeSound, to url: URL) throws -> Double {
        let made = samples(sound)
        guard let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(made.count)), let data = buffer.floatChannelData else {
            throw VoiceError.renderFailed("no buffer")
        }
        buffer.frameLength = AVAudioFrameCount(made.count)
        made.withUnsafeBufferPointer { data[0].update(from: $0.baseAddress!, count: made.count) }
        try? FileManager.default.removeItem(at: url)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        // The file is closed when it goes out of scope, and only then can its length be read.
        do {
            let file = try AVAudioFile(forWriting: url, settings: VoiceSplitter.aacSettings(for: format), commonFormat: format.commonFormat, interleaved: format.isInterleaved)
            try file.write(from: buffer)
        }
        return VoiceProcessor.duration(of: url)
    }
}
