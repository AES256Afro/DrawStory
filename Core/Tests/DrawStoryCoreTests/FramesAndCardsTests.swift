import AVFoundation
import CoreGraphics
import ImageIO
import XCTest
@testable import DrawStoryCore

final class FramesAndCardsTests: XCTestCase {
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

    func testPanelFromBeforeFramesKeepsItsDrawingFile() throws {
        let id = UUID()
        let scene = UUID()
        let old = """
        {"id":"\(id.uuidString)","sceneID":"\(scene.uuidString)","text":"A hill","stillDuration":2,"voiceEffect":"normal"}
        """
        let panel = try JSONDecoder().decode(Panel.self, from: Data(old.utf8))
        XCTAssertEqual(panel.frames, [PanelFrame(id: id, hold: 2)], "the single frame has the panel's id, so <panel id>.drawing is still its file")
        XCTAssertEqual(Panel().frames.count, 1)
        let fresh = Panel()
        XCTAssertEqual(fresh.frames[0].id, fresh.id)
    }

    func testFrameTimingAndRepeat() {
        let frames = [PanelFrame(hold: 2), PanelFrame(hold: 4), PanelFrame(hold: 1)]
        var panel = Panel(frames: frames)
        XCTAssertEqual(panel.passLength(fps: 12), 7.0 / 12.0, accuracy: 0.0001)
        XCTAssertEqual(panel.duration(fps: 12), 7.0 / 12.0, accuracy: 0.0001, "an animation without a voice plays through once")
        XCTAssertEqual(panel.frameIndex(at: 0, fps: 12), 0)
        XCTAssertEqual(panel.frameIndex(at: 1.0 / 12.0, fps: 12), 0)
        XCTAssertEqual(panel.frameIndex(at: 2.0 / 12.0, fps: 12), 1)
        XCTAssertEqual(panel.frameIndex(at: 5.9 / 12.0, fps: 12), 1)
        XCTAssertEqual(panel.frameIndex(at: 6.0 / 12.0, fps: 12), 2)
        XCTAssertEqual(panel.frameIndex(at: 7.0 / 12.0, fps: 12), 0, "after the last frame the first one shows again")
        XCTAssertEqual(panel.frameIndex(at: 9.5 / 12.0, fps: 12), 1)

        panel.voiceDuration = 2.0
        XCTAssertEqual(panel.duration(fps: 12), 2.0, "with a voice the frames repeat for as long as the take")
        XCTAssertEqual(Panel(frames: [PanelFrame(hold: 1), PanelFrame(hold: 1)]).duration(fps: 12), 0.5, "never shorter than the minimum")
        XCTAssertEqual(Panel().frameIndex(at: 3, fps: 12), 0)
    }

    func testCardsAddToTheTimeline() {
        var project = StoryProject(title: "Cards", panels: [Panel(), Panel(voiceDuration: 1.5)])
        XCTAssertEqual(project.totalDuration, 3.5, accuracy: 0.0001)
        project.titleCard = TextCard(enabled: true, text: "Cards", seconds: 3)
        project.endCard = TextCard(enabled: true, text: "The end", seconds: 2)
        XCTAssertEqual(project.timeline.map(\.start), [3, 5])
        XCTAssertEqual(project.totalDuration, 8.5, accuracy: 0.0001)
        let scene = project.scenes[0].id
        XCTAssertEqual(project.onlyScene(scene).totalDuration, 3.5, accuracy: 0.0001, "playing one scene leaves the cards out")
        XCTAssertEqual(project.onlyPanel(project.panels[1].id).totalDuration, 1.5, accuracy: 0.0001)
        XCTAssertEqual(StoryProject(title: "None", panels: []).totalDuration, 0)
    }

