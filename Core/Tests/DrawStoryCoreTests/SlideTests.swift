import AVFoundation
import CoreGraphics
import ImageIO
import XCTest
@testable import DrawStoryCore

final class SlideTests: XCTestCase {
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

    func testTheChoiceIsSavedAndAnOlderPanelHasNoSlide() throws {
        var panel = Panel()
        XCTAssertEqual(panel.slideIn, .none)
        XCTAssertFalse(panel.isAnimatedStill)
        panel.slideIn = .fromBelow
        XCTAssertTrue(panel.isAnimatedStill, "a panel that slides in is painted anew for each video frame")
        let read = try JSONDecoder().decode(Panel.self, from: JSONEncoder().encode(panel))
        XCTAssertEqual(read.slideIn, .fromBelow)
        let id = UUID().uuidString
        let old = try JSONDecoder().decode(Panel.self, from: Data("{\"id\":\"\(id)\"}".utf8))
        XCTAssertEqual(old.slideIn, .none)
        let later = try JSONDecoder().decode(Panel.self, from: Data("{\"id\":\"\(id)\",\"slideIn\":\"fromACorner\"}".utf8))
        XCTAssertEqual(later.slideIn, .none, "a side a later version adds reads as no slide, and the project still opens")
        XCTAssertGreaterThanOrEqual(StoryProject.currentFormat, 12, "an older version would drop the slide when it saves")
    }

    func testASlideTakesSixTenthsOfASecondAndStartsAndStopsGently() {
        var panel = Panel()
        XCTAssertEqual(panel.slideShare(at: 0, duration: 2), 0, "no slide unless it is chosen")
        panel.slideIn = .fromRight
        XCTAssertEqual(panel.slideShare(at: 0, duration: 2), 1)
        XCTAssertEqual(panel.slideShare(at: -0.01, duration: 2), 1, "a first video frame a hair before the panel still shows the panel before")
        XCTAssertEqual(panel.slideShare(at: 0.3, duration: 2), 0.5, accuracy: 0.0001)
        XCTAssertEqual(panel.slideShare(at: 0.6, duration: 2), 0, accuracy: 0.0001)
        XCTAssertEqual(panel.slideShare(at: 1.5, duration: 2), 0)
        XCTAssertGreaterThan(panel.slideShare(at: 0.06, duration: 2), 0.95, "a tenth of the time moves it less than a twentieth of the way")
        XCTAssertLessThan(panel.slideShare(at: 0.54, duration: 2), 0.05, "and it comes to rest as gently")
        XCTAssertEqual(panel.slideShare(at: 0.125, duration: 0.5), 0.5, accuracy: 0.0001, "on a short panel the slide takes half of it")
        XCTAssertEqual(panel.slideShare(at: 0.1, duration: 0), 0)
        panel.dissolveIn = true
        XCTAssertEqual(panel.slideShare(at: 0, duration: 2), 0, "a panel that dissolves does that and does not slide")
        panel.dissolveIn = false
        panel.fadeIn = true
        XCTAssertEqual(panel.slideShare(at: 0, duration: 2), 0, "and so does one that fades in from black")
    }

    func testFourPanelsSlideFromOneToTheNext() {
        let panels = ProjectTemplate.fourPanels.panels()
        XCTAssertEqual(panels.map(\.slideIn), [.none, .fromRight, .fromRight, .fromRight], "the first panel has nothing to slide in after")
        for layout in ProjectTemplate.allCases where layout != .fourPanels {
            XCTAssertTrue(layout.panels().allSatisfy { $0.slideIn == .none }, "\(layout) cuts from panel to panel")
        }
        XCTAssertEqual(PanelSlide.allCases.filter { $0 != .none }.map(\.label), ["The right", "Below", "The left", "Above"])
    }

