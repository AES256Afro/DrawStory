import Foundation

/// Bass, treble and how far away a voice sounds. All three leave the take as recorded.
public struct VoiceTone: Equatable, Sendable {
    /// -1 to 1, 0 as recorded.
    public var bass: Double
    public var treble: Double
    /// 0 (close) to 1 (far off).
    public var distance: Double

    /// The dB a whole step of bass or treble adds or takes away.
    public static let shelf: Double = 9
    public static let plain = VoiceTone()

    public init(bass: Double = 0, treble: Double = 0, distance: Double = 0) {
        func kept(_ value: Double, _ low: Double) -> Double { value.isFinite ? min(max(value, low), 1) : 0 }
        self.bass = kept(bass, -1)
        self.treble = kept(treble, -1)
        self.distance = kept(distance, 0)
    }

    public var isPlain: Bool {
        abs(bass) < 0.005 && abs(treble) < 0.005 && distance < 0.005
    }
}

/// Changes a voice so it seems to come through something: a phone, an old radio, a megaphone, a robot, a wall,
/// or with an echo. Worked out sample by sample, so a sound is the same on every device and can be measured.
enum VoiceSounds {
    static func apply(_ sound: VoiceSound, to samples: [Float], sampleRate: Double) -> [Float] {
        guard sound != .none, sampleRate > 0, !samples.isEmpty else { return samples }
        switch sound {
        case .none:
            return samples
        case .phone:
            // A phone line carries about 300 to 3400 Hz and nothing else.
            var out = samples
            for filter in [Filter.highPass(300, sampleRate), .highPass(300, sampleRate), .lowPass(3400, sampleRate), .lowPass(3400, sampleRate)] {
                out = filter.run(out)
            }
            return leveled(out, like: samples)
        case .radio:
            // A small speaker: a narrow band, pushed until it starts to give.
            var out = samples
            for filter in [Filter.highPass(450, sampleRate), .lowPass(2600, sampleRate), .lowPass(2600, sampleRate)] {
                out = filter.run(out)
            }
            return leveled(pushed(out, by: 3), like: samples)
        case .megaphone:
            // A horn: thin, with a hard peak in the middle, and pushed far past what it can carry.
            var out = samples
            for filter in [Filter.highPass(600, sampleRate), .highPass(600, sampleRate), .peak(1500, sampleRate, gain: 9), .lowPass(3800, sampleRate)] {
                out = filter.run(out)
            }
            return leveled(pushed(out, by: 8), like: samples)
        case .robot:
            // The voice multiplied by a low steady tone, which splits every pitch in two, and a copy of it a few
            // thousandths of a second later, which gives it its metal ring.
            let step = 2 * Double.pi * 50 / sampleRate
            var out = [Float](repeating: 0, count: samples.count)
            for n in samples.indices {
                out[n] = samples[n] * (0.25 + 0.75 * Float(sin(step * Double(n))))
            }
            let late = max(1, Int(0.006 * sampleRate))
            var ringing = out
            for n in late..<out.count {
                ringing[n] = out[n] + out[n - late] * 0.5
            }
            return leveled(ringing, like: samples)
        case .wall:
            // Only the low pitches get through a wall, and less of them.
            var out = samples
            for filter in [Filter.lowPass(500, sampleRate), .lowPass(500, sampleRate)] {
                out = filter.run(out)
            }
            return leveled(out, like: samples, at: 0.8)
        case .echo:
            return echoed(samples, sampleRate: sampleRate)
        }
    }

    /// More or less of the low and the high pitches. The result never passes full level.
    static func shaped(_ samples: [Float], bass: Double, treble: Double, sampleRate: Double) -> [Float] {
        guard sampleRate > 0, !samples.isEmpty, abs(bass) >= 0.005 || abs(treble) >= 0.005 else { return samples }
        var out = samples
        if abs(bass) >= 0.005 {
            out = Filter.lowShelf(220, sampleRate, gain: bass * VoiceTone.shelf).run(out)
        }
        if abs(treble) >= 0.005 {
            out = Filter.highShelf(3800, sampleRate, gain: treble * VoiceTone.shelf).run(out)
        }
        let peak = out.reduce(Float(0)) { max($0, abs($1)) }
        return peak > 0.98 ? out.map { $0 * 0.98 / peak } : out
    }

