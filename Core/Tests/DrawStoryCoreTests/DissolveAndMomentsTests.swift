import AVFoundation
import CoreGraphics
import ImageIO
import XCTest
@testable import DrawStoryCore

final class DissolveAndMomentsTests: XCTestCase {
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

    func testTheChoiceIsSavedAndAnOlderPanelHasNoDissolve() throws {
        var panel = Panel()
        XCTAssertFalse(panel.dissolveIn)
        XCTAssertFalse(panel.isAnimatedStill)
        panel.dissolveIn = true
        XCTAssertTrue(panel.isAnimatedStill, "a dissolving panel is painted anew for each video frame")
        let read = try JSONDecoder().decode(Panel.self, from: JSONEncoder().encode(panel))
        XCTAssertTrue(read.dissolveIn)
        let old = try JSONDecoder().decode(Panel.self, from: Data("{\"id\":\"\(UUID().uuidString)\"}".utf8))
        XCTAssertFalse(old.dissolveIn)
    }

    func testADissolveGoesFromAllOfThePanelBeforeToNoneOfItInSixTenthsOfASecond() {
        var panel = Panel()
        XCTAssertEqual(panel.dissolveShare(at: 0, duration: 2), 0, "no dissolve unless it is chosen")
        panel.dissolveIn = true
        XCTAssertEqual(panel.dissolveShare(at: 0, duration: 2), 1)
        XCTAssertEqual(panel.dissolveShare(at: -0.01, duration: 2), 1, "a first video frame a hair before the panel is still all of the panel before")
        XCTAssertEqual(panel.dissolveShare(at: 0.3, duration: 2), 0.5, accuracy: 0.0001)
        XCTAssertEqual(panel.dissolveShare(at: 0.6, duration: 2), 0, accuracy: 0.0001)
        XCTAssertEqual(panel.dissolveShare(at: 1.5, duration: 2), 0)
        XCTAssertEqual(panel.dissolveShare(at: 0.125, duration: 0.5), 0.5, accuracy: 0.0001, "on a short panel the dissolve takes half of it")
        XCTAssertEqual(panel.dissolveShare(at: 0.1, duration: 0), 0)
        panel.fadeIn = true
        XCTAssertEqual(panel.dissolveShare(at: 0, duration: 2), 0, "a panel that fades in from black does that and does not dissolve")
    }

    // MARK: In the video

    func testAPanelDissolvesOutOfThePanelBeforeItInTheVideo() async throws {
        var project = try redThenBlue()
        let cut = root.appendingPathComponent("cut.mp4")
        _ = try await VideoExporter().export(project: project, store: store, to: cut)
        let justAfter = 1 + 0.5 / 30.0
        let cutFrame = try await picture(of: AVURLAsset(url: cut), at: justAfter).at(x: 0.5, y: 0.3)
        XCTAssertTrue(isBlue(cutFrame), "without a dissolve the second panel is there at once: \(cutFrame)")

        project.panels[1].dissolveIn = true
        project = try store.save(project)
        let output = root.appendingPathComponent("dissolve.mp4")
        _ = try await VideoExporter().export(project: project, store: store, to: output)
        let asset = AVURLAsset(url: output)
        let duration = try await asset.load(.duration).seconds
        XCTAssertEqual(duration, 3, accuracy: 0.1, "a dissolve does not change the video's length")

        let before = try await picture(of: asset, at: 0.5).at(x: 0.5, y: 0.3)
        XCTAssertTrue(isRed(before), "the first panel is untouched: \(before)")
        let first = try await picture(of: asset, at: justAfter).at(x: 0.5, y: 0.3)
        XCTAssertTrue(isRed(first), "the second panel's first video frame is still the first panel's picture: \(first)")
        let half = try await picture(of: asset, at: 1.3).at(x: 0.5, y: 0.3)
        XCTAssertTrue(half.r > 70 && half.r < 190 && half.b > 70 && half.b < 190, "half way the two pictures are mixed: \(half)")
        let after = try await picture(of: asset, at: 1.7).at(x: 0.5, y: 0.3)
        XCTAssertTrue(isBlue(after), "and then the second panel shows alone: \(after)")
    }

