import XCTest
@testable import DrawStoryCore

final class SyncTests: XCTestCase {
    /// One device: its own projects, library and record of the sync, and an engine pointed at the shared home.
    private struct Device {
        var store: ProjectStore
        var library: LibraryStore
        var stateFile: URL
        var engine: SyncEngine

        @discardableResult
        func sync(skipping: Set<UUID> = [], now: Date = Date()) throws -> SyncReport {
            try engine.run(skipping: skipping, now: now)
        }
    }

    private var root: URL!
    private var home: URL!
    private var a: Device!
    private var b: Device!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("drawstory-tests-\(UUID().uuidString)", isDirectory: true)
        // The folder a person picked. The home is made inside it by the first run.
        let picked = root.appendingPathComponent("Cloud", isDirectory: true)
        try FileManager.default.createDirectory(at: picked, withIntermediateDirectories: true)
        home = SyncEngine.home(in: picked)
        a = device("iPad A")
        b = device("iPad B")
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    // MARK: First runs

    func testFirstRunSendsEverythingAndWritesTheMarker() throws {
        let hill = try filledProject(in: a.store, title: "Hill")
        let kite = try a.store.load(a.store.create(title: "Kite").id)
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        XCTAssertNil(SyncEngine.lastRun(stateFile: a.stateFile))
        let said = Said()
        // What an earlier run that was stopped while it sent Kite left behind.
        let leftover = a.engine.projectsDirectory.appendingPathComponent("sending-\(kite.id.uuidString)/panels", isDirectory: true)
        try FileManager.default.createDirectory(at: leftover, withIntermediateDirectories: true)
        try Data([1]).write(to: leftover.appendingPathComponent("half.png"))

        let report = try a.engine.run(now: now) { said.add($0) }
        XCTAssertEqual(report.pushed, ["Hill", "Kite"])
        XCTAssertEqual(report.filesCopied, 13, "the twelve files of Hill and Kite's project.json")
        XCTAssertEqual(report.pulled + report.keptBoth + report.removedElsewhere + report.movedToRemoved + report.warnings, [])
        XCTAssertEqual(report.summary, "Sent 2 projects. Nothing else had changed.")
        XCTAssertEqual(said.all, ["Checking the sync folder", "Sending \"Hill\" to the sync folder", "Sending \"Kite\" to the sync folder", "Checking the library"])

        let fm = FileManager.default
        XCTAssertEqual(Set(try fm.contentsOfDirectory(atPath: home.path)), ["DrawStory sync.json", "Projects"], "no library, removals or Removed folder before there is something to keep in them")
        let marker = try json(at: home.appendingPathComponent("DrawStory sync.json"))
        XCTAssertEqual(Set(marker.keys), ["format", "id"])
        XCTAssertEqual(marker["format"] as? Int, 2)
        XCTAssertNotNil((marker["id"] as? String).flatMap { UUID(uuidString: $0) })
        XCTAssertEqual(Set(try fm.contentsOfDirectory(atPath: a.engine.projectsDirectory.path)), [hill.id.uuidString, kite.id.uuidString], "no half-made folder is left")
        XCTAssertEqual(Set(try contents(of: a.engine.directory(for: kite.id)).keys), ["manifest.json", "project.json"], "and nothing of the stopped run is in the project")

        let own = try contents(of: a.store.directory(for: hill.id))
        XCTAssertEqual(own.count, 12)
        var sent = try contents(of: a.engine.directory(for: hill.id))
        let list = try XCTUnwrap(sent.removeValue(forKey: "manifest.json"), "the home keeps a manifest next to the project's files")
        XCTAssertEqual(sent, own, "every file is in the home, byte for byte")

        let manifest = try ProjectStore.decoder.decode(SyncManifest.self, from: list)
        XCTAssertEqual(manifest.updatedAt, hill.updatedAt)
        XCTAssertEqual(Set(manifest.files.keys), Set(own.keys).subtracting(["project.json"]), "every file but project.json, by its path in the project's folder")
        let voice = "panels/\(hill.panels[0].id.uuidString).m4a"
        XCTAssertEqual(manifest.files[voice], SyncManifest.Entry(size: 2, sha256: SyncEngine.sha256(try XCTUnwrap(own[voice]))))
        XCTAssertEqual(manifest.files[voice]?.sha256.count, 64)
        let written = try json(at: a.engine.manifestFile(hill.id))
        XCTAssertEqual(Set(written.keys), ["files", "updatedAt"])
        XCTAssertEqual(Set(try XCTUnwrap((written["files"] as? [String: [String: Any]])?[voice]).keys), ["sha256", "size"])

        let state = try XCTUnwrap(SyncEngine.readState(a.stateFile))
        XCTAssertEqual(state.bases, [hill.id.uuidString: hill.updatedAt, kite.id.uuidString: kite.updatedAt], "the record holds what both sides now have")
        XCTAssertEqual(state.home?.uuidString, marker["id"] as? String)
        XCTAssertEqual(try XCTUnwrap(SyncEngine.lastRun(stateFile: a.stateFile)).timeIntervalSince(now), 0, accuracy: 0.001)
        XCTAssertEqual(Set(try json(at: a.stateFile).keys), ["bases", "home", "lastRun", "waiting"])
    }

    func testASecondDevicesFirstRunBringsEverythingInByteForByte() throws {
        let hill = try filledProject(in: a.store, title: "Hill")
        let kite = try a.store.create(title: "Kite")
        // The trash and the history of posts live in the project's folder too.
        try a.store.moveToTrash(frame: hill.panels[1].frames[0], of: hill.panels[1].id, index: 0, label: "Panel 1.2, frame 1", project: hill.id)
        try a.store.appendToPostLog([PostRecord(service: "Files", succeeded: true, message: "Saved to Files")], project: hill.id)
        let own = try contents(of: a.store.directory(for: hill.id))
        XCTAssertEqual(own.count, 14, "the twelve files, the trash entry and posts.json")
        try a.sync()

        let report = try b.sync()
        XCTAssertEqual(Set(report.pulled), ["Hill", "Kite"])
        XCTAssertEqual(report.pushed, [])
        XCTAssertEqual(report.filesCopied, 15)
        XCTAssertEqual(report.summary, "Brought in 2 projects. Nothing else had changed.")
        XCTAssertEqual(report.warnings, [])

        XCTAssertEqual(try contents(of: b.store.directory(for: hill.id)), own, "the same files with the same bytes, and no manifest")
        XCTAssertEqual(b.store.trash(project: hill.id), a.store.trash(project: hill.id))
        XCTAssertEqual(b.store.postLog(hill.id).map(\.message), ["Saved to Files"])
        XCTAssertEqual(try contents(of: b.store.directory(for: kite.id)), try contents(of: a.store.directory(for: kite.id)))
        XCTAssertEqual(b.store.list(), a.store.list())
        XCTAssertEqual(b.store.snapshots(project: hill.id, frame: hill.panels[0].frames[1].id).count, 2, "earlier versions of a drawing come along")
        XCTAssertEqual(Set(try FileManager.default.contentsOfDirectory(atPath: b.store.projectsDirectory.path)), [hill.id.uuidString, kite.id.uuidString], "no half-made folder is left")
        XCTAssertEqual(SyncEngine.readState(b.stateFile)?.bases, SyncEngine.readState(a.stateFile)?.bases)
    }

    // MARK: Changes on one side

