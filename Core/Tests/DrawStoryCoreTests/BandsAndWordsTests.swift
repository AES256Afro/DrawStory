import AVFoundation
import CoreGraphics
import ImageIO
import XCTest
@testable import DrawStoryCore

final class BandsAndWordsTests: XCTestCase {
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

    // MARK: Shapes with bands

    func testBandShapesHaveSizesLabelsAndFlags() {
        XCTAssertTrue(VideoShape.tallBands.size(width: 1920, height: 1080) == (1080, 1920), "as wide as the picture is high, and 16/9 as high")
        XCTAssertTrue(VideoShape.squareBands.size(width: 1920, height: 1080) == (1080, 1080))
        XCTAssertTrue(VideoShape.tallBands.size(width: 1920, height: 1081) == (1080, 1920), "the width is even")
        XCTAssertTrue(VideoShape.squareBands.size(width: 1920, height: 1081) == (1080, 1080))
        XCTAssertTrue(VideoShape.tallBands.size(width: 640, height: 360) == (360, 640))
        XCTAssertTrue(VideoShape.tallBands.size(width: 1080, height: 1920) == (1080, 1920), "a tall project is exported as drawn")
        XCTAssertTrue(VideoShape.squareBands.size(width: 1080, height: 1920) == (1080, 1920))
        XCTAssertTrue(VideoShape.tallBands.size(width: 1080, height: 1080) == (1080, 1080), "and so is a square one")
        XCTAssertTrue(VideoShape.squareBands.size(width: 1080, height: 1080) == (1080, 1080))

        XCTAssertEqual(VideoShape.allCases, [.asDrawn, .tall, .square, .tallBands, .squareBands])
        XCTAssertEqual(VideoShape.allCases.map(\.label), ["As drawn", "Tall 9:16", "Square 1:1", "Tall 9:16 with bands", "Square with bands"])
        XCTAssertEqual(VideoShape.allCases.map(\.hasBands), [false, false, false, true, true])
        XCTAssertEqual(VideoShape.allCases.map(\.cutsPicture), [false, true, true, false, false])

        let wide = StoryProject(title: "Wide")
        let banded = VideoExporter(shape: .tallBands).layout(for: wide, pixels: (1080, 1920))
        XCTAssertEqual(banded.canvas, CGSize(width: 1920, height: 1080), "the picture is laid out at the project's size")
        XCTAssertEqual(banded.stage, CGRect(x: 0, y: 656, width: 1080, height: 608), "and scaled to the video's width in the middle of its height")
        XCTAssertEqual(VideoExporter(shape: .squareBands).layout(for: wide, pixels: (1080, 1080)).stage, CGRect(x: 0, y: 236, width: 1080, height: 608))
        // The three shapes without bands are painted for the sizes they were painted for before there were bands.
        for shape in [VideoShape.asDrawn, .tall, .square] {
            let size = shape.size(width: 1920, height: 1080)
            let layout = VideoExporter(shape: shape).layout(for: wide, pixels: size)
            XCTAssertEqual(layout, FramePainter.Layout(width: size.width, height: size.height, pictureWidth: 1920, pixelWidth: size.width, pixelHeight: size.height), shape.rawValue)
            XCTAssertNil(layout.canvas, shape.rawValue)
            XCTAssertNil(layout.stage, shape.rawValue)
        }
        let tall = StoryProject(title: "Tall", width: 1080, height: 1920)
        XCTAssertNil(VideoExporter(shape: .tallBands).layout(for: tall, pixels: (1080, 1920)).stage, "a project that is exported as drawn gets no bands")
        XCTAssertNil(VideoExporter(shape: .squareBands).layout(for: tall, pixels: (1080, 1920)).stage)
    }

    func testBandsFitTheWholePictureBetweenBlackBands() async throws {
        var project = StoryProject(title: "Wide", panels: [Panel(stillDuration: 1)])
        project = try store.save(project)
        // A red block across the middle tenth of the picture and a blue one on its far left edge, both across the
        // middle fifth of its height.
        try writeBlocks(to: store.imageURL(project: project.id, panel: project.panels[0].id), [(0.45...0.55, red), (0.0...0.1, blue)])

        for (shape, height) in [(VideoShape.tallBands, 1920), (.squareBands, 1080)] {
            let output = root.appendingPathComponent("\(shape.rawValue).mp4")
            let made = try await VideoExporter(shape: shape).export(project: project, store: store, to: output)
            XCTAssertEqual([made.width, made.height], [1080, height], shape.rawValue)
            let asset = AVURLAsset(url: output)
            let size = try await asset.loadTracks(withMediaType: .video)[0].load(.naturalSize)
            XCTAssertEqual(size, CGSize(width: 1080, height: height), shape.rawValue)
            let frame = try await picture(of: asset, at: 0.5)
            XCTAssertEqual([frame.width, frame.height], [1080, height], shape.rawValue)

            // The picture is 1080 x 608 in the middle: these are its first and last row as fractions of the height.
            let top = Double(height - 608) / 2 / Double(height)
            let bottom = 1 - top
            func row(_ part: Double) -> Double { top + (bottom - top) * part }

            XCTAssertTrue(isRed(frame.at(x: 0.5, y: 0.5)), "\(shape.rawValue): the block at the picture's center is at the video's center")
            XCTAssertTrue(isRed(frame.at(x: 0.46, y: 0.5)), "\(shape.rawValue): the picture is scaled to the video's width, so the block is a tenth of it")
            XCTAssertTrue(isRed(frame.at(x: 0.54, y: 0.5)), shape.rawValue)
            XCTAssertTrue(isWhite(frame.at(x: 0.43, y: 0.5)), shape.rawValue)
            XCTAssertTrue(isWhite(frame.at(x: 0.57, y: 0.5)), shape.rawValue)
            XCTAssertTrue(isRed(frame.at(x: 0.5, y: row(0.43))), "\(shape.rawValue): and a fifth of the picture's height")
            XCTAssertTrue(isRed(frame.at(x: 0.5, y: row(0.57))), shape.rawValue)
            XCTAssertTrue(isWhite(frame.at(x: 0.5, y: row(0.36))), shape.rawValue)
            XCTAssertTrue(isWhite(frame.at(x: 0.5, y: row(0.64))), shape.rawValue)
            XCTAssertTrue(isBlue(frame.at(x: 0.01, y: 0.5)), "\(shape.rawValue): the block on the picture's far left edge is in the video, so nothing is cut")
            XCTAssertTrue(isBlue(frame.at(x: 0.09, y: 0.5)), shape.rawValue)
            XCTAssertTrue(isWhite(frame.at(x: 0.99, y: 0.5)), "\(shape.rawValue): and the picture reaches the right edge")
            XCTAssertTrue(isWhite(frame.at(x: 0.5, y: row(0.03))), "\(shape.rawValue): the picture's rows are in the middle")
            XCTAssertTrue(isWhite(frame.at(x: 0.5, y: row(0.97))), shape.rawValue)
            XCTAssertTrue(isBlack(frame.at(x: 0.5, y: top - 0.01)), "\(shape.rawValue): and the band starts where the picture ends")
            XCTAssertTrue(isBlack(frame.at(x: 0.5, y: bottom + 0.01)), shape.rawValue)
            XCTAssertFalse(frame.has(notBlack, x: 0...1, y: 0.01...(top - 0.01)), "\(shape.rawValue): the band above is black from edge to edge")
            XCTAssertFalse(frame.has(notBlack, x: 0...1, y: (bottom + 0.01)...0.99), "\(shape.rawValue): and so is the band below")
        }

        var tall = StoryProject(title: "Tall", width: 360, height: 640, panels: [Panel(stillDuration: 0.5)])
        tall.headline = "Not drawn"
        tall = try store.save(tall)
        let asDrawn = try await VideoExporter(shape: .tallBands).export(project: tall, store: store, to: root.appendingPathComponent("tall-project.mp4"))
        XCTAssertEqual([asDrawn.width, asDrawn.height], [360, 640], "a project that is not wider than it is high is exported as drawn")
        let frame = try await picture(of: AVURLAsset(url: root.appendingPathComponent("tall-project.mp4")), at: 0.25)
        XCTAssertFalse(frame.has(notWhite, x: 0...1, y: 0...1), "without bands, and so without a headline")
    }