    func testAfterAFadeOutAPanelComesOutOfBlackAndAFadeInWinsOverADissolve() async throws {
        var project = try redThenBlue()
        project.panels[0].fadeOut = true
        project.panels[1].dissolveIn = true
        project = try store.save(project)
        let output = root.appendingPathComponent("black.mp4")
        _ = try await VideoExporter().export(project: project, store: store, to: output)
        let half = try await picture(of: AVURLAsset(url: output), at: 1.3).at(x: 0.5, y: 0.3)
        XCTAssertTrue(half.r < 70 && half.b > 60 && half.b < 180, "the blue comes up out of black, with no red in it: \(half)")

        project.panels[0].fadeOut = false
        project.panels[1].fadeIn = true
        project = try store.save(project)
        let faded = root.appendingPathComponent("faded.mp4")
        _ = try await VideoExporter().export(project: project, store: store, to: faded)
        let first = try await picture(of: AVURLAsset(url: faded), at: 1 + 0.5 / 30.0).at(x: 0.5, y: 0.3)
        XCTAssertTrue(first.r < 60 && first.b < 60, "a panel set to both fades in from black: \(first)")
    }

    func testTheFirstPanelHasNothingToDissolveOutOf() async throws {
        var project = try redThenBlue()
        project.panels[0].dissolveIn = true
        project = try store.save(project)
        let output = root.appendingPathComponent("first.mp4")
        _ = try await VideoExporter().export(project: project, store: store, to: output)
        let start = try await picture(of: AVURLAsset(url: output), at: 0.02).at(x: 0.5, y: 0.3)
        XCTAssertTrue(isRed(start), "\(start)")
    }

    // MARK: The moment under the playhead

    func testTheMomentUnderThePlayheadIsThePictureTheVideoHasThere() async throws {
        var project = try redThenBlue()
        project.panels[1].dissolveIn = true
        project.panels[0].text = "First"
        project.showCaptions = true
        project = try store.save(project)
        let output = root.appendingPathComponent("video.mp4")
        _ = try await VideoExporter().export(project: project, store: store, to: output)
        let asset = AVURLAsset(url: output)

        let moments = StoryMoments(project: project, store: store)
        XCTAssertEqual(moments.duration, 3, accuracy: 0.001)
        let any = try XCTUnwrap(moments.image(at: 0.5))
        XCTAssertEqual([any.width, any.height], [960, 540], "painted smaller than the video, in the same shape")

        for time in [0.2, 0.9, 1 + 0.5 / 30.0, 1.3, 1.45, 2.5] {
            let there = Pixels(try XCTUnwrap(moments.image(at: time))).at(x: 0.5, y: 0.3)
            let inVideo = try await picture(of: asset, at: time).at(x: 0.5, y: 0.3)
            XCTAssertEqual(Double(there.r), Double(inVideo.r), accuracy: 30, "red at \(time) s: \(there) under the playhead, \(inVideo) in the video")
            XCTAssertEqual(Double(there.b), Double(inVideo.b), accuracy: 30, "blue at \(time) s: \(there) under the playhead, \(inVideo) in the video")
        }
        let caption = Pixels(try XCTUnwrap(moments.image(at: 0.5)))
        XCTAssertTrue(caption.has({ $0.r < 60 && $0.g < 60 && $0.b < 60 }, x: 0.4...0.6, y: 0.85...0.97), "the caption's dark bar is in the picture")

        let past = Pixels(try XCTUnwrap(moments.image(at: 99))).at(x: 0.5, y: 0.3)
        XCTAssertTrue(isBlue(past), "a time past the end gives the last picture: \(past)")
        let early = Pixels(try XCTUnwrap(moments.image(at: -5))).at(x: 0.5, y: 0.3)
        XCTAssertTrue(isRed(early), "a time before the start gives the first: \(early)")
        let back = Pixels(try XCTUnwrap(moments.image(at: 0.5))).at(x: 0.5, y: 0.3)
        XCTAssertTrue(isRed(back), "going back in time works as going forward does: \(back)")
    }

    func testAMomentOnTheTitleCardShowsTheCardAndAProjectWithoutPanelsHasNoPicture() throws {
        var project = try redThenBlue()
        project.titleCard = TextCard(enabled: true, text: "Kite day", seconds: 2)
        project = try store.save(project)
        let moments = StoryMoments(project: project, store: store, longSide: 480)
        XCTAssertEqual(moments.duration, 5, accuracy: 0.001)
        let card = Pixels(try XCTUnwrap(moments.image(at: 1))).at(x: 0.1, y: 0.1)
        XCTAssertTrue(card.r > 215 && card.g > 215 && card.b > 215, "the card's white page: \(card)")
        let panel = Pixels(try XCTUnwrap(moments.image(at: 2.5))).at(x: 0.5, y: 0.3)
        XCTAssertTrue(isRed(panel), "the first panel comes after the card: \(panel)")

        var empty = StoryProject(title: "Empty")
        empty.panels = []
        XCTAssertNil(StoryMoments(project: empty, store: store).image(at: 0))
    }

