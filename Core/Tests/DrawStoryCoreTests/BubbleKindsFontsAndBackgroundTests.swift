import AVFoundation
import CoreGraphics
import CoreText
import ImageIO
import XCTest
@testable import DrawStoryCore

final class BubbleKindsFontsAndBackgroundTests: XCTestCase {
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

    // MARK: Kinds of bubble

    func testKindsAreListedInOrderWithTheirLabels() {
        XCTAssertEqual(BubbleStyle.allCases, [.plain, .speech, .thought, .shout, .whisper, .box])
        XCTAssertEqual(BubbleStyle.allCases.map(\.label), ["Text", "Speech bubble", "Thought bubble", "Shout", "Whisper", "Box"])
        XCTAssertEqual(BubbleStyle.allCases.map(\.rawValue), ["plain", "speech", "thought", "shout", "whisper", "box"])
        XCTAssertEqual(Bubble().style, .speech, "a new bubble is still a speech bubble")
    }

    func testEachNewKindPaintsAWhiteBodyWithADarkOutlineInsideItsRectangle() throws {
        let speech = Bubble(text: "Hello there", style: .speech, x: 0.5, y: 0.4, tailX: 0.3, tailY: 0.8)
        let speechBody = BubbleLayout.bodyRect(of: speech, width: 1920, height: 1080)
        for style in [BubbleStyle.thought, .shout, .whisper, .box] {
            var bubble = speech
            bubble.style = style
            let pixels = try overlay(bubble)
            let body = BubbleLayout.bodyRect(of: bubble, width: 1920, height: 1080)
            let words = wordsRect(of: bubble)

            XCTAssertEqual(body.midX, 0.5 * 1920, accuracy: 1, "\(style): the body is centered on the bubble's place")
            XCTAssertEqual(body.midY, 0.4 * 1080, accuracy: 1, "\(style)")
            XCTAssertTrue(body.contains(words), "\(style): the words lie inside the body's rectangle")
            XCTAssertTrue(isWhite(pixels.at(words.minX - line * 0.15, words.midY)), "\(style): white beside the words")
            XCTAssertTrue(isWhite(pixels.at(words.midX, words.minY - line * 0.1)), "\(style): and above them")
            XCTAssertTrue(pixels.has(isDark, in: words), "\(style): the words are dark")

            let edge: CGFloat = 6
            XCTAssertTrue(pixels.has(isDark, in: CGRect(x: body.minX, y: body.minY, width: body.width, height: edge)), "\(style): the outline reaches the top of the rectangle")
            XCTAssertTrue(pixels.has(isDark, in: CGRect(x: body.minX, y: body.maxY - edge, width: body.width, height: edge)), "\(style): and the bottom")
            XCTAssertTrue(pixels.has(isDark, in: CGRect(x: body.minX, y: body.minY, width: edge, height: body.height)), "\(style): and the left")
            XCTAssertTrue(pixels.has(isDark, in: CGRect(x: body.maxX - edge, y: body.minY, width: edge, height: body.height)), "\(style): and the right")
            // The tail point is below and to the left, so nothing belongs above the body or to its right.
            XCTAssertFalse(pixels.has(isPainted, in: CGRect(x: 0, y: 0, width: 1920, height: body.minY - 2)), "\(style): nothing is painted above the rectangle")
            XCTAssertFalse(pixels.has(isPainted, in: CGRect(x: body.maxX + 2, y: 0, width: 1920 - body.maxX - 2, height: 1080)), "\(style): or to its right")

            let below = pixels.has(isPainted, in: CGRect(x: 0, y: body.maxY + 4, width: 1920, height: 1080 - body.maxY - 4))
            XCTAssertEqual(below, style != .box, "\(style): only a box has nothing leading to the tail point")
        }

        var box = speech
        box.style = .box
        let boxBody = BubbleLayout.bodyRect(of: box, width: 1920, height: 1080)
        XCTAssertEqual(boxBody, speechBody, "a box has a speech bubble's room around the words")
        XCTAssertTrue(isDark(try overlay(box).at(boxBody.minX + 1, boxBody.minY + 1)), "a box has square corners")
        XCTAssertTrue(isClear(try overlay(speech).at(speechBody.minX + 1, speechBody.minY + 1)), "where a speech bubble's are round")
        var whisper = speech
        whisper.style = .whisper
        XCTAssertEqual(BubbleLayout.bodyRect(of: whisper, width: 1920, height: 1080), speechBody, "a whisper has the speech bubble's shape")
        for style in [BubbleStyle.thought, .shout] {
            var roomy = speech
            roomy.style = style
            let body = BubbleLayout.bodyRect(of: roomy, width: 1920, height: 1080)
            XCTAssertGreaterThan(body.width, speechBody.width + line * 0.3, "\(style): a cloud and a burst keep the words further from their edge")
            XCTAssertGreaterThan(body.height, speechBody.height + line * 0.3, "\(style)")
        }
    }

    func testWordsStayInsideTheBodyInEveryKind() throws {
        let texts = [
            "She came back to the lighthouse before the storm",
            "She came back to the lighthouse before the storm, and nobody on the island saw her leave again that winter.",
            "No",
            "WWWWWWWWWWWWWWWWWWWW gjpqy ÅÉÎ"
        ]
        for style in [BubbleStyle.speech, .thought, .shout, .whisper, .box] {
            for (number, text) in texts.enumerated() {
                // The first text gets room for one long line. The others wrap or are short.
                let bubble = Bubble(text: text, style: style, x: 0.5, y: 0.45, width: number == 0 ? 0.8 : 0.3, tailX: 0.1, tailY: 0.95)
                let pixels = try overlay(bubble)
                let words = wordsRect(of: bubble)
                let body = BubbleLayout.bodyRect(of: bubble, width: 1920, height: 1080)
                if number == 0 {
                    XCTAssertEqual(words.height, line, accuracy: 3, "\(style): the long text is one line")
                    XCTAssertGreaterThan(words.width, 0.5 * 1920)
                }
                XCTAssertTrue(pixels.has(isDark, in: words), "\(style) \(number): the letters are where the words are laid out")

                XCTAssertTrue(body.contains(words.insetBy(dx: -line * 0.1, dy: -line * 0.1)), "\(style) \(number): the words lie well inside the body's rectangle")
                assertWhiteBand(around: bubble, in: pixels, "\(style) \(number)")
            }
        }
    }

    func testWhisperHasADashedOutlineOnItsBodyAndItsTail() throws {
        let whisper = Bubble(text: "She came back to the lighthouse", style: .whisper, x: 0.5, y: 0.3, width: 0.8, tailX: 0.3, tailY: 0.8)
        var speech = whisper
        speech.style = .speech
        let body = BubbleLayout.bodyRect(of: whisper, width: 1920, height: 1080)
        let outline = line * 0.07
        // Along the middle of the outline at the top, between the round corners.
        let row = body.minY + outline / 2
        let from = body.minX + line
        let to = body.maxX - line

        let solid = runs(of: isDark, in: try overlay(speech), y: row, from: from, to: to)
        XCTAssertEqual(solid.count, 1, "a speech bubble's outline is one unbroken line")
        XCTAssertEqual(solid.first?.count ?? 0, Int(to - from), accuracy: 1)

        let pixels = try overlay(whisper)
        let dashes = runs(of: isDark, in: pixels, y: row, from: from, to: to)
        let spaces = runs(of: isClear, in: pixels, y: row, from: from, to: to)
        XCTAssertGreaterThanOrEqual(dashes.count, 8, "a whisper's outline is many short lines")
        XCTAssertGreaterThanOrEqual(spaces.count, dashes.count - 1, "with nothing painted between them")
        for dash in dashes.dropFirst().dropLast() {
            XCTAssertEqual(Double(dash.count), line * 0.3, accuracy: 3, "each dash is 0.3 of a line long")
        }
        for space in spaces.dropFirst().dropLast() {
            XCTAssertEqual(Double(space.count), line * 0.22, accuracy: 3, "each space 0.22 of a line")
        }
        XCTAssertTrue(isWhite(pixels.at(body.midX, body.minY + line * 0.25)), "the body is white under the dashes")

        // The tail hangs below the body. Dashed, it has the same white and clearly less of the dark line.
        let under = CGRect(x: 0, y: body.maxY + 2, width: 1920, height: 1080 - body.maxY - 2)
        let dashedTail = try count(in: overlay(whisper), under)
        let solidTail = try count(in: overlay(speech), under)
        XCTAssertGreaterThan(solidTail.dark, 2_000, "the tail has an outline to compare")
        XCTAssertLessThan(Double(dashedTail.dark), Double(solidTail.dark) * 0.8, "the tail's outline is dashed too")
        XCTAssertGreaterThan(Double(dashedTail.dark), Double(solidTail.dark) * 0.3)
        XCTAssertEqual(Double(dashedTail.white), Double(solidTail.white), accuracy: Double(solidTail.white) * 0.1, "and the tail is as white inside")
    }

