import AVFoundation
import CoreGraphics
import ImageIO
import XCTest
@testable import DrawStoryCore

final class TimingLoopAndMouthTests: XCTestCase {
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

    // MARK: Bubble timing

    func testBubbleIsVisibleFromItsStartForItsDuration() {
        let always = Bubble(text: "Hello", x: 0.4, y: 0.3)
        XCTAssertEqual(always.start, 0)
        XCTAssertNil(always.duration)
        for time in [0, 0.5, 3, 10_000] {
            XCTAssertTrue(always.isVisible(at: time), "a bubble without timing shows for the whole panel: \(time)")
        }

        let late = Bubble(start: 1.0)
        XCTAssertFalse(late.isVisible(at: 0.5))
        XCTAssertFalse(late.isVisible(at: 0.999))
        XCTAssertTrue(late.isVisible(at: 1.0), "the start itself is included")
        XCTAssertTrue(late.isVisible(at: 1.5))
        XCTAssertTrue(late.isVisible(at: 10_000), "without a duration it stays to the end")

        let short = Bubble(start: 1.0, duration: 1.0)
        XCTAssertFalse(short.isVisible(at: 0.5))
        XCTAssertTrue(short.isVisible(at: 1.0))
        XCTAssertTrue(short.isVisible(at: 1.999))
        XCTAssertFalse(short.isVisible(at: 2.0), "the end itself is not included")
        XCTAssertFalse(short.isVisible(at: 2.5))

        for duration in [0, -1, -Double.greatestFiniteMagnitude, -Double.infinity, Double.nan] {
            let never = Bubble(start: 1.0, duration: duration)
            for time in [0, 1.0, 1.5, Double.greatestFiniteMagnitude] {
                XCTAssertFalse(never.isVisible(at: time), "a duration of \(duration) never shows")
            }
        }
        let blink = Bubble(start: 1.0, duration: 0.000_001)
        XCTAssertTrue(blink.isVisible(at: 1.0))
        XCTAssertFalse(blink.isVisible(at: 1.001))
        XCTAssertFalse(Bubble(start: 1.0, duration: Double.leastNonzeroMagnitude).isVisible(at: 1.0), "a duration too small to move the end past the start shows nothing")
        XCTAssertTrue(Bubble(start: 1.0, duration: Double.infinity).isVisible(at: 10_000))
        XCTAssertFalse(always.isVisible(at: Double.nan))

        let early = Bubble(start: -1.0, duration: 1.5)
        XCTAssertTrue(early.isVisible(at: 0), "a start before the panel means it is there when the panel begins")
        XCTAssertTrue(early.isVisible(at: 0.4))
        XCTAssertFalse(early.isVisible(at: 0.5), "and its duration still counts from that start")
    }

    func testBubbleTimingRoundTripsAndAFileWithoutItLoads() throws {
        var project = try projectFromBeforeTheNewKeys()
        let old = try XCTUnwrap(project.panels[0].bubbles.first)
        XCTAssertEqual(old.text, "Hello")
        XCTAssertEqual(old.start, 0, "a bubble saved before timing starts with its panel")
        XCTAssertNil(old.duration, "and stays to its end")
        XCTAssertEqual(old, Bubble(id: old.id, text: "Hello", style: .speech, x: 0.4, y: 0.3, width: 0.32, size: 0.055, tailX: 0.34, tailY: 0.46), "which is what a new bubble does when nothing is said about timing")

        let late = Bubble(text: "Later", style: .plain, x: 0.7, y: 0.8, start: 1.25)
        let short = Bubble(text: "Now", x: 0.2, y: 0.2, start: 0.5, duration: 0.75)
        project.panels[0].bubbles = [old, late, short]
        project = try store.save(project)
        let loaded = try store.load(project.id)
        XCTAssertEqual(loaded.panels[0].bubbles, [old, late, short])
        XCTAssertEqual(loaded.panels[0].bubbles.map(\.start), [0, 1.25, 0.5])
        XCTAssertEqual(loaded.panels[0].bubbles.map(\.duration), [nil, nil, 0.75])

        let written = try savedBubbles(of: project.id)
        XCTAssertEqual(written.map { $0["start"] as? Double }, [0, 1.25, 0.5], "the key is `start`")
        XCTAssertEqual(written.map { $0["duration"] as? Double }, [nil, nil, 0.75], "the key is `duration`, left out when the bubble stays to the end")
    }

