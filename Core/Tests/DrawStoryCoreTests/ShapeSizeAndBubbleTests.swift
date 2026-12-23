import AVFoundation
import CoreGraphics
import ImageIO
import XCTest
@testable import DrawStoryCore

final class ShapeSizeAndBubbleTests: XCTestCase {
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

    // MARK: Tall cut

    func testTallCutShowsTheMiddleColumnOfAWideProject() async throws {
        XCTAssertTrue(VideoShape.tall.size(width: 1920, height: 1080) == (608, 1080), "1080 x 9 / 16 is 607.5, and the nearest even number is 608")
        XCTAssertTrue(VideoShape.tall.size(width: 1080, height: 1920) == (1080, 1920), "a 9:16 project is left as drawn")
        XCTAssertTrue(VideoShape.tall.size(width: 720, height: 1920) == (720, 1920), "and so is a narrower one")
        XCTAssertTrue(VideoShape.asDrawn.size(width: 1920, height: 1080) == (1920, 1080))
        XCTAssertEqual(VideoExporter().shape, .asDrawn)

        var project = StoryProject(title: "Wide", panels: [Panel(stillDuration: 1)])
        project = try store.save(project)
        XCTAssertEqual([project.width, project.height], [1920, 1080])
        // A red block across the middle tenth of the picture and a blue one on its far left edge.
        try writeBlocks(to: store.imageURL(project: project.id, panel: project.panels[0].id), [(0.45...0.55, red), (0.0...0.1, blue)])

        let output = root.appendingPathComponent("tall.mp4")
        let made = try await VideoExporter(shape: .tall).export(project: project, store: store, to: output)
        XCTAssertEqual([made.width, made.height], [608, 1080])
        XCTAssertEqual(made.bytes, try fileSize(output))
        let asset = AVURLAsset(url: output)
        let tracks = try await asset.loadTracks(withMediaType: .video)
        XCTAssertEqual(tracks.count, 1)
        let size = try await tracks[0].load(.naturalSize)
        XCTAssertEqual(size, CGSize(width: 608, height: 1080))
        let duration = try await asset.load(.duration).seconds
        XCTAssertEqual(duration, 1.0, accuracy: 0.1)

        let tall = try await picture(of: asset, at: 0.5)
        XCTAssertEqual([tall.width, tall.height], [608, 1080])
        XCTAssertTrue(isRed(tall.at(x: 0.5, y: 0.5)), "the block at the picture's center is at the output's center")
        // The block is 192 of the picture's 1920 pixels wide, which is 0.342 to 0.658 of the 608 that are left.
        XCTAssertTrue(isRed(tall.at(x: 0.36, y: 0.5)), "the picture is cut, not squeezed: the block keeps its width in pixels")
        XCTAssertTrue(isRed(tall.at(x: 0.64, y: 0.5)))
        XCTAssertTrue(isWhite(tall.at(x: 0.31, y: 0.5)))
        XCTAssertTrue(isWhite(tall.at(x: 0.69, y: 0.5)))
        XCTAssertTrue(isWhite(tall.at(x: 0.5, y: 0.35)), "and its height")
        XCTAssertTrue(isRed(tall.at(x: 0.5, y: 0.45)))
        XCTAssertTrue(isWhite(tall.at(x: 0.02, y: 0.5)), "the block on the picture's left edge is not in the output")
        XCTAssertFalse(tall.has(isBlue, x: 0...1, y: 0...1))

        let wideOutput = root.appendingPathComponent("wide.mp4")
        let wideMade = try await VideoExporter().export(project: project, store: store, to: wideOutput)
        XCTAssertEqual([wideMade.width, wideMade.height], [1920, 1080], "as drawn is unchanged")
        let wide = try await picture(of: AVURLAsset(url: wideOutput), at: 0.5)
        XCTAssertEqual([wide.width, wide.height], [1920, 1080])
        XCTAssertTrue(isBlue(wide.at(x: 0.05, y: 0.5)))
        XCTAssertTrue(isRed(wide.at(x: 0.5, y: 0.5)))
        XCTAssertTrue(isRed(wide.at(x: 0.46, y: 0.5)))
        XCTAssertTrue(isWhite(wide.at(x: 0.44, y: 0.5)))

        var narrow = StoryProject(title: "Narrow", width: 1080, height: 1920, panels: [Panel(stillDuration: 0.5)])
        narrow = try store.save(narrow)
        let narrowMade = try await VideoExporter(shape: .tall).export(project: narrow, store: store, to: root.appendingPathComponent("narrow.mp4"))
        XCTAssertEqual([narrowMade.width, narrowMade.height], [1080, 1920], "a project that is already tall is exported as drawn")
    }

