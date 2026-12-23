import AVFoundation
import XCTest
@testable import DrawStoryCore

final class VoiceSoundTests: XCTestCase {
    private let rate = 44_100.0
    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("drawstory-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    // MARK: Model

    func testAPanelKeepsItsSoundAndItsRoomSettings() throws {
        var panel = Panel(voiceDuration: 1)
        XCTAssertEqual(panel.voiceSound, .none)
        XCTAssertEqual(panel.roomMix, .standard)
        XCTAssertFalse(panel.voiceIsProcessed)
        panel.voiceSound = .radio
        XCTAssertTrue(panel.voiceIsProcessed, "a sound alone means the take is rendered before it plays")
        panel.voiceRoom = .mall
        panel.roomMix = RoomMix(amount: 0.4, tail: 1.5, tone: -0.6)
        let read = try JSONDecoder().decode(Panel.self, from: JSONEncoder().encode(panel))
        XCTAssertEqual(read.voiceSound, .radio)
        XCTAssertEqual(read.voiceRoomAmount, 0.4, accuracy: 0.0001)
        XCTAssertEqual(read.voiceRoomTail, 1.5, accuracy: 0.0001)
        XCTAssertEqual(read.voiceRoomTone, -0.6, accuracy: 0.0001)
    }

    func testAnOlderPanelHasThePlainSoundAndTheRoomAsBuiltAndWildNumbersAreBroughtInside() throws {
        let id = UUID().uuidString
        let old = try JSONDecoder().decode(Panel.self, from: Data("{\"id\":\"\(id)\",\"voiceDuration\":2,\"voiceRoom\":\"factory\"}".utf8))
        XCTAssertEqual(old.voiceSound, .none)
        XCTAssertEqual(old.roomMix, .standard)
        let wild = try JSONDecoder().decode(Panel.self, from: Data("{\"id\":\"\(id)\",\"voiceSound\":\"kazoo\",\"voiceRoomAmount\":9,\"voiceRoomTail\":0,\"voiceRoomTone\":-7}".utf8))
        XCTAssertEqual(wild.voiceSound, .none, "a sound this version does not know is played plain")
        XCTAssertEqual(wild.voiceRoomAmount, 1.5)
        XCTAssertEqual(wild.voiceRoomTail, 0.5)
        XCTAssertEqual(wild.voiceRoomTone, -1)
        XCTAssertEqual(RoomMix(amount: .nan, tail: .infinity, tone: .nan), .standard)
    }

    func testHowLongAVoiceGoesOnAfterItsLastWord() {
        var panel = Panel(voiceDuration: 1)
        XCTAssertEqual(panel.voiceTail, 0)
        panel.voiceRoom = .factory
        XCTAssertEqual(panel.voiceTail, 2.6, accuracy: 0.0001)
        panel.voiceRoomTail = 2
        XCTAssertEqual(panel.voiceTail, 5.2, accuracy: 0.0001, "a ring set twice as long needs twice the room")
        panel.voiceRoomTail = 0.5
        XCTAssertEqual(panel.voiceTail, 2.6, accuracy: 0.0001, "a shorter ring keeps the room's own, so nothing ends earlier than before")
        panel.voiceSound = .echo
        XCTAssertEqual(panel.voiceTail, 4.0, accuracy: 0.0001, "the echo's repeats come on top")
        panel.voiceRoom = .none
        XCTAssertEqual(panel.voiceTail, 1.4, accuracy: 0.0001)
    }

    func testEverySoundHasANameAndOnlyTheEchoAddsLength() {
        XCTAssertEqual(VoiceSound.allCases.count, 7)
        XCTAssertEqual(Set(VoiceSound.allCases.map(\.label)).count, 7)
        for sound in VoiceSound.allCases {
            XCTAssertEqual(sound.tail > 0, sound == .echo)
        }
    }

    func testTheFormatIsTenBecauseAnOlderVersionWouldDropTheSoundAndTheRoomSettings() {
        XCTAssertGreaterThanOrEqual(StoryProject.currentFormat, 10)
    }

    // MARK: The room's settings

    func testNoneOfTheRoomLeavesTheVoiceAsItWasAndHalfOfItRingsHalfAsLoud() {
        let take = burst(seconds: 0.4, amplitude: 0.05)
        let none = RoomReverb.apply(.factory, to: take, sampleRate: rate, mix: RoomMix(amount: 0))
        for index in stride(from: 0, to: take.count, by: 97) {
            XCTAssertEqual(none[index], take[index], accuracy: 0.000001)
        }
        XCTAssertEqual(level(none, from: 0.5, to: 2.5), 0, accuracy: 0.0000001, "nothing rings after the take")

        let whole = RoomReverb.apply(.factory, to: take, sampleRate: rate)
        let half = RoomReverb.apply(.factory, to: take, sampleRate: rate, mix: RoomMix(amount: 0.5))
        let more = RoomReverb.apply(.factory, to: take, sampleRate: rate, mix: RoomMix(amount: 1.5))
        let ringing = level(whole, from: 0.5, to: 2.0)
        XCTAssertGreaterThan(ringing, 0.0005)
        XCTAssertEqual(level(half, from: 0.5, to: 2.0) / ringing, 0.5, accuracy: 0.02)
        XCTAssertEqual(level(more, from: 0.5, to: 2.0) / ringing, 1.5, accuracy: 0.05)
        XCTAssertEqual(whole, RoomReverb.apply(.factory, to: take, sampleRate: rate, mix: .standard), "the room as built is what it was before it had settings")
    }

    func testALongerRingIsStillThereWhenTheRoomAsBuiltHasGoneQuiet() {
        let take = burst(seconds: 0.3, amplitude: 0.05)
        let built = RoomReverb.apply(.hallway, to: take, sampleRate: rate)
        let longer = RoomReverb.apply(.hallway, to: take, sampleRate: rate, mix: RoomMix(tail: 2))
        let shorter = RoomReverb.apply(.hallway, to: take, sampleRate: rate, mix: RoomMix(tail: 0.5))
        // The hallway rings for about a second. 0.6 to 1.0 s after the take, a ring twice as long has lost far less.
        XCTAssertGreaterThan(level(longer, from: 0.9, to: 1.3), level(built, from: 0.9, to: 1.3) * 2)
        XCTAssertLessThan(level(shorter, from: 0.9, to: 1.3), level(built, from: 0.9, to: 1.3) * 0.5)
        XCTAssertEqual(built.count, take.count + Int(1.2 * rate))
        XCTAssertEqual(longer.count, take.count + Int(2.4 * rate), "the file is as much longer as the ring")
        XCTAssertEqual(shorter.count, built.count, "a shorter ring does not shorten the file")
    }

    func testABrighterRoomKeepsMoreOfTheHighPitchesThanADullerOne() {
        let take = burst(seconds: 0.3, amplitude: 0.05)
        func sharpness(_ tone: Double) -> Double {
            let out = RoomReverb.apply(.mall, to: take, sampleRate: rate, mix: RoomMix(tone: tone))
            // How fast the ring wiggles: the level of the step from each sample to the next, next to the level itself.
            // Measured once the echoes off the nearest wall have died away: those are the voice again, at any tone.
            let first = Int(1.4 * rate), last = Int(2.4 * rate)
            var steps = 0.0, whole = 0.0
            for index in first..<last {
                steps += pow(Double(out[index] - out[index - 1]), 2)
                whole += pow(Double(out[index]), 2)
            }
            return steps / whole
        }
        XCTAssertGreaterThan(sharpness(1), sharpness(0) * 1.3)
        XCTAssertLessThan(sharpness(-1), sharpness(0) * 0.8)
    }

    // MARK: Sounds

    func testThePlainSoundChangesNothing() {
        let take = tones([(440, 0.2)], seconds: 0.2)
        XCTAssertEqual(VoiceSounds.apply(.none, to: take, sampleRate: rate), take)
    }

    func testAPhoneKeepsTheMiddleAndLosesTheLowAndTheHigh() {
        let take = tones([(100, 0.2), (1000, 0.2), (6000, 0.2)], seconds: 1)
        let out = VoiceSounds.apply(.phone, to: take, sampleRate: rate)
        XCTAssertEqual(out.count, take.count)
        XCTAssertGreaterThan(amount(of: 1000, in: out), amount(of: 100, in: out) * 8)
        XCTAssertGreaterThan(amount(of: 1000, in: out), amount(of: 6000, in: out) * 5)
        XCTAssertEqual(level(out, from: 0.2, to: 1), level(take, from: 0.2, to: 1), accuracy: level(take, from: 0.2, to: 1) * 0.05, "a phone is as loud as the voice was")
    }

    func testAWallLetsOnlyTheLowThroughAndALittleQuieter() {
        let take = tones([(120, 0.2), (1000, 0.2), (4000, 0.2)], seconds: 1)
        let out = VoiceSounds.apply(.wall, to: take, sampleRate: rate)
        XCTAssertGreaterThan(amount(of: 120, in: out), amount(of: 1000, in: out) * 8)
        XCTAssertGreaterThan(amount(of: 120, in: out), amount(of: 4000, in: out) * 50)
        XCTAssertEqual(level(out, from: 0.2, to: 1) / level(take, from: 0.2, to: 1), 0.8, accuracy: 0.05)
    }

    func testARadioAndAMegaphoneAddOvertonesAPlainVoiceDoesNotHave() {
        let take = tones([(800, 0.3)], seconds: 1)
        XCTAssertLessThan(amount(of: 2400, in: take), amount(of: 800, in: take) * 0.001)
        for sound in [VoiceSound.radio, .megaphone] {
            let out = VoiceSounds.apply(sound, to: take, sampleRate: rate)
            XCTAssertEqual(out.count, take.count)
            XCTAssertGreaterThan(amount(of: 2400, in: out), amount(of: 800, in: out) * 0.05, "\(sound) is pushed until it gives")
        }
        let low = tones([(150, 0.3), (1500, 0.3)], seconds: 1)
        let horn = VoiceSounds.apply(.megaphone, to: low, sampleRate: rate)
        XCTAssertGreaterThan(amount(of: 1500, in: horn), amount(of: 150, in: horn) * 5, "a megaphone is thin")
    }

    func testARobotSplitsAPitchInTwo() {
        let take = tones([(1083, 0.3)], seconds: 1)
        let out = VoiceSounds.apply(.robot, to: take, sampleRate: rate)
        XCTAssertEqual(out.count, take.count)
        XCTAssertGreaterThan(amount(of: 1133, in: out), amount(of: 1083, in: out) * 2)
        XCTAssertGreaterThan(amount(of: 1033, in: out), amount(of: 1083, in: out) * 2)
    }

    func testAnEchoRepeatsTheVoiceQuieterEachTimeAndMakesTheTakeLonger() {
        var take = tones([(500, 0.4)], seconds: 0.05)
        take += [Float](repeating: 0, count: Int(1.0 * rate))
        let out = VoiceSounds.apply(.echo, to: take, sampleRate: rate)
        XCTAssertEqual(out.count, take.count + Int(1.4 * rate))
        let said = level(out, from: 0, to: 0.05)
        XCTAssertEqual(level(out, from: 0.25, to: 0.30) / said, 0.5, accuracy: 0.02, "the first repeat, a quarter of a second later")
        XCTAssertEqual(level(out, from: 0.50, to: 0.55) / said, 0.225, accuracy: 0.02, "the second, quieter")
        XCTAssertEqual(level(out, from: 0.10, to: 0.20), 0, accuracy: 0.000001, "and nothing in between")
    }

    func testNoSoundEverPassesFullLevel() {
        var generator = SplitMix(seed: 7)
        let loud = (0..<Int(0.5 * rate)).map { _ in Float.random(in: -0.97...0.97, using: &generator) }
        for sound in VoiceSound.allCases {
            let out = VoiceSounds.apply(sound, to: loud, sampleRate: rate)
            XCTAssertFalse(out.contains { !$0.isFinite }, "\(sound)")
            XCTAssertLessThanOrEqual(out.reduce(Float(0)) { max($0, abs($1)) }, 1.0, "\(sound)")
        }
    }

    // MARK: Rendering a take

    func testTheRenderedFileIsLongerWithAnEchoAndTheSameLengthThroughAPhone() throws {
        let take = root.appendingPathComponent("take.m4a")
        try write(tones([(300, 0.3)], seconds: 1.0), to: take)
        let length = VoiceProcessor.duration(of: take)
        let phone = root.appendingPathComponent("phone.m4a")
        try VoiceProcessor.render(input: take, effect: .normal, sound: .phone, output: phone)
        XCTAssertEqual(VoiceProcessor.duration(of: phone), length, accuracy: 0.1)
        let echo = root.appendingPathComponent("echo.m4a")
        try VoiceProcessor.render(input: take, effect: .normal, sound: .echo, output: echo)
        XCTAssertEqual(VoiceProcessor.duration(of: echo), length + 1.4, accuracy: 0.1)

        var panel = Panel(voiceDuration: 1)
        panel.voiceSound = .echo
        panel.voiceRoom = .hallway
        panel.voiceRoomTail = 2
        let both = root.appendingPathComponent("both.m4a")
        try VoiceProcessor.render(input: take, panel: panel, output: both)
        XCTAssertEqual(VoiceProcessor.duration(of: both), length + panel.voiceTail, accuracy: 0.1, "the file is as long as the panel says the voice goes on")
    }

    // MARK: Helpers

    private func tones(_ parts: [(frequency: Double, amplitude: Double)], seconds: Double) -> [Float] {
        (0..<Int(seconds * rate)).map { index in
            Float(parts.reduce(0.0) { $0 + sin(2 * Double.pi * $1.frequency * Double(index) / rate) * $1.amplitude })
        }
    }

    /// Hiss that starts and stops: a room rings on a sound like this without singing at one pitch.
    private func burst(seconds: Double, amplitude: Float) -> [Float] {
        var generator = SplitMix(seed: 11)
        return (0..<Int(seconds * rate)).map { _ in Float.random(in: -amplitude...amplitude, using: &generator) }
    }

    private func level(_ samples: [Float], from: Double, to: Double) -> Double {
        let first = max(0, Int(from * rate)), last = min(samples.count, Int(to * rate))
        guard last > first else { return 0 }
        return (samples[first..<last].reduce(0.0) { $0 + Double($1) * Double($1) } / Double(last - first)).squareRoot()
    }

    /// How much of one pitch is in a sound, measured after the first fifth of a second so a filter has settled.
    private func amount(of frequency: Double, in samples: [Float]) -> Double {
        let first = Int(0.2 * rate)
        var sine = 0.0, cosine = 0.0
        for index in first..<samples.count {
            let angle = 2 * Double.pi * frequency * Double(index) / rate
            sine += Double(samples[index]) * sin(angle)
            cosine += Double(samples[index]) * cos(angle)
        }
        return 2 * (sine * sine + cosine * cosine).squareRoot() / Double(samples.count - first)
    }

    private func write(_ samples: [Float], to url: URL) throws {
        let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1)!
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count))!
        buffer.frameLength = AVAudioFrameCount(samples.count)
        samples.withUnsafeBufferPointer { buffer.floatChannelData![0].update(from: $0.baseAddress!, count: samples.count) }
        let settings: [String: Any] = [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: rate, AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 128_000]
        let file = try AVAudioFile(forWriting: url, settings: settings, commonFormat: .pcmFormatFloat32, interleaved: false)
        try file.write(from: buffer)
    }
}

/// The same numbers on every run, so a test of a sound does not pass on one run and fail on the next.
private struct SplitMix: RandomNumberGenerator {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}