    func testThoughtLeadsToItsPointWithCirclesThatGetSmaller() throws {
        let thought = Bubble(text: "Hello", style: .thought, x: 0.5, y: 0.3, tailX: 0.2, tailY: 0.8)
        let pixels = try overlay(thought)
        let body = BubbleLayout.bodyRect(of: thought, width: 1920, height: 1080)
        let center = CGPoint(x: 0.5 * 1920, y: 0.3 * 1080)
        let point = CGPoint(x: 0.2 * 1920, y: 0.8 * 1080)
        let length = hypot(point.x - center.x, point.y - center.y)

        // Walking from the body's center to the point and a little past it, one pixel at a time. What is painted
        // inside the body's rectangle is the cloud, and is left out.
        var painted: [Bool] = []
        for step in 0..<Int(length * 1.1) {
            let part = Double(step) / length
            let place = CGPoint(x: center.x + (point.x - center.x) * part, y: center.y + (point.y - center.y) * part)
            painted.append(!body.contains(place) && isPainted(pixels.at(place.x, place.y)))
        }
        let circles = runs(in: painted)
        XCTAssertEqual(circles.count, 3, "three circles with gaps between them lead from the cloud to the point")
        guard circles.count == 3 else { return }
        XCTAssertGreaterThan(circles[0].count, circles[1].count + 4, "each circle is smaller than the one before")
        XCTAssertGreaterThan(circles[1].count, circles[2].count + 4)
        XCTAssertEqual(Double(circles[0].count), 2 * (0.26 + 0.07) * line, accuracy: 4, "the largest is 0.26 of a line in radius, plus its outline")
        XCTAssertEqual(Double(circles[2].count), 2 * (0.11 + 0.07) * line, accuracy: 4, "the smallest 0.11")
        XCTAssertEqual(Double(circles[2].upperBound), length, accuracy: 3, "the smallest touches the point and does not pass it")
        for circle in circles {
            let middle = Double(circle.lowerBound + circle.count / 2) / length
            XCTAssertTrue(isWhite(pixels.at(center.x + (point.x - center.x) * middle, center.y + (point.y - center.y) * middle)), "a circle is white inside")
            let rim = (Double(circle.lowerBound) + 1.5) / length
            XCTAssertTrue(isDark(pixels.at(center.x + (point.x - center.x) * rim, center.y + (point.y - center.y) * rim)), "with a dark outline")
        }
        // The cloud's edge is scalloped: along the top of its rectangle the outline comes and goes.
        let bumps = runs(of: isPainted, in: pixels, y: body.minY + 3, from: body.minX, to: body.maxX)
        XCTAssertGreaterThanOrEqual(bumps.count, 3, "the top of the cloud is several bumps, not one straight edge")

        /// How many separate things are painted below the body when the point is `lines` below its rectangle.
        func circlesBelow(_ lines: Double) throws -> Int {
            var near = thought
            near.tailX = 0.5
            near.tailY = (Double(body.maxY) + lines * line) / 1080
            let column = try overlay(near)
            var painted: [Bool] = []
            for y in Int(body.maxY) + 1..<1080 {
                painted.append(isPainted(column.at(0.5 * 1920, Double(y))))
            }
            return runs(in: painted).count
        }
        XCTAssertEqual(try circlesBelow(3), 3)
        XCTAssertEqual(try circlesBelow(1), 2, "a point one line away leaves room for the two smaller circles")
        XCTAssertEqual(try circlesBelow(0.5), 1, "half a line for the smallest")
        var tucked = thought
        tucked.tailX = 0.5
        tucked.tailY = 0.3
        XCTAssertFalse(try overlay(tucked).has(isPainted, in: CGRect(x: 0, y: body.maxY + 2, width: 1920, height: 1080 - body.maxY - 2)), "a point inside the cloud gives no circles")
        XCTAssertEqual(BubbleLayout.bodyRect(of: tucked, width: 1920, height: 1080), body, "the circles are not part of the body's rectangle")
    }

    func testShoutHasPointsAllRoundAHeavyOutlineAndATail() throws {
        let shout = Bubble(text: "She came back to the lighthouse before the storm", style: .shout, x: 0.5, y: 0.4, width: 0.3, tailX: 0.2, tailY: 0.9)
        var speech = shout
        speech.style = .speech
        let pixels = try overlay(shout)
        let body = BubbleLayout.bodyRect(of: shout, width: 1920, height: 1080)
        let words = wordsRect(of: shout)
        XCTAssertGreaterThan(words.height, line * 2.5, "the text wraps to three lines, so the burst has sides to look at")

        // Half a point's reach in from each side of the rectangle, a line across meets one point after another.
        let depth = line * (0.12 + 0.3)
        let top = runs(of: isPainted, in: pixels, y: body.minY + depth, from: body.minX - 4, to: body.maxX + 4)
        let right = runs(of: isPainted, in: pixels, x: body.maxX - depth, from: body.minY - 4, to: body.maxY + 4)
        let left = runs(of: isPainted, in: pixels, x: body.minX + depth, from: body.minY - 4, to: body.minY + body.height * 0.75)
        XCTAssertGreaterThanOrEqual(top.count, 5, "points along the top")
        XCTAssertGreaterThanOrEqual(right.count, 2, "along the right")
        XCTAssertGreaterThanOrEqual(left.count, 2, "and along the left, above where the tail leaves")
        let plain = try overlay(speech)
        let speechBody = BubbleLayout.bodyRect(of: speech, width: 1920, height: 1080)
        XCTAssertEqual(runs(of: isPainted, in: plain, y: speechBody.minY + depth, from: speechBody.minX - 4, to: speechBody.maxX + 4).count, 1, "a speech bubble's top is one straight edge")

        // Straight up from the words through the notch at the top's middle, the dark line is heavier than a speech bubble's.
        func thickness(_ pixels: Pixels, _ body: CGRect) -> Int {
            runs(of: isDark, in: pixels, x: body.midX, from: body.minY - 2, to: words.minY - 2).map(\.count).max() ?? 0
        }
        XCTAssertEqual(Double(thickness(plain, speechBody)), line * 0.07, accuracy: 1.5, "a speech bubble's outline is 0.07 of a line")
        XCTAssertGreaterThanOrEqual(Double(thickness(pixels, body)), line * 0.12 - 1.5, "a shout's is 0.12")
        XCTAssertEqual(BubbleLayout.shape(of: shout, in: page).outline / BubbleLayout.shape(of: speech, in: page).outline, 0.12 / 0.07, accuracy: 0.001)

        let center = CGPoint(x: 0.5 * 1920, y: 0.4 * 1080)
        let point = CGPoint(x: 0.2 * 1920, y: 0.9 * 1080)
        func along(_ part: Double) -> Color {
            pixels.at(center.x + (point.x - center.x) * part, center.y + (point.y - center.y) * part)
        }
        XCTAssertFalse(body.contains(point))
        XCTAssertTrue(isWhite(along(0.7)), "the tail is white inside")
        XCTAssertTrue(isPainted(along(0.95)), "and reaches toward its point")
        XCTAssertTrue(isClear(along(1.05)), "without going past it")
        XCTAssertTrue(isClear(along(-0.9)), "there is no tail on the other side")
        // Across the tail, three quarters of the way to the point: a narrow strip, as a pointed tail has.
        let across = runs(of: isPainted, in: pixels, y: center.y + (point.y - center.y) * 0.75, from: 0, to: body.minX + body.width / 2)
        XCTAssertEqual(across.count, 1)
        XCTAssertLessThan(Double(across.first?.count ?? 0), line, "the tail is narrow near its point")

        var tucked = shout
        tucked.tailX = 0.5
        tucked.tailY = 0.4
        XCTAssertFalse(try overlay(tucked).has(isPainted, in: CGRect(x: 0, y: body.maxY + 2, width: 1920, height: 1080 - body.maxY - 2)), "a point inside the burst gives no tail")
        XCTAssertEqual(BubbleLayout.bodyRect(of: tucked, width: 1920, height: 1080), body)
    }

    func testNewKindsShowInTheVideoAndTheStill() async throws {
        var panel = Panel(stillDuration: 0.5)
        panel.frames[0].photo = .picture
        let kinds: [(BubbleStyle, Double)] = [(.thought, 0.15), (.shout, 0.38), (.whisper, 0.62), (.box, 0.85)]
        panel.bubbles = kinds.map { Bubble(style: $0.0, x: $0.1, y: 0.3, tailX: $0.1, tailY: 0.3) }
        // An empty speech bubble is about 80 pixels wide here. Four times as wide, it reaches 160 to each side.
        panel.bubbles.append(Bubble(style: .speech, x: 0.5, y: 0.7, tailX: 0.5, tailY: 0.7, bodyWidth: 4, bodyHeight: 2))
        var project = StoryProject(title: "Kinds", width: 960, height: 540, panels: [panel])
        project = try store.save(project)
        try writeColor(to: store.photoURL(project: project.id, frame: panel.frames[0].id), yellow)

        let output = root.appendingPathComponent("kinds.mp4")
        try await VideoExporter().export(project: project, store: store, to: output)
        let frame = try await picture(of: AVURLAsset(url: output), at: 0.25)
        let still = Pixels(try StillExporter.image(project: project, store: store, panel: 0, frame: 0, caption: false))
        for (style, x) in kinds {
            XCTAssertTrue(isWhite(frame.at(x: x, y: 0.3)), "\(style): its white body is in the video")
            XCTAssertTrue(isWhite(still.at(x: x, y: 0.3)), "\(style): and in the still")
        }
        XCTAssertTrue(isYellow(frame.at(x: 0.5, y: 0.3)), "the photo shows between them")
        XCTAssertTrue(isYellow(still.at(x: 0.5, y: 0.5)))
        for (pixels, what) in [(frame, "video"), (still, "still")] {
            XCTAssertTrue(isWhite(pixels.at(x: 0.37, y: 0.7)), "\(what): a body four times as wide reaches far to the left of its middle")
            XCTAssertTrue(isWhite(pixels.at(x: 0.63, y: 0.7)), "\(what): and as far to the right")
            XCTAssertTrue(isWhite(pixels.at(x: 0.5, y: 0.63)), "\(what): twice as high, it reaches up")
            XCTAssertTrue(isYellow(pixels.at(x: 0.3, y: 0.7)), "\(what): and ends where four times the snug width ends")
            XCTAssertTrue(isYellow(pixels.at(x: 0.5, y: 0.55)), what)
        }
    }

