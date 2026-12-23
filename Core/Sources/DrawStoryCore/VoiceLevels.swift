import Foundation

/// How loud a voice take is from moment to moment, for moving a talking cut-out's mouth with it. The take is read
/// once, when this is made; every answer after that is a lookup.
public struct VoiceLevels: Equatable, Sendable {
    /// The length of the stretches a take is measured in, in seconds: one video frame at the usual 30 a second.
    public static let window = 1.0 / 30.0
    /// A closed mouth opens when the level rises to this.
    public static let openLevel = 0.30
    /// An open mouth closes when the level falls under this. It is lower than `openLevel`, so a voice that wavers
    /// around one level does not make the mouth flutter.
    public static let closeLevel = 0.18
    /// The shortest time a mouth stays open, in seconds.
    public static let minimumOpen = 0.08

    /// A take whose loudest stretch is under this is silent. Measured against itself, its noise would read as a
    /// voice at full level. `VoiceSplitter` draws the same line.
    static let quietest: Float = 0.001

    /// One value from 0 to 1 for each stretch of the take, in order. Empty for a take without a voice.
    let levels: [Float]
    /// The length of one stretch in seconds.
    let step: Double

    /// Reads the take at `url`. A file that is missing, cannot be read or holds only silence gives level 0 at
    /// every time, so its panel's mouths stay closed.
    public init(of url: URL) {
        guard let measured = try? VoiceSplitter.loudness(of: url, window: VoiceLevels.window), let peak = measured.levels.max(), peak > VoiceLevels.quietest else {
            self.init(levels: [], step: 0)
            return
        }
        self.init(levels: measured.levels.map { $0 / peak }, step: measured.window)
    }

    init(levels: [Float], step: Double) {
        self.levels = levels
        self.step = step
    }

    /// The take's loudness as `count` bars from 0 to 1, in order, for drawing it. A bar is as high as the loudest
    /// stretch it covers, so a short sound still shows in a narrow drawing.
    public func bars(_ count: Int) -> [Double] {
        guard count > 0 else { return [] }
        guard !levels.isEmpty else { return Array(repeating: 0, count: count) }
        return (0..<count).map { bar in
            let from = bar * levels.count / count
            let to = min(max(from + 1, (bar + 1) * levels.count / count), levels.count)
            return Double(levels[from..<to].max() ?? 0)
        }
    }

    /// How loud the voice is around `seconds` into the take, from 0 (silent) to 1 (the take's loudest moment).
    /// 0 before the take starts and after it ends.
    public func level(at seconds: Double) -> Double {
        guard seconds >= 0, seconds < Double(levels.count) * step else { return 0 }
        // Video frames at 30 a second sit exactly on the starts of the stretches. A hair is added before rounding
        // down so each lands on its own stretch and not, by a rounding error, on the one before.
        return Double(levels[min(Int(seconds / step + 0.0001), levels.count - 1)])
    }

    /// Whether the mouth is open on each of a panel's video frames. Frame `n` is judged by the level at
    /// `start + n / framesPerSecond` seconds into the take. The mouth opens when the level rises to `openLevel`,
    /// closes when it falls under `closeLevel`, and once open stays open for at least `minimumOpen`. An open
    /// stretch is shorter than that only where the list ends.
    public func mouthOpen(frames: Int, framesPerSecond: Double, from start: Double = 0) -> [Bool] {
        guard frames > 0, framesPerSecond > 0, framesPerSecond.isFinite else { return [] }
        guard !levels.isEmpty else { return [Bool](repeating: false, count: frames) }
        // The minimum is counted in whole frames and rounded up: two frames at 30 a second last 0.067 s, which is
        // under it. The hair keeps a product that should be whole, like 0.08 x 25, from rounding up one too many.
        let shortest = max(1, Int((VoiceLevels.minimumOpen * framesPerSecond - 0.0001).rounded(.up)))
        var open = false
        var held = 0
        var mouth: [Bool] = []
        mouth.reserveCapacity(frames)
        for frame in 0..<frames {
            let level = level(at: start + Double(frame) / framesPerSecond)
            if open {
                held += 1
                if held >= shortest, level < VoiceLevels.closeLevel {
                    open = false
                }
            } else if level >= VoiceLevels.openLevel {
                open = true
                held = 0
            }
            mouth.append(open)
        }
        return mouth
    }
}
