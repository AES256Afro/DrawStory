import AVFoundation

/// Splits one long take into the parts spoken between pauses, for "Record whole scene".
public enum VoiceSplitter {
    /// The stretches of sound in a recording, in seconds, separated by pauses of at least `minPause`.
    /// Loudness is judged against the loudest part of the same recording, so a quiet voice still splits.
    public static func speechSegments(in url: URL, minPause: Double = 0.6, minLength: Double = 0.25, padding: Double = 0.1) throws -> [ClosedRange<Double>] {
        let file = try AVAudioFile(forReading: url)
        let format = file.processingFormat
        let sampleRate = format.sampleRate
        let window = max(1, Int(sampleRate * 0.02))
        guard file.length > 0, let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(file.length)) else { return [] }
        try file.read(into: buffer)
        guard let channel = buffer.floatChannelData?[0] else { return [] }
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
        guard let peak = levels.max(), peak > 0.001 else { return [] }
        let threshold = max(0.003, peak * 0.08)
        let windowSeconds = Double(window) / sampleRate
        let total = Double(frames) / sampleRate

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

    /// Fits the found parts to a number of panels. With more parts than panels, the extra parts stay with the last panel.
    /// With fewer, the result is shorter than `count` and the later panels get no voice.
    public static func assign(_ segments: [ClosedRange<Double>], toPanels count: Int) -> [ClosedRange<Double>] {
        guard count > 0, !segments.isEmpty else { return [] }
        if segments.count <= count { return segments }
        var fitted = Array(segments.prefix(count))
        fitted[count - 1] = segments[count - 1].lowerBound...segments[segments.count - 1].upperBound
        return fitted
    }

    /// Writes one AAC .m4a file for each range of the recording.
    public static func cut(_ url: URL, ranges: [ClosedRange<Double>], to outputs: [URL]) throws {
        precondition(ranges.count == outputs.count)
        let source = try AVAudioFile(forReading: url)
        let format = source.processingFormat
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: format.sampleRate,
            AVNumberOfChannelsKey: format.channelCount,
            AVEncoderBitRateKey: 96_000
        ]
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
}
