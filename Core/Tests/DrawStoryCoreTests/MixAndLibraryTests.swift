import AVFoundation
import CoreGraphics
import ImageIO
import XCTest
@testable import DrawStoryCore

final class MixAndLibraryTests: XCTestCase {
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

    func testPanelFromVersion3LoadsWithNothingNew() throws {
        let id = UUID()
        let old = """
        {"id":"\(id.uuidString)","text":"A hill","stillDuration":2,"voiceEffect":"normal","frames":[{"id":"\(id.uuidString)","hold":2}]}
        """
        let panel = try JSONDecoder().decode(Panel.self, from: Data(old.utf8))
        XCTAssertEqual(panel.motion, .none)
        XCTAssertTrue(panel.sounds.isEmpty)
        XCTAssertTrue(panel.cutouts.isEmpty)
        XCTAssertFalse(panel.isAnimatedStill)
    }

    func testPanAndZoomRectangles() {
        let whole = CGRect(x: 0, y: 0, width: 1, height: 1)
        XCTAssertEqual(PanelMotion.none.visibleRect(at: 0.7), whole)
        XCTAssertEqual(PanelMotion.zoomIn.visibleRect(at: 0), whole)
        let close = PanelMotion.zoomIn.visibleRect(at: 1)
        XCTAssertEqual(close.minX, 0.1, accuracy: 0.0001)
        XCTAssertEqual(close.width, 0.8, accuracy: 0.0001)
        XCTAssertEqual(PanelMotion.zoomOut.visibleRect(at: 1), whole)
        XCTAssertEqual(PanelMotion.zoomIn.visibleRect(at: 0.5).width, 0.9, accuracy: 0.0001)
        XCTAssertEqual(PanelMotion.slideRight.visibleRect(at: 0).minX, 0, accuracy: 0.0001)
        XCTAssertEqual(PanelMotion.slideRight.visibleRect(at: 1).minX, 0.15, accuracy: 0.0001)
        XCTAssertEqual(PanelMotion.slideLeft.visibleRect(at: 1).minX, 0, accuracy: 0.0001)
        XCTAssertEqual(PanelMotion.slideLeft.visibleRect(at: 2).minX, 0, accuracy: 0.0001, "progress past the end stays at the end")
        for motion in PanelMotion.allCases {
            for progress in [0.0, 0.3, 1.0] {
                let rect = motion.visibleRect(at: progress)
                XCTAssertTrue(rect.minX >= -0.0001 && rect.maxX <= 1.0001 && rect.minY >= -0.0001 && rect.maxY <= 1.0001, "\(motion) never shows past the picture's edge")
                XCTAssertEqual(rect.width, rect.height, accuracy: 0.0001, "\(motion) keeps the picture's shape")
            }
        }
    }

    func testCutoutSlides() {
        var cutout = Cutout(name: "Boat", x: 0.2, y: 0.5, width: 300, height: 200)
        XCTAssertFalse(cutout.moves)
        XCTAssertEqual(cutout.center(at: 0.5).x, 0.2)
        cutout.endX = 0.8
        cutout.endY = 0.6
        XCTAssertTrue(cutout.moves)
        XCTAssertEqual(cutout.center(at: 0).x, 0.2, accuracy: 0.0001)
        XCTAssertEqual(cutout.center(at: 0.5).x, 0.5, accuracy: 0.0001)
        XCTAssertEqual(cutout.center(at: 1).y, 0.6, accuracy: 0.0001)
        var panel = Panel()
        panel.cutouts = [cutout]
        XCTAssertTrue(panel.isAnimatedStill)
    }

    func testTemplates() {
        XCTAssertEqual(ProjectTemplate.blank.make(title: "A").panels.count, 1)
        XCTAssertEqual(ProjectTemplate.fourPanels.make(title: "B").panels.count, 4)
        let tall = ProjectTemplate.tallShort.make(title: "C")
        XCTAssertEqual([tall.width, tall.height], [1080, 1920])
        XCTAssertEqual(tall.totalDuration, 15, accuracy: 0.0001)
        XCTAssertEqual(Set(tall.panels.map(\.sceneID)), [tall.scenes[0].id])
        XCTAssertEqual(ProjectTemplate.stopMotion.make(title: "D").framesPerSecond, 8)
    }

    // MARK: History and library

    func testHistoryKeepsTheNewestAndSkipsRepeats() throws {
        let project = try store.create(title: "History")
        let frame = project.panels[0].frames[0].id
        XCTAssertTrue(store.snapshots(project: project.id, frame: frame).isEmpty)
        for number in 0..<5 {
            try store.addSnapshot(project: project.id, frame: frame, drawing: Data([UInt8(number)]), date: Date(timeIntervalSince1970: 1_000 + Double(number)), keep: 3)
        }
        let kept = store.snapshots(project: project.id, frame: frame)
        XCTAssertEqual(kept.count, 3)
        XCTAssertEqual(try kept.map { try Data(contentsOf: $0.url) }, [Data([4]), Data([3]), Data([2])], "newest first, oldest dropped")
        XCTAssertEqual(kept[0].date.timeIntervalSince1970, 1_004, accuracy: 0.01)

        try store.addSnapshot(project: project.id, frame: frame, drawing: Data([4]), date: Date(timeIntervalSince1970: 2_000), keep: 3)
        XCTAssertEqual(store.snapshots(project: project.id, frame: frame).count, 3, "the same drawing is not stored twice in a row")

        store.deleteFrameFiles(project: project.id, frame: frame)
        XCTAssertTrue(store.snapshots(project: project.id, frame: frame).isEmpty, "a deleted frame takes its history with it")
    }

