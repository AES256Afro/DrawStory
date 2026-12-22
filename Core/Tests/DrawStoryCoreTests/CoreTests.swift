import AVFoundation
import CoreGraphics
import ImageIO
import XCTest
@testable import DrawStoryCore

final class CoreTests: XCTestCase {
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

    // MARK: Store

    func testCreateSaveLoadList() throws {
        var project = try store.create(title: "Cat and glass")
        XCTAssertEqual(project.panels.count, 1)
        project.panels.append(Panel(voiceDuration: 1.5, voiceEffect: .high))
        project = try store.save(project)

        let loaded = try store.load(project.id)
        XCTAssertEqual(loaded.title, "Cat and glass")
        XCTAssertEqual(loaded.panels, project.panels)
        XCTAssertEqual(loaded.panels[1].voiceEffect, .high)

        Thread.sleep(forTimeInterval: 0.02)
        let other = try store.create(title: "Second")
        XCTAssertEqual(store.list().map(\.id), [other.id, project.id], "most recently changed first")
        XCTAssertGreaterThan(try store.load(other.id).updatedAt, try store.load(project.id).updatedAt, "dates keep milliseconds on disk")

        try store.delete(other.id)
        XCTAssertEqual(store.list().map(\.id), [project.id])
    }

    func testListSkipsBrokenFolders() throws {
        let project = try store.create(title: "Good")
        let broken = store.directory(for: UUID())
        try FileManager.default.createDirectory(at: broken, withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: broken.appendingPathComponent("project.json"))
        XCTAssertEqual(store.list().map(\.id), [project.id])
    }

    func testExportURLIsUniqueAndSafe() throws {
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        let first = store.exportURL(title: "Cat/Glass: part 1?", date: date)
        XCTAssertFalse(first.lastPathComponent.contains("/"))
        XCTAssertFalse(first.lastPathComponent.contains(":"))
        XCTAssertTrue(first.lastPathComponent.hasPrefix("Cat Glass part 1 "))
        try FileManager.default.createDirectory(at: store.exportsDirectory, withIntermediateDirectories: true)
        try Data().write(to: first)
        let second = store.exportURL(title: "Cat/Glass: part 1?", date: date)
        XCTAssertNotEqual(first, second)
        XCTAssertTrue(second.lastPathComponent.hasSuffix(" 2.mp4"))
        XCTAssertEqual(ProjectStore.safeFileName("  \n "), "Untitled")
    }

    // MARK: Timing

    func testTimelineFollowsVoices() {
        let project = StoryProject(title: "T", panels: [
            Panel(voiceDuration: 1.2),
            Panel(),
            Panel(voiceDuration: 0.2)
        ])
        let timeline = project.timeline
        XCTAssertEqual(timeline.map(\.start), [0, 1.2, 3.2])
        XCTAssertEqual(timeline.map(\.duration), [1.2, 2.0, 0.5], "no voice uses the still length; a very short take is held for the minimum")
        XCTAssertEqual(project.totalDuration, 3.7, accuracy: 0.0001)
        XCTAssertEqual(TimeText.short(3.7), "0:04")
        XCTAssertEqual(TimeText.short(112), "1:52")
    }

    // MARK: Voice

    func testPitchRenderKeepsLength() throws {
        let input = root.appendingPathComponent("in.m4a")
        try writeTone(to: input, seconds: 1.0)
        XCTAssertEqual(VoiceProcessor.duration(of: input), 1.0, accuracy: 0.1)
        for effect in [VoiceEffect.high, .low] {
            let output = root.appendingPathComponent("\(effect.rawValue).m4a")
            try VoiceProcessor.render(input: input, effect: effect, output: output)
            XCTAssertEqual(VoiceProcessor.duration(of: output), 1.0, accuracy: 0.15, "\(effect) changes pitch, not length")
        }
    }

    // MARK: Export