    func testThePanMovesKeepTheirNamesInAProjectFileAndReadPanOnScreen() throws {
        var panel = Panel()
        panel.motion = .slideLeft
        let written = String(decoding: try JSONEncoder().encode(panel), as: UTF8.self)
        XCTAssertTrue(written.contains("\"slideLeft\""), "the file names the move as every version has, so an older one still reads it")
        XCTAssertEqual(try JSONDecoder().decode(Panel.self, from: Data(written.utf8)).motion, .slideLeft)
        XCTAssertEqual(PanelMotion.slideLeft.label, "Pan left")
        XCTAssertEqual(PanelMotion.slideRight.label, "Pan right")
    }

    // MARK: In the video

    func testAPanelSlidesInWhileThePanelBeforeSlidesOutInTheVideo() async throws {
        var project = try redThenBlue()
        project.panels[1].slideIn = .fromRight
        project = try store.save(project)
        let output = root.appendingPathComponent("slide.mp4")
        _ = try await VideoExporter().export(project: project, store: store, to: output)
        let asset = AVURLAsset(url: output)
        let duration = try await asset.load(.duration).seconds
        XCTAssertEqual(duration, 3, accuracy: 0.1, "a slide does not change the video's length")

        let before = try await picture(of: asset, at: 0.5)
        XCTAssertTrue(isRed(before.at(x: 0.1, y: 0.3)) && isRed(before.at(x: 0.9, y: 0.3)), "the first panel is untouched")
        let first = try await picture(of: asset, at: 1 + 0.5 / 30.0)
        XCTAssertTrue(isRed(first.at(x: 0.1, y: 0.3)) && isRed(first.at(x: 0.9, y: 0.3)), "the second panel's first video frame is still the first panel's picture: \(first.at(x: 0.9, y: 0.3))")
        let half = try await picture(of: asset, at: 1.3)
        XCTAssertTrue(isRed(half.at(x: 0.1, y: 0.3)), "half way the first panel is on the left: \(half.at(x: 0.1, y: 0.3))")
        XCTAssertTrue(isBlue(half.at(x: 0.9, y: 0.3)), "and the second on the right: \(half.at(x: 0.9, y: 0.3))")
        let after = try await picture(of: asset, at: 1.7)
        XCTAssertTrue(isBlue(after.at(x: 0.1, y: 0.3)) && isBlue(after.at(x: 0.9, y: 0.3)), "and then the second panel shows alone")
    }

    func testEachSideMovesTheTwoPicturesItsOwnWay() throws {
        var project = try redThenBlue()
        // 1.31 s is video frame 39, three tenths of a second into the second panel: half way.
        for (side, red, blue) in [(PanelSlide.fromRight, (0.25, 0.5), (0.75, 0.5)), (.fromLeft, (0.75, 0.5), (0.25, 0.5)),
                                  (.fromBelow, (0.5, 0.25), (0.5, 0.75)), (.fromAbove, (0.5, 0.75), (0.5, 0.25))] {
            project.panels[1].slideIn = side
            project = try store.save(project)
            let half = Pixels(try XCTUnwrap(StoryMoments(project: project, store: store).image(at: 1.31)))
            XCTAssertTrue(isRed(half.at(x: red.0, y: red.1)), "\(side): the panel before at \(red) is \(half.at(x: red.0, y: red.1))")
            XCTAssertTrue(isBlue(half.at(x: blue.0, y: blue.1)), "\(side): this panel at \(blue) is \(half.at(x: blue.0, y: blue.1))")
            XCTAssertTrue(isWhite(half.at(x: 0.5, y: 0.5)), "\(side): the strip of page between them is \(half.at(x: 0.5, y: 0.5))")
        }
    }

    func testTheStripHasALineAlongEachPanelsEdge() throws {
        var project = try redThenBlue()
        project.panels[1].slideIn = .fromRight
        project = try store.save(project)
        let half = Pixels(try XCTUnwrap(StoryMoments(project: project, store: store).image(at: 1.31)))
        XCTAssertTrue(half.has(isInk, x: 0.476...0.49, y: 0.4...0.6), "a dark line where the first panel ends")
        XCTAssertTrue(half.has(isInk, x: 0.51...0.524, y: 0.4...0.6), "and one where the second begins")
        XCTAssertFalse(half.has(isInk, x: 0.492...0.508, y: 0.4...0.6), "with white page between the two")
    }

