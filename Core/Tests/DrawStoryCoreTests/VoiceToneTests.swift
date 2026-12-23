import AVFoundation
import XCTest
@testable import DrawStoryCore

final class VoiceToneTests: XCTestCase {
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

    func testAPanelKeepsItsBassTrebleAndDistanceAndAnOlderOneHasNone() throws {
        var panel = Panel(voiceDuration: 1)
        XCTAssertTrue(panel.voiceTone.isPlain)
        XCTAssertFalse(panel.voiceIsProcessed)
        panel.voiceTone = VoiceTone(bass: 0.5, treble: -0.25, distance: 0.75)
        XCTAssertTrue(panel.voiceIsProcessed, "the exporter has to render a voice with a tone")
        let read = try JSONDecoder().decode(Panel.self, from: JSONEncoder().encode(panel))
        XCTAssertEqual(read.voiceTone, VoiceTone(bass: 0.5, treble: -0.25, distance: 0.75))

        let older = try JSONDecoder().decode(Panel.self, from: Data(#"{"id":"\#(UUID().uuidString)","voiceDuration":1}"#.utf8))
        XCTAssertTrue(older.voiceTone.isPlain)
        let wild = try JSONDecoder().decode(Panel.self, from: Data(#"{"id":"\#(UUID().uuidString)","voiceBass":7,"voiceTreble":-7,"voiceDistance":-3}"#.utf8))
        XCTAssertEqual(wild.voiceTone, VoiceTone(bass: 1, treble: -1, distance: 0))
    }

    func testAProjectKeepsHowFarTheMusicDropsAndAnOlderOneDropsItAsBefore() throws {
        var project = StoryProject(title: "Music")
        XCTAssertEqual(project.musicUnderVoice, VideoExporter.duckedShare)
        project.musicUnderVoice = 0.6
        let read = try JSONDecoder().decode(StoryProject.self, from: JSONEncoder().encode(project))
        XCTAssertEqual(read.musicUnderVoice, 0.6)
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(project)) as? [String: Any])
        object["musicUnderVoice"] = nil
        let older = try JSONDecoder().decode(StoryProject.self, from: JSONSerialization.data(withJSONObject: object))
        XCTAssertEqual(older.musicUnderVoice, VideoExporter.duckedShare)
        object["musicUnderVoice"] = 4
        XCTAssertEqual(try JSONDecoder().decode(StoryProject.self, from: JSONSerialization.data(withJSONObject: object)).musicUnderVoice, 1)
    }

    // MARK: Bass and treble

    func testMoreBassRaisesTheLowPitchesAndLeavesTheHighOnesAlone() {
        let voice = tones([(80, 0.1), (5000, 0.1)], seconds: 1)
        let more = VoiceSounds.shaped(voice, bass: 1, treble: 0, sampleRate: rate)
        XCTAssertEqual(amount(of: 80, in: more) / amount(of: 80, in: voice), pow(10, 9.0 / 20), accuracy: 0.35, "a whole step is about 9 dB")
        XCTAssertEqual(amount(of: 5000, in: more) / amount(of: 5000, in: voice), 1, accuracy: 0.08)
        let less = VoiceSounds.shaped(voice, bass: -1, treble: 0, sampleRate: rate)
        XCTAssertEqual(amount(of: 80, in: less) / amount(of: 80, in: voice), pow(10, -9.0 / 20), accuracy: 0.08)
    }

    func testLessTrebleLowersTheHighPitchesAndLeavesTheLowOnesAlone() {
        let voice = tones([(120, 0.1), (9000, 0.1)], seconds: 1)
        let less = VoiceSounds.shaped(voice, bass: 0, treble: -1, sampleRate: rate)
        XCTAssertEqual(amount(of: 9000, in: less) / amount(of: 9000, in: voice), pow(10, -9.0 / 20), accuracy: 0.08)
        XCTAssertEqual(amount(of: 120, in: less) / amount(of: 120, in: voice), 1, accuracy: 0.08)
        let more = VoiceSounds.shaped(voice, bass: 0, treble: 1, sampleRate: rate)
        XCTAssertGreaterThan(amount(of: 9000, in: more), amount(of: 9000, in: voice) * 2.2)
    }

    func testBassAndTrebleAtNoneChangeNothingAndALoudTakeIsHeldUnderFullLevel() {
        let voice = tones([(100, 0.3), (3000, 0.2)], seconds: 0.5)
        XCTAssertEqual(VoiceSounds.shaped(voice, bass: 0, treble: 0, sampleRate: rate), voice)
        let loud = tones([(100, 0.9)], seconds: 0.5)
        let raised = VoiceSounds.shaped(loud, bass: 1, treble: 1, sampleRate: rate)
        XCTAssertLessThanOrEqual(raised.reduce(Float(0)) { max($0, abs($1)) }, 0.981)
    }

    // MARK: Distance

    func testAVoiceFromFarOffIsQuieterAndHasLostItsHighPitches() {
        let voice = tones([(700, 0.2), (7000, 0.2)], seconds: 1)
        XCTAssertEqual(VoiceSounds.far(voice, distance: 0, sampleRate: rate), voice)
        let far = VoiceSounds.far(voice, distance: 1, sampleRate: rate)
        let middle = amount(of: 700, in: far) / amount(of: 700, in: voice)
        let high = amount(of: 7000, in: far) / amount(of: 7000, in: voice)
        XCTAssertEqual(middle, 0.3, accuracy: 0.06, "at the far end the voice keeps about a third of its level")
        XCTAssertLessThan(high, middle / 8, "and far fewer of its high pitches")
        let half = VoiceSounds.far(voice, distance: 0.5, sampleRate: rate)
        XCTAssertGreaterThan(amount(of: 700, in: half), amount(of: 700, in: far))
        XCTAssertLessThan(amount(of: 700, in: half), amount(of: 700, in: voice))
    }

    func testFromFarOffThereIsMoreOfTheRoomNextToTheVoice() throws {
        // A short burst, then quiet: what is heard in the quiet is the room.
        let take = root.appendingPathComponent("take.m4a")
        var samples = tones([(500, 0.4)], seconds: 0.3)
        samples += [Float](repeating: 0, count: Int(0.2 * rate))
        try write(samples, to: take)
        func roomShare(_ distance: Double) throws -> Double {
            let out = root.appendingPathComponent("out-\(distance).m4a")
            try VoiceProcessor.render(input: take, effect: .normal, tone: VoiceTone(distance: distance), room: .hallway, output: out)
            let heard = try read(out)
            return level(heard, from: 0.36, to: 0.5) / level(heard, from: 0.1, to: 0.25)
        }
        XCTAssertGreaterThan(try roomShare(1), try roomShare(0) * 1.3)
    }

    // MARK: A take remade

    func testATakeMadeFasterIsShorterAtTheSamePitchAndSlowerIsLonger() throws {
        let take = root.appendingPathComponent("take.m4a")
        try write(tones([(440, 0.3)], seconds: 2), to: take)
        let length = VoiceProcessor.duration(of: take)
        let fast = root.appendingPathComponent("fast.m4a")
        try VoiceProcessor.remake(input: take, speed: 2, output: fast)
        XCTAssertEqual(VoiceProcessor.duration(of: fast), length / 2, accuracy: 0.12)
        let heard = try read(fast)
        XCTAssertGreaterThan(amount(of: 440, in: heard), amount(of: 880, in: heard) * 5, "the pitch stays where it was")
        let slow = root.appendingPathComponent("slow.m4a")
        try VoiceProcessor.remake(input: take, speed: 0.8, output: slow)
        XCTAssertEqual(VoiceProcessor.duration(of: slow), length / 0.8, accuracy: 0.15)
    }

    func testATakeTurnedBackToFrontEndsWithWhatItStartedWith() throws {
        let take = root.appendingPathComponent("take.m4a")
        try write(tones([(300, 0.4)], seconds: 0.5) + [Float](repeating: 0, count: Int(0.5 * rate)), to: take)
        let turned = root.appendingPathComponent("turned.m4a")
        try VoiceProcessor.remake(input: take, backwards: true, output: turned)
        XCTAssertEqual(VoiceProcessor.duration(of: turned), VoiceProcessor.duration(of: take), accuracy: 0.05)
        let heard = try read(turned)
        let length = Double(heard.count) / rate
        XCTAssertLessThan(level(heard, from: 0.1, to: 0.35), 0.02, "the quiet half now comes first")
        XCTAssertGreaterThan(level(heard, from: length - 0.4, to: length - 0.15), 0.15)
    }

    // MARK: Helpers

    private func tones(_ parts: [(frequency: Double, amplitude: Double)], seconds: Double) -> [Float] {
        (0..<Int(seconds * rate)).map { index in
            Float(parts.reduce(0.0) { $0 + sin(2 * Double.pi * $1.frequency * Double(index) / rate) * $1.amplitude })
        }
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

    private func read(_ url: URL) throws -> [Float] {
        let file = try AVAudioFile(forReading: url)
        let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length))!
        try file.read(into: buffer)
        return Array(UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(buffer.frameLength)))
    }
}
