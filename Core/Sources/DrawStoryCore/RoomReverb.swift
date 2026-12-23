import Foundation

/// Makes a voice sound as if it were spoken in a room: a hallway, an empty factory, an old mall.
///
/// It is worked out here, sample by sample, and not by the system's reverb: this way a room sounds the same on
/// every device, and how long it rings can be measured. The design is the common one of eight comb filters side by
/// side followed by four all-pass filters (Schroeder's, with Moorer's damping, as in Freeverb), behind a single
/// repeating echo for the nearest hard wall.
/// How a room is set for one voice: how strong it is next to the voice, how long it rings, and how dull or bright
/// what comes back is. `standard` is the room as it was built.
public struct RoomMix: Equatable, Sendable {
    /// 0 is none of the room, 1 the room as built, 1.5 a voice nearly lost in it.
    public var amount: Double
    /// A factor on the room's ring time, 0.5 to 2.
    public var tail: Double
    /// -1 is as dull as it goes, 0 the room as built, 1 as bright as it goes.
    public var tone: Double

    public static let standard = RoomMix()

    public init(amount: Double = 1, tail: Double = 1, tone: Double = 0) {
        func inside(_ value: Double, _ range: ClosedRange<Double>, or standard: Double) -> Double {
            value.isFinite ? min(max(value, range.lowerBound), range.upperBound) : standard
        }
        self.amount = inside(amount, Panel.roomAmounts, or: 1)
        self.tail = inside(tail, Panel.roomTails, or: 1)
        self.tone = inside(tone, Panel.roomTones, or: 0)
    }
}

enum RoomReverb {
    /// What sets one room apart from another.
    struct Shape: Equatable {
        /// Seconds until the room's ring has dropped by 60 dB.
        var ringTime: Double
        /// How far apart the walls are, as a factor on the filters' lengths. 1 is a living room.
        var size: Double
        /// How much of the high pitches is lost each time the sound crosses the room, 0 to 1. Carpet, dust and
        /// distance make a room dull; tiles and steel keep it bright.
        var dullness: Float
        /// Seconds before the room answers at all.
        var wait: Double
        /// How loud the ring is next to the voice itself.
        var ring: Float
        /// The echo off the nearest hard wall: seconds until it comes back, how loud, and how much of it echoes again.
        var echoAfter: Double
        var echo: Float
        var echoAgain: Float
    }

    static func shape(for room: VoiceRoom) -> Shape? {
        switch room {
        case .none:
            return nil
        case .hallway:
            // Two hard walls close together: a quick flutter and a short, bright ring.
            return Shape(ringTime: 1.0, size: 0.7, dullness: 0.25, wait: 0.008, ring: 0.5, echoAfter: 0.045, echo: 0.3, echoAgain: 0.35)
        case .factory:
            // A long way to bare concrete and steel: a late echo that repeats, under a long ring.
            return Shape(ringTime: 3.0, size: 1.6, dullness: 0.3, wait: 0.035, ring: 0.6, echoAfter: 0.19, echo: 0.35, echoAgain: 0.4)
        case .mall:
            // Large and long, with glass, carpet and dust: everything comes back dull.
            return Shape(ringTime: 3.4, size: 1.9, dullness: 0.62, wait: 0.05, ring: 0.7, echoAfter: 0.11, echo: 0.22, echoAgain: 0.25)
        case .tiledRoom:
            // Small and hard: the walls answer at once.
            return Shape(ringTime: 0.7, size: 0.45, dullness: 0.1, wait: 0.003, ring: 0.55, echoAfter: 0.018, echo: 0.25, echoAgain: 0.3)
        }
    }

    /// Lengths of the comb and all-pass filters in samples at 44.1 kHz, chosen so their echoes do not fall on each other.
    private static let combs = [1116, 1188, 1277, 1356, 1422, 1491, 1557, 1617]
    private static let allPasses = [556, 441, 341, 225]

    /// The take in the room. The result is longer than the take by the room's tail, so the ring can die away, and
    /// the voice itself keeps its level. A take in no room comes back as it is.
    static func apply(_ room: VoiceRoom, to samples: [Float], sampleRate: Double, mix: RoomMix = .standard) -> [Float] {
        guard var shape = shape(for: room), sampleRate > 0, !samples.isEmpty else { return samples }
        shape.ringTime *= mix.tail
        // Brighter loses less of the high pitches on each crossing, duller more.
        shape.dullness = min(max(shape.dullness - Float(mix.tone) * 0.3, 0.02), 0.9)
        let amount = Float(mix.amount)
        // A longer ring needs a longer file. A shorter one keeps the room's own, so a panel's sound never ends earlier than before.
        let total = samples.count + Int(room.tail * max(1, mix.tail) * sampleRate)
        let scale = sampleRate / 44_100

        // The echo off the nearest wall, which goes on echoing a little quieter each time.
        let echoLength = max(1, Int(shape.echoAfter * sampleRate))
        var echo = [Float](repeating: 0, count: total)
        for n in echoLength..<total {
            let direct = n - echoLength < samples.count ? samples[n - echoLength] : 0
            echo[n] = direct * shape.echo + echo[n - echoLength] * shape.echoAgain
        }

        // What the room hears: the voice and its echo, a moment later.
        let wait = Int(shape.wait * sampleRate)
        var heard = [Float](repeating: 0, count: total)
        for n in wait..<total {
            let m = n - wait
            heard[n] = ((m < samples.count ? samples[m] : 0) + echo[m]) * 0.015
        }

        // Eight combs side by side. Each repeats what it hears after its own length, a little quieter and duller
        // each time, so that together they ring for `ringTime`.
        var ring = [Float](repeating: 0, count: total)
        for base in combs {
            let length = max(2, Int(Double(base) * shape.size * scale))
            let again = Float(pow(10, -3 * Double(length) / sampleRate / shape.ringTime))
            var line = [Float](repeating: 0, count: length)
            var position = 0
            var dulled: Float = 0
            for n in 0..<total {
                let out = line[position]
                dulled = out * (1 - shape.dullness) + dulled * shape.dullness
                line[position] = heard[n] + dulled * again
                ring[n] += out
                position += 1
                if position == length { position = 0 }
            }
        }
        // Four all-pass filters in a row smear the combs' separate echoes into one wash.
        for base in allPasses {
            let length = max(2, Int(Double(base) * min(shape.size, 1.2) * scale))
            var line = [Float](repeating: 0, count: length)
            var position = 0
            for n in 0..<total {
                let stored = line[position]
                let out = stored - ring[n]
                line[position] = ring[n] + stored * 0.5
                ring[n] = out
                position += 1
                if position == length { position = 0 }
            }
        }

        var result = [Float](repeating: 0, count: total)
        var peak: Float = 0
        for n in 0..<total {
            let value = (n < samples.count ? samples[n] : 0) + (echo[n] + ring[n] * shape.ring * 3) * amount
            result[n] = value
            peak = max(peak, abs(value))
        }
        // The ring adds to the voice. A loud take is turned down as a whole so nothing is clipped.
        let down: Float = peak > 0.98 ? 0.98 / peak : 1
        // The last of the tail fades, so the file does not end on a step.
        let fade = min(total, Int(0.15 * sampleRate))
        for n in 0..<total {
            let left = total - n
            result[n] *= down * (left < fade ? Float(left) / Float(fade) : 1)
        }
        return result
    }
}