    func testBetweenTwoBlackPagesTheStripIsBlack() throws {
        var first = Panel(stillDuration: 1)
        first.blackPage = true
        var second = Panel(stillDuration: 2)
        second.blackPage = true
        second.slideIn = .fromRight
        let project = try store.save(StoryProject(title: "Dark", panels: [first, second]))
        let half = Pixels(try XCTUnwrap(StoryMoments(project: project, store: store).image(at: 1.31)))
        XCTAssertFalse(half.has({ $0.r > 60 || $0.g > 60 || $0.b > 60 }, x: 0...1, y: 0.4...0.6), "no white strip crosses a screen of white words on black")
    }

    func testWithBandsOnlyThePictureMoves() throws {
        var project = try redThenBlue()
        // The picture's place is the middle 56 percent of a square frame's height: from 0.22 to 0.78.
        for (side, red, blue) in [(PanelSlide.fromBelow, (0.5, 0.36), (0.5, 0.64)), (.fromRight, (0.25, 0.5), (0.75, 0.5))] {
            project.panels[1].slideIn = side
            project = try store.save(project)
            let half = Pixels(try XCTUnwrap(StoryMoments(project: project, store: store, shape: .squareBands).image(at: 1.31)))
            XCTAssertEqual(half.width, half.height)
            XCTAssertTrue(isRed(half.at(x: red.0, y: red.1)), "\(side): the panel before at \(red) is \(half.at(x: red.0, y: red.1))")
            XCTAssertTrue(isBlue(half.at(x: blue.0, y: blue.1)), "\(side): this panel at \(blue) is \(half.at(x: blue.0, y: blue.1))")
            for y in [0.05, 0.2, 0.8, 0.95] {
                for x in [0.1, 0.5, 0.9] {
                    let band = half.at(x: x, y: y)
                    XCTAssertTrue(band.r < 40 && band.g < 40 && band.b < 40, "\(side): the band at \(x), \(y) stays black: \(band)")
                }
            }
        }
    }

    func testAFadeInOrADissolveWinsAndTheFirstPanelHasNothingToSlideInAfter() throws {
        var project = try redThenBlue()
        project.panels[1].slideIn = .fromRight
        project.panels[1].dissolveIn = true
        project = try store.save(project)
        let mixed = Pixels(try XCTUnwrap(StoryMoments(project: project, store: store).image(at: 1.31))).at(x: 0.9, y: 0.3)
        XCTAssertTrue(mixed.r > 70 && mixed.r < 190 && mixed.b > 70 && mixed.b < 190, "a panel set to both dissolves: \(mixed)")

        project.panels[1].dissolveIn = false
        project.panels[1].fadeIn = true
        project = try store.save(project)
        let dark = Pixels(try XCTUnwrap(StoryMoments(project: project, store: store).image(at: 1.31))).at(x: 0.1, y: 0.3)
        XCTAssertTrue(dark.r < 70 && dark.b > 40, "a panel that fades in comes up out of black with no red beside it: \(dark)")

        project.panels[1].fadeIn = false
        project.panels[0].slideIn = .fromRight
        project = try store.save(project)
        let start = Pixels(try XCTUnwrap(StoryMoments(project: project, store: store).image(at: 0.02)))
        XCTAssertTrue(isRed(start.at(x: 0.1, y: 0.3)) && isRed(start.at(x: 0.9, y: 0.3)), "the first panel is there at once")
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

    private func isWhite(_ c: Color) -> Bool {
        c.r > 215 && c.g > 215 && c.b > 215
    }

    private func isInk(_ c: Color) -> Bool {
        c.r < 90 && c.g < 90 && c.b < 90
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

    // The photos are 4:3 and fill a 16:9 picture, so each is painted past the page's upper and lower edge. A slide
    // from below or above only comes out right when that part is cut off.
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
}
