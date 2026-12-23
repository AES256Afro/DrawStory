import CoreGraphics
import XCTest
@testable import DrawStoryCore

final class BubbleColorTests: XCTestCase {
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

    func testColorsAreListedInOrderWithTheirLabels() {
        XCTAssertEqual(BubbleColor.allCases, [.paper, .yellow, .night, .clear])
        XCTAssertEqual(BubbleColor.allCases.map(\.label), ["White", "Yellow", "Dark", "No fill"])
        XCTAssertEqual(BubbleColor.allCases.map(\.rawValue), ["paper", "yellow", "night", "clear"])
        XCTAssertEqual(Bubble().color, .paper, "a new bubble is white, as every bubble was")
    }

    func testFileWithoutAColorAndFileWithAnUnknownOneLoadAsPaper() throws {
        XCTAssertGreaterThanOrEqual(StoryProject.currentFormat, 6, "the color came in with format 6")
        let rest = #""text":"Hello","style":"shout","x":0.4,"y":0.3,"width":0.32,"size":0.055,"tailX":0.34,"tailY":0.46,"start":0,"font":"baskerville","capitals":true,"flipped":true,"bodyWidth":1.5,"bodyHeight":2,"tilt":12"#
        func file(_ color: String) -> String {
            "{\"id\":\"\(UUID().uuidString)\",\(rest)\(color)}"
        }
        let keyless = try JSONDecoder().decode(Bubble.self, from: Data(file("").utf8))
        XCTAssertEqual(keyless.color, .paper, "a bubble saved before bubbles had colors is white")
        XCTAssertTrue(keyless.flipped, "and keeps what the file does say")
        XCTAssertEqual(keyless.tilt, 12)

        let newer = try JSONDecoder().decode(Bubble.self, from: Data(file(#","color":"neon""#).utf8))
        XCTAssertEqual(newer.color, .paper, "a color this version does not know is read as white")
        XCTAssertEqual(newer.style, .shout, "and the rest of the bubble is read as it is")
        XCTAssertEqual(newer.font, .baskerville)
        XCTAssertEqual([newer.bodyWidth, newer.bodyHeight, newer.tilt], [1.5, 2, 12])
        XCTAssertEqual(try JSONDecoder().decode([BubbleColor].self, from: Data(#"["night","clear","yellow","paper","no such color"]"#.utf8)), [.night, .clear, .yellow, .paper, .paper])
        XCTAssertThrowsError(try JSONDecoder().decode([BubbleColor].self, from: Data("[7]".utf8)), "a value that is no name at all is still an error")

        // The whole project loads, not only the bubble.
        let id = UUID()
        let scene = UUID()
        let panel = UUID()
        let project = """
        {"createdAt":"2026-12-22T21:01:32.414Z","formatVersion":6,"framesPerSecond":12,"height":1080,"id":"\(id.uuidString)",
         "scenes":[{"id":"\(scene.uuidString)","title":"Scene 1"}],
         "panels":[{"id":"\(panel.uuidString)","sceneID":"\(scene.uuidString)","text":"A hill","stillDuration":2,"voiceEffect":"normal",
                    "frames":[{"id":"\(panel.uuidString)","hold":2}],"motion":"none","sounds":[],"cutouts":[],
                    "bubbles":[\(file("")),\(file(#","color":"neon""#)),\(file(#","color":"night""#))]}],
         "titleCard":{"enabled":false,"text":"","secondLine":"","seconds":3},"endCard":{"enabled":false,"text":"The end","secondLine":"","seconds":3},
         "showCaptions":false,"title":"Hill","updatedAt":"2026-12-22T21:01:46.814Z","width":1920}
        """
        try FileManager.default.createDirectory(at: store.directory(for: id), withIntermediateDirectories: true)
        try Data(project.utf8).write(to: store.projectFile(id))
        XCTAssertEqual(try store.load(id).panels[0].bubbles.map(\.color), [.paper, .paper, .night])
    }

    func testEveryColorComesBackAsItWasWritten() throws {
        let id = UUID()
        for color in BubbleColor.allCases {
            let bubble = Bubble(id: id, text: "Hm", style: .thought, x: 0.3, y: 0.3, flipped: true, tilt: -17.5, color: color)
            XCTAssertEqual(bubble.color, color)
            let written = try JSONEncoder().encode(bubble)
            XCTAssertEqual(try JSONDecoder().decode(Bubble.self, from: written), bubble, "\(color) comes back as it was written")
            let keys = try XCTUnwrap(try JSONSerialization.jsonObject(with: written) as? [String: Any])
            XCTAssertEqual(keys["color"] as? String, color.rawValue, "the key is `color` and the value the color's name")
            if color != .paper {
                XCTAssertNotEqual(bubble, Bubble(id: id, text: "Hm", style: .thought, x: 0.3, y: 0.3, flipped: true, tilt: -17.5), "two bubbles that differ only in their color are not equal")
            }
        }

        var panel = Panel()
        panel.bubbles = BubbleColor.allCases.map { Bubble(text: "Hello", style: .box, color: $0) }
        var project = StoryProject(title: "Colors", width: 960, height: 540, panels: [panel])
        project = try store.save(project)
        XCTAssertEqual(project.formatVersion, StoryProject.currentFormat)
        XCTAssertEqual(try store.load(project.id).panels[0].bubbles, panel.bubbles, "every color comes back from a project's file")
        let saved = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(contentsOf: store.projectFile(project.id))) as? [String: Any])
        let panels = try XCTUnwrap(saved["panels"] as? [[String: Any]])
        let bubbles = try XCTUnwrap(panels[0]["bubbles"] as? [[String: Any]])
        XCTAssertEqual(bubbles.map { $0["color"] as? String }, ["paper", "yellow", "night", "clear"])
    }

    // MARK: Paper

    func testPaperPaintsTheSamePixelsAsABubbleWithoutTheKey() throws {
        for style in BubbleStyle.allCases {
            for flipped in [false, true] {
                for tilt in [0.0, 20] {
                    let what = "\(style) flipped \(flipped) tilt \(tilt)"
                    let paper = Bubble(text: "She came back", style: style, x: 0.5, y: 0.4, tailX: 0.2, tailY: 0.9, flipped: flipped, bodyWidth: 1.5, tilt: tilt, color: .paper)
                    let keyless = try withoutColorKey(paper)
                    XCTAssertEqual(keyless, paper, "\(what): the file without the key is the same bubble")
                    let before = try overlay(keyless)
                    XCTAssertTrue(before.has(isDark, in: reach(of: paper)), "\(what): there is something to compare")
                    XCTAssertEqual(try overlay(paper).differences(from: before), 0, "\(what): paper changes no pixel")
                    if style != .plain {
                        for place in openPlaces(in: paper) {
                            XCTAssertTrue(before.at(place.x, place.y) == whitePixel, "\(what): and the body is white, as it always was")
                        }
                    }
                }
            }
        }
    }

    // MARK: Yellow

    func testYellowBodyIsYellowWherePaperIsWhiteAndNothingElseChanges() throws {
        for style in bodied {
            for (flipped, tilt) in [(false, 0.0), (true, 20)] {
                let what = "\(style) flipped \(flipped) tilt \(tilt)"
                let bubble = Bubble(text: "She came back", style: style, x: 0.5, y: 0.4, tailX: 0.35, tailY: 0.65, flipped: flipped, bodyWidth: 1.5, tilt: tilt, color: .yellow)
                var usual = bubble
                usual.color = .paper
                let yellow = try overlay(bubble)
                let paper = try overlay(usual)
                for place in openPlaces(in: bubble) {
                    let found = yellow.at(place.x, place.y)
                    XCTAssertEqual([found.r, found.g, found.b, found.a], [255, 228, 92, 255], "\(what): the body is the yellow of a narration box")
                    XCTAssertTrue(paper.at(place.x, place.y) == whitePixel, "\(what): where paper is white")
                }

                let found = try compare(yellow, with: paper, of: bubble, letter: isInk) { yellow, paper in
                    if paper == self.whitePixel { return self.isNearly(yellow, self.yellowPixel) }
                    if paper == self.inkPixel { return self.isInk(yellow) }
                    return yellow.a == paper.a
                }
                XCTAssertEqual(found.exceptions, 0, "\(what): every white pixel is yellow now, and the outline is what it was")
                XCTAssertGreaterThan(found.letters, 1_000, "\(what): there are letters to look at")
                XCTAssertEqual(found.lettersAs, found.letters, "\(what): and the letters are as dark as they were")
            }
        }
        let components = try XCTUnwrap(BubbleLayout.captionYellow.components)
        XCTAssertEqual(components.map { ($0 * 255).rounded() }, [255, 228, 92, 255], "the yellow is RGB 255, 228, 92")
    }

    // MARK: Night

    func testNightBodyIsDarkWithWhiteLettersAndAWhiteOutline() throws {
        for style in bodied {
            for (flipped, tilt) in [(false, 0.0), (true, 20)] {
                let what = "\(style) flipped \(flipped) tilt \(tilt)"
                let bubble = Bubble(text: "She came back", style: style, x: 0.5, y: 0.4, tailX: 0.35, tailY: 0.65, flipped: flipped, bodyWidth: 1.5, tilt: tilt, color: .night)
                var usual = bubble
                usual.color = .paper
                let night = try overlay(bubble)
                let paper = try overlay(usual)
                for place in openPlaces(in: bubble) {
                    XCTAssertTrue(night.at(place.x, place.y) == inkPixel, "\(what): the body has the dark color of the usual outline")
                }

                let found = try compare(night, with: paper, of: bubble, letter: isWhite) { night, paper in
                    if paper == self.whitePixel { return self.isInk(night) }
                    if paper == self.inkPixel { return self.isNearly(night, self.whitePixel) }
                    return night.a == paper.a
                }
                XCTAssertEqual(found.exceptions, 0, "\(what): white and dark have changed places everywhere, tail included")
                XCTAssertGreaterThan(found.letters, 1_000, "\(what): there are letters to look at")
                XCTAssertEqual(found.lettersAs, found.letters, "\(what): and every pixel of a letter is white")
            }

            // Without a tail, the three pixels at each side of the body's rectangle are outline and nothing else.
            let alone = Bubble(text: "She came back", style: style, x: 0.5, y: 0.4, tailX: 0.5, tailY: 0.4, bodyWidth: 1.5, color: .night)
            var usual = alone
            usual.color = .paper
            let night = try overlay(alone)
            let paper = try overlay(usual)
            let body = BubbleLayout.bodyRect(of: alone, width: 1920, height: 1080)
            let sides = [
                CGRect(x: body.minX, y: body.minY, width: body.width, height: 3),
                CGRect(x: body.minX, y: body.maxY - 3, width: body.width, height: 3),
                CGRect(x: body.minX, y: body.minY, width: 3, height: body.height),
                CGRect(x: body.maxX - 3, y: body.minY, width: 3, height: body.height)
            ]
            for side in sides {
                XCTAssertTrue(night.has(isWhite, in: side), "\(style): the outline is white at \(side)")
                XCTAssertFalse(night.has(isDark, in: side), "\(style): and nothing of it is dark")
                XCTAssertTrue(paper.has(isDark, in: side), "\(style): where paper has its dark outline")
                XCTAssertFalse(paper.has(isWhite, in: side), "\(style): and no white")
            }
        }
    }

    func testNightWhisperHasWhiteDashesOnADarkBody() throws {
        let whisper = Bubble(text: "She came back to the lighthouse", style: .whisper, x: 0.5, y: 0.3, width: 0.8, tailX: 0.3, tailY: 0.8, color: .night)
        let pixels = try overlay(whisper)
        let body = BubbleLayout.bodyRect(of: whisper, width: 1920, height: 1080)
        let outline = line * 0.07
        // Along the middle of the outline at the top, between the round corners.
        let row = body.minY + outline / 2
        let dashes = runs(of: isWhite, in: pixels, y: row, from: body.minX + line, to: body.maxX - line)
        let spaces = runs(of: isClear, in: pixels, y: row, from: body.minX + line, to: body.maxX - line)
        XCTAssertGreaterThanOrEqual(dashes.count, 8, "the outline is many short white lines")
        XCTAssertGreaterThanOrEqual(spaces.count, dashes.count - 1, "with nothing painted between them")
        XCTAssertTrue(runs(of: isDark, in: pixels, y: row, from: body.minX + line, to: body.maxX - line).isEmpty, "no dash is dark")
        // Two rows further in than the outline reaches, the body runs on under dashes and spaces alike.
        let under = runs(of: isInk, in: pixels, y: body.minY + outline + 2, from: body.minX + line, to: body.maxX - line)
        XCTAssertEqual(under.count, 1, "the body is dark under the dashes")
        XCTAssertEqual(under.first?.count ?? 0, Int(body.maxX - line) - Int(body.minX + line))

        // The tail hangs below the body: dark inside, with white dashes.
        let below = CGRect(x: 0, y: body.maxY + 2, width: 1920, height: 1080 - body.maxY - 2)
        XCTAssertTrue(pixels.has(isInk, in: below), "the tail is dark inside")
        XCTAssertTrue(pixels.has(isWhite, in: below), "and has white dashes")
    }

    func testNightThoughtHasDarkCirclesWithWhiteRims() throws {
        let thought = Bubble(text: "Hello", style: .thought, x: 0.5, y: 0.3, tailX: 0.2, tailY: 0.8, color: .night)
        let pixels = try overlay(thought)
        let body = BubbleLayout.bodyRect(of: thought, width: 1920, height: 1080)
        let center = CGPoint(x: 0.5 * 1920, y: 0.3 * 1080)
        let point = CGPoint(x: 0.2 * 1920, y: 0.8 * 1080)
        let length = hypot(point.x - center.x, point.y - center.y)
        func place(_ step: Double) -> CGPoint {
            CGPoint(x: center.x + (point.x - center.x) * step / length, y: center.y + (point.y - center.y) * step / length)
        }

        // Walking from the body's center to the point, one pixel at a time. What is painted inside the body's
        // rectangle is the cloud, and is left out.
        let circles = runs(in: (0..<Int(length * 1.1)).map { step in
            let here = place(Double(step))
            return !body.contains(here) && isPainted(pixels.at(here.x, here.y))
        })
        XCTAssertEqual(circles.count, 3, "three circles lead from the cloud to the point")
        for circle in circles {
            let middle = place(Double(circle.lowerBound + circle.count / 2))
            XCTAssertTrue(isInk(pixels.at(middle.x, middle.y)), "a circle is dark inside")
            for rim in [Double(circle.lowerBound) + 1.5, Double(circle.upperBound) - 2.5] {
                XCTAssertTrue(isWhite(pixels.at(place(rim).x, place(rim).y)), "with a white rim on both sides")
            }
        }
        // The cloud's bumps have the white rim too, and the cloud is dark under them.
        XCTAssertTrue(pixels.has(isWhite, in: CGRect(x: body.minX, y: body.minY, width: body.width, height: 3)), "the top of the cloud is white")
        XCTAssertFalse(pixels.has(isDark, in: CGRect(x: body.minX, y: body.minY, width: body.width, height: 3)))
        let words = wordsRect(of: thought)
        XCTAssertTrue(isInk(pixels.at(words.midX, words.minY - line * 0.1)), "and the cloud is dark inside")
    }

    // MARK: Clear

    func testClearBodyIsSeeThroughInsideItsOutline() throws {
        for style in bodied {
            for (flipped, tilt) in [(false, 0.0), (true, 20)] {
                let what = "\(style) flipped \(flipped) tilt \(tilt)"
                let bubble = Bubble(text: "She came back", style: style, x: 0.5, y: 0.4, tailX: 0.35, tailY: 0.65, flipped: flipped, bodyWidth: 1.5, tilt: tilt, color: .clear)
                var usual = bubble
                usual.color = .paper
                let clear = try overlay(bubble)
                let paper = try overlay(usual)
                for place in openPlaces(in: bubble) {
                    XCTAssertEqual(clear.at(place.x, place.y).a, 0, "\(what): nothing at all is painted inside the body")
                    XCTAssertTrue(paper.at(place.x, place.y) == whitePixel, "\(what): where paper is white")
                }
                // Colors are stored multiplied by their alpha, so no pixel of ink, however thin, is lighter than the ink.
                XCTAssertFalse(clear.has({ $0.r > self.inkPixel.r + 1 || $0.g > self.inkPixel.g + 1 || $0.b > self.inkPixel.b + 1 }, in: page), "\(what): nothing but ink is on the picture")

                if tilt == 0 {
                    let body = BubbleLayout.bodyRect(of: bubble, width: 1920, height: 1080)
                    let edge: CGFloat = 6
                    XCTAssertTrue(clear.has(isInk, in: CGRect(x: body.minX, y: body.minY, width: body.width, height: edge)), "\(what): the outline is at the top of the body's rectangle")
                    XCTAssertTrue(clear.has(isInk, in: CGRect(x: body.minX, y: body.maxY - edge, width: body.width, height: edge)), "\(what): and at the bottom")
                    XCTAssertTrue(clear.has(isInk, in: CGRect(x: body.minX, y: body.minY, width: edge, height: body.height)), "\(what): and on the left")
                    XCTAssertTrue(clear.has(isInk, in: CGRect(x: body.maxX - edge, y: body.minY, width: edge, height: body.height)), "\(what): and on the right")
                }

                // A letter on nothing has a softer rim than one on white, so its pixels count when they are nearly solid.
                let found = try compare(clear, with: paper, of: bubble, letter: { $0.a > 230 && $0.r < 90 && $0.g < 90 && $0.b < 90 }) { clear, paper in
                    if paper == self.whitePixel { return clear.a <= 2 }
                    if paper == self.inkPixel { return self.isInk(clear) }
                    return clear.a <= paper.a + 2
                }
                XCTAssertEqual(found.exceptions, 0, "\(what): all the white is gone, and the outline is what it was")
                XCTAssertGreaterThan(found.letters, 1_000, "\(what): there are letters to look at")
                XCTAssertEqual(found.lettersAs, found.letters, "\(what): and the letters are as dark as they were")
            }
        }
    }

    func testClearBubbleOnAWhitePageLooksLikeThePaperOne() throws {
        // On white, taking the body away must change nothing. A line left where two shapes meet, where a tail joins
        // its body or a bump its cloud, would show here.
        for style in BubbleStyle.allCases {
            for (flipped, tilt) in [(false, 0.0), (true, 20)] {
                let what = "\(style) flipped \(flipped) tilt \(tilt)"
                let clear = Bubble(text: "She came back", style: style, x: 0.5, y: 0.4, tailX: 0.2, tailY: 0.9, flipped: flipped, bodyWidth: 1.5, tilt: tilt, color: .clear)
                var paper = clear
                paper.color = .paper
                let usual = try painted([paper], on: FramePainter.white)
                XCTAssertTrue(usual.has(isInk, in: reach(of: paper)), "\(what): there is something to compare")
                XCTAssertEqual(try painted([clear], on: FramePainter.white).differences(from: usual, tolerance: 2), 0, "\(what): on a white page a clear bubble is the white one")
            }
        }
    }

    func testClearSpeechBubbleHasNoLineWhereItsTailJoinsTheBody() throws {
        for style in [BubbleStyle.speech, .whisper] {
            let bubble = Bubble(text: "Hello there", style: style, x: 0.5, y: 0.4, tailX: 0.3, tailY: 0.8, color: .clear)
            var usual = bubble
            usual.color = .paper
            let clear = try overlay(bubble)
            let paper = try overlay(usual)
            let body = BubbleLayout.bodyRect(of: bubble, width: 1920, height: 1080)
            // The shape the outline is drawn around: the body's rectangle without the outline's width.
            let core = body.insetBy(dx: line * 0.07, dy: line * 0.07)
            let center = CGPoint(x: body.midX, y: body.midY)
            let point = CGPoint(x: 0.3 * 1920, y: 0.8 * 1080)
            // Where the line from the center to the tail's point crosses the bottom of that shape: the middle of
            // the tail's mouth, which the body's outline would run across.
            let reach = (point.x - center.x) * core.height / 2 / (point.y - center.y)
            let mouth = CGPoint(x: center.x + reach, y: core.maxY)
            XCTAssertGreaterThan(mouth.x, core.minX + line, "\(style): the tail leaves through the flat bottom of the body")

            XCTAssertFalse(clear.has(isPainted, in: square(around: mouth, 6)), "\(style): nothing is painted across the tail's mouth")
            XCTAssertFalse(paper.has({ $0 != self.whitePixel }, in: square(around: mouth, 6)), "\(style): where the paper bubble is white")
            XCTAssertTrue(clear.has(isPainted, in: square(around: point, 4)), "\(style): the tail runs to its point")
            if style == .speech {
                XCTAssertTrue(clear.has(isInk, in: square(around: CGPoint(x: center.x - reach, y: core.maxY), 3)), "as far to the other side of the middle, the body's outline is there")
                // Halfway down the tail, a row crosses its two sides and nothing between them.
                let sides = runs(of: isPainted, in: clear, y: (core.maxY + point.y) / 2, from: 0, to: 1920)
                XCTAssertEqual(sides.count, 2, "the tail is two lines with nothing between them")
            }
        }
    }

    func testWhatIsUnderAClearBubbleShowsThrough() throws {
        let green = CGColor(red: 0.1, green: 0.6, blue: 0.2, alpha: 1)
        let empty = try painted([], on: green)
        for style in bodied {
            let bubble = Bubble(text: "She came back", style: style, x: 0.5, y: 0.4, tailX: 0.2, tailY: 0.9, bodyWidth: 1.5, tilt: 20, color: .clear)
            let pixels = try painted([bubble], on: green)
            for place in openPlaces(in: bubble) {
                XCTAssertTrue(pixels.at(place.x, place.y) == empty.at(place.x, place.y), "\(style): the page shows inside the body as it is")
            }
            XCTAssertTrue(pixels.has(isInk, in: reach(of: bubble)), "\(style): with the outline and the letters on it")
            XCTAssertFalse(pixels.has(isWhite, in: page), "\(style): and no white anywhere")
        }

        // A bubble under a clear one shows through it too.
        let sheet = Bubble(text: "", style: .box, x: 0.5, y: 0.4, size: 0.2, bodyWidth: 4, bodyHeight: 2, color: .yellow)
        let over = Bubble(text: "Hm", style: .thought, x: 0.5, y: 0.4, tailX: 0.5, tailY: 0.4, color: .clear)
        XCTAssertTrue(BubbleLayout.bodyRect(of: sheet, width: 1920, height: 1080).contains(BubbleLayout.bodyRect(of: over, width: 1920, height: 1080)), "the box is larger than the cloud on it")
        let both = Pixels(try XCTUnwrap(BubbleLayout.overlay(bubbles: [sheet, over], width: 1920, height: 1080)))
        for place in openPlaces(in: over) {
            XCTAssertTrue(both.at(place.x, place.y) == yellowPixel, "the yellow box shows inside the clear cloud")
        }
        XCTAssertTrue(both.has(isInk, in: wordsRect(of: over)), "with the cloud's letters on it")
    }

    // MARK: Plain text

    func testPlainTextHasWhiteLettersForNightAndDarkLettersForEveryOtherColor() throws {
        for tilt in [0.0, 20] {
            let words = Bubble(text: "Meanwhile", style: .plain, x: 0.5, y: 0.5, width: 0.8, size: 0.12, tilt: tilt)
            let paper = try overlay(words)
            let painted = try XCTUnwrap(paper.painted)
            for color in [BubbleColor.yellow, .clear] {
                var same = words
                same.color = color
                XCTAssertEqual(try overlay(same).differences(from: paper), 0, "\(color) at \(tilt): words without a body are painted as they are in white")
            }

            var dark = words
            dark.color = .night
            let night = try overlay(dark)
            XCTAssertEqual(night.painted, painted, "\(tilt): the words take the room they take in white")
            var letters = (all: 0, white: 0)
            var edge = (all: 0, dark: 0)
            for y in Int(painted.minY)..<Int(painted.maxY) {
                for x in Int(painted.minX)..<Int(painted.maxX) {
                    let usual = paper.at(Double(x), Double(y))
                    let turned = night.at(Double(x), Double(y))
                    if usual == inkPixel {
                        letters.all += 1
                        if isWhite(turned) { letters.white += 1 }
                    } else if usual == whitePixel {
                        edge.all += 1
                        if isInk(turned) { edge.dark += 1 }
                    }
                }
            }
            XCTAssertGreaterThan(letters.all, 5_000, "\(tilt): with paper the letters are dark")
            XCTAssertEqual(letters.white, letters.all, "\(tilt): and with night every pixel of a letter is white")
            XCTAssertGreaterThan(edge.all, 1_000, "\(tilt): dark letters have a white edge")
            XCTAssertEqual(edge.dark, edge.all, "\(tilt): and white letters a dark one, so they can be read on any picture")
        }
    }

    // MARK: Every kind and color

    func testEveryKindAndColorPaintsUprightTiltedAndFlipped() throws {
        for style in BubbleStyle.allCases {
            for color in BubbleColor.allCases {
                for tilt in [0.0, 20] {
                    for flipped in [false, true] {
                        let what = "\(style) \(color) tilt \(tilt) flipped \(flipped)"
                        let bubble = Bubble(text: "She came back", style: style, x: 0.5, y: 0.5, tailX: 0.2, tailY: 0.9, flipped: flipped, tilt: tilt, color: color)
                        var usual = bubble
                        usual.color = .paper
                        XCTAssertEqual(BubbleLayout.bodyRect(of: bubble, width: 1920, height: 1080), BubbleLayout.bodyRect(of: usual, width: 1920, height: 1080), "\(what): a color does not change the body's rectangle")
                        let measured = BubbleLayout.shape(of: bubble, in: page)
                        let white = BubbleLayout.shape(of: usual, in: page)
                        XCTAssertEqual([measured.body, measured.core, measured.words], [white.body, white.core, white.words], "\(what): or where anything is")
                        XCTAssertEqual([measured.line, measured.fontSize, measured.outline, measured.turn], [white.line, white.fontSize, white.outline, white.turn], "\(what): or how large")
                        XCTAssertEqual(measured.tail, white.tail, what)
                        XCTAssertEqual(measured.text.string, white.text.string, what)

                        let pixels = try overlay(bubble)
                        XCTAssertTrue(pixels.has(color == .night ? isWhite : isDark, in: reach(of: bubble)), "\(what): the letters are painted in their color")
                        XCTAssertNotNil(BubbleLayout.overlay(bubbles: [bubble], width: 1, height: 1), "\(what): also on the smallest picture")
                    }
                }
            }
        }
        // A small picture with large letters, as in a GIF.
        let small = try XCTUnwrap(BubbleLayout.overlay(bubbles: BubbleStyle.allCases.flatMap { style in BubbleColor.allCases.map { Bubble(text: "Wider than the picture", style: style, width: 3, size: 0.4, tilt: 20, color: $0) } }, width: 96, height: 54))
        XCTAssertEqual([small.width, small.height], [96, 54])
    }

    func testBubbleAfterOnesOfOtherColorsIsPaintedAsOnItsOwn() throws {
        let quarters = [CGRect(x: 0, y: 0, width: 960, height: 540), CGRect(x: 0, y: 540, width: 960, height: 540)]
        let right = CGRect(x: 960, y: 0, width: 960, height: 1080)
        for style in BubbleStyle.allCases {
            let night = Bubble(text: "Hello", style: style, x: 0.25, y: 0.2, tailX: 0.1, tailY: 0.45, color: .night)
            let clear = Bubble(text: "Hello", style: style, x: 0.25, y: 0.7, tailX: 0.1, tailY: 0.95, tilt: 35, color: .clear)
            let last = Bubble(text: "She came back", style: style, x: 0.75, y: 0.3, tailX: 0.9, tailY: 0.8)
            let all = Pixels(try XCTUnwrap(BubbleLayout.overlay(bubbles: [night, clear, last], width: 1920, height: 1080)))
            XCTAssertTrue(all.has(isPainted, in: right))
            XCTAssertEqual(all.differences(from: try overlay(last), in: right), 0, "\(style): a color ends with the bubble it belongs to")
            for (first, quarter) in zip([night, clear], quarters) {
                XCTAssertTrue(all.has(isPainted, in: quarter))
                XCTAssertEqual(all.differences(from: try overlay(first), in: quarter), 0, "\(style) \(first.color): and each of the others is what it is alone")
            }
        }
    }

    func testColorsAreTheSameInTheStillAsInTheOverlay() throws {
        var panel = Panel()
        let sheet = Bubble(text: "", style: .box, x: 0.5, y: 0.75, size: 0.1, bodyWidth: 4, bodyHeight: 2, color: .yellow)
        let cloud = Bubble(text: "Hm", style: .thought, x: 0.5, y: 0.75, tailX: 0.5, tailY: 0.75, flipped: true, tilt: 15, color: .clear)
        let dark = Bubble(text: "Who is there?", style: .speech, x: 0.7, y: 0.25, tailX: 0.6, tailY: 0.55, color: .night)
        panel.bubbles = [
            Bubble(text: "Meanwhile, on the hill", style: .box, x: 0.3, y: 0.25, color: .yellow),
            dark,
            sheet,
            cloud,
            Bubble(text: "Later", style: .plain, x: 0.85, y: 0.8, size: 0.09, tilt: -20, color: .night),
            Bubble(text: "Psst", style: .whisper, x: 0.15, y: 0.75, tailX: 0.05, tailY: 0.95, color: .clear)
        ]
        var project = StoryProject(title: "Colors", width: 960, height: 540, panels: [panel])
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
        XCTAssertEqual(different, 0, "the overlay over a white page is the still picture, colors included")

        // The still is painted as a frame of the video is. A clear body lets what is under it through there too.
        let frame = CGRect(x: 0, y: 0, width: 960, height: 540)
        func places(in bubble: Bubble) -> [CGPoint] {
            let words = BubbleLayout.shape(of: bubble, in: frame).words
            let body = BubbleLayout.bodyRect(of: bubble, width: 960, height: 540)
            let small = 0.055 * 540
            return [CGPoint(x: words.minX - small * 0.15, y: 540 - words.midY), CGPoint(x: words.midX, y: 540 - words.maxY - small * 0.1)].map {
                turned($0, about: CGPoint(x: body.midX, y: body.midY), by: bubble.tilt)
            }
        }
        for place in places(in: cloud) {
            XCTAssertTrue(still.at(place.x, place.y) == yellowPixel, "the yellow box shows inside the clear cloud in the still")
        }
        for place in places(in: dark) {
            XCTAssertTrue(still.at(place.x, place.y) == inkPixel, "and a night bubble is dark inside")
        }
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

        /// The smallest rectangle, in pixels from the top left, that holds everything painted. nil when the
        /// picture is empty.
        var painted: CGRect? {
            var low = (x: Int.max, y: Int.max)
            var high = (x: Int.min, y: Int.min)
            bytes.withUnsafeBufferPointer { buffer in
                guard let all = buffer.baseAddress else { return }
                // Only the alpha is read, and no test is called for each pixel: that is slow in a test build.
                var alpha = all + 3
                for row in 0..<height {
                    for column in 0..<width {
                        if alpha.pointee != 0 {
                            low = (min(low.x, column), min(low.y, row))
                            high = (max(high.x, column), max(high.y, row))
                        }
                        alpha += 4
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
    }

    private let page = CGRect(x: 0, y: 0, width: 1920, height: 1080)
    /// One line of a bubble at its usual size on a page of 1920 x 1080.
    private let line = 0.055 * 1080
    /// The kinds that have a body to color. Plain text is its letters and nothing else.
    private let bodied: [BubbleStyle] = [.speech, .thought, .shout, .whisper, .box]

    private let whitePixel: Color = (255, 255, 255, 255)
    /// The yellow of a narration box, which a picture holds as it is named.
    private let yellowPixel: Color = (255, 228, 92, 255)
    /// The dark color of the usual outline and letters as a picture holds it. Core Graphics converts that color on
    /// its way into a picture, so the values are read back from one and not written down here.
    private let inkPixel = BubbleColorTests.landed(FramePainter.ink)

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

    /// True for a pixel that is one color and not a mix of two at the rim of a line or a letter, give or take two
    /// steps of rounding.
    private func isNearly(_ c: Color, _ color: Color) -> Bool {
        abs(c.r - color.r) <= 2 && abs(c.g - color.g) <= 2 && abs(c.b - color.b) <= 2 && abs(c.a - color.a) <= 2
    }

    private func isInk(_ c: Color) -> Bool {
        isNearly(c, inkPixel)
    }

    /// The pixel a color leaves in a picture.
    private static func landed(_ color: CGColor) -> Color {
        var bytes = [UInt8](repeating: 0, count: 4)
        bytes.withUnsafeMutableBytes { raw in
            let context = CGContext(data: raw.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            context.setFillColor(color)
            context.fill(CGRect(x: 0, y: 0, width: 1, height: 1))
        }
        return (Int(bytes[0]), Int(bytes[1]), Int(bytes[2]), Int(bytes[3]))
    }

    /// One bubble painted alone on a see-through page of 1920 x 1080.
    private func overlay(_ bubble: Bubble) throws -> Pixels {
        Pixels(try XCTUnwrap(BubbleLayout.overlay(bubbles: [bubble], width: 1920, height: 1080)))
    }

    /// Bubbles painted on a page of 1920 x 1080 that is one color all over, as they are painted on a picture.
    private func painted(_ bubbles: [Bubble], on color: CGColor) throws -> Pixels {
        let context = try XCTUnwrap(CGContext(data: nil, width: 1920, height: 1080, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(color)
        context.fill(page)
        BubbleLayout.draw(bubbles, in: page, context: context)
        return Pixels(try XCTUnwrap(context.makeImage()))
    }

    /// A bubble as a file from before bubbles had colors has it: written out, the key taken away, and read again.
    private func withoutColorKey(_ bubble: Bubble) throws -> Bubble {
        var keys = try XCTUnwrap(try JSONSerialization.jsonObject(with: JSONEncoder().encode(bubble)) as? [String: Any])
        XCTAssertNotNil(keys.removeValue(forKey: "color"), "a bubble is written with its color")
        return try JSONDecoder().decode(Bubble.self, from: JSONSerialization.data(withJSONObject: keys))
    }

    /// A colored bubble's picture held against the paper bubble's, pixel by pixel, over all that either paints.
    /// `exceptions` counts the pixels outside the words that break `rule`, which is shown the pixel and paper's
    /// pixel at the same place, and the pixels that only one of the two pictures paints. Inside the words,
    /// `letters` counts the pixels where paper has nothing but ink and `lettersAs` those of them that pass
    /// `letter`. The words are kept apart because Core Graphics draws the rim of a letter a little differently on
    /// white, on a dark color and on nothing at all.
    private func compare(_ pixels: Pixels, with paper: Pixels, of bubble: Bubble, letter: (Color) -> Bool, rule: (Color, Color) -> Bool) throws -> (exceptions: Int, letters: Int, lettersAs: Int) {
        let painted = try XCTUnwrap(paper.painted)
        var found = (exceptions: 0, letters: 0, lettersAs: 0)
        if pixels.painted != painted { found.exceptions += 1 }
        let words = wordsRect(of: bubble).insetBy(dx: -2, dy: -2)
        let body = BubbleLayout.bodyRect(of: bubble, width: 1920, height: 1080)
        // The words turn with the bubble, so each pixel is turned back to where they are laid out.
        let angle = -bubble.tilt * .pi / 180
        let (sine, cosine) = (sin(angle), cos(angle))
        for y in Int(painted.minY)..<Int(painted.maxY) {
            for x in Int(painted.minX)..<Int(painted.maxX) {
                let dx = Double(x) + 0.5 - body.midX
                let dy = Double(y) + 0.5 - body.midY
                let mine = pixels.at(Double(x), Double(y))
                let usual = paper.at(Double(x), Double(y))
                if !words.contains(CGPoint(x: body.midX + dx * cosine - dy * sine, y: body.midY + dx * sine + dy * cosine)) {
                    if !rule(mine, usual) { found.exceptions += 1 }
                } else if usual == inkPixel {
                    found.letters += 1
                    if letter(mine) { found.lettersAs += 1 }
                }
            }
        }
        return found
    }

    /// Where a bubble's words are laid out on that page when it is upright, in pixels from the top left.
    private func wordsRect(of bubble: Bubble) -> CGRect {
        let words = BubbleLayout.shape(of: bubble, in: page).words
        return CGRect(x: words.minX, y: page.height - words.maxY, width: words.width, height: words.height)
    }

    /// Two places inside a bubble's body that its letters do not reach, in pixels from the top left: beside the
    /// words and above them, turned with the bubble.
    private func openPlaces(in bubble: Bubble) -> [CGPoint] {
        let words = wordsRect(of: bubble)
        let body = BubbleLayout.bodyRect(of: bubble, width: 1920, height: 1080)
        return [CGPoint(x: words.minX - line * 0.15, y: words.midY), CGPoint(x: words.midX, y: words.minY - line * 0.1)].map {
            turned($0, about: CGPoint(x: body.midX, y: body.midY), by: bubble.tilt)
        }
    }

    /// The square a bubble's body stays in however it is turned: within half its diagonal of its center.
    private func reach(of bubble: Bubble) -> CGRect {
        let body = BubbleLayout.bodyRect(of: bubble, width: 1920, height: 1080)
        return square(around: CGPoint(x: body.midX, y: body.midY), hypot(body.width, body.height) / 2)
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
}
