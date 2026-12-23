import CoreGraphics
import XCTest
@testable import DrawStoryCore

final class DrawingToolsTests: XCTestCase {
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

    // MARK: Colors

    func testAColorIsKeptInsideItsRangeAndNeverInvisible() {
        let wild = InkColor(red: 2, green: -1, blue: 0.5, alpha: 0)
        XCTAssertEqual([wild.red, wild.green, wild.blue], [1, 0, 0.5])
        XCTAssertEqual(wild.alpha, 0.05, "an ink that cannot be seen is no ink")
        XCTAssertEqual(InkColor(red: .nan, green: 0, blue: 0).red, 0)
        XCTAssertEqual(InkColor(red: 0, green: 0, blue: 0).alpha, 1)
    }

    func testAColorIsWrittenAsHexWithTwoMoreDigitsWhenItIsSeeThrough() {
        XCTAssertEqual(InkColor(red: 0x1D / 255.0, green: 0x4E / 255.0, blue: 0xD8 / 255.0).hex, "#1D4ED8")
        XCTAssertEqual(InkColor(red: 1, green: 0, blue: 0, alpha: 0.5).hex, "#FF000080")
        XCTAssertEqual(InkColor(red: 0, green: 0, blue: 0).hex, "#000000")
    }

    func testAPickedColorGoesFirstIsNotKeptTwiceAndTheListStopsAtEight() {
        let red = InkColor(red: 1, green: 0, blue: 0)
        let nearlyRed = InkColor(red: 0.999, green: 0.001, blue: 0)
        let blue = InkColor(red: 0, green: 0, blue: 1)
        let faintRed = InkColor(red: 1, green: 0, blue: 0, alpha: 0.4)
        XCTAssertEqual(InkColor.remembering(red, in: []), [red])
        XCTAssertEqual(InkColor.remembering(blue, in: [red]), [blue, red])
        XCTAssertEqual(InkColor.remembering(nearlyRed, in: [blue, red]), [nearlyRed, blue], "a color that looks the same replaces the one in the list")
        XCTAssertEqual(InkColor.remembering(faintRed, in: [red]), [faintRed, red], "the same color more see-through is another ink")
        let many = (0..<12).map { InkColor(red: Double($0) / 12, green: 0, blue: 0) }
        let kept = InkColor.remembering(blue, in: many)
        XCTAssertEqual(kept.count, InkColor.most)
        XCTAssertEqual(kept.first, blue)
        XCTAssertEqual(Array(kept.dropFirst()), Array(many.prefix(InkColor.most - 1)), "the oldest go")
    }

    func testAProjectKeepsItsPaletteAndAnOlderFileHasNone() throws {
        var project = StoryProject(title: "Colors")
        XCTAssertEqual(project.palette, [])
        project.palette = [InkColor(red: 0.2, green: 0.4, blue: 0.6, alpha: 0.5)]
        project = try store.save(project)
        XCTAssertEqual(try store.load(project.id).palette, [InkColor(red: 0.2, green: 0.4, blue: 0.6, alpha: 0.5)])

        let old = "{\"formatVersion\":8,\"id\":\"\(UUID().uuidString)\",\"title\":\"Old\",\"panels\":[{\"id\":\"\(UUID().uuidString)\"}]}"
        let read = try ProjectStore.decoder.decode(StoryProject.self, from: Data(old.utf8))
        XCTAssertEqual(read.palette, [])
        let withoutAlpha = try JSONDecoder().decode(InkColor.self, from: Data("{\"red\":1,\"green\":0.5,\"blue\":0}".utf8))
        XCTAssertEqual(withoutAlpha.alpha, 1)
    }

    func testTheFormatIsAtLeastNineBecauseAnOlderVersionWouldDropThePalette() {
        XCTAssertGreaterThanOrEqual(StoryProject.currentFormat, 9)
    }

    // MARK: The loop of Select

    private let square = [CGPoint(x: 0, y: 0), CGPoint(x: 100, y: 0), CGPoint(x: 100, y: 100), CGPoint(x: 0, y: 100)]

    func testAPointIsInsideALoopOrOutsideIt() {
        XCTAssertTrue(SelectionGeometry.contains(CGPoint(x: 50, y: 50), in: square))
        XCTAssertFalse(SelectionGeometry.contains(CGPoint(x: 150, y: 50), in: square))
        XCTAssertFalse(SelectionGeometry.contains(CGPoint(x: 50, y: -1), in: square))
        XCTAssertFalse(SelectionGeometry.contains(CGPoint(x: 50, y: 50), in: [CGPoint(x: 0, y: 0), CGPoint(x: 100, y: 100)]), "two points hold nothing")
        // A loop shaped like a C: the notch is outside though it lies within the loop's corners.
        let notched = [CGPoint(x: 0, y: 0), CGPoint(x: 100, y: 0), CGPoint(x: 100, y: 30), CGPoint(x: 40, y: 30), CGPoint(x: 40, y: 70), CGPoint(x: 100, y: 70), CGPoint(x: 100, y: 100), CGPoint(x: 0, y: 100)]
        XCTAssertTrue(SelectionGeometry.contains(CGPoint(x: 20, y: 50), in: notched))
        XCTAssertFalse(SelectionGeometry.contains(CGPoint(x: 70, y: 50), in: notched))
    }