    func testZoomWithBandsStaysInsideThePicture() async throws {
        var zoomed = Panel(stillDuration: 1)
        zoomed.motion = .zoomIn
        zoomed.frames[0].photo = .picture
        let mark = Cutout(name: "Mark", x: 0.5, y: 0.02, width: 200, height: 200)
        zoomed.cutouts = [mark]
        var project = StoryProject(title: "Zoom", width: 960, height: 540, panels: [zoomed])
        project = try store.save(project)
        try writeColor(to: store.photoURL(project: project.id, frame: zoomed.frames[0].id), yellow)
        // A cut-out on the picture's top edge: half of it lies above the picture.
        try writeColor(to: store.cutoutURL(project: project.id, cutout: mark.id), red)

        let output = root.appendingPathComponent("zoom.mp4")
        let made = try await VideoExporter(shape: .tallBands).export(project: project, store: store, to: output)
        XCTAssertEqual([made.width, made.height], [540, 960])
        // The picture is 540 x 304 in the middle: rows 328 to 632 of 960.
        for time in [0.1, 0.5, 0.93] {
            let frame = try await picture(of: AVURLAsset(url: output), at: time)
            XCTAssertTrue(isYellow(frame.at(x: 0.5, y: 0.5)), "\(time): the photo fills the picture")
            XCTAssertTrue(isYellow(frame.at(x: 0.02, y: 0.36)), "\(time): into its corners")
            XCTAssertTrue(isYellow(frame.at(x: 0.98, y: 0.64)), "\(time)")
            XCTAssertFalse(frame.has(notBlack, x: 0...1, y: 0.01...0.33), "\(time): the zoom and the cut-out are cut at the picture's top edge")
            XCTAssertFalse(frame.has(notBlack, x: 0...1, y: 0.67...0.99), "\(time): and the zoom at its bottom edge")
        }
        let start = try await picture(of: AVURLAsset(url: output), at: 0.1)
        XCTAssertTrue(isRed(start.at(x: 0.5, y: 0.36)), "the part of the cut-out inside the picture is painted")
    }

    // MARK: Headline

    func testHeadlineIsInTheTopBandOnEveryFrame() async throws {
        var project = StoryProject(title: "Kite", panels: [Panel(stillDuration: 1)])
        XCTAssertEqual(project.headline, "", "a new project has no headline")
        project.titleCard = TextCard(enabled: true, text: "Hill and kite", seconds: 1)
        project.endCard = TextCard(enabled: true, text: "The end", seconds: 1)
        project.headline = "  The day the kite flew away \n"
        project = try store.save(project)
        XCTAssertEqual(try store.load(project.id).headline, "  The day the kite flew away \n", "the headline is kept as typed")
        XCTAssertEqual(try savedProject(project.id)["headline"] as? String, "  The day the kite flew away \n", "the key is `headline`")

        let output = root.appendingPathComponent("headline.mp4")
        let made = try await VideoExporter(shape: .tallBands).export(project: project, store: store, to: output)
        XCTAssertEqual([made.width, made.height], [1080, 1920])
        // The picture takes rows 656 to 1264 of 1920, which is 0.342 to 0.658 of the height.
        for (time, what) in [(0.5, "title card"), (1.5, "panel"), (2.5, "end card")] {
            let frame = try await picture(of: AVURLAsset(url: output), at: time)
            XCTAssertTrue(frame.has(isWhite, x: 0.05...0.95, y: 0.03...0.31), "\(what): the headline is white in the top band")
            XCTAssertFalse(frame.has(isLight, x: 0...0.04, y: 0...0.335), "\(what): with a margin on the left")
            XCTAssertFalse(frame.has(isLight, x: 0.96...1, y: 0...0.335), "\(what): on the right")
            XCTAssertFalse(frame.has(isLight, x: 0...1, y: 0...0.02), "\(what): above")
            XCTAssertFalse(frame.has(isLight, x: 0...1, y: 0.32...0.335), "\(what): and below")
            XCTAssertFalse(frame.has(isLight, x: 0...1, y: 0.665...1), "\(what): nothing is in the bottom band")
            XCTAssertTrue(isWhite(frame.at(x: 0.05, y: 0.36)), "\(what): the picture's place is white")
            XCTAssertEqual(frame.has(isDark, x: 0.2...0.8, y: 0.45...0.55), time != 1.5, "\(what): a card's own words are in the picture's place")
        }

        project.headline = " \n "
        project = try store.save(project)
        let bareOutput = root.appendingPathComponent("no-headline.mp4")
        try await VideoExporter(shape: .tallBands).export(project: project, store: store, to: bareOutput)
        for time in [0.5, 1.5, 2.5] {
            let frame = try await picture(of: AVURLAsset(url: bareOutput), at: time)
            XCTAssertFalse(frame.has(notBlack, x: 0...1, y: 0.01...0.33), "\(time): a headline of nothing but spaces leaves the top band black")
        }
    }