    /// How much of its level a voice keeps at `distance`, and the highest pitch that still carries.
    static func level(atDistance distance: Double) -> Float { Float(1 - 0.7 * min(max(distance, 0), 1)) }
    static func reach(atDistance distance: Double) -> Double { 14000 * pow(1600.0 / 14000, min(max(distance, 0), 1)) }

    /// The voice from further off: quieter, and with its high pitches and its deepest ones thinned, as air and
    /// distance do to a voice.
    static func far(_ samples: [Float], distance: Double, sampleRate: Double) -> [Float] {
        guard sampleRate > 0, !samples.isEmpty, distance >= 0.005 else { return samples }
        var out = Filter.lowPass(reach(atDistance: distance), sampleRate).run(samples)
        out = Filter.highPass(80 + 170 * distance, sampleRate).run(out)
        let gain = level(atDistance: distance)
        return out.map { $0 * gain }
    }

    /// Seconds between the voice and its first repeat, how loud that repeat is, and how much of each repeat comes back again.
    static let echoAfter = 0.25
    static let echoLevel: Float = 0.5
    static let echoAgain: Float = 0.45

    /// The take followed by repeats of itself, each quieter. The result is longer by `VoiceSound.echo.tail`.
    private static func echoed(_ samples: [Float], sampleRate: Double) -> [Float] {
        let total = samples.count + Int(VoiceSound.echo.tail * sampleRate)
        let after = max(1, Int(echoAfter * sampleRate))
        var repeats = [Float](repeating: 0, count: total)
        for n in after..<total {
            repeats[n] = (n - after < samples.count ? samples[n - after] : 0) + repeats[n - after] * echoAgain
        }
        var result = [Float](repeating: 0, count: total)
        var peak: Float = 0
        for n in 0..<total {
            result[n] = (n < samples.count ? samples[n] : 0) + repeats[n] * echoLevel
            peak = max(peak, abs(result[n]))
        }
        let down: Float = peak > 0.98 ? 0.98 / peak : 1
        // The last of the repeats fades, so the file does not end on a step.
        let fade = min(total, Int(0.15 * sampleRate))
        for n in 0..<total {
            let left = total - n
            result[n] *= down * (left < fade ? Float(left) / Float(fade) : 1)
        }
        return result
    }

    /// Pushes a sound into a soft ceiling: quiet parts pass, loud parts are flattened, which is what a small
    /// speaker or a horn does to a voice.
    private static func pushed(_ samples: [Float], by drive: Float) -> [Float] {
        let peak = samples.reduce(Float(0)) { max($0, abs($1)) }
        guard peak > 0 else { return samples }
        return samples.map { tanh($0 / peak * drive) }
    }

    /// `samples` as loud as `original` (times `share`), by its average level, and never past full level.
    /// A filter takes away part of a voice, and without this a phone or a wall would also make it quiet.
    private static func leveled(_ samples: [Float], like original: [Float], at share: Float = 1) -> [Float] {
        func level(_ values: [Float]) -> Float {
            values.isEmpty ? 0 : (values.reduce(Float(0)) { $0 + $1 * $1 } / Float(values.count)).squareRoot()
        }
        let now = level(samples)
        guard now > 0 else { return samples }
        var gain = level(original) / now * share
        let peak = samples.reduce(Float(0)) { max($0, abs($1)) }
        if peak * gain > 0.98 {
            gain = 0.98 / peak
        }
        return samples.map { $0 * gain }
    }

    /// A second-order filter (the "biquad" of the Audio EQ Cookbook).
    struct Filter {
        var b0: Double, b1: Double, b2: Double, a1: Double, a2: Double

