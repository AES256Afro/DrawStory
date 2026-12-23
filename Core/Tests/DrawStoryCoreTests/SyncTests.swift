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
        XCTAssertEqual(said.all, ["Checking the sync folder", "Sending \"Hill\" to the sync folder", "Sending \"Kite\" to the sync folder", "Checking stamps and sounds"])

        let fm = FileManager.default
        XCTAssertEqual(Set(try fm.contentsOfDirectory(atPath: home.path)), ["DrawStory sync.json", "Projects"], "no library, removals or Removed folder before there is something to keep in them")
        let marker = try json(at: home.appendingPathComponent("DrawStory sync.json"))
        XCTAssertEqual(Set(marker.keys), ["format", "id"])
        XCTAssertEqual(marker["format"] as? Int, 1)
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
        XCTAssertEqual(listed.stamps + listed.sounds, [])
        let written = try json(at: a.engine.removalsFile)
        XCTAssertEqual(Set(written.keys), ["projects", "sounds", "stamps"])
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
        XCTAssertEqual(b.library.load().stamps, [boat], "the stamp is gone from the other device too")
        XCTAssertEqual(b.library.load().sounds, [creak])
        XCTAssertFalse(fm.fileExists(atPath: b.library.stampDrawingURL(keeper.id).path))
        XCTAssertFalse(fm.fileExists(atPath: b.library.stampImageURL(keeper.id).path))
        XCTAssertFalse(fm.fileExists(atPath: b.library.soundURL(wave.id).path))

        try a.sync()
        XCTAssertEqual(a.library.load().stamps, [boat], "and it does not come back")
        XCTAssertEqual(try contents(of: a.engine.libraryDirectory).count, 4)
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
        let early = Date(timeIntervalSince1970: 1_800_000_000.123)
        let late = Date(timeIntervalSince1970: 1_800_000_060.457)
        try SyncEngine.noteRemoved(project: project, date: early, stateFile: file)
        try SyncEngine.noteRemoved(stamp: stamp, date: early, stateFile: file)
        try SyncEngine.noteRemoved(sound: sound, date: late, stateFile: file)
        try SyncEngine.noteRemoved(project: project, date: late, stateFile: file)

        var state = try XCTUnwrap(SyncEngine.readState(file))
        XCTAssertEqual(state.waiting.projects.map(\.id), [project], "noting the same removal again keeps one entry")
        XCTAssertEqual(state.waiting.projects[0].date.timeIntervalSince(late), 0, accuracy: 0.0005)
        XCTAssertEqual(state.waiting.stamps.map(\.id), [stamp])
        XCTAssertEqual(state.waiting.sounds.map(\.id), [sound])
        XCTAssertNil(SyncEngine.lastRun(stateFile: file), "noting a removal is not a run")
        let written = try json(at: file)
        XCTAssertEqual(Set(written.keys), ["bases", "waiting"])
        XCTAssertEqual(Set(try XCTUnwrap(written["waiting"] as? [String: Any]).keys), ["projects", "sounds", "stamps"])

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
