import XCTest
@testable import DrawStoryCore

final class SubtitlesTrashAndLibraryTests: XCTestCase {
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

    // MARK: Subtitles

    func testSubtitlesNumberOnlyPanelsWithTextAndKeepTheirTimes() {
        var project = StoryProject(title: "Lines", panels: [
            Panel(text: "The lamp sweeps the sea."),
            Panel(voiceDuration: 3.5),
            Panel(text: " \n\t"),
            Panel(text: "  She came back.\n", voiceDuration: 2.5)
        ])
        XCTAssertEqual(project.timeline.map(\.start), [0, 2, 5.5, 7.5])
        XCTAssertEqual(
            Subtitles.srt(for: project),
            "1\n00:00:00,000 --> 00:00:02,000\nThe lamp sweeps the sea.\n\n"
                + "2\n00:00:07,500 --> 00:00:10,000\nShe came back.\n\n",
            "the two panels without text get no number, but the last cue still starts after them"
        )

        project.titleCard = TextCard(enabled: true, text: "Lines", seconds: 3.5)
        project.endCard = TextCard(enabled: true, text: "The end", seconds: 2)
        XCTAssertEqual(
            Subtitles.srt(for: project),
            "1\n00:00:03,500 --> 00:00:05,500\nThe lamp sweeps the sea.\n\n"
                + "2\n00:00:11,000 --> 00:00:13,500\nShe came back.\n\n",
            "a title card moves every cue back by its length, and an end card changes nothing"
        )
    }

    func testSubtitleTimesArePaddedAndRoundedPastOneHour() {
        XCTAssertEqual(Subtitles.timestamp(0), "00:00:00,000")
        XCTAssertEqual(Subtitles.timestamp(5.007), "00:00:05,007")
        XCTAssertEqual(Subtitles.timestamp(65.05), "00:01:05,050")
        XCTAssertEqual(Subtitles.timestamp(36_061.5), "10:01:01,500")
        XCTAssertEqual(Subtitles.timestamp(0.0004), "00:00:00,000", "less than half a millisecond rounds down")
        XCTAssertEqual(Subtitles.timestamp(0.0006), "00:00:00,001")
        XCTAssertEqual(Subtitles.timestamp(59.9996), "00:01:00,000", "rounding up carries into the minute")
        XCTAssertEqual(Subtitles.timestamp(3_599.9996), "01:00:00,000", "and into the hour")
        XCTAssertEqual(Subtitles.timestamp(-1), "00:00:00,000")

        let project = StoryProject(title: "Long", panels: [
            Panel(text: "One", voiceDuration: 3_599.9996),
            Panel(text: "Two", voiceDuration: 61.2504),
            Panel(text: "Three", stillDuration: 7.0496)
        ])
        XCTAssertEqual(
            Subtitles.srt(for: project),
            "1\n00:00:00,000 --> 01:00:00,000\nOne\n\n"
                + "2\n01:00:00,000 --> 01:01:01,250\nTwo\n\n"
                + "3\n01:01:01,250 --> 01:01:08,300\nThree\n\n",
            "a cue ends on the same millisecond the next one starts on"
        )
    }

    func testSubtitleTextKeepsLineBreaksAndDropsBlankLines() {
        let project = StoryProject(title: "Lines", panels: [
            Panel(text: "\n  KEEPER\r\nShe came back.\n\n\n \t\nThe boat turns.  \n\n"),
            Panel(text: "One\rTwo")
        ])
        let srt = Subtitles.srt(for: project)
        XCTAssertEqual(
            srt,
            "1\n00:00:00,000 --> 00:00:02,000\nKEEPER\nShe came back.\nThe boat turns.\n\n"
                + "2\n00:00:02,000 --> 00:00:04,000\nOne\nTwo\n\n"
        )
        XCTAssertFalse(srt.contains("\r"), "every line ends with a line feed alone")
        XCTAssertEqual(srt.components(separatedBy: "\n\n").count, 3, "the only empty lines are the two that end the cues")
    }

    func testSubtitlesFileIsUTF8AndEmptyWithoutText() throws {
        let silent = StoryProject(title: "Silent", panels: [Panel(), Panel(text: "  ")])
        XCTAssertEqual(Subtitles.srt(for: silent), "")
        XCTAssertEqual(Subtitles.srt(for: StoryProject(title: "Empty", panels: [])), "")
        // The folder does not exist yet.
        let url = root.appendingPathComponent("Subtitles/story.srt")
        try Subtitles.write(project: silent, to: url)
        XCTAssertEqual(try Data(contentsOf: url), Data(), "a project without text gives an empty file")

        let project = StoryProject(title: "Signs", panels: [Panel(text: "Über den Hügel, 山を越えて 🎈")])
        try Subtitles.write(project: project, to: url)
        let data = try Data(contentsOf: url)
        XCTAssertEqual(data, Data("1\n00:00:00,000 --> 00:00:02,000\nÜber den Hügel, 山を越えて 🎈\n\n".utf8), "the file was replaced, and it is UTF-8 without a byte order mark")
        XCTAssertEqual(String(data: data, encoding: .utf8), Subtitles.srt(for: project))
    }

