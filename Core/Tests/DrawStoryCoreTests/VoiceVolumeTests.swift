import AVFoundation
import XCTest
@testable import DrawStoryCore

final class VoiceVolumeTests: XCTestCase {
    private var root: URL!
    private var store: ProjectStore!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("drawstory-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        store = ProjectStore(root: root)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    // MARK: Model

    func testAPanelKeepsItsVolumeAndAFileWithoutOnePlaysAsRecorded() throws {
        var panel = Panel(voiceDuration: 1)
        XCTAssertEqual(panel.voiceVolume, 1)
        XCTAssertFalse(panel.voiceIsProcessed)
        panel.voiceVolume = 2
        XCTAssertTrue(panel.voiceIsProcessed, "a voice at another volume is rendered before it plays")
        let read = try JSONDecoder().decode(Panel.self, from: JSONEncoder().encode(panel))
        XCTAssertEqual(read.voiceVolume, 2)

        let id = UUID().uuidString
        let old = try JSONDecoder().decode(Panel.self, from: Data("{\"id\":\"\(id)\",\"voiceDuration\":2}".utf8))
        XCTAssertEqual(old.voiceVolume, 1)
        let wild = try JSONDecoder().decode(Panel.self, from: Data("{\"id\":\"\(id)\",\"voiceVolume\":90}".utf8))
        XCTAssertEqual(wild.voiceVolume, Panel.volumes.upperBound, "a volume out of range is brought back into it")
        let none = try JSONDecoder().decode(Panel.self, from: Data("{\"id\":\"\(id)\",\"voiceVolume\":0}".utf8))
        XCTAssertEqual(none.voiceVolume, Panel.volumes.lowerBound)
    }

    func testTheFormatIsAtLeastEightBecauseAnOlderVersionWouldDropTheVolumeAndTheDissolve() {
        XCTAssertGreaterThanOrEqual(StoryProject.currentFormat, 8)
    }

    // MARK: Measuring

    func testATakeIsMeasuredWhereItSpeaksAndNotOverItsPauses() {
        let rate = 44_100.0
        // A second of tone between two seconds of silence. Over the whole take the level would be a third lower.
        let samples: [Float] = (0..<Int(rate * 3)).map { index in
            let time = Double(index) / rate
            return time >= 1 && time < 2 ? Float(sin(2 * Double.pi * 300 * time) * 0.2) : 0
        }
        let measured = VoiceLoudness(samples: samples, sampleRate: rate)
        XCTAssertEqual(measured.level, 0.2 / 2.0.squareRoot(), accuracy: 0.005)
        XCTAssertEqual(measured.peak, 0.2, accuracy: 0.002)
        XCTAssertEqual(VoiceLoudness(samples: [Float](repeating: 0, count: 10_000), sampleRate: rate), VoiceLoudness(level: 0, peak: 0))
        XCTAssertEqual(VoiceLoudness(samples: [], sampleRate: rate).level, 0)
        XCTAssertEqual(VoiceLoudness(of: root.appendingPathComponent("missing.m4a")), VoiceLoudness(level: 0, peak: 0))
    }

    func testEveningBringsEveryTakeToTheMiddleLevel() {
        let quiet = VoiceLoudness(level: 0.05, peak: 0.07)
        let middle = VoiceLoudness(level: 0.1, peak: 0.14)
        let loud = VoiceLoudness(level: 0.2, peak: 0.28)
        XCTAssertEqual(VoiceLoudness.evened([quiet, middle, loud]), [2, 1, 0.5])
        XCTAssertEqual(VoiceLoudness.evened([loud, quiet]), [0.63, 2.5], "with two takes the level between them is the aim: 0.125")
        XCTAssertEqual(VoiceLoudness.evened([middle]), [1])
        XCTAssertEqual(VoiceLoudness.evened([]), [])
    }

    func testEveningNeverClipsATakeNorLeavesTheRangeAndSkipsSilence() {
        let peaky = VoiceLoudness(level: 0.05, peak: 0.7)
        let middle = VoiceLoudness(level: 0.1, peak: 0.14)
        let faint = VoiceLoudness(level: 0.001, peak: 0.002)
        let silent = VoiceLoudness(level: 0, peak: 0)
        // Five takes with a voice: the middle one of their levels is 0.1.
        let volumes = VoiceLoudness.evened([peaky, middle, faint, silent, middle, middle])
        XCTAssertEqual(volumes[0], 1.4, "twice as loud would push its peak past full level, so it stops at 0.98 / 0.7")
        XCTAssertEqual(volumes[1], 1)
        XCTAssertEqual(volumes[2], Panel.volumes.upperBound, "a hundred times as loud is outside the range")
        XCTAssertEqual(volumes[3], 1, "a take without a voice keeps its volume")
        XCTAssertEqual(VoiceLoudness.evened([silent, silent]), [1, 1])
    }

    // MARK: Rendering

    func testVolumeMakesTheRenderedTakeLouderOrQuieterAndNeverClipsIt() async throws {
        let take = root.appendingPathComponent("take.m4a")
        try writeTone(to: take, seconds: 1, amplitude: 0.2)
        let asRecorded = level(try await samples(of: take), from: 0.2, to: 0.8)

        let louder = root.appendingPathComponent("louder.m4a")
        try VoiceProcessor.render(input: take, effect: .normal, volume: 2, output: louder)
        let louderLevel = level(try await samples(of: louder), from: 0.2, to: 0.8)
        XCTAssertEqual(louderLevel, asRecorded * 2, accuracy: asRecorded * 0.2)

        let quieter = root.appendingPathComponent("quieter.m4a")
        try VoiceProcessor.render(input: take, effect: .normal, volume: 0.5, output: quieter)
        let quieterLevel = level(try await samples(of: quieter), from: 0.2, to: 0.8)
        XCTAssertEqual(quieterLevel, asRecorded * 0.5, accuracy: asRecorded * 0.06)

        let most = root.appendingPathComponent("most.m4a")
        try VoiceProcessor.render(input: take, effect: .normal, volume: 4, output: most)
        let sound = try await samples(of: most)
        XCTAssertLessThanOrEqual(Double(sound.map(abs).max() ?? 0), 1.0, "nothing passes full level")
        XCTAssertGreaterThan(level(sound, from: 0.2, to: 0.8), asRecorded * 3, "and it is still far louder than recorded")
    }

    func testLouderHoldsATakeJustUnderFullLevel() {
        let made = VoiceProcessor.louder([[0.5, -0.8, 0.1]], by: 3)
        XCTAssertEqual(Double(made[0][1]), -0.98, accuracy: 0.001)
        XCTAssertEqual(Double(made[0][0]), 0.5 * 0.98 / 0.8, accuracy: 0.001, "the whole take is scaled alike")
        XCTAssertEqual(VoiceProcessor.louder([[0, 0]], by: 3), [[0, 0]])
    }

    func testAVoiceAtHalfVolumeIsHalfAsLoudInTheVideo() async throws {
        let speaking = Panel(voiceDuration: 1)
        var project = try store.save(StoryProject(title: "Volume", panels: [speaking]))
        try writeTone(to: store.voiceURL(project: project.id, panel: speaking.id), seconds: 1, amplitude: 0.3)
        let full = root.appendingPathComponent("full.mp4")
        try await VideoExporter().export(project: project, store: store, to: full)
        project.panels[0].voiceVolume = 0.5
        project = try store.save(project)
        let half = root.appendingPathComponent("half.mp4")
        try await VideoExporter().export(project: project, store: store, to: half)
        let fullLevel = level(try await samples(of: full), from: 0.2, to: 0.8)
        let halfLevel = level(try await samples(of: half), from: 0.2, to: 0.8)
        XCTAssertEqual(halfLevel, fullLevel * 0.5, accuracy: fullLevel * 0.06)
    }

    // MARK: Helpers

    private func writeTone(to url: URL, seconds: Double, amplitude: Double) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let sampleRate = 44_100.0
        let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1)!
        let frames = AVAudioFrameCount(seconds * sampleRate)
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames)!
        buffer.frameLength = frames
        let samples = buffer.floatChannelData![0]
        for index in 0..<Int(frames) {
            samples[index] = Float(sin(2 * Double.pi * 300 * Double(index) / sampleRate) * amplitude)
        }
        let settings: [String: Any] = [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: sampleRate, AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 128_000]
        let file = try AVAudioFile(forWriting: url, settings: settings, commonFormat: .pcmFormatFloat32, interleaved: false)
        try file.write(from: buffer)
    }

    private func samples(of url: URL) async throws -> [Float] {
        let asset = AVURLAsset(url: url)
        let tracks = try await asset.loadTracks(withMediaType: .audio)
        let track = try XCTUnwrap(tracks.first)
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false,
            AVNumberOfChannelsKey: 1,
            AVSampleRateKey: 44_100
        ])
        reader.add(output)
        XCTAssertTrue(reader.startReading())
        var all: [Float] = []
        while let buffer = output.copyNextSampleBuffer(), let block = CMSampleBufferGetDataBuffer(buffer) {
            let length = CMBlockBufferGetDataLength(block)
            var chunk = [Float](repeating: 0, count: length / MemoryLayout<Float>.size)
            CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: length, destination: &chunk)
            all += chunk
        }
        return all
    }

    /// Root mean square of the sound between two times.
    private func level(_ samples: [Float], from: Double, to: Double) -> Double {
        let first = max(0, Int(from * 44_100))
        let last = min(samples.count, Int(to * 44_100))
        guard last > first else { return 0 }
        var sum = 0.0
        for index in first..<last {
            sum += Double(samples[index]) * Double(samples[index])
        }
        return (sum / Double(last - first)).squareRoot()
    }
}