        static func lowPass(_ frequency: Double, _ sampleRate: Double, q: Double = 0.707) -> Filter {
            let w = 2 * Double.pi * min(frequency, sampleRate * 0.45) / sampleRate
            let alpha = sin(w) / (2 * q)
            let a0 = 1 + alpha
            return Filter(b0: (1 - cos(w)) / 2 / a0, b1: (1 - cos(w)) / a0, b2: (1 - cos(w)) / 2 / a0, a1: -2 * cos(w) / a0, a2: (1 - alpha) / a0)
        }

        static func highPass(_ frequency: Double, _ sampleRate: Double, q: Double = 0.707) -> Filter {
            let w = 2 * Double.pi * min(frequency, sampleRate * 0.45) / sampleRate
            let alpha = sin(w) / (2 * q)
            let a0 = 1 + alpha
            return Filter(b0: (1 + cos(w)) / 2 / a0, b1: -(1 + cos(w)) / a0, b2: (1 + cos(w)) / 2 / a0, a1: -2 * cos(w) / a0, a2: (1 - alpha) / a0)
        }

        /// Raises (or with a negative `gain` lowers) the pitches around `frequency` by `gain` dB.
        static func peak(_ frequency: Double, _ sampleRate: Double, gain: Double, q: Double = 1.2) -> Filter {
            let w = 2 * Double.pi * min(frequency, sampleRate * 0.45) / sampleRate
            let amplitude = pow(10, gain / 40)
            let alpha = sin(w) / (2 * q)
            let a0 = 1 + alpha / amplitude
            return Filter(b0: (1 + alpha * amplitude) / a0, b1: -2 * cos(w) / a0, b2: (1 - alpha * amplitude) / a0, a1: -2 * cos(w) / a0, a2: (1 - alpha / amplitude) / a0)
        }

        /// Raises or lowers everything below `frequency` by `gain` dB.
        static func lowShelf(_ frequency: Double, _ sampleRate: Double, gain: Double) -> Filter {
            let w = 2 * Double.pi * min(frequency, sampleRate * 0.45) / sampleRate
            let a = pow(10, gain / 40)
            let alpha = sin(w) / 2 * 2.0.squareRoot()
            let root = 2 * a.squareRoot() * alpha
            let a0 = (a + 1) + (a - 1) * cos(w) + root
            return Filter(b0: a * ((a + 1) - (a - 1) * cos(w) + root) / a0, b1: 2 * a * ((a - 1) - (a + 1) * cos(w)) / a0, b2: a * ((a + 1) - (a - 1) * cos(w) - root) / a0,
                          a1: -2 * ((a - 1) + (a + 1) * cos(w)) / a0, a2: ((a + 1) + (a - 1) * cos(w) - root) / a0)
        }

        /// Raises or lowers everything above `frequency` by `gain` dB.
        static func highShelf(_ frequency: Double, _ sampleRate: Double, gain: Double) -> Filter {
            let w = 2 * Double.pi * min(frequency, sampleRate * 0.45) / sampleRate
            let a = pow(10, gain / 40)
            let alpha = sin(w) / 2 * 2.0.squareRoot()
            let root = 2 * a.squareRoot() * alpha
            let a0 = (a + 1) - (a - 1) * cos(w) + root
            return Filter(b0: a * ((a + 1) + (a - 1) * cos(w) + root) / a0, b1: -2 * a * ((a - 1) + (a + 1) * cos(w)) / a0, b2: a * ((a + 1) + (a - 1) * cos(w) - root) / a0,
                          a1: 2 * ((a - 1) - (a + 1) * cos(w)) / a0, a2: ((a + 1) - (a - 1) * cos(w) - root) / a0)
        }

        func run(_ samples: [Float]) -> [Float] {
            var x1 = 0.0, x2 = 0.0, y1 = 0.0, y2 = 0.0
            return samples.map { sample in
                let x = Double(sample)
                let y = b0 * x + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2
                x2 = x1
                x1 = x
                y2 = y1
                y1 = y
                return Float(y)
            }
        }
    }
}