    func testHeadlineIsOnlyDrawnInShapesWithBands() async throws {
        var filled = Panel(stillDuration: 0.5)
        filled.frames[0].photo = .picture
        var project = StoryProject(title: "Yellow", width: 640, height: 360, panels: [filled])
        project.headline = "Look at this"
        project = try store.save(project)
        try writeColor(to: store.photoURL(project: project.id, frame: filled.frames[0].id), yellow)

        for shape in [VideoShape.asDrawn, .tall, .square] {
            let output = root.appendingPathComponent("\(shape.rawValue).mp4")
            try await VideoExporter(shape: shape).export(project: project, store: store, to: output)
            let frame = try await picture(of: AVURLAsset(url: output), at: 0.25)
            XCTAssertTrue(isYellow(frame.at(x: 0.5, y: 0.1)), "\(shape.rawValue): the photo fills the frame")
            XCTAssertFalse(frame.has(isWhite, x: 0...1, y: 0...1), "\(shape.rawValue): no white letters anywhere")
        }
        for shape in [VideoShape.tallBands, .squareBands] {
            let output = root.appendingPathComponent("\(shape.rawValue).mp4")
            try await VideoExporter(shape: shape).export(project: project, store: store, to: output)
            let frame = try await picture(of: AVURLAsset(url: output), at: 0.25)
            // The picture is 360 x 202 in the middle of 640 or 360 rows.
            let top = Double(frame.height - 202) / 2 / Double(frame.height)
            XCTAssertTrue(frame.has(isWhite, x: 0.05...0.95, y: 0.02...(top - 0.02)), "\(shape.rawValue): the same project has its headline in the top band")
            XCTAssertFalse(frame.has(isWhite, x: 0...1, y: (top + 0.02)...1), "\(shape.rawValue): and only there")
        }
    }

    func testAPanelFadesInFromBlackAndOutToBlackInTheVideo() async throws {
        var panel = Panel(stillDuration: 2)
        panel.fadeIn = true
        panel.fadeOut = true
        var project = StoryProject(title: "Wide", panels: [panel, Panel(stillDuration: 1)])
        project = try store.save(project)
        try writeBlocks(to: store.imageURL(project: project.id, panel: project.panels[0].id), [(0.45...0.55, red)])
        let output = root.appendingPathComponent("fade.mp4")
        _ = try await VideoExporter().export(project: project, store: store, to: output)
        let asset = AVURLAsset(url: output)

        let first = try await picture(of: asset, at: 0)
        XCTAssertTrue(isBlack(first.at(x: 0.1, y: 0.1)) && isBlack(first.at(x: 0.5, y: 0.5)), "the panel starts black")
        let half = try await picture(of: asset, at: 0.3).at(x: 0.1, y: 0.1)
        XCTAssertTrue(half.0 > 80 && half.0 < 180, "half way through the fade the white page is gray: \(half)")
        let full = try await picture(of: asset, at: 1.0)
        XCTAssertTrue(isWhite(full.at(x: 0.1, y: 0.1)) && isRed(full.at(x: 0.5, y: 0.5)), "then the picture shows as drawn")
        let late = try await picture(of: asset, at: 1.9).at(x: 0.1, y: 0.1)
        XCTAssertTrue(late.0 < 80, "and it is nearly black again at its end: \(late)")
        let step = 1 / Double(VideoExporter().framesPerSecond)
        let last = try await picture(of: asset, at: 2 - step / 2)
        XCTAssertTrue(isBlack(last.at(x: 0.1, y: 0.1)) && isBlack(last.at(x: 0.5, y: 0.5)), "its last video frame is black: \(last.at(x: 0.1, y: 0.1))")
        let next = try await picture(of: asset, at: 2.5)
        XCTAssertTrue(isWhite(next.at(x: 0.1, y: 0.1)), "the panel after it is not faded")
    }

    func testAPlacedCloseUpShowsItsOwnMiddleInAShapeThatCutsThePicture() throws {
        let project = StoryProject(title: "Wide")
        // A red block over 0.05 to 0.15 of the picture's width, across the middle fifth of its height.
        let file = root.appendingPathComponent("left.png")
        try writeBlocks(to: file, [(0.05...0.15, red)])
        let drawing = try XCTUnwrap(FramePainter.image(at: file))
        // The close part is the left fifth of the picture, around the block.
        var panel = Panel()
        panel.motion = .closeUp
        panel.zoomX = 0.1
        panel.zoomY = 0.5
        panel.zoomWidth = 0.2
        func painted(_ shape: VideoShape, _ pixels: (Int, Int), ofPicture: Bool) throws -> Pixels {
            let layout = VideoExporter(shape: shape).layout(for: project, pixels: pixels)
            return Pixels(try XCTUnwrap(FramePainter.picture(from: try FramePainter.frame(drawing: drawing, photo: nil, visible: panel.closeRect, ofPicture: ofPicture, caption: "", layout: layout))))
        }
        for (shape, pixels) in [(VideoShape.tall, (1080, 1920)), (.square, (1080, 1080)), (.asDrawn, (1920, 1080)), (.squareBands, (1080, 1080))] {
            let frame = try painted(shape, pixels, ofPicture: true)
            XCTAssertTrue(isRed(frame.at(x: 0.5, y: 0.5)), "\(shape.rawValue): the middle of the close part is in the middle of the frame, \(frame.at(x: 0.5, y: 0.5))")
        }
        // Taken as a share of the frame, the same numbers point at the frame's left fifth, where the tall cut
        // of a wide picture has only paper.
        XCTAssertTrue(isWhite(try painted(.tall, (1080, 1920), ofPicture: false).at(x: 0.5, y: 0.5)))
    }