    func testSquareCutShowsTheMiddleOfAWideProject() async throws {
        XCTAssertTrue(VideoShape.square.size(width: 1920, height: 1080) == (1080, 1080))
        XCTAssertTrue(VideoShape.square.size(width: 1080, height: 1920) == (1080, 1920), "a tall project is left as drawn")
        XCTAssertTrue(VideoShape.square.size(width: 1080, height: 1080) == (1080, 1080), "and so is a square one")
        XCTAssertTrue(VideoShape.square.size(width: 1920, height: 1081) == (1080, 1081), "the column's width is even")
        XCTAssertEqual(VideoShape.square.label, "Square 1:1")

        var project = StoryProject(title: "Wide", panels: [Panel(stillDuration: 1)])
        XCTAssertEqual(project.shape, .asDrawn)
        project.shape = .square
        XCTAssertTrue(project.squareCut)
        XCTAssertFalse(project.tallCut)
        project = try store.save(project)
        XCTAssertEqual(try store.load(project.id).shape, .square, "the choice is kept with the project")
        project.shape = .tall
        XCTAssertFalse(project.squareCut, "one cut at a time")
        XCTAssertTrue(project.tallCut)
        project.shape = .square
        var both = project
        both.tallCut = true
        XCTAssertEqual(both.shape, .tall, "the two cuts read and set the one stored shape, so the cut set last is the shape")
        XCTAssertFalse(both.squareCut)
        both.squareCut = false
        XCTAssertEqual(both.shape, .tall, "turning off a cut that is not the shape changes nothing")
        both.shape = .asDrawn
        XCTAssertFalse(both.tallCut || both.squareCut)

        // A red block across the middle tenth of the picture and a blue one on its far left edge.
        try writeBlocks(to: store.imageURL(project: project.id, panel: project.panels[0].id), [(0.45...0.55, red), (0.0...0.1, blue)])
        let output = root.appendingPathComponent("square.mp4")
        let made = try await VideoExporter(shape: .square).export(project: project, store: store, to: output)
        XCTAssertEqual([made.width, made.height], [1080, 1080])
        let asset = AVURLAsset(url: output)
        let size = try await asset.loadTracks(withMediaType: .video)[0].load(.naturalSize)
        XCTAssertEqual(size, CGSize(width: 1080, height: 1080))
        let square = try await picture(of: asset, at: 0.5)
        XCTAssertEqual([square.width, square.height], [1080, 1080])
        XCTAssertTrue(isRed(square.at(x: 0.5, y: 0.5)), "the block at the picture's center is at the output's center")
        // The block is 192 of the picture's 1920 pixels wide, which is 0.411 to 0.589 of the 1080 that are left.
        XCTAssertTrue(isRed(square.at(x: 0.43, y: 0.5)), "the picture is cut, not squeezed: the block keeps its width in pixels")
        XCTAssertTrue(isRed(square.at(x: 0.57, y: 0.5)))
        XCTAssertTrue(isWhite(square.at(x: 0.38, y: 0.5)))
        XCTAssertTrue(isWhite(square.at(x: 0.62, y: 0.5)))
        XCTAssertFalse(square.has(isBlue, x: 0...1, y: 0...1), "the block on the picture's left edge is not in the output")

        var narrow = StoryProject(title: "Narrow", width: 1080, height: 1920, panels: [Panel(stillDuration: 0.5)])
        narrow = try store.save(narrow)
        let narrowMade = try await VideoExporter(shape: .square).export(project: narrow, store: store, to: root.appendingPathComponent("narrow-square.mp4"))
        XCTAssertEqual([narrowMade.width, narrowMade.height], [1080, 1920], "a tall project is exported as drawn")
    }

    func testTallCutKeepsCutoutsBubblesPanCaptionAndCardsInTheColumn() async throws {
        var staged = Panel(text: "She came back to the lighthouse before the storm.", stillDuration: 1)
        staged.frames[0].photo = .picture
        let middle = Cutout(name: "Middle", x: 0.5, y: 0.5, width: 200, height: 200)
        let edge = Cutout(name: "Edge", x: 0.1, y: 0.5, width: 200, height: 200)
        staged.cutouts = [middle, edge]
        staged.bubbles = [Bubble(style: .speech, x: 0.5, y: 0.25, tailX: 0.5, tailY: 0.25), Bubble(style: .speech, x: 0.05, y: 0.25, tailX: 0.05, tailY: 0.25)]
        var sliding = Panel(stillDuration: 1)
        sliding.motion = .slideRight
        var project = StoryProject(title: "Column", panels: [staged, sliding])
        project.titleCard = TextCard(enabled: true, text: "Hill and kite and sea", seconds: 1)
        project.showCaptions = true
        project = try store.save(project)

        try writeColor(to: store.photoURL(project: project.id, frame: staged.frames[0].id), yellow)
        try writeColor(to: store.cutoutURL(project: project.id, cutout: middle.id), red)
        try writeColor(to: store.cutoutURL(project: project.id, cutout: edge.id), blue)
        // A dark block just inside the left edge of the middle column, which starts 656 pixels into the picture.
        try writeBlocks(to: store.imageURL(project: project.id, panel: sliding.id), [(0.35...0.37, dark)])

        let output = root.appendingPathComponent("column.mp4")
        let made = try await VideoExporter(shape: .tall).export(project: project, store: store, to: output)
        XCTAssertEqual([made.width, made.height], [608, 1080])
        let asset = AVURLAsset(url: output)

        let card = try await picture(of: asset, at: 0.5)
        XCTAssertTrue(card.has(isDark, x: 0.2...0.8, y: 0.3...0.7), "the title is on the card")
        XCTAssertFalse(card.has(isDark, x: 0...0.05, y: 0...1), "and wraps inside the narrow frame: nothing of it is cut off on the left")
        XCTAssertFalse(card.has(isDark, x: 0.95...1, y: 0...1), "or on the right")

        let first = try await picture(of: asset, at: 1.5)
        XCTAssertTrue(isRed(first.at(x: 0.5, y: 0.5)), "the cut-out at the picture's center is at the output's center")
        XCTAssertTrue(isRed(first.at(x: 0.36, y: 0.5)), "at its own size: 200 of 608 pixels")
        XCTAssertTrue(isYellow(first.at(x: 0.3, y: 0.5)), "with the photo around it")
        XCTAssertFalse(first.has(isBlue, x: 0...1, y: 0...1), "the cut-out near the picture's left edge is cut away")
        XCTAssertTrue(isWhite(first.at(x: 0.5, y: 0.25)), "the bubble in the middle of the picture is in the middle of the output")
        XCTAssertTrue(isYellow(first.at(x: 0.7, y: 0.25)))
        XCTAssertTrue(isYellow(first.at(x: 0.05, y: 0.25)), "the bubble near the picture's left edge is cut away, not moved into view")
        XCTAssertTrue(first.has(isDark, x: 0.2...0.8, y: 0.895...0.905), "the caption bar is over the bottom")
        XCTAssertTrue(first.has(isDark, x: 0.3...0.7, y: 0.825...0.835), "and has more than one line, because the caption is wrapped to the narrow frame")
        XCTAssertFalse(first.has(isDark, x: 0...0.02, y: 0.7...1), "so the bar ends before the frame does on the left")
        XCTAssertFalse(first.has(isDark, x: 0.98...1, y: 0.7...1), "and on the right")

        // The slide shows 85 percent of the column and moves across the other 15: the block starts 0.06 from the left.
        let start = try await picture(of: asset, at: 2.04)
        XCTAssertTrue(isDark(start.at(x: 0.06, y: 0.5)), "a pan moves inside the column, not across the whole picture")
        XCTAssertFalse(start.has(isDark, x: 0.15...1, y: 0.45...0.55))
        let end = try await picture(of: asset, at: 2.95)
        XCTAssertFalse(end.has(isDark, x: 0...1, y: 0.45...0.55), "by the end the block has left the column")
    }