    func testExportWithoutVoiceIsSilentVideo() async throws {
        var project = StoryProject(title: "Silent", panels: [Panel(stillDuration: 1.0), Panel(stillDuration: 1.5)])
        project = try store.save(project)
        try writePicture(to: store.imageURL(project: project.id, panel: project.panels[0].id), gray: 0.2)
        // The second panel has no picture: it must come out as a blank frame, not an error.

        let output = store.exportURL(title: project.title)
        try await VideoExporter().export(project: project, store: store, to: output)

        let asset = AVURLAsset(url: output)
        let duration = try await asset.load(.duration).seconds
        XCTAssertEqual(duration, 2.5, accuracy: 0.1)
        let video = try await asset.loadTracks(withMediaType: .video)
        XCTAssertEqual(video.count, 1)
        let size = try await video[0].load(.naturalSize)
        XCTAssertEqual(size, CGSize(width: 1920, height: 1080))
        let audio = try await asset.loadTracks(withMediaType: .audio)
        XCTAssertTrue(audio.isEmpty)
    }

    func testExportWithVoiceHasAudioAndVoiceLength() async throws {
        var project = StoryProject(title: "Voiced", panels: [Panel(voiceDuration: 1.0, voiceEffect: .high), Panel(stillDuration: 1.0), Panel(voiceDuration: 0.8)])
        project = try store.save(project)
        for (index, panel) in project.panels.enumerated() {
            try writePicture(to: store.imageURL(project: project.id, panel: panel.id), gray: 0.2 + 0.3 * Double(index))
        }
        try writeTone(to: store.voiceURL(project: project.id, panel: project.panels[0].id), seconds: 1.0)
        try writeTone(to: store.voiceURL(project: project.id, panel: project.panels[2].id), seconds: 0.8)

        let output = store.exportURL(title: project.title)
        let reported = Reported()
        try await VideoExporter().export(project: project, store: store, to: output) { reported.set($0) }

        let asset = AVURLAsset(url: output)
        let duration = try await asset.load(.duration).seconds
        XCTAssertEqual(duration, 2.8, accuracy: 0.15)
        let videoTracks = try await asset.loadTracks(withMediaType: .video)
        let audioTracks = try await asset.loadTracks(withMediaType: .audio)
        XCTAssertEqual(videoTracks.count, 1)
        XCTAssertEqual(audioTracks.count, 1)
        XCTAssertEqual(reported.last, 1.0)
    }

    func testExportWithNoPanelsFails() async throws {
        let project = StoryProject(title: "Empty", panels: [])
        do {
            try await VideoExporter().export(project: project, store: store, to: store.exportURL(title: "Empty"))
            XCTFail("expected an error")
        } catch let error as ExportError {
            guard case .noPanels = error else { return XCTFail("wrong error: \(error)") }
        }
    }

    // MARK: Helpers

    private final class Reported: @unchecked Sendable {
        private let lock = NSLock()
        private var value = 0.0
        func set(_ new: Double) { lock.lock(); value = new; lock.unlock() }
        var last: Double { lock.lock(); defer { lock.unlock() }; return value }
    }

    private func writePicture(to url: URL, gray: Double) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let context = CGContext(data: nil, width: 480, height: 270, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(red: gray, green: gray, blue: gray, alpha: 1))
        context.fill(CGRect(x: 100, y: 60, width: 200, height: 120))
        let image = context.makeImage()!
        let destination = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil)!
        CGImageDestinationAddImage(destination, image, nil)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
    }

    private func writeTone(to url: URL, seconds: Double) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let sampleRate = 44_100.0
        let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1)!
        let frames = AVAudioFrameCount(seconds * sampleRate)
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames)!
        buffer.frameLength = frames
        let samples = buffer.floatChannelData![0]
        for index in 0..<Int(frames) {
            samples[index] = Float(sin(2 * Double.pi * 440 * Double(index) / sampleRate) * 0.4)
        }
        let settings: [String: Any] = [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: sampleRate, AVNumberOfChannelsKey: 1]
        let file = try AVAudioFile(forWriting: url, settings: settings, commonFormat: .pcmFormatFloat32, interleaved: false)
        try file.write(from: buffer)
    }
}