    func testAFadeLeavesTheHeadlineAndTheBandsAlone() throws {
        let project = StoryProject(title: "Wide")
        let layout = VideoExporter(shape: .squareBands).layout(for: project, pixels: (1080, 1080))
        let photo = try XCTUnwrap(solid(yellow))
        let dark = Pixels(try XCTUnwrap(FramePainter.picture(from: try FramePainter.frame(drawing: nil, photo: photo, shade: 1, caption: "", headline: "kite", layout: layout))))
        XCTAssertTrue(isBlack(dark.at(x: 0.5, y: 0.5)), "at the black end of a fade the picture is gone")
        XCTAssertTrue(dark.has(isWhite, x: 0.0...1.0, y: 0.0...0.2), "and the headline is still there")
        let half = Pixels(try XCTUnwrap(FramePainter.picture(from: try FramePainter.frame(drawing: nil, photo: photo, shade: 0.5, caption: "", headline: "kite", layout: layout))))
        let middle = half.at(x: 0.5, y: 0.5)
        XCTAssertTrue(middle.0 > 80 && middle.0 < 160 && middle.0 > middle.2, "half way the yellow is half as bright: \(middle)")
    }

    func testABlackPageWithBandsLeavesNoWhiteBoxInTheMiddle() throws {
        let project = StoryProject(title: "Wide")
        let layout = VideoExporter(shape: .squareBands).layout(for: project, pixels: (1080, 1080))
        func painted(blackPage: Bool) throws -> Pixels {
            Pixels(try XCTUnwrap(FramePainter.picture(from: try FramePainter.frame(drawing: nil, photo: nil, blackPage: blackPage, caption: "", headline: "kite", layout: layout))))
        }
        // The picture's place is the middle 608 rows of 1080.
        let middle = 0.25...0.75
        let usual = try painted(blackPage: false)
        XCTAssertTrue(isWhite(usual.at(x: 0.5, y: 0.5)), "an empty panel is a white box between the bands")
        let black = try painted(blackPage: true)
        XCTAssertFalse(black.has(notBlack, x: 0.0...1.0, y: middle), "with a black page the whole frame is black there")
        XCTAssertTrue(black.has(isWhite, x: 0.0...1.0, y: 0.0...0.2), "and the headline is still in the top band")

        // A drawing is painted over the black page.
        let drawing = try XCTUnwrap(solid(yellow))
        let drawn = Pixels(try XCTUnwrap(FramePainter.picture(from: try FramePainter.frame(drawing: drawing, photo: nil, blackPage: true, caption: "", layout: layout))))
        XCTAssertTrue(isYellow(drawn.at(x: 0.5, y: 0.5)))
    }

    func testHeadlineIsDrawnInCapitalsOnAtMostThreeLinesInsideItsBand() throws {
        let project = StoryProject(title: "Wide")
        let layout = VideoExporter(shape: .tallBands).layout(for: project, pixels: (1080, 1920))
        let photo = try XCTUnwrap(solid(yellow))
        func painted(_ headline: String) throws -> Pixels {
            Pixels(try XCTUnwrap(FramePainter.picture(from: try FramePainter.frame(drawing: nil, photo: photo, caption: "", headline: headline, layout: layout))))
        }
        // The top band is rows 0 to 656 of 1920 and the picture rows 656 to 1264.
        let band = 0.0...0.34
        let short = try painted("kite")
        XCTAssertTrue(short.matches(try painted(" KITE \n")), "the headline is drawn in capitals, without the spaces around it")
        XCTAssertFalse(short.matches(try painted("")))
        XCTAssertEqual(short.lines(of: isWhite, y: band), 1)
        // Without the photo the picture's place is white, and the letters could not be told from it.
        XCTAssertFalse(short.has(isWhite, x: 0...1, y: 0.345...1), "nothing white is outside the top band")
        let letters = try XCTUnwrap(short.rows(of: isWhite, y: band))
        XCTAssertEqual((letters.lowerBound + letters.upperBound) / 2, 328.0 / 1920, accuracy: 0.012, "the line is in the middle of the band")
        XCTAssertEqual((letters.upperBound - letters.lowerBound) * 1920, 656.0 / 4 * 0.72, accuracy: 20, "capitals of letters a quarter of the band high")

        let longer = try painted("The day the kite flew away from the hill")
        XCTAssertTrue((2...3).contains(longer.lines(of: isWhite, y: band)), "a headline too long for one line of the largest letters is wrapped")
        XCTAssertFalse(longer.has(isLight, x: 0...0.045, y: band), "inside the margins")
        XCTAssertFalse(longer.has(isLight, x: 0.955...1, y: band))
        XCTAssertFalse(longer.has(isWhite, x: 0...1, y: 0.345...1))

        let longest = try painted(String(repeating: "kites and hills ", count: 12))
        XCTAssertEqual(longest.lines(of: isWhite, y: band), 3, "and a very long one gets smaller letters, not a fourth line")
        XCTAssertFalse(longest.has(isWhite, x: 0...1, y: 0.345...1), "so it never reaches the picture")
    }

    // MARK: Captions one word at a time

