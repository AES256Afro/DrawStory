import AVFoundation

/// How loud the voice in a take is, measured where it speaks and not over its pauses, so a take with a long
/// silence does not count as quiet.
public struct VoiceLoudness: Equatable, Sendable {
    /// The level of the take's speaking stretches (root mean square), 0 to 1. 0 for a take without a voice.
    public var level: Double
    /// The largest sample in the take, 0 to 1.
    public var peak: Double

    public init(level: Double, peak: Double) {
        self.level = level
        self.peak = peak
    }

    /// Reads the take at `url`. A file that is missing, cannot be read or holds only silence measures 0.
    public init(of url: URL) {
        guard let file = try? AVAudioFile(forReading: url), file.length > 0,
              let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)),
              (try? file.read(into: buffer)) != nil, let channel = buffer.floatChannelData?[0] else {
            self.init(level: 0, peak: 0)
            return
        }
        self.init(samples: Array(UnsafeBufferPointer(start: channel, count: Int(buffer.frameLength))), sampleRate: file.processingFormat.sampleRate)
    }

    /// Measures samples directly. A stretch of 20 milliseconds counts as speaking when it reaches a tenth of the
    /// loudest stretch's level.
    init(samples: [Float], sampleRate: Double) {
        let window = max(1, Int(sampleRate * 0.02))
        var powers: [Double] = []
        var peak: Float = 0
        var start = 0
        while start < samples.count {
            let end = min(start + window, samples.count)
            var sum = 0.0
            for index in start..<end {
                sum += Double(samples[index]) * Double(samples[index])
                peak = max(peak, abs(samples[index]))
            }
            powers.append(sum / Double(end - start))
            start = end
        }
        guard let loudest = powers.max(), loudest > Double(VoiceLevels.quietest * VoiceLevels.quietest) else {
            self.init(level: 0, peak: Double(peak))
            return
        }
        let speaking = powers.filter { $0 >= loudest * 0.01 }
        self.init(level: (speaking.reduce(0, +) / Double(speaking.count)).squareRoot(), peak: Double(peak))
    }

    /// The volume for each take that brings them all to one level: the middle one of their levels, so the
    /// loudest takes come down and the quietest come up. A take is never raised past full level, never set
    /// outside `Panel.volumes`, and a take without a voice keeps 1. Rounded to hundredths.
    public static func evened(_ takes: [VoiceLoudness]) -> [Double] {
        let levels = takes.map(\.level).filter { $0 > 0 }.sorted()
        guard !levels.isEmpty else { return takes.map { _ in 1 } }
        let target = levels.count % 2 == 1 ? levels[levels.count / 2] : (levels[levels.count / 2 - 1] + levels[levels.count / 2]) / 2
        return takes.map { take in
            guard take.level > 0 else { return 1 }
            var volume = target / take.level
            if take.peak > 0 { volume = min(volume, 0.98 / take.peak) }
            volume = min(max(volume, Panel.volumes.lowerBound), Panel.volumes.upperBound)
            return (volume * 100).rounded() / 100
        }
    }
}
