import CoreGraphics
import XCTest
@testable import DrawStoryCore

final class BubbleTiltTests: XCTestCase {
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

    // MARK: The stored value

    func testFileWithoutTiltLoadsUprightAndATiltRoundTrips() throws {
        XCTAssertGreaterThanOrEqual(StoryProject.currentFormat, 6, "the tilt came in with format 6")
        let id = UUID()
        let scene = UUID()
        let panel = UUID()
        let old = """
        {"createdAt":"2026-12-22T21:01:32.414Z","formatVersion":6,"framesPerSecond":12,"height":1080,"id":"\(id.uuidString)",
         "scenes":[{"id":"\(scene.uuidString)","title":"Scene 1"}],
         "panels":[{"id":"\(panel.uuidString)","sceneID":"\(scene.uuidString)","text":"A hill","stillDuration":2,"voiceEffect":"normal",
                    "frames":[{"id":"\(panel.uuidString)","hold":2}],"motion":"none","sounds":[],"cutouts":[],
                    "bubbles":[{"id":"\(UUID().uuidString)","text":"Hello","style":"shout","x":0.4,"y":0.3,"width":0.32,"size":0.055,"tailX":0.34,"tailY":0.46,
                                "start":0,"font":"baskerville","capitals":true,"flipped":true,"bodyWidth":1.5,"bodyHeight":2}]}],
         "titleCard":{"enabled":false,"text":"","secondLine":"","seconds":3},"endCard":{"enabled":false,"text":"The end","secondLine":"","seconds":3},
         "showCaptions":false,"title":"Hill","updatedAt":"2026-12-22T21:01:46.814Z","width":1920}
        """
        try FileManager.default.createDirectory(at: store.directory(for: id), withIntermediateDirectories: true)
        try Data(old.utf8).write(to: store.projectFile(id))
        var project = try store.load(id)
        let upright = try XCTUnwrap(project.panels[0].bubbles.first)
        XCTAssertEqual(upright.tilt, 0, "a bubble saved before tilting is upright")
        XCTAssertTrue(upright.flipped, "and keeps what the file does say")
        XCTAssertEqual([upright.bodyWidth, upright.bodyHeight], [1.5, 2])
        XCTAssertEqual(Bubble().tilt, 0, "a new bubble is upright")

        let tilted = Bubble(text: "Hm", style: .thought, x: 0.3, y: 0.3, flipped: true, tilt: -17.5)
        XCTAssertEqual(tilted.tilt, -17.5)
        project.panels[0].bubbles = [upright, tilted]
        project = try store.save(project)
        XCTAssertEqual(project.formatVersion, StoryProject.currentFormat)
        XCTAssertEqual(try store.load(id).panels[0].bubbles, [upright, tilted], "a tilt comes back as it was written")
        let saved = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(contentsOf: store.projectFile(id))) as? [String: Any])
        let panels = try XCTUnwrap(saved["panels"] as? [[String: Any]])
        let bubbles = try XCTUnwrap(panels[0]["bubbles"] as? [[String: Any]])
        XCTAssertEqual(bubbles.map { $0["tilt"] as? Double }, [0, -17.5], "the key is `tilt`, in degrees")

        // What is stored is what was set, also outside what the app offers.
        var outside = tilted
        outside.tilt = 1234.5
        XCTAssertEqual(try JSONDecoder().decode(Bubble.self, from: JSONEncoder().encode(outside)), outside)
        XCTAssertNotEqual(outside, tilted, "two bubbles that differ only in their tilt are not equal")
    }

    // MARK: Upright

    func testTiltOfZeroPaintsTheSamePixelsAsABubbleWithoutTheKey() throws {
        for style in BubbleStyle.allCases {
            for flipped in [false, true] {
                let what = "\(style) flipped \(flipped)"
                let zero = Bubble(text: "She came back", style: style, x: 0.5, y: 0.4, tailX: 0.2, tailY: 0.9, flipped: flipped, bodyWidth: 1.5, tilt: 0)
                let keyless = try withoutTiltKey(zero)
                XCTAssertEqual(keyless, zero, "\(what): the file without the key is the same bubble")
                let body = BubbleLayout.bodyRect(of: zero, width: 1920, height: 1080)
                let before = try overlay(keyless)
                XCTAssertTrue(before.has(isDark, in: body), "\(what): there is something to compare")
                XCTAssertEqual(try overlay(zero).differences(from: before), 0, "\(what): a tilt of 0 changes no pixel")

                let measured = BubbleLayout.shape(of: zero, in: page)
                XCTAssertEqual(measured.turn, 0, "\(what): an upright bubble is not turned")
                XCTAssertEqual(measured.tail, CGPoint(x: 0.2 * 1920, y: (1 - 0.9) * 1080), "\(what): and its tail point is the stored one to the last bit")

                // Whole turns and values that are no angle are painted the upright way too.
                for same in [-0.0, 360, -720, Double.nan, Double.infinity, -Double.infinity] {
                    var turned = zero
                    turned.tilt = same
                    XCTAssertEqual(BubbleLayout.shape(of: turned, in: page).turn, 0, "\(what): \(same) is not turned")
                }
                for same in [360, Double.nan] {
                    var turned = zero
                    turned.tilt = same
                    XCTAssertEqual(try overlay(turned).differences(from: before), 0, "\(what): \(same) paints as 0 does")
                }
                var leaning = zero
                leaning.tilt = 20
                XCTAssertGreaterThan(try overlay(leaning).differences(from: before, in: body, tolerance: 40), 1_000, "\(what): while a real tilt shows")
                XCTAssertEqual(BubbleLayout.bodyRect(of: leaning, width: 1920, height: 1080), body, "\(what): the body's rectangle is the upright one at any tilt")
            }
        }
    }

    func testUprightBubbleAfterATiltedOneIsPaintedAsOnItsOwn() throws {
        for style in BubbleStyle.allCases {
            let tilted = Bubble(text: "Hello", style: style, x: 0.25, y: 0.3, tailX: 0.1, tailY: 0.8, tilt: 35)
            let upright = Bubble(text: "She came back", style: style, x: 0.75, y: 0.3, tailX: 0.9, tailY: 0.8)
            let both = Pixels(try XCTUnwrap(BubbleLayout.overlay(bubbles: [tilted, upright], width: 1920, height: 1080)))
            let right = CGRect(x: 960, y: 0, width: 960, height: 1080)
            XCTAssertTrue(both.has(isPainted, in: right))
            XCTAssertEqual(both.differences(from: try overlay(upright), in: right), 0, "\(style): the turn ends with the bubble it belongs to")
            XCTAssertEqual(both.differences(from: try overlay(tilted), in: CGRect(x: 0, y: 0, width: 960, height: 1080)), 0, "\(style)")
        }
    }

    // MARK: Which way it turns

    func testPositiveTiltLowersTheRightEndAndNegativeTiltTheLeftEnd() throws {
        let upright = Bubble(text: "Meanwhile", style: .box, x: 0.5, y: 0.5, bodyWidth: 3)
        let body = BubbleLayout.bodyRect(of: upright, width: 1920, height: 1080)
        XCTAssertGreaterThan(body.width, body.height * 5, "the box is wide")
        let reach = body.width * 0.3
        XCTAssertEqual(try lean(of: try overlay(upright), about: body.midX, reach: reach, strip: 20), 0, accuracy: 1, "upright, both ends are level")

        for tilt in [20.0, -20.0] {
            var box = upright
            box.tilt = tilt
            XCTAssertEqual(BubbleLayout.bodyRect(of: box, width: 1920, height: 1080), body, "\(tilt): the body's rectangle stays the upright one")
            let pixels = try overlay(box)
            let left = try XCTUnwrap(pixels.bounds(of: isPainted, in: CGRect(x: body.midX - reach - 10, y: 0, width: 20, height: 1080)))
            let right = try XCTUnwrap(pixels.bounds(of: isPainted, in: CGRect(x: body.midX + reach - 10, y: 0, width: 20, height: 1080)))
            if tilt > 0 {
                XCTAssertGreaterThan(right.maxY, left.maxY + line, "\(tilt): the ink reaches lower on the right than on the left")
                XCTAssertGreaterThan(right.minY, left.minY + line, "\(tilt): and starts lower there")
            } else {
                XCTAssertGreaterThan(left.maxY, right.maxY + line, "\(tilt): the ink reaches lower on the left than on the right")
                XCTAssertGreaterThan(left.minY, right.minY + line, "\(tilt): and starts lower there")
            }
            // Two columns `reach` either side of the center of a box turned by 20 degrees differ by this much in height.
            let drop = 2 * reach * tan(tilt * .pi / 180)
            XCTAssertEqual(right.midY - left.midY, drop, accuracy: 3, "\(tilt): the turn is the tilt in degrees")
            let all = try XCTUnwrap(pixels.bounds(of: isPainted))
            XCTAssertEqual(all.midX, body.midX, accuracy: 1.5, "\(tilt): it turns about the center of its body")
            XCTAssertEqual(all.midY, body.midY, accuracy: 1.5, "\(tilt)")
        }

        // The words turn too: plain text is nothing but its letters.
        let words = Bubble(text: "Meanwhile on the hill", style: .plain, x: 0.5, y: 0.5, width: 0.8)
        let block = BubbleLayout.bodyRect(of: words, width: 1920, height: 1080)
        XCTAssertGreaterThan(block.width, block.height * 5, "the words are on one line")
        XCTAssertEqual(try lean(of: try overlay(words), about: block.midX, reach: block.width * 0.3, strip: 60), 0, accuracy: line * 0.5)
        for tilt in [20.0, -20.0] {
            var turned = words
            turned.tilt = tilt
            let drop = try lean(of: try overlay(turned), about: block.midX, reach: block.width * 0.3, strip: 60)
            XCTAssertGreaterThan(tilt > 0 ? drop : -drop, line, "\(tilt): the line of words runs downhill toward the lower end")
        }
    }

    func testQuarterTurnMakesAWideBubbleTall() throws {
        for style in [BubbleStyle.box, .speech, .plain] {
            // The tail point is inside the body, so the body is all there is.
            let wide = Bubble(text: "Meanwhile", style: style, x: 0.5, y: 0.5, tailX: 0.5, tailY: 0.5, bodyWidth: 2)
            let flat = try XCTUnwrap(try overlay(wide).bounds(of: isPainted))
            XCTAssertGreaterThan(flat.width, flat.height * 2, "\(style): upright it is wider than tall")
            for tilt in [90.0, -90.0] {
                var turned = wide
                turned.tilt = tilt
                let tall = try XCTUnwrap(try overlay(turned).bounds(of: isPainted))
                XCTAssertGreaterThan(tall.height, tall.width * 2, "\(style) at \(tilt): a quarter turn makes it taller than wide")
                XCTAssertEqual(tall.height, flat.width, accuracy: 2, "\(style) at \(tilt): its length is now its height")
                XCTAssertEqual(tall.width, flat.height, accuracy: 2, "\(style) at \(tilt)")
                XCTAssertEqual(tall.midX, flat.midX, accuracy: 1.5, "\(style) at \(tilt): around the same middle")
                XCTAssertEqual(tall.midY, flat.midY, accuracy: 1.5, "\(style) at \(tilt)")
            }
        }
    }

    // MARK: Tails

    func testTailOfATiltedBubbleStillEndsOnItsPoint() throws {
        for style in [BubbleStyle.speech, .shout] {
            for flipped in [false, true] {
                let bubble = Bubble(text: "She came back", style: style, x: 0.55, y: 0.3, tailX: 0.2, tailY: 0.9, flipped: flipped, tilt: 25)
                let what = "\(style) flipped \(flipped)"
                let pixels = try overlay(bubble)
                let body = BubbleLayout.bodyRect(of: bubble, width: 1920, height: 1080)
                let center = CGPoint(x: body.midX, y: body.midY)
                let point = CGPoint(x: 0.2 * 1920, y: 0.9 * 1080)
                let length = hypot(point.x - center.x, point.y - center.y)
                XCTAssertGreaterThan(length, body.width, "\(what): the point is far from the body")

                XCTAssertTrue(pixels.has(isPainted, in: square(around: point, 4)), "\(what): the tail reaches the stored point")
                let past = CGPoint(x: point.x + (point.x - center.x) / length * 14, y: point.y + (point.y - center.y) / length * 14)
                XCTAssertFalse(pixels.has(isPainted, in: square(around: past, 4)), "\(what): and does not pass it")
                // Built upright and turned with the body, the tail would end a long way round from its point.
                XCTAssertFalse(pixels.has(isPainted, in: square(around: turned(point, about: center, by: 25), 12)), "\(what): the tail is not turned away from its point")
                XCTAssertFalse(pixels.has(isPainted, in: square(around: turned(point, about: center, by: -25), 12)), "\(what): in either direction")

                var gaps = 0
                for step in stride(from: 0, to: length - 4, by: 2) {
                    let place = CGPoint(x: center.x + (point.x - center.x) * step / length, y: center.y + (point.y - center.y) * step / length)
                    if !isPainted(pixels.at(place.x, place.y)) { gaps += 1 }
                }
                XCTAssertEqual(gaps, 0, "\(what): the tail runs from the turned body to the point without a gap")

                // The body leans the way the tilt says, flipped or not.
                var alone = bubble
                alone.text = ""
                alone.tailX = alone.x
                alone.tailY = alone.y
                alone.bodyWidth = 4
                let wide = BubbleLayout.bodyRect(of: alone, width: 1920, height: 1080)
                let reach = wide.width * 0.3
                XCTAssertEqual(try lean(of: try overlay(alone), about: wide.midX, reach: reach, strip: 20), 2 * reach * tan(25 * .pi / 180), accuracy: line * 0.5, "\(what): clockwise for a tilt over 0")
            }
        }
    }

    func testThoughtCirclesOfATiltedCloudLeadToItsPoint() throws {
        for (tilt, flipped) in [(-30.0, false), (40.0, true)] {
            let thought = Bubble(text: "Hm, where", style: .thought, x: 0.4, y: 0.3, tailX: 0.75, tailY: 0.85, flipped: flipped, tilt: tilt)
            let pixels = try overlay(thought)
            let body = BubbleLayout.bodyRect(of: thought, width: 1920, height: 1080)
            let center = CGPoint(x: body.midX, y: body.midY)
            let point = CGPoint(x: 0.75 * 1920, y: 0.85 * 1080)
            let length = hypot(point.x - center.x, point.y - center.y)
            XCTAssertTrue(pixels.has(isPainted, in: square(around: point, 4)), "\(tilt): the smallest circle touches the stored point")

            // Walking from the body's center to the point and a little past it, one pixel at a time. What lies in
            // the turned body's rectangle is the cloud, and is left out. The rectangle is taken two pixels larger:
            // a turned edge is soft and reaches a little past where it is measured.
            let cloud = body.insetBy(dx: -2, dy: -2)
            var painted: [Bool] = []
            for step in 0..<Int(length * 1.1) {
                let part = Double(step) / length
                let place = CGPoint(x: center.x + (point.x - center.x) * part, y: center.y + (point.y - center.y) * part)
                painted.append(!cloud.contains(turned(place, about: center, by: -tilt)) && isPainted(pixels.at(place.x, place.y)))
            }
            let circles = runs(in: painted)
            XCTAssertEqual(circles.count, 3, "\(tilt): three circles lie on the line from the turned cloud to the point")
            guard circles.count == 3 else { continue }
            XCTAssertGreaterThan(circles[0].count, circles[1].count + 4, "\(tilt): each smaller than the one before")
            XCTAssertGreaterThan(circles[1].count, circles[2].count + 4, "\(tilt)")
            XCTAssertEqual(Double(circles[2].upperBound), length, accuracy: 3, "\(tilt): the smallest touches the point and does not pass it")
            XCTAssertFalse(pixels.has(isPainted, in: square(around: turned(point, about: center, by: tilt), 12)), "\(tilt): the circles are not turned away from the point")
        }
    }

    // MARK: Flipped

    func testFlippedAndTiltedOutlineIsTheMirrorImageOfTheUsualOneTiltedTheOtherWay() throws {
        for style in [BubbleStyle.shout, .thought, .whisper] {
            // Without words and with the tail point inside the body, a bubble is its outline and nothing else.
            let usual = Bubble(text: "", style: style, x: 0.5, y: 0.5, tailX: 0.5, tailY: 0.5, bodyWidth: 2.5, bodyHeight: 1.5, tilt: -20)
            var flipped = usual
            flipped.flipped = true
            flipped.tilt = 20
            let body = BubbleLayout.bodyRect(of: usual, width: 1920, height: 1080)
            XCTAssertEqual(body.midX, 960, accuracy: 0.5, "\(style): the body's middle is the page's, so the page mirrors about it")
            let painted = try overlay(usual)
            let mirrored = try overlay(flipped)
            // However it is turned, the body stays within half its diagonal of its center.
            let around = square(around: CGPoint(x: body.midX, y: body.midY), hypot(body.width, body.height) / 2 + 4)
            XCTAssertTrue(mirrored.has(isPainted, in: around))
            XCTAssertEqual(try XCTUnwrap(mirrored.bounds(of: isPainted)).intersection(around), try XCTUnwrap(mirrored.bounds(of: isPainted)), "\(style): nothing is painted further out")
            // Mirroring first and turning clockwise after is the mirror image of turning the other way.
            XCTAssertEqual(painted.mirrored().differences(from: mirrored, in: around, tolerance: 12), 0, "\(style): a flipped bubble turns clockwise for a tilt over 0, as the usual one does")
            var same = usual
            same.tilt = 20
            XCTAssertGreaterThan(try overlay(same).differences(from: mirrored, in: around, tolerance: 40), 150, "\(style): and flipping still shows when it is tilted")
        }
    }

    // MARK: Any value

    func testEveryKindPaintsAtAnyTilt() throws {
        for style in BubbleStyle.allCases {
            for flipped in [false, true] {
                let bubble = Bubble(text: "She came back", style: style, x: 0.5, y: 0.5, tailX: 0.2, tailY: 0.9, flipped: flipped)
                let body = BubbleLayout.bodyRect(of: bubble, width: 1920, height: 1080)
                // However it is turned, the body stays within half its diagonal of its center.
                let around = square(around: CGPoint(x: body.midX, y: body.midY), hypot(body.width, body.height) / 2)
                for tilt in [-45.0, 0, 45, 1234.5, -1e9, 1e300, .greatestFiniteMagnitude] {
                    var turned = bubble
                    turned.tilt = tilt
                    let pixels = try overlay(turned)
                    XCTAssertTrue(pixels.has(isDark, in: around), "\(style) at \(tilt): the words are painted")
                    XCTAssertNotNil(BubbleLayout.overlay(bubbles: [turned], width: 1, height: 1), "\(style) at \(tilt): also on the smallest picture")
                }
                var wild = bubble
                wild.tilt = 1234.5
                var plain = bubble
                plain.tilt = 1234.5 - 3 * 360
                XCTAssertEqual(try overlay(wild).differences(from: try overlay(plain)), 0, "\(style): whole turns do not count, so 1234.5 is 154.5")
            }
        }
    }

    func testTiltedBubblesAreTheSameInTheStillAsInTheOverlay() throws {
        var panel = Panel()
        panel.bubbles = [
            Bubble(text: "She came back to the lighthouse.", style: .speech, x: 0.35, y: 0.3, tailX: 0.2, tailY: 0.8, tilt: 15),
            Bubble(text: "Later that day", style: .plain, x: 0.7, y: 0.75, size: 0.09, tilt: -30),
            Bubble(text: "Hm", style: .thought, x: 0.75, y: 0.25, tailX: 0.9, tailY: 0.6, flipped: true, tilt: 40)
        ]
        var project = StoryProject(title: "Same", width: 960, height: 540, panels: [panel])
        project = try store.save(project)

        let still = Pixels(try StillExporter.image(project: project, store: store, panel: 0, frame: 0, caption: false))
        let overlay = Pixels(try XCTUnwrap(BubbleLayout.overlay(bubbles: panel.bubbles, width: 960, height: 540)))
        XCTAssertEqual([still.width, still.height], [overlay.width, overlay.height])
        var painted = 0
        var different = 0
        for y in 0..<540 {
            for x in 0..<960 {
                let over = overlay.at(Double(x), Double(y))
                let page = still.at(Double(x), Double(y))
                if over.a > 0 { painted += 1 }
                // The overlay's colors are stored multiplied by its alpha, so laying it over a white page adds what is left of 255.
                let rest = 255 - over.a
                if abs(over.r + rest - page.r) > 2 || abs(over.g + rest - page.g) > 2 || abs(over.b + rest - page.b) > 2 { different += 1 }
            }
        }
        XCTAssertGreaterThan(painted, 20_000, "the bubbles are in the overlay")
        XCTAssertEqual(different, 0, "the overlay over a white page is the still picture, tilts included")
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

        /// The smallest rectangle, in pixels from the top left, that holds every pixel passing the test. With `in`,
        /// only the pixels of that rectangle are looked at. nil when none passes.
        func bounds(of test: (Color) -> Bool, in rect: CGRect? = nil) -> CGRect? {
            let (rows, columns) = cells(of: rect ?? CGRect(x: 0, y: 0, width: width, height: height))
            var low = (x: Int.max, y: Int.max)
            var high = (x: Int.min, y: Int.min)
            bytes.withUnsafeBufferPointer { buffer in
                guard let all = buffer.baseAddress else { return }
                for row in rows {
                    var pixel = all + (row * width + columns.lowerBound) * 4
                    for column in columns {
                        if test((Int(pixel[0]), Int(pixel[1]), Int(pixel[2]), Int(pixel[3]))) {
                            low = (min(low.x, column), min(low.y, row))
                            high = (max(high.x, column), max(high.y, row))
                        }
                        pixel += 4
                    }
                }
            }
            guard high.x >= low.x else { return nil }
            return CGRect(x: low.x, y: low.y, width: high.x - low.x + 1, height: high.y - low.y + 1)
        }

        /// How many pixels differ from another picture of the same size by more than `tolerance` in a color or in
        /// alpha. With `in`, only the pixels of that rectangle (in pixels from the top left) are compared.
        func differences(from other: Pixels, in rect: CGRect? = nil, tolerance: Int = 0) -> Int {
            guard width == other.width, height == other.height else { return Int.max }
            // Whole pages that should be equal are compared many times here, and counting pixel by pixel is slow
            // in a test build. Equal pages are found in one pass over the bytes.
            if bytes == other.bytes { return 0 }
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

    private func isDark(_ c: Color) -> Bool {
        c.a > 250 && c.r < 90 && c.g < 90 && c.b < 90
    }

    private func isPainted(_ c: Color) -> Bool {
        c.a > 0
    }

    /// One bubble painted alone on a see-through page of 1920 x 1080.
    private func overlay(_ bubble: Bubble) throws -> Pixels {
        Pixels(try XCTUnwrap(BubbleLayout.overlay(bubbles: [bubble], width: 1920, height: 1080)))
    }

    /// A bubble as a file from before bubbles could tilt has it: written out, the key taken away, and read again.
    private func withoutTiltKey(_ bubble: Bubble) throws -> Bubble {
        var keys = try XCTUnwrap(try JSONSerialization.jsonObject(with: JSONEncoder().encode(bubble)) as? [String: Any])
        XCTAssertNotNil(keys.removeValue(forKey: "tilt"), "a bubble is written with its tilt")
        return try JSONDecoder().decode(Bubble.self, from: JSONSerialization.data(withJSONObject: keys))
    }

    /// A point of the picture turned about `center` by `degrees`, clockwise as the picture is seen. Both points are
    /// in pixels from the top left, where y grows downward.
    private func turned(_ point: CGPoint, about center: CGPoint, by degrees: Double) -> CGPoint {
        let angle = degrees * .pi / 180
        let dx = point.x - center.x
        let dy = point.y - center.y
        return CGPoint(x: center.x + dx * cos(angle) - dy * sin(angle), y: center.y + dx * sin(angle) + dy * cos(angle))
    }

    /// The square that reaches `reach` pixels from a point to every side.
    private func square(around point: CGPoint, _ reach: CGFloat) -> CGRect {
        CGRect(x: point.x - reach, y: point.y - reach, width: reach * 2, height: reach * 2)
    }

    /// How much lower on the picture the ink sits `reach` pixels right of the column `middle` than `reach` pixels
    /// left of it, measured between the middles of what is painted in two upright strips `strip` pixels wide.
    /// More than 0 when the right side hangs lower.
    private func lean(of pixels: Pixels, about middle: CGFloat, reach: CGFloat, strip: CGFloat) throws -> CGFloat {
        let left = try XCTUnwrap(pixels.bounds(of: isPainted, in: CGRect(x: middle - reach - strip / 2, y: 0, width: strip, height: CGFloat(pixels.height))))
        let right = try XCTUnwrap(pixels.bounds(of: isPainted, in: CGRect(x: middle + reach - strip / 2, y: 0, width: strip, height: CGFloat(pixels.height))))
        return right.midY - left.midY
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
}