    func testTimedWordsShareTheSpeechInProportionToTheirLetters() {
        // "I" and "a" count as 3 letters each: 3 + 3 + 3 + 10 = 19 shares of the 2 seconds from 1 to 3.
        let words = CaptionWords.timed("I saw a lighthouse", duration: 4, speech: 1...3)
        XCTAssertEqual(words.map(\.text), ["I", "saw", "a", "lighthouse"])
        XCTAssertEqual(words.first?.start, 1, "the first word starts with the speech")
        XCTAssertEqual(words.last?.end, 3, "and the last one ends with it")
        for (word, next) in zip(words, words.dropFirst()) {
            XCTAssertEqual(word.end, next.start, "\(word.text): back to back, with no gap")
        }
        let lengths = words.map { $0.end - $0.start }
        XCTAssertEqual(lengths[0], 2.0 * 3 / 19, accuracy: 1e-9, "a word of one letter shows as long as one of three")
        XCTAssertEqual(lengths[1], 2.0 * 3 / 19, accuracy: 1e-9)
        XCTAssertEqual(lengths[2], 2.0 * 3 / 19, accuracy: 1e-9)
        XCTAssertEqual(lengths[3], 2.0 * 10 / 19, accuracy: 1e-9, "and longer words show longer")

        XCTAssertNil(CaptionWords.word(in: words, at: 0), "before the speech no word shows")
        XCTAssertNil(CaptionWords.word(in: words, at: 0.99))
        XCTAssertEqual(CaptionWords.word(in: words, at: 1), "I")
        XCTAssertEqual(CaptionWords.word(in: words, at: 1.4), "saw")
        XCTAssertEqual(CaptionWords.word(in: words, at: 1.8), "a")
        XCTAssertEqual(CaptionWords.word(in: words, at: 2), "lighthouse")
        XCTAssertEqual(CaptionWords.word(in: words, at: 2.999), "lighthouse")
        XCTAssertNil(CaptionWords.word(in: words, at: 3), "a word's end is not part of it")
        XCTAssertNil(CaptionWords.word(in: words, at: 3.5), "after the speech no word shows")
        XCTAssertNil(CaptionWords.word(in: words, at: -1))

        let whole = CaptionWords.timed("abcdef abc", duration: 3, speech: nil)
        XCTAssertEqual(whole, [TimedWord(text: "abcdef", start: 0, end: 2), TimedWord(text: "abc", start: 2, end: 3)], "without a speech the words share the whole panel")
        let marked = CaptionWords.timed("\"Hey!\" you...  \n 42", duration: 3, speech: nil)
        XCTAssertEqual(marked.map(\.text), ["\"Hey!\"", "you...", "42"], "words are split at any whitespace and keep their marks")
        XCTAssertEqual(marked.map(\.end), [1, 2, 3], "only letters and digits count, so the marks do not make a word longer")

        XCTAssertEqual(CaptionWords.timed("", duration: 2, speech: nil), [])
        XCTAssertEqual(CaptionWords.timed(" \n\t ", duration: 2, speech: 0.5...1), [])
        XCTAssertNil(CaptionWords.word(in: [], at: 0))

        let cut = CaptionWords.timed("one two", duration: 2, speech: -1...5)
        XCTAssertEqual([cut[0].start, cut[1].end], [0, 2], "a speech that leaves the panel is cut to it")
        let outside = CaptionWords.timed("one two", duration: 2, speech: 3...4)
        XCTAssertEqual([outside[0].start, outside[1].end], [0, 2], "and one outside it is read as the whole panel")

        let apart = [TimedWord(text: "a", start: 0, end: 1), TimedWord(text: "b", start: 2, end: 3)]
        XCTAssertNil(CaptionWords.word(in: apart, at: 1.5), "between two words that do not touch no word shows")
        XCTAssertEqual(CaptionWords.word(in: apart, at: 2.5), "b")
    }

    func testWordCaptionsShowOneWordAtATimeInTheBottomBand() async throws {
        // 3 + 3 + 3 + 10 shares of 2 seconds: "Go" until 0.32, "lighthouse" from 0.95.
        var project = StoryProject(title: "Words", panels: [Panel(text: "Go to the lighthouse", stillDuration: 2)])
        XCTAssertFalse(project.wordCaptions, "a new project shows whole lines")
        project.showCaptions = true
        project.wordCaptions = true
        project = try store.save(project)
        XCTAssertTrue(try store.load(project.id).wordCaptions)
        XCTAssertEqual(try savedProject(project.id)["wordCaptions"] as? Bool, true, "the key is `wordCaptions`")

        let output = root.appendingPathComponent("words.mp4")
        let made = try await VideoExporter(shape: .tallBands).export(project: project, store: store, to: output)
        XCTAssertEqual([made.width, made.height], [1080, 1920])
        // The bottom band is rows 1264 to 1920 of 1920, which is 0.658 to 1 of the height.
        let first = try await picture(of: AVURLAsset(url: output), at: 0.15)
        let last = try await picture(of: AVURLAsset(url: output), at: 1.5)
        for (frame, what) in [(first, "first word"), (last, "last word")] {
            XCTAssertTrue(frame.has(isWhite, x: 0.3...0.7, y: 0.78...0.88), "\(what): white letters in the middle of the bottom band")
            XCTAssertFalse(frame.has(isLight, x: 0...1, y: 0.665...0.73), "\(what): one line, with room above")
            XCTAssertFalse(frame.has(isLight, x: 0...1, y: 0.93...1), "\(what): and below")
            XCTAssertFalse(frame.has(isLight, x: 0...0.04, y: 0.665...1), "\(what): inside the margins")
            XCTAssertFalse(frame.has(isLight, x: 0.96...1, y: 0.665...1), what)
            XCTAssertFalse(frame.has(isDark, x: 0...1, y: 0.36...0.64), "\(what): no caption bar is over the picture")
            XCTAssertFalse(frame.has(notBlack, x: 0...1, y: 0.01...0.33), "\(what): and the top band is empty")
        }
        XCTAssertFalse(first.has(isLight, x: 0...0.25, y: 0.665...1), "a short word is narrow")
        XCTAssertTrue(last.has(isWhite, x: 0.05...0.25, y: 0.665...1), "and a long one is not, so the two moments show different words")
        let letters = try XCTUnwrap(first.rows(of: isWhite, y: 0.665...1))
        XCTAssertEqual((letters.upperBound - letters.lowerBound) * 1920, 656.0 / 3 * 0.72, accuracy: 25, "capitals of letters a third of the band high")

        // Without bands the word is in the bar the whole line would be in.
        var small = StoryProject(title: "Bar", width: 640, height: 360, panels: [Panel(text: "She went to the lighthouse by the sea", stillDuration: 2)])
        small.showCaptions = true
        small = try store.save(small)
        let lineOutput = root.appendingPathComponent("line-bar.mp4")
        try await VideoExporter().export(project: small, store: store, to: lineOutput)
        let line = try await picture(of: AVURLAsset(url: lineOutput), at: 0.1)
        XCTAssertTrue(line.has(isDark, x: 0.3...0.4, y: 0.88...0.92), "the whole line makes a wide bar")
        small.wordCaptions = true
        small = try store.save(small)
        let wordOutput = root.appendingPathComponent("word-bar.mp4")
        try await VideoExporter().export(project: small, store: store, to: wordOutput)
        let word = try await picture(of: AVURLAsset(url: wordOutput), at: 0.1)
        XCTAssertTrue(word.has(isDark, x: 0.47...0.53, y: 0.88...0.92), "one word makes a bar at the same height")
        XCTAssertFalse(word.has(isDark, x: 0...0.42, y: 0.8...1), "that is only as wide as the word")
        XCTAssertFalse(word.has(isDark, x: 0.58...1, y: 0.8...1))

        small.showCaptions = false
        small = try store.save(small)
        let offOutput = root.appendingPathComponent("no-bar.mp4")
        try await VideoExporter().export(project: small, store: store, to: offOutput)
        let off = try await picture(of: AVURLAsset(url: offOutput), at: 0.1)
        XCTAssertFalse(off.has(notWhite, x: 0...1, y: 0...1), "word captions do nothing while captions are off")
    }