    // MARK: The sound alone

    func testTheSoundAloneIsMixedForThePlayhead() async throws {
        let speaking = Panel(voiceDuration: 1)
        let project = try store.save(StoryProject(title: "Sound", panels: [speaking, Panel(stillDuration: 1)]))
        try writeTone(to: store.voiceURL(project: project.id, panel: speaking.id), seconds: 1, amplitude: 0.3)
        let output = root.appendingPathComponent("mix/sound.m4a")
        let made = try await VideoExporter().mixSound(project: project, store: store, to: output)
        XCTAssertTrue(made)
        let sound = try await samples(of: output)
        XCTAssertEqual(level(sound, from: 0.2, to: 0.8), 0.3 / 2.0.squareRoot(), accuracy: 0.03, "the voice is in it at its own level")

        let silent = try store.save(StoryProject(title: "Silent", panels: [Panel(stillDuration: 1)]))
        let none = root.appendingPathComponent("mix/none.m4a")
        let madeNone = try await VideoExporter().mixSound(project: silent, store: store, to: none)
        XCTAssertFalse(madeNone)
        XCTAssertFalse(FileManager.default.fileExists(atPath: none.path), "a project without sound writes no file")
    }

    // MARK: Helpers

    private typealias Color = (r: Int, g: Int, b: Int, a: Int)

    private struct Pixels {
        let width: Int
        let height: Int
        private let bytes: [UInt8]

        init(_ image: CGImage) {
            let width = image.width
            let height = image.height
            var bytes = [UInt8](repeating: 0, count: width * height * 4)
            bytes.withUnsafeMutableBytes { raw in
                let context = CGContext(data: raw.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
                context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            }
            self.width = width
            self.height = height
            self.bytes = bytes
        }

        /// The pixel at fractions of the width and height from the top left.
        func at(x: Double, y: Double) -> Color {
            let column = min(max(Int(x * Double(width)), 0), width - 1)
            let row = min(max(Int(y * Double(height)), 0), height - 1)
            let index = (row * width + column) * 4
            return (Int(bytes[index]), Int(bytes[index + 1]), Int(bytes[index + 2]), Int(bytes[index + 3]))
        }

        /// True when a pixel of the rectangle, given in fractions of the width and height, passes the test.
        func has(_ test: (Color) -> Bool, x: ClosedRange<Double>, y: ClosedRange<Double>) -> Bool {
            for row in stride(from: y.lowerBound, to: y.upperBound, by: 1 / Double(height)) {
                for column in stride(from: x.lowerBound, to: x.upperBound, by: 1 / Double(width)) where test(at(x: column, y: row)) {
                    return true
                }
            }
            return false
        }
    }

    private func isRed(_ c: Color) -> Bool {
        c.r > 150 && c.g < 110 && c.b < 110
    }

    private func isBlue(_ c: Color) -> Bool {
        c.b > 150 && c.r < 110 && c.g < 110
    }

    /// Two panels whose pictures are one color each: a second of red, then two seconds of blue.
    private func redThenBlue() throws -> StoryProject {
        var first = Panel(stillDuration: 1)
        first.frames[0].photo = .picture
        var second = Panel(stillDuration: 2)
        second.frames[0].photo = .picture
        let project = try store.save(StoryProject(title: "Two colors", panels: [first, second]))
        try writeColor(to: store.photoURL(project: project.id, frame: first.frames[0].id), (0.9, 0.1, 0.1))
        try writeColor(to: store.photoURL(project: project.id, frame: second.frames[0].id), (0.1, 0.1, 0.9))
        return project
    }

    private func picture(of asset: AVURLAsset, at seconds: Double) async throws -> Pixels {
        let generator = AVAssetImageGenerator(asset: asset)
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        return Pixels(try await generator.image(at: CMTime(seconds: seconds, preferredTimescale: 600)).image)
    }

    private func writeColor(to url: URL, _ color: (Double, Double, Double)) throws {
        let context = CGContext(data: nil, width: 400, height: 300, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(red: color.0, green: color.1, blue: color.2, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 400, height: 300))
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let type = url.pathExtension == "jpg" ? "public.jpeg" : "public.png"
        let destination = try XCTUnwrap(CGImageDestinationCreateWithURL(url as CFURL, type as CFString, 1, nil))
        CGImageDestinationAddImage(destination, try XCTUnwrap(context.makeImage()), nil)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
    }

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
