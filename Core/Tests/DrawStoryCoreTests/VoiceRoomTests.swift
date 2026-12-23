import AVFoundation
import XCTest
@testable import DrawStoryCore

final class VoiceRoomTests: XCTestCase {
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

    func testAPanelKeepsItsRoomAndItsCleanUp() throws {
        var panel = Panel(voiceDuration: 1)
        XCTAssertEqual(panel.voiceRoom, .none)
        XCTAssertFalse(panel.voiceClean)
        XCTAssertFalse(panel.voiceIsProcessed)
        panel.voiceRoom = .factory
        panel.voiceClean = true
        let read = try JSONDecoder().decode(Panel.self, from: JSONEncoder().encode(panel))
        XCTAssertEqual(read.voiceRoom, .factory)
        XCTAssertTrue(read.voiceClean)
        XCTAssertTrue(read.voiceIsProcessed)
    }

    func testAPanelFromAnOlderVersionHasNoRoomAndARoomThisVersionDoesNotKnowReadsAsNone() throws {
        let id = UUID().uuidString
        let old = try JSONDecoder().decode(Panel.self, from: Data("{\"id\":\"\(id)\",\"voiceDuration\":2}".utf8))
        XCTAssertEqual(old.voiceRoom, .none)
        XCTAssertFalse(old.voiceClean)
        let later = try JSONDecoder().decode(Panel.self, from: Data("{\"id\":\"\(id)\",\"voiceRoom\":\"submarine\",\"voiceClean\":true}".utf8))
        XCTAssertEqual(later.voiceRoom, .none)
        XCTAssertTrue(later.voiceClean)
    }

    func testTheFormatIsAtLeastSevenBecauseAnOlderVersionWouldDropTheRoom() {
        XCTAssertGreaterThanOrEqual(StoryProject.currentFormat, 7)
    }

    func testEveryRoomHasANameAndOnlyNoRoomHasNoTail() {
        for room in VoiceRoom.allCases {
            XCTAssertFalse(room.label.isEmpty)
            XCTAssertEqual(room.tail > 0, room != .none)
            XCTAssertEqual(RoomReverb.shape(for: room) == nil, room == .none)
        }
        XCTAssertEqual(Set(VoiceRoom.allCases.map(\.label)).count, VoiceRoom.allCases.count)
    }

    // MARK: Rendering

    func testARoomGoesOnSoundingAfterTheTakeAndADryTakeDoesNot() async throws {
        // A voice is closer to a rush of noise than to one held tone, and a held tone makes a room hum along.
        let take = root.appendingPathComponent("take.m4a")
        try write(to: take, parts: [(0.6, 0, 0.4)])
        let dryLevel = 0.4 / 3.0.squareRoot()

        var after: [VoiceRoom: Double] = [:]
        for room in VoiceRoom.allCases {
            let output = root.appendingPathComponent("\(room.rawValue).m4a")
            try VoiceProcessor.render(input: take, effect: .normal, room: room, output: output)
            let length = VoiceProcessor.duration(of: output)
            XCTAssertEqual(length, 0.6 + room.tail, accuracy: 0.12, "\(room.label) is as long as the take and its tail")
            let sound = try await samples(of: output)
            // Past the take's end, where a dry take has nothing.
            after[room] = level(sound, from: 0.66, to: 0.8)
            XCTAssertEqual(level(sound, from: 0.2, to: 0.5), dryLevel, accuracy: dryLevel * 0.3, "\(room.label) keeps the voice about as loud")
        }
        XCTAssertLessThan(try XCTUnwrap(after[VoiceRoom.none]), 0.002)
        for room in VoiceRoom.allCases where room != .none {
            XCTAssertGreaterThan(try XCTUnwrap(after[room]), 0.008, "\(room.label) still sounds after the take has ended")
        }
    }

    func testALargeRoomRingsLongerThanASmallOne() async throws {
        let take = root.appendingPathComponent("take.m4a")
        try write(to: take, parts: [(0.4, 0, 0.4)])
        var late: [VoiceRoom: Double] = [:]
        for room in [VoiceRoom.tiledRoom, .hallway, .factory, .mall] {
            let output = root.appendingPathComponent("\(room.rawValue).m4a")
            try VoiceProcessor.render(input: take, effect: .normal, room: room, output: output)
            // From 0.5 to 0.75 seconds after the take ended.
            late[room] = level(try await samples(of: output), from: 0.9, to: 1.15)
        }
        let tiled = try XCTUnwrap(late[.tiledRoom])
        let hallway = try XCTUnwrap(late[.hallway])
        XCTAssertGreaterThan(try XCTUnwrap(late[.factory]), hallway * 4, "a factory rings on where a hallway is nearly quiet")
        XCTAssertGreaterThan(try XCTUnwrap(late[.mall]), hallway * 4)
        XCTAssertGreaterThan(hallway, tiled * 2, "and a hallway rings longer than a small tiled room")
    }

    func testCleanUpTakesTheHissOutOfTheRenderedTake() async throws {
        let take = root.appendingPathComponent("noisy.m4a")
        // A second of hiss, a second of voice in the hiss, a second of hiss.
        try write(to: take, parts: [(1, 0, 0.03), (1, 0.4, 0.03), (1, 0, 0.03)])
        let plain = try await samples(of: take)
        let output = root.appendingPathComponent("clean.m4a")
        try VoiceProcessor.render(input: take, effect: .normal, clean: true, output: output)
        let cleaned = try await samples(of: output)
        XCTAssertEqual(VoiceProcessor.duration(of: output), 3, accuracy: 0.1)
        XCTAssertLessThan(level(cleaned, from: 0.2, to: 0.8), level(plain, from: 0.2, to: 0.8) * 0.3, "the pause is at least 10 dB quieter")
        XCTAssertEqual(level(cleaned, from: 1.2, to: 1.8), level(plain, from: 1.2, to: 1.8), accuracy: 0.05, "the voice keeps its level")
    }