    func testAnEditOnOneDeviceReachesTheOtherAndOnlyChangedFilesAreRewritten() throws {
        let hill = try filledProject(in: a.store, title: "Hill")
        try a.sync()
        try b.sync()
        let inHome = a.engine.directory(for: hill.id)
        let homeDates = try modified(in: inHome)
        let deviceDates = try modified(in: b.store.directory(for: hill.id))
        Thread.sleep(forTimeInterval: 0.05)

        // One drawing changes, an earlier version of it is kept, and the voice take goes.
        var edited = try a.store.load(hill.id)
        let panel = edited.panels[0]
        let drawing = "panels/\(panel.frames[0].id.uuidString).drawing"
        let voice = "panels/\(panel.id.uuidString).m4a"
        try Data([42, 42, 42]).write(to: a.store.drawingURL(project: hill.id, panel: panel.frames[0].id))
        try a.store.addSnapshot(project: hill.id, frame: panel.frames[0].id, drawing: Data([0, 7]), date: Date(timeIntervalSince1970: 3_000))
        try FileManager.default.removeItem(at: a.store.voiceURL(project: hill.id, panel: panel.id))
        edited.panels[0].voiceDuration = nil
        try a.store.save(edited)
        let own = try contents(of: a.store.directory(for: hill.id))
        let changed = Set(own.keys.filter { $0 == drawing || $0 == "project.json" || $0.hasPrefix("history/\(panel.frames[0].id.uuidString)/") })
        XCTAssertEqual(changed.count, 3)

        let sent = try a.sync()
        XCTAssertEqual(sent.pushed, ["Hill"])
        XCTAssertEqual(sent.filesCopied, 3, "the drawing, its earlier version and project.json")
        var files = try contents(of: inHome)
        files["manifest.json"] = nil
        XCTAssertEqual(files, own, "the home has the new version, and the voice take is gone from it")
        XCTAssertNil(files[voice])
        let newHomeDates = try modified(in: inHome)
        for path in own.keys where !changed.contains(path) {
            XCTAssertEqual(newHomeDates[path], homeDates[path], "\(path) did not change and was not written again")
        }
        XCTAssertGreaterThan(try XCTUnwrap(newHomeDates[drawing]), try XCTUnwrap(homeDates[drawing]))

        let got = try b.sync()
        XCTAssertEqual(got.pulled, ["Hill"])
        XCTAssertEqual(got.filesCopied, 3)
        XCTAssertEqual(try contents(of: b.store.directory(for: hill.id)), own)
        let newDeviceDates = try modified(in: b.store.directory(for: hill.id))
        for path in own.keys where !changed.contains(path) {
            XCTAssertEqual(newDeviceDates[path], deviceDates[path], "\(path) did not change and was not written again")
        }
        XCTAssertEqual(try b.store.load(hill.id), try a.store.load(hill.id))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: b.store.projectsDirectory.path), [hill.id.uuidString])
    }

    func testTheBaseDecidesAndNotTheClock() throws {
        let hill = try filledProject(in: a.store, title: "Hill")
        try a.sync()
        try b.sync()

        // B's clock is an hour behind, so its real change carries an earlier time than the version both have.
        var changed = try b.store.load(hill.id)
        changed.panels[0].text = "Changed on B"
        try write(changed, updatedAt: hill.updatedAt.addingTimeInterval(-3_600), in: b.store)
        try Data([9, 9, 9]).write(to: b.store.imageURL(project: hill.id, panel: hill.panels[0].frames[0].id))

        let sent = try b.sync()
        XCTAssertEqual(sent.pushed, ["Hill"], "it differs from the base, and the home does not")
        XCTAssertEqual(sent.keptBoth + sent.pulled, [])
        let got = try a.sync()
        XCTAssertEqual(got.pulled, ["Hill"], "the home differs from the base, and this device does not")
        XCTAssertEqual(got.keptBoth + got.pushed, [])

        let arrived = try a.store.load(hill.id)
        XCTAssertEqual(arrived.panels[0].text, "Changed on B")
        XCTAssertLessThan(arrived.updatedAt, hill.updatedAt, "the version that won is the earlier one by the clock")
        XCTAssertEqual(try contents(of: a.store.directory(for: hill.id)), try contents(of: b.store.directory(for: hill.id)))
        XCTAssertEqual(a.store.list().count, 1)
    }

    func testSkippingLeavesAnOpenProjectAloneOnBothSides() throws {
        let hill = try filledProject(in: a.store, title: "Hill")
        let kite = try a.store.create(title: "Kite")
        try a.sync()
        try b.sync()
        let oldHill = try contents(of: b.store.directory(for: hill.id))
        let oldKite = try contents(of: b.store.directory(for: kite.id))
        try edit(hill.id, on: a, text: "Open on A", drawing: [1])
        try edit(kite.id, on: a, text: "Closed", drawing: [2])

        let sent = try a.sync(skipping: [hill.id])
        XCTAssertEqual(sent.pushed, ["Kite"])
        var inHome = try contents(of: a.engine.directory(for: hill.id))
        inHome["manifest.json"] = nil
        XCTAssertEqual(inHome, oldHill, "the open project's folder in the home is untouched")

        // On B it is Kite that is open.
        let got = try b.sync(skipping: [kite.id])
        XCTAssertEqual(got.pulled + got.pushed, [])
        XCTAssertEqual(try contents(of: b.store.directory(for: kite.id)), oldKite)
        XCTAssertEqual(try contents(of: b.store.directory(for: hill.id)), oldHill)

        XCTAssertEqual(try a.sync().pushed, ["Hill"], "once it is closed it is sent")
        XCTAssertEqual(Set(try b.sync().pulled), ["Hill", "Kite"])
        XCTAssertEqual(try contents(of: b.store.projectsDirectory), try contents(of: a.store.projectsDirectory))
    }

    func testASecondRunWithNoChangesCopiesNothing() throws {
        let hill = try filledProject(in: a.store, title: "Hill")
        _ = try a.store.create(title: "Kite")
        try a.library.addStamp(name: "Keeper", drawing: Data([1, 2]), image: Data([3]), width: 320, height: 480)
        try a.sync()
        try b.sync()
        let inHome = try contents(of: home)
        let homeDates = try modified(in: home)
        let deviceDates = [try modified(in: b.store.projectsDirectory), try modified(in: b.library.root)]
        XCTAssertNotNil(inHome["Projects/\(hill.id.uuidString)/manifest.json"])
        XCTAssertNotNil(inHome["Library/library.json"])
        Thread.sleep(forTimeInterval: 0.05)

        for device in [a!, b!] {
            let report = try device.sync()
            XCTAssertEqual(report.filesCopied, 0)
            XCTAssertEqual(report.pushed + report.pulled + report.keptBoth + report.warnings, [])
            XCTAssertEqual([report.stampsAdded, report.soundsAdded, report.stampsSent, report.soundsSent], [0, 0, 0, 0])
            XCTAssertEqual(report.summary, "Nothing had changed.")
        }
        XCTAssertEqual(try contents(of: home), inHome)
        XCTAssertEqual(try modified(in: home), homeDates, "nothing in the home was written again: no file, no manifest, no index")
        XCTAssertEqual([try modified(in: b.store.projectsDirectory), try modified(in: b.library.root)], deviceDates, "and nothing on the device")
    }

    func testAProjectSavedWhileItIsBroughtInIsNotWrittenOver() throws {
        let hill = try filledProject(in: a.store, title: "Hill")
        try a.sync()
        try b.sync()
        try edit(hill.id, on: a, text: "Edited on A", drawing: [1, 1, 1])
        try a.sync()

        // The person opens the project on B and saves it just as the run starts to bring it in.
        let store = b.store
        let id = hill.id
        let report = try b.engine.run { line in
            guard line.hasPrefix("Bringing"), var open = try? store.load(id) else { return }
            Thread.sleep(forTimeInterval: 0.02)
            open.panels[0].text = "Saved meanwhile"
            _ = try? store.save(open)
        }
        XCTAssertEqual(report.pulled, [])
        XCTAssertEqual(report.warnings, ["\"Hill\" was changed on this device while it was syncing, so it was left for the next sync."])
        XCTAssertEqual(try b.store.load(hill.id).panels[0].text, "Saved meanwhile", "what was saved in the meantime is still there")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: b.store.projectsDirectory.path), [hill.id.uuidString])

        let next = try b.sync()
        XCTAssertEqual(next.keptBoth, ["Hill"], "the next run finds both sides changed and keeps both")
        XCTAssertEqual(try b.store.load(hill.id).panels[0].text, "Saved meanwhile")
        XCTAssertEqual(Set(b.store.list().map { $0.panels[0].text }), ["Saved meanwhile", "Edited on A"])
    }

    // MARK: Changes on both sides

    func testEditsOnBothSidesKeepBothAndBothDevicesEndTheSame() throws {
        let hill = try filledProject(in: a.store, title: "Hill")
        try a.sync()
        try b.sync()
        let fromA = try edit(hill.id, on: a, text: "Edited on A", drawing: [1, 1, 1])
        let fromB = try edit(hill.id, on: b, text: "Edited on B", drawing: [2, 2])
        XCTAssertGreaterThan(fromB.updatedAt, fromA.updatedAt)
        XCTAssertEqual(try a.sync().pushed, ["Hill"], "the first device to run finds the home unchanged")

        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let report = try b.sync(now: now)
        XCTAssertEqual(report.keptBoth, ["Hill"])
        XCTAssertEqual(report.pushed + report.pulled + report.warnings, [])
        XCTAssertEqual(report.summary, "No projects were sent or brought in. Both versions of 1 project were kept.")

        // B's version is the later one, so it is the project on both sides. A's version came from the home.
        let copy = SyncEngine.copyID(of: hill.id, changed: fromA.updatedAt)
        XCTAssertNotEqual(copy, hill.id)
        XCTAssertEqual(Set(b.store.list().map(\.id)), [hill.id, copy])
        XCTAssertEqual(try b.store.load(hill.id), fromB)
        let kept = try b.store.load(copy)
        XCTAssertEqual(kept.title, "Hill (copy from the sync folder, \(SyncEngine.minuteStamp(now)))")
        XCTAssertEqual(kept.panels, fromA.panels, "panels, frames, sounds and cut-outs keep their ids")
        XCTAssertEqual(kept.music, fromA.music)
        var copied = try contents(of: b.store.directory(for: copy))
        var original = try contents(of: a.store.directory(for: hill.id))
        copied["project.json"] = nil
        original["project.json"] = nil
        XCTAssertEqual(copied, original, "every file of A's version is in the copy under the same name")
        XCTAssertEqual(copied["panels/\(hill.panels[0].frames[0].id.uuidString).drawing"], Data([1, 1, 1]))
        XCTAssertTrue(FileManager.default.fileExists(atPath: a.engine.projectFile(copy).path), "the copy is sent as a new project in the same run")

        let got = try a.sync()
        XCTAssertEqual(Set(got.pulled), ["Hill", kept.title])
        XCTAssertEqual(got.keptBoth, [])
        let settled = try b.sync()
        XCTAssertEqual(settled.filesCopied, 0)
        XCTAssertEqual(settled.summary, "Nothing had changed.")
        XCTAssertEqual(try contents(of: a.store.projectsDirectory), try contents(of: b.store.projectsDirectory), "both devices hold the same two projects, byte for byte")
        XCTAssertEqual(a.store.list().count, 2)
        XCTAssertEqual(try a.store.load(hill.id).panels[0].text, "Edited on B")
        XCTAssertEqual(try a.sync().filesCopied, 0)
    }

    func testTheOlderOfTwoChangedVersionsIsKeptAsACopyNamedAfterItsDevice() throws {
        let hill = try filledProject(in: a.store, title: "Hill")
        try a.sync()
        try b.sync()
        let fromB = try edit(hill.id, on: b, text: "Edited on B", drawing: [2, 2])
        let fromA = try edit(hill.id, on: a, text: "Edited on A", drawing: [1, 1, 1])
        try a.sync()

        // B's version is the earlier one this time, so the home's version takes its place.
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let report = try b.sync(now: now)
        XCTAssertEqual(report.keptBoth, ["Hill"])
        let copy = SyncEngine.copyID(of: hill.id, changed: fromB.updatedAt)
        XCTAssertEqual(try b.store.load(hill.id), fromA)
        XCTAssertEqual(try contents(of: b.store.directory(for: hill.id)), try contents(of: a.store.directory(for: hill.id)))
        let kept = try b.store.load(copy)
        XCTAssertEqual(kept.title, "Hill (copy from iPad B, \(SyncEngine.minuteStamp(now)))")
        XCTAssertEqual(kept.panels, fromB.panels)
        XCTAssertEqual(try Data(contentsOf: b.store.drawingURL(project: copy, panel: hill.panels[0].frames[0].id)), Data([2, 2]))

        XCTAssertEqual(try a.sync().pulled, [kept.title])
        XCTAssertEqual(try b.sync().filesCopied, 0)
        XCTAssertEqual(try contents(of: a.store.projectsDirectory), try contents(of: b.store.projectsDirectory))
        XCTAssertEqual(Set(a.store.list().map(\.id)), [hill.id, copy])
    }

    func testAnotherSyncFolderIsComparedFromTheStart() throws {
        let hill = try filledProject(in: a.store, title: "Hill")
        try a.sync()
        // The same project in a second folder, changed there by another device.
        let other = root.appendingPathComponent("Server/DrawStory", isDirectory: true)
        try FileManager.default.createDirectory(at: other.deletingLastPathComponent(), withIntermediateDirectories: true)
        let c = device("iPad C", home: other)
        try FileManager.default.createDirectory(at: c.store.projectsDirectory, withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: a.store.directory(for: hill.id), to: c.store.directory(for: hill.id))
        let elsewhere = try edit(hill.id, on: c, text: "Changed elsewhere", drawing: [7])
        try c.sync()

        // A is pointed at that folder and keeps its record. The base in it belongs to the first folder.
        let moved = Device(store: a.store, library: a.library, stateFile: a.stateFile, engine: SyncEngine(store: a.store, library: a.library, home: other, stateFile: a.stateFile, deviceName: "iPad A"))
        let report = try moved.sync()
        XCTAssertEqual(report.keptBoth, ["Hill"], "without a base for this folder, a project that differs is kept in both versions")
        XCTAssertEqual(report.pulled, [])
        XCTAssertEqual(a.store.list().count, 2)
        XCTAssertEqual(try a.store.load(hill.id), elsewhere)
        XCTAssertEqual(try a.store.load(SyncEngine.copyID(of: hill.id, changed: hill.updatedAt)).panels, hill.panels)
    }

    // MARK: Removals

    func testARemovalMovesTheHomesFolderAndTheOtherDeviceKeepsItsCopy() throws {
        let hill = try filledProject(in: a.store, title: "Cat/Glass: part 1?")
        try a.sync()
        try b.sync()
        let inHome = try contents(of: a.engine.directory(for: hill.id))
        let onB = try contents(of: b.store.directory(for: hill.id))
        let removedAt = Date()

        try a.store.delete(hill.id)
        try SyncEngine.noteRemoved(project: hill.id, date: removedAt, stateFile: a.stateFile)
        XCTAssertEqual(SyncEngine.readState(a.stateFile)?.waiting.projects.map(\.id), [hill.id])
        let report = try a.sync()
        XCTAssertEqual(report.movedToRemoved, ["Cat/Glass: part 1?"])
        XCTAssertEqual(report.pushed + report.pulled + report.warnings, [])
        XCTAssertEqual(report.summary, "No projects were sent or brought in. 1 project removed on this device was moved to Removed in the sync folder.")

        let fm = FileManager.default
        XCTAssertFalse(fm.fileExists(atPath: a.engine.directory(for: hill.id).path))
        let kept = a.engine.removedDirectory.appendingPathComponent("Cat Glass part 1 \(SyncEngine.minuteStamp(removedAt))", isDirectory: true)
        XCTAssertEqual(try contents(of: kept), inHome, "the folder is moved as it is and nothing in it is deleted")
        let listed = try ProjectStore.decoder.decode(SyncRemovals.self, from: Data(contentsOf: a.engine.removalsFile))
        XCTAssertEqual(listed.projects.map(\.id), [hill.id])
        XCTAssertEqual(listed.projects[0].date.timeIntervalSince(removedAt), 0, accuracy: 0.001)
        XCTAssertEqual(listed.stamps + listed.sounds + listed.actions + listed.cast, [])
        let written = try json(at: a.engine.removalsFile)
        XCTAssertEqual(Set(written.keys), ["actions", "cast", "projects", "sounds", "stamps"])
        XCTAssertEqual(Set(try XCTUnwrap((written["projects"] as? [[String: Any]])?.first).keys), ["date", "id"])
        let state = try XCTUnwrap(SyncEngine.readState(a.stateFile))
        XCTAssertEqual(state.waiting.projects, [], "the removal is passed on and no longer waits")
        XCTAssertEqual(state.bases, [:])

        for _ in 0..<2 {
            let other = try b.sync()
            XCTAssertEqual(other.removedElsewhere, ["Cat/Glass: part 1?"], "every run says so until the person decides")
            XCTAssertEqual(other.pushed + other.pulled + other.warnings, [])
            XCTAssertEqual(other.filesCopied, 0)
            XCTAssertEqual(other.summary, "No projects were sent or brought in. 1 project removed on another device is still on this one.")
        }
        XCTAssertEqual(try contents(of: b.store.directory(for: hill.id)), onB, "a project is never deleted from a device because another device removed it")
        XCTAssertFalse(fm.fileExists(atPath: a.engine.directory(for: hill.id).path), "and it is not sent back")
        XCTAssertEqual(try a.sync().pulled, [])
        XCTAssertTrue(a.store.list().isEmpty)

        // B removes it too: nothing is left to move, and the removal stops waiting.
        try b.store.delete(hill.id)
        try SyncEngine.noteRemoved(project: hill.id, stateFile: b.stateFile)
        XCTAssertEqual(try b.sync().summary, "Nothing had changed.")
        XCTAssertEqual(SyncEngine.readState(b.stateFile)?.waiting.projects, [])
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: a.engine.removedDirectory.path).count, 1)

        // A second project with the same title, removed in the same minute, gets a number.
        let again = try a.store.create(title: "Cat/Glass: part 1?")
        try a.sync()
        try a.store.delete(again.id)
        try SyncEngine.noteRemoved(project: again.id, date: removedAt, stateFile: a.stateFile)
        try a.sync()
        XCTAssertEqual(Set(try fm.contentsOfDirectory(atPath: a.engine.removedDirectory.path)), [kept.lastPathComponent, kept.lastPathComponent + " 2"])
        XCTAssertEqual(try contents(of: kept), inHome, "the first removed folder is not written over")
    }

    func testARemovedProjectEditedOnAnotherDeviceAfterwardsComesBack() throws {
        let hill = try filledProject(in: a.store, title: "Hill")
        try a.sync()
        try b.sync()
        try a.store.delete(hill.id)
        try SyncEngine.noteRemoved(project: hill.id, stateFile: a.stateFile)
        XCTAssertEqual(try a.sync().movedToRemoved, ["Hill"])

        let edited = try edit(hill.id, on: b, text: "Still needed", drawing: [5])
        let sent = try b.sync()
        XCTAssertEqual(sent.pushed, ["Hill"], "it was changed after the removal, so it lives")
        XCTAssertEqual(sent.removedElsewhere, [])
        XCTAssertEqual(try ProjectStore.decoder.decode(SyncRemovals.self, from: Data(contentsOf: a.engine.removalsFile)).projects, [], "the removal is taken out of removed.json")

        let got = try a.sync()
        XCTAssertEqual(got.pulled, ["Hill"])
        XCTAssertEqual(try a.store.load(hill.id), edited)
        XCTAssertEqual(try contents(of: a.store.directory(for: hill.id)), try contents(of: b.store.directory(for: hill.id)))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: a.engine.removedDirectory.path).count, 1, "the folder that was moved to Removed stays there")
        XCTAssertEqual(try b.sync().filesCopied, 0)
    }

    func testARemovalIsDroppedWhenTheHomesCopyChangedInTheMeantime() throws {
        let hill = try filledProject(in: a.store, title: "Hill")
        try a.sync()
        try b.sync()
        let edited = try edit(hill.id, on: b, text: "Changed before the removal arrived", drawing: [5])
        try b.sync()

        try a.store.delete(hill.id)
        try SyncEngine.noteRemoved(project: hill.id, stateFile: a.stateFile)
        let report = try a.sync()
        XCTAssertEqual(report.pulled, ["Hill"], "the home's copy is not the one this device removed")
        XCTAssertEqual(report.movedToRemoved, [])
        XCTAssertEqual(try a.store.load(hill.id), edited)
        XCTAssertEqual(SyncEngine.readState(a.stateFile)?.waiting.projects, [])
        XCTAssertFalse(FileManager.default.fileExists(atPath: a.engine.removedDirectory.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: a.engine.removalsFile.path))
    }

    func testWithoutABaseTheRemovalDateDecides() throws {
        let hill = try filledProject(in: a.store, title: "Hill")
        let kite = try a.store.create(title: "Kite")
        try a.sync()
        // C never synced these projects, so its record has no base for them.
        let c = device("iPad C")
        try SyncEngine.noteRemoved(project: hill.id, date: hill.updatedAt.addingTimeInterval(60), stateFile: c.stateFile)
        try SyncEngine.noteRemoved(project: kite.id, date: kite.updatedAt.addingTimeInterval(-60), stateFile: c.stateFile)

        let report = try c.sync()
        XCTAssertEqual(report.movedToRemoved, ["Hill"], "the home's copy is not later than the removal")
        XCTAssertEqual(report.pulled, ["Kite"], "the home's copy was changed after the removal, so it is alive")
        XCTAssertEqual(c.store.list().map(\.id), [kite.id])
        XCTAssertEqual(SyncEngine.readState(c.stateFile)?.waiting.projects, [])
        XCTAssertEqual(try a.sync().removedElsewhere, ["Hill"])
    }

    // MARK: What is left alone

    func testANewerFormatProjectInTheHomeIsLeftAloneWithAWarning() throws {
        let hill = try filledProject(in: a.store, title: "Hill")
        try a.sync()
        // A device with a newer version of the app saved it.
        var newer = try json(at: a.engine.projectFile(hill.id))
        newer["formatVersion"] = StoryProject.currentFormat + 1
        newer["holograms"] = [1, 2, 3]
        newer["title"] = "Hill in 3D"
        newer["updatedAt"] = "2031-01-01T00:00:00.000Z"
        try JSONSerialization.data(withJSONObject: newer).write(to: a.engine.projectFile(hill.id))
        let inHome = try contents(of: a.engine.directory(for: hill.id))
        let own = try contents(of: a.store.directory(for: hill.id))
        let warning = "\"Hill in 3D\" in the sync folder was saved by a newer version of the app, so it was left alone on both sides. Update the app on this device to sync it."

        let report = try a.sync()
        XCTAssertEqual(report.warnings, [warning])
        XCTAssertEqual(report.pushed + report.pulled + report.keptBoth, [])
        XCTAssertEqual(report.filesCopied, 0)
        XCTAssertEqual(report.summary, "No projects were sent or brought in. 1 thing needs a look.")
        XCTAssertEqual(try contents(of: a.store.directory(for: hill.id)), own, "it is not brought to a device that could not keep all of it")

        try edit(hill.id, on: a, text: "Changed here", drawing: [4])
        XCTAssertEqual(try a.sync().warnings, [warning])
        XCTAssertEqual(try contents(of: a.engine.directory(for: hill.id)), inHome, "and it is not written over, also when this device changed its own copy")

        let onB = try b.sync()
        XCTAssertEqual(onB.warnings, [warning])
        XCTAssertTrue(b.store.list().isEmpty, "a device without the project does not get it either")
        XCTAssertEqual((try? FileManager.default.contentsOfDirectory(atPath: b.store.projectsDirectory.path)) ?? [], [])
    }

    func testAProjectFolderInTheHomeWithoutAReadableProjectFileIsSkipped() throws {
        let hill = try filledProject(in: a.store, title: "Hill")
        let kite = try a.store.create(title: "Kite")
        try a.sync()
        let fm = FileManager.default
        let broken = UUID()
        try fm.createDirectory(at: a.engine.directory(for: broken).appendingPathComponent("panels", isDirectory: true), withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: a.engine.projectFile(broken))
        try Data([1]).write(to: a.engine.directory(for: broken).appendingPathComponent("panels/picture.png"))
        let bare = UUID()
        try fm.createDirectory(at: a.engine.directory(for: bare), withIntermediateDirectories: true)
        try Data([2]).write(to: a.engine.directory(for: bare).appendingPathComponent("notes.txt"))
        // Kite's project.json in the home is damaged too, and this device has that project.
        try Data("{".utf8).write(to: a.engine.projectFile(kite.id))
        try fm.createDirectory(at: a.engine.projectsDirectory.appendingPathComponent("Holiday photos", isDirectory: true), withIntermediateDirectories: true)
        let inHome = try contents(of: home)

        let report = try b.sync()
        XCTAssertEqual(report.pulled, ["Hill"], "the readable project still comes in")
        XCTAssertEqual(Set(report.warnings), Set([broken, bare, kite.id].map { "The folder \($0.uuidString) in Projects in the sync folder has no project.json that can be read, so it was skipped. Nothing in it was changed." }))
        XCTAssertEqual(b.store.list().map(\.id), [hill.id])
        XCTAssertEqual(try contents(of: home), inHome, "nothing is deleted or repaired")

        try edit(kite.id, on: a, text: "Changed here", drawing: [3])
        let onA = try a.sync()
        XCTAssertEqual(onA.pushed, [])
        XCTAssertEqual(onA.warnings.count, 3)
        XCTAssertTrue(onA.warnings.contains("\"Kite\" was not synced: its folder in the sync folder, \(kite.id.uuidString) in Projects, has no project.json that can be read. That folder was left as it is."))
        XCTAssertEqual(try contents(of: home), inHome)
        XCTAssertEqual(try a.store.load(kite.id).panels[0].text, "Changed here")
    }

    func testAFolderOnTheDeviceWithoutAReadableProjectFileIsNotWrittenOver() throws {
        let hill = try filledProject(in: a.store, title: "Hill")
        try a.sync()
        // B has a folder for the same project that holds a drawing and no project.json.
        let stray = b.store.drawingURL(project: hill.id, panel: hill.panels[0].frames[0].id)
        try FileManager.default.createDirectory(at: stray.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data([99]).write(to: stray)
        let before = try contents(of: b.store.projectsDirectory)

        let report = try b.sync()
        XCTAssertEqual(report.pulled, [])
        XCTAssertEqual(report.warnings, ["\"Hill\" was not brought to this device: its folder on this device, \(hill.id.uuidString) in Projects, has no project.json that can be read. That folder was left as it is."])
        XCTAssertEqual(try contents(of: b.store.projectsDirectory), before)
        XCTAssertEqual(try a.sync().filesCopied, 0, "and the home's copy is not touched either")
    }

    func testAHalfSentProjectIsNotBroughtIn() throws {
        let hill = try filledProject(in: a.store, title: "Hill")
        try a.sync()
        let picture = a.engine.directory(for: hill.id).appendingPathComponent("panels/\(hill.panels[0].frames[0].id.uuidString).png")
        let manifest = a.engine.manifestFile(hill.id)
        let oldPicture = try Data(contentsOf: picture)
        let oldManifest = try Data(contentsOf: manifest)
        let warning = "\"Hill\" is being sent to the sync folder by another device, or that stopped half way. It was left alone and will be brought to this device once that device has synced again."

        // Another device has replaced one picture and has not written its manifest and project.json yet.
        try Data([77, 77, 77]).write(to: picture)
        var report = try b.sync()
        XCTAssertEqual(report.warnings, [warning])
        XCTAssertEqual(report.pulled, [])
        XCTAssertEqual((try? FileManager.default.contentsOfDirectory(atPath: b.store.projectsDirectory.path)) ?? [], [], "no project and no half-made folder")
        XCTAssertEqual(SyncEngine.readState(b.stateFile)?.bases, [:], "no base is kept for a project that did not arrive")

        // Then it has written the manifest for its version, and project.json is still the old one.
        try oldPicture.write(to: picture)
        var later = try ProjectStore.decoder.decode(SyncManifest.self, from: oldManifest)
        later.updatedAt = later.updatedAt.addingTimeInterval(60)
        try SyncEngine.encoder.encode(later).write(to: manifest)
        report = try b.sync()
        XCTAssertEqual(report.warnings, [warning])
        XCTAssertTrue(b.store.list().isEmpty)

        try oldManifest.write(to: manifest)
        report = try b.sync()
        XCTAssertEqual(report.pulled, ["Hill"])
        XCTAssertEqual(report.warnings, [])
        XCTAssertEqual(try contents(of: b.store.directory(for: hill.id)), try contents(of: a.store.directory(for: hill.id)))
    }

    func testAFolderCopiedIntoTheHomeByHandComesInWithoutAManifest() throws {
        let hill = try filledProject(in: a.store, title: "Hill")
        try a.sync()
        let inHome = a.engine.directory(for: hill.id)
        // As if someone had copied the project's folder there in Finder.
        try FileManager.default.removeItem(at: a.engine.manifestFile(hill.id))
        try Data([0]).write(to: inHome.appendingPathComponent(".DS_Store"))
        try Data([0]).write(to: inHome.appendingPathComponent("panels/.DS_Store"))
        let own = try contents(of: a.store.directory(for: hill.id))

        let first = try b.sync()
        XCTAssertEqual(first.pulled, ["Hill"])
        XCTAssertEqual(first.filesCopied, 12)
        XCTAssertEqual(try contents(of: b.store.directory(for: hill.id)), own, "every file of the project, and none of the hidden ones")

        // One picture and project.json change in the home, again without a manifest.
        let picture = "panels/\(hill.panels[0].frames[0].id.uuidString).png"
        try Data([8, 8, 8, 8]).write(to: inHome.appendingPathComponent(picture))
        var changed = try a.store.load(hill.id)
        changed.title = "Hill by hand"
        try write(changed, updatedAt: hill.updatedAt.addingTimeInterval(60), to: a.engine.projectFile(hill.id))
        let dates = try modified(in: b.store.directory(for: hill.id))
        Thread.sleep(forTimeInterval: 0.05)
        let second = try b.sync()
        XCTAssertEqual(second.pulled, ["Hill by hand"])
        XCTAssertEqual(second.filesCopied, 2, "files are compared by size and bytes, and only the one that differs is fetched")
        XCTAssertEqual(try Data(contentsOf: b.store.directory(for: hill.id).appendingPathComponent(picture)), Data([8, 8, 8, 8]))
        let after = try modified(in: b.store.directory(for: hill.id))
        for path in own.keys where path != picture && path != "project.json" {
            XCTAssertEqual(after[path], dates[path], path)
        }

        // A file iCloud Drive lists as not downloaded counts as the file. It cannot arrive here, so the project
        // stays as it was and loads.
        try Data([0]).write(to: inHome.appendingPathComponent("panels/.\(UUID().uuidString).png.icloud"))
        try write(changed, updatedAt: hill.updatedAt.addingTimeInterval(120), to: a.engine.projectFile(hill.id))
        let before = try contents(of: b.store.directory(for: hill.id))
        let third = try b.sync()
        XCTAssertEqual(third.pulled, [])
        XCTAssertEqual(third.warnings.count, 1)
        XCTAssertTrue(third.warnings[0].hasPrefix("\"Hill by hand\" could not be brought to this device: "), third.warnings[0])
        XCTAssertTrue(third.warnings[0].hasSuffix(" It will be tried again on the next sync."), third.warnings[0])
        XCTAssertEqual(try contents(of: b.store.directory(for: hill.id)), before)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: b.store.projectsDirectory.path), [hill.id.uuidString], "what was fetched before the failure is not left behind")
    }

    func testAFailureWithOneProjectLeavesItLoadableAndTheOthersStillSync() throws {
        let hill = try filledProject(in: a.store, title: "Hill")
        let kite = try a.store.create(title: "Kite")
        try a.sync()
        try b.sync()
        let oldBase = try XCTUnwrap(SyncEngine.readState(a.stateFile)?.bases[hill.id.uuidString])
        let oldProject = try Data(contentsOf: a.engine.projectFile(hill.id))
        try edit(hill.id, on: a, text: "Edited", drawing: [1, 2, 3])
        try edit(kite.id, on: a, text: "Edited too", drawing: [4])

        // Nothing can be written into a folder that may not be changed, so Hill's new drawing does not arrive.
        let locked = a.engine.directory(for: hill.id).appendingPathComponent("panels", isDirectory: true)
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: locked.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: locked.path) }

        let report = try a.sync()
        XCTAssertEqual(report.pushed, ["Kite"], "the other project is still sent")
        XCTAssertEqual(report.warnings.count, 1)
        XCTAssertTrue(report.warnings[0].hasPrefix("\"Hill\" could not be sent to the sync folder: "), report.warnings[0])
        XCTAssertEqual(report.summary, "Sent 1 project. 1 thing needs a look.")
        XCTAssertEqual(try Data(contentsOf: a.engine.projectFile(hill.id)), oldProject, "project.json is written last, so the home still holds the old project")
        XCTAssertEqual(SyncEngine.readState(a.stateFile)?.bases[hill.id.uuidString], oldBase, "no new base for a project that did not arrive")

        let onB = try b.sync()
        XCTAssertEqual(onB.pulled, ["Kite"])
        XCTAssertEqual(onB.warnings, [])
        XCTAssertEqual(Set(b.store.list().map(\.title)), ["Hill", "Kite"], "every project loads on the other device")

        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: locked.path)
        let again = try a.sync()
        XCTAssertEqual(again.pushed, ["Hill"], "the next run sends it")
        XCTAssertEqual(again.warnings, [])
        XCTAssertEqual(try b.sync().pulled, ["Hill"])
        XCTAssertEqual(try contents(of: b.store.projectsDirectory), try contents(of: a.store.projectsDirectory))
    }

    // MARK: Library

    func testLibraryItemsTravelBothWaysAndARemovedStampDisappearsFromTheOtherDevice() throws {
        let keeper = try a.library.addStamp(name: "Keeper", drawing: Data([1, 2]), image: Data([3]), width: 320, height: 480)
        let take = root.appendingPathComponent("take.m4a")
        try Data([7, 7]).write(to: take)
        let creak = try a.library.addSound(name: "Door creak", copying: take, duration: 1.5)
        let boat = try b.library.addStamp(name: "Boat", drawing: Data([4]), image: Data([5, 6]), width: 200.5, height: 100)
        try Data([8]).write(to: take)
        let wave = try b.library.addSound(name: "Wave", copying: take, duration: 4.25)

        let first = try a.sync()
        XCTAssertEqual([first.stampsAdded, first.soundsAdded, first.filesCopied], [0, 0, 3], "what goes to the home is not counted as added here")
        XCTAssertEqual([first.stampsSent, first.soundsSent], [1, 1])
        XCTAssertEqual(first.summary, "No projects were sent or brought in. 1 stamp and 1 sound were sent to the sync folder.")
        let second = try b.sync()
        XCTAssertEqual([second.stampsAdded, second.soundsAdded, second.filesCopied], [1, 1, 6])
        XCTAssertEqual([second.stampsSent, second.soundsSent], [1, 1])
        XCTAssertEqual(second.summary, "No projects were sent or brought in. 1 stamp and 1 sound were added to the library, 1 stamp and 1 sound were sent to the sync folder.")
        let third = try a.sync()
        XCTAssertEqual([third.stampsAdded, third.soundsAdded, third.filesCopied], [1, 1, 3])
        XCTAssertEqual([third.stampsSent, third.soundsSent], [0, 0])

        XCTAssertEqual(a.library.load().stamps, [keeper, boat])
        XCTAssertEqual(b.library.load().stamps, [boat, keeper], "what was here stays in place, and what is new goes to the end")
        XCTAssertEqual(a.library.load().sounds, [creak, wave])
        var onA = try contents(of: a.library.root)
        var onB = try contents(of: b.library.root)
        var inHome = try contents(of: a.engine.libraryDirectory)
        XCTAssertEqual(onA.count, 7, "library.json, two stamps with a drawing and a picture each, and two sounds")
        for index in [onA.removeValue(forKey: "library.json"), onB.removeValue(forKey: "library.json"), inHome.removeValue(forKey: "library.json")] {
            let listed = try JSONDecoder().decode(LibraryIndex.self, from: try XCTUnwrap(index))
            XCTAssertEqual(Set(listed.stamps.map(\.id)), [keeper.id, boat.id])
            XCTAssertEqual(Set(listed.sounds.map(\.id)), [creak.id, wave.id])
        }
        XCTAssertEqual(onA, onB, "every file came along unchanged")
        XCTAssertEqual(inHome, onA)
        XCTAssertEqual(try b.sync().filesCopied, 0)

        // A removes a stamp and a sound.
        try a.library.removeStamp(keeper.id)
        try SyncEngine.noteRemoved(stamp: keeper.id, stateFile: a.stateFile)
        try a.library.removeSound(wave.id)
        try SyncEngine.noteRemoved(sound: wave.id, stateFile: a.stateFile)
        try a.sync()
        let fm = FileManager.default
        let shared = LibraryStore(root: a.engine.libraryDirectory)
        XCTAssertEqual(shared.load().stamps, [boat], "the home's library no longer lists it")
        XCTAssertEqual(shared.load().sounds, [creak])
        XCTAssertFalse(fm.fileExists(atPath: shared.stampDrawingURL(keeper.id).path))
        XCTAssertFalse(fm.fileExists(atPath: shared.stampImageURL(keeper.id).path))
        XCTAssertFalse(fm.fileExists(atPath: shared.soundURL(wave.id).path))
        let listed = try ProjectStore.decoder.decode(SyncRemovals.self, from: Data(contentsOf: a.engine.removalsFile))
        XCTAssertEqual([listed.stamps.map(\.id), listed.sounds.map(\.id), listed.projects.map(\.id)], [[keeper.id], [wave.id], []])
        let state = try XCTUnwrap(SyncEngine.readState(a.stateFile))
        XCTAssertEqual(state.waiting.stamps + state.waiting.sounds, [])

        let fourth = try b.sync()
        XCTAssertEqual([fourth.stampsAdded, fourth.soundsAdded], [0, 0])
        XCTAssertEqual([fourth.stampsRemoved, fourth.soundsRemoved], [1, 1])
        XCTAssertEqual(fourth.summary, "No projects were sent or brought in. 1 stamp and 1 sound removed on another device were taken out of the library.")
        XCTAssertTrue(fourth.libraryChangedHere, "the lists on screen have to be read again")
        XCTAssertEqual(b.library.load().stamps, [boat], "the stamp is gone from the other device too")
        XCTAssertEqual(b.library.load().sounds, [creak])
        XCTAssertFalse(fm.fileExists(atPath: b.library.stampDrawingURL(keeper.id).path))
        XCTAssertFalse(fm.fileExists(atPath: b.library.stampImageURL(keeper.id).path))
        XCTAssertFalse(fm.fileExists(atPath: b.library.soundURL(wave.id).path))

        try a.sync()
        XCTAssertEqual(a.library.load().stamps, [boat], "and it does not come back")
        XCTAssertEqual(try contents(of: a.engine.libraryDirectory).count, 4)
    }

    func testActionsAndCharactersTravelBothWaysWithEveryFile() throws {
        let wave = try action("Wave", frames: 3, in: a.library, mark: 1)
        let anna = try a.library.addCast(name: "Anna", picture: Data([10]), open: Data([11]), width: 200, height: 500)
        let nod = try action("Nod", frames: 2, in: b.library, mark: 2)
        let ben = try b.library.addCast(name: "Ben", picture: Data([20]), open: Data([21]), shut: Data([22]), width: 210, height: 480)

        let first = try a.sync()
        XCTAssertEqual([first.actionsSent, first.castSent, first.actionsAdded, first.castAdded], [1, 1, 0, 0])
        XCTAssertEqual(first.filesCopied, 8, "two files for each of the action's three frames, and the character's two pictures")
        XCTAssertEqual(first.summary, "No projects were sent or brought in. 1 action and 1 character were sent to the sync folder.")
        XCTAssertFalse(first.libraryChangedHere)
        let second = try b.sync()
        XCTAssertEqual([second.actionsAdded, second.castAdded, second.actionsSent, second.castSent], [1, 1, 1, 1])
        XCTAssertEqual(second.filesCopied, 15, "eight in, and out the four files of Nod and Ben's three pictures")
        XCTAssertEqual(second.summary, "No projects were sent or brought in. 1 action and 1 character were added to the library, 1 action and 1 character were sent to the sync folder.")
        XCTAssertTrue(second.libraryChangedHere)
        let third = try a.sync()
        XCTAssertEqual([third.actionsAdded, third.castAdded, third.actionsSent, third.castSent, third.filesCopied], [1, 1, 0, 0, 7])
        XCTAssertEqual(first.warnings + second.warnings + third.warnings, [])

        XCTAssertEqual(a.library.load().actions, [wave, nod])
        XCTAssertEqual(b.library.load().actions, [nod, wave], "what was here stays in place, and what is new goes to the end")
        XCTAssertEqual(a.library.load().cast, [anna, ben])
        XCTAssertEqual(b.library.load().cast, [ben, anna])
        var onA = try contents(of: a.library.root)
        var onB = try contents(of: b.library.root)
        var inHome = try contents(of: a.engine.libraryDirectory)
        XCTAssertEqual(onA.count, 16, "library.json, ten files of the two actions and five pictures of the two characters")
        for index in [onA.removeValue(forKey: "library.json"), onB.removeValue(forKey: "library.json"), inHome.removeValue(forKey: "library.json")] {
            let listed = try JSONDecoder().decode(LibraryIndex.self, from: try XCTUnwrap(index))
            XCTAssertEqual(listed.actions.sorted { $0.name > $1.name }, [wave, nod], "with the number of frames and how long each shows")
            XCTAssertEqual(Set(listed.cast.map(\.id)), [anna.id, ben.id])
        }
        XCTAssertEqual(onA, onB, "every file came along unchanged")
        XCTAssertEqual(inHome, onA)
        XCTAssertEqual(onB["actions/\(wave.id.uuidString)/2.png"], Data([1, 2]))
        XCTAssertEqual(onB["actions/\(wave.id.uuidString)/2.drawing"], Data([1, 2, 9]), "the frames as they were drawn come along too")
        XCTAssertEqual(onA["cast/\(ben.id.uuidString).shut.png"], Data([22]))
        XCTAssertNil(onB["cast/\(anna.id.uuidString).shut.png"], "a character without a picture with the eyes shut gets none")

        let dates = [try modified(in: home), try modified(in: a.library.root), try modified(in: b.library.root)]
        Thread.sleep(forTimeInterval: 0.05)
        for device in [a!, b!] {
            let report = try device.sync()
            XCTAssertEqual(report.filesCopied, 0)
            XCTAssertEqual(report.summary, "Nothing had changed.")
        }
        XCTAssertEqual([try modified(in: home), try modified(in: a.library.root), try modified(in: b.library.root)], dates, "a run with nothing to do writes no file and no index")
    }

    func testARemovedActionOrCharacterGoesFromTheFolderAndFromTheOtherDevice() throws {
        let wave = try action("Wave", frames: 2, in: a.library, mark: 1)
        let nod = try action("Nod", frames: 2, in: a.library, mark: 2)
        let anna = try a.library.addCast(name: "Anna", picture: Data([10]), open: Data([11]), shut: Data([12]), width: 200, height: 500)
        let ben = try a.library.addCast(name: "Ben", picture: Data([20]), width: 210, height: 480)
        try a.sync()
        try b.sync()
        XCTAssertEqual(b.library.load(), a.library.load())

        // A removes an action, and B removes a character before it has synced again.
        try a.library.removeAction(wave.id)
        try SyncEngine.noteRemoved(action: wave.id, stateFile: a.stateFile)
        try b.library.removeCast(anna.id)
        try SyncEngine.noteRemoved(cast: anna.id, stateFile: b.stateFile)
        XCTAssertEqual(SyncEngine.readState(a.stateFile)?.waiting.actions.map(\.id), [wave.id])
        XCTAssertEqual(SyncEngine.readState(b.stateFile)?.waiting.cast.map(\.id), [anna.id])

        let fm = FileManager.default
        let shared = LibraryStore(root: a.engine.libraryDirectory)
        let fromA = try a.sync()
        XCTAssertEqual(fromA.warnings, [])
        XCTAssertEqual(shared.load().actions, [nod], "the sync folder's library no longer lists it")
        XCTAssertFalse(fm.fileExists(atPath: shared.actionDirectory(wave.id).path), "and its folder is gone with every picture")
        XCTAssertEqual(SyncEngine.readState(a.stateFile)?.waiting.actions, [], "the removal is passed on and no longer waits")

        let onB = try b.sync()
        XCTAssertEqual([onB.actionsRemoved, onB.castRemoved, onB.stampsRemoved, onB.soundsRemoved], [1, 0, 0, 0])
        XCTAssertEqual([onB.actionsAdded, onB.castAdded, onB.actionsSent, onB.castSent], [0, 0, 0, 0])
        XCTAssertEqual(onB.summary, "No projects were sent or brought in. 1 action removed on another device was taken out of the library.")
        XCTAssertTrue(onB.libraryChangedHere)
        XCTAssertEqual(b.library.load().actions, [nod], "the action is gone from the other device too")
        XCTAssertFalse(fm.fileExists(atPath: b.library.actionDirectory(wave.id).path))
        XCTAssertEqual(shared.load().cast, [ben], "and B's own removal went to the sync folder in the same run")
        for picture in [shared.castImageURL(anna.id), shared.castOpenURL(anna.id), shared.castShutURL(anna.id)] {
            XCTAssertFalse(fm.fileExists(atPath: picture.path), picture.lastPathComponent)
        }
        let listed = try ProjectStore.decoder.decode(SyncRemovals.self, from: Data(contentsOf: a.engine.removalsFile))
        XCTAssertEqual([listed.actions.map(\.id), listed.cast.map(\.id)], [[wave.id], [anna.id]])
        XCTAssertEqual(listed.projects + listed.stamps + listed.sounds, [])
        XCTAssertEqual(SyncEngine.readState(b.stateFile)?.waiting, SyncRemovals())

        let onA = try a.sync()
        XCTAssertEqual([onA.actionsRemoved, onA.castRemoved], [0, 1])
        XCTAssertEqual(onA.summary, "No projects were sent or brought in. 1 character removed on another device was taken out of the library.")
        XCTAssertEqual(a.library.load().cast, [ben])
        for picture in [a.library.castImageURL(anna.id), a.library.castOpenURL(anna.id), a.library.castShutURL(anna.id)] {
            XCTAssertFalse(fm.fileExists(atPath: picture.path), picture.lastPathComponent)
        }
        XCTAssertEqual(a.library.load().actions, [nod], "and the removed action does not come back")
        XCTAssertEqual(try contents(of: a.library.root), try contents(of: b.library.root))
        XCTAssertEqual(try contents(of: a.engine.libraryDirectory), try contents(of: a.library.root), "the sync folder holds what the devices hold: one action with four files, one picture and library.json")
        XCTAssertEqual(try contents(of: a.library.root).count, 6)
        XCTAssertEqual(try b.sync().summary, "Nothing had changed.")
    }

    func testACharactersChangedSettingsReachTheOtherDeviceAndNoPictureIsWrittenAgain() throws {
        try a.library.addCast(name: "Anna", picture: Data([10]), open: Data([11]), width: 200, height: 500)
        try a.sync()
        try b.sync()
        XCTAssertNil(b.library.load().cast[0].changedAt, "a character as it was made carries no date")
        let pictures = [a.library.root, b.library.root, a.engine.libraryDirectory].map { $0.appendingPathComponent("cast", isDirectory: true) }
        let dates = try pictures.map { try modified(in: $0) }
        XCTAssertEqual(dates.map(\.count), [2, 2, 2])
        Thread.sleep(forTimeInterval: 0.05)

        // B gives her another name, voice and bubble.
        let day = Date(timeIntervalSince1970: 1_800_000_000)
        var changed = b.library.load().cast[0]
        changed.name = "Anna B."
        changed.voiceEffect = .high
        changed.bubbleColor = .yellow
        try b.library.updateCast(changed, date: day)
        let sent = try b.sync()
        XCTAssertEqual([sent.castUpdatesSent, sent.castUpdated, sent.castSent, sent.castAdded, sent.filesCopied], [1, 0, 0, 0, 0])
        XCTAssertEqual(sent.summary, "No projects were sent or brought in. Changes to 1 character were sent to the sync folder.")
        XCTAssertFalse(sent.libraryChangedHere)
        let got = try a.sync()
        XCTAssertEqual([got.castUpdated, got.castUpdatesSent, got.castSent, got.castAdded, got.filesCopied], [1, 0, 0, 0, 0])
        XCTAssertEqual(got.summary, "No projects were sent or brought in. Changes to 1 character were brought in.")
        XCTAssertTrue(got.libraryChangedHere)
        var arrived = a.library.load().cast[0]
        XCTAssertEqual(arrived, b.library.load().cast[0])
        XCTAssertEqual([arrived.name, arrived.voiceEffect.rawValue, arrived.bubbleColor.rawValue], ["Anna B.", "high", "yellow"])
        XCTAssertEqual(try XCTUnwrap(arrived.changedAt).timeIntervalSince(day), 0, accuracy: 0.001)
        XCTAssertTrue(arrived.hasOpen)

        // Both change her before either syncs. The later change wins as one set, whoever syncs first.
        arrived.name = "Annie"
        try a.library.updateCast(arrived, date: day.addingTimeInterval(60))
        changed = b.library.load().cast[0]
        changed.voiceSound = .phone
        try b.library.updateCast(changed, date: day.addingTimeInterval(120))
        XCTAssertEqual(try a.sync().castUpdatesSent, 1, "the sync folder still holds the older settings")
        let later = try b.sync()
        XCTAssertEqual([later.castUpdatesSent, later.castUpdated], [1, 0])
        XCTAssertEqual(try a.sync().castUpdated, 1)
        var settled = a.library.load().cast[0]
        XCTAssertEqual(settled, b.library.load().cast[0])
        XCTAssertEqual(settled.name, "Anna B.", "B never saw the new name, and B's change was the later one")
        XCTAssertEqual(settled.voiceSound, .phone)

        // The earlier change also loses when its device syncs last.
        settled.bubbleFont = .chalkboard
        try a.library.updateCast(settled, date: day.addingTimeInterval(240))
        changed = b.library.load().cast[0]
        changed.name = "Too early"
        try b.library.updateCast(changed, date: day.addingTimeInterval(180))
        XCTAssertEqual(try a.sync().castUpdatesSent, 1)
        let lost = try b.sync()
        XCTAssertEqual([lost.castUpdated, lost.castUpdatesSent], [1, 0])
        XCTAssertEqual(b.library.load().cast, a.library.load().cast)
        XCTAssertEqual(b.library.load().cast[0].name, "Anna B.")
        XCTAssertEqual(b.library.load().cast[0].bubbleFont, .chalkboard)
        XCTAssertEqual(LibraryStore(root: a.engine.libraryDirectory).load().cast, a.library.load().cast)

        XCTAssertEqual(try pictures.map { try modified(in: $0) }, dates, "through all of it no picture was written again, on either device or in the sync folder")
        let indexes = [try modified(in: home), try modified(in: a.library.root), try modified(in: b.library.root)]
        Thread.sleep(forTimeInterval: 0.05)
        for device in [a!, b!] {
            XCTAssertEqual(try device.sync().summary, "Nothing had changed.")
        }
        XCTAssertEqual([try modified(in: home), try modified(in: a.library.root), try modified(in: b.library.root)], indexes, "and the settled date is the same on every side, so nothing is written twice")
    }

    func testACharactersSettingsNeverTakeAPictureAlongAndTheFolderWinsATie() throws {
        try a.library.addCast(name: "Anna", picture: Data([10]), width: 200, height: 500)
        try a.sync()
        try b.sync()
        // B lists a picture with the eyes shut that A and the sync folder do not have, and other settings with no
        // date on either side. The app does not make this; a library put back from a backup could.
        var index = b.library.load()
        index.cast[0].hasShut = true
        index.cast[0].voiceEffect = .low
        try b.library.save(index)
        try Data([12]).write(to: b.library.castShutURL(index.cast[0].id))

        let tie = try b.sync()
        XCTAssertEqual([tie.castUpdated, tie.castUpdatesSent, tie.filesCopied], [1, 0, 0], "with no later date on this device, the sync folder's settings stay")
        var onB = b.library.load().cast[0]
        XCTAssertEqual(onB.voiceEffect, .normal)
        XCTAssertTrue(onB.hasShut, "which pictures it has is left as this device lists it")

        onB.bubbleColor = .night
        try b.library.updateCast(onB, date: Date(timeIntervalSince1970: 1_800_000_000))
        XCTAssertEqual(try b.sync().castUpdatesSent, 1)
        XCTAssertEqual(try a.sync().castUpdated, 1)
        let onA = a.library.load().cast[0]
        XCTAssertEqual(onA.bubbleColor, .night)
        XCTAssertFalse(onA.hasShut, "A is not told of a picture it has no file for")
        XCTAssertFalse(LibraryStore(root: a.engine.libraryDirectory).load().cast[0].hasShut)
        XCTAssertTrue(b.library.load().cast[0].hasShut)
        XCTAssertEqual(try Data(contentsOf: b.library.castShutURL(onA.id)), Data([12]), "and B keeps its picture")
        XCTAssertEqual(try b.sync().summary, "Nothing had changed.")

        // The same date on both sides and other settings, as after a library put back from a backup.
        index = b.library.load()
        index.cast[0].voiceSound = .robot
        try b.library.save(index)
        let same = try b.sync()
        XCTAssertEqual([same.castUpdated, same.castUpdatesSent], [1, 0], "the sync folder's settings stay again")
        XCTAssertEqual(b.library.load().cast[0].voiceSound, VoiceSound.none)
        XCTAssertEqual(try a.sync().summary, "Nothing had changed.")
    }

    func testRemovalListsFromBeforeActionsAndTheCastSyncedStillRead() throws {
        let keeper = try a.library.addStamp(name: "Keeper", drawing: Data([1, 2]), image: Data([3]), width: 320, height: 480)
        let wave = try action("Wave", frames: 2, in: a.library, mark: 1)
        let hill = try a.store.create(title: "Hill")
        try a.sync()
        try b.sync()

        // removed.json and B's own record as 0.13.0 wrote them: three lists each.
        var old = SyncRemovals()
        old.stamps = [SyncRemoval(id: keeper.id, date: Date(timeIntervalSince1970: 1_800_000_000))]
        var removed = try XCTUnwrap(JSONSerialization.jsonObject(with: SyncEngine.encoder.encode(old)) as? [String: Any])
        removed["actions"] = nil
        removed["cast"] = nil
        XCTAssertEqual(Set(removed.keys), ["projects", "sounds", "stamps"])
        try JSONSerialization.data(withJSONObject: removed).write(to: a.engine.removalsFile)
        var record = try json(at: b.stateFile)
        var waiting = try XCTUnwrap(record["waiting"] as? [String: Any])
        waiting["actions"] = nil
        waiting["cast"] = nil
        waiting["stamps"] = [["id": UUID().uuidString, "date": "2026-12-01T10:00:00.000Z"]]
        record["waiting"] = waiting
        try JSONSerialization.data(withJSONObject: record).write(to: b.stateFile)

        let read = try XCTUnwrap(SyncEngine.readState(b.stateFile), "the older record still reads")
        XCTAssertEqual(read.bases.count, 1)
        XCTAssertEqual(read.waiting.stamps.count, 1)
        XCTAssertEqual(read.waiting.actions + read.waiting.cast, [])

        try b.library.removeAction(wave.id)
        try SyncEngine.noteRemoved(action: wave.id, stateFile: b.stateFile)
        let noted = try XCTUnwrap(SyncEngine.readState(b.stateFile))
        XCTAssertEqual(noted.bases, read.bases, "noting a removal in an older record keeps what it held")
        XCTAssertEqual(noted.waiting.stamps, read.waiting.stamps)
        XCTAssertEqual(noted.waiting.actions.map(\.id), [wave.id])

        let report = try b.sync()
        XCTAssertEqual(report.warnings, [])
        XCTAssertEqual(report.pushed + report.pulled + report.keptBoth, [], "the base of the project was read, so it is not compared from the start")
        XCTAssertEqual(report.stampsRemoved, 1, "the removal the older removed.json lists is carried out")
        XCTAssertTrue(b.library.load().stamps.isEmpty)
        let listed = try ProjectStore.decoder.decode(SyncRemovals.self, from: Data(contentsOf: a.engine.removalsFile))
        XCTAssertEqual(listed.stamps.map(\.id).first, keeper.id, "what the older file listed is still listed")
        XCTAssertEqual(listed.stamps.count, 2)
        XCTAssertEqual(listed.actions.map(\.id), [wave.id])
        XCTAssertEqual(listed.cast + listed.projects + listed.sounds, [])
        XCTAssertEqual(Set(try json(at: a.engine.removalsFile).keys), ["actions", "cast", "projects", "sounds", "stamps"])
        XCTAssertEqual(SyncEngine.readState(b.stateFile)?.waiting, SyncRemovals())

        let onA = try a.sync()
        XCTAssertEqual([onA.stampsRemoved, onA.actionsRemoved], [1, 1])
        XCTAssertEqual(a.library.load(), LibraryIndex())
        XCTAssertEqual(a.store.list().map(\.id), [hill.id])
    }

    func testAnIndexRewrittenByAVersionWithoutActionsAndCastTakesNothingFromADevice() throws {
        let keeper = try a.library.addStamp(name: "Keeper", drawing: Data([1, 2]), image: Data([3]), width: 320, height: 480)
        let wave = try action("Wave", frames: 2, in: a.library, mark: 1)
        let anna = try a.library.addCast(name: "Anna", picture: Data([10]), open: Data([11]), width: 200, height: 500)
        try a.sync()
        try b.sync()
        // What 0.7.0 to 0.12.0 do when they send a stamp of their own: they read library.json, keep the two
        // lists they know and write those back. The pictures in actions and cast are not touched. Format 2 keeps
        // those versions out, but a folder can have been written this way before it was marked.
        let index = a.engine.libraryDirectory.appendingPathComponent("library.json")
        var object = try json(at: index)
        object["actions"] = nil
        object["cast"] = nil
        try JSONSerialization.data(withJSONObject: object).write(to: index)
        var files = try contents(of: a.engine.libraryDirectory)
        files["library.json"] = nil
        XCTAssertEqual(files.count, 8)

        let report = try a.sync()
        XCTAssertEqual(report.warnings, [])
        XCTAssertEqual([report.actionsRemoved, report.castRemoved, report.stampsRemoved], [0, 0, 0], "an entry missing from the sync folder's list is not a removal")
        XCTAssertEqual(a.library.load().actions, [wave])
        XCTAssertEqual(a.library.load().cast, [anna])
        XCTAssertEqual([report.actionsSent, report.castSent, report.stampsSent], [1, 1, 0], "the first device that has them lists them in the sync folder again")
        let shared = LibraryStore(root: a.engine.libraryDirectory)
        XCTAssertEqual(shared.load().stamps, [keeper])
        XCTAssertEqual(shared.load().actions, [wave])
        XCTAssertEqual(shared.load().cast, [anna])
        var after = try contents(of: a.engine.libraryDirectory)
        after["library.json"] = nil
        XCTAssertEqual(after, files)

        XCTAssertEqual(try b.sync().summary, "Nothing had changed.")
        XCTAssertEqual(b.library.load(), a.library.load())
        let c = device("iPad C")
        let onC = try c.sync()
        XCTAssertEqual([onC.stampsAdded, onC.actionsAdded, onC.castAdded], [1, 1, 1])
        XCTAssertEqual(try contents(of: c.library.root), try contents(of: a.library.root))
    }

    func testAnActionWhoseCountOfPicturesCannotBeRightIsLeftOut() throws {
        let wave = try action("Wave", frames: 2, in: a.library, mark: 1)
        try a.sync()
        let index = a.engine.libraryDirectory.appendingPathComponent("library.json")
        // A damaged library.json in the sync folder. A count below zero used to end the app where the files are listed.
        for count in [-1, 0, 2_000_000_000] {
            var object = try json(at: index)
            var actions = try XCTUnwrap(object["actions"] as? [[String: Any]])
            actions[0]["frames"] = count
            object["actions"] = actions
            try JSONSerialization.data(withJSONObject: object).write(to: index)
            let report = try b.sync()
            XCTAssertEqual(report.actionsAdded, 0, "\(count)")
            XCTAssertEqual(report.filesCopied, 0, "\(count)")
            XCTAssertEqual(report.warnings, [], "\(count)")
            XCTAssertTrue(b.library.load().actions.isEmpty, "\(count)")
        }
        XCTAssertEqual(a.library.load().actions, [wave])

        // The same in a device's own library: the action is not sent, and nothing else is held up.
        let c = device("iPad C")
        let nod = try action("Nod", frames: 2, in: c.library, mark: 2)
        let stamp = try c.library.addStamp(name: "Kite", drawing: Data([1]), image: Data([2]), width: 10, height: 10)
        var own = c.library.load()
        own.actions[0].frames = -3
        try c.library.save(own)
        let sent = try c.sync()
        XCTAssertEqual([sent.actionsSent, sent.stampsSent], [0, 1])
        XCTAssertEqual(sent.warnings, [])
        let shared = LibraryStore(root: a.engine.libraryDirectory).load()
        XCTAssertFalse(shared.actions.contains { $0.id == nod.id })
        XCTAssertEqual(shared.stamps, [stamp])
    }

    // MARK: The home

    func testHomeIsThePickedFolderOnlyWhenItHoldsTheMarker() throws {
        let fm = FileManager.default
        let picked = root.appendingPathComponent("iCloud Drive", isDirectory: true)
        try fm.createDirectory(at: picked, withIntermediateDirectories: true)
        try Data([1]).write(to: picked.appendingPathComponent("Shopping.txt"))
        let inside = picked.appendingPathComponent("DrawStory", isDirectory: true)
        XCTAssertEqual(SyncEngine.home(in: picked), inside, "a folder without the marker gets a home of its own inside it")

        let c = device("iPad C", home: SyncEngine.home(in: picked))
        _ = try c.store.create(title: "Hill")
        try c.sync()
        XCTAssertEqual(Set(try fm.contentsOfDirectory(atPath: picked.path)), ["DrawStory", "Shopping.txt"], "nothing is scattered over the picked folder")
        XCTAssertTrue(fm.fileExists(atPath: inside.appendingPathComponent("DrawStory sync.json").path))

        XCTAssertEqual(SyncEngine.home(in: picked), inside, "a second device that picks the folder above finds the same home")
        XCTAssertEqual(SyncEngine.home(in: inside), inside, "and so does one that picks the home itself")
        let d = device("iPad D", home: SyncEngine.home(in: inside))
        XCTAssertEqual(try d.sync().pulled, ["Hill"])
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: inside.path).sorted(), ["DrawStory sync.json", "Projects"])

        // A marker iCloud Drive has not downloaded yet still marks a home.
        let far = root.appendingPathComponent("Far", isDirectory: true)
        try fm.createDirectory(at: far, withIntermediateDirectories: true)
        try Data([0]).write(to: far.appendingPathComponent(".DrawStory sync.json.icloud"))
        XCTAssertEqual(SyncEngine.home(in: far), far)
        XCTAssertEqual(SyncEngine.home(in: root.appendingPathComponent("Missing", isDirectory: true)).lastPathComponent, "DrawStory")
    }

    func testAHomeFromAnOlderFormatIsMarkedSoThatOlderVersionsRefuseIt() throws {
        let hill = try filledProject(in: a.store, title: "Hill")
        try a.sync()
        try b.sync()
        // The home as 0.7.0 to 0.13.0 made it: format 1 in the marker.
        let file = home.appendingPathComponent("DrawStory sync.json")
        var marker = try json(at: file)
        let id = try XCTUnwrap(marker["id"] as? String)
        marker["format"] = 1
        try JSONSerialization.data(withJSONObject: marker).write(to: file)
        let bases = try XCTUnwrap(SyncEngine.readState(a.stateFile)?.bases)
        var inHome = try contents(of: home)
        inHome["DrawStory sync.json"] = nil

        let report = try a.sync()
        XCTAssertEqual(report.summary, "Nothing had changed.")
        XCTAssertEqual(report.warnings, [])
        marker = try json(at: file)
        XCTAssertEqual(marker["format"] as? Int, 2, "0.13.0 and earlier read this as a newer home and change nothing in it")
        XCTAssertEqual(marker["id"] as? String, id, "the home keeps its id")
        XCTAssertEqual(SyncEngine.readState(a.stateFile)?.bases, bases, "so this device's record of it stays good")
        var after = try contents(of: home)
        after["DrawStory sync.json"] = nil
        XCTAssertEqual(after, inHome, "nothing else in the home is touched")

        // The other device finds the new number and goes on from its own record: nothing is compared from the start.
        try edit(hill.id, on: a, text: "Changed after the mark", drawing: [6])
        try a.sync()
        let onB = try b.sync()
        XCTAssertEqual(onB.pulled, ["Hill"])
        XCTAssertEqual(onB.keptBoth + onB.warnings, [])
        let written = try modified(in: home)["DrawStory sync.json"]
        Thread.sleep(forTimeInterval: 0.05)
        try b.sync()
        XCTAssertEqual(try modified(in: home)["DrawStory sync.json"], written, "the marker is written once, not on every run")

        // A marker of the older format that names no id gets one with the new number.
        try Data("{\"format\": 1}".utf8).write(to: file)
        try a.sync()
        marker = try json(at: file)
        XCTAssertEqual(marker["format"] as? Int, 2)
        XCTAssertNotNil((marker["id"] as? String).flatMap { UUID(uuidString: $0) })
    }

    func testAFileThatIsNotDownloadedYetIsListedUnderItsOwnName() {
        let id = UUID().uuidString
        XCTAssertEqual(SyncEngine.listedName("project.json"), "project.json")
        XCTAssertEqual(SyncEngine.listedName(".project.json.icloud"), "project.json")
        XCTAssertEqual(SyncEngine.listedName(".\(id).photo.jpg.icloud"), "\(id).photo.jpg")
        XCTAssertEqual(SyncEngine.listedName(".DrawStory sync.json.icloud"), "DrawStory sync.json")
        XCTAssertEqual(SyncEngine.listedName(id), id, "a folder keeps its name")
        XCTAssertEqual(SyncEngine.listedName("notes.icloud"), "notes.icloud", "only a hidden entry is a placeholder")
        XCTAssertNil(SyncEngine.listedName(".DS_Store"), "other hidden entries are not the app's files")
        XCTAssertNil(SyncEngine.listedName(".icloud"))
        XCTAssertNil(SyncEngine.listedName("..icloud"))
        XCTAssertNil(SyncEngine.listedName("..DS_Store.icloud"), "a hidden file stays hidden while it is not downloaded")
        XCTAssertNil(SyncEngine.listedName("."))

        XCTAssertEqual(SyncEngine.placeholderName(for: "project.json"), ".project.json.icloud")
        for name in ["project.json", "\(id).m4a", "DrawStory sync.json", "library.json"] {
            XCTAssertEqual(SyncEngine.listedName(SyncEngine.placeholderName(for: name)), name)
        }
    }

    func testAHomeFromANewerVersionStopsTheRunAndChangesNothing() throws {
        let hill = try filledProject(in: a.store, title: "Hill")
        let fm = FileManager.default
        try fm.createDirectory(at: home, withIntermediateDirectories: true)
        let marker = home.appendingPathComponent("DrawStory sync.json")
        try Data("{\"format\": \(SyncEngine.currentFormat + 1), \"shelves\": [\"north\"]}".utf8).write(to: marker)
        try Data([1]).write(to: home.appendingPathComponent("north.bin"))
        let inHome = try contents(of: home)
        let own = try contents(of: a.store.root)

        XCTAssertThrowsError(try a.sync()) { error in
            XCTAssertEqual(error as? SyncError, .newerHome(folder: "DrawStory"))
            XCTAssertEqual(error.localizedDescription, "The sync folder \"DrawStory\" was made by a newer version of the app. Update the app on this device, then sync again. Nothing was changed.")
        }
        XCTAssertEqual(try contents(of: home), inHome)
        XCTAssertEqual(Set(try fm.contentsOfDirectory(atPath: home.path)), ["DrawStory sync.json", "north.bin"], "not even an empty folder is made")
        XCTAssertEqual(try contents(of: a.store.root), own)
        XCTAssertFalse(fm.fileExists(atPath: a.stateFile.path), "and this device records nothing")
        XCTAssertNil(SyncEngine.lastRun(stateFile: a.stateFile))

        try Data("not json".utf8).write(to: marker)
        XCTAssertThrowsError(try a.sync()) { error in
            XCTAssertEqual(error as? SyncError, .unreadableMarker(folder: "DrawStory"))
            XCTAssertEqual(error.localizedDescription, "The file \"DrawStory sync.json\" in the sync folder \"DrawStory\" cannot be read. Delete that file, then sync again: the app writes a new one.")
        }
        XCTAssertEqual(Set(try fm.contentsOfDirectory(atPath: home.path)), ["DrawStory sync.json", "north.bin"])

        try fm.removeItem(at: marker)
        XCTAssertEqual(try a.sync().pushed, ["Hill"])
        XCTAssertEqual(try json(at: marker)["format"] as? Int, SyncEngine.currentFormat)
        XCTAssertEqual(try a.store.load(hill.id), hill)
    }

    func testAHomeThatCannotBeReachedOrWrittenToThrows() throws {
        _ = try a.store.create(title: "Hill")
        // The folder above the home is missing, as with a drive that is not connected.
        let away = device("iPad C", home: root.appendingPathComponent("Volumes/Stick/DrawStory", isDirectory: true))
        XCTAssertThrowsError(try away.sync()) { error in
            XCTAssertEqual(error as? SyncError, .cannotReach(folder: "DrawStory"))
            XCTAssertEqual(error.localizedDescription, "The sync folder \"DrawStory\" cannot be reached. Check that this device is online and that the folder is still where it was, then sync again. If the folder was moved or renamed, choose it again.")
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent("Volumes").path), "the missing path is not made on this device")

        let locked = root.appendingPathComponent("Read only", isDirectory: true)
        try FileManager.default.createDirectory(at: locked, withIntermediateDirectories: true)
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: locked.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: locked.path) }
        let shut = device("iPad D", home: locked.appendingPathComponent("Stories", isDirectory: true))
        XCTAssertThrowsError(try shut.sync()) { error in
            XCTAssertEqual(error as? SyncError, .cannotWrite(folder: "Stories"))
            XCTAssertEqual(error.localizedDescription, "Nothing can be written to the sync folder \"Stories\". Check that it has free space and that this device may change it, or choose another folder.")
        }
        XCTAssertNil(SyncEngine.lastRun(stateFile: shut.stateFile), "a run that stopped did not finish")
    }

    // MARK: This device's record and the report

    func testRemovalsCanBeNotedBeforeTheFirstRunAndDatesStayAsWritten() throws {
        // Neither the file nor its folders exist yet.
        let file = root.appendingPathComponent("Fresh/Records/sync.json")
        XCTAssertNil(SyncEngine.lastRun(stateFile: file))
        let project = UUID()
        let stamp = UUID()
        let sound = UUID()
        let action = UUID()
        let member = UUID()
        let early = Date(timeIntervalSince1970: 1_800_000_000.123)
        let late = Date(timeIntervalSince1970: 1_800_000_060.457)
        try SyncEngine.noteRemoved(project: project, date: early, stateFile: file)
        try SyncEngine.noteRemoved(stamp: stamp, date: early, stateFile: file)
        try SyncEngine.noteRemoved(sound: sound, date: late, stateFile: file)
        try SyncEngine.noteRemoved(action: action, date: early, stateFile: file)
        try SyncEngine.noteRemoved(cast: member, date: late, stateFile: file)
        try SyncEngine.noteRemoved(project: project, date: late, stateFile: file)

        var state = try XCTUnwrap(SyncEngine.readState(file))
        XCTAssertEqual(state.waiting.projects.map(\.id), [project], "noting the same removal again keeps one entry")
        XCTAssertEqual(state.waiting.projects[0].date.timeIntervalSince(late), 0, accuracy: 0.0005)
        XCTAssertEqual(state.waiting.stamps.map(\.id), [stamp])
        XCTAssertEqual(state.waiting.sounds.map(\.id), [sound])
        XCTAssertEqual(state.waiting.actions.map(\.id), [action])
        XCTAssertEqual(state.waiting.cast.map(\.id), [member])
        XCTAssertNil(SyncEngine.lastRun(stateFile: file), "noting a removal is not a run")
        let written = try json(at: file)
        XCTAssertEqual(Set(written.keys), ["bases", "waiting"])
        XCTAssertEqual(Set(try XCTUnwrap(written["waiting"] as? [String: Any]).keys), ["actions", "cast", "projects", "sounds", "stamps"])

        // The record is read and written again for every change. A date must not move while that happens.
        try SyncEngine.updateState(at: file) { $0.bases[project.uuidString] = early }
        for _ in 0..<25 {
            try SyncEngine.updateState(at: file) { $0.lastRun = late }
        }
        state = try XCTUnwrap(SyncEngine.readState(file))
        XCTAssertEqual(try XCTUnwrap(state.bases[project.uuidString]).timeIntervalSince(early), 0, accuracy: 0.0005)
        XCTAssertEqual(state.waiting.stamps[0].date.timeIntervalSince(early), 0, accuracy: 0.0005)
        XCTAssertEqual(try XCTUnwrap(SyncEngine.lastRun(stateFile: file)).timeIntervalSince(late), 0, accuracy: 0.0005)

        XCTAssertTrue(SyncEngine.sameMoment(early, early.addingTimeInterval(0.001)))
        XCTAssertFalse(SyncEngine.sameMoment(early, early.addingTimeInterval(0.002)))
        XCTAssertFalse(SyncEngine.later(early.addingTimeInterval(0.001), than: early))
        XCTAssertTrue(SyncEngine.later(early.addingTimeInterval(0.002), than: early))

        // A file a person cannot write to gives the typed error.
        let blocked = root.appendingPathComponent("Fresh/Records/sync.json/inside.json")
        XCTAssertThrowsError(try SyncEngine.noteRemoved(project: project, stateFile: blocked)) { error in
            XCTAssertEqual(error as? SyncError, .cannotSaveRecord)
            XCTAssertEqual(error.localizedDescription, "This device's own record of the sync cannot be saved. Free some space on this device, then sync again.")
        }
    }

    func testTheSummarySaysWhatHappenedInPlainSentences() {
        var report = SyncReport()
        XCTAssertEqual(report.summary, "Nothing had changed.")
        report.pushed = ["Hill", "Kite"]
        report.pulled = ["Boat"]
        XCTAssertEqual(report.summary, "Sent 2 projects, brought in 1. Nothing else had changed.")
        report.pushed = ["Hill"]
        report.pulled = []
        XCTAssertEqual(report.summary, "Sent 1 project. Nothing else had changed.")
        report.keptBoth = ["Lamp", "Door"]
        report.removedElsewhere = ["Old one", "Older one"]
        report.stampsAdded = 2
        report.warnings = ["One.", "Two."]
        XCTAssertEqual(report.summary, "Sent 1 project. Both versions of 2 projects were kept, 2 projects removed on another device are still on this one, 2 stamps were added to the library, 2 things need a look.")
        report = SyncReport()
        report.soundsAdded = 1
        XCTAssertEqual(report.summary, "No projects were sent or brought in. 1 sound was added to the library.")
        report.movedToRemoved = ["Hill", "Kite"]
        report.stampsSent = 3
        XCTAssertEqual(report.summary, "No projects were sent or brought in. 2 projects removed on this device were moved to Removed in the sync folder, 1 sound was added to the library, 3 stamps were sent to the sync folder.")

        report = SyncReport()
        XCTAssertFalse(report.libraryChangedHere)
        report.stampsAdded = 2
        report.actionsAdded = 1
        XCTAssertEqual(report.summary, "No projects were sent or brought in. 2 stamps and 1 action were added to the library.")
        report.soundsAdded = 1
        report.castAdded = 3
        XCTAssertEqual(report.summary, "No projects were sent or brought in. 2 stamps, 1 sound, 1 action and 3 characters were added to the library.")
        XCTAssertTrue(report.libraryChangedHere)
        report = SyncReport()
        report.castSent = 1
        XCTAssertEqual(report.summary, "No projects were sent or brought in. 1 character was sent to the sync folder.")
        XCTAssertFalse(report.libraryChangedHere, "what went to the sync folder changed nothing here")
        report.castUpdated = 2
        report.castUpdatesSent = 1
        report.actionsRemoved = 1
        XCTAssertEqual(report.summary, "No projects were sent or brought in. 1 character was sent to the sync folder, changes to 2 characters were brought in, changes to 1 character were sent to the sync folder, 1 action removed on another device was taken out of the library.")
        report = SyncReport()
        report.castRemoved = 2
        XCTAssertEqual(report.summary, "No projects were sent or brought in. 2 characters removed on another device were taken out of the library.")
        XCTAssertTrue(report.libraryChangedHere)
    }

    // MARK: Helpers

    private final class Said: @unchecked Sendable {
        private let lock = NSLock()
        private var lines: [String] = []
        func add(_ line: String) { lock.lock(); lines.append(line); lock.unlock() }
        var all: [String] { lock.lock(); defer { lock.unlock() }; return lines }
    }

    /// A device with its own folders under the test's root. Every device shares the test's home unless it gets another.
    private func device(_ name: String, home other: URL? = nil) -> Device {
        let folder = root.appendingPathComponent(name, isDirectory: true)
        let store = ProjectStore(root: folder)
        let library = LibraryStore(root: folder.appendingPathComponent("Library", isDirectory: true))
        let stateFile = folder.appendingPathComponent("Private/sync.json")
        return Device(store: store, library: library, stateFile: stateFile, engine: SyncEngine(store: store, library: library, home: other ?? home, stateFile: stateFile, deviceName: name))
    }

    /// A saved project with one file of every kind a project keeps on disk, read back as it is on disk.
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
        // Dates lose everything after the millisecond on disk, and the sync compares what is on disk.
        Thread.sleep(forTimeInterval: 0.02)
        return try store.load(project.id)
    }

    /// An action of `frames` pictures kept in a library. `mark` is the first byte of each of its files, so the
    /// files of two actions differ.
    private func action(_ name: String, frames: Int, in library: LibraryStore, mark: UInt8) throws -> ActionInfo {
        let pictures = (0..<frames).map { Data([mark, UInt8($0)]) }
        let drawings = (0..<frames).map { Data([mark, UInt8($0), 9]) }
        return try XCTUnwrap(library.addAction(name: name, pictures: pictures, drawings: drawings, width: 120, height: 300, hold: 3))
    }

    /// Changes the first panel's text and drawing and saves the project, later than its last save. Returns the
    /// project as it is on disk.
    @discardableResult
    private func edit(_ id: UUID, on device: Device, text: String, drawing: [UInt8]) throws -> StoryProject {
        Thread.sleep(forTimeInterval: 0.02)
        var project = try device.store.load(id)
        project.panels[0].text = text
        try Data(drawing).write(to: device.store.drawingURL(project: id, panel: project.panels[0].frames[0].id))
        try device.store.save(project)
        return try device.store.load(id)
    }

    /// Writes project.json with a change date of the test's choosing, as a device with another clock would.
    private func write(_ project: StoryProject, updatedAt: Date, in store: ProjectStore) throws {
        try write(project, updatedAt: updatedAt, to: store.projectFile(project.id))
    }

    private func write(_ project: StoryProject, updatedAt: Date, to file: URL) throws {
        var copy = project
        copy.updatedAt = updatedAt
        try ProjectStore.encoder.encode(copy).write(to: file, options: .atomic)
    }

    private func json(at file: URL) throws -> [String: Any] {
        try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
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

    /// When every file under a folder was last written.
    private func modified(in folder: URL) throws -> [String: Date] {
        var dates: [String: Date] = [:]
        for path in try FileManager.default.subpathsOfDirectory(atPath: folder.path) {
            let attributes = try FileManager.default.attributesOfItem(atPath: folder.appendingPathComponent(path).path)
            guard attributes[.type] as? FileAttributeType == .typeRegular else { continue }
            dates[path] = attributes[.modificationDate] as? Date
        }
        return dates
    }
}