    // MARK: Flipping and the body's size

    func testFlippedBubbleMirrorsItsOutlineAndNotItsWords() throws {
        for style in [BubbleStyle.shout, .thought, .whisper] {
            // Without words and with the tail point inside the body, a bubble is its outline and nothing else.
            for (wide, high) in [(1.0, 1.0), (2.5, 1.5)] {
                let usual = Bubble(text: "", style: style, x: 0.5, y: 0.5, tailX: 0.5, tailY: 0.5, bodyWidth: wide, bodyHeight: high)
                var flipped = usual
                flipped.flipped = true
                let body = BubbleLayout.bodyRect(of: usual, width: 1920, height: 1080)
                XCTAssertEqual(BubbleLayout.bodyRect(of: flipped, width: 1920, height: 1080), body, "\(style): the body's rectangle is the same flipped")
                XCTAssertEqual(body.midX, 960, accuracy: 0.5, "\(style): and its middle is the page's, so the page mirrors about it")
                let painted = try overlay(usual)
                let mirrored = try overlay(flipped)
                let around = body.insetBy(dx: -4, dy: -4)
                XCTAssertGreaterThan(painted.differences(from: mirrored, in: around, tolerance: 40), 150, "\(style) x \(wide): the outline's left is not its right, so flipping shows")
                XCTAssertEqual(painted.mirrored().differences(from: mirrored, in: around, tolerance: 12), 0, "\(style) x \(wide): the flipped outline is the mirror image of the usual one")
                XCTAssertFalse(mirrored.has(isPainted, in: CGRect(x: 0, y: 0, width: body.minX - 1, height: 1080)), "\(style): and stays inside the same rectangle")
                XCTAssertFalse(mirrored.has(isPainted, in: CGRect(x: body.maxX + 1, y: 0, width: 1920 - body.maxX - 1, height: 1080)), "\(style)")
            }
        }
        for style in [BubbleStyle.speech, .box, .plain] {
            let usual = Bubble(text: "Hello there", style: style, x: 0.5, y: 0.5, tailX: 0.2, tailY: 0.9)
            var flipped = usual
            flipped.flipped = true
            XCTAssertEqual(try overlay(usual).differences(from: try overlay(flipped), tolerance: 2), 0, "\(style): an outline that is the same on both sides is the same flipped")
        }

        // With words and a tail: the words read the same way round and the tail runs to the point that is stored.
        for style in [BubbleStyle.shout, .thought, .whisper] {
            let usual = Bubble(text: "She came back", style: style, x: 0.5, y: 0.4, tailX: 0.2, tailY: 0.9)
            var flipped = usual
            flipped.flipped = true
            let painted = try overlay(usual)
            let turned = try overlay(flipped)
            let words = wordsRect(of: usual)
            let body = BubbleLayout.bodyRect(of: usual, width: 1920, height: 1080)
            XCTAssertEqual(wordsRect(of: flipped), words)
            XCTAssertTrue(turned.has(isDark, in: words), "\(style): the flipped bubble has its words")
            XCTAssertEqual(turned.differences(from: painted, in: words), 0, "\(style): painted exactly as in the usual bubble")
            XCTAssertGreaterThan(turned.differences(from: painted.mirrored(), in: words, tolerance: 40), 1_000, "\(style): which is not their mirror image")
            let under = CGRect(x: 0, y: body.maxY + 1, width: 1920, height: 1080 - body.maxY - 1)
            XCTAssertTrue(turned.has(isPainted, in: under), "\(style): the tail or the small circles are there")
            XCTAssertEqual(turned.differences(from: painted, in: under), 0, "\(style): and lead to the stored point as before, not to its mirror image")
            XCTAssertGreaterThan(turned.differences(from: painted, in: body, tolerance: 40), 150, "\(style): while the outline around the words is turned")
        }
    }

    func testBodySizeGivesTheWordsRoomOnBothSides() throws {
        for style in [BubbleStyle.speech, .thought, .shout, .whisper, .box] {
            let snug = Bubble(text: "Hello there", style: style, x: 0.5, y: 0.45, tailX: 0.2, tailY: 0.95)
            let body = BubbleLayout.bodyRect(of: snug, width: 1920, height: 1080)
            let words = wordsRect(of: snug)
            // A rounded body and a box come out exact. A cloud and a burst are built again around the larger
            // middle, and their bumps and points do not land where they did.
            let exact = style == .speech || style == .whisper || style == .box
            let slack = exact ? 0.01 : line * 0.3

            var wide = snug
            wide.bodyWidth = 2
            let wideBody = BubbleLayout.bodyRect(of: wide, width: 1920, height: 1080)
            XCTAssertEqual(wideBody.width, body.width * 2, accuracy: slack, "\(style): twice the body's width")
            XCTAssertEqual(wideBody.height, body.height, accuracy: slack, "\(style): and the same height")
            XCTAssertEqual(wideBody.midX, body.midX, accuracy: 0.5, "\(style): around the same middle")
            XCTAssertEqual(wideBody.midY, body.midY, accuracy: 0.5, "\(style)")
            XCTAssertEqual(wordsRect(of: wide), words, "\(style): the words stay where they were, in the middle")

            var high = snug
            high.bodyHeight = 2
            let highBody = BubbleLayout.bodyRect(of: high, width: 1920, height: 1080)
            XCTAssertEqual(highBody.height, body.height * 2, accuracy: slack, "\(style): twice the body's height")
            XCTAssertEqual(highBody.width, body.width, accuracy: slack, "\(style): and the same width")
            XCTAssertEqual(highBody.midX, body.midX, accuracy: 0.5, "\(style)")
            XCTAssertEqual(highBody.midY, body.midY, accuracy: 0.5, "\(style)")

            var both = snug
            both.bodyWidth = 1.5
            both.bodyHeight = 3
            let bothBody = BubbleLayout.bodyRect(of: both, width: 1920, height: 1080)
            XCTAssertEqual(bothBody.width, body.width * 1.5, accuracy: slack, "\(style)")
            XCTAssertEqual(bothBody.height, body.height * 3, accuracy: slack, "\(style)")

            // The larger body is painted, not only measured: white where the snug one has nothing, the outline at
            // its own edge, and the words with clear white round them.
            let pixels = try overlay(both)
            let beside = CGPoint(x: (body.minX + bothBody.minX) / 2 + line * 0.4, y: body.midY)
            XCTAssertTrue(isWhite(pixels.at(beside.x, beside.y)), "\(style): the room beside the words is white")
            XCTAssertTrue(isClear(try overlay(snug).at(beside.x, beside.y)), "\(style): where the snug body has ended")
            XCTAssertTrue(isWhite(pixels.at(body.midX, (body.minY + bothBody.minY) / 2 + line * 0.4)), "\(style): and the room above them")
            XCTAssertTrue(pixels.has(isDark, in: CGRect(x: bothBody.minX, y: bothBody.minY, width: bothBody.width, height: 6)), "\(style): the outline is at the larger rectangle's top")
            XCTAssertTrue(pixels.has(isDark, in: CGRect(x: bothBody.minX, y: bothBody.minY, width: 6, height: bothBody.height)), "\(style): and at its left")
            XCTAssertFalse(pixels.has(isPainted, in: CGRect(x: 0, y: 0, width: 1920, height: bothBody.minY - 2)), "\(style): and nothing is above it")
            assertWhiteBand(around: both, in: pixels, "\(style) with room")
            // The tail point is below and to the left of the larger body too.
            let under = pixels.has(isPainted, in: CGRect(x: 0, y: bothBody.maxY + 4, width: 1920, height: 1080 - bothBody.maxY - 4))
            XCTAssertEqual(under, style != .box, "\(style): the tail leaves from the larger body's edge")

            for small in [0.99, 0.5, 0, -3] {
                var tight = snug
                tight.bodyWidth = small
                tight.bodyHeight = small
                XCTAssertEqual(BubbleLayout.bodyRect(of: tight, width: 1920, height: 1080), body, "\(style): \(small) is painted as 1, so the outline never comes nearer to the letters")
            }
            var tight = snug
            tight.bodyWidth = 0.2
            tight.bodyHeight = 0.2
            XCTAssertEqual(try overlay(tight).differences(from: try overlay(snug)), 0, "\(style): under 1 the picture is the snug one")
            var largest = snug
            largest.bodyWidth = 4
            largest.bodyHeight = 4
            var beyond = snug
            beyond.bodyWidth = 9
            beyond.bodyHeight = 400
            XCTAssertEqual(BubbleLayout.bodyRect(of: beyond, width: 1920, height: 1080), BubbleLayout.bodyRect(of: largest, width: 1920, height: 1080), "\(style): over 4 is painted as 4")
            XCTAssertEqual(BubbleLayout.bodyRect(of: largest, width: 1920, height: 1080).width, body.width * 4, accuracy: slack)
        }

        let plain = Bubble(text: "Hello there", style: .plain, x: 0.5, y: 0.45)
        var sized = plain
        sized.bodyWidth = 3
        sized.bodyHeight = 3
        XCTAssertEqual(BubbleLayout.bodyRect(of: sized, width: 1920, height: 1080), BubbleLayout.bodyRect(of: plain, width: 1920, height: 1080), "plain text has no body to size")
        XCTAssertEqual(try overlay(sized).differences(from: try overlay(plain)), 0)
    }