    // MARK: Size limit

    func testSizeLimitGivesASmallerFileThatStillHasPictureAndSound() async throws {
        let (project, voiced) = try busyProject()
        XCTAssertEqual(project.totalDuration, 6.0, accuracy: 0.0001)
        XCTAssertNil(VideoExporter().maxBytes)

        let freeOutput = root.appendingPathComponent("free.mp4")
        let free = try await VideoExporter().export(project: project, store: store, to: freeOutput)
        XCTAssertEqual([free.width, free.height], [1920, 1080], "without a limit the video has the project's size")
        XCTAssertEqual(free.bytes, try fileSize(freeOutput))
        let limit = 400_000
        XCTAssertGreaterThan(free.bytes, limit * 4, "so the limit below asks for a real reduction")

        let output = root.appendingPathComponent("limited.mp4")
        let reported = Reported()
        let made = try await VideoExporter(maxBytes: limit).export(project: project, store: store, to: output) { reported.add($0) }
        XCTAssertLessThanOrEqual(made.bytes, limit)
        XCTAssertEqual(made.bytes, try fileSize(output), "the size that is returned is the file's")
        XCTAssertGreaterThan(made.bytes, limit / 2, "most of what the limit allows is used")
        XCTAssertLessThan(made.width, 1920, "this little room is not enough for the full size")
        XCTAssertEqual([made.width % 2, made.height % 2], [0, 0], "both sides stay even")
        XCTAssertEqual(Double(made.width) / Double(made.height), 1920.0 / 1080.0, accuracy: 0.01, "and the shape stays")

        let asset = AVURLAsset(url: output)
        let duration = try await asset.load(.duration).seconds
        XCTAssertEqual(duration, 6.0, accuracy: 0.15)
        let videoTracks = try await asset.loadTracks(withMediaType: .video)
        let audioTracks = try await asset.loadTracks(withMediaType: .audio)
        XCTAssertEqual(videoTracks.count, 1)
        XCTAssertEqual(audioTracks.count, 1)
        let size = try await videoTracks[0].load(.naturalSize)
        XCTAssertEqual(size, CGSize(width: made.width, height: made.height))

        let frame = try await picture(of: asset, at: 0.5)
        XCTAssertTrue(isRed(frame.at(x: 0.5, y: 0.5)), "the smaller picture shows the whole frame, with the cut-out still at its center")
        XCTAssertFalse(isRed(frame.at(x: 0.2, y: 0.5)))
        let sound = try await samples(of: asset)
        XCTAssertGreaterThan(level(sound, from: voiced.lowerBound + 0.3, to: voiced.upperBound - 0.3), 0.2, "the voice is in it at its own loudness")
        XCTAssertGreaterThan(level(sound, from: 0.3, to: 1.7), 0.1, "and so is the music")

        XCTAssertEqual(reported.values.last, 1.0)
        XCTAssertEqual(reported.values, reported.values.sorted(), "progress never goes back, also when the picture is encoded a second time")
    }

    func testSizeLimitThatCannotBeMetThrowsAndLeavesNoFile() async throws {
        var panel = Panel(stillDuration: 2)
        panel.motion = .zoomIn
        panel.frames[0].photo = .picture
        var project = StoryProject(title: "Too much", panels: [panel])
        project = try store.save(project)
        try writeBusyPhoto(to: store.photoURL(project: project.id, frame: panel.frames[0].id), seed: 1)

        // Without sound: even the smallest size, tried three times, is far over 3,000 bytes.
        let output = root.appendingPathComponent("Exports/never.mp4")
        do {
            try await VideoExporter(maxBytes: 3_000).export(project: project, store: store, to: output)
            XCTFail("expected an error")
        } catch let error as SizeLimitError {
            guard case .cannotFit(let limit, let smallest, let width, let height) = error else { return XCTFail("wrong error: \(error)") }
            XCTAssertEqual(limit, 3_000)
            XCTAssertGreaterThan(smallest, 3_000)
            XCTAssertEqual([width, height], [480, 270], "the smallest file was made at a quarter of the size")
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: output.path))