    func testWordCaptionsWaitForTheVoiceToStart() async throws {
        let voiced = Panel(text: "Go to the lighthouse", voiceDuration: 2)
        var project = StoryProject(title: "Voice", width: 960, height: 540, panels: [voiced])
        project.showCaptions = true
        project.wordCaptions = true
        project = try store.save(project)
        // One second of silence, then one second of sound. The speech is found from a tenth of a second before
        // the sound, so "Go" shows from about 0.9 to 1.07.
        try writeTone(to: store.voiceURL(project: project.id, panel: voiced.id), seconds: 2, amplitude: 0.4, frequency: 500, silence: 1)

        let output = root.appendingPathComponent("voice.mp4")
        let made = try await VideoExporter(shape: .tallBands).export(project: project, store: store, to: output)
        XCTAssertEqual([made.width, made.height], [540, 960])
        let asset = AVURLAsset(url: output)
        for time in [0.05, 0.4, 0.75] {
            let quiet = try await picture(of: asset, at: time)
            XCTAssertFalse(quiet.has(notBlack, x: 0...1, y: 0.67...0.99), "\(time): no word shows while the take is silent")
        }
        let start = try await picture(of: asset, at: 1.02)
        XCTAssertTrue(start.has(isWhite, x: 0.3...0.7, y: 0.78...0.88), "the first word comes with the sound")
        XCTAssertFalse(start.has(isLight, x: 0...0.25, y: 0.665...1), "and it is the short one")
        let end = try await picture(of: asset, at: 1.9)
        XCTAssertTrue(end.has(isWhite, x: 0.05...0.25, y: 0.665...1), "the last, long word shows to the end of the sound")
    }

    func testLineCaptionsWithBandsAreInTheBottomBand() async throws {
        var project = StoryProject(title: "Line", panels: [Panel(text: "She came back to the lighthouse before the storm.", stillDuration: 0.5)])
        project.showCaptions = true
        project = try store.save(project)
        for (shape, height) in [(VideoShape.tallBands, 1920), (.squareBands, 1080)] {
            let output = root.appendingPathComponent("line-\(shape.rawValue).mp4")
            try await VideoExporter(shape: shape).export(project: project, store: store, to: output)
            let frame = try await picture(of: AVURLAsset(url: output), at: 0.25)
            let top = Double(height - 608) / 2 / Double(height)
            let bottom = 1 - top
            XCTAssertTrue(frame.has(isWhite, x: 0.1...0.9, y: (bottom + 0.02)...0.98), "\(shape.rawValue): the line is white in the bottom band")
            XCTAssertFalse(frame.has(isLight, x: 0...0.04, y: (bottom + 0.01)...1), "\(shape.rawValue): wrapped inside its margins")
            XCTAssertFalse(frame.has(isLight, x: 0.96...1, y: (bottom + 0.01)...1), shape.rawValue)
            XCTAssertFalse(frame.has(isDark, x: 0...1, y: (top + 0.02)...(bottom - 0.02)), "\(shape.rawValue): and no caption bar is over the picture")
            XCTAssertFalse(frame.has(notBlack, x: 0...1, y: 0.01...(top - 0.01)), "\(shape.rawValue): the top band is empty")
        }

        // The line as typed, in letters a seventh of the band high at most, on several lines.
        let layout = VideoExporter(shape: .tallBands).layout(for: project, pixels: (1080, 1920))
        func painted(_ caption: String, oneWord: Bool) throws -> Pixels {
            Pixels(try XCTUnwrap(FramePainter.picture(from: try FramePainter.frame(drawing: nil, photo: nil, caption: caption, oneWord: oneWord, layout: layout))))
        }
        let line = try painted(project.panels[0].text, oneWord: false)
        XCTAssertGreaterThan(line.lines(of: isWhite, y: 0.66...1), 1)
        XCTAssertLessThanOrEqual(line.lines(of: isWhite, y: 0.66...1), 4)
        XCTAssertFalse(line.matches(try painted(project.panels[0].text.uppercased(), oneWord: false)), "a whole line is not put in capitals")
        let longWord = try painted("LIGHTHOUSEKEEPERS", oneWord: true)
        XCTAssertEqual(longWord.lines(of: isWhite, y: 0.66...1), 1, "a word too long for the band gets smaller letters and is not broken")
        XCTAssertFalse(longWord.has(isLight, x: 0...0.045, y: 0.66...1))
        XCTAssertFalse(longWord.has(isLight, x: 0.955...1, y: 0.66...1))
    }

    // MARK: A panel without its scene's background

