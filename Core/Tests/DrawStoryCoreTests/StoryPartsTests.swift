import CoreGraphics
import XCTest
@testable import DrawStoryCore

/// Actions, wiggles, blinks, the cast, script lines, shots and words that jump out.
final class StoryPartsTests: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("drawstory-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    // MARK: Actions

    func testAnActionShowsItsPicturesInOrderAndOverAndOver() {
        let action = Cutout(name: "Wave", width: 200, height: 300, extraFrames: 2, frameHold: 2)
        // 12 steps a second, 2 steps a picture: a new picture every sixth of a second.
        XCTAssertEqual((0..<8).map { action.actionFrame(at: Double($0) / 6, fps: 12) }, [0, 1, 2, 0, 1, 2, 0, 1])
        XCTAssertEqual(action.passLength(fps: 12), 0.5, accuracy: 0.0001)
        XCTAssertTrue(action.isLively)
    }

    func testAnActionSetToPlayOnceOrTwiceStaysOnItsLastPicture() {
        var action = Cutout(name: "Jump", width: 200, height: 300, extraFrames: 3, frameHold: 1, plays: 1)
        XCTAssertEqual((0..<7).map { action.actionFrame(at: Double($0) / 12, fps: 12) }, [0, 1, 2, 3, 3, 3, 3])
        action.plays = 2
        XCTAssertEqual((0..<10).map { action.actionFrame(at: Double($0) / 12, fps: 12) }, [0, 1, 2, 3, 0, 1, 2, 3, 3, 3])
    }

    func testACutoutFromAnOlderFileIsNoActionAndWildNumbersAreBroughtInside() throws {
        let plain = #"{"id":"\#(UUID().uuidString)","name":"Kite","x":0.5,"y":0.5,"width":100,"height":100,"scale":1,"flipped":false}"#
        let older = try JSONDecoder().decode(Cutout.self, from: Data(plain.utf8))
        XCTAssertEqual(older.extraFrames, 0)
        XCTAssertEqual(older.frameHold, 2)
        XCTAssertEqual(older.wiggle, .none)
        XCTAssertFalse(older.blinks)
        XCTAssertNil(older.member)
        XCTAssertFalse(older.isLively)
        XCTAssertEqual(older.actionFrame(at: 3, fps: 12), 0)

        let wild = plain.dropLast() + #","extraFrames":-4,"frameHold":900,"plays":-1,"wiggle":"spin"}"#
        let read = try JSONDecoder().decode(Cutout.self, from: Data(wild.utf8))
        XCTAssertEqual(read.extraFrames, 0)
        XCTAssertEqual(read.frameHold, Cutout.longestHold)
        XCTAssertEqual(read.plays, 0)
        XCTAssertEqual(read.wiggle, .none, "a wiggle this version does not know reads as none")

        let action = Cutout(name: "Wave", width: 10, height: 10, extraFrames: 4, frameHold: 3, plays: 2, wiggle: .sway, blinks: true, member: UUID())
        XCTAssertEqual(try JSONDecoder().decode(Cutout.self, from: JSONEncoder().encode(action)), action)
    }

    func testAPanelWithAnActionIsPaintedAgainForEveryVideoFrame() {
        var panel = Panel()
        panel.cutouts = [Cutout(name: "Kite", width: 10, height: 10)]
        XCTAssertFalse(panel.isAnimatedStill)
        panel.cutouts[0].wiggle = .bob
        XCTAssertTrue(panel.isAnimatedStill)
    }

    func testThePainterShowsTheActionsPictureThatIsDue() throws {
        let first = try picture(width: 10), second = try picture(width: 20), third = try picture(width: 30)
        let action = Cutout(name: "Wave", width: 100, height: 100, extraFrames: 2, frameHold: 1)
        func shown(_ time: Double) -> Int {
            FramePainter.placed([action], images: [first], frames: [[second, third]], at: 0, time: time, fps: 12).first?.image.width ?? 0
        }
        XCTAssertEqual([0, 1, 2, 3].map { shown(Double($0) / 12) }, [10, 20, 30, 10])
        // A picture that is missing on disk shows the last one there is, not nothing.
        XCTAssertEqual(FramePainter.placed([action], images: [first], frames: [[second]], at: 0, time: 2.0 / 12, fps: 12).first?.image.width, 20)
        XCTAssertEqual(FramePainter.placed([action], images: [first], frames: [], at: 0, time: 2.0 / 12, fps: 12).first?.image.width, 10)
    }

    // MARK: Wiggles and blinks

    func testEveryWiggleStartsWhereTheCutoutWasPlaced() {
        for wiggle in CutoutWiggle.allCases {
            let cutout = Cutout(name: "Boat", width: 300, height: 200, wiggle: wiggle)
            let start = cutout.wiggleOffset(at: 0)
            XCTAssertEqual(start.dx, 0, accuracy: 0.0001, wiggle.rawValue)
            XCTAssertEqual(start.dy, 0, accuracy: 0.0001, wiggle.rawValue)
            XCTAssertEqual(start.turn, 0, accuracy: 0.0001, wiggle.rawValue)
            XCTAssertFalse(wiggle.label.isEmpty)
        }
    }

    func testABobGoesUpAndDownASwayTurnsAndAShakeJumpsAboutInsideItsReach() {
        let bob = Cutout(name: "Boat", width: 300, height: 200, scale: 2, wiggle: .bob)
        let heights = stride(from: 0.0, to: 2.4, by: 0.05).map { bob.wiggleOffset(at: $0).dy }
        XCTAssertEqual(heights.max() ?? 0, 0.035 * 400, accuracy: 0.5, "3.5 percent of its height as shown")
        XCTAssertEqual(heights.min() ?? 0, -0.035 * 400, accuracy: 0.5)
        XCTAssertEqual(bob.wiggleOffset(at: 0.4).dx, 0)

        let sway = Cutout(name: "Tree", width: 300, height: 200, wiggle: .sway)
        let turns = stride(from: 0.0, to: 3.6, by: 0.05).map { sway.wiggleOffset(at: $0).turn }
        XCTAssertEqual(turns.max() ?? 0, 5 * Double.pi / 180, accuracy: 0.002)
        XCTAssertEqual(turns.min() ?? 0, -5 * Double.pi / 180, accuracy: 0.002)

        let shake = Cutout(name: "Pow", width: 300, height: 200, wiggle: .shake)
        let places = (1..<40).map { shake.wiggleOffset(at: Double($0) / 12 + 0.01) }
        XCTAssertTrue(places.allSatisfy { abs($0.dx) <= 6.001 && abs($0.dy) <= 6.001 }, "2 percent of its longer side")
        XCTAssertGreaterThan(Set(places.map { Int($0.dx * 100) }).count, 20, "it does not stand still")
        let again = shake.wiggleOffset(at: 7.0 / 12 + 0.01)
        XCTAssertEqual(again.dx, places[6].dx, "the same on every run, so two exports of one story match")
    }

    func testABlinkingCutoutShutsItsEyesForAMomentEveryFewSecondsAndNeverAtTheStart() {
        for _ in 0..<40 {
            let cutout = Cutout(name: "Anna", width: 100, height: 100, blinks: true)
            XCTAssertFalse(cutout.isBlinking(at: 0), "a still shows the eyes open")
            let shut = stride(from: 0.0, to: Cutout.blinkEvery * 5, by: 0.01).filter { cutout.isBlinking(at: $0) }.count
            XCTAssertEqual(Double(shut) * 0.01, Cutout.blinkLength * 5, accuracy: 0.06)
        }
        XCTAssertFalse(Cutout(name: "Kite", width: 1, height: 1).isBlinking(at: 3.1))
    }

    func testThePainterShowsShutEyesWhileBlinkingAndTheOpenMouthOtherwise() throws {
        let usual = try picture(width: 10), open = try picture(width: 20), shut = try picture(width: 30)
        let cutout = Cutout(name: "Anna", width: 100, height: 100, talks: true, blinks: true)
        let blink = try XCTUnwrap(stride(from: 0.0, to: 4, by: 0.01).first { cutout.isBlinking(at: $0) })
        XCTAssertEqual(FramePainter.placed([cutout], images: [usual], open: [open], shut: [shut], at: 0, time: blink).first?.image.width, 30)
        XCTAssertEqual(FramePainter.placed([cutout], images: [usual], open: [open], shut: [shut], at: 0, time: 0).first?.image.width, 20)
        XCTAssertEqual(FramePainter.placed([cutout], images: [usual], shut: [nil], at: 0, time: blink).first?.image.width, 10, "without the picture it stays as it is")
    }

    func testAWiggleReachesThePainter() throws {
        let cutout = Cutout(name: "Boat", width: 100, height: 100, wiggle: .bob)
        let placed = try XCTUnwrap(FramePainter.placed([cutout], images: [try picture(width: 10)], at: 0, time: 0.3).first)
        XCTAssertEqual(placed.dy, cutout.wiggleOffset(at: 0.3).dy)
        XCTAssertNotEqual(placed.dy, 0)
    }

    // MARK: Whose line it is

    func testOnlyTheSpeakersMouthMovesWhenThePanelHasASpeaker() {
        let anna = UUID(), ben = UUID()
        var panel = Panel(voiceDuration: 2)
        let a = Cutout(name: "Anna", width: 1, height: 1, talks: true, member: anna)
        let b = Cutout(name: "Ben", width: 1, height: 1, talks: true, member: ben)
        let prop = Cutout(name: "Parrot", width: 1, height: 1, talks: true)
        let mute = Cutout(name: "Tree", width: 1, height: 1)
        XCTAssertTrue(panel.mouthMoves(for: a), "with no speaker set every talking cut-out talks, as before")
        XCTAssertTrue(panel.mouthMoves(for: b))
        panel.speaker = ben
        XCTAssertFalse(panel.mouthMoves(for: a))
        XCTAssertTrue(panel.mouthMoves(for: b))
        XCTAssertTrue(panel.mouthMoves(for: prop), "a talking cut-out that is no cast member still talks")
        XCTAssertFalse(panel.mouthMoves(for: mute))
    }

    func testAPanelKeepsItsSpeakerAndHowTheLineIsSaid() throws {
        var panel = Panel(text: "Same time tomorrow?")
        panel.speaker = UUID()
        panel.lineForm = .whispered
        let read = try JSONDecoder().decode(Panel.self, from: JSONEncoder().encode(panel))
        XCTAssertEqual(read.speaker, panel.speaker)
        XCTAssertEqual(read.lineForm, .whispered)
        let older = try JSONDecoder().decode(Panel.self, from: Data(#"{"id":"\#(UUID().uuidString)","lineForm":"sung"}"#.utf8))
        XCTAssertNil(older.speaker)
        XCTAssertEqual(older.lineForm, .said)
        XCTAssertEqual(LineForm.allCases.map(\.bubbleStyle), [.speech, .thought, .shout, .whisper, .box])
    }

    // MARK: Script lines

    func testAScriptGivesOneLineForEachParagraphWithItsSpeaker() {
        let script = """
        ANNA: Same time tomorrow?

        Ben (thinks): She forgot the kite.
        Old Man Jo (shouting): Get off my hill!
        anna (whispers): Run.

        NARRATOR: The next day it rained.
        [The wind picks up.]

        A plain paragraph
        that runs over two lines.
        """
        XCTAssertEqual(ScriptLines.parse(script), [
            ScriptLine(speaker: "Anna", form: .said, text: "Same time tomorrow?"),
            ScriptLine(speaker: "Ben", form: .thought, text: "She forgot the kite."),
            ScriptLine(speaker: "Old Man Jo", form: .shouted, text: "Get off my hill!"),
            ScriptLine(speaker: "anna", form: .whispered, text: "Run."),
            ScriptLine(form: .told, text: "The next day it rained."),
            ScriptLine(form: .told, text: "The wind picks up."),
            ScriptLine(text: "A plain paragraph that runs over two lines.")
        ])
    }

    func testAColonInsideASentenceOrAnAddressIsNoSpeaker() {
        XCTAssertEqual(ScriptLines.parse("She told him and me and the dog: go home."), [ScriptLine(text: "She told him and me and the dog: go home.")])
        XCTAssertEqual(ScriptLines.parse("Well, then: no."), [ScriptLine(text: "Well, then: no.")])
        XCTAssertEqual(ScriptLines.parse("https://example.com"), [ScriptLine(text: "https://example.com")])
        XCTAssertEqual(ScriptLines.parse("ANNA:"), [ScriptLine(text: "ANNA:")], "a name with no words is kept as text")
        XCTAssertEqual(ScriptLines.parse("  \n\n \r\n"), [])
        XCTAssertEqual(ScriptLines.parse("ANNA: One.\r\nBEN: Two."), [ScriptLine(speaker: "Anna", text: "One."), ScriptLine(speaker: "Ben", text: "Two.")])
    }

    func testAScriptsNameFindsTheCastMemberWhateverItsCapitals() {
        let cast = [CastMember(name: "Anna", width: 1, height: 1), CastMember(name: "Old Man Jo", width: 1, height: 1)]
        XCTAssertEqual(ScriptLines.member(named: "ANNA", in: cast)?.id, cast[0].id)
        XCTAssertEqual(ScriptLines.member(named: " old man jo ", in: cast)?.id, cast[1].id)
        XCTAssertNil(ScriptLines.member(named: "Ben", in: cast))
    }

    // MARK: Shots

    func testACloseShotShowsWhatItIsAskedToWithRoomAround() throws {
        let anna = CGRect(x: 0.2, y: 0.5, width: 0.1, height: 0.3)
        let ben = CGRect(x: 0.6, y: 0.5, width: 0.1, height: 0.3)
        let one = try XCTUnwrap(Shots.close(on: [anna]))
        XCTAssertEqual(one.x, 0.25, accuracy: 0.0001)
        XCTAssertEqual(one.y, 0.65, accuracy: 0.0001)
        XCTAssertEqual(one.width, 0.39, accuracy: 0.0001, "her height and 30 percent more")
        let both = try XCTUnwrap(Shots.close(on: [anna, ben]))
        XCTAssertEqual(both.x, 0.45, accuracy: 0.0001)
        XCTAssertEqual(both.width, 0.65, accuracy: 0.0001)
        XCTAssertEqual(try XCTUnwrap(Shots.close(on: [CGRect(x: 0.5, y: 0.5, width: 0.01, height: 0.01)])).width, Panel.closeWidths.lowerBound, "never closer than a panel can go")
        XCTAssertEqual(try XCTUnwrap(Shots.close(on: [CGRect(x: 0, y: 0, width: 1, height: 1)])).width, Panel.closeWidths.upperBound)
        XCTAssertNil(Shots.close(on: []))
        XCTAssertNil(Shots.close(on: [.zero]))

        var panel = Panel()
        panel.zoomX = one.x
        panel.zoomY = one.y
        panel.zoomWidth = one.width
        XCTAssertTrue(panel.closeRect.contains(anna), "the close part a panel makes of it holds her whole")
    }

    func testACutoutsBoxIsWhereItStandsOnThePage() {
        let cutout = Cutout(name: "Anna", x: 0.25, y: 0.5, width: 192, height: 216, scale: 2)
        let box = cutout.box(canvasWidth: 1920, canvasHeight: 1080)
        XCTAssertEqual(box.minX, 0.15, accuracy: 0.0001)
        XCTAssertEqual(box.width, 0.2, accuracy: 0.0001)
        XCTAssertEqual(box.minY, 0.3, accuracy: 0.0001)
        XCTAssertEqual(box.height, 0.4, accuracy: 0.0001)
    }

    // MARK: Words that jump out

    func testAWordThatPopsIsSmallThenTooBigThenItsOwnSize() throws {
        var pow = Bubble(text: "POW", style: .shout, start: 1)
        XCTAssertEqual(pow.popped(at: 1.01), pow, "a bubble that does not pop is painted as it is")
        pow.pops = true
        XCTAssertEqual(pow.popped(at: 1.01).size, pow.size * 0.55, accuracy: 0.0001)
        XCTAssertEqual(pow.popped(at: 1.01).width, pow.width * 0.55, accuracy: 0.0001)
        XCTAssertEqual(pow.popped(at: 1 + Bubble.popStep + 0.01).size, pow.size * 1.25, accuracy: 0.0001)
        XCTAssertEqual(pow.popped(at: 1 + 2 * Bubble.popStep + 0.01), pow)
        XCTAssertEqual(pow.popped(at: 5), pow)
        XCTAssertEqual(pow.popped(at: 1.01).x, pow.x)
        XCTAssertEqual(pow.popped(at: 1.01).tailX, pow.tailX)
        XCTAssertEqual(try JSONDecoder().decode(Bubble.self, from: JSONEncoder().encode(pow)).pops, true)
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(pow)) as? [String: Any])
        object["pops"] = nil
        XCTAssertFalse(try JSONDecoder().decode(Bubble.self, from: JSONSerialization.data(withJSONObject: object)).pops)
    }

    // MARK: The library

    func testALibraryFileFromBeforeActionsAndTheCastStillLoads() throws {
        let library = LibraryStore(root: root)
        let stamp = try library.addStamp(name: "Kite", drawing: Data([1]), image: Data([2]), width: 10, height: 10)
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: library.indexFile)) as? [String: Any])
        object["actions"] = nil
        object["cast"] = nil
        try JSONSerialization.data(withJSONObject: object).write(to: library.indexFile)
        let read = library.load()
        XCTAssertEqual(read.stamps.map(\.id), [stamp.id], "the stamps are still there")
        XCTAssertTrue(read.actions.isEmpty)
        XCTAssertTrue(read.cast.isEmpty)
    }

    func testAnActionIsKeptWithItsPicturesAndRemovedWithThem() throws {
        let library = LibraryStore(root: root)
        XCTAssertNil(try library.addAction(name: "One", pictures: [Data([1])], drawings: [Data([1])], width: 10, height: 10), "one picture is a stamp, not an action")
        let wave = try XCTUnwrap(library.addAction(name: " Wave ", pictures: [Data([1]), Data([2]), Data([3])], drawings: [Data([4]), Data([5]), Data([6])], width: 120, height: 300, hold: 3))
        XCTAssertEqual(wave.name, "Wave")
        XCTAssertEqual(wave.frames, 3)
        XCTAssertEqual(wave.hold, 3)
        XCTAssertEqual(try Data(contentsOf: library.actionImageURL(wave.id, frame: 2)), Data([3]))
        XCTAssertEqual(try Data(contentsOf: library.actionDrawingURL(wave.id, frame: 0)), Data([4]))
        let second = try XCTUnwrap(library.addAction(name: "Wave", pictures: [Data([1]), Data([2])], drawings: [Data([1]), Data([2])], width: 1, height: 1))
        XCTAssertEqual(second.name, "Wave 2", "two actions never share a name")
        XCTAssertEqual(try XCTUnwrap(library.addAction(name: "", pictures: [Data([1]), Data([2])], drawings: [Data([1]), Data([2])], width: 1, height: 1)).name, "Action 3")
        try library.removeAction(wave.id)
        XCTAssertEqual(library.load().actions.map(\.name), ["Wave 2", "Action 3"])
        XCTAssertFalse(FileManager.default.fileExists(atPath: library.actionDirectory(wave.id).path))
    }

    func testACastMemberIsKeptWithItsPicturesVoiceAndBubble() throws {
        let library = LibraryStore(root: root)
        var anna = try library.addCast(name: "Anna", picture: Data([1]), open: Data([2]), shut: nil, width: 200, height: 500)
        XCTAssertTrue(anna.hasOpen)
        XCTAssertFalse(anna.hasShut)
        XCTAssertTrue(FileManager.default.fileExists(atPath: library.castOpenURL(anna.id).path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: library.castShutURL(anna.id).path))
        anna.voiceEffect = .high
        anna.voiceSound = .phone
        anna.bubbleColor = BubbleColor.allCases[1]
        anna.name = "  "
        anna.hasShut = true
        anna.width = 9
        try library.updateCast(anna)
        let read = try XCTUnwrap(library.load().cast.first)
        XCTAssertEqual(read.voiceEffect, .high)
        XCTAssertEqual(read.voiceSound, .phone)
        XCTAssertEqual(read.bubbleColor, BubbleColor.allCases[1])
        XCTAssertEqual(read.name, "Anna", "an empty name keeps the old one")
        XCTAssertFalse(read.hasShut, "the pictures are not changed by a change of settings")
        XCTAssertEqual(read.width, 200)
        try library.removeCast(anna.id)
        XCTAssertTrue(library.load().cast.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: library.castImageURL(anna.id).path))
    }

    func testACastMembersChangeDateMovesOnlyWhenASettingChanges() throws {
        let library = LibraryStore(root: root)
        var anna = try library.addCast(name: "Anna", picture: Data([1]), width: 200, height: 500)
        XCTAssertNil(anna.changedAt, "a character as it was made has no date")
        let first = Date(timeIntervalSince1970: 1_800_000_000)
        try library.updateCast(anna, date: first)
        XCTAssertNil(library.load().cast[0].changedAt, "a save that changes nothing leaves none")
        anna.voiceEffect = .low
        try library.updateCast(anna, date: first)
        XCTAssertEqual(library.load().cast[0].changedAt, first)
        try library.updateCast(anna, date: first.addingTimeInterval(60))
        XCTAssertEqual(library.load().cast[0].changedAt, first, "and does not move one that is there")
        anna.name = " Annie "
        try library.updateCast(anna, date: first.addingTimeInterval(120))
        XCTAssertEqual(library.load().cast[0].changedAt, first.addingTimeInterval(120))
        XCTAssertEqual(library.load().cast[0].name, "Annie")
        XCTAssertEqual(library.load().cast[0].voiceEffect, .low)

        // A date that cannot be read counts as none, and a library.json from 0.13.0 has none.
        for value in ["yesterday", nil] as [String?] {
            var object = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: library.indexFile)) as? [String: Any])
            var cast = try XCTUnwrap(object["cast"] as? [[String: Any]])
            cast[0]["changedAt"] = value
            object["cast"] = cast
            try JSONSerialization.data(withJSONObject: object).write(to: library.indexFile)
            let read = library.load().cast
            XCTAssertEqual(read.map(\.name), ["Annie"], "the library still loads")
            XCTAssertNil(read[0].changedAt)
        }
    }

    func testABackupWithAnActionWhoseCountOfPicturesIsWrongLeavesItOut() throws {
        let library = LibraryStore(root: root.appendingPathComponent("Library"))
        let wave = try XCTUnwrap(library.addAction(name: "Wave", pictures: [Data([1]), Data([2])], drawings: [Data([3]), Data([4])], width: 1, height: 1))
        let anna = try library.addCast(name: "Anna", picture: Data([1]), width: 1, height: 1)
        let backups = root.appendingPathComponent("Backups")
        try FileManager.default.createDirectory(at: backups, withIntermediateDirectories: true)
        let backup = LibraryStore(root: try library.writeBackup(into: backups))
        var damaged = backup.load()
        damaged.actions[0].frames = -1
        try backup.save(damaged)
        try library.removeAction(wave.id)
        try library.removeCast(anna.id)
        let result = try library.mergeBackup(from: backup.root)
        XCTAssertEqual([result.actionsAdded, result.castAdded], [0, 1], "the action is left out, and the rest still comes in")
        XCTAssertTrue(library.load().actions.isEmpty)
    }

    func testALibraryBackupBringsItsActionsAndItsCastBack() throws {
        let library = LibraryStore(root: root.appendingPathComponent("Library"))
        let wave = try XCTUnwrap(library.addAction(name: "Wave", pictures: [Data([1]), Data([2])], drawings: [Data([3]), Data([4])], width: 1, height: 1))
        let anna = try library.addCast(name: "Anna", picture: Data([1]), shut: Data([3]), width: 1, height: 1)
        let backups = root.appendingPathComponent("Backups")
        try FileManager.default.createDirectory(at: backups, withIntermediateDirectories: true)
        let backup = try library.writeBackup(into: backups)
        try library.removeAction(wave.id)
        try library.removeCast(anna.id)
        let result = try library.mergeBackup(from: backup)
        XCTAssertEqual(result.actionsAdded, 1)
        XCTAssertEqual(result.castAdded, 1)
        XCTAssertEqual(result.total, 2)
        XCTAssertEqual(try Data(contentsOf: library.actionImageURL(wave.id, frame: 1)), Data([2]))
        XCTAssertEqual(try Data(contentsOf: library.castShutURL(anna.id)), Data([3]))
        XCTAssertEqual(try library.mergeBackup(from: backup).total, 0, "what is here already is not brought in twice")
    }

    func testAPanelsFilesListEveryPictureOfItsActions() {
        let store = ProjectStore(root: root)
        let project = UUID()
        var panel = Panel()
        panel.cutouts = [Cutout(name: "Wave", width: 1, height: 1, extraFrames: 2)]
        let files = store.panelFiles(project: project, panel: panel).map(\.lastPathComponent)
        let id = panel.cutouts[0].id.uuidString
        for name in ["\(id).png", "\(id).open.png", "\(id).shut.png", "\(id).f1.png", "\(id).f2.png"] {
            XCTAssertTrue(files.contains(name), name)
        }
    }

    func testTheFormatIsElevenBecauseAnOlderVersionWouldDropPaintAndTheNewKeys() {
        XCTAssertGreaterThanOrEqual(StoryProject.currentFormat, 11)
    }

    // MARK: A move that starts late or ends early

    func testAMoveTakesTheWholePanelUntilItIsTimed() throws {
        var panel = Panel()
        panel.motion = .zoomIn
        XCTAssertEqual(panel.moveProgress(at: 0.25), 0.25, accuracy: 0.0001)
        panel.moveStart = 0.5
        XCTAssertEqual(panel.moveProgress(at: 0.25), 0, "it holds where the move begins")
        XCTAssertEqual(panel.moveProgress(at: 0.75), 0.5, accuracy: 0.0001)
        XCTAssertEqual(panel.visibleRect(at: 0.3), panel.visibleRect(at: 0))
        panel.moveStart = 0
        panel.moveEnd = 0.5
        XCTAssertEqual(panel.moveProgress(at: 0.25), 0.5, accuracy: 0.0001)
        XCTAssertEqual(panel.moveProgress(at: 0.8), 1, "and holds where it ends")
        XCTAssertEqual(panel.visibleRect(at: 0.6), panel.visibleRect(at: 1))
        panel.moveStart = 0.9
        panel.moveEnd = 0.2
        XCTAssertEqual(panel.moveProgress(at: 0.95), 0.5, accuracy: 0.0001, "a move never takes less than a tenth of the panel")
        let read = try JSONDecoder().decode(Panel.self, from: JSONEncoder().encode(panel))
        XCTAssertEqual(read.moveStart, 0.9)
        let older = try JSONDecoder().decode(Panel.self, from: Data(#"{"id":"\#(UUID().uuidString)"}"#.utf8))
        XCTAssertEqual(older.moveStart, 0)
        XCTAssertEqual(older.moveEnd, 1)
    }

    // MARK: Cards, kinds of project, a second copy

    func testACardKeepsItsBlackPageAndAnOlderCardIsWhite() throws {
        let card = TextCard(enabled: true, text: "The end", blackPage: true)
        XCTAssertEqual(try JSONDecoder().decode(TextCard.self, from: JSONEncoder().encode(card)), card)
        let older = try JSONDecoder().decode(TextCard.self, from: Data(#"{"enabled":true,"text":"Kite day","secondLine":"","seconds":2}"#.utf8))
        XCTAssertFalse(older.blackPage)
        XCTAssertEqual(older.text, "Kite day")
        XCTAssertEqual(older.seconds, 2)
    }

    func testABlackCardIsPaintedBlackWithLightWords() throws {
        let layout = FramePainter.Layout(width: 320, height: 180)
        func middle(_ card: TextCard) throws -> (corner: UInt8, lightest: UInt8) {
            let image = try XCTUnwrap(FramePainter.picture(from: try FramePainter.card(card, layout: layout)))
            let context = try XCTUnwrap(CGContext(data: nil, width: 320, height: 180, bitsPerComponent: 8, bytesPerRow: 320 * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.draw(image, in: CGRect(x: 0, y: 0, width: 320, height: 180))
            let bytes = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
            var lightest: UInt8 = 0, darkest: UInt8 = 255
            for index in stride(from: 0, to: 320 * 180 * 4, by: 4) {
                lightest = max(lightest, bytes[index])
                darkest = min(darkest, bytes[index])
            }
            return (bytes[0], card.blackPage ? lightest : darkest)
        }
        let white = try middle(TextCard(enabled: true, text: "The end"))
        XCTAssertGreaterThan(white.corner, 240)
        XCTAssertLessThan(white.lightest, 80, "dark words")
        let black = try middle(TextCard(enabled: true, text: "The end", blackPage: true))
        XCTAssertLessThan(black.corner, 60)
        XCTAssertGreaterThan(black.lightest, 200, "light words")
    }

    func testEveryKindOfProjectSaysWhatGoesOnItsPanels() {
        for template in ProjectTemplate.allCases {
            let project = template.make(title: "New")
            XCTAssertFalse(template.name.isEmpty)
            XCTAssertFalse(template.detail.isEmpty)
            XCTAssertEqual(project.panels.prefix(template.hints.count).map(\.hint), template.hints, template.rawValue)
            XCTAssertLessThanOrEqual(template.hints.count, project.panels.count, template.rawValue)
        }
        XCTAssertEqual(ProjectTemplate.talk.make(title: "T").panels.count, 4)
        XCTAssertTrue(ProjectTemplate.words.make(title: "W").panels.allSatisfy(\.blackPage))
        XCTAssertTrue(ProjectTemplate.blank.make(title: "B").panels.allSatisfy { $0.hint.isEmpty })
    }

    func testALayoutCanStartASceneInsideAProject() {
        var project = StoryProject(title: "Mixed")
        let first = project.addScene(layout: .words)
        XCTAssertEqual(first, 1)
        XCTAssertEqual(project.scenes.count, 2)
        let added = Array(project.panels[first...])
        XCTAssertEqual(added.count, 3)
        XCTAssertTrue(added.allSatisfy { $0.blackPage && $0.sceneID == project.scenes[1].id && $0.stillDuration == 3 })
        XCTAssertEqual(added.map(\.hint), ProjectTemplate.words.hints)
        XCTAssertFalse(project.panels[0].blackPage, "the scene before is left as it was")
        project.addScene(title: "On the hill", layout: .talk)
        XCTAssertEqual(project.panels.count, 8)
        XCTAssertEqual(project.scenes.last?.title, "On the hill")
        project.normalize()
        XCTAssertEqual(project.panels.count, 8)

        XCTAssertFalse(ProjectTemplate.sceneLayouts.contains(.tallShort), "a page's shape belongs to the whole project")
        XCTAssertFalse(ProjectTemplate.sceneLayouts.contains(.blank))
        XCTAssertEqual(ProjectTemplate.allCases.first, .blank, "the empty project leads")
        XCTAssertEqual(Set(ProjectTemplate.allCases.map(\.name)).count, ProjectTemplate.allCases.count)
    }

    func testAProjectCanBeMadeASecondTimeWithEveryFile() throws {
        let store = ProjectStore(root: root)
        var project = StoryProject(title: "Kite day")
        project = try store.save(project)
        let frame = project.panels[0].frames[0].id
        try FileManager.default.createDirectory(at: store.panelsDirectory(project.id), withIntermediateDirectories: true)
        try Data([1, 2, 3]).write(to: store.drawingURL(project: project.id, panel: frame))
        let twin = try store.duplicate(project.id, title: "Kite day 2")
        XCTAssertNotEqual(twin.id, project.id)
        XCTAssertEqual(twin.title, "Kite day 2")
        XCTAssertEqual(try Data(contentsOf: store.drawingURL(project: twin.id, panel: frame)), Data([1, 2, 3]))
        XCTAssertEqual(Set(store.list().map(\.title)), ["Kite day", "Kite day 2"])
        try store.delete(project.id)
        XCTAssertEqual(try store.load(twin.id).title, "Kite day 2", "the two share nothing")
    }

    // MARK: Sounds the app makes

    func testEveryMadeSoundIsShortLoudEnoughAndEndsQuiet() {
        for sound in MadeSound.allCases {
            let samples = SoundMaker.samples(sound)
            let seconds = Double(samples.count) / SoundMaker.sampleRate
            XCTAssertFalse(sound.label.isEmpty)
            XCTAssertGreaterThan(seconds, 0.02, sound.rawValue)
            XCTAssertLessThan(seconds, 1.2, sound.rawValue)
            let peak = samples.reduce(Float(0)) { max($0, abs($1)) }
            XCTAssertEqual(peak, 0.9, accuracy: 0.02, sound.rawValue)
            XCTAssertEqual(samples.last ?? 1, 0, accuracy: 0.001, sound.rawValue)
            XCTAssertTrue(samples.allSatisfy(\.isFinite), sound.rawValue)
            XCTAssertEqual(samples, SoundMaker.samples(sound), "the same on every run")
        }
    }

    func testAMadeSoundIsWrittenAsAFileOfItsLength() throws {
        let file = root.appendingPathComponent("made/ding.m4a")
        let length = try SoundMaker.write(.ding, to: file)
        XCTAssertEqual(length, 1.0, accuracy: 0.12)
        XCTAssertEqual(VoiceProcessor.duration(of: file), length)
    }

    // MARK: A line as a bubble

    func testALinesBubbleSitsBesideItsSpeakerAndInsideACloseShot() throws {
        let anna = UUID()
        var panel = Panel(text: " Same time tomorrow? ")
        panel.speaker = anna
        panel.cutouts = [Cutout(name: "Anna", x: 0.3, y: 0.5, width: 320, height: 600, scale: 0.75, member: anna)]
        let wide = try XCTUnwrap(panel.lineBubble(canvasWidth: 1920, canvasHeight: 1080))
        XCTAssertEqual(wide.text, "Same time tomorrow?")
        XCTAssertEqual(wide.style, .speech)
        XCTAssertGreaterThan(wide.x, 0.3, "on the side toward the middle of the page")
        let box = panel.cutouts[0].box(canvasWidth: 1920, canvasHeight: 1080)
        XCTAssertTrue(box.contains(CGPoint(x: wide.tailX, y: wide.tailY)), "the tail ends on her")
        XCTAssertLessThan(wide.tailY, box.midY, "on her head, not her feet")

        let close = try XCTUnwrap(Shots.close(on: [box]))
        panel.zoomX = close.x
        panel.zoomY = close.y
        panel.zoomWidth = close.width
        panel.motion = .closeUp
        let near = try XCTUnwrap(panel.lineBubble(canvasWidth: 1920, canvasHeight: 1080))
        XCTAssertTrue(panel.closeRect.contains(CGPoint(x: near.x, y: near.y)), "inside what the close-up shows")
        XCTAssertEqual(near.size, Bubble.defaultSize * panel.closeRect.width, accuracy: 0.0001, "smaller on the page, the same size on the screen")

        panel.lineForm = .told
        XCTAssertEqual(try XCTUnwrap(panel.lineBubble(canvasWidth: 1920, canvasHeight: 1080)).style, .box)
        panel.text = "  "
        XCTAssertNil(panel.lineBubble(canvasWidth: 1920, canvasHeight: 1080))
    }

    // MARK: Helpers

    private func picture(width: Int) throws -> CGImage {
        let context = try XCTUnwrap(CGContext(data: nil, width: width, height: 4, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        return try XCTUnwrap(context.makeImage())
    }
}