    func testVideoAndGIFShowABubbleOnlyWhileItIsVisibleAndTheStillShowsItAnyway() async throws {
        var panel = Panel(stillDuration: 3)
        panel.frames[0].photo = .picture
        // An empty speech bubble with its tail tucked in is a white block around its center.
        let always = Bubble(style: .speech, x: 0.2, y: 0.3, tailX: 0.2, tailY: 0.3)
        let late = Bubble(style: .speech, x: 0.5, y: 0.3, tailX: 0.5, tailY: 0.3, start: 1.0)
        let short = Bubble(style: .speech, x: 0.8, y: 0.3, tailX: 0.8, tailY: 0.3, start: 1.0, duration: 1.0)
        panel.bubbles = [always, late, short]
        var project = StoryProject(title: "Timed", width: 960, height: 540, panels: [panel])
        project = try store.save(project)
        try writeColor(to: store.photoURL(project: project.id, frame: panel.frames[0].id), yellow)
        XCTAssertFalse(project.panels[0].isAnimatedStill, "nothing moves, so the exporter repaints only because a bubble comes or goes")

        /// Which of the three bubbles are in a picture. Where one is missing the photo must show.
        func bubbles(in pixels: Pixels, _ what: String) -> [Bool] {
            [0.2, 0.5, 0.8].map { x in
                let color = pixels.at(x: x, y: 0.3)
                XCTAssertTrue(isWhite(color) || isYellow(color), "\(what): neither a bubble nor the photo at \(x): \(color)")
                return isWhite(color)
            }
        }

        let output = root.appendingPathComponent("timed.mp4")
        try await VideoExporter().export(project: project, store: store, to: output)
        let asset = AVURLAsset(url: output)
        let duration = try await asset.load(.duration).seconds
        XCTAssertEqual(duration, 3.0, accuracy: 0.1)
        let expected: [(time: Double, shown: [Bool], why: String)] = [
            (0.5, [true, false, false], "a bubble that starts at 1.0 is not there yet"),
            (0.98, [true, false, false], "nor on the last video frame before its start"),
            (1.02, [true, true, true], "it is on the video frame that sits on its start"),
            (1.5, [true, true, true], "and stays"),
            (1.98, [true, true, true], "one second of duration lasts to the last video frame before 2.0"),
            (2.02, [true, true, false], "and is over on the frame that sits on 2.0"),
            (2.5, [true, true, false], "without a duration the bubble stays to the end")
        ]
        for (time, shown, why) in expected {
            let frame = try await picture(of: asset, at: time)
            XCTAssertEqual(bubbles(in: frame, "\(time) s"), shown, "\(time) s: \(why)")
        }

        let still = Pixels(try StillExporter.image(project: project, store: store, panel: 0, frame: 0, caption: false))
        XCTAssertEqual(bubbles(in: still, "still"), [true, true, true], "the still is the panel as a comic panel: every bubble, whatever its timing")

        let gif = root.appendingPathComponent("timed.gif")
        try await GIFExporter().export(project: project, store: store, to: gif)
        let source = try XCTUnwrap(CGImageSourceCreateWithURL(gif as CFURL, nil))
        XCTAssertEqual(CGImageSourceGetCount(source), 30, "ten pictures a second")
        XCTAssertEqual(bubbles(in: Pixels(try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 5, nil))), "GIF 0.5 s"), [true, false, false], "the GIF is made from the video, so it follows the timing too")
        XCTAssertEqual(bubbles(in: Pixels(try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 15, nil))), "GIF 1.5 s"), [true, true, true])
        XCTAssertEqual(bubbles(in: Pixels(try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 25, nil))), "GIF 2.5 s"), [true, true, false])
    }

    func testBubbleTimingIsExactToTheVideoFrame() async throws {
        // 0.1 + 0.2 is a hair over 0.3 in floating point, and the tenth video frame sits on 0.3.
        var first = Panel(stillDuration: 0.51)
        first.frames[0].photo = .picture
        first.bubbles = [Bubble(style: .speech, x: 0.5, y: 0.3, tailX: 0.5, tailY: 0.3, start: 0.1, duration: 0.2)]
        // The first panel ends between two video frames, so this one's first frame lies 0.01 s before its start.
        var second = Panel(stillDuration: 1)
        second.frames[0].photo = .picture
        second.bubbles = [Bubble(style: .speech, x: 0.2, y: 0.3, tailX: 0.2, tailY: 0.3)]
        var project = StoryProject(title: "Exact", width: 960, height: 540, panels: [first, second])
        project = try store.save(project)
        try writeColor(to: store.photoURL(project: project.id, frame: first.frames[0].id), yellow)
        try writeColor(to: store.photoURL(project: project.id, frame: second.frames[0].id), yellow)

        let output = root.appendingPathComponent("exact.mp4")
        try await VideoExporter().export(project: project, store: store, to: output)
        let asset = AVURLAsset(url: output)
        for (time, shown, why) in [
            (0.08, false, "the third video frame is at 0.067 s, before the start"),
            (0.11, true, "the fourth sits on the start"),
            (0.28, true, "the ninth is the last one inside 0.2 s of duration"),
            (0.31, false, "the tenth sits on the end, which is not included")
        ] {
            let color = try await picture(of: asset, at: time).at(x: 0.5, y: 0.3)
            XCTAssertTrue(shown ? isWhite(color) : isYellow(color), "\(time) s: \(why): \(color)")
        }
        let start = try await picture(of: asset, at: 0.51)
        XCTAssertTrue(isYellow(start.at(x: 0.5, y: 0.3)), "the video frame at 0.5 s belongs to the second panel")
        XCTAssertTrue(isWhite(start.at(x: 0.2, y: 0.3)), "and a bubble without timing is on it, as on every frame of its panel")
        let end = try await picture(of: asset, at: 1.45)
        XCTAssertTrue(isWhite(end.at(x: 0.2, y: 0.3)))
    }

    // MARK: Lead-in and loop

    func testLeadInFramesPlayOnceThenTheLoopRepeats() {
        var panel = Panel(frames: [PanelFrame(hold: 2), PanelFrame(hold: 2), PanelFrame(hold: 2)])
        XCTAssertEqual(panel.loopStart, 0)
        panel.loopStart = 1
        // One frame every two steps: the first once, then the second and third in turn.
        let expected = [0, 1, 2, 1, 2, 1, 2]
        for (position, index) in expected.enumerated() {
            let step = Double(position * 2)
            XCTAssertEqual(panel.frameIndex(at: step / 12, fps: 12), index, "at step \(Int(step))")
            XCTAssertEqual(panel.frameIndex(at: (step + 1) / 12, fps: 12), index, "and it is held for the step after")
            XCTAssertEqual(panel.frameIndex(at: (step + 1.9) / 12, fps: 12), index, "until the next frame's first step")
        }
        XCTAssertEqual(panel.frameIndex(at: 1_000.0 / 12, fps: 12), 2, "step 1000 is 998 into a loop of 4, which is its third step")
        XCTAssertEqual(panel.frameIndex(at: 1_002.0 / 12, fps: 12), 1)
        XCTAssertEqual(panel.frameIndex(at: -3, fps: 12), 0, "a time before the panel is its start")

        var uneven = Panel(frames: [PanelFrame(hold: 3), PanelFrame(hold: 1), PanelFrame(hold: 4), PanelFrame(hold: 2)])
        uneven.loopStart = 2
        // Steps 0 to 2 show frame 0 and step 3 frame 1. Then the loop of six steps: four of frame 2, two of frame 3.
        XCTAssertEqual((0..<16).map { uneven.frameIndex(at: Double($0) / 8, fps: 8) }, [0, 0, 0, 1, 2, 2, 2, 2, 3, 3, 2, 2, 2, 2, 3, 3])

        XCTAssertEqual(panel.passLength(fps: 12), 0.5, accuracy: 0.0001, "the lead-in does not change how long one pass is")
        XCTAssertEqual(panel.duration(fps: 12), 0.5, accuracy: 0.0001, "or the panel's length without a voice")
        panel.voiceDuration = 2.0
        XCTAssertEqual(panel.duration(fps: 12), 2.0, "or with one")
        XCTAssertFalse(panel.isAnimatedStill)
    }

    func testLoopStartOnTheLastFrameHoldsItAndOutOfRangeValuesAreClamped() {
        var panel = Panel(frames: [PanelFrame(hold: 2), PanelFrame(hold: 2), PanelFrame(hold: 2)])
        func indices() -> [Int] {
            (0..<8).map { panel.frameIndex(at: Double($0 * 2) / 12, fps: 12) }
        }
        let looping = [0, 1, 2, 0, 1, 2, 0, 1]
        let holding = [0, 1, 2, 2, 2, 2, 2, 2]

        panel.loopStart = 2
        XCTAssertEqual(indices(), holding, "the panel plays through once and holds its last frame")
        XCTAssertEqual(panel.frameIndex(at: 3_600, fps: 12), 2)
        for past in [3, 4, 99, Int.max] {
            panel.loopStart = past
            XCTAssertEqual(indices(), holding, "\(past) is past the last frame and counts as the last frame")
        }
        for negative in [-1, -99, Int.min] {
            panel.loopStart = negative
            XCTAssertEqual(indices(), looping, "\(negative) counts as 0")
        }

        var single = Panel()
        single.loopStart = 5
        XCTAssertEqual(single.frameIndex(at: 3, fps: 12), 0, "a panel with one frame has nothing to loop")
    }

    func testLoopStartOfZeroPlaysAsBefore() {
        let panel = Panel(frames: [PanelFrame(hold: 2), PanelFrame(hold: 4), PanelFrame(hold: 1)])
        XCTAssertEqual(panel.loopStart, 0)
        /// The rule from before the lead-in existed: every frame repeats.
        func before(_ time: Double, fps: Int) -> Int {
            let total = panel.frames.reduce(0) { $0 + $1.hold }
            var step = Int((max(0, time) * Double(fps) + 0.0001).rounded(.down)) % total
            for (index, frame) in panel.frames.enumerated() {
                step -= frame.hold
                if step < 0 { return index }
            }
            return panel.frames.count - 1
        }
        for fps in [8, 12, 30] {
            for time in stride(from: 0.0, through: 6.0, by: 0.013) {
                XCTAssertEqual(panel.frameIndex(at: time, fps: fps), before(time, fps: fps), "at \(time) s and \(fps) steps a second")
            }
        }
        XCTAssertEqual(panel.frameIndex(at: 7.0 / 12.0, fps: 12), 0, "after the last frame the first one shows again")
        XCTAssertEqual(panel.frameIndex(at: 9.5 / 12.0, fps: 12), 1)
    }

    func testLoopStartRoundTripsAndAFileWithoutItLoadsWithZero() throws {
        var project = try projectFromBeforeTheNewKeys()
        XCTAssertEqual(project.panels[0].frames.count, 2)
        XCTAssertEqual(project.panels[0].loopStart, 0, "a panel saved before the lead-in loops from its first frame")

        project.panels[0].loopStart = 1
        project = try store.save(project)
        XCTAssertEqual(try store.load(project.id).panels[0].loopStart, 1)
        XCTAssertEqual(try store.load(project.id).panels, project.panels)
        XCTAssertEqual(try savedPanels(of: project.id)[0]["loopStart"] as? Int, 1, "the key is `loopStart`")

        // A value that no frame answers to is kept as it is and only read as the last frame.
        project.panels[0].loopStart = 7
        project = try store.save(project)
        XCTAssertEqual(try store.load(project.id).panels[0].loopStart, 7)
    }

    func testVideoShowsTheLeadInFrameOnlyAtTheStart() async throws {
        let frames = [PanelFrame(hold: 6), PanelFrame(hold: 6), PanelFrame(hold: 6)]
        var panel = Panel(voiceDuration: 3, frames: frames)
        panel.loopStart = 1
        var project = StoryProject(title: "Lead-in", width: 960, height: 540, panels: [panel])
        project = try store.save(project)
        XCTAssertEqual(project.framesPerSecond, 12)
        try writeColor(to: store.imageURL(project: project.id, panel: frames[0].id), red)
        try writeColor(to: store.imageURL(project: project.id, panel: frames[1].id), blue)
        try writeColor(to: store.imageURL(project: project.id, panel: frames[2].id), yellow)
        // The voice makes the panel three seconds long, six times the half second each frame shows for.
        try writePattern(to: store.voiceURL(project: project.id, panel: panel.id), parts: [(true, 3.0)])

        let output = root.appendingPathComponent("lead-in.mp4")
        try await VideoExporter().export(project: project, store: store, to: output)
        let asset = AVURLAsset(url: output)
        let duration = try await asset.load(.duration).seconds
        XCTAssertEqual(duration, 3.0, accuracy: 0.1)

        func center(at seconds: Double) async throws -> Color {
            try await picture(of: asset, at: seconds).at(x: 0.5, y: 0.5)
        }
        var color = try await center(at: 0.25)
        XCTAssertTrue(isRed(color), "the lead-in frame comes first: \(color)")
        for (time, second) in [(0.75, true), (1.25, false), (1.75, true), (2.25, false), (2.75, true)] {
            color = try await center(at: time)
            XCTAssertTrue(second ? isBlue(color) : isYellow(color), "at \(time) s the loop shows its \(second ? "first" : "second") frame: \(color)")
        }
        for time in stride(from: 0.55, to: 3.0, by: 0.1) {
            color = try await center(at: time)
            XCTAssertFalse(isRed(color), "the lead-in frame does not come back at \(time) s: \(color)")
        }
    }

    // MARK: Voice levels and the mouth

    func testVoiceLevelsAreNearZeroInSilenceAndNearOneInTheTone() throws {
        let take = root.appendingPathComponent("take.m4a")
        try writePattern(to: take, parts: [(false, 1.0), (true, 1.0), (false, 1.0)])
        let levels = VoiceLevels(of: take)
        XCTAssertEqual(VoiceLevels.window, 1.0 / 30.0)
        for time in stride(from: 0.05, through: 0.85, by: 0.05) {
            XCTAssertLessThan(levels.level(at: time), 0.05, "silence before the tone at \(time) s")
        }
        for time in stride(from: 1.15, through: 1.85, by: 0.05) {
            XCTAssertGreaterThan(levels.level(at: time), 0.9, "the tone at \(time) s")
        }
        for time in stride(from: 2.15, through: 2.9, by: 0.05) {
            XCTAssertLessThan(levels.level(at: time), 0.05, "silence after the tone at \(time) s")
        }
        let all = stride(from: 0.0, through: 3.2, by: 0.01).map { levels.level(at: $0) }
        XCTAssertEqual(try XCTUnwrap(all.max()), 1.0, accuracy: 0.0001, "the loudest moment is 1")
        XCTAssertGreaterThanOrEqual(try XCTUnwrap(all.min()), 0)
        XCTAssertEqual(levels.level(at: -0.5), 0, "nothing sounds before the take")
        XCTAssertEqual(levels.level(at: 60), 0, "or after it")
        XCTAssertEqual(levels.level(at: Double.nan), 0)
        XCTAssertEqual(levels.level(at: Double.infinity), 0)

        // The same take at a tenth of the loudness reads the same: levels are measured against the take itself.
        let quiet = root.appendingPathComponent("quiet.m4a")
        try writePattern(to: quiet, parts: [(false, 1.0), (true, 1.0), (false, 1.0)], amplitude: 0.04)
        XCTAssertGreaterThan(VoiceLevels(of: quiet).level(at: 1.5), 0.9)
        XCTAssertLessThan(VoiceLevels(of: quiet).level(at: 0.5), 0.05)

        let silent = root.appendingPathComponent("silent.m4a")
        try writePattern(to: silent, parts: [(false, 1.5)])
        let missing = root.appendingPathComponent("nothing-here.m4a")
        let broken = root.appendingPathComponent("broken.m4a")
        try Data("not a recording".utf8).write(to: broken)
        for (name, url) in [("silent", silent), ("missing", missing), ("unreadable", broken)] {
            let none = VoiceLevels(of: url)
            for time in stride(from: 0.0, through: 2.0, by: 0.1) {
                XCTAssertEqual(none.level(at: time), 0, "a \(name) take is 0 everywhere")
            }
            XCTAssertEqual(none.mouthOpen(frames: 45, framesPerSecond: 30), [Bool](repeating: false, count: 45), "so a \(name) take keeps the mouth closed")
        }
    }

    func testMouthOpensWithTheVoiceAndClosesAfterIt() throws {
        let take = root.appendingPathComponent("take.m4a")
        try writePattern(to: take, parts: [(false, 1.0), (true, 1.0), (false, 1.0)])
        let levels = VoiceLevels(of: take)
        let mouth = levels.mouthOpen(frames: 90, framesPerSecond: 30)
        XCTAssertEqual(mouth.count, 90, "one answer for each video frame")
        XCTAssertFalse(mouth[..<27].contains(true), "closed during the silence")
        XCTAssertFalse(mouth[33..<57].contains(false), "open during the tone")
        XCTAssertFalse(mouth[63...].contains(true), "closed after it")
        XCTAssertEqual(openRuns(in: mouth).count, 1, "and it opens once")

        // The same take seen from a video frame that starts half a second in.
        let later = levels.mouthOpen(frames: 30, framesPerSecond: 30, from: 0.5)
        XCTAssertFalse(later[..<12].contains(true))
        XCTAssertFalse(later[18...].contains(false))

        XCTAssertEqual(levels.mouthOpen(frames: 30, framesPerSecond: 10).count, 30)
        XCTAssertFalse(levels.mouthOpen(frames: 30, framesPerSecond: 10)[12..<19].contains(false), "at ten frames a second the tone covers frames 10 to 19")
        XCTAssertTrue(levels.mouthOpen(frames: 0, framesPerSecond: 30).isEmpty)
        XCTAssertTrue(levels.mouthOpen(frames: -4, framesPerSecond: 30).isEmpty)
        XCTAssertTrue(levels.mouthOpen(frames: 30, framesPerSecond: 0).isEmpty, "no frame rate, no frames")
    }

    func testMouthUsesTwoLevelsAndNeverOpensForLessThanTheMinimum() {
        XCTAssertEqual(VoiceLevels.openLevel, 0.30)
        XCTAssertEqual(VoiceLevels.closeLevel, 0.18)
        XCTAssertEqual(VoiceLevels.minimumOpen, 0.08)

        // One level for each video frame at 30 a second, where the minimum is three frames.
        let made: [Float] = [0, 0.35, 0.1, 0.35, 0.1, 0.1, 0.1, 0.1, 0.5, 0.25, 0.25, 0.25, 0.17, 0.25, 0.29, 0.31, 0.25, 0.25, 0.25, 0.1, 0.1]
        let mouth = VoiceLevels(levels: made, step: 1.0 / 30.0).mouthOpen(frames: made.count, framesPerSecond: 30)
        XCTAssertEqual(mouth, [
            false,
            true, true, true,          // opened by 0.35 and kept open for three frames, though the second is quiet
            false, false, false, false,
            true, true, true, true,    // 0.25 is between the two levels, so an open mouth stays open
            false,                     // 0.17 is under the lower one
            false, false,              // 0.25 and 0.29 do not open a closed mouth
            true, true, true, true,    // 0.31 does
            false, false
        ])

        // Levels that jump about, at several frame rates: every open stretch that does not run into the end of the
        // list lasts the minimum, the mouth only opens on a loud frame and only closes on a quiet one.
        var state: UInt64 = 0x9E37_79B9_7F4A_7C15
        let noise: [Float] = (0..<600).map { _ in
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Float(state >> 40) / Float(1 << 24)
        }
        let levels = VoiceLevels(levels: noise, step: VoiceLevels.window)
        for rate in [10.0, 12.0, 24.0, 25.0, 30.0, 50.0, 60.0] {
            let frames = Int(20 * rate)
            let mouth = levels.mouthOpen(frames: frames, framesPerSecond: rate)
            XCTAssertEqual(mouth.count, frames)
            let runs = openRuns(in: mouth)
            XCTAssertGreaterThan(runs.count, 10, "the mouth opens and closes many times at \(rate) frames a second")
            for run in runs where run.upperBound < frames {
                XCTAssertGreaterThanOrEqual(Double(run.count) / rate, VoiceLevels.minimumOpen - 0.000_001, "open from frame \(run.lowerBound) for \(run.count) frames at \(rate) a second")
                XCTAssertLessThan(levels.level(at: Double(run.upperBound) / rate), VoiceLevels.closeLevel, "it closes on a frame under the lower level")
            }
            for run in runs {
                XCTAssertGreaterThanOrEqual(levels.level(at: Double(run.lowerBound) / rate), VoiceLevels.openLevel, "it opens on a frame at or over the upper level")
            }
        }
        /// The shortest open stretch that ends before the list does.
        func shortest(at rate: Double) -> Int? {
            let frames = Int(20 * rate)
            return openRuns(in: levels.mouthOpen(frames: frames, framesPerSecond: rate)).filter { $0.upperBound < frames }.map(\.count).min()
        }
        XCTAssertEqual(shortest(at: 25), 2, "at 25 frames a second two frames are exactly the minimum")
        XCTAssertEqual(shortest(at: 30), 3, "at 30 two frames would be 0.067 s, so three are the least")
    }

    func testTalkingCutoutShowsItsOpenPictureWhileTheVoiceIsLoud() async throws {
        // Every panel has one cut-out of 240 x 240 in a picture of 960 x 540. Its usual picture is blue.
        func cutout(talks: Bool) -> Cutout {
            Cutout(name: "Keeper", width: 240, height: 240, talks: talks)
        }
        var talking = Panel(voiceDuration: 3)
        // The second cut-out has a second picture left on disk from when it talked.
        let silent = Cutout(name: "Boat", x: 0.12, y: 0.2, width: 120, height: 120)
        talking.cutouts = [cutout(talks: true), silent]
        var noSecondPicture = Panel(voiceDuration: 3)
        noSecondPicture.cutouts = [cutout(talks: true)]
        var turnedOff = Panel(voiceDuration: 3)
        turnedOff.cutouts = [cutout(talks: false)]
        var noVoice = Panel(stillDuration: 1)
        noVoice.cutouts = [cutout(talks: true)]
        // The pitch effect is on here: the mouth is read from the take as recorded and must still follow it.
        var sliding = Panel(voiceDuration: 3, voiceEffect: .high)
        sliding.cutouts = [Cutout(name: "Walker", x: 0.3, y: 0.5, endX: 0.7, endY: 0.5, width: 240, height: 240, flipped: true, talks: true)]
        var project = StoryProject(title: "Talk", width: 960, height: 540, panels: [talking, noSecondPicture, turnedOff, noVoice, sliding])
        project = try store.save(project)
        XCTAssertEqual(project.timeline.map(\.start), [0, 3, 6, 9, 10])

        for panel in project.panels {
            try writeColor(to: store.cutoutURL(project: project.id, cutout: panel.cutouts[0].id), blue)
            if panel.voiceDuration != nil {
                // Silence, a tone through the middle second, silence.
                try writePattern(to: store.voiceURL(project: project.id, panel: panel.id), parts: [(false, 1.0), (true, 1.0), (false, 1.0)])
            }
        }
        for panel in [talking, turnedOff, noVoice] {
            try writeColor(to: store.cutoutOpenURL(project: project.id, cutout: panel.cutouts[0].id), red)
        }
        try writeColor(to: store.cutoutURL(project: project.id, cutout: silent.id), blue)
        try writeColor(to: store.cutoutOpenURL(project: project.id, cutout: silent.id), red)
        // Red on its left half and yellow on its right, to tell which way round it is painted.
        try writeHalves(to: store.cutoutOpenURL(project: project.id, cutout: sliding.cutouts[0].id), left: red, right: yellow)
        XCTAssertFalse(project.panels[0].isAnimatedStill, "the first panel holds still, so it is repainted only when the mouth opens or closes")

        let output = root.appendingPathComponent("talk.mp4")
        try await VideoExporter().export(project: project, store: store, to: output)
        let asset = AVURLAsset(url: output)
        let duration = try await asset.load(.duration).seconds
        XCTAssertEqual(duration, 13.0, accuracy: 0.1)
        func center(at seconds: Double) async throws -> Color {
            try await picture(of: asset, at: seconds).at(x: 0.5, y: 0.5)
        }

        for time in [0.1, 0.5, 0.8] {
            let color = try await center(at: time)
            XCTAssertTrue(isBlue(color), "the mouth is closed in the silence before the tone, at \(time) s: \(color)")
        }
        for time in [1.2, 1.5, 1.8] {
            let color = try await center(at: time)
            XCTAssertTrue(isRed(color), "the open picture shows while the tone sounds, at \(time) s: \(color)")
        }
        for time in [2.2, 2.5, 2.9] {
            let color = try await center(at: time)
            XCTAssertTrue(isBlue(color), "and the usual one comes back after it, at \(time) s: \(color)")
        }
        let open = try await picture(of: asset, at: 1.5)
        XCTAssertTrue(isRed(open.at(x: 0.39, y: 0.3)), "the open picture has the usual one's size: its top left corner")
        XCTAssertTrue(isRed(open.at(x: 0.61, y: 0.7)), "and its bottom right corner")
        XCTAssertTrue(isWhite(open.at(x: 0.35, y: 0.5)), "and no more")
        XCTAssertTrue(isWhite(open.at(x: 0.65, y: 0.5)))
        XCTAssertFalse(open.has(isBlue, x: 0.3...0.7, y: 0...1), "the usual picture is not under or beside it")
        XCTAssertTrue(isBlue(open.at(x: 0.12, y: 0.2)), "a cut-out on the same panel that does not talk keeps its usual picture")

        for time in [3.5, 4.5, 5.5] {
            let color = try await center(at: time)
            XCTAssertTrue(isBlue(color), "without the second picture on disk the cut-out is painted as before, at \(time) s: \(color)")
        }
        for time in [6.5, 7.5, 8.5] {
            let color = try await center(at: time)
            XCTAssertTrue(isBlue(color), "with talking off the second picture is left alone, at \(time) s: \(color)")
        }
        let quiet = try await center(at: 9.5)
        XCTAssertTrue(isBlue(quiet), "a panel without a voice keeps the mouth closed: \(quiet)")

        // The last panel's cut-out slides from 0.3 to 0.7 of the width in three seconds and is flipped.
        let before = try await picture(of: asset, at: 10.5)
        XCTAssertTrue(isBlue(before.at(x: 0.3 + 0.4 / 6, y: 0.5)), "closed and a sixth of the way along")
        XCTAssertFalse(before.has(isRed, x: 0...1, y: 0...1))
        let during = try await picture(of: asset, at: 11.5)
        XCTAssertTrue(isYellow(during.at(x: 0.44, y: 0.5)), "open half way along, and flipped as the usual picture is: the right half is on the left")
        XCTAssertTrue(isRed(during.at(x: 0.56, y: 0.5)), "and the left half on the right")
        XCTAssertTrue(isWhite(during.at(x: 0.3, y: 0.5)), "it is where the slide has taken it, not where it started")
        XCTAssertFalse(during.has(isBlue, x: 0...1, y: 0...1))
        let after = try await picture(of: asset, at: 12.5)
        XCTAssertTrue(isBlue(after.at(x: 0.3 + 0.4 * 5 / 6, y: 0.5)), "closed again further along")
        XCTAssertFalse(after.has(isRed, x: 0...1, y: 0...1))

        for index in project.panels.indices {
            let still = Pixels(try StillExporter.image(project: project, store: store, panel: index, frame: 0, caption: false))
            XCTAssertFalse(still.has({ self.isRed($0) || self.isYellow($0) }, x: 0...1, y: 0...1), "the still of panel \(index + 1) never shows the open picture")
            XCTAssertTrue(still.has(isBlue, x: 0...1, y: 0.45...0.55), "it shows the usual one")
        }
    }

    func testTalksRoundTripsAndAFileWithoutItLoadsAsFalse() throws {
        var project = try projectFromBeforeTheNewKeys()
        let old = try XCTUnwrap(project.panels[0].cutouts.first)
        XCTAssertEqual(old.name, "Boat")
        XCTAssertFalse(old.talks, "a cut-out saved before talking does not talk")
        XCTAssertFalse(Cutout(name: "New", width: 10, height: 10).talks)

        let talker = Cutout(name: "Keeper", x: 0.2, y: 0.6, endX: 0.8, endY: 0.6, width: 320, height: 480, scale: 1.5, flipped: true, talks: true)
        project.panels[0].cutouts = [old, talker]
        project = try store.save(project)
        XCTAssertEqual(try store.load(project.id).panels[0].cutouts, [old, talker])
        let written = try XCTUnwrap(try savedPanels(of: project.id)[0]["cutouts"] as? [[String: Any]])
        XCTAssertEqual(written.map { $0["talks"] as? Bool }, [false, true], "the key is `talks`")
        var still = Panel()
        still.cutouts = [talker]
        still.cutouts[0].endX = nil
        XCTAssertFalse(still.isAnimatedStill, "a mouth is not a pan, zoom or slide")
    }

    func testTrashingAPanelTakesTheOpenPictureAlongAndRestoringBringsItBack() throws {
        let talker = Cutout(name: "Keeper", width: 300, height: 200, talks: true)
        // Talking was turned off for this one, and its second picture is still on disk.
        let quiet = Cutout(name: "Boat", width: 300, height: 200)
        var panel = Panel(text: "A hill")
        panel.cutouts = [talker, quiet]
        let other = Cutout(name: "Kite", width: 100, height: 100, talks: true)
        var second = Panel(text: "A kite")
        second.cutouts = [other]
        var project = StoryProject(title: "Hill", panels: [panel, second])
        project = try store.save(project)
        let home = store.directory(for: project.id)
        XCTAssertEqual(store.cutoutOpenURL(project: project.id, cutout: talker.id).path, home.path + "/cutouts/\(talker.id.uuidString).open.png")

        let own = [talker, quiet].flatMap { ["cutouts/\($0.id.uuidString).png", "cutouts/\($0.id.uuidString).open.png"] }
        let others = ["project.json", "cutouts/\(other.id.uuidString).png", "cutouts/\(other.id.uuidString).open.png"]
        for (number, path) in (own + others.dropFirst()).enumerated() {
            let file = home.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data([UInt8(number), 9, UInt8(number)]).write(to: file)
        }
        let before = try contents(of: home)
        XCTAssertEqual(before.count, 7)

        let entry = try store.moveToTrash(panel: project.panels[0], index: 0, label: "Panel 1.1", project: project.id)
        let left = try contents(of: home).filter { !$0.key.hasPrefix("trash/") }
        XCTAssertEqual(Set(left.keys), Set(others), "both pictures of both cut-outs are gone from the project, the other panel's stay")
        var trashed = try contents(of: store.trashDirectory(project: project.id, entry: entry.id))
        XCTAssertNotNil(trashed.removeValue(forKey: "entry.json"))
        XCTAssertEqual(trashed, before.filter { own.contains($0.key) }, "the open pictures are in the trash under the paths they had, byte for byte")
        XCTAssertEqual(entry.panel?.cutouts.map(\.talks), [true, false], "and the entry remembers which cut-out talks")

        try store.restoreFiles(of: entry, project: project.id)
        XCTAssertEqual(try contents(of: home), before, "restoring brings every picture back, byte for byte")
        XCTAssertEqual(try Data(contentsOf: store.cutoutOpenURL(project: project.id, cutout: talker.id)), before["cutouts/\(talker.id.uuidString).open.png"])

        store.deletePanelFiles(project: project.id, panel: project.panels[0])
        XCTAssertEqual(Set(try contents(of: home).keys), Set(others), "deleting for good takes the same files the trash took")
    }

    // MARK: Tall cut

    func testTallCutIsKeptWithTheProjectAndAFileWithoutItLoadsAsFalse() async throws {
        XCTAssertGreaterThanOrEqual(StoryProject.currentFormat, 6, "0.7.0 cannot read the new bubble kinds and would drop the other new keys, so sync and restore there must leave these files alone")
        let old = try projectFromBeforeTheNewKeys()
        XCTAssertEqual(old.formatVersion, StoryProject.currentFormat, "a format 5 file is the current format once loaded")
        XCTAssertFalse(old.tallCut, "a project saved before the choice was kept is exported as drawn")
        XCTAssertFalse(StoryProject(title: "New").tallCut)
        for template in ProjectTemplate.allCases {
            XCTAssertFalse(template.make(title: template.name).tallCut, template.name)
        }

        var project = StoryProject(title: "Tall", width: 640, height: 360, panels: [Panel(stillDuration: 0.5)])
        project.tallCut = true
        project = try store.save(project)
        let loaded = try store.load(project.id)
        XCTAssertTrue(loaded.tallCut)
        XCTAssertEqual(loaded.panels, project.panels)
        XCTAssertEqual(try savedProject(project.id)["shape"] as? String, "tall", "the choice is saved under `shape` as the case's name")
        XCTAssertNil(try savedProject(project.id)["tallCut"], "and no longer as a key of its own")
        XCTAssertTrue(loaded.onlyPanel(loaded.panels[0].id).tallCut, "a part of the project played on its own keeps the choice")

        project.tallCut = false
        project = try store.save(project)
        XCTAssertFalse(try store.load(project.id).tallCut)

        // The exporter does not read the choice: the caller hands it the shape.
        project.tallCut = true
        project = try store.save(project)
        let asDrawn = try await VideoExporter().export(project: project, store: store, to: root.appendingPathComponent("as-drawn.mp4"))
        XCTAssertEqual([asDrawn.width, asDrawn.height], [640, 360])
        let tall = try await VideoExporter(shape: .tall).export(project: project, store: store, to: root.appendingPathComponent("tall.mp4"))
        XCTAssertEqual([tall.width, tall.height], [202, 360])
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

        /// The pixel at fractions of the width and height from the top left.
        func at(x: Double, y: Double) -> Color {
            let column = min(max(Int(x * Double(width)), 0), width - 1)
            let row = min(max(Int(y * Double(height)), 0), height - 1)
            let index = (row * width + column) * 4
            return (Int(bytes[index]), Int(bytes[index + 1]), Int(bytes[index + 2]), Int(bytes[index + 3]))
        }

        /// True when a pixel of the rectangle, given in fractions of the width and height, passes the test.
        /// Every fourth pixel is looked at, which is enough for the blocks of color these tests paint.
        func has(_ test: (Color) -> Bool, x: ClosedRange<Double>, y: ClosedRange<Double>) -> Bool {
            for row in stride(from: Int(y.lowerBound * Double(height)), to: Int(y.upperBound * Double(height)), by: 4) {
                for column in stride(from: Int(x.lowerBound * Double(width)), to: Int(x.upperBound * Double(width)), by: 4) where test(at(x: (Double(column) + 0.5) / Double(width), y: (Double(row) + 0.5) / Double(height))) {
                    return true
                }
            }
            return false
        }
    }

    private let red = (0.9, 0.1, 0.1)
    private let blue = (0.1, 0.1, 0.9)
    private let yellow = (0.9, 0.8, 0.2)

    private func isWhite(_ c: Color) -> Bool {
        c.a > 250 && c.r > 215 && c.g > 215 && c.b > 215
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

    /// The stretches of `true` in a list, as ranges of positions.
    private func openRuns(in mouth: [Bool]) -> [Range<Int>] {
        var runs: [Range<Int>] = []
        var begun: Int?
        for (index, open) in mouth.enumerated() {
            if open {
                if begun == nil { begun = index }
            } else if let start = begun {
                runs.append(start..<index)
                begun = nil
            }
        }
        if let start = begun {
            runs.append(start..<mouth.count)
        }
        return runs
    }

    /// The video's picture at a time, read back exactly at that time.
    private func picture(of asset: AVURLAsset, at seconds: Double) async throws -> Pixels {
        let generator = AVAssetImageGenerator(asset: asset)
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        return Pixels(try await generator.image(at: CMTime(seconds: seconds, preferredTimescale: 600)).image)
    }

    /// A project file as version 0.7.0 wrote it, before any of the keys tested here existed, saved to the store and
    /// loaded from it: one panel with two frames, a cut-out and a bubble.
    private func projectFromBeforeTheNewKeys() throws -> StoryProject {
        let id = UUID()
        let scene = UUID()
        let panel = UUID()
        let old = """
        {"createdAt":"2026-12-22T21:01:32.414Z","formatVersion":5,"framesPerSecond":12,"height":1080,"id":"\(id.uuidString)",
         "scenes":[{"id":"\(scene.uuidString)","title":"Scene 1"}],
         "panels":[{"id":"\(panel.uuidString)","sceneID":"\(scene.uuidString)","text":"A hill","stillDuration":2,"voiceEffect":"normal",
                    "frames":[{"id":"\(panel.uuidString)","hold":2},{"id":"\(UUID().uuidString)","hold":3}],"motion":"none","sounds":[],
                    "cutouts":[{"id":"\(UUID().uuidString)","name":"Boat","x":0.5,"y":0.5,"width":300,"height":200,"scale":1,"flipped":false}],
                    "bubbles":[{"id":"\(UUID().uuidString)","text":"Hello","style":"speech","x":0.4,"y":0.3,"width":0.32,"size":0.055,"tailX":0.34,"tailY":0.46}]}],
         "titleCard":{"enabled":false,"text":"","secondLine":"","seconds":3},"endCard":{"enabled":false,"text":"The end","secondLine":"","seconds":3},
         "showCaptions":false,"title":"Hill","updatedAt":"2026-12-22T21:01:46.814Z","width":1920}
        """
        try FileManager.default.createDirectory(at: store.directory(for: id), withIntermediateDirectories: true)
        try Data(old.utf8).write(to: store.projectFile(id))
        return try store.load(id)
    }

    /// project.json as it is on disk, to check the names of the keys.
    private func savedProject(_ id: UUID) throws -> [String: Any] {
        try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(contentsOf: store.projectFile(id))) as? [String: Any])
    }

    private func savedPanels(of id: UUID) throws -> [[String: Any]] {
        try XCTUnwrap(try savedProject(id)["panels"] as? [[String: Any]])
    }

    private func savedBubbles(of id: UUID) throws -> [[String: Any]] {
        try XCTUnwrap(try savedPanels(of: id)[0]["bubbles"] as? [[String: Any]])
    }

    /// Every file under a folder: its path inside the folder and what it holds.
    private func contents(of folder: URL) throws -> [String: Data] {
        var files: [String: Data] = [:]
        for path in try FileManager.default.subpathsOfDirectory(atPath: folder.path) {
            let url = folder.appendingPathComponent(path)
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory), !isDirectory.boolValue else { continue }
            files[path] = try Data(contentsOf: url)
        }
        return files
    }

    private func writeColor(to url: URL, _ color: (Double, Double, Double)) throws {
        try writeHalves(to: url, left: color, right: color)
    }

    /// A picture of 400 x 300 with one color on its left half and another on its right.
    private func writeHalves(to url: URL, left: (Double, Double, Double), right: (Double, Double, Double)) throws {
        let context = CGContext(data: nil, width: 400, height: 300, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(red: left.0, green: left.1, blue: left.2, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 200, height: 300))
        context.setFillColor(CGColor(red: right.0, green: right.1, blue: right.2, alpha: 1))
        context.fill(CGRect(x: 200, y: 0, width: 200, height: 300))
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let type = url.pathExtension == "jpg" ? "public.jpeg" : "public.png"
        let destination = try XCTUnwrap(CGImageDestinationCreateWithURL(url as CFURL, type as CFString, 1, nil))
        CGImageDestinationAddImage(destination, try XCTUnwrap(context.makeImage()), nil)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
    }

    /// A recording made of stretches of tone (true) and silence (false).
    private func writePattern(to url: URL, parts: [(Bool, Double)], amplitude: Double = 0.4) throws {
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
                samples[position + index] = sound ? Float(sin(2 * Double.pi * 330 * Double(index) / sampleRate) * amplitude) : 0
            }
            position += count
        }
        let settings: [String: Any] = [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: sampleRate, AVNumberOfChannelsKey: 1]
        let file = try AVAudioFile(forWriting: url, settings: settings, commonFormat: .pcmFormatFloat32, interleaved: false)
        try file.write(from: buffer)
    }
}