    func testLibraryKeepsStampsAndSounds() throws {
        let library = LibraryStore(root: root.appendingPathComponent("Library"))
        XCTAssertEqual(library.load(), LibraryIndex())
        let stamp = try library.addStamp(name: "  Keeper ", drawing: Data([1, 2]), image: Data([3]), width: 320, height: 480)
        let unnamed = try library.addStamp(name: "", drawing: Data([9]), image: Data([9]), width: 10, height: 10)
        XCTAssertEqual(stamp.name, "Keeper")
        XCTAssertEqual(unnamed.name, "Stamp 2")
        XCTAssertEqual(try Data(contentsOf: library.stampDrawingURL(stamp.id)), Data([1, 2]))

        let source = root.appendingPathComponent("door.m4a")
        try Data([7, 7]).write(to: source)
        let sound = try library.addSound(name: "Door creak", copying: source, duration: 1.5)
        XCTAssertEqual(library.load().sounds, [sound])
        XCTAssertTrue(FileManager.default.fileExists(atPath: library.soundURL(sound.id).path))

        try library.removeStamp(stamp.id)
        try library.removeSound(sound.id)
        let after = library.load()
        XCTAssertEqual(after.stamps.map(\.id), [unnamed.id])
        XCTAssertTrue(after.sounds.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: library.stampImageURL(stamp.id).path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: library.soundURL(sound.id).path))
    }

    // MARK: Video

    func testVideoZoomsAndMovesCutouts() async throws {
        var zoomed = Panel(stillDuration: 2)
        zoomed.motion = .zoomIn
        var sliding = Panel(stillDuration: 2)
        let boat = Cutout(name: "Boat", x: 0.25, y: 0.5, endX: 0.75, endY: 0.5, width: 200, height: 200)
        sliding.cutouts = [boat]
        var turned = Panel(stillDuration: 1)
        let sign = Cutout(name: "Sign", x: 0.5, y: 0.5, width: 400, height: 200, flipped: true)
        turned.cutouts = [sign]
        var project = StoryProject(title: "Moves", panels: [zoomed, sliding, turned])
        project = try store.save(project)

        // A dark block on the far left: in view at the start of the zoom, out of view at its end.
        try writeBlock(to: store.imageURL(project: project.id, panel: zoomed.id), x: 0.0...0.08)
        try writeColors(to: store.cutoutURL(project: project.id, cutout: boat.id), left: (0.9, 0.1, 0.1), right: (0.9, 0.1, 0.1))
        try writeColors(to: store.cutoutURL(project: project.id, cutout: sign.id), left: (0.9, 0.1, 0.1), right: (0.1, 0.1, 0.9))

        let output = store.exportURL(title: project.title)
        try await VideoExporter().export(project: project, store: store, to: output)
        let asset = AVURLAsset(url: output)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        func picture(at seconds: Double) async throws -> CGImage {
            try await generator.image(at: CMTime(seconds: seconds, preferredTimescale: 600)).image
        }

        let start = try await picture(at: 0.05)
        XCTAssertTrue(isDark(start, x: 0.03, y: 0.5), "the whole picture shows when the zoom starts")
        let end = try await picture(at: 1.9)
        XCTAssertTrue(isWhite(end, x: 0.03, y: 0.5), "zoomed in, the block on the edge is out of view")

        let early = try await picture(at: 2.05)
        XCTAssertTrue(isRed(early, x: 0.26, y: 0.5), "the cut-out starts on the left")
        XCTAssertTrue(isWhite(early, x: 0.75, y: 0.5))
        let late = try await picture(at: 3.9)
        XCTAssertTrue(isRed(late, x: 0.74, y: 0.5), "and has slid to the right by the end")
        XCTAssertTrue(isWhite(late, x: 0.25, y: 0.5))

        let mirrored = try await picture(at: 4.5)
        let leftOfCenter = color(mirrored, x: 0.45, y: 0.5)
        XCTAssertTrue(leftOfCenter.b > 150 && leftOfCenter.r < 110, "flipped, the cut-out's right half is on the left: \(leftOfCenter)")
        XCTAssertTrue(isRed(mirrored, x: 0.55, y: 0.5))
    }

    func testVideoMixesEffectsAndDipsMusicUnderVoices() async throws {
        var first = Panel(stillDuration: 2)
        let bang = SoundClip(name: "Bang", duration: 0.5, volume: 1, offset: 0.5)
        first.sounds = [bang]
        let second = Panel(voiceDuration: 2)
        var project = StoryProject(title: "Sound", panels: [first, second])
        let music = SoundClip(name: "Hum", duration: 1.5, volume: 0.5)
        project.music = music
        project = try store.save(project)

        try writeTone(to: store.soundURL(project: project.id, sound: music.id), seconds: 1.5, amplitude: 0.4, frequency: 220)
        try writeTone(to: store.soundURL(project: project.id, sound: bang.id), seconds: 0.5, amplitude: 0.4, frequency: 1_000)
        // A voice too quiet to measure: what is left in its stretch is the music alone.
        try writeTone(to: store.voiceURL(project: project.id, panel: second.id), seconds: 2, amplitude: 0.001, frequency: 500)

        let output = store.exportURL(title: project.title)
        try await VideoExporter().export(project: project, store: store, to: output)
        let asset = AVURLAsset(url: output)
        let duration = try await asset.load(.duration).seconds
        XCTAssertEqual(duration, 4.0, accuracy: 0.15)
        let audioTracks = try await asset.loadTracks(withMediaType: .audio)
        XCTAssertEqual(audioTracks.count, 1, "everything is mixed into one track")

        let sound = try await samples(of: asset)
        let musicOnly = level(sound, from: 0.1, to: 0.4)
        let withEffect = level(sound, from: 0.6, to: 0.9)
        let secondLoop = level(sound, from: 1.6, to: 1.9)
        let underVoice = level(sound, from: 2.6, to: 3.6)
        XCTAssertEqual(musicOnly, 0.4 * 0.5 / 2.0.squareRoot(), accuracy: 0.05, "music plays at its own volume")
        XCTAssertGreaterThan(withEffect, musicOnly * 1.6, "the effect is added half a second into its panel")
        XCTAssertEqual(secondLoop, musicOnly, accuracy: musicOnly * 0.4, "music shorter than the video repeats")
        XCTAssertLessThan(underVoice, musicOnly * 0.5, "music steps down while a voice plays")
        XCTAssertGreaterThan(underVoice, musicOnly * 0.15, "but does not stop")
    }

    // MARK: Helpers

    private func samples(of asset: AVURLAsset) async throws -> [Float] {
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

    private func color(_ image: CGImage, x: Double, y: Double) -> (r: Int, g: Int, b: Int) {
        var pixel = [UInt8](repeating: 0, count: 4)
        let context = CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let px = CGFloat(x) * CGFloat(image.width)
        let py = CGFloat(1 - y) * CGFloat(image.height)
        context.draw(image, in: CGRect(x: -px, y: -py, width: CGFloat(image.width), height: CGFloat(image.height)))
        return (Int(pixel[0]), Int(pixel[1]), Int(pixel[2]))
    }

    private func isWhite(_ image: CGImage, x: Double, y: Double) -> Bool {
        let c = color(image, x: x, y: y)
        return c.r > 215 && c.g > 215 && c.b > 215
    }

    private func isDark(_ image: CGImage, x: Double, y: Double) -> Bool {
        let c = color(image, x: x, y: y)
        return c.r < 90 && c.g < 90 && c.b < 90
    }

    private func isRed(_ image: CGImage, x: Double, y: Double) -> Bool {
        let c = color(image, x: x, y: y)
        return c.r > 150 && c.g < 110 && c.b < 110
    }

    private func writeBlock(to url: URL, x: ClosedRange<Double>) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let context = CGContext(data: nil, width: 480, height: 270, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(red: 0.1, green: 0.1, blue: 0.1, alpha: 1))
        context.fill(CGRect(x: x.lowerBound * 480, y: 0, width: (x.upperBound - x.lowerBound) * 480, height: 270))
        try write(context.makeImage()!, to: url)
    }

    /// A picture whose left half is one color and whose right half is another.
    private func writeColors(to url: URL, left: (Double, Double, Double), right: (Double, Double, Double)) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let context = CGContext(data: nil, width: 200, height: 100, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(red: left.0, green: left.1, blue: left.2, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 100, height: 100))
        context.setFillColor(CGColor(red: right.0, green: right.1, blue: right.2, alpha: 1))
        context.fill(CGRect(x: 100, y: 0, width: 100, height: 100))
        try write(context.makeImage()!, to: url)
    }

    private func write(_ image: CGImage, to url: URL) throws {
        let destination = try XCTUnwrap(CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
    }

    private func writeTone(to url: URL, seconds: Double, amplitude: Double, frequency: Double) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let sampleRate = 44_100.0
        let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1)!
        let frames = AVAudioFrameCount(seconds * sampleRate)
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames)!
        buffer.frameLength = frames
        let samples = buffer.floatChannelData![0]
        for index in 0..<Int(frames) {
            samples[index] = Float(sin(2 * Double.pi * frequency * Double(index) / sampleRate) * amplitude)
        }
        let settings: [String: Any] = [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: sampleRate, AVNumberOfChannelsKey: 1]
        let file = try AVAudioFile(forWriting: url, settings: settings, commonFormat: .pcmFormatFloat32, interleaved: false)
        try file.write(from: buffer)
    }
}
