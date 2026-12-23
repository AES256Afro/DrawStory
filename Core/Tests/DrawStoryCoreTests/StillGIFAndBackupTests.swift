import CoreGraphics
import ImageIO
import XCTest
@testable import DrawStoryCore

final class StillGIFAndBackupTests: XCTestCase {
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

    // MARK: Still

    func testStillShowsDrawingCutoutAndCaptionAtFullSize() throws {
        let plain = PanelFrame()
        let photographed = PanelFrame(photo: .picture)
        var panel = Panel(text: "She came back.", frames: [plain, photographed])
        let boat = Cutout(name: "Boat", x: 0.75, y: 0.25, endX: 0.25, endY: 0.25, width: 200, height: 200)
        panel.cutouts = [boat]
        var project = StoryProject(title: "Still", panels: [Panel(), panel])
        project = try store.save(project)
        XCTAssertFalse(project.showCaptions)

        try writeDrawing(to: store.imageURL(project: project.id, panel: plain.id), x: 0.1...0.3)
        try writeDrawing(to: store.imageURL(project: project.id, panel: photographed.id), x: 0.4...0.6)
        try writeColor(to: store.photoURL(project: project.id, frame: photographed.id), red: 0.1, green: 0.1, blue: 0.9)
        try writeColor(to: store.cutoutURL(project: project.id, cutout: boat.id), red: 0.9, green: 0.1, blue: 0.1)

        // The folder does not exist yet.
        let url = root.appendingPathComponent("Stills/panel.png")
        try StillExporter.export(project: project, store: store, panel: 1, frame: 0, caption: true, to: url)
        let source = try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil))
        XCTAssertEqual(CGImageSourceGetType(source) as String?, "public.png")
        let still = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
        XCTAssertEqual([still.width, still.height], [1920, 1080], "the picture has the project's full size")
        XCTAssertTrue(isDark(still, x: 0.2, y: 0.45), "the frame's drawing is on the left")
        XCTAssertTrue(isWhite(still, x: 0.5, y: 0.45), "the other frame's drawing is not in it")
        XCTAssertTrue(isRed(still, x: 0.75, y: 0.25), "the cut-out is where it starts")
        XCTAssertTrue(isWhite(still, x: 0.25, y: 0.25), "and not where it ends")
        XCTAssertTrue(isWhite(still, x: 0.03, y: 0.05), "the page is white")
        XCTAssertTrue(hasDark(still, y: 0.885, from: 0.3, to: 0.7), "the caption bar sits over the bottom, whatever the project's own caption setting is")

        try StillExporter.export(project: project, store: store, panel: 1, frame: 0, caption: false, to: url)
        let bare = try XCTUnwrap(FramePainter.image(at: url), "the file was replaced")
        XCTAssertTrue(isWhite(bare, x: 0.5, y: 0.885), "no caption unless it is asked for")
        XCTAssertTrue(isDark(bare, x: 0.2, y: 0.45))

        let second = try StillExporter.image(project: project, store: store, panel: 1, frame: 1, caption: false)
        XCTAssertEqual([second.width, second.height], [1920, 1080])
        let corner = color(second, x: 0.03, y: 0.05)
        XCTAssertTrue(corner.b > 150 && corner.r < 110, "frame two's photo fills the picture: \(corner)")
        XCTAssertTrue(isDark(second, x: 0.5, y: 0.45), "with frame two's drawing over it")
        XCTAssertTrue(isRed(second, x: 0.75, y: 0.25), "and the panel's cut-out over both")
    }

    func testStillLeavesAGuidePhotoOutAndFollowsTheProjectsShape() throws {
        let guided = PanelFrame(photo: .guide)
        var project = StoryProject(title: "Tall", width: 1080, height: 1920, panels: [Panel(frames: [guided])])
        project = try store.save(project)
        try writeColor(to: store.photoURL(project: project.id, frame: guided.id), red: 0.1, green: 0.1, blue: 0.9)

        let still = try StillExporter.image(project: project, store: store, panel: 0, frame: 0, caption: true)
        XCTAssertEqual([still.width, still.height], [1080, 1920])
        XCTAssertTrue(isWhite(still, x: 0.5, y: 0.5), "a photo used as a guide stays out of the picture")
        XCTAssertTrue(isWhite(still, x: 0.5, y: 0.885), "a panel without text has no caption bar")

        project.panels[0].frames[0].photo = .picture
        let shown = try StillExporter.image(project: project, store: store, panel: 0, frame: 0, caption: true)
        let middle = color(shown, x: 0.5, y: 0.5)
        XCTAssertTrue(middle.b > 150 && middle.r < 110, "the same photo used as the picture is in it: \(middle)")
    }

    func testAStillOfACloseUpPanelIsItsClosePartAndAZoomGivesTheWholePicture() throws {
        var panel = Panel()
        panel.motion = .closeUp
        // The close part is the left half of the page's width, from 0.2 to 0.7 of its height.
        panel.zoomX = 0.25
        panel.zoomY = 0.45
        panel.zoomWidth = 0.5
        var project = StoryProject(title: "Close", panels: [panel])
        project = try store.save(project)
        // The block covers 0.2 to 0.3 of the page's width and 0.3 to 0.6 of its height.
        try writeDrawing(to: store.imageURL(project: project.id, panel: project.panels[0].id), x: 0.2...0.3)

        let close = try StillExporter.image(project: project, store: store, panel: 0, frame: 0, caption: false)
        XCTAssertEqual([close.width, close.height], [1920, 1080], "a close-up still has the project's full size")
        XCTAssertTrue(isDark(close, x: 0.5, y: 0.5), "the block is twice as large and in the middle")
        XCTAssertTrue(isWhite(close, x: 0.25, y: 0.5), "where the block is on the whole page there is paper")
        XCTAssertTrue(isWhite(close, x: 0.7, y: 0.5))
        XCTAssertTrue(isDark(close, x: 0.5, y: 0.25), "it is twice as tall too, and placed from the top")
        XCTAssertTrue(isWhite(close, x: 0.5, y: 0.1))

        project.panels[0].motion = .zoomIn
        let whole = try StillExporter.image(project: project, store: store, panel: 0, frame: 0, caption: false)
        XCTAssertTrue(isDark(whole, x: 0.25, y: 0.45), "a zoom's still is the whole picture")
        XCTAssertTrue(isWhite(whole, x: 0.5, y: 0.45))
        XCTAssertTrue(isWhite(whole, x: 0.25, y: 0.25))
    }

    func testABlackPageIsBlackInAStillAndInACloseUp() throws {
        var panel = Panel(stillDuration: 1.0)
        panel.blackPage = true
        var project = StoryProject(title: "Night", panels: [panel, Panel(stillDuration: 1.0)])
        project = try store.save(project)

        let black = try StillExporter.image(project: project, store: store, panel: 0, frame: 0, caption: false)
        XCTAssertTrue(isDark(black, x: 0.03, y: 0.05), "the page is black to its corner")
        XCTAssertTrue(isDark(black, x: 0.5, y: 0.5))
        let white = try StillExporter.image(project: project, store: store, panel: 1, frame: 0, caption: false)
        XCTAssertTrue(isWhite(white, x: 0.5, y: 0.5), "the panel after it still has a white page")

        // A close-up of a black page is black too: the page is filled before the zoom.
        project.panels[0].motion = .closeUp
        project.panels[0].zoomWidth = 0.3
        let close = try StillExporter.image(project: project, store: store, panel: 0, frame: 0, caption: false)
        XCTAssertTrue(isDark(close, x: 0.03, y: 0.05) && isDark(close, x: 0.97, y: 0.95))

        var decoded = try JSONDecoder().decode(Panel.self, from: JSONEncoder().encode(project.panels[0]))
        XCTAssertTrue(decoded.blackPage, "the choice is saved with the panel")
        decoded = try JSONDecoder().decode(Panel.self, from: Data(#"{"id":"\#(UUID().uuidString)"}"#.utf8))
        XCTAssertFalse(decoded.blackPage, "a panel saved before the choice existed has a white page")
    }

    func testStillWithABadIndexThrows() throws {
        let project = try store.create(title: "One")
        let url = root.appendingPathComponent("never.png")
        XCTAssertThrowsError(try StillExporter.export(project: project, store: store, panel: 1, frame: 0, caption: false, to: url)) { error in
            XCTAssertEqual(error as? StillError, .noSuchPanel(index: 1, count: 1))
            XCTAssertEqual(error.localizedDescription, "There is no panel number 2. The last one is number 1. Pick a panel and try again.")
        }
        XCTAssertThrowsError(try StillExporter.export(project: project, store: store, panel: -1, frame: 0, caption: false, to: url)) { error in
            XCTAssertEqual(error as? StillError, .noSuchPanel(index: -1, count: 1))
        }
        XCTAssertThrowsError(try StillExporter.export(project: project, store: store, panel: 0, frame: 3, caption: false, to: url)) { error in
            XCTAssertEqual(error as? StillError, .noSuchFrame(index: 3, count: 1))
            XCTAssertEqual(error.localizedDescription, "There is no frame number 4 on this panel. The last one is number 1. Pick a frame and try again.")
        }
        XCTAssertThrowsError(try StillExporter.image(project: StoryProject(title: "Empty", panels: []), store: store, panel: 0, frame: 0, caption: false)) { error in
            XCTAssertEqual(error.localizedDescription, "The project has no panels, so there is no picture to save. Add a panel first.")
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path), "nothing is written for a picture that does not exist")
    }

    // MARK: GIF

    func testGIFPlaysTheStoryAtTheAskedRate() async throws {
        var project = StoryProject(title: "Loop", panels: [Panel(stillDuration: 1.0), Panel(stillDuration: 1.0)])
        project = try store.save(project)
        try writeDrawing(to: store.imageURL(project: project.id, panel: project.panels[0].id), x: 0.1...0.3)
        try writeDrawing(to: store.imageURL(project: project.id, panel: project.panels[1].id), x: 0.7...0.9)

        var exporter = GIFExporter()
        XCTAssertEqual([exporter.maxWidth, exporter.framesPerSecond], [480, 10])
        exporter.temporaryDirectory = try workFolder()
        let output = store.exportURL(title: project.title, fileExtension: "gif")
        let reported = Reported()
        try await exporter.export(project: project, store: store, to: output) { reported.add($0) }

        let source = try XCTUnwrap(CGImageSourceCreateWithURL(output as CFURL, nil))
        XCTAssertEqual(CGImageSourceGetType(source) as String?, "com.compuserve.gif")
        let count = CGImageSourceGetCount(source)
        XCTAssertEqual(Double(count), project.totalDuration * 10, accuracy: 1, "two seconds at 10 pictures a second")
        XCTAssertEqual(loopCount(source), 0, "0 means it repeats forever")
        XCTAssertEqual(delays(source), [Double](repeating: 0.1, count: count), "every picture shows for the same time")

        let first = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
        XCTAssertLessThanOrEqual(first.width, 480)
        XCTAssertGreaterThan(first.width, 470, "a wide project is made as wide as allowed")
        XCTAssertEqual(Double(first.height) / Double(first.width), 1080.0 / 1920.0, accuracy: 0.01)
        XCTAssertTrue(isDark(first, x: 0.2, y: 0.45), "panel one's drawing is on the left")
        XCTAssertTrue(isWhite(first, x: 0.8, y: 0.45))
        let last = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, count - 1, nil))
        XCTAssertEqual([last.width, last.height], [first.width, first.height])
        XCTAssertTrue(isDark(last, x: 0.8, y: 0.45), "panel two's drawing is on the right")
        XCTAssertTrue(isWhite(last, x: 0.2, y: 0.45))

        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: exporter.temporaryDirectory.path), [], "the temporary video is gone")
        XCTAssertEqual(reported.values.last, 1.0)
        XCTAssertEqual(reported.values, reported.values.sorted(), "progress never goes back")
    }

    func testGIFOfOnePanelOfATallProjectKeepsItsShape() async throws {
        var project = StoryProject(title: "Tall", width: 1080, height: 1920, panels: [Panel(stillDuration: 0.6), Panel(stillDuration: 1.0)])
        project = try store.save(project)
        // A wide drawing in a tall frame sits in the middle with white above and below.
        try writeDrawing(to: store.imageURL(project: project.id, panel: project.panels[1].id), x: 0.4...0.6)

        var exporter = GIFExporter(maxWidth: 240, framesPerSecond: 5)
        exporter.temporaryDirectory = try workFolder()
        // The folder does not exist yet.
        let output = root.appendingPathComponent("Shared/tall.gif")
        try await exporter.export(project: project.onlyPanel(project.panels[1].id), store: store, to: output)

        let source = try XCTUnwrap(CGImageSourceCreateWithURL(output as CFURL, nil))
        XCTAssertEqual(CGImageSourceGetType(source) as String?, "com.compuserve.gif")
        XCTAssertEqual(Double(CGImageSourceGetCount(source)), 1.0 * 5, accuracy: 1, "only the one panel, one second at 5 pictures a second")
        XCTAssertEqual(loopCount(source), 0)
        XCTAssertEqual(delays(source), [Double](repeating: 0.2, count: CGImageSourceGetCount(source)))
        let first = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
        XCTAssertLessThanOrEqual(first.width, 240)
        XCTAssertGreaterThan(first.width, 235)
        XCTAssertEqual(Double(first.height) / Double(first.width), 1920.0 / 1080.0, accuracy: 0.01, "tall stays tall")
        XCTAssertTrue(isDark(first, x: 0.5, y: 0.48))
        XCTAssertTrue(isWhite(first, x: 0.5, y: 0.2))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: exporter.temporaryDirectory.path), [], "the temporary video is gone")
    }

    func testGIFRateIsKeptInWholeHundredthsOfASecond() async throws {
        let story = StoryProject(title: "Two seconds", panels: [Panel(stillDuration: 2)])
        XCTAssertEqual(GIFExporter().frameHundredths, 10)
        XCTAssertEqual(GIFExporter().frameCount(for: story), 20)
        XCTAssertEqual(GIFExporter(framesPerSecond: 12).frameHundredths, 8, "12 a second does not fit in whole hundredths, 12.5 does")
        XCTAssertEqual(GIFExporter(framesPerSecond: 12).frameCount(for: story), 25, "so the GIF still lasts two seconds")
        XCTAssertEqual(GIFExporter(framesPerSecond: 30).frameHundredths, 3)
        XCTAssertEqual(GIFExporter(framesPerSecond: 200).frameHundredths, 2, "never faster than 50 a second")
        XCTAssertEqual(GIFExporter(framesPerSecond: 0).frameHundredths, 100, "never slower than 1 a second")

        var project = StoryProject(title: "Short", panels: [Panel(stillDuration: 0.8)])
        project = try store.save(project)
        var exporter = GIFExporter(maxWidth: 160, framesPerSecond: 12)
        exporter.temporaryDirectory = try workFolder()
        let output = root.appendingPathComponent("short.gif")
        try await exporter.export(project: project, store: store, to: output)
        let source = try XCTUnwrap(CGImageSourceCreateWithURL(output as CFURL, nil))
        XCTAssertEqual(delays(source), [Double](repeating: 0.08, count: 10), "0.8 seconds in steps of 0.08")
    }

    func testGIFThatFailsLeavesNothingBehind() async throws {
        var exporter = GIFExporter()
        exporter.temporaryDirectory = try workFolder()
        let output = root.appendingPathComponent("never.gif")
        do {
            try await exporter.export(project: StoryProject(title: "Empty", panels: []), store: store, to: output)
            XCTFail("expected an error")
        } catch let error as ExportError {
            guard case .noPanels = error else { return XCTFail("wrong error: \(error)") }
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: output.path))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: exporter.temporaryDirectory.path), [], "the work folder is removed on failure too")
    }

    // MARK: Backup

    func testBackupRoundTripKeepsTheIdAndEveryFile() throws {
        // Two stores and a backup folder that lies outside both.
        let home = ProjectStore(root: root.appendingPathComponent("iPad A", isDirectory: true))
        let other = ProjectStore(root: root.appendingPathComponent("iPad B", isDirectory: true))
        let shelf = root.appendingPathComponent("Backups/2027", isDirectory: true)
        let project = try filledProject(in: home, title: "Cat/Glass: part 1?")
        let date = Date(timeIntervalSince1970: 1_800_000_000)

        let backup = try home.writeBackup(of: project, into: shelf, date: date)
        let stamp = DateFormatter()
        stamp.locale = Locale(identifier: "en_US_POSIX")
        stamp.dateFormat = "yyyy-MM-dd HH.mm"
        XCTAssertEqual(backup.lastPathComponent, "Cat Glass part 1 backup \(stamp.string(from: date))")
        XCTAssertEqual(backup.deletingLastPathComponent().path, shelf.path)
        let original = try contents(of: home.directory(for: project.id))
        XCTAssertEqual(original.count, 12, "project.json, two drawings with their pictures, a photo, a voice, two sounds, a cut-out and two earlier versions")
        XCTAssertEqual(try contents(of: backup), original, "the backup is the project's folder, file for file")

        let restored = try other.restoreBackup(from: backup)
        XCTAssertEqual(restored.id, project.id, "a store that does not have the project keeps its id")
        XCTAssertEqual(restored, try home.load(project.id))
        XCTAssertEqual(other.list().map(\.id), [project.id])
        XCTAssertEqual(try contents(of: other.directory(for: project.id)), original)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: other.projectsDirectory.path), [project.id.uuidString], "nothing else is left in Projects")
        XCTAssertEqual(other.snapshots(project: project.id, frame: project.panels[0].frames[1].id).count, 2, "earlier versions of a drawing come along")
    }

    func testRestoringNextToTheOriginalMakesACopyWithANewId() throws {
        let project = try filledProject(in: store, title: "Hill")
        let backup = try store.writeBackup(of: project, into: root.appendingPathComponent("Backups", isDirectory: true))
        let before = try contents(of: store.directory(for: project.id))
        Thread.sleep(forTimeInterval: 0.02)

        let copy = try store.restoreBackup(from: backup)
        XCTAssertNotEqual(copy.id, project.id)
        XCTAssertEqual(copy.title, "Hill (restored)")
        XCTAssertEqual(copy.panels, project.panels, "panels, frames, sounds and cut-outs keep their ids")
        XCTAssertEqual(copy.music, project.music)
        XCTAssertGreaterThan(copy.updatedAt, project.updatedAt)
        XCTAssertEqual(store.list().map(\.id), [copy.id, project.id], "both are listed, the copy first because it changed last")
        XCTAssertEqual(try store.load(copy.id), copy)

        XCTAssertEqual(try contents(of: store.directory(for: project.id)), before, "the original's files are untouched")
        XCTAssertEqual(try store.load(project.id).title, "Hill")
        var copied = try contents(of: store.directory(for: copy.id))
        var expected = before
        XCTAssertNotEqual(copied["project.json"], expected["project.json"])
        copied["project.json"] = nil
        expected["project.json"] = nil
        XCTAssertEqual(copied, expected, "every picture and sound came along under the same name")

        let again = try store.restoreBackup(from: backup)
        XCTAssertEqual(Set([project.id, copy.id, again.id]).count, 3, "a second restore makes a second copy")
        XCTAssertEqual(store.list().count, 3)
        XCTAssertEqual(try contents(of: backup), before, "restoring does not change the backup")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: store.projectsDirectory.path).count, 3, "no half-made folder is left in Projects")
    }

    func testRestoreRefusesAFolderThatIsNotABackup() throws {
        let fm = FileManager.default
        let photos = root.appendingPathComponent("Holiday photos", isDirectory: true)
        try fm.createDirectory(at: photos, withIntermediateDirectories: true)
        try Data([1]).write(to: photos.appendingPathComponent("beach.jpg"))
        XCTAssertThrowsError(try store.restoreBackup(from: photos)) { error in
            XCTAssertEqual(error as? BackupError, .noProjectFile(folder: "Holiday photos"))
            XCTAssertEqual(error.localizedDescription, "\"Holiday photos\" is not a project backup: it has no project.json. Choose the backup folder itself, the one that holds project.json.")
        }
        XCTAssertThrowsError(try store.restoreBackup(from: root.appendingPathComponent("Missing", isDirectory: true))) { error in
            XCTAssertEqual(error as? BackupError, .noProjectFile(folder: "Missing"))
        }

        let broken = root.appendingPathComponent("Broken", isDirectory: true)
        try fm.createDirectory(at: broken, withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: broken.appendingPathComponent("project.json"))
        XCTAssertThrowsError(try store.restoreBackup(from: broken)) { error in
            XCTAssertEqual(error as? BackupError, .unreadable(folder: "Broken"))
            XCTAssertEqual(error.localizedDescription, "The project.json in \"Broken\" cannot be read. The backup may be damaged or incomplete. Try another copy of it.")
        }

        let later = root.appendingPathComponent("Later", isDirectory: true)
        try fm.createDirectory(at: later, withIntermediateDirectories: true)
        let json = """
        {"formatVersion":\(StoryProject.currentFormat + 1),"id":"\(UUID().uuidString)","title":"Later","holograms":[1,2,3]}
        """
        try Data(json.utf8).write(to: later.appendingPathComponent("project.json"))
        XCTAssertThrowsError(try store.restoreBackup(from: later)) { error in
            XCTAssertEqual(error as? BackupError, .newerFormat(folder: "Later"))
            XCTAssertEqual(error.localizedDescription, "\"Later\" was made by a newer version of the app. Update the app, then restore it again.")
        }

        XCTAssertTrue(store.list().isEmpty)
        XCTAssertEqual((try? fm.contentsOfDirectory(atPath: store.projectsDirectory.path)) ?? [], [], "a refused restore leaves nothing in Projects")
    }

    func testBackupFromAnOlderVersionRestoresWithDefaults() throws {
        let id = UUID()
        let panel = UUID()
        let old = root.appendingPathComponent("Hill backup 2025-03-01 09.30", isDirectory: true)
        try FileManager.default.createDirectory(at: old.appendingPathComponent("panels", isDirectory: true), withIntermediateDirectories: true)
        let json = """
        {"id":"\(id.uuidString)","title":"Hill","panels":[{"id":"\(panel.uuidString)","text":"A hill"}]}
        """
        try Data(json.utf8).write(to: old.appendingPathComponent("project.json"))
        try Data([5]).write(to: old.appendingPathComponent("panels/\(panel.uuidString).png"))

        let restored = try store.restoreBackup(from: old)
        XCTAssertEqual(restored.id, id)
        XCTAssertEqual(restored.formatVersion, StoryProject.currentFormat)
        XCTAssertEqual(restored.panels[0].frames.map(\.id), [panel], "the panel's only frame still points at its picture")
        XCTAssertEqual(try Data(contentsOf: store.imageURL(project: id, panel: panel)), Data([5]))
    }

    func testSecondBackupInTheSameMinuteGetsANumber() throws {
        let project = try filledProject(in: store, title: "Hill")
        let shelf = root.appendingPathComponent("Backups", isDirectory: true)
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        let first = try store.writeBackup(of: project, into: shelf, date: date)
        let second = try store.writeBackup(of: project, into: shelf, date: date)
        let third = try store.writeBackup(of: project, into: shelf, date: date)
        XCTAssertTrue(first.lastPathComponent.hasPrefix("Hill backup "))
        XCTAssertEqual(second.lastPathComponent, first.lastPathComponent + " 2")
        XCTAssertEqual(third.lastPathComponent, first.lastPathComponent + " 3")
        XCTAssertEqual(try contents(of: second), try contents(of: first), "the first backup is not written over")
        XCTAssertEqual(try contents(of: third), try contents(of: first))

        XCTAssertThrowsError(try store.writeBackup(of: StoryProject(title: "Draft"), into: shelf, date: date)) { error in
            XCTAssertEqual(error as? BackupError, .notSaved(title: "Draft"))
            XCTAssertEqual(error.localizedDescription, "\"Draft\" has no saved files yet, so there is nothing to back up. Change something in it so it is saved, then try again.")
        }
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: shelf.path).count, 3)
    }

    func testBackupIntoTheProjectsOwnFolderIsRefused() throws {
        let project = try filledProject(in: store, title: "Hill")
        let before = try contents(of: store.directory(for: project.id))
        // The second folder does not exist yet, and the third reaches the project through a link.
        let link = root.appendingPathComponent("Shortcut")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: store.directory(for: project.id))
        for folder in [store.directory(for: project.id), store.panelsDirectory(project.id).appendingPathComponent("New/Backups", isDirectory: true), link] {
            XCTAssertThrowsError(try store.writeBackup(of: project, into: folder), folder.lastPathComponent) { error in
                XCTAssertEqual(error as? BackupError, .insideProject)
                XCTAssertEqual(error.localizedDescription, "A backup cannot be kept inside the project's own folder. Choose a folder somewhere else.")
            }
        }
        XCTAssertEqual(try contents(of: store.directory(for: project.id)), before, "nothing was added to the project")
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.panelsDirectory(project.id).appendingPathComponent("New").path))

        // Next to the other projects is fine: the copy does not hold itself.
        let beside = try store.writeBackup(of: project, into: store.projectsDirectory)
        XCTAssertEqual(try contents(of: beside), before)
        XCTAssertEqual(store.list().map(\.id), [project.id], "a backup folder in Projects is not taken for a project")
    }

    // MARK: Helpers

    private final class Reported: @unchecked Sendable {
        private let lock = NSLock()
        private var all: [Double] = []
        func add(_ value: Double) { lock.lock(); all.append(value); lock.unlock() }
        var values: [Double] { lock.lock(); defer { lock.unlock() }; return all }
    }

    /// An empty folder for the GIF exporter's temporary files, so a test can see what it leaves there.
    private func workFolder() throws -> URL {
        let folder = root.appendingPathComponent("Work-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    private func loopCount(_ source: CGImageSource) -> Int? {
        let properties = CGImageSourceCopyProperties(source, nil) as? [CFString: Any]
        let gif = properties?[kCGImagePropertyGIFDictionary] as? [CFString: Any]
        return gif?[kCGImagePropertyGIFLoopCount] as? Int
    }

    /// Seconds each picture of a GIF shows, as stored in the file.
    private func delays(_ source: CGImageSource) -> [Double] {
        (0..<CGImageSourceGetCount(source)).map { index in
            let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any]
            let gif = properties?[kCGImagePropertyGIFDictionary] as? [CFString: Any]
            return ((gif?[kCGImagePropertyGIFUnclampedDelayTime] as? Double ?? -1) * 100).rounded() / 100
        }
    }

    /// A saved project with one file of every kind a project keeps on disk.
    private func filledProject(in store: ProjectStore, title: String) throws -> StoryProject {
        let second = PanelFrame(photo: .picture)
        var panel = Panel(text: "A hill", voiceDuration: 1.5, frames: [PanelFrame(), second])
        let boat = Cutout(name: "Boat", width: 300, height: 200)
        let bang = SoundClip(name: "Bang", duration: 0.5)
        panel.cutouts = [boat]
        panel.sounds = [bang]
        var project = StoryProject(title: title, panels: [panel, Panel()])
        let music = SoundClip(name: "Hum", duration: 3)
        project.music = music
        project = try store.save(project)

        var files = [
            store.photoURL(project: project.id, frame: second.id),
            store.voiceURL(project: project.id, panel: panel.id),
            store.soundURL(project: project.id, sound: bang.id),
            store.soundURL(project: project.id, sound: music.id),
            store.cutoutURL(project: project.id, cutout: boat.id)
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

    private func isRed(_ image: CGImage, x: Double, y: Double) -> Bool {
        let c = color(image, x: x, y: y)
        return c.r > 150 && c.g < 110 && c.b < 110
    }

    private func hasDark(_ image: CGImage, y: Double, from: Double, to: Double) -> Bool {
        stride(from: from, through: to, by: 0.004).contains { isDark(image, x: $0, y: y) }
    }

    /// A transparent picture with a dark block between the given fractions of its width.
    private func writeDrawing(to url: URL, x: ClosedRange<Double>) throws {
        let width = 480.0
        let height = 270.0
        let context = CGContext(data: nil, width: Int(width), height: Int(height), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(red: 0.1, green: 0.1, blue: 0.1, alpha: 1))
        context.fill(CGRect(x: x.lowerBound * width, y: height * 0.4, width: (x.upperBound - x.lowerBound) * width, height: height * 0.3))
        try write(context.makeImage()!, to: url)
    }

    private func writeColor(to url: URL, red: Double, green: Double, blue: Double) throws {
        let context = CGContext(data: nil, width: 400, height: 300, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(red: red, green: green, blue: blue, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 400, height: 300))
        try write(context.makeImage()!, to: url)
    }

    private func write(_ image: CGImage, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let type = url.pathExtension == "jpg" ? "public.jpeg" : "public.png"
        let destination = try XCTUnwrap(CGImageDestinationCreateWithURL(url as CFURL, type as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
    }
}