    func testPanelWithoutBackgroundIsNotPaintedOverItsScene() async throws {
        XCTAssertFalse(Panel().withoutBackground)
        XCTAssertTrue(Panel(withoutBackground: true).withoutBackground)
        let earlier = try JSONDecoder().decode(Panel.self, from: Data("{\"id\":\"\(UUID().uuidString)\"}".utf8))
        XCTAssertFalse(earlier.withoutBackground, "a panel saved before the choice keeps its scene's background")

        let shore = StoryScene(title: "Shore", hasBackground: true)
        var close = Panel(sceneID: shore.id, stillDuration: 0.5)
        close.withoutBackground = true
        let wide = Panel(sceneID: shore.id, stillDuration: 0.5)
        var again = Panel(sceneID: shore.id, stillDuration: 0.5)
        again.withoutBackground = true
        var project = StoryProject(title: "Shore", width: 640, height: 360, scenes: [shore], panels: [close, wide, again])
        project = try store.save(project)
        try writeColor(to: store.backgroundImageURL(project: project.id, scene: shore.id), yellow)

        let loaded = try store.load(project.id)
        XCTAssertEqual(loaded.panels.map(\.withoutBackground), [true, false, true])
        XCTAssertEqual(loaded.panels, project.panels)
        let saved = try XCTUnwrap(try savedProject(project.id)["panels"] as? [[String: Any]])
        XCTAssertEqual(saved.map { $0["withoutBackground"] as? Bool }, [true, false, true], "the key is `withoutBackground`")

        XCTAssertNil(FramePainter.background(of: project.panels[0], in: project, store: store))
        XCTAssertNotNil(FramePainter.background(of: project.panels[1], in: project, store: store))
        let closeStill = Pixels(try StillExporter.image(project: project, store: store, panel: 0, frame: 0, caption: false))
        XCTAssertFalse(closeStill.has(isYellow, x: 0...1, y: 0...1), "the still of the close-up has none of the background's color")
        XCTAssertTrue(isWhite(closeStill.at(x: 0.5, y: 0.5)))
        let wideStill = Pixels(try StillExporter.image(project: project, store: store, panel: 1, frame: 0, caption: false))
        XCTAssertTrue(isYellow(wideStill.at(x: 0.5, y: 0.5)), "its neighbor in the same scene still has it")

        // The scene's first panel is the one without the background, and the one after it still gets it.
        let output = root.appendingPathComponent("close.mp4")
        try await VideoExporter().export(project: project, store: store, to: output)
        let asset = AVURLAsset(url: output)
        let first = try await picture(of: asset, at: 0.25)
        XCTAssertFalse(first.has(isYellow, x: 0...1, y: 0...1), "the video follows")
        let second = try await picture(of: asset, at: 0.75)
        XCTAssertTrue(isYellow(second.at(x: 0.5, y: 0.5)))
        let third = try await picture(of: asset, at: 1.25)
        XCTAssertFalse(third.has(isYellow, x: 0...1, y: 0...1))
    }

    // MARK: The shape kept with the project

    func testShapeIsKeptWithTheProjectAndEarlierFilesStillRead() throws {
        XCTAssertGreaterThanOrEqual(StoryProject.currentFormat, 6)
        XCTAssertEqual(StoryProject(title: "New").shape, .asDrawn)
        for shape in VideoShape.allCases {
            var project = StoryProject(title: shape.label)
            project.shape = shape
            project = try store.save(project)
            let loaded = try store.load(project.id)
            XCTAssertEqual(loaded.shape, shape)
            XCTAssertEqual(loaded.tallCut, shape == .tall, shape.rawValue)
            XCTAssertEqual(loaded.squareCut, shape == .square, shape.rawValue)
            let saved = try savedProject(project.id)
            XCTAssertEqual(saved["shape"] as? String, shape.rawValue, "the key is `shape` and its value the case's name")
            XCTAssertNil(saved["tallCut"], "\(shape.rawValue): the two earlier keys are not written")
            XCTAssertNil(saved["squareCut"], shape.rawValue)
            XCTAssertEqual(loaded.onlyPanel(loaded.panels[0].id).shape, shape, "a part of the project played on its own keeps the choice")
        }

        func read(_ keys: String) throws -> StoryProject {
            try JSONDecoder().decode(StoryProject.self, from: Data("{\"id\":\"\(UUID().uuidString)\",\"title\":\"Earlier\"\(keys)}".utf8))
        }
        let plain = try read("")
        XCTAssertEqual(plain.shape, .asDrawn)
        XCTAssertEqual(plain.headline, "", "a file without the newer keys has no headline")
        XCTAssertFalse(plain.wordCaptions, "and whole lines for captions")
        XCTAssertEqual(try read(",\"tallCut\":true").shape, .tall, "a file from before `shape` keeps its tall cut")
        XCTAssertEqual(try read(",\"squareCut\":true").shape, .square, "and its square cut")
        XCTAssertEqual(try read(",\"tallCut\":true,\"squareCut\":false").shape, .tall)
        XCTAssertEqual(try read(",\"tallCut\":true,\"squareCut\":true").shape, .square, "a file that asks for both cuts is read as square")
        XCTAssertEqual(try read(",\"tallCut\":false,\"squareCut\":false").shape, .asDrawn)
        XCTAssertEqual(try read(",\"shape\":\"squareBands\",\"tallCut\":true").shape, .squareBands, "`shape` is the one that counts when both are there")
        XCTAssertEqual(try read(",\"shape\":\"asDrawn\",\"squareCut\":true").shape, .asDrawn)
        XCTAssertEqual(try read(",\"shape\":\"hexagon\"").shape, .asDrawn, "a shape this version does not know is read as drawn")
        XCTAssertEqual(try JSONDecoder().decode([VideoShape].self, from: Data("[\"tallBands\",\"round\",\"tall\"]".utf8)), [.tallBands, .asDrawn, .tall])

        var project = StoryProject(title: "Cuts")
        project.shape = .tallBands
        XCTAssertFalse(project.tallCut || project.squareCut, "a shape with bands is neither cut")
        project.tallCut = false
        XCTAssertEqual(project.shape, .tallBands, "turning off a cut that is not the shape changes nothing")
        project.squareCut = true
        XCTAssertEqual(project.shape, .square)
        project.tallCut = true
        XCTAssertEqual(project.shape, .tall)
        project.tallCut = false
        XCTAssertEqual(project.shape, .asDrawn)
    }

    // MARK: Helpers

    private typealias Color = (r: Int, g: Int, b: Int, a: Int)

    /// A picture's pixels as red, green, blue and alpha, for looking at many of them. Row 0 is the top.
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

        /// The pixel `x` across and `y` down from the top left, both in pixels.
        func at(_ x: Double, _ y: Double) -> Color {
            let column = min(max(Int(x), 0), width - 1)
            let row = min(max(Int(y), 0), height - 1)
            let index = (row * width + column) * 4
            return (Int(bytes[index]), Int(bytes[index + 1]), Int(bytes[index + 2]), Int(bytes[index + 3]))
        }

