import XCTest
@testable import DrawStoryCore

final class ExportDeliveryTests: XCTestCase {
    private var root: URL!
    private var exports: URL!
    private var picked: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("drawstory-tests-\(UUID().uuidString)", isDirectory: true)
        exports = root.appendingPathComponent("Exports", isDirectory: true)
        picked = root.appendingPathComponent("Picked", isDirectory: true)
        try FileManager.default.createDirectory(at: exports, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: picked, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    private func makeFile(_ name: String, _ text: String) throws -> URL {
        let url = exports.appendingPathComponent(name)
        try Data(text.utf8).write(to: url)
        return url
    }

    private func exists(_ url: URL) -> Bool {
        FileManager.default.fileExists(atPath: url.path)
    }

    func testAMoveTakesTheFileOutOfExportsAndKeepsItsName() throws {
        let file = try makeFile("Face 2026-12-23 09.10.mp4", "video")
        let moved = try ExportDelivery.move(file, into: picked)
        XCTAssertEqual(moved.lastPathComponent, "Face 2026-12-23 09.10.mp4")
        XCTAssertEqual(moved.deletingLastPathComponent().standardizedFileURL, picked.standardizedFileURL)
        XCTAssertEqual(try String(contentsOf: moved, encoding: .utf8), "video")
        XCTAssertFalse(exists(file), "nothing is left in Exports")
    }

    func testACopyLeavesTheFileWhereItIs() throws {
        let file = try makeFile("Face.gif", "gif")
        let copy = try ExportDelivery.copy(file, into: picked)
        XCTAssertTrue(exists(file))
        XCTAssertEqual(try String(contentsOf: copy, encoding: .utf8), "gif")
    }

    func testATakenNameIsNumberedAndNothingIsReplaced() throws {
        let first = try ExportDelivery.move(try makeFile("Face.mp4", "one"), into: picked)
        let second = try ExportDelivery.move(try makeFile("Face.mp4", "two"), into: picked)
        let third = try ExportDelivery.copy(try makeFile("Face.mp4", "three"), into: picked)
        XCTAssertEqual(first.lastPathComponent, "Face.mp4")
        XCTAssertEqual(second.lastPathComponent, "Face 2.mp4")
        XCTAssertEqual(third.lastPathComponent, "Face 3.mp4")
        XCTAssertEqual(try String(contentsOf: first, encoding: .utf8), "one")
        XCTAssertEqual(try String(contentsOf: second, encoding: .utf8), "two")
    }

    func testANameWithoutAnExtensionIsNumberedToo() throws {
        try Data().write(to: picked.appendingPathComponent("notes"))
        XCTAssertEqual(ExportDelivery.freeURL(named: "notes", in: picked).lastPathComponent, "notes 2")
    }

    func testAFolderThatIsGoneLeavesTheFileInExports() throws {
        let file = try makeFile("Face.mp4", "video")
        let gone = root.appendingPathComponent("Gone", isDirectory: true)
        XCTAssertThrowsError(try ExportDelivery.move(file, into: gone)) { error in
            XCTAssertEqual(error as? DeliveryError, .notAFolder(name: "Gone"))
        }
        XCTAssertTrue(exists(file))
        XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), "video")
    }

    func testAFileIsNotTakenForAFolder() throws {
        let file = try makeFile("Face.mp4", "video")
        let notAFolder = try makeFile("Shorts", "a file with a folder's name")
        XCTAssertThrowsError(try ExportDelivery.copy(file, into: notAFolder))
        XCTAssertTrue(exists(file))
    }

    func testAFolderThatCannotBeWrittenLeavesTheFileInExports() throws {
        let file = try makeFile("Face.mp4", "video")
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: picked.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: picked.path) }
        XCTAssertThrowsError(try ExportDelivery.move(file, into: picked))
        XCTAssertTrue(exists(file))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: picked.path), [])
    }
}