        // With sound: the music alone is larger than the limit, so no picture is encoded at all.
        let music = SoundClip(name: "Hum", duration: 2)
        project.music = music
        project = try store.save(project)
        try writeTone(to: store.soundURL(project: project.id, sound: music.id), seconds: 2, amplitude: 0.4, frequency: 220)
        do {
            try await VideoExporter(maxBytes: 3_000).export(project: project, store: store, to: output)
            XCTFail("expected an error")
        } catch let error as SizeLimitError {
            guard case .noRoomForPicture(let limit, let sound) = error else { return XCTFail("wrong error: \(error)") }
            XCTAssertEqual(limit, 3_000)
            XCTAssertGreaterThan(sound, 3_000)
            XCTAssertEqual(error.localizedDescription, "The sound alone takes \(SizeLimitError.text(sound)), which leaves no room for the picture under a limit of 3.0 KB. Set a higher limit or make the video shorter.")
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: output.path))

        let kept = root.appendingPathComponent("kept.mp4")
        try Data("earlier export".utf8).write(to: kept)
        do {
            try await VideoExporter(maxBytes: 3_000).export(project: project, store: store, to: kept)
            XCTFail("expected an error")
        } catch is SizeLimitError {
        }
        XCTAssertEqual(try Data(contentsOf: kept), Data("earlier export".utf8), "a file that was already there is not touched by an export that fails")

        XCTAssertEqual(SizeLimitError.cannotFit(limit: 300_000, smallest: 412_345, width: 480, height: 270).localizedDescription, "The video came out at 412.3 KB at its smallest (480 x 270), which is over the limit of 300.0 KB. Set a higher limit or make the video shorter.")
        XCTAssertEqual(SizeLimitError.noRoomForPicture(limit: 10_485_760, sound: 12_000_000).localizedDescription, "The sound alone takes 12.00 MB, which leaves no room for the picture under a limit of 10.49 MB. Set a higher limit or make the video shorter.")
        XCTAssertEqual(SizeLimitError.noRoomForPicture(limit: 0, sound: 0).localizedDescription, "A limit of 0 bytes leaves no room for a video. Set a higher limit.")
    }

    func testAddingSoundDoesNotEncodeThePictureAgain() async throws {
        var panel = Panel(stillDuration: 1)
        panel.motion = .zoomIn
        panel.frames[0].photo = .picture
        var project = StoryProject(title: "Once", panels: [panel])
        project = try store.save(project)
        try writeBusyPhoto(to: store.photoURL(project: project.id, frame: panel.frames[0].id), seed: 2)

        let silentOutput = root.appendingPathComponent("silent.mp4")
        let silent = try await VideoExporter().export(project: project, store: store, to: silentOutput)
        let music = SoundClip(name: "Hum", duration: 1)
        project.music = music
        project = try store.save(project)
        try writeTone(to: store.soundURL(project: project.id, sound: music.id), seconds: 1, amplitude: 0.4, frequency: 220)
        let output = root.appendingPathComponent("sounding.mp4")
        let sounding = try await VideoExporter().export(project: project, store: store, to: output)

        // The picture is encoded by the same settings both times, so its bytes are the same when the sound is only
        // joined on. A second encoding of the picture would give it a size of its own.
        let before = try await AVURLAsset(url: silentOutput).loadTracks(withMediaType: .video)[0].load(.totalSampleDataLength)
        let after = try await AVURLAsset(url: output).loadTracks(withMediaType: .video)[0].load(.totalSampleDataLength)
        XCTAssertGreaterThan(before, 100_000)
        XCTAssertEqual(Double(after), Double(before), accuracy: Double(before) * 0.01, "the picture's bytes are the ones the encoder wrote")
        XCTAssertGreaterThan(sounding.bytes, silent.bytes)
        XCTAssertLessThan(sounding.bytes - silent.bytes, 30_000, "the file grows by one second of sound and nothing else")
    }

    func testSoundThatStartsLateStaysInItsPlace() async throws {
        let quiet = Panel(stillDuration: 2)
        let spoken = Panel(voiceDuration: 1)
        var project = StoryProject(title: "Late", panels: [quiet, spoken])
        project = try store.save(project)
        try writeTone(to: store.voiceURL(project: project.id, panel: spoken.id), seconds: 1, amplitude: 0.4, frequency: 500)

        let output = root.appendingPathComponent("late.mp4")
        try await VideoExporter().export(project: project, store: store, to: output)
        let asset = AVURLAsset(url: output)
        let duration = try await asset.load(.duration).seconds
        XCTAssertEqual(duration, 3.0, accuracy: 0.1)
        let audioTracks = try await asset.loadTracks(withMediaType: .audio)
        XCTAssertEqual(audioTracks.count, 1)

        // The sound is mixed into a file of its own before it is joined to the picture. The silence before the first
        // sound must come along, or the voice would play two seconds early.
        let sound = try await samples(of: asset)
        XCTAssertLessThan(level(sound, from: 0.2, to: 1.8), 0.01, "nothing sounds during the first panel")
        XCTAssertEqual(level(sound, from: 2.2, to: 2.8), 0.4 / 2.0.squareRoot(), accuracy: 0.05, "the voice plays in its own panel")
        let begins = Double(sound.firstIndex { abs($0) > 0.05 } ?? 0) / 44_100
        XCTAssertEqual(begins, 2.0, accuracy: 0.02, "and starts with it")
    }

    // MARK: Bubbles

    func testProjectWithoutBubblesLoadsAndBubblesRoundTrip() throws {
        XCTAssertGreaterThanOrEqual(StoryProject.currentFormat, 6)
        let id = UUID()
        let scene = UUID()
        let panel = UUID()
        let old = """
        {"createdAt":"2026-12-22T21:01:32.414Z","formatVersion":4,"framesPerSecond":12,"height":1080,"id":"\(id.uuidString)",
         "scenes":[{"id":"\(scene.uuidString)","title":"Scene 1"}],
         "panels":[{"id":"\(panel.uuidString)","sceneID":"\(scene.uuidString)","text":"A hill","stillDuration":2,"voiceEffect":"normal",
                    "frames":[{"id":"\(panel.uuidString)","hold":2}],"motion":"zoomIn","sounds":[],"cutouts":[]}],
         "showCaptions":true,"title":"Hill","updatedAt":"2026-12-22T21:01:46.814Z","width":1920}
        """
        try FileManager.default.createDirectory(at: store.directory(for: id), withIntermediateDirectories: true)
        try Data(old.utf8).write(to: store.projectFile(id))
        var project = try store.load(id)
        XCTAssertEqual(project.formatVersion, StoryProject.currentFormat)
        XCTAssertEqual(project.panels[0].motion, .zoomIn)
        XCTAssertTrue(project.panels[0].bubbles.isEmpty, "a file from before bubbles loads with none")
        XCTAssertTrue(Panel().bubbles.isEmpty)

        let fresh = Bubble(x: 0.4, y: 0.3)
        XCTAssertEqual(fresh.style, .speech)
        XCTAssertEqual(fresh.text, "")
        XCTAssertEqual([fresh.width, fresh.size], [0.32, 0.055])
        XCTAssertTrue(fresh.tailX < 0.4 && fresh.tailX > 0.3, "the tail starts a little to the left of the center")
        XCTAssertTrue(fresh.tailY > 0.3 && fresh.tailY < 0.5, "and a little below it")

        let speech = Bubble(text: "She came back!", style: .speech, x: 0.3, y: 0.25, width: 0.4, size: 0.07, tailX: 0.2, tailY: 0.6)
        let plain = Bubble(text: "Later", style: .plain, x: 0.7, y: 0.8)
        project.panels[0].bubbles = [speech, plain]
        project = try store.save(project)
        let loaded = try store.load(id)
        XCTAssertEqual(loaded.panels[0].bubbles, [speech, plain], "bubbles come back as they were written, in order")
        XCTAssertEqual(loaded.panels, project.panels)
        var still = Panel()
        still.bubbles = [speech]
        XCTAssertFalse(still.isAnimatedStill, "a bubble holds still, so its panel is still painted once")
    }

    func testSpeechBubbleHasAWhiteBodyDarkWordsAndATail() throws {
        let bubble = Bubble(text: "Hello", style: .speech, x: 0.5, y: 0.4, tailX: 0.3, tailY: 0.75)
        let overlay = try XCTUnwrap(BubbleLayout.overlay(bubbles: [bubble], width: 1920, height: 1080))
        XCTAssertEqual([overlay.width, overlay.height], [1920, 1080])
        let pixels = Pixels(overlay)
        let body = BubbleLayout.bodyRect(of: bubble, width: 1920, height: 1080)
        let line = 0.055 * 1080

        XCTAssertTrue(isWhite(pixels.at(body.minX + line * 0.35, body.midY)), "the body is white between its edge and the words")
        XCTAssertTrue(isWhite(pixels.at(body.midX, body.minY + line * 0.2)), "and above them")
        XCTAssertTrue(pixels.has(isDark, in: CGRect(x: body.minX + line * 0.6, y: body.midY - 2, width: body.width - line * 1.2, height: 4)), "the words are dark")
        XCTAssertTrue(isDark(pixels.at(body.minX + 2, body.midY)), "the body has a dark outline")
        XCTAssertTrue(isDark(pixels.at(body.midX, body.minY + 2)))
        XCTAssertTrue(isClear(pixels.at(body.minX - 6, body.midY)), "and ends at its rectangle")
        XCTAssertTrue(isClear(pixels.at(body.midX, body.minY - 6)))

        // Along the line from the body's center to the point the tail points at.
        let center = CGPoint(x: 0.5 * 1920, y: 0.4 * 1080)
        let point = CGPoint(x: 0.3 * 1920, y: 0.75 * 1080)
        func along(_ part: Double) -> Color {
            pixels.at(center.x + (point.x - center.x) * part, center.y + (point.y - center.y) * part)
        }
        XCTAssertFalse(body.contains(point))
        XCTAssertTrue(isWhite(along(0.6)), "the tail is white inside")
        XCTAssertFalse(isClear(along(0.9)), "and reaches toward its point")
        XCTAssertTrue(isClear(along(1.05)), "without going past it")
        XCTAssertTrue(isClear(along(-0.6)), "there is no tail on the other side")

        var tucked = bubble
        tucked.tailX = 0.51
        tucked.tailY = 0.41
        let plainBody = Pixels(try XCTUnwrap(BubbleLayout.overlay(bubbles: [tucked], width: 1920, height: 1080)))
        XCTAssertEqual(BubbleLayout.bodyRect(of: tucked, width: 1920, height: 1080), body, "the tail is not part of the body's rectangle")
        XCTAssertTrue(isWhite(plainBody.at(body.minX + line * 0.35, body.midY)))
        XCTAssertFalse(plainBody.has({ !isClear($0) }, in: CGRect(x: 0, y: body.maxY + 4, width: 1920, height: 1080 - body.maxY - 4)), "a point inside the body gives no tail")

        let fresh = Bubble(text: "Hello", x: 0.5, y: 0.4)
        let usual = Pixels(try XCTUnwrap(BubbleLayout.overlay(bubbles: [fresh], width: 1920, height: 1080)))
        XCTAssertFalse(isClear(usual.at(0.5 * 1920 + (fresh.tailX - 0.5) * 1920 * 0.9, 0.4 * 1080 + (fresh.tailY - 0.4) * 1080 * 0.9)), "a new bubble has a tail that points down and to the left")
    }

    func testPlainTextPaintsDarkLettersWithAWhiteEdgeAndNoBody() throws {
        let bubble = Bubble(text: "MMM", style: .plain, x: 0.5, y: 0.5, size: 0.1)
        let pixels = Pixels(try XCTUnwrap(BubbleLayout.overlay(bubbles: [bubble], width: 1920, height: 1080)))
        let body = BubbleLayout.bodyRect(of: bubble, width: 1920, height: 1080)
        let line = 0.1 * 1080

        let row = body.midY
        let firstDark = try XCTUnwrap(stride(from: body.minX, to: body.maxX, by: 1).first { isDark(pixels.at($0, row)) }, "the letters are dark")
        XCTAssertTrue(isWhite(pixels.at(firstDark - 4, row)), "with a white edge around them")
        XCTAssertTrue(isClear(pixels.at(firstDark - line * 0.08 - 8, row)), "the edge is 0.08 of a line wide, and there is no body behind the words")
        XCTAssertTrue(pixels.has(isClear, in: body.insetBy(dx: line * 0.2, dy: line * 0.2)), "the picture shows between the letters")
        XCTAssertFalse(pixels.has({ !isClear($0) }, in: CGRect(x: 0, y: 0, width: body.minX - 2, height: 1080)), "nothing is painted beside the block of words")
        XCTAssertFalse(pixels.has({ !isClear($0) }, in: CGRect(x: 0, y: 0, width: 1920, height: body.minY - 2)), "or above it")

        let empty = Bubble(text: "  ", style: .plain, x: 0.5, y: 0.5)
        let nothing = Pixels(try XCTUnwrap(BubbleLayout.overlay(bubbles: [empty], width: 480, height: 270)))
        XCTAssertFalse(nothing.has({ !isClear($0) }, x: 0...1, y: 0...1), "plain text without words paints nothing")
        XCTAssertGreaterThan(BubbleLayout.bodyRect(of: empty, width: 480, height: 270).width, 0.055 * 270, "but still has a rectangle to pick it up by")
    }

    func testOverlayIsSeeThroughAwayFromTheBubbles() throws {
        let bubble = Bubble(text: "Hi", style: .speech, x: 0.25, y: 0.25)
        let pixels = Pixels(try XCTUnwrap(BubbleLayout.overlay(bubbles: [bubble], width: 960, height: 540)))
        XCTAssertEqual([pixels.width, pixels.height], [960, 540])
        let body = BubbleLayout.bodyRect(of: bubble, width: 960, height: 540)
        XCTAssertTrue(isWhite(pixels.at(body.minX + 0.055 * 540 * 0.35, body.midY)))
        // Everything the bubble paints lies in its body or between the body and the point of its tail.
        let tail = CGRect(x: bubble.tailX * 960, y: bubble.tailY * 540, width: 0, height: 0)
        let painted = body.union(tail).insetBy(dx: -3, dy: -3)
        var stray = 0
        for y in 0..<540 {
            for x in 0..<960 where !painted.contains(CGPoint(x: x, y: y)) && !isClear(pixels.at(Double(x), Double(y))) {
                stray += 1
            }
        }
        XCTAssertEqual(stray, 0, "every pixel away from the bubble is see-through")

        let none = Pixels(try XCTUnwrap(BubbleLayout.overlay(bubbles: [], width: 96, height: 54)))
        XCTAssertFalse(none.has({ !isClear($0) }, x: 0...1, y: 0...1), "without bubbles the whole picture is see-through")
        XCTAssertNil(BubbleLayout.overlay(bubbles: [bubble], width: 0, height: 540))
    }

    func testLayoutRectangleHoldsTheCenterAndFollowsTheWords() {
        let line = 0.055 * 1080
        let bubbles = [
            Bubble(text: "", style: .speech, x: 0.5, y: 0.5),
            Bubble(text: "", style: .plain, x: 0.2, y: 0.8),
            Bubble(text: "Hello", style: .speech, x: 0.3, y: 0.25),
            Bubble(text: "Hello", style: .plain, x: 0.9, y: 0.1),
            Bubble(text: "She came back to the lighthouse before the storm.", style: .speech, x: 0.6, y: 0.6)
        ]
        for bubble in bubbles {
            let rect = BubbleLayout.bodyRect(of: bubble, width: 1920, height: 1080)
            XCTAssertTrue(rect.contains(CGPoint(x: bubble.x * 1920, y: bubble.y * 1080)), "\(bubble.style) \"\(bubble.text)\" holds its center")
            XCTAssertEqual(rect.midX, bubble.x * 1920, accuracy: 1)
            XCTAssertEqual(rect.midY, bubble.y * 1080, accuracy: 1, "y counts from the top, as in the model")
            XCTAssertGreaterThanOrEqual(rect.width, line, "even without words there is something to see and pick up")
            XCTAssertGreaterThanOrEqual(rect.height, line)
        }

        let word = BubbleLayout.bodyRect(of: bubbles[3], width: 1920, height: 1080)
        XCTAssertEqual(word.height, line * 1.16, accuracy: 3, "one line of text is `size` of the picture's height, plus the white edge above and below")
        XCTAssertGreaterThan(BubbleLayout.bodyRect(of: bubbles[2], width: 1920, height: 1080).height, word.height, "a speech body leaves room around the words")

        let long = BubbleLayout.bodyRect(of: bubbles[4], width: 1920, height: 1080)
        XCTAssertLessThanOrEqual(long.width, 0.32 * 1920 + line * 1.2 + 1, "the words wrap at `width` of the picture's width")
        XCTAssertGreaterThan(long.height, line * 3, "so a long text takes several lines")
        var roomy = bubbles[4]
        roomy.width = 0.8
        let wide = BubbleLayout.bodyRect(of: roomy, width: 1920, height: 1080)
        XCTAssertGreaterThan(wide.width, long.width)
        XCTAssertLessThan(wide.height, long.height, "more width means fewer lines")
        var large = bubbles[2]
        large.size = 0.11
        XCTAssertEqual(BubbleLayout.bodyRect(of: large, width: 1920, height: 1080).height, BubbleLayout.bodyRect(of: bubbles[2], width: 1920, height: 1080).height * 2, accuracy: 4, "twice the size is twice as high")

        let half = BubbleLayout.bodyRect(of: bubbles[2], width: 960, height: 540)
        let full = BubbleLayout.bodyRect(of: bubbles[2], width: 1920, height: 1080)
        XCTAssertEqual(half.minX * 2, full.minX, accuracy: 3, "a bubble is laid out in shares of the picture, so it is the same at every size")
        XCTAssertEqual(half.minY * 2, full.minY, accuracy: 3)
        XCTAssertEqual(half.width * 2, full.width, accuracy: 4)
        XCTAssertEqual(half.height * 2, full.height, accuracy: 4)
    }

    func testOverlayMatchesWhatTheStillPaints() throws {
        var panel = Panel()
        panel.bubbles = [
            Bubble(text: "She came back to the lighthouse.", style: .speech, x: 0.35, y: 0.3, tailX: 0.2, tailY: 0.8),
            Bubble(text: "Later that day", style: .plain, x: 0.7, y: 0.75, size: 0.09)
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
        XCTAssertGreaterThan(painted, 20_000, "both bubbles are in the overlay")
        XCTAssertEqual(different, 0, "the overlay over a white page is the still picture, pixel for pixel")
    }

    func testBubblesShowInTheVideoTheStillAndTheGIF() async throws {
        var staged = Panel(text: "She came back to the lighthouse.", stillDuration: 1)
        staged.frames[0].photo = .picture
        let board = Cutout(name: "Board", x: 0.3, y: 0.3, width: 400, height: 300)
        staged.cutouts = [board]
        let onBoard = Bubble(style: .speech, x: 0.3, y: 0.3, tailX: 0.3, tailY: 0.3)
        let low = Bubble(style: .speech, x: 0.5, y: 0.86, tailX: 0.5, tailY: 0.86)
        let words = Bubble(text: "MMM", style: .plain, x: 0.75, y: 0.3, size: 0.1)
        staged.bubbles = [onBoard, low, words]
        var zoomed = Panel(stillDuration: 1)
        zoomed.frames[0].photo = .picture
        zoomed.motion = .zoomIn
        zoomed.bubbles = [Bubble(style: .speech, x: 0.045, y: 0.5, tailX: 0.045, tailY: 0.5)]
        var project = StoryProject(title: "Bubbles", panels: [staged, zoomed])
        project.showCaptions = true
        project = try store.save(project)
        try writeColor(to: store.photoURL(project: project.id, frame: staged.frames[0].id), yellow)
        try writeColor(to: store.photoURL(project: project.id, frame: zoomed.frames[0].id), yellow)
        try writeColor(to: store.cutoutURL(project: project.id, cutout: board.id), red)

        let line = 0.055 * 1080
        let lowBody = BubbleLayout.bodyRect(of: low, width: 1920, height: 1080)
        let wordsBody = BubbleLayout.bodyRect(of: words, width: 1920, height: 1080)
        func check(_ pixels: Pixels, _ what: String) throws {
            XCTAssertEqual([pixels.width, pixels.height], [1920, 1080], what)
            XCTAssertTrue(isWhite(pixels.at(x: 0.3, y: 0.3)), "\(what): the bubble is over the cut-out")
            XCTAssertTrue(isRed(pixels.at(x: 0.36, y: 0.3)), "\(what): the cut-out shows around it")
            XCTAssertTrue(isYellow(pixels.at(x: 0.5, y: 0.6)), "\(what): and the photo around both")
            XCTAssertTrue(isWhite(pixels.at(lowBody.midX, lowBody.minY + line * 0.3)), "\(what): the low bubble's top is above the caption bar")
            XCTAssertTrue(pixels.has(isDark, in: CGRect(x: lowBody.minX + line * 0.3, y: lowBody.maxY - line * 0.3 - 2, width: lowBody.width - line * 0.6, height: 4)), "\(what): the caption bar is painted over its lower part")
            let row = wordsBody.midY
            let firstDark = try XCTUnwrap(stride(from: wordsBody.minX, to: wordsBody.maxX, by: 1).first { isDark(pixels.at($0, row)) }, "\(what): the plain words are dark")
            XCTAssertTrue(isWhite(pixels.at(firstDark - 4, row)), "\(what): with their white edge")
            XCTAssertTrue(isYellow(pixels.at(firstDark - 24, row)), "\(what): and the photo right beside them")
        }

        let output = root.appendingPathComponent("bubbles.mp4")
        try await VideoExporter().export(project: project, store: store, to: output)
        let asset = AVURLAsset(url: output)
        try check(try await picture(of: asset, at: 0.5), "video")
        try check(Pixels(try StillExporter.image(project: project, store: store, panel: 0, frame: 0, caption: true)), "still")

        let start = try await picture(of: asset, at: 1.03)
        XCTAssertTrue(isWhite(start.at(x: 0.045, y: 0.5)), "the bubble on the left edge is in view when the zoom starts")
        let end = try await picture(of: asset, at: 1.95)
        XCTAssertFalse(end.has(isWhite, x: 0...0.2, y: 0.45...0.55), "and is out of view at its end: bubbles move with the picture")
        XCTAssertTrue(isYellow(end.at(x: 0.045, y: 0.5)))

        let gif = root.appendingPathComponent("bubbles.gif")
        try await GIFExporter().export(project: project.onlyPanel(staged.id), store: store, to: gif)
        let source = try XCTUnwrap(CGImageSourceCreateWithURL(gif as CFURL, nil))
        let first = Pixels(try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil)))
        XCTAssertTrue(isWhite(first.at(x: 0.3, y: 0.3)), "the GIF is made from the video, so the bubble is in it")
        XCTAssertTrue(isRed(first.at(x: 0.36, y: 0.3)))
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

        /// True when a pixel of the rectangle, given in pixels from the top left, passes the test.
        func has(_ test: (Color) -> Bool, in rect: CGRect) -> Bool {
            for y in stride(from: rect.minY, to: rect.maxY, by: 1) {
                for x in stride(from: rect.minX, to: rect.maxX, by: 1) where test(at(x, y)) {
                    return true
                }
            }
            return false
        }

        /// The same for a rectangle given in fractions of the width and height.
        func has(_ test: (Color) -> Bool, x: ClosedRange<Double>, y: ClosedRange<Double>) -> Bool {
            has(test, in: CGRect(x: x.lowerBound * Double(width), y: y.lowerBound * Double(height), width: (x.upperBound - x.lowerBound) * Double(width), height: (y.upperBound - y.lowerBound) * Double(height)))
        }
    }

    private final class Reported: @unchecked Sendable {
        private let lock = NSLock()
        private var all: [Double] = []
        func add(_ value: Double) { lock.lock(); all.append(value); lock.unlock() }
        var values: [Double] { lock.lock(); defer { lock.unlock() }; return all }
    }

    private let red = (0.9, 0.1, 0.1)
    private let blue = (0.1, 0.1, 0.9)
    private let yellow = (0.9, 0.8, 0.2)
    private let dark = (0.1, 0.1, 0.1)

    private func isWhite(_ c: Color) -> Bool {
        c.a > 250 && c.r > 215 && c.g > 215 && c.b > 215
    }

    private func isDark(_ c: Color) -> Bool {
        c.a > 250 && c.r < 90 && c.g < 90 && c.b < 90
    }

    private func isClear(_ c: Color) -> Bool {
        c.a == 0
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

    private func fileSize(_ url: URL) throws -> Int {
        try XCTUnwrap(try FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int)
    }

    /// The video's picture at a time, read back exactly at that time.
    private func picture(of asset: AVURLAsset, at seconds: Double) async throws -> Pixels {
        let generator = AVAssetImageGenerator(asset: asset)
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        return Pixels(try await generator.image(at: CMTime(seconds: seconds, preferredTimescale: 600)).image)
    }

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

    /// A saved project of six seconds that is hard to make small: three panels with a detailed photo each, all of
    /// them moving, a red cut-out in the middle of the first, a voice on the second and music under everything.
    /// Returns the project and the stretch of the video the voice covers.
    private func busyProject() throws -> (StoryProject, ClosedRange<Double>) {
        var first = Panel(stillDuration: 2)
        first.motion = .zoomIn
        let mark = Cutout(name: "Mark", width: 400, height: 400)
        first.cutouts = [mark]
        var second = Panel(voiceDuration: 2)
        second.motion = .slideLeft
        var third = Panel(stillDuration: 2)
        third.motion = .zoomOut
        var project = StoryProject(title: "Busy", panels: [first, second, third])
        for index in project.panels.indices {
            project.panels[index].frames[0].photo = .picture
        }
        let music = SoundClip(name: "Hum", duration: 1.5, volume: 0.5)
        project.music = music
        project = try store.save(project)
        for (index, panel) in project.panels.enumerated() {
            try writeBusyPhoto(to: store.photoURL(project: project.id, frame: panel.frames[0].id), seed: UInt64(index + 1))
        }
        try writeColor(to: store.cutoutURL(project: project.id, cutout: mark.id), red)
        try writeTone(to: store.soundURL(project: project.id, sound: music.id), seconds: 1.5, amplitude: 0.4, frequency: 220)
        try writeTone(to: store.voiceURL(project: project.id, panel: second.id), seconds: 2, amplitude: 0.4, frequency: 500)
        return (project, 2.0...4.0)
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

    private func writeColor(to url: URL, _ color: (Double, Double, Double)) throws {
        let context = CGContext(data: nil, width: 400, height: 300, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(red: color.0, green: color.1, blue: color.2, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 400, height: 300))
        try write(context.makeImage()!, to: url)
    }

    /// A photo of soft blobs in every color. Stretched over the frame and moved by a pan or zoom, it costs the encoder many bits.
    private func writeBusyPhoto(to url: URL, seed: UInt64) throws {
        let width = 96
        let height = 54
        var state = seed &* 0x9E37_79B9_7F4A_7C15
        var bytes = [UInt8](repeating: 255, count: width * height * 4)
        for index in 0..<(width * height) {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            bytes[index * 4] = UInt8(truncatingIfNeeded: state >> 33)
            bytes[index * 4 + 1] = UInt8(truncatingIfNeeded: state >> 41)
            bytes[index * 4 + 2] = UInt8(truncatingIfNeeded: state >> 49)
        }
        let image = bytes.withUnsafeMutableBytes { raw -> CGImage in
            let context = CGContext(data: raw.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
            return context.makeImage()!
        }
        try write(image, to: url)
    }

    private func write(_ image: CGImage, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let type = url.pathExtension == "jpg" ? "public.jpeg" : "public.png"
        let destination = try XCTUnwrap(CGImageDestinationCreateWithURL(url as CFURL, type as CFString, 1, nil))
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