    func testProjectFileFromVersion2LoadsWithDefaults() throws {
        let id = UUID()
        let scene = UUID()
        let panel = UUID()
        let old = """
        {"createdAt":"2026-12-22T21:01:32.414Z","formatVersion":2,"height":1080,"id":"\(id.uuidString)",
         "scenes":[{"id":"\(scene.uuidString)","title":"Scene 1"}],
         "panels":[{"id":"\(panel.uuidString)","sceneID":"\(scene.uuidString)","text":"A hill","stillDuration":2,"voiceEffect":"normal"}],
         "title":"Hill","updatedAt":"2026-12-22T21:01:46.814Z","width":1920}
        """
        try FileManager.default.createDirectory(at: store.directory(for: id), withIntermediateDirectories: true)
        try Data(old.utf8).write(to: store.projectFile(id))
        let project = try store.load(id)
        XCTAssertEqual(project.formatVersion, StoryProject.currentFormat)
        XCTAssertEqual(project.framesPerSecond, 12)
        XCTAssertFalse(project.titleCard.enabled)
        XCTAssertEqual(project.endCard.text, "The end")
        XCTAssertFalse(project.showCaptions)
        XCTAssertEqual(project.panels[0].frames.map(\.id), [panel])
    }

    func testScriptBecomesOnePanelPerParagraph() {
        XCTAssertEqual(ScriptText.blocks(from: "The lamp sweeps the sea.\r\n\r\nKEEPER\nShe came back.\n\n\n  The boat turns.  \n"), ["The lamp sweeps the sea.", "KEEPER She came back.", "The boat turns."])
        XCTAssertEqual(ScriptText.blocks(from: "One\nTwo\n\nThree"), ["One Two", "Three"])
        XCTAssertEqual(ScriptText.blocks(from: "Line one\nLine two\nLine three"), ["Line one", "Line two", "Line three"], "no blank lines: one panel per line")
        XCTAssertTrue(ScriptText.blocks(from: " \n\n ").isEmpty)

        var project = StoryProject(title: "Script")
        let first = project.addScene(title: "Imported", texts: ["a", "b", "c"])
        XCTAssertEqual(first, 1)
        XCTAssertEqual(project.panels.suffix(3).map(\.text), ["a", "b", "c"])
        XCTAssertEqual(Set(project.panels.suffix(3).map(\.sceneID)), [project.scenes[1].id])
        XCTAssertEqual(project.scenes[1].title, "Imported")
    }

    func testDeletingAPanelRemovesEveryFramesFiles() throws {
        var project = StoryProject(title: "Files", panels: [Panel(frames: [PanelFrame(), PanelFrame(photo: .picture)])])
        project = try store.save(project)
        let panel = project.panels[0]
        var files: [URL] = [store.voiceURL(project: project.id, panel: panel.id)]
        for frame in panel.frames {
            files += [store.drawingURL(project: project.id, panel: frame.id), store.imageURL(project: project.id, panel: frame.id), store.photoURL(project: project.id, frame: frame.id)]
        }
        for file in files {
            try Data([1]).write(to: file)
        }
        store.deletePanelFiles(project: project.id, panel: panel)
        for file in files {
            XCTAssertFalse(FileManager.default.fileExists(atPath: file.path), file.lastPathComponent)
        }
    }

    // MARK: Video

