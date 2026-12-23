import Foundation

/// One word of a panel's text and the stretch of the panel it is on screen for, in seconds from the panel's start.
/// It shows from `start` up to `end`, the end itself not included.
public struct TimedWord: Equatable, Sendable {
    public var text: String
    public var start: Double
    public var end: Double

    public init(text: String, start: Double, end: Double) {
        self.text = text
        self.start = start
        self.end = end
    }
}

/// Splits a panel's text into words for captions that show one word at a time.
public enum CaptionWords {
    /// The fewest letters a word is counted as. Without it "a" or "I" would be gone in a video frame or two.
    static let fewestLetters = 3

    /// The words of a panel's text with the stretch of the panel each one shows for.
    ///
    /// Words are split at whitespace and keep their punctuation. They share `speech`, the part of the panel where
    /// the voice sounds, back to back and in proportion to their letters and digits, each counted as at least
    /// `fewestLetters`. There is no recognition of the take behind this, so a word shows about when it is said, not
    /// exactly then. With `speech` nil the words share the whole panel. A `speech` that leaves the panel is cut to
    /// it, and one that lies outside it altogether is read as the whole panel. Empty text gives no words.
    public static func timed(_ text: String, duration: Double, speech: ClosedRange<Double>?) -> [TimedWord] {
        let words = text.split(whereSeparator: \.isWhitespace).map(String.init)
        guard !words.isEmpty else { return [] }
        let length = max(0, duration)
        var first = 0.0
        var last = length
        if let speech {
            let lower = min(max(speech.lowerBound, 0), length)
            let upper = min(max(speech.upperBound, 0), length)
            if upper > lower {
                first = lower
                last = upper
            }
        }
        let weights = words.map { word in Double(max(fewestLetters, word.filter { $0.isLetter || $0.isNumber }.count)) }
        let total = weights.reduce(0, +)
        var timed: [TimedWord] = []
        var start = first
        var counted = 0.0
        for (word, weight) in zip(words, weights) {
            counted += weight
            // Each end is worked out from the start of the stretch, so rounding does not add up along the line.
            let end = first + (last - first) * counted / total
            timed.append(TimedWord(text: word, start: start, end: end))
            start = end
        }
        timed[timed.count - 1].end = last
        return timed
    }

    /// The word showing at `time`, or nil between or outside them.
    public static func word(in words: [TimedWord], at time: Double) -> String? {
        words.first { time >= $0.start && time < $0.end }?.text
    }
}