    func testCleanUpPitchAndRoomWorkTogether() async throws {
        let take = root.appendingPathComponent("noisy.m4a")
        try write(to: take, parts: [(0.8, 0, 0.03), (0.8, 0.4, 0.03), (0.8, 0, 0.03)])
        let output = root.appendingPathComponent("all.m4a")
        try VoiceProcessor.render(input: take, effect: .high, room: .hallway, clean: true, output: output)
        XCTAssertEqual(VoiceProcessor.duration(of: output), 2.4 + VoiceRoom.hallway.tail, accuracy: 0.12)
        let sound = try await samples(of: output)
        XCTAssertGreaterThan(level(sound, from: 0.9, to: 1.5), 0.1)
    }

    // MARK: In the video

    func testARoomsTailRunsIntoTheNextPanelAndTheVideoKeepsItsLength() async throws {
        let speaking = Panel(voiceDuration: 1)
        let silent = Panel(stillDuration: 2)
        var project = try store.save(StoryProject(title: "Room", panels: [speaking, silent]))
        try write(to: store.voiceURL(project: project.id, panel: speaking.id), parts: [(1, 0.4, 0)])

        let dry = root.appendingPathComponent("dry.mp4")
        try await VideoExporter().export(project: project, store: store, to: dry)
        let dryDuration = try await AVURLAsset(url: dry).load(.duration).seconds
        let drySound = try await samples(of: dry)

        project.panels[0].voiceRoom = .factory
        project = try store.save(project)
        let wet = root.appendingPathComponent("wet.mp4")
        try await VideoExporter().export(project: project, store: store, to: wet)
        let wetDuration = try await AVURLAsset(url: wet).load(.duration).seconds
        let wetSound = try await samples(of: wet)

        XCTAssertEqual(dryDuration, 3, accuracy: 0.15)
        XCTAssertEqual(wetDuration, dryDuration, accuracy: 0.05, "a room does not make the video longer")
        XCTAssertLessThan(level(drySound, from: 1.2, to: 1.6), 0.003, "without a room the second panel is silent")
        XCTAssertGreaterThan(level(wetSound, from: 1.2, to: 1.6), 0.01, "the factory still rings in the second panel")
    }

    func testTwoVoicesInRoomsBothSoundWhereTheirPanelsMeet() async throws {
        let first = Panel(voiceDuration: 1)
        let second = Panel(voiceDuration: 1)
        var project = StoryProject(title: "Two", panels: [first, second])
        project.panels[0].voiceRoom = .mall
        project.panels[1].voiceRoom = .mall
        project = try store.save(project)
        // The first voice is one low tone, so its tail can be picked out from under the second, which is a rush of noise.
        try write(to: store.voiceURL(project: project.id, panel: first.id), parts: [(1, 0.3, 0)], frequency: 200)
        try write(to: store.voiceURL(project: project.id, panel: second.id), parts: [(1, 0, 0.3)])

        let output = root.appendingPathComponent("two.mp4")
        try await VideoExporter().export(project: project, store: store, to: output)
        let asset = AVURLAsset(url: output)
        let duration = try await asset.load(.duration).seconds
        let tracks = try await asset.loadTracks(withMediaType: .audio)
        XCTAssertEqual(duration, 2, accuracy: 0.15)
        XCTAssertEqual(tracks.count, 1, "the voices are still mixed into one track")
        let sound = try await samples(of: output)
        XCTAssertGreaterThan(level(sound, from: 1.2, to: 1.8), 0.3 / 3.0.squareRoot() * 0.8, "the second voice plays in full over the first one's tail")
        XCTAssertGreaterThan(tone(sound, at: 200, from: 1.15, to: 1.5), 0.004, "and the first voice's room is still heard under it")
    }

    // MARK: Helpers

    /// Writes stretches one after the other: each a tone of `amplitude` with hiss of `noise` over it.
    private func write(to url: URL, parts: [(seconds: Double, amplitude: Double, noise: Double)], frequency: Double = 300) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let sampleRate = 44_100.0
        let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1)!
        let frames = AVAudioFrameCount(parts.reduce(0) { $0 + $1.seconds } * sampleRate)
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames)!
        buffer.frameLength = frames
        let samples = buffer.floatChannelData![0]
        var generator = SystemRandomNumberGenerator()
        var index = 0
        for part in parts {
            for _ in 0..<Int(part.seconds * sampleRate) where index < Int(frames) {
                let voice = sin(2 * Double.pi * frequency * Double(index) / sampleRate) * part.amplitude
                samples[index] = Float(voice + Double.random(in: -1...1, using: &generator) * part.noise)
                index += 1
            }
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

    /// How much of one pitch the sound holds between two times, as that tone's amplitude.
    private func tone(_ samples: [Float], at frequency: Double, from: Double, to: Double) -> Double {
        let first = max(0, Int(from * 44_100))
        let last = min(samples.count, Int(to * 44_100))
        guard last > first else { return 0 }
        var real = 0.0
        var imaginary = 0.0
        for index in first..<last {
            let angle = 2 * Double.pi * frequency * Double(index) / 44_100
            real += Double(samples[index]) * cos(angle)
            imaginary += Double(samples[index]) * sin(angle)
        }
        return 2 * (real * real + imaginary * imaginary).squareRoot() / Double(last - first)
    }
}