        /// The pixel at fractions of the width and height from the top left.
        func at(x: Double, y: Double) -> Color {
            at(x * Double(width), y * Double(height))
        }

        /// True when a pixel of the rectangle, given in fractions of the width and height, passes the test.
        func has(_ test: (Color) -> Bool, x: ClosedRange<Double>, y: ClosedRange<Double>) -> Bool {
            for row in stride(from: y.lowerBound * Double(height), to: y.upperBound * Double(height), by: 1) {
                for column in stride(from: x.lowerBound * Double(width), to: x.upperBound * Double(width), by: 1) where test(at(column, row)) {
                    return true
                }
            }
            return false
        }

        /// Whether each row between two fractions of the height holds a pixel that passes the test, top row first.
        private func marked(_ test: (Color) -> Bool, y: ClosedRange<Double>) -> [(row: Int, hit: Bool)] {
            (Int(y.lowerBound * Double(height))..<min(height, Int(y.upperBound * Double(height)))).map { row in
                (row, (0..<width).contains { test(at(Double($0), Double(row))) })
            }
        }

        /// The first and last row holding a pixel that passes the test, as fractions of the height. nil when no row does.
        func rows(of test: (Color) -> Bool, y: ClosedRange<Double>) -> ClosedRange<Double>? {
            let hits = marked(test, y: y).filter { $0.hit }.map { $0.row }
            guard let first = hits.first, let last = hits.last else { return nil }
            return Double(first) / Double(height)...Double(last + 1) / Double(height)
        }

        /// How many groups of neighboring rows hold a pixel that passes the test: the lines of a text in capitals,
        /// which leave the rows between two lines empty.
        func lines(of test: (Color) -> Bool, y: ClosedRange<Double>) -> Int {
            var count = 0
            var inside = false
            for row in marked(test, y: y) {
                if row.hit, !inside { count += 1 }
                inside = row.hit
            }
            return count
        }

        func matches(_ other: Pixels) -> Bool {
            width == other.width && height == other.height && bytes == other.bytes
        }
    }

    private let red = (0.9, 0.1, 0.1)
    private let blue = (0.1, 0.1, 0.9)
    private let yellow = (0.9, 0.8, 0.2)

    private func isWhite(_ c: Color) -> Bool {
        c.a > 250 && c.r > 215 && c.g > 215 && c.b > 215
    }

    private func notWhite(_ c: Color) -> Bool {
        !isWhite(c)
    }

    /// Lighter than anything a black band holds, for finding the faintest edge of a letter.
    private func isLight(_ c: Color) -> Bool {
        c.r > 110 && c.g > 110 && c.b > 110
    }

    private func isDark(_ c: Color) -> Bool {
        c.a > 250 && c.r < 90 && c.g < 90 && c.b < 90
    }

    private func isBlack(_ c: Color) -> Bool {
        c.a > 250 && c.r < 40 && c.g < 40 && c.b < 40
    }

    private func notBlack(_ c: Color) -> Bool {
        !isBlack(c)
    }

    private func isRed(_ c: Color) -> Bool {
        c.r > 150 && c.g < 110 && c.b < 110
    }

    private func isBlue(_ c: Color) -> Bool {
        c.b > 150 && c.r < 110 && c.g < 110
    }

    private func isYellow(_ c: Color) -> Bool {
        c.r > 170 && c.g > 150 && c.b < 120
    }

    private func savedProject(_ id: UUID) throws -> [String: Any] {
        try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(contentsOf: store.projectFile(id))) as? [String: Any])
    }

    /// The video's picture at a time, read back exactly at that time.
    private func picture(of asset: AVURLAsset, at seconds: Double) async throws -> Pixels {
        let generator = AVAssetImageGenerator(asset: asset)
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        return Pixels(try await generator.image(at: CMTime(seconds: seconds, preferredTimescale: 600)).image)
    }

    /// A transparent picture with blocks of color between the given fractions of its width, across the middle fifth of its height.
    private func writeBlocks(to url: URL, _ blocks: [(x: ClosedRange<Double>, color: (Double, Double, Double))]) throws {
        let width = 480.0
        let height = 270.0
        let context = CGContext(data: nil, width: Int(width), height: Int(height), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        for block in blocks {
            context.setFillColor(CGColor(red: block.color.0, green: block.color.1, blue: block.color.2, alpha: 1))
            context.fill(CGRect(x: block.x.lowerBound * width, y: height * 0.4, width: (block.x.upperBound - block.x.lowerBound) * width, height: height * 0.2))
        }
        try write(context.makeImage()!, to: url)
    }

    private func solid(_ color: (Double, Double, Double)) -> CGImage? {
        let context = CGContext(data: nil, width: 400, height: 300, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(red: color.0, green: color.1, blue: color.2, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 400, height: 300))
        return context.makeImage()
    }

    private func writeColor(to url: URL, _ color: (Double, Double, Double)) throws {
        try write(try XCTUnwrap(solid(color)), to: url)
    }

    private func write(_ image: CGImage, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let type = url.pathExtension == "jpg" ? "public.jpeg" : "public.png"
        let destination = try XCTUnwrap(CGImageDestinationCreateWithURL(url as CFURL, type as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
    }

    /// A tone that starts after `silence` seconds without any sound.
    private func writeTone(to url: URL, seconds: Double, amplitude: Double, frequency: Double, silence: Double) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let sampleRate = 44_100.0
        let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1)!
        let frames = AVAudioFrameCount(seconds * sampleRate)
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames)!
        buffer.frameLength = frames
        let samples = buffer.floatChannelData![0]
        for index in 0..<Int(frames) {
            samples[index] = Double(index) < silence * sampleRate ? 0 : Float(sin(2 * Double.pi * frequency * Double(index) / sampleRate) * amplitude)
        }
        let settings: [String: Any] = [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: sampleRate, AVNumberOfChannelsKey: 1]
        let file = try AVAudioFile(forWriting: url, settings: settings, commonFormat: .pcmFormatFloat32, interleaved: false)
        try file.write(from: buffer)
    }
}