    func testFlipAndBodySizeRoundTripAndAFileWithoutThemLoadsWithDefaults() throws {
        var project = try projectFromBeforeTheNewKeys()
        let old = try XCTUnwrap(project.panels[0].bubbles.first)
        XCTAssertFalse(old.flipped, "a bubble saved before flipping is not flipped")
        XCTAssertEqual([old.bodyWidth, old.bodyHeight], [1, 1], "and has the snug body")
        let fresh = Bubble()
        XCTAssertFalse(fresh.flipped)
        XCTAssertEqual([fresh.bodyWidth, fresh.bodyHeight], [1, 1])

        let changed = Bubble(text: "Hm", style: .thought, x: 0.3, y: 0.3, flipped: true, bodyWidth: 1.5, bodyHeight: 2.25)
        project.panels[0].bubbles = [old, changed]
        project = try store.save(project)
        XCTAssertEqual(try store.load(project.id).panels[0].bubbles, [old, changed])
        let saved = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(contentsOf: store.projectFile(project.id))) as? [String: Any])
        let panels = try XCTUnwrap(saved["panels"] as? [[String: Any]])
        let bubbles = try XCTUnwrap(panels[0]["bubbles"] as? [[String: Any]])
        XCTAssertEqual(bubbles.map { $0["flipped"] as? Bool }, [false, true], "the key is `flipped`")
        XCTAssertEqual(bubbles.map { $0["bodyWidth"] as? Double }, [1, 1.5], "the key is `bodyWidth`")
        XCTAssertEqual(bubbles.map { $0["bodyHeight"] as? Double }, [1, 2.25], "the key is `bodyHeight`")
        // What is stored is what was set, also outside what is painted.
        var outside = old
        outside.bodyWidth = 0.25
        outside.bodyHeight = 12
        XCTAssertEqual(try JSONDecoder().decode(Bubble.self, from: JSONEncoder().encode(outside)), outside)
    }

    // MARK: Small and large letters

    func testSmallAndLargeLettersPaintInEveryKind() throws {
        for size in [0.02, 0.05, 0.2, 0.4] {
            let high = size * 1080
            for style in BubbleStyle.allCases {
                let bubble = Bubble(text: "Hi", style: style, x: 0.5, y: 0.5, size: size, tailX: 0.05, tailY: 0.95)
                let what = "\(style) at size \(size)"
                let body = BubbleLayout.bodyRect(of: bubble, width: 1920, height: 1080)
                XCTAssertTrue([body.minX, body.minY, body.width, body.height].allSatisfy(\.isFinite), "\(what): \(body)")
                XCTAssertGreaterThanOrEqual(body.width, high, what)
                XCTAssertGreaterThanOrEqual(body.height, high, what)
                XCTAssertEqual(body.midX, 960, accuracy: 1, what)
                XCTAssertEqual(body.midY, 540, accuracy: 1, what)
                let words = wordsRect(of: bubble)
                XCTAssertEqual(words.height, high, accuracy: max(2, high * 0.03), "\(what): one line is `size` of the picture's height")
                XCTAssertGreaterThan(words.width, high * 0.5, what)
                XCTAssertTrue(body.contains(words), what)

                let pixels = try overlay(bubble)
                // The letters fill their line: ink in the top half and the bottom half of where the words are laid out.
                XCTAssertTrue(pixels.has(isDark, in: CGRect(x: words.minX, y: words.minY + high * 0.15, width: words.width, height: high * 0.3)), "\(what): the letters' upper part is painted")
                XCTAssertTrue(pixels.has(isDark, in: CGRect(x: words.minX, y: words.minY + high * 0.5, width: words.width, height: high * 0.3)), "\(what): and their lower part")
                if style != .plain {
                    assertWhiteBand(around: bubble, in: pixels, what)
                    XCTAssertTrue(pixels.has(isDark, in: CGRect(x: max(0, body.minX), y: max(0, body.minY), width: min(1920, body.maxX) - max(0, body.minX), height: min(1080, body.maxY) - max(0, body.minY))), "\(what): the outline is painted")
                }
            }
        }
    }

    func testLineWiderThanThePictureIsPaintedAndMeasured() throws {
        for style in BubbleStyle.allCases {
            // One word that does not fit the widest line: it is broken, not dropped.
            let word = Bubble(text: "Supercalifragilistic", style: style, x: 0.5, y: 0.5, width: 1, size: 0.4, tailX: 0.5, tailY: 0.5)
            var words = wordsRect(of: word)
            var body = BubbleLayout.bodyRect(of: word, width: 1920, height: 1080)
            XCTAssertLessThanOrEqual(words.width, 1921, "\(style): the word wraps inside the picture's width")
            XCTAssertGreaterThan(words.height, 0.4 * 1080 * 1.9, "\(style): onto more than one line")
            XCTAssertTrue([body.minX, body.minY, body.width, body.height].allSatisfy(\.isFinite), "\(style): \(body)")
            var pixels = try overlay(word)
            XCTAssertTrue(pixels.has(isDark, in: CGRect(x: 200, y: 0, width: 1520, height: 400)), "\(style): the first line's letters are on the page")
            XCTAssertTrue(pixels.has(isDark, in: CGRect(x: 200, y: 680, width: 1520, height: 400)), "\(style): and the last line's")

            // One line that is allowed to be wider than the picture: it is cut off by the picture's edges.
            let wide = Bubble(text: "Wider than the picture", style: style, x: 0.5, y: 0.5, width: 20, size: 0.4, tailX: 0.5, tailY: 0.5)
            words = wordsRect(of: wide)
            body = BubbleLayout.bodyRect(of: wide, width: 1920, height: 1080)
            XCTAssertEqual(words.height, 0.4 * 1080, accuracy: 13, "\(style): one line")
            XCTAssertGreaterThan(words.width, 1920 * 1.5, "\(style): wider than the picture")
            XCTAssertTrue([body.minX, body.minY, body.width, body.height].allSatisfy(\.isFinite), "\(style): \(body)")
            XCTAssertLessThan(body.minX, 0, "\(style): the body's rectangle says how far it reaches past the left edge")
            XCTAssertGreaterThan(body.maxX, 1920, "\(style): and past the right")
            XCTAssertEqual(body.midX, 960, accuracy: 1)
            pixels = try overlay(wide)
            XCTAssertEqual([pixels.width, pixels.height], [1920, 1080])
            XCTAssertTrue(pixels.has(isDark, in: CGRect(x: 0, y: 340, width: 1920, height: 400)), "\(style): the part of the line that is in the picture is painted")
            if style != .plain {
                XCTAssertTrue(isWhite(pixels.at(2, 330)), "\(style): and the body goes on to the picture's left edge")
                XCTAssertTrue(isWhite(pixels.at(1917, 330)), "\(style): and its right edge")
            }
        }
        // A small picture with large letters, as in a GIF.
        let small = try XCTUnwrap(BubbleLayout.overlay(bubbles: BubbleStyle.allCases.map { Bubble(text: "Wider than the picture", style: $0, width: 3, size: 0.4) }, width: 96, height: 54))
        XCTAssertEqual([small.width, small.height], [96, 54])
    }

    func testUnknownKindAndTypefaceLoadAsSpeechAndStandard() throws {
        let newer = """
        {"id":"\(UUID().uuidString)","text":"Hello","style":"hologram","x":0.4,"y":0.3,"width":0.32,"size":0.055,"tailX":0.34,"tailY":0.46,"font":"wingdings","capitals":true}
        """
        let bubble = try JSONDecoder().decode(Bubble.self, from: Data(newer.utf8))
        XCTAssertEqual(bubble.style, .speech, "a kind this version does not know is read as a speech bubble")
        XCTAssertEqual(bubble.font, .standard, "and a typeface it does not know as the standard one")
        XCTAssertTrue(bubble.capitals)
        XCTAssertEqual(bubble.text, "Hello")
        XCTAssertEqual(try JSONDecoder().decode([BubbleStyle].self, from: Data(#"["box","thought","speech","no such kind"]"#.utf8)), [.box, .thought, .speech, .speech])
        XCTAssertEqual(try JSONDecoder().decode([BubbleFont].self, from: Data(#"["didot","standard","no such face"]"#.utf8)), [.didot, .standard, .standard])
        XCTAssertThrowsError(try JSONDecoder().decode([BubbleStyle].self, from: Data("[7]".utf8)), "a value that is no name at all is still an error")

        // The whole project loads, not only the bubble.
        let id = UUID()
        let scene = UUID()
        let panel = UUID()
        let file = """
        {"createdAt":"2026-12-22T21:01:32.414Z","formatVersion":5,"framesPerSecond":12,"height":1080,"id":"\(id.uuidString)",
         "scenes":[{"id":"\(scene.uuidString)","title":"Scene 1","hasBackground":true}],
         "panels":[{"id":"\(panel.uuidString)","sceneID":"\(scene.uuidString)","text":"A hill","stillDuration":2,"voiceEffect":"normal",
                    "frames":[{"id":"\(panel.uuidString)","hold":2}],"motion":"none","sounds":[],"cutouts":[],
                    "bubbles":[\(newer),{"id":"\(UUID().uuidString)","text":"Hm","style":"thought","x":0.6,"y":0.3,"width":0.32,"size":0.055,"tailX":0.5,"tailY":0.5,"font":"georgia"}]}],
         "showCaptions":false,"title":"Hill","updatedAt":"2026-12-22T21:01:46.814Z","width":1920}
        """
        try FileManager.default.createDirectory(at: store.directory(for: id), withIntermediateDirectories: true)
        try Data(file.utf8).write(to: store.projectFile(id))
        let project = try store.load(id)
        XCTAssertEqual(project.panels[0].bubbles.map(\.style), [.speech, .thought])
        XCTAssertEqual(project.panels[0].bubbles.map(\.font), [.standard, .georgia])
        XCTAssertTrue(project.scenes[0].hasBackground)
    }

    func testFileFromBeforeTheseKeysLoadsWithDefaultsAndTheNewKeysRoundTrip() throws {
        XCTAssertGreaterThanOrEqual(StoryProject.currentFormat, 6, "0.7.0 cannot read the new bubble kinds and would drop the other new keys, so sync and restore there must leave these files alone")
        var project = try projectFromBeforeTheNewKeys()
        XCTAssertEqual(project.formatVersion, StoryProject.currentFormat, "a format 5 file is the current format once loaded")
        XCTAssertEqual(project.scenes.map(\.hasBackground), [false], "a scene saved before backgrounds has none")
        let bubble = try XCTUnwrap(project.panels[0].bubbles.first)
        XCTAssertEqual(bubble.font, .standard)
        XCTAssertFalse(bubble.capitals)
        XCTAssertEqual(bubble.style, .speech)
        let cutout = try XCTUnwrap(project.panels[0].cutouts.first)
        XCTAssertNil(cutout.openWidth)
        XCTAssertNil(cutout.openHeight)
        XCTAssertEqual(bubble, Bubble(id: bubble.id, text: "Hello", style: .speech, x: 0.4, y: 0.3, width: 0.32, size: 0.055, tailX: 0.34, tailY: 0.46), "a new bubble has the same defaults")
        XCTAssertFalse(StoryScene(title: "New").hasBackground)

        let lettered = Bubble(text: "Meanwhile", style: .box, x: 0.3, y: 0.1, font: .baskerville, capitals: true)
        let talker = Cutout(name: "Keeper", width: 200, height: 40, talks: true, openWidth: 100, openHeight: 120)
        project.panels[0].bubbles = [bubble, lettered]
        project.panels[0].cutouts = [cutout, talker]
        project.scenes[0].hasBackground = true
        project = try store.save(project)
        let loaded = try store.load(project.id)
        XCTAssertEqual(loaded.panels, project.panels)
        XCTAssertEqual(loaded.scenes, project.scenes)
        XCTAssertEqual(loaded.panels[0].bubbles[1].text, "Meanwhile", "capitals do not change the stored text")

        let saved = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(contentsOf: store.projectFile(project.id))) as? [String: Any])
        let scenes = try XCTUnwrap(saved["scenes"] as? [[String: Any]])
        let panels = try XCTUnwrap(saved["panels"] as? [[String: Any]])
        let bubbles = try XCTUnwrap(panels[0]["bubbles"] as? [[String: Any]])
        let cutouts = try XCTUnwrap(panels[0]["cutouts"] as? [[String: Any]])
        XCTAssertEqual(scenes.map { $0["hasBackground"] as? Bool }, [true], "the key is `hasBackground`")
        XCTAssertEqual(bubbles.map { $0["style"] as? String }, ["speech", "box"])
        XCTAssertEqual(bubbles.map { $0["font"] as? String }, ["standard", "baskerville"], "the key is `font`")
        XCTAssertEqual(bubbles.map { $0["capitals"] as? Bool }, [false, true], "the key is `capitals`")
        XCTAssertEqual(cutouts.map { $0["openWidth"] as? Double }, [nil, 100], "the keys are `openWidth` and `openHeight`, left out when not set")
        XCTAssertEqual(cutouts.map { $0["openHeight"] as? Double }, [nil, 120])
    }

    // MARK: Typefaces

    func testEveryTypefaceHasALabelAGroupAndANameTheSystemKnows() {
        XCTAssertEqual(BubbleFont.allCases, [
            .standard,
            .chalkboard, .markerFelt, .noteworthy, .bradleyHand, .chalkduster,
            .baskerville, .palatino, .georgia, .timesNewRoman, .hoeflerText, .cochin, .didot, .iowanOldStyle, .charter,
            .americanTypewriter, .courier, .futura, .gillSans, .avenirNext, .arialRounded, .copperplate
        ])
        XCTAssertEqual(BubbleFont.allCases.map(\.label), [
            "Standard",
            "Chalkboard", "Marker Felt", "Noteworthy", "Bradley Hand", "Chalkduster",
            "Baskerville", "Palatino", "Georgia", "Times New Roman", "Hoefler Text", "Cochin", "Didot", "Iowan Old Style", "Charter",
            "American Typewriter", "Courier New", "Futura", "Gill Sans", "Avenir Next", "Arial Rounded", "Copperplate"
        ])
        XCTAssertEqual(BubbleFont.Group.allCases, [.standard, .comic, .book, .other])
        XCTAssertEqual(BubbleFont.Group.allCases.map(\.label), ["Standard", "Comic lettering", "Book faces", "Other"])
        XCTAssertEqual(BubbleFont.Group.allCases.map { group in BubbleFont.allCases.filter { $0.group == group }.count }, [1, 5, 9, 7])
        XCTAssertEqual(BubbleFont.allCases.filter { $0.group == .standard }, [.standard])
        XCTAssertEqual(BubbleFont.allCases.filter { $0.group == .comic }, [.chalkboard, .markerFelt, .noteworthy, .bradleyHand, .chalkduster])
        XCTAssertEqual(BubbleFont.allCases.filter { $0.group == .other }, [.americanTypewriter, .courier, .futura, .gillSans, .avenirNext, .arialRounded, .copperplate])
        XCTAssertEqual(Set(BubbleFont.allCases.map(\.label)).count, BubbleFont.allCases.count, "no two faces share a label")

        XCTAssertNil(BubbleFont.standard.fontName)
        let standard = CTFontCopyPostScriptName(BubbleLayout.font(.standard, size: 40)) as String
        for face in BubbleFont.allCases where face != .standard {
            guard let name = face.fontName else {
                XCTFail("\(face) has no name to ask CoreText for")
                continue
            }
            // CoreText hands back another face when it does not have the one asked for.
            let made = CTFontCopyPostScriptName(CTFontCreateWithName(name as CFString, 40, nil)) as String
            XCTAssertEqual(made, name, "\(face.label): this Mac has the face under that name")
            XCTAssertEqual(CTFontCopyPostScriptName(BubbleLayout.font(face, size: 40)) as String, name, "\(face.label): and bubbles are painted with it")
            XCTAssertNotEqual(name, standard)
        }
        XCTAssertEqual(Set(BubbleFont.allCases.compactMap(\.fontName)).count, BubbleFont.allCases.count - 1, "no two faces ask for the same name")
        XCTAssertEqual(CTFontCopyPostScriptName(BubbleLayout.font(named: "NoSuchFace-Regular", size: 40)) as String, standard, "a face the system does not have is painted in the standard one")
    }

    func testEveryTypefaceGivesItsOwnPixelsAtTheSameLineHeight() throws {
        let standard = Bubble(text: "Quick brown fox, 123", style: .plain, x: 0.5, y: 0.5, width: 0.9, size: 0.08)
        let usual = try overlay(standard)
        let high = 0.08 * 1080
        XCTAssertEqual(BubbleLayout.bodyRect(of: standard, width: 1920, height: 1080).height, high * 1.16, accuracy: 3)
        var book = standard
        book.font = .baskerville
        XCTAssertGreaterThan(usual.differences(from: try overlay(book)), 2_000, "a bubble in a book face is not painted as one in the standard face")

        var widths: Set<Int> = []
        for face in BubbleFont.allCases {
            var bubble = standard
            bubble.font = face
            let body = BubbleLayout.bodyRect(of: bubble, width: 1920, height: 1080)
            XCTAssertEqual(body.height, high * 1.16, accuracy: 3, "\(face.label): one line is `size` of the picture's height in every face, plus the white edge")
            XCTAssertEqual(body.midX, 960, accuracy: 1)
            widths.insert(Int(body.width))
            let pixels = try overlay(bubble)
            XCTAssertTrue(pixels.has(isDark, in: body), "\(face.label): the words are painted")
            XCTAssertFalse(pixels.has(isPainted, in: CGRect(x: 0, y: body.minY - high * 3, width: 1920, height: high * 2.7)), "\(face.label): and stay near their line")
            if face != .standard {
                XCTAssertGreaterThan(usual.differences(from: pixels, in: CGRect(x: 0, y: body.minY - high, width: 1920, height: high * 3)), 2_000, "\(face.label) does not look like the standard face")
            }
        }
        XCTAssertGreaterThan(widths.count, 15, "the body follows the chosen face: the same words are not equally wide in all of them")

        // Wrapping follows the face as well: the same words need more lines in a wide face than in a narrow one.
        var wide = Bubble(text: "She came back to the lighthouse before the storm", style: .speech, x: 0.5, y: 0.5, width: 0.32)
        wide.font = .chalkduster
        var narrow = wide
        narrow.font = .noteworthy
        XCTAssertGreaterThan(BubbleLayout.bodyRect(of: wide, width: 1920, height: 1080).height, BubbleLayout.bodyRect(of: narrow, width: 1920, height: 1080).height + line * 0.5)
    }

    func testCapitalsChangeThePixelsAndNotTheStoredText() throws {
        let typed = Bubble(text: "She came back", style: .speech, x: 0.5, y: 0.5, font: .chalkboard)
        var capitals = typed
        capitals.capitals = true
        XCTAssertEqual(capitals.text, "She came back", "the text stays as it was typed")
        XCTAssertGreaterThan(try overlay(typed).differences(from: try overlay(capitals)), 1_000, "capitals are painted differently")

        var upper = typed
        upper.text = "SHE CAME BACK"
        XCTAssertEqual(try overlay(capitals).differences(from: try overlay(upper)), 0, "exactly as the same words typed in capitals are")
        XCTAssertEqual(BubbleLayout.bodyRect(of: capitals, width: 1920, height: 1080), BubbleLayout.bodyRect(of: upper, width: 1920, height: 1080), "and the body is measured for the capitals")
        XCTAssertGreaterThan(BubbleLayout.bodyRect(of: capitals, width: 1920, height: 1080).width, BubbleLayout.bodyRect(of: typed, width: 1920, height: 1080).width, "which are wider than the small letters")

        let data = try JSONEncoder().encode(capitals)
        let back = try JSONDecoder().decode(Bubble.self, from: data)
        XCTAssertEqual(back, capitals)
        XCTAssertEqual(back.text, "She came back")
        var both = typed
        both.text = "ALREADY LOUD"
        both.capitals = true
        var once = both
        once.capitals = false
        XCTAssertEqual(try overlay(both).differences(from: try overlay(once)), 0, "capitals on capitals change nothing")
    }

    // MARK: The open picture's own shape

    func testOpenPictureOfATalkingCutoutKeepsItsOwnShape() async throws {
        // The closed mouth is a flat picture of 200 x 40 and the open one a square of 100 x 100.
        func panel(_ cutout: Cutout) -> Panel {
            var panel = Panel(voiceDuration: 1.5)
            panel.cutouts = [cutout]
            return panel
        }
        let own = Cutout(name: "Own shape", width: 200, height: 40, talks: true, openWidth: 100, openHeight: 100)
        let none = Cutout(name: "No size", width: 200, height: 40, talks: true)
        let half = Cutout(name: "Only a width", width: 200, height: 40, talks: true, openWidth: 100)
        let scaled = Cutout(name: "Scaled", x: 0.3, y: 0.6, width: 200, height: 40, scale: 1.5, flipped: true, talks: true, openWidth: 100, openHeight: 100)
        var project = StoryProject(title: "Shapes", width: 960, height: 540, panels: [panel(own), panel(none), panel(half), panel(scaled)])
        project = try store.save(project)
        for panel in project.panels {
            try writeColor(to: store.cutoutURL(project: project.id, cutout: panel.cutouts[0].id), blue, width: 200, height: 40)
            try writeColor(to: store.cutoutOpenURL(project: project.id, cutout: panel.cutouts[0].id), red, width: 100, height: 100)
            // Half a second of silence, then a tone to the end.
            try writePattern(to: store.voiceURL(project: project.id, panel: panel.id), parts: [(false, 0.5), (true, 1.0)])
        }

        let output = root.appendingPathComponent("shapes.mp4")
        try await VideoExporter().export(project: project, store: store, to: output)
        let asset = AVURLAsset(url: output)

        let closed = try await picture(of: asset, at: 0.25)
        var area = try XCTUnwrap(closed.bounds(of: isBlue), "the closed picture shows in the silence")
        XCTAssertEqual(area.width, 200, accuracy: 6)
        XCTAssertEqual(area.height, 40, accuracy: 6)
        XCTAssertNil(closed.bounds(of: isRed))

        // A project of 960 x 540 has one canvas unit to the pixel.
        let open = try await picture(of: asset, at: 1.0)
        area = try XCTUnwrap(open.bounds(of: isRed), "the open picture shows in the tone")
        XCTAssertEqual(area.width, 100, accuracy: 6, "at its own width, not stretched to the closed picture's 200")
        XCTAssertEqual(area.height, 100, accuracy: 6, "and its own height, not squeezed into 40")
        XCTAssertEqual(area.midX, 480, accuracy: 3, "centered where the closed picture was")
        XCTAssertEqual(area.midY, 270, accuracy: 3)
        XCTAssertNil(open.bounds(of: isBlue), "and the closed picture is not under it")

        for (start, what) in [(1.5, "without a size"), (3.0, "with only one of the two")] {
            let frame = try await picture(of: asset, at: start + 1.0)
            area = try XCTUnwrap(frame.bounds(of: isRed))
            XCTAssertEqual(area.width, 200, accuracy: 6, "\(what) the open picture takes the closed picture's size, as before")
            XCTAssertEqual(area.height, 40, accuracy: 6, what)
            XCTAssertEqual(area.midX, 480, accuracy: 3)
            XCTAssertEqual(area.midY, 270, accuracy: 3)
        }

        let large = try await picture(of: asset, at: 4.5 + 1.0)
        area = try XCTUnwrap(large.bounds(of: isRed))
        XCTAssertEqual(area.width, 150, accuracy: 6, "the cut-out's scale applies to the open picture's own size")
        XCTAssertEqual(area.height, 150, accuracy: 6)
        XCTAssertEqual(area.midX, 0.3 * 960, accuracy: 3, "at the cut-out's own place")
        XCTAssertEqual(area.midY, 0.6 * 540, accuracy: 3)
        let small = try await picture(of: asset, at: 4.5 + 0.25)
        area = try XCTUnwrap(small.bounds(of: isBlue))
        XCTAssertEqual(area.width, 300, accuracy: 6)
        XCTAssertEqual(area.height, 60, accuracy: 6)

        let still = Pixels(try StillExporter.image(project: project, store: store, panel: 0, frame: 0, caption: false))
        XCTAssertNil(still.bounds(of: isRed), "the still keeps showing the closed picture")
        XCTAssertEqual(try XCTUnwrap(still.bounds(of: isBlue)).width, 200, accuracy: 2)
    }

    // MARK: Scene background

    func testSceneBackgroundShowsUnderItsPanelsInTheVideoTheStillAndTheGIF() async throws {
        let shore = StoryScene(title: "Shore", hasBackground: true)
        let sea = StoryScene(title: "Sea")
        let missing = StoryScene(title: "No picture", hasBackground: true)
        let off = StoryScene(title: "Turned off")
        let drawn = Panel(sceneID: shore.id, stillDuration: 1)
        var photographed = Panel(sceneID: shore.id, stillDuration: 0.5)
        photographed.frames[0].photo = .picture
        var zoomed = Panel(sceneID: shore.id, stillDuration: 1)
        zoomed.motion = .zoomIn
        let elsewhere = Panel(sceneID: sea.id, stillDuration: 0.5)
        let bare = Panel(sceneID: missing.id, stillDuration: 0.5)
        let unused = Panel(sceneID: off.id, stillDuration: 0.5)
        var project = StoryProject(title: "Places", width: 960, height: 540, scenes: [shore, sea, missing, off], panels: [drawn, photographed, zoomed, elsewhere, bare, unused])
        project = try store.save(project)
        XCTAssertEqual(project.timeline.map(\.start), [0, 1, 1.5, 2.5, 3, 3.5])

        XCTAssertEqual(store.backgroundImageURL(project: project.id, scene: shore.id).path, store.directory(for: project.id).path + "/backgrounds/\(shore.id.uuidString).png")
        XCTAssertEqual(store.backgroundDrawingURL(project: project.id, scene: shore.id).path, store.directory(for: project.id).path + "/backgrounds/\(shore.id.uuidString).drawing")
        // Light blue with a green block in the middle and another on the left edge.
        try writeBackground(to: store.backgroundImageURL(project: project.id, scene: shore.id))
        // The picture is on disk for this scene, but its background is not turned on.
        try writeBackground(to: store.backgroundImageURL(project: project.id, scene: off.id))
        // Each drawing is a dark block that covers the right half of the background's middle block.
        for panel in [drawn, elsewhere, bare, unused] {
            try writeBlock(to: store.imageURL(project: project.id, panel: panel.id), x: 0.5...0.7, dark)
        }
        try writeColor(to: store.photoURL(project: project.id, frame: photographed.frames[0].id), yellow)

        func checkBackground(_ pixels: Pixels, _ what: String) {
            XCTAssertTrue(isLightBlue(pixels.at(x: 0.2, y: 0.2)), "\(what): the background fills the page: \(pixels.at(x: 0.2, y: 0.2))")
            XCTAssertTrue(isLightBlue(pixels.at(x: 0.95, y: 0.9)), "\(what): to its far corner")
            XCTAssertTrue(isGreen(pixels.at(x: 0.45, y: 0.5)), "\(what): with its block where the drawing leaves it in view: \(pixels.at(x: 0.45, y: 0.5))")
            XCTAssertTrue(isGreen(pixels.at(x: 0.03, y: 0.5)), "\(what): and its block on the left edge")
            XCTAssertTrue(isDark(pixels.at(x: 0.55, y: 0.5)), "\(what): the drawing is on top of the background's block: \(pixels.at(x: 0.55, y: 0.5))")
            XCTAssertTrue(isDark(pixels.at(x: 0.65, y: 0.5)), "\(what): and of its blue")
        }
        func checkNoBackground(_ pixels: Pixels, _ what: String) {
            XCTAssertTrue(isWhite(pixels.at(x: 0.2, y: 0.2)), "\(what): the page is white: \(pixels.at(x: 0.2, y: 0.2))")
            XCTAssertTrue(isWhite(pixels.at(x: 0.45, y: 0.5)), "\(what): with no block")
            XCTAssertTrue(isDark(pixels.at(x: 0.55, y: 0.5)), "\(what): and the drawing as before")
            XCTAssertFalse(pixels.has(isGreen, x: 0...1, y: 0...1), what)
        }

        let output = root.appendingPathComponent("places.mp4")
        try await VideoExporter().export(project: project, store: store, to: output)
        let asset = AVURLAsset(url: output)
        checkBackground(try await picture(of: asset, at: 0.5), "video")
        checkBackground(Pixels(try StillExporter.image(project: project, store: store, panel: 0, frame: 0, caption: false)), "still")

        let photo = try await picture(of: asset, at: 1.25)
        XCTAssertTrue(isYellow(photo.at(x: 0.2, y: 0.2)), "a photo that is part of the picture lies over the background")
        XCTAssertTrue(isYellow(photo.at(x: 0.45, y: 0.5)))
        XCTAssertFalse(photo.has(isGreen, x: 0...1, y: 0...1))

        let zoomStart = try await picture(of: asset, at: 1.53)
        XCTAssertTrue(isGreen(zoomStart.at(x: 0.03, y: 0.5)), "when the zoom starts the block on the edge is in view")
        let zoomEnd = try await picture(of: asset, at: 2.45)
        XCTAssertFalse(zoomEnd.has(isGreen, x: 0...0.3, y: 0.4...0.6), "a zoom moves the background with the picture: the block on the edge has left")
        XCTAssertTrue(isGreen(zoomEnd.at(x: 0.5, y: 0.5)), "and the middle block is larger")
        XCTAssertTrue(isGreen(zoomEnd.at(x: 0.39, y: 0.5)))
        XCTAssertTrue(isLightBlue(zoomEnd.at(x: 0.2, y: 0.2)))

        checkNoBackground(try await picture(of: asset, at: 2.75), "a panel of another scene")
        checkNoBackground(Pixels(try StillExporter.image(project: project, store: store, panel: 3, frame: 0, caption: false)), "the still of a panel of another scene")
        checkNoBackground(try await picture(of: asset, at: 3.25), "a scene whose background has no picture")
        checkNoBackground(Pixels(try StillExporter.image(project: project, store: store, panel: 4, frame: 0, caption: false)), "the still of a scene whose background has no picture")
        checkNoBackground(try await picture(of: asset, at: 3.75), "a scene whose background is turned off")

        // The previews play a part of the project and must show the same.
        let oneScene = project.onlyScene(shore.id)
        XCTAssertEqual(oneScene.scenes.map(\.hasBackground), [true])
        checkBackground(Pixels(try StillExporter.image(project: oneScene, store: store, panel: 0, frame: 0, caption: false)), "the still of a scene on its own")
        let onePanel = project.onlyPanel(drawn.id)
        XCTAssertEqual(onePanel.scenes.map(\.id), [shore.id])
        let preview = root.appendingPathComponent("preview.mp4")
        try await VideoExporter().export(project: onePanel, store: store, to: preview)
        checkBackground(try await picture(of: AVURLAsset(url: preview), at: 0.5), "the video of a panel on its own")
        checkNoBackground(Pixels(try StillExporter.image(project: project.onlyPanel(elsewhere.id), store: store, panel: 0, frame: 0, caption: false)), "a panel of another scene on its own")
        let scenePreview = root.appendingPathComponent("scene.mp4")
        try await VideoExporter().export(project: oneScene, store: store, to: scenePreview)
        checkBackground(try await picture(of: AVURLAsset(url: scenePreview), at: 0.5), "the video of a scene on its own")

        // The tall cut shows the middle 304 of 960 pixels: the middle block is in it, the one on the edge is not.
        let tallOutput = root.appendingPathComponent("tall.mp4")
        let made = try await VideoExporter(shape: .tall).export(project: onePanel, store: store, to: tallOutput)
        XCTAssertEqual([made.width, made.height], [304, 540])
        let tall = try await picture(of: AVURLAsset(url: tallOutput), at: 0.5)
        XCTAssertTrue(isLightBlue(tall.at(x: 0.5, y: 0.2)), "the tall cut keeps the background's middle column")
        XCTAssertTrue(isGreen(tall.at(x: 0.3, y: 0.5)), "with the middle block at its own size")
        XCTAssertTrue(isDark(tall.at(x: 0.7, y: 0.5)))
        XCTAssertFalse(tall.has(isGreen, x: 0...0.15, y: 0.4...0.6), "the block on the picture's left edge is cut away, not squeezed in")

        let gif = root.appendingPathComponent("place.gif")
        try await GIFExporter().export(project: onePanel, store: store, to: gif)
        let source = try XCTUnwrap(CGImageSourceCreateWithURL(gif as CFURL, nil))
        let first = Pixels(try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil)))
        XCTAssertTrue(isLightBlue(first.at(x: 0.2, y: 0.2)), "the GIF is made from the video, so the background is in it: \(first.at(x: 0.2, y: 0.2))")
        XCTAssertTrue(isGreen(first.at(x: 0.45, y: 0.5)))
        XCTAssertTrue(isDark(first.at(x: 0.6, y: 0.5)))
    }

    func testDeletingABackgroundRemovesBothFilesAndNothingElse() throws {
        let shore = StoryScene(title: "Shore", hasBackground: true)
        let sea = StoryScene(title: "Sea", hasBackground: true)
        var project = StoryProject(title: "Places", scenes: [shore, sea], panels: [Panel(sceneID: shore.id), Panel(sceneID: sea.id)])
        project = try store.save(project)
        var files: [URL] = []
        for scene in [shore, sea] {
            files += [store.backgroundDrawingURL(project: project.id, scene: scene.id), store.backgroundImageURL(project: project.id, scene: scene.id)]
        }
        files.append(store.imageURL(project: project.id, panel: project.panels[0].id))
        for (number, file) in files.enumerated() {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data([UInt8(number), 3]).write(to: file)
        }

        store.deleteBackgroundFiles(project: project.id, scene: shore.id)
        XCTAssertEqual(files.map { FileManager.default.fileExists(atPath: $0.path) }, [false, false, true, true, true], "the scene's drawing and picture are gone, the other scene's and the panel's stay")
        store.deleteBackgroundFiles(project: project.id, scene: shore.id)
        store.deleteBackgroundFiles(project: project.id, scene: UUID())
        XCTAssertEqual(files.map { FileManager.default.fileExists(atPath: $0.path) }, [false, false, true, true, true], "deleting what is not there does nothing")
        XCTAssertEqual(try Data(contentsOf: files[3]), Data([3, 3]))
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

        /// The rows and columns of a rectangle given in pixels from the top left, as far as they are in the picture.
        private func cells(of rect: CGRect) -> (rows: Range<Int>, columns: Range<Int>) {
            func range(_ from: CGFloat, _ length: CGFloat, _ limit: Int) -> Range<Int> {
                guard from.isFinite, length.isFinite, length > 0 else { return 0..<0 }
                let first = min(max(Int(from), 0), limit)
                let end = min(max(Int(from) + Int(length.rounded(.up)), first), limit)
                return first..<end
            }
            return (range(rect.minY, rect.height, height), range(rect.minX, rect.width, width))
        }

        /// True when a pixel of the rectangle, given in pixels from the top left, passes the test.
        func has(_ test: (Color) -> Bool, in rect: CGRect) -> Bool {
            let (rows, columns) = cells(of: rect)
            return bytes.withUnsafeBufferPointer { buffer -> Bool in
                guard let all = buffer.baseAddress else { return false }
                for row in rows {
                    var pixel = all + (row * width + columns.lowerBound) * 4
                    for _ in columns {
                        if test((Int(pixel[0]), Int(pixel[1]), Int(pixel[2]), Int(pixel[3]))) { return true }
                        pixel += 4
                    }
                }
                return false
            }
        }

        /// The same for a rectangle given in fractions of the width and height.
        func has(_ test: (Color) -> Bool, x: ClosedRange<Double>, y: ClosedRange<Double>) -> Bool {
            has(test, in: CGRect(x: x.lowerBound * Double(width), y: y.lowerBound * Double(height), width: (x.upperBound - x.lowerBound) * Double(width), height: (y.upperBound - y.lowerBound) * Double(height)))
        }

        /// The smallest rectangle, in pixels from the top left, that holds every pixel passing the test. nil when none does.
        func bounds(of test: (Color) -> Bool) -> CGRect? {
            var low = (x: Int.max, y: Int.max)
            var high = (x: Int.min, y: Int.min)
            for y in 0..<height {
                for x in 0..<width where test(at(Double(x), Double(y))) {
                    low = (min(low.x, x), min(low.y, y))
                    high = (max(high.x, x), max(high.y, y))
                }
            }
            guard high.x >= low.x else { return nil }
            return CGRect(x: low.x, y: low.y, width: high.x - low.x + 1, height: high.y - low.y + 1)
        }

        /// How many pixels differ from another picture of the same size by more than `tolerance` in a color or in
        /// alpha. With `in`, only the pixels of that rectangle (in pixels from the top left) are compared.
        func differences(from other: Pixels, in rect: CGRect? = nil, tolerance: Int = 0) -> Int {
            guard width == other.width, height == other.height else { return Int.max }
            let (rows, columns) = cells(of: rect ?? CGRect(x: 0, y: 0, width: width, height: height))
            return bytes.withUnsafeBufferPointer { mine -> Int in
                other.bytes.withUnsafeBufferPointer { theirs -> Int in
                    guard let a = mine.baseAddress, let b = theirs.baseAddress else { return 0 }
                    var count = 0
                    for row in rows {
                        var index = (row * width + columns.lowerBound) * 4
                        for _ in columns {
                            if abs(Int(a[index]) - Int(b[index])) > tolerance || abs(Int(a[index + 1]) - Int(b[index + 1])) > tolerance || abs(Int(a[index + 2]) - Int(b[index + 2])) > tolerance || abs(Int(a[index + 3]) - Int(b[index + 3])) > tolerance {
                                count += 1
                            }
                            index += 4
                        }
                    }
                    return count
                }
            }
        }

        /// The picture turned left to right.
        func mirrored() -> Pixels {
            var turned = [UInt8](repeating: 0, count: bytes.count)
            bytes.withUnsafeBufferPointer { from in
                turned.withUnsafeMutableBufferPointer { to in
                    guard let source = from.baseAddress, let target = to.baseAddress else { return }
                    for row in 0..<height {
                        for column in 0..<width {
                            let read = (row * width + column) * 4
                            let write = (row * width + width - 1 - column) * 4
                            target[write] = source[read]
                            target[write + 1] = source[read + 1]
                            target[write + 2] = source[read + 2]
                            target[write + 3] = source[read + 3]
                        }
                    }
                }
            }
            return Pixels(width: width, height: height, bytes: turned)
        }

        private init(width: Int, height: Int, bytes: [UInt8]) {
            self.width = width
            self.height = height
            self.bytes = bytes
        }
    }

    private let page = CGRect(x: 0, y: 0, width: 1920, height: 1080)
    /// One line of a bubble at its usual size on a page of 1920 x 1080.
    private let line = 0.055 * 1080
    private let red = (0.9, 0.1, 0.1)
    private let blue = (0.1, 0.1, 0.9)
    private let yellow = (0.9, 0.8, 0.2)
    private let dark = (0.1, 0.1, 0.1)
    private let lightBlue = (0.6, 0.8, 0.95)
    private let green = (0.1, 0.6, 0.2)

    private func isWhite(_ c: Color) -> Bool {
        c.a > 250 && c.r > 215 && c.g > 215 && c.b > 215
    }

    private func isDark(_ c: Color) -> Bool {
        c.a > 250 && c.r < 90 && c.g < 90 && c.b < 90
    }

    private func isClear(_ c: Color) -> Bool {
        c.a == 0
    }

    private func isPainted(_ c: Color) -> Bool {
        c.a > 0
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

    private func isLightBlue(_ c: Color) -> Bool {
        c.b > 210 && c.r > 110 && c.r < 195 && c.g > 170 && c.g < 235
    }

    private func isGreen(_ c: Color) -> Bool {
        c.g > 115 && c.r < 90 && c.b < 110
    }

    /// One bubble painted alone on a see-through page of 1920 x 1080.
    private func overlay(_ bubble: Bubble) throws -> Pixels {
        Pixels(try XCTUnwrap(BubbleLayout.overlay(bubbles: [bubble], width: 1920, height: 1080)))
    }

    /// Where a bubble's words are laid out on that page, in pixels from the top left.
    private func wordsRect(of bubble: Bubble) -> CGRect {
        let words = BubbleLayout.shape(of: bubble, in: page).words
        return CGRect(x: words.minX, y: page.height - words.maxY, width: words.width, height: words.height)
    }

    /// Checks that a band of white runs all round a bubble's words, a tenth of a line away from them and at least
    /// three pixels: no letter reaches out to it and no part of the outline reaches in.
    private func assertWhiteBand(around bubble: Bubble, in pixels: Pixels, _ what: String, file: StaticString = #filePath, line number: UInt = #line) {
        let words = wordsRect(of: bubble)
        let away = max(3, bubble.size * 1080 * 0.1)
        let ring = words.insetBy(dx: -away, dy: -away)
        let bands = [
            CGRect(x: ring.minX, y: ring.minY, width: ring.width, height: 2),
            CGRect(x: ring.minX, y: ring.maxY - 2, width: ring.width, height: 2),
            CGRect(x: ring.minX, y: ring.minY, width: 2, height: ring.height),
            CGRect(x: ring.maxX - 2, y: ring.minY, width: 2, height: ring.height)
        ]
        XCTAssertTrue(pixels.has(isDark, in: words), "\(what): the letters are where the words are laid out", file: file, line: number)
        for band in bands {
            XCTAssertFalse(pixels.has({ !self.isWhite($0) }, in: band), "\(what): the band around the words is white all the way at \(band)", file: file, line: number)
        }
    }

    /// The stretches of `true` in a list, as ranges of positions.
    private func runs(in list: [Bool]) -> [Range<Int>] {
        var found: [Range<Int>] = []
        var begun: Int?
        for (index, value) in list.enumerated() {
            if value {
                if begun == nil { begun = index }
            } else if let start = begun {
                found.append(start..<index)
                begun = nil
            }
        }
        if let start = begun {
            found.append(start..<list.count)
        }
        return found
    }

    /// The stretches of pixels that pass a test along one row, from one column to another.
    private func runs(of test: (Color) -> Bool, in pixels: Pixels, y: Double, from: Double, to: Double) -> [Range<Int>] {
        runs(in: (Int(from)..<Int(to)).map { test(pixels.at(Double($0), y)) })
    }

    /// The same along one column, from one row to another.
    private func runs(of test: (Color) -> Bool, in pixels: Pixels, x: Double, from: Double, to: Double) -> [Range<Int>] {
        runs(in: (Int(from)..<Int(to)).map { test(pixels.at(x, Double($0))) })
    }

    /// How many dark and how many white pixels a rectangle holds.
    private func count(in pixels: Pixels, _ rect: CGRect) -> (dark: Int, white: Int) {
        var found = (dark: 0, white: 0)
        for y in stride(from: rect.minY, to: rect.maxY, by: 1) {
            for x in stride(from: rect.minX, to: rect.maxX, by: 1) {
                let color = pixels.at(x, y)
                if isDark(color) { found.dark += 1 }
                if isWhite(color) { found.white += 1 }
            }
        }
        return found
    }

    /// The video's picture at a time, read back exactly at that time.
    private func picture(of asset: AVURLAsset, at seconds: Double) async throws -> Pixels {
        let generator = AVAssetImageGenerator(asset: asset)
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        return Pixels(try await generator.image(at: CMTime(seconds: seconds, preferredTimescale: 600)).image)
    }

    /// A project file as version 0.7.0 wrote it, before any of the keys tested here existed, saved to the store and
    /// loaded from it: one scene, one panel with a cut-out and a bubble.
    private func projectFromBeforeTheNewKeys() throws -> StoryProject {
        let id = UUID()
        let scene = UUID()
        let panel = UUID()
        let old = """
        {"createdAt":"2026-12-22T21:01:32.414Z","formatVersion":5,"framesPerSecond":12,"height":1080,"id":"\(id.uuidString)",
         "scenes":[{"id":"\(scene.uuidString)","title":"Scene 1"}],
         "panels":[{"id":"\(panel.uuidString)","sceneID":"\(scene.uuidString)","text":"A hill","stillDuration":2,"voiceEffect":"normal",
                    "frames":[{"id":"\(panel.uuidString)","hold":2}],"motion":"none","sounds":[],
                    "cutouts":[{"id":"\(UUID().uuidString)","name":"Boat","x":0.5,"y":0.5,"width":300,"height":200,"scale":1,"flipped":false}],
                    "bubbles":[{"id":"\(UUID().uuidString)","text":"Hello","style":"speech","x":0.4,"y":0.3,"width":0.32,"size":0.055,"tailX":0.34,"tailY":0.46}]}],
         "titleCard":{"enabled":false,"text":"","secondLine":"","seconds":3},"endCard":{"enabled":false,"text":"The end","secondLine":"","seconds":3},
         "showCaptions":false,"title":"Hill","updatedAt":"2026-12-22T21:01:46.814Z","width":1920}
        """
        try FileManager.default.createDirectory(at: store.directory(for: id), withIntermediateDirectories: true)
        try Data(old.utf8).write(to: store.projectFile(id))
        return try store.load(id)
    }

    /// A picture of one color.
    private func writeColor(to url: URL, _ color: (Double, Double, Double), width: Int = 400, height: Int = 300) throws {
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(red: color.0, green: color.1, blue: color.2, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        try write(try XCTUnwrap(context.makeImage()), to: url)
    }

    /// A see-through picture in the project's shape with one block of color between the given fractions of its
    /// width, across the middle fifth of its height.
    private func writeBlock(to url: URL, x: ClosedRange<Double>, _ color: (Double, Double, Double)) throws {
        let context = CGContext(data: nil, width: 480, height: 270, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(red: color.0, green: color.1, blue: color.2, alpha: 1))
        context.fill(CGRect(x: x.lowerBound * 480, y: 270 * 0.4, width: (x.upperBound - x.lowerBound) * 480, height: 270 * 0.2))
        try write(try XCTUnwrap(context.makeImage()), to: url)
    }

    /// A scene background in the project's shape: light blue all over, a green block from 0.4 to 0.6 of the width
    /// and another on the left edge up to 0.06, both across the middle fifth of the height.
    private func writeBackground(to url: URL) throws {
        let context = CGContext(data: nil, width: 480, height: 270, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(red: lightBlue.0, green: lightBlue.1, blue: lightBlue.2, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 480, height: 270))
        context.setFillColor(CGColor(red: green.0, green: green.1, blue: green.2, alpha: 1))
        context.fill(CGRect(x: 0.4 * 480, y: 270 * 0.4, width: 0.2 * 480, height: 270 * 0.2))
        context.fill(CGRect(x: 0, y: 270 * 0.4, width: 0.06 * 480, height: 270 * 0.2))
        try write(try XCTUnwrap(context.makeImage()), to: url)
    }

    private func write(_ image: CGImage, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let type = url.pathExtension == "jpg" ? "public.jpeg" : "public.png"
        let destination = try XCTUnwrap(CGImageDestinationCreateWithURL(url as CFURL, type as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
    }

    /// A recording made of stretches of tone (true) and silence (false).
    private func writePattern(to url: URL, parts: [(Bool, Double)]) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let sampleRate = 44_100.0
        let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1)!
        let total = AVAudioFrameCount(parts.reduce(0) { $0 + $1.1 } * sampleRate)
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: total)!
        buffer.frameLength = total
        let samples = buffer.floatChannelData![0]
        var position = 0
        for (sound, seconds) in parts {
            let count = Int(seconds * sampleRate)
            for index in 0..<count where position + index < Int(total) {
                samples[position + index] = sound ? Float(sin(2 * Double.pi * 330 * Double(index) / sampleRate) * 0.4) : 0
            }
            position += count
        }
        let settings: [String: Any] = [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: sampleRate, AVNumberOfChannelsKey: 1]
        let file = try AVAudioFile(forWriting: url, settings: settings, commonFormat: .pcmFormatFloat32, interleaved: false)
        try file.write(from: buffer)
    }
}