    // MARK: Trash

    func testTrashingAPanelMovesEveryFileAndRestoringPutsThemBack() throws {
        let project = try filledProject(title: "Hill")
        let panel = project.panels[0]
        let home = store.directory(for: project.id)
        let before = try contents(of: home)
        XCTAssertEqual(before.count, 13, "project.json, the music and the other panel's drawing, and the panel's ten files")
        let music = try XCTUnwrap(project.music)
        let others = ["project.json", "panels/\(project.panels[1].id.uuidString).drawing", "sounds/\(music.id.uuidString).m4a"]
        let date = Date(timeIntervalSince1970: 1_800_000_000)

        let entry = try store.moveToTrash(panel: panel, index: 0, label: "Panel 1.1", project: project.id, date: date)
        XCTAssertEqual(entry, TrashEntry(id: entry.id, date: date, kind: .panel, label: "Panel 1.1", index: 0, panel: panel), "the whole panel is kept, and no frame")
        XCTAssertEqual(Set(try placed(project.id).keys), Set(others), "only what the panel does not own stays in place")
        let trashed = try files(of: entry, project: project.id)
        XCTAssertEqual(trashed.count, 10, "two drawings with their pictures, a photo, two earlier versions, the voice take, a sound and a cut-out")
        XCTAssertEqual(trashed, before.filter { !others.contains($0.key) }, "every file is in the trash under the path it had, byte for byte")
        XCTAssertEqual(store.trash(project: project.id), [entry])
        XCTAssertTrue(store.snapshots(project: project.id, frame: panel.frames[1].id).isEmpty)

        try store.restoreFiles(of: entry, project: project.id)
        XCTAssertEqual(try contents(of: home), before, "every file is back, byte for byte, and nothing is left in the trash")
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.trashDirectory(project: project.id, entry: entry.id).path))
        XCTAssertTrue(store.trash(project: project.id).isEmpty)
        XCTAssertEqual(store.snapshots(project: project.id, frame: panel.frames[1].id).count, 2, "earlier versions of a drawing come back too")

        XCTAssertThrowsError(try store.restoreFiles(of: entry, project: project.id)) { error in
            XCTAssertEqual(error as? TrashError, .notInTrash(label: "Panel 1.1"))
            XCTAssertEqual(error.localizedDescription, "\"Panel 1.1\" is no longer in the trash, so it cannot be put back. It was put back or removed earlier. Close the trash and open it again to see what it holds now.")
        }
        XCTAssertEqual(try contents(of: home), before, "a second restore changes nothing")

        store.deletePanelFiles(project: project.id, panel: panel)
        XCTAssertEqual(Set(try contents(of: home).keys), Set(others), "deleting for good takes the same files the trash took")
    }

    func testTrashingAFrameLeavesTheRestOfItsPanelInPlace() throws {
        let project = try filledProject(title: "Hill")
        let panel = project.panels[0]
        let first = panel.frames[0]
        let second = panel.frames[1]
        let home = store.directory(for: project.id)
        let before = try contents(of: home)
        let own = before.filter { $0.key.contains(second.id.uuidString) }
        XCTAssertEqual(own.count, 5, "the frame's drawing, picture, photo and two earlier versions")

        let entry = try store.moveToTrash(frame: second, of: panel.id, index: 1, label: "Panel 1.1, frame 2", project: project.id)
        XCTAssertEqual(entry, TrashEntry(id: entry.id, date: entry.date, kind: .frame, label: "Panel 1.1, frame 2", index: 1, frame: second, panelID: panel.id), "the frame and its panel's id are kept, and no panel")
        XCTAssertEqual(try files(of: entry, project: project.id), own)
        XCTAssertEqual(try placed(project.id), before.filter { !$0.key.contains(second.id.uuidString) }, "the other frame, the voice take, the sound and the cut-out stay where they are")
        XCTAssertEqual(store.trash(project: project.id), [entry], "the entry that was returned equals the one that is listed, date included")

        try store.restoreFiles(of: entry, project: project.id)
        XCTAssertEqual(try contents(of: home), before)

        XCTAssertEqual(first.id, panel.id, "a panel's first frame has the panel's id, and so has the voice take")
        let opening = try store.moveToTrash(frame: first, of: panel.id, index: 0, label: "Panel 1.1, frame 1", project: project.id)
        XCTAssertEqual(Set(try files(of: opening, project: project.id).keys), ["panels/\(first.id.uuidString).drawing", "panels/\(first.id.uuidString).png"])
        XCTAssertTrue(FileManager.default.fileExists(atPath: store.voiceURL(project: project.id, panel: panel.id).path), "the voice take belongs to the panel and stays")

        // Something drew on the frame again before it was put back.
        try Data([99]).write(to: store.drawingURL(project: project.id, panel: first.id))
        try store.restoreFiles(of: opening, project: project.id)
        var expected = before
        expected["panels/\(first.id.uuidString).drawing"] = Data([99])
        XCTAssertEqual(try contents(of: home), expected, "the drawing that was already there is kept, and the picture still comes back")
        XCTAssertTrue(store.trash(project: project.id).isEmpty)
    }

    func testTrashingAVoiceTakesOnlyTheTakeAndRestoringPutsItBack() throws {
        let project = try filledProject(title: "Hill")
        let panel = project.panels[0]
        let home = store.directory(for: project.id)
        let before = try contents(of: home)
        let take = "panels/\(panel.id.uuidString).m4a"
        XCTAssertNotNil(before[take], "the panel has a voice take to start with")
        let date = Date(timeIntervalSince1970: 1_800_000_000)

        let entry = try store.moveToTrash(voiceOf: panel.id, duration: 2.5, index: 0, label: "Panel 1.1, voice", project: project.id, date: date)
        XCTAssertEqual(entry, TrashEntry(id: entry.id, date: date, kind: .voice, label: "Panel 1.1, voice", index: 0, panelID: panel.id, voiceDuration: 2.5), "the entry names the panel and the take's length, and holds no panel and no frame")
        XCTAssertEqual(Set(try placed(project.id).keys), Set(before.keys).subtracting([take]), "everything but the take stays in place")
        XCTAssertEqual(try files(of: entry, project: project.id), [take: try XCTUnwrap(before[take])], "the take is in the trash under the path it had, byte for byte")
        XCTAssertEqual(store.trash(project: project.id), [entry], "and the entry reads back as it was written")

        try store.restoreFiles(of: entry, project: project.id)
        XCTAssertEqual(try contents(of: home), before, "the take is back and the trash is empty")
    }

    func testATakeRecordedSinceIsKeptWhenAnOlderOneIsPutBack() throws {
        // What the app does when a panel got a new take after its old one was deleted: the new one goes to the
        // trash first, so putting the old one back loses neither.
        let project = try filledProject(title: "Hill")
        let panel = project.panels[0]
        let file = store.voiceURL(project: project.id, panel: panel.id)
        let old = try Data(contentsOf: file)
        let first = try store.moveToTrash(voiceOf: panel.id, duration: 2, index: 0, label: "Panel 1.1, voice", project: project.id, date: Date(timeIntervalSince1970: 1_800_000_000))
        let newer = Data("a newer take".utf8)
        try newer.write(to: file)

        let second = try store.moveToTrash(voiceOf: panel.id, duration: 1, index: 0, label: "Panel 1.1, voice, as it was before putting one back", project: project.id, date: Date(timeIntervalSince1970: 1_800_000_100))
        try store.restoreFiles(of: first, project: project.id)
        XCTAssertEqual(try Data(contentsOf: file), old, "the older take is the panel's voice again")
        XCTAssertEqual(store.trash(project: project.id), [second], "and the newer one waits in the trash")
        XCTAssertEqual(try files(of: second, project: project.id).values.first, newer)
    }

    func testAVoiceEntryWithoutItsLengthStillReads() throws {
        let id = UUID()
        let panel = UUID()
        let json = "{\"id\":\"\(id.uuidString)\",\"date\":0,\"kind\":\"voice\",\"label\":\"Panel 2.1, voice\",\"index\":3,\"panelID\":\"\(panel.uuidString)\"}"
        let entry = try JSONDecoder().decode(TrashEntry.self, from: Data(json.utf8))
        XCTAssertEqual(entry.kind, .voice)
        XCTAssertEqual(entry.panelID, panel)
        XCTAssertNil(entry.voiceDuration)
    }

    func testAFailedMoveToTheTrashPutsEverythingBack() throws {
        let project = try filledProject(title: "Hill")
        let home = store.directory(for: project.id)
        let before = try contents(of: home)
        // Nothing can be moved out of a folder that may not be changed. The cut-out is the last file to go, so by
        // then the frames' files, the voice take and the sound are already in the trash.
        let locked = home.appendingPathComponent("cutouts", isDirectory: true)
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: locked.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: locked.path) }

        XCTAssertThrowsError(try store.moveToTrash(panel: project.panels[0], index: 0, label: "Panel 1.1", project: project.id))
        XCTAssertEqual(try contents(of: home), before, "every file is back at its place and no entry is left")
        XCTAssertTrue(store.trash(project: project.id).isEmpty)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: store.trashDirectory(project.id).path), [])
    }

    func testTrashListsNewestFirstAndSkipsDamagedEntries() throws {
        let project = try store.create(title: "Bin")
        XCTAssertTrue(store.trash(project: project.id).isEmpty, "a project that never deleted anything has an empty trash")
        XCTAssertTrue(store.trash(project: UUID()).isEmpty)

        let day = Date(timeIntervalSince1970: 1_800_000_000)
        let old = try store.moveToTrash(panel: Panel(text: "Old"), index: 0, label: "Panel 1.1", project: project.id, date: day)
        let new = try store.moveToTrash(frame: PanelFrame(), of: UUID(), index: 2, label: "Panel 1.2, frame 3", project: project.id, date: day.addingTimeInterval(120))
        let middle = try store.moveToTrash(panel: Panel(text: "Middle"), index: 4, label: "Panel 2.1", project: project.id, date: day.addingTimeInterval(60))
        XCTAssertEqual(store.trash(project: project.id), [new, middle, old])
        XCTAssertEqual(store.trash(project: project.id).map(\.index), [2, 4, 0])

        let fm = FileManager.default
        let damaged = store.trashDirectory(project: project.id, entry: UUID())
        try fm.createDirectory(at: damaged.appendingPathComponent("panels", isDirectory: true), withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: damaged.appendingPathComponent("entry.json"))
        try Data([1]).write(to: damaged.appendingPathComponent("panels/\(UUID().uuidString).png"))
        let bare = store.trashDirectory(project: project.id, entry: UUID())
        try fm.createDirectory(at: bare, withIntermediateDirectories: true)
        // A copy of a good entry under another id: its entry.json names a folder that is not this one.
        let copied = store.trashDirectory(project: project.id, entry: UUID())
        try fm.copyItem(at: store.trashDirectory(project: project.id, entry: old.id), to: copied)
        try Data([1]).write(to: store.trashDirectory(project.id).appendingPathComponent("notes.txt"))
        XCTAssertEqual(store.trash(project: project.id), [new, middle, old], "folders without a readable entry.json of their own are left out, and the rest is still listed")
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: store.trashDirectory(project.id).path).count, 7, "listing removes nothing")
    }

    func testPruningKeepsTheNewestAndDropsOldEntries() throws {
        let project = try store.create(title: "Bin")
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let entries = try [0.5, 0.9, 2, 29.9, 30.1, 45].map { days in
            try store.moveToTrash(panel: Panel(), index: 0, label: "Panel 1.1", project: project.id, date: now.addingTimeInterval(-days * 86_400))
        }
        store.pruneTrash(project: project.id, now: now)
        XCTAssertEqual(store.trash(project: project.id), Array(entries.prefix(4)), "with room for 20, only what was deleted more than 30 days ago goes")
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.trashDirectory(project: project.id, entry: entries[5].id).path), "its folder is removed")

        store.pruneTrash(project: project.id, keep: 3, now: now)
        XCTAssertEqual(store.trash(project: project.id), Array(entries.prefix(3)), "the newest three stay")
        store.pruneTrash(project: project.id, keep: 3, olderThanDays: 1, now: now)
        XCTAssertEqual(store.trash(project: project.id), Array(entries.prefix(2)))
        store.pruneTrash(project: project.id, keep: 0, now: now)
        XCTAssertTrue(store.trash(project: project.id).isEmpty)

        for minute in 0..<22 {
            try store.moveToTrash(frame: PanelFrame(), of: project.panels[0].id, index: 1, label: "Frame \(minute)", project: project.id, date: now.addingTimeInterval(Double(minute) * 60))
        }
        store.pruneTrash(project: project.id, now: now.addingTimeInterval(3_600))
        XCTAssertEqual(store.trash(project: project.id).map(\.label), (2..<22).reversed().map { "Frame \($0)" }, "left to itself it keeps the newest 20")

        // Neither a project without a trash nor a missing project makes it fail.
        store.pruneTrash(project: try store.create(title: "Clean").id)
        store.pruneTrash(project: UUID())
    }

    func testEmptyingTheTrashRemovesEverything() throws {
        let project = try filledProject(title: "Hill")
        try store.emptyTrash(project: project.id)
        XCTAssertEqual(try contents(of: store.directory(for: project.id)).count, 13, "emptying an empty trash changes nothing")

        try store.moveToTrash(panel: project.panels[0], index: 0, label: "Panel 1.1", project: project.id)
        try store.moveToTrash(frame: project.panels[1].frames[0], of: project.panels[1].id, index: 0, label: "Panel 1.2, frame 1", project: project.id)
        let damaged = store.trashDirectory(project: project.id, entry: UUID())
        try FileManager.default.createDirectory(at: damaged, withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: damaged.appendingPathComponent("entry.json"))
        try Data([1]).write(to: damaged.appendingPathComponent("lost.png"))
        XCTAssertEqual(store.trash(project: project.id).count, 2)
        let kept = try placed(project.id)
        let music = try XCTUnwrap(project.music)
        XCTAssertEqual(Set(kept.keys), ["project.json", "sounds/\(music.id.uuidString).m4a"])

        store.pruneTrash(project: project.id, keep: 0)
        XCTAssertTrue(FileManager.default.fileExists(atPath: damaged.appendingPathComponent("lost.png").path), "pruning leaves a damaged entry's files for a person to rescue")

        try store.emptyTrash(project: project.id)
        XCTAssertTrue(store.trash(project: project.id).isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.trashDirectory(project.id).path), "emptying takes the damaged entry too")
        XCTAssertEqual(try contents(of: store.directory(for: project.id)), kept, "what was not in the trash stays")
    }

    // MARK: Library backup

    func testLibraryBackupRoundTripIntoAnEmptyLibrary() throws {
        // Two libraries and a backup folder that lies outside both.
        let home = try filledLibrary(at: root.appendingPathComponent("iPad A/Library", isDirectory: true))
        let other = LibraryStore(root: root.appendingPathComponent("iPad B/Library", isDirectory: true))
        let shelf = root.appendingPathComponent("Backups/2027", isDirectory: true)
        let date = Date(timeIntervalSince1970: 1_800_000_000)

        let backup = try home.writeBackup(into: shelf, date: date)
        let stamp = DateFormatter()
        stamp.locale = Locale(identifier: "en_US_POSIX")
        stamp.dateFormat = "yyyy-MM-dd HH.mm"
        XCTAssertEqual(backup.lastPathComponent, "DrawStory library backup \(stamp.string(from: date))")
        XCTAssertEqual(backup.deletingLastPathComponent().path, shelf.path)
        let original = try contents(of: home.root)
        XCTAssertEqual(original.count, 7, "library.json, two stamps with a drawing and a picture each, and two sounds")
        XCTAssertEqual(try contents(of: backup), original, "the backup is the library's folder, file for file")

        XCTAssertEqual(try other.mergeBackup(from: backup), LibraryMergeResult(stampsAdded: 2, soundsAdded: 2))
        XCTAssertEqual(other.load(), home.load(), "every stamp and sound is listed, in the same order")
        XCTAssertEqual(try contents(of: other.root), original, "and every file came along unchanged")
        XCTAssertEqual(try contents(of: backup), original, "merging does not change the backup")
    }

    func testMergingAddsOnlyWhatTheLibraryDoesNotHave() throws {
        let home = try filledLibrary(at: root.appendingPathComponent("iPad A/Library", isDirectory: true))
        let other = LibraryStore(root: root.appendingPathComponent("iPad B/Library", isDirectory: true))
        let shelf = root.appendingPathComponent("Backups", isDirectory: true)
        let kite = try other.addStamp(name: "Kite", drawing: Data([9]), image: Data([9, 9]), width: 50, height: 50)
        let early = try home.writeBackup(into: shelf, date: Date(timeIntervalSince1970: 1_800_000_000))
        XCTAssertEqual(try other.mergeBackup(from: early), LibraryMergeResult(stampsAdded: 2, soundsAdded: 2))

        // Since then: one more stamp and sound at home, and here a changed copy of a shared stamp and a removed sound.
        let lamp = try home.addStamp(name: "Lamp", drawing: Data([10]), image: Data([11]), width: 80, height: 160)
        let take = root.appendingPathComponent("bell.m4a")
        try Data([12, 12]).write(to: take)
        let bell = try home.addSound(name: "Bell", copying: take, duration: 2)
        let shared = try XCTUnwrap(home.load().stamps.first)
        let wave = try XCTUnwrap(home.load().sounds.first { $0.name == "Wave" })
        try Data([42]).write(to: other.stampDrawingURL(shared.id))
        try other.removeSound(wave.id)
        let late = try home.writeBackup(into: shelf, date: Date(timeIntervalSince1970: 1_800_000_600))

        XCTAssertEqual(try other.mergeBackup(from: late), LibraryMergeResult(stampsAdded: 1, soundsAdded: 2), "the new stamp, the new sound and the sound that was removed here")
        let merged = other.load()
        XCTAssertEqual(merged.stamps.map(\.name), ["Kite", "Keeper", "Boat", "Lamp"], "what was here stays, and what is new goes to the end")
        XCTAssertEqual(merged.stamps.first, kite)
        XCTAssertEqual(merged.stamps.last, lamp)
        XCTAssertEqual(merged.sounds, [try XCTUnwrap(home.load().sounds.first), wave, bell])
        XCTAssertEqual(try Data(contentsOf: other.stampDrawingURL(shared.id)), Data([42]), "a stamp the library already has is left as it is")
        XCTAssertEqual(try Data(contentsOf: other.stampDrawingURL(lamp.id)), Data([10]))
        XCTAssertEqual(try Data(contentsOf: other.stampImageURL(lamp.id)), Data([11]))
        XCTAssertEqual(try Data(contentsOf: other.soundURL(bell.id)), Data([12, 12]))
        XCTAssertEqual(try Data(contentsOf: other.soundURL(wave.id)), try Data(contentsOf: home.soundURL(wave.id)))

        let settled = try contents(of: other.root)
        XCTAssertEqual(settled.count, 12, "library.json, four stamps with two files each, and three sounds")
        XCTAssertEqual(try other.mergeBackup(from: late), LibraryMergeResult(stampsAdded: 0, soundsAdded: 0), "merging the same backup again adds nothing")
        XCTAssertEqual(try other.mergeBackup(from: early), LibraryMergeResult(stampsAdded: 0, soundsAdded: 0))
        XCTAssertEqual(try contents(of: other.root), settled)
    }

    func testMergeLeavesOutWhatTheBackupHasNoFilesFor() throws {
        let home = try filledLibrary(at: root.appendingPathComponent("iPad A/Library", isDirectory: true))
        let backup = try home.writeBackup(into: root.appendingPathComponent("Backups", isDirectory: true))
        let copy = LibraryStore(root: backup)
        let index = home.load()
        try FileManager.default.removeItem(at: copy.stampImageURL(index.stamps[0].id))
        try FileManager.default.removeItem(at: copy.soundURL(index.sounds[1].id))

        let other = LibraryStore(root: root.appendingPathComponent("iPad B/Library", isDirectory: true))
        // A file from a merge that stopped half way: the index does not list it.
        try FileManager.default.createDirectory(at: other.root.appendingPathComponent("stamps", isDirectory: true), withIntermediateDirectories: true)
        try Data([66]).write(to: other.stampDrawingURL(index.stamps[1].id))

        XCTAssertEqual(try other.mergeBackup(from: backup), LibraryMergeResult(stampsAdded: 1, soundsAdded: 1), "a stamp without its picture and a sound without its file are not counted")
        XCTAssertEqual(other.load().stamps, [index.stamps[1]])
        XCTAssertEqual(other.load().sounds, [index.sounds[0]])
        XCTAssertEqual(try Data(contentsOf: other.stampDrawingURL(index.stamps[1].id)), try Data(contentsOf: home.stampDrawingURL(index.stamps[1].id)), "the leftover file is replaced by the backup's")
        XCTAssertEqual(try contents(of: other.root).count, 4, "library.json, one stamp's two files and one sound: nothing of the incomplete ones was copied")
    }

    func testAMergeThatStopsHalfWayCanBeRunAgain() throws {
        let home = try filledLibrary(at: root.appendingPathComponent("iPad A/Library", isDirectory: true))
        let backup = try home.writeBackup(into: root.appendingPathComponent("Backups", isDirectory: true))
        let other = LibraryStore(root: root.appendingPathComponent("iPad B/Library", isDirectory: true))
        // Nothing can be copied into a folder that may not be changed, so the stamps come in and the first sound fails.
        let locked = other.root.appendingPathComponent("sounds", isDirectory: true)
        try FileManager.default.createDirectory(at: locked, withIntermediateDirectories: true)
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: locked.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: locked.path) }

        XCTAssertThrowsError(try other.mergeBackup(from: backup))
        XCTAssertEqual(other.load().stamps, home.load().stamps, "the stamps that were copied in full are listed")
        XCTAssertTrue(other.load().sounds.isEmpty)
        XCTAssertEqual(try contents(of: other.root).count, 5, "library.json and the two stamps' files: the library holds no file its index does not know")

        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: locked.path)
        XCTAssertEqual(try other.mergeBackup(from: backup), LibraryMergeResult(stampsAdded: 0, soundsAdded: 2), "the second run brings in only what the first one missed")
        XCTAssertEqual(try contents(of: other.root), try contents(of: home.root))
    }

    func testSecondLibraryBackupInTheSameMinuteGetsANumber() throws {
        let home = try filledLibrary(at: root.appendingPathComponent("Library", isDirectory: true))
        let shelf = root.appendingPathComponent("Backups", isDirectory: true)
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        let first = try home.writeBackup(into: shelf, date: date)
        let second = try home.writeBackup(into: shelf, date: date)
        let third = try home.writeBackup(into: shelf, date: date)
        XCTAssertTrue(first.lastPathComponent.hasPrefix("DrawStory library backup "))
        XCTAssertEqual(second.lastPathComponent, first.lastPathComponent + " 2")
        XCTAssertEqual(third.lastPathComponent, first.lastPathComponent + " 3")
        XCTAssertEqual(try contents(of: second), try contents(of: first), "the first backup is not written over")
        XCTAssertEqual(try contents(of: third), try contents(of: home.root))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: shelf.path).count, 3)
    }

    func testBackupOfAnEmptyOrMissingLibraryListsNothing() throws {
        let fm = FileManager.default
        let shelf = root.appendingPathComponent("Backups", isDirectory: true)
        let missing = LibraryStore(root: root.appendingPathComponent("Nowhere/Library", isDirectory: true))
        let bare = LibraryStore(root: root.appendingPathComponent("Bare/Library", isDirectory: true))
        try fm.createDirectory(at: bare.root, withIntermediateDirectories: true)
        let emptied = LibraryStore(root: root.appendingPathComponent("Emptied/Library", isDirectory: true))
        try emptied.removeStamp(try emptied.addStamp(name: "Gone", drawing: Data([1]), image: Data([2]), width: 10, height: 10).id)

        for library in [missing, bare, emptied] {
            let backup = try library.writeBackup(into: shelf)
            let name = library.root.deletingLastPathComponent().lastPathComponent
            let listed = try JSONDecoder().decode(LibraryIndex.self, from: Data(contentsOf: backup.appendingPathComponent("library.json")))
            XCTAssertEqual(listed, LibraryIndex(), name)
            XCTAssertEqual(try contents(of: backup).count, 1, "\(name): library.json and nothing else")
            XCTAssertTrue(LibraryStore.isLibraryBackup(backup), name)
        }
        XCTAssertFalse(fm.fileExists(atPath: missing.root.path), "backing up a library that is not there does not make one")

        let empty = try missing.writeBackup(into: shelf)
        XCTAssertEqual(try missing.mergeBackup(from: empty), LibraryMergeResult(stampsAdded: 0, soundsAdded: 0))
        XCTAssertFalse(fm.fileExists(atPath: missing.root.path), "and neither does merging a backup that holds nothing")
        let full = try filledLibrary(at: root.appendingPathComponent("Full/Library", isDirectory: true))
        let before = try contents(of: full.root)
        XCTAssertEqual(try full.mergeBackup(from: empty), LibraryMergeResult(stampsAdded: 0, soundsAdded: 0))
        XCTAssertEqual(try contents(of: full.root), before)
    }

    func testMergeRefusesAFolderThatIsNotALibraryBackup() throws {
        let fm = FileManager.default
        let library = LibraryStore(root: root.appendingPathComponent("Library", isDirectory: true))
        let photos = root.appendingPathComponent("Holiday photos", isDirectory: true)
        try fm.createDirectory(at: photos, withIntermediateDirectories: true)
        try Data([1]).write(to: photos.appendingPathComponent("beach.jpg"))
        XCTAssertThrowsError(try library.mergeBackup(from: photos)) { error in
            XCTAssertEqual(error as? LibraryBackupError, .noLibraryFile(folder: "Holiday photos"))
            XCTAssertEqual(error.localizedDescription, "\"Holiday photos\" is not a library backup: it has no library.json. Choose the backup folder itself, the one that holds library.json.")
        }
        XCTAssertThrowsError(try library.mergeBackup(from: root.appendingPathComponent("Missing", isDirectory: true))) { error in
            XCTAssertEqual(error as? LibraryBackupError, .noLibraryFile(folder: "Missing"))
        }
        let project = try store.create(title: "Hill")
        let projectBackup = try store.writeBackup(of: project, into: root.appendingPathComponent("Backups", isDirectory: true))
        XCTAssertThrowsError(try library.mergeBackup(from: projectBackup)) { error in
            XCTAssertEqual(error as? LibraryBackupError, .noLibraryFile(folder: projectBackup.lastPathComponent), "a project backup is not a library backup")
        }

        let broken = root.appendingPathComponent("Broken", isDirectory: true)
        try fm.createDirectory(at: broken, withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: broken.appendingPathComponent("library.json"))
        XCTAssertThrowsError(try library.mergeBackup(from: broken)) { error in
            XCTAssertEqual(error as? LibraryBackupError, .unreadable(folder: "Broken"))
            XCTAssertEqual(error.localizedDescription, "The library.json in \"Broken\" cannot be read. The backup may be damaged or incomplete. Try another copy of it.")
        }
        XCTAssertFalse(fm.fileExists(atPath: library.root.path), "a refused merge leaves nothing behind")
    }

    func testLibraryBackupIntoTheLibrarysOwnFolderIsRefused() throws {
        let library = try filledLibrary(at: root.appendingPathComponent("Library", isDirectory: true))
        let before = try contents(of: library.root)
        // The second folder does not exist yet, and the third reaches the library through a link.
        let link = root.appendingPathComponent("Shortcut")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: library.root)
        for folder in [library.root, library.root.appendingPathComponent("stamps/New/Backups", isDirectory: true), link] {
            XCTAssertThrowsError(try library.writeBackup(into: folder), folder.lastPathComponent) { error in
                XCTAssertEqual(error as? LibraryBackupError, .insideLibrary)
                XCTAssertEqual(error.localizedDescription, "A backup cannot be kept inside the library's own folder. Choose a folder somewhere else.")
            }
        }
        XCTAssertEqual(try contents(of: library.root), before, "nothing was added to the library")

        // Next to the library is fine: the copy does not hold itself.
        let beside = try library.writeBackup(into: root)
        XCTAssertEqual(try contents(of: beside), before)
    }

    func testALibraryBackupIsToldFromAProjectBackup() throws {
        let shelf = root.appendingPathComponent("Backups", isDirectory: true)
        let library = try filledLibrary(at: root.appendingPathComponent("Library", isDirectory: true))
        let libraryBackup = try library.writeBackup(into: shelf)
        let projectBackup = try store.writeBackup(of: try filledProject(title: "Hill"), into: shelf)
        let empty = root.appendingPathComponent("Empty", isDirectory: true)
        try FileManager.default.createDirectory(at: empty, withIntermediateDirectories: true)

        XCTAssertTrue(LibraryStore.isLibraryBackup(libraryBackup))
        XCTAssertFalse(LibraryStore.isLibraryBackup(projectBackup))
        XCTAssertFalse(LibraryStore.isLibraryBackup(empty))
        XCTAssertFalse(LibraryStore.isLibraryBackup(root.appendingPathComponent("Missing", isDirectory: true)))
        XCTAssertFalse(LibraryStore.isLibraryBackup(shelf), "the folder that holds the backups is not one itself")

        try Data("{}".utf8).write(to: projectBackup.appendingPathComponent("library.json"))
        XCTAssertFalse(LibraryStore.isLibraryBackup(projectBackup), "a folder with a project.json stays a project backup")
        XCTAssertEqual(try store.restoreBackup(from: projectBackup).title, "Hill (restored)")
    }

    // MARK: Helpers

    /// A saved project whose first panel has one file of every kind a panel keeps on disk: two frames with a drawing
    /// and its picture each, a photo and two earlier versions on the second frame, a voice take, a sound and a
    /// cut-out. The project also has music, and a second panel with a drawing.
    private func filledProject(title: String) throws -> StoryProject {
        let id = UUID()
        let second = PanelFrame(photo: .picture)
        // The first frame has the panel's id, as in the app, so its drawing and the voice take differ only in their ending.
        var panel = Panel(id: id, text: "A hill", voiceDuration: 1.5, frames: [PanelFrame(id: id), second])
        let boat = Cutout(name: "Boat", width: 300, height: 200)
        let bang = SoundClip(name: "Bang", duration: 0.5)
        panel.cutouts = [boat]
        panel.sounds = [bang]
        let other = Panel(text: "A kite")
        var project = StoryProject(title: title, panels: [panel, other])
        let music = SoundClip(name: "Hum", duration: 3)
        project.music = music
        project = try store.save(project)

        var files = [
            store.photoURL(project: project.id, frame: second.id),
            store.voiceURL(project: project.id, panel: panel.id),
            store.soundURL(project: project.id, sound: bang.id),
            store.soundURL(project: project.id, sound: music.id),
            store.cutoutURL(project: project.id, cutout: boat.id),
            store.drawingURL(project: project.id, panel: other.id)
        ]
        for frame in panel.frames {
            files += [store.drawingURL(project: project.id, panel: frame.id), store.imageURL(project: project.id, panel: frame.id)]
        }
        for (number, file) in files.enumerated() {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data([UInt8(number), 7]).write(to: file)
        }
        try store.addSnapshot(project: project.id, frame: second.id, drawing: Data([1]), date: Date(timeIntervalSince1970: 1_000))
        try store.addSnapshot(project: project.id, frame: second.id, drawing: Data([2]), date: Date(timeIntervalSince1970: 2_000))
        return project
    }

    /// A library with two stamps and two sounds, every file with bytes of its own.
    private func filledLibrary(at folder: URL) throws -> LibraryStore {
        let library = LibraryStore(root: folder)
        try library.addStamp(name: "Keeper", drawing: Data([1, 2]), image: Data([3]), width: 320, height: 480)
        try library.addStamp(name: "Boat", drawing: Data([4]), image: Data([5, 6]), width: 200.5, height: 100)
        let take = root.appendingPathComponent("take-\(UUID().uuidString).m4a")
        try Data([7, 7]).write(to: take)
        try library.addSound(name: "Door creak", copying: take, duration: 1.5)
        try Data([8]).write(to: take)
        try library.addSound(name: "Wave", copying: take, duration: 4.25)
        try FileManager.default.removeItem(at: take)
        return library
    }

    /// The files of a trash entry by the path they had in the project's folder, without its entry.json.
    private func files(of entry: TrashEntry, project: UUID) throws -> [String: Data] {
        var files = try contents(of: store.trashDirectory(project: project, entry: entry.id))
        XCTAssertNotNil(files.removeValue(forKey: "entry.json"), "the entry's folder holds its entry.json")
        return files
    }

    /// The project's files that are not in its trash.
    private func placed(_ project: UUID) throws -> [String: Data] {
        try contents(of: store.directory(for: project)).filter { !$0.key.hasPrefix("trash/") }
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
}
