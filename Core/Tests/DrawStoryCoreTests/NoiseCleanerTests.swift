import XCTest
@testable import DrawStoryCore

final class NoiseCleanerTests: XCTestCase {
    private let rate = 44_100.0

    /// Three seconds: hiss all the way through and a voice-like tone in the middle second.
    private func take(noise: Float = 0.02, voice: Float = 0.3, hum: Float = 0) -> [Float] {
        var generator = SystemRandomNumberGenerator()
        return (0..<Int(rate * 3)).map { i in
            let t = Double(i) / rate
            var sample = Float.random(in: -1...1, using: &generator) * noise
            sample += hum * Float(sin(2 * .pi * 40 * t))
            if t >= 1, t < 2 {
                for (harmonic, share) in [(150.0, 1.0), (300.0, 0.6), (450.0, 0.4), (900.0, 0.3), (1800.0, 0.2)] {
                    sample += voice * Float(share) * 0.4 * Float(sin(2 * .pi * harmonic * t))
                }
            }
            return sample
        }
    }

    private func decibels(_ samples: [Float], from start: Double, to end: Double) -> Double {
        let part = samples[Int(start * rate)..<Int(end * rate)]
        let mean = part.reduce(0.0) { $0 + Double($1) * Double($1) } / Double(part.count)
        return 10 * log10(max(mean, 1e-20))
    }

    func testHissBetweenWordsGoesDownAndTheVoiceStays() {
        let recorded = take()
        let cleaned = NoiseCleaner.clean(recorded, sampleRate: rate)
        XCTAssertEqual(cleaned.count, recorded.count)

        let hissBefore = decibels(recorded, from: 0.2, to: 0.8)
        let hissAfter = decibels(cleaned, from: 0.2, to: 0.8)
        XCTAssertLessThan(hissAfter, hissBefore - 12, "the pause should be at least 12 dB quieter")

        let voiceBefore = decibels(recorded, from: 1.2, to: 1.8)
        let voiceAfter = decibels(cleaned, from: 1.2, to: 1.8)
        XCTAssertEqual(voiceAfter, voiceBefore, accuracy: 1.5, "the voice keeps its level")
    }

    func testLouderNoiseStillLeavesTheVoiceItsLevel() {
        // Noise only 10 dB under the voice. What is left of the voice is measured against the voice alone.
        let recorded = take(noise: 0.06)
        let voiceAlone = take(noise: 0)
        let cleaned = NoiseCleaner.clean(recorded, sampleRate: rate)
        XCTAssertLessThan(decibels(cleaned, from: 2.2, to: 2.8), decibels(recorded, from: 2.2, to: 2.8) - 10)
        XCTAssertEqual(decibels(cleaned, from: 1.2, to: 1.8), decibels(voiceAlone, from: 1.2, to: 1.8), accuracy: 2)
    }

    func testRumbleBelowTheVoiceIsCut() {
        // The hum is far louder than the hiss, so it is what the pause's level shows.
        let recorded = take(noise: 0.002, hum: 0.2)
        let cleaned = NoiseCleaner.clean(recorded, sampleRate: rate)
        XCTAssertLessThan(decibels(cleaned, from: 0.2, to: 0.8), decibels(recorded, from: 0.2, to: 0.8) - 20)
    }

    func testATakeWithoutAPauseKeepsItsLevel() {
        // Nothing says which part of a steady sound is noise, so only the rumble cut is applied.
        var generator = SystemRandomNumberGenerator()
        let steady = (0..<Int(rate * 2)).map { _ in Float.random(in: -0.1...0.1, using: &generator) }
        let cleaned = NoiseCleaner.clean(steady, sampleRate: rate)
        XCTAssertEqual(decibels(cleaned, from: 0.5, to: 1.5), decibels(steady, from: 0.5, to: 1.5), accuracy: 0.3)
    }

    func testAHumUnderTheWholeTakeDoesNotHideThePauses() {
        // Hiss and a loud low hum together: the hum goes and the hiss in the pause still goes down.
        let recorded = take(noise: 0.02, hum: 0.2)
        let quietHiss = take(noise: 0.02)
        let cleaned = NoiseCleaner.clean(recorded, sampleRate: rate)
        XCTAssertLessThan(decibels(cleaned, from: 0.2, to: 0.8), decibels(quietHiss, from: 0.2, to: 0.8) - 10)
        XCTAssertEqual(decibels(cleaned, from: 1.2, to: 1.8), decibels(quietHiss, from: 1.2, to: 1.8), accuracy: 2)
    }

    func testSilenceAndShortTakesComeBackUnchanged() {
        let silence = [Float](repeating: 0, count: Int(rate))
        XCTAssertEqual(NoiseCleaner.clean(silence, sampleRate: rate), silence)
        let short: [Float] = (0..<2_000).map { Float(sin(Double($0) / 10)) * 0.3 }
        XCTAssertEqual(NoiseCleaner.clean(short, sampleRate: rate), short)
        XCTAssertEqual(NoiseCleaner.clean([], sampleRate: rate), [])
    }

    func testATakeWithExactSilenceAroundTheVoiceKeepsTheVoice() {
        // The speech voice writes exact zeros between its words: there is no room noise to learn.
        var spoken = take(noise: 0)
        let cleaned = NoiseCleaner.clean(spoken, sampleRate: rate)
        XCTAssertEqual(decibels(cleaned, from: 1.2, to: 1.8), decibels(spoken, from: 1.2, to: 1.8), accuracy: 1.5)
        spoken.removeAll()
    }
}