    func testAStrokeComesAlongWhenAtLeastHalfOfItIsInsideTheLoop() {
        let inside = [CGPoint(x: 10, y: 10), CGPoint(x: 50, y: 50), CGPoint(x: 90, y: 90)]
        let through = [CGPoint(x: -200, y: 50), CGPoint(x: -100, y: 50), CGPoint(x: 50, y: 50), CGPoint(x: 200, y: 50), CGPoint(x: 300, y: 50)]
        let poking = [CGPoint(x: 20, y: 50), CGPoint(x: 60, y: 50), CGPoint(x: 99, y: 50), CGPoint(x: 120, y: 50)]
        XCTAssertTrue(SelectionGeometry.takesIn(inside, loop: square))
        XCTAssertFalse(SelectionGeometry.takesIn(through, loop: square), "a line that only passes through stays out")
        XCTAssertTrue(SelectionGeometry.takesIn(poking, loop: square), "one that pokes a little over the edge comes along")
        XCTAssertFalse(SelectionGeometry.takesIn([], loop: square))
    }

    func testTheNearestPointOfAStrokeIsFoundForATap() {
        let points = [CGPoint(x: 0, y: 0), CGPoint(x: 30, y: 40)]
        XCTAssertEqual(try XCTUnwrap(SelectionGeometry.nearest(points, to: CGPoint(x: 30, y: 44))), 4, accuracy: 0.001)
        XCTAssertNil(SelectionGeometry.nearest([], to: .zero))
    }

    // MARK: Moving, resizing, turning

    func testResizingKeepsTheMiddleStillAndTheShape() {
        let middle = CGPoint(x: 100, y: 100)
        let twice = SelectionGeometry.resize(about: middle, from: CGPoint(x: 150, y: 150), to: CGPoint(x: 200, y: 200))
        assertPoint(middle.applying(twice), 100, 100)
        assertPoint(CGPoint(x: 150, y: 100).applying(twice), 200, 100)
        assertPoint(CGPoint(x: 100, y: 80).applying(twice), 100, 60)
        let tiny = SelectionGeometry.resize(about: middle, from: CGPoint(x: 150, y: 100), to: CGPoint(x: 100.01, y: 100))
        assertPoint(CGPoint(x: 150, y: 100).applying(tiny), 105, 100, "nothing shrinks to less than a tenth in one go")
        XCTAssertEqual(SelectionGeometry.resize(about: middle, from: middle, to: CGPoint(x: 300, y: 300)), .identity, "a hold on the middle itself changes nothing")
    }

    func testTurningGoesRoundTheMiddleByTheAngleTheFingerWent() {
        let middle = CGPoint(x: 100, y: 100)
        // From straight above the middle to straight right of it: a quarter turn clockwise on a screen, where y grows downward.
        let quarter = SelectionGeometry.turn(about: middle, from: CGPoint(x: 100, y: 0), to: CGPoint(x: 200, y: 100))
        assertPoint(middle.applying(quarter), 100, 100)
        assertPoint(CGPoint(x: 100, y: 50).applying(quarter), 150, 100)
        assertPoint(CGPoint(x: 150, y: 100).applying(quarter), 100, 150)
    }

    func testFlippingMirrorsAboutTheMiddleAndMovingShiftsEverything() {
        let flip = SelectionGeometry.flip(about: CGPoint(x: 100, y: 100))
        assertPoint(CGPoint(x: 130, y: 70).applying(flip), 70, 70)
        assertPoint(CGPoint(x: 100, y: 10).applying(flip), 100, 10)
        assertPoint(CGPoint(x: 5, y: 5).applying(SelectionGeometry.move(by: CGSize(width: 10, height: -3))), 15, 2)
    }

    // MARK: Lines and shapes

    func testALineABoxAndAnOvalAreMadeOfPointsCloseEnoughToDraw() {
        let line = SelectionGeometry.outline(.line, from: CGPoint(x: 0, y: 0), to: CGPoint(x: 100, y: 0), spacing: 10)
        XCTAssertEqual(line.count, 11)
        assertPoint(line[0], 0, 0)
        assertPoint(line[10], 100, 0)
        XCTAssertTrue(line.allSatisfy { abs($0.y) < 0.0001 }, "every point of a line lies on it")

        let box = SelectionGeometry.outline(.box, from: CGPoint(x: 100, y: 80), to: CGPoint(x: 0, y: 0), spacing: 20)
        assertPoint(box[0], 0, 0, "a box drawn from any corner starts at its top left")
        XCTAssertEqual(box.first, box.last, "and is closed")
        for corner in [CGPoint(x: 100, y: 0), CGPoint(x: 100, y: 80), CGPoint(x: 0, y: 80)] {
            XCTAssertTrue(box.contains { abs($0.x - corner.x) < 0.0001 && abs($0.y - corner.y) < 0.0001 }, "the corner \(corner) is one of its points, so it stays sharp")
        }
        XCTAssertTrue(box.allSatisfy { abs($0.x) < 0.0001 || abs($0.x - 100) < 0.0001 || abs($0.y) < 0.0001 || abs($0.y - 80) < 0.0001 }, "every point is on a side")

        let oval = SelectionGeometry.outline(.oval, from: CGPoint(x: 0, y: 0), to: CGPoint(x: 200, y: 100))
        XCTAssertGreaterThanOrEqual(oval.count, 25)
        assertPoint(oval[0], 200, 50, "an oval starts at its right end")
        assertPoint(try! XCTUnwrap(oval.last), 200, 50, "and is closed")
        for point in oval {
            let onIt = pow((point.x - 100) / 100, 2) + pow((point.y - 50) / 50, 2)
            XCTAssertEqual(onIt, 1, accuracy: 0.0001)
        }
        XCTAssertEqual(SelectionGeometry.outline(.line, from: .zero, to: .zero).count, 2, "a tap still gives two points")
    }

    private func assertPoint(_ point: CGPoint, _ x: CGFloat, _ y: CGFloat, _ message: String = "", file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(point.x, x, accuracy: 0.001, message, file: file, line: line)
        XCTAssertEqual(point.y, y, accuracy: 0.001, message, file: file, line: line)
    }
}