    func testVideoShowsCardThenEachFrameWithCaptionAndPhoto() async throws {
        let left = PanelFrame(hold: 6)
        let right = PanelFrame(hold: 6, photo: .picture)
        let hidden = PanelFrame(hold: 12, photo: .guide)
        var project = StoryProject(title: "Pixels", panels: [
            Panel(text: "She came back.", frames: [left, right]),
            Panel(stillDuration: 1.0, frames: [hidden])
        ])
        project.titleCard = TextCard(enabled: true, text: "Hill and kite", secondLine: "by a test", seconds: 1)
        project.endCard = TextCard(enabled: true, text: "The end", seconds: 1)
        project.showCaptions = true
        project = try store.save(project)

        try writeDrawing(to: store.imageURL(project: project.id, panel: left.id), x: 0.1...0.3)
        try writeDrawing(to: store.imageURL(project: project.id, panel: right.id), x: 0.7...0.9)
        try writeColor(to: store.photoURL(project: project.id, frame: right.id), red: 0.9, green: 0.1, blue: 0.1)
        try writeColor(to: store.photoURL(project: project.id, frame: hidden.id), red: 0.1, green: 0.1, blue: 0.9)

        // Title card 1 s, panel one 1 s (two frames of half a second), panel two 1 s, end card 1 s.
        XCTAssertEqual(project.totalDuration, 4.0, accuracy: 0.0001)
        let output = store.exportURL(title: project.title)
        try await VideoExporter().export(project: project, store: store, to: output)

        let asset = AVURLAsset(url: output)
        let duration = try await asset.load(.duration).seconds
        XCTAssertEqual(duration, 4.0, accuracy: 0.1)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        func picture(at seconds: Double) async throws -> CGImage {
            try await generator.image(at: CMTime(seconds: seconds, preferredTimescale: 600)).image
        }

        let title = try await picture(at: 0.5)
        XCTAssertTrue(isWhite(title, x: 0.03, y: 0.05), "the card's page is white")
        XCTAssertTrue(hasDark(title, y: 0.46, from: 0.25, to: 0.75), "the title is drawn across the middle")

        let first = try await picture(at: 1.2)
        XCTAssertTrue(isDark(first, x: 0.2, y: 0.45), "frame one's drawing is on the left")
        XCTAssertTrue(isWhite(first, x: 0.8, y: 0.45))
        XCTAssertTrue(hasDark(first, y: 0.885, from: 0.3, to: 0.7), "the caption bar sits over the bottom")
        XCTAssertTrue(isWhite(first, x: 0.5, y: 0.2))

        let second = try await picture(at: 1.75)
        XCTAssertTrue(isDark(second, x: 0.8, y: 0.45), "frame two's drawing is on the right")
        let photo = color(second, x: 0.03, y: 0.05)
        XCTAssertTrue(photo.r > 150 && photo.g < 110 && photo.b < 110, "frame two's photo fills the picture: \(photo)")

        let guided = try await picture(at: 2.5)
        XCTAssertTrue(isWhite(guided, x: 0.5, y: 0.5), "a photo used as a guide stays out of the video")
        XCTAssertTrue(isWhite(guided, x: 0.5, y: 0.885), "a panel without text has no caption bar")

        let end = try await picture(at: 3.5)
        XCTAssertTrue(hasDark(end, y: 0.5, from: 0.3, to: 0.7))
    }

    // MARK: Helpers

    private func color(_ image: CGImage, x: Double, y: Double) -> (r: Int, g: Int, b: Int) {
        var pixel = [UInt8](repeating: 0, count: 4)
        let context = CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        // x and y count from the top left; Core Graphics counts from the bottom left.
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

    private func hasDark(_ image: CGImage, y: Double, from: Double, to: Double) -> Bool {
        stride(from: from, through: to, by: 0.004).contains { isDark(image, x: $0, y: y) }
    }

    /// A transparent picture with a dark block between the given fractions of its width.
    private func writeDrawing(to url: URL, x: ClosedRange<Double>) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let width = 480.0
        let height = 270.0
        let context = CGContext(data: nil, width: Int(width), height: Int(height), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(red: 0.1, green: 0.1, blue: 0.1, alpha: 1))
        context.fill(CGRect(x: x.lowerBound * width, y: height * 0.4, width: (x.upperBound - x.lowerBound) * width, height: height * 0.3))
        try write(context.makeImage()!, to: url)
    }

    private func writeColor(to url: URL, red: Double, green: Double, blue: Double) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let context = CGContext(data: nil, width: 400, height: 300, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(red: red, green: green, blue: blue, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 400, height: 300))
        try write(context.makeImage()!, to: url)
    }

    private func write(_ image: CGImage, to url: URL) throws {
        let type = url.pathExtension == "jpg" ? "public.jpeg" : "public.png"
        let destination = try XCTUnwrap(CGImageDestinationCreateWithURL(url as CFURL, type as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
    }
}
