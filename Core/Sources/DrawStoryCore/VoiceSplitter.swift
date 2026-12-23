import AVFoundation

/// Splits one long take into the parts spoken between pauses, for "Record whole scene".
public enum VoiceSplitter {
    /// The stretches of sound in a recording, in seconds, separated by pauses of at least `minPause`.
    /// Loudness is judged against the loudest part of the same recording, so a quiet voice still splits.
    public static func speechSegments(in url: URL, minPause: Double = 0.6, minLength: Double = 0.25, padding: Double = 0.1) throws -> [ClosedRange<Double>] {
        guard let measured = try loudness(of: url, window: 0.02) else { return [] }
        let levels = measured.levels
        guard let peak = levels.max(), peak > 0.001 else { return [] }
        let threshold = max(0.003, peak * 0.08)
        let windowSeconds = measured.window
        let total = measured.total

        var runs: [ClosedRange<Double>] = []
        var runStart: Int?
        for (index, level) in levels.enumerated() {
            if level > threshold {
                if runStart == nil { runStart = index }
            } else if let begun = runStart {
                runs.append(Double(begun) * windowSeconds...Double(index) * windowSeconds)
                runStart = nil
            }
        }
        if let begun = runStart {
            runs.append(Double(begun) * windowSeconds...total)
        }

        var merged: [ClosedRange<Double>] = []
        for run in runs {
            if let last = merged.last, run.lowerBound - last.upperBound < minPause {
                merged[merged.count - 1] = last.lowerBound...run.upperBound
            } else {
                merged.append(run)
            }
        }
        return merged
            .filter { $0.upperBound - $0.lowerBound >= minLength }
            .map { max(0, $0.lowerBound - padding)...min(total, $0.upperBound + padding) }
    }

    /// A recording measured in short stretches of equal length.
    struct Loudness {
        /// The root mean square of each stretch's samples, in order. The last stretch can be shorter than the others.
        var levels: [Float]
        /// The length of one stretch in seconds.
        var window: Double
        /// The recording's length in seconds.
        var total: Double
    }

    /// Reads a whole recording and measures its first channel in stretches of about `window` seconds: as close as
    /// a whole number of samples gets. nil when the recording holds no samples. `VoiceLevels` reads its takes
    /// through this too.
    static func loudness(of url: URL, window seconds: Double) throws -> Loudness? {
        let file = try AVAudioFile(forReading: url)
        let format = file.processingFormat
        let sampleRate = format.sampleRate
        let window = max(1, Int(sampleRate * seconds))
        guard file.length > 0, let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(file.length)) else { return nil }
        try file.read(into: buffer)
        guard let channel = buffer.floatChannelData?[0] else { return nil }
        let frames = Int(buffer.frameLength)

        var levels: [Float] = []
        levels.reserveCapacity(frames / window + 1)
        var start = 0
        while start < frames {
            let end = min(start + window, frames)
            var sum: Float = 0
            for index in start..<end {
                sum += channel[index] * channel[index]
            }
            levels.append((sum / Float(end - start)).squareRoot())
            start = end
        }
        return Loudness(levels: levels, window: Double(window) / sampleRate, total: Double(frames) / sampleRate)
    }

    /// Fits the found parts to a number of panels. With more parts than panels, the extra parts stay with the last panel.
    /// With fewer, the result is shorter than `count` and the later panels get no voice.
    public static func assign(_ segments: [ClosedRange<Double>], toPanels count: Int) -> [ClosedRange<Double>] {
        guard count > 0, !segments.isEmpty else { return [] }
        if segments.count <= count { return segments }
        var fitted = Array(segments.prefix(count))
        fitted[count - 1] = segments[count - 1].lowerBound...segments[segments.count - 1].upperBound
        return fitted
    }

    /// Settings for writing sound in `format` as AAC. The encoder refuses 96 kbit/s under 32 kHz (measured: it
    /// throws at 16, 22.05 and 24 kHz mono), and the iPad's speech voices and some imported sounds come at those
    /// rates. There the bit rate is left to the encoder.
    static func aacSettings(for format: AVAudioFormat) -> [String: Any] {
        var settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: format.sampleRate,
            AVNumberOfChannelsKey: format.channelCount
        ]
        if format.sampleRate >= 32_000 {
            settings[AVEncoderBitRateKey] = 96_000
        }
        return settings
    }

    /// Writes one AAC .m4a file for each range of the recording.
    public static func cut(_ url: URL, ranges: [ClosedRange<Double>], to outputs: [URL]) throws {
        precondition(ranges.count == outputs.count)
        let source = try AVAudioFile(forReading: url)
        let format = source.processingFormat
        let settings = VoiceSplitter.aacSettings(for: format)
        for (range, output) in zip(ranges, outputs) {
            let first = AVAudioFramePosition(range.lowerBound * format.sampleRate)
            let count = AVAudioFrameCount(max(0, min(Double(source.length) - Double(first), (range.upperBound - range.lowerBound) * format.sampleRate)))
            guard count > 0, let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: count) else {
                throw VoiceError.renderFailed("empty part")
            }
            source.framePosition = first
            try source.read(into: buffer, frameCount: count)
            try? FileManager.default.removeItem(at: output)
            let destination = try AVAudioFile(forWriting: output, settings: settings, commonFormat: format.commonFormat, interleaved: format.isInterleaved)
            try destination.write(from: buffer)
        }
    }

    /// Writes the given stretches of a recording one after the other as one AAC .m4a file: the recording with
    /// what lies between them cut out.
    public static func join(_ url: URL, ranges: [ClosedRange<Double>], to output: URL) throws {
        let source = try AVAudioFile(forReading: url)
        let format = source.processingFormat
        let settings = VoiceSplitter.aacSettings(for: format)
        // A cut in the middle of a sound clicks. A few milliseconds of fade on each side of a joint hide it.
        let fade = Int(format.sampleRate * 0.004)
        try? FileManager.default.removeItem(at: output)
        var wrote = false
        do {
            let destination = try AVAudioFile(forWriting: output, settings: settings, commonFormat: format.commonFormat, interleaved: format.isInterleaved)
            for (index, range) in ranges.enumerated() {
                let from = max(0, range.lowerBound)
                let first = AVAudioFramePosition(from * format.sampleRate)
                let count = AVAudioFrameCount(max(0, min(Double(source.length) - Double(first), (range.upperBound - from) * format.sampleRate)))
                guard count > 0, let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: count) else { continue }
                source.framePosition = first
                try source.read(into: buffer, frameCount: count)
                if let channels = buffer.floatChannelData {
                    let frames = Int(buffer.frameLength)
                    let ramp = min(fade, frames / 2)
                    for channel in 0..<Int(format.channelCount) {
                        let samples = channels[channel]
                        for step in 0..<ramp {
                            let gain = Float(step) / Float(ramp)
                            if index > 0 {
                                samples[step] *= gain
                            }
                            if index < ranges.count - 1 {
                                samples[frames - 1 - step] *= gain
                            }
                        }
                    }
                }
                try destination.write(from: buffer)
                wrote = true
            }
        }
        guard wrote else {
            try? FileManager.default.removeItem(at: output)
            throw VoiceError.renderFailed("empty part")
        }
    }
}
