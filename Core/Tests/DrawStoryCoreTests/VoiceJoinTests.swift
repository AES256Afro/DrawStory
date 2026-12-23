import AVFoundation
import XCTest
@testable import DrawStoryCore

final class VoiceJoinTests: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("drawstory-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    func testJoinLeavesOutWhatLiesBetweenTheStretches() throws {
        let take = root.appendingPathComponent("take.m4a")
        try write(to: take, parts: [(0.4, 0.5), (0.4, 0), (0.4, 0.5)])
        let joined = root.appendingPathComponent("joined.m4a")
        try VoiceSplitter.join(take, ranges: [0...0.4, 0.8...1.2], to: joined)
        XCTAssertEqual(VoiceProcessor.duration(of: joined), 0.8, accuracy: 0.08)
        // The silent middle is gone: no bar of the result is silent, apart from the encoder's lead-in.
        let bars = VoiceLevels(of: joined).bars(8)
        XCTAssertGreaterThan(bars[2...5].min() ?? 0, 0.3, "the middle of the result is the two tones meeting, not the pause")
    }

    func testJoinOfTheWholeTakeKeepsItsLength() throws {
        let take = root.appendingPathComponent("take.m4a")
        try write(to: take, parts: [(1.0, 0.4)])
        let joined = root.appendingPathComponent("joined.m4a")
        try VoiceSplitter.join(take, ranges: [0...1.0], to: joined)
        XCTAssertEqual(VoiceProcessor.duration(of: joined), VoiceProcessor.duration(of: take), accuracy: 0.08)
    }

    func testJoinReplacesAFileAlreadyThereAndRefusesNothing() throws {
        let take = root.appendingPathComponent("take.m4a")
        try write(to: take, parts: [(1.0, 0.4)])
        let joined = root.appendingPathComponent("joined.m4a")
        try Data("old".utf8).write(to: joined)
        try VoiceSplitter.join(take, ranges: [0.2...0.5], to: joined)
        XCTAssertEqual(VoiceProcessor.duration(of: joined), 0.3, accuracy: 0.08)
        XCTAssertThrowsError(try VoiceSplitter.join(take, ranges: [], to: joined))
        XCTAssertThrowsError(try VoiceSplitter.join(take, ranges: [5...6], to: joined), "a stretch past the end holds nothing")
        XCTAssertFalse(FileManager.default.fileExists(atPath: joined.path), "a join that wrote nothing leaves no file")
    }

    func testBarsFollowTheLoudness() throws {
        let take = root.appendingPathComponent("take.m4a")
        try write(to: take, parts: [(0.5, 0), (0.5, 0.6)])
        let levels = VoiceLevels(of: take)
        let bars = levels.bars(10)
        XCTAssertEqual(bars.count, 10)
        XCTAssertLessThan(bars[1], 0.1, "the quiet half")
        XCTAssertGreaterThan(bars[8], 0.7, "the loud half")
        XCTAssertTrue(bars.allSatisfy { $0 >= 0 && $0 <= 1 })
        XCTAssertEqual(levels.bars(0), [])
        XCTAssertEqual(levels.bars(2000).count, 2000, "more bars than measured stretches still gives every bar a value")

        let silent = root.appendingPathComponent("silent.m4a")
        try write(to: silent, parts: [(0.5, 0)])
        XCTAssertEqual(VoiceLevels(of: silent).bars(4), [0, 0, 0, 0])
        XCTAssertEqual(VoiceLevels(of: root.appendingPathComponent("missing.m4a")).bars(3), [0, 0, 0])
    }

    func testATakeAtASpeechVoicesRateCanBeCutJoinedAndGivenAVoiceEffect() throws {
        // The iPad's speech voices hand over 22050 Hz mono, which the AAC encoder will not write at 96 kbit/s.
        for rate in [16_000.0, 22_050.0, 24_000.0, 44_100.0] {
            let take = root.appendingPathComponent("take-\(Int(rate)).m4a")
            try write(to: take, parts: [(0.5, 0.5), (0.5, 0.3)], sampleRate: rate)
            let joined = root.appendingPathComponent("joined-\(Int(rate)).m4a")
            XCTAssertNoThrow(try VoiceSplitter.join(take, ranges: [0...0.3, 0.6...1.0], to: joined), "join at \(rate)")
            XCTAssertEqual(VoiceProcessor.duration(of: joined), 0.7, accuracy: 0.1, "at \(rate)")
            let part = root.appendingPathComponent("part-\(Int(rate)).m4a")
            XCTAssertNoThrow(try VoiceSplitter.cut(take, ranges: [0.1...0.6], to: [part]), "cut at \(rate)")
            XCTAssertEqual(VoiceProcessor.duration(of: part), 0.5, accuracy: 0.1, "at \(rate)")
            let high = root.appendingPathComponent("high-\(Int(rate)).m4a")
            XCTAssertNoThrow(try VoiceProcessor.render(input: take, effect: .high, output: high), "voice effect at \(rate)")
            XCTAssertGreaterThan(VoiceProcessor.duration(of: high), 0.5, "at \(rate)")
        }
    }

    /// A 440 Hz tone in parts, each a length in seconds and an amplitude; amplitude 0 is silence.
    private func write(to url: URL, parts: [(seconds: Double, amplitude: Double)], sampleRate: Double = 44_100.0) throws {
        let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1)!
        let frames = AVAudioFrameCount(parts.reduce(0) { $0 + $1.seconds } * sampleRate)
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames)!
        buffer.frameLength = frames
        let samples = buffer.floatChannelData![0]
        var index = 0
        for part in parts {
            let count = min(Int(part.seconds * sampleRate), Int(frames) - index)
            for step in 0..<count {
                samples[index + step] = Float(sin(2 * Double.pi * 440 * Double(index + step) / sampleRate) * part.amplitude)
            }
            index += count
        }
        let settings: [String: Any] = [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: sampleRate, AVNumberOfChannelsKey: 1]
        let file = try AVAudioFile(forWriting: url, settings: settings, commonFormat: .pcmFormatFloat32, interleaved: false)
        try file.write(from: buffer)
    }
}
