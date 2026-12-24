import CoreGraphics
import XCTest
@testable import DrawStoryCore

final class PaintEngineTests: XCTestCase {
    private let black = InkColor(red: 0, green: 0, blue: 0)
    private let blue = InkColor(red: 0, green: 0, blue: 1)
    private let yellow = InkColor(red: 1, green: 1, blue: 0)

    private func surface() -> PaintSurface { PaintSurface(width: 320, height: 200) }

    /// A straight stroke from left to right across the middle of a 320 x 200 surface.
    @discardableResult
    private func line(on surface: PaintSurface, _ brush: PaintBrush, color: InkColor? = nil, y: Double = 100, from: Double = 40, to: Double = 280, force: Double = 1, tilt: Double = 0,
                      paper: PaperGrain = .fine, mirror: Bool = false, seed: UInt64 = 1) -> PaintStroke {
        let stroke = PaintStroke(surface: surface, brush: brush, color: color ?? black, paper: paper, mirror: mirror, seed: seed)
        stroke.begin(PaintSample(x: from, y: y, force: force, tilt: tilt))
        var x = from
        while x < to {
            x = min(to, x + 6)
            stroke.move(to: PaintSample(x: x, y: y, force: force, tilt: tilt))
        }
        return stroke
    }

    private func alpha(_ surface: PaintSurface, _ x: Int, _ y: Int) -> Int { Int(surface.pixel(x: x, y: y).alpha) }

    /// How many pixels in a box hold any paint, and how solid they are on average.
    private func cover(_ surface: PaintSurface, x: ClosedRange<Int>, y: ClosedRange<Int>) -> (painted: Int, level: Double) {
        var painted = 0, sum = 0
        for row in y {
            for column in x {
                let a = alpha(surface, column, row)
                if a > 0 { painted += 1 }
                sum += a
            }
        }
        return (painted, Double(sum) / Double(x.count * y.count))
    }

    private func brush(_ medium: PaintMedium, size: Double? = nil, opacity: Double? = nil, flow: Double? = nil, spread: Double? = nil, grain: Double? = nil, pressureSize: Bool? = nil, pressureOpacity: Bool? = nil) -> PaintBrush {
        let s = PaintBrush.standard(medium)
        return PaintBrush(medium: medium, size: size ?? s.size, opacity: opacity ?? s.opacity, flow: flow ?? s.flow, spread: spread ?? s.spread, grain: grain ?? s.grain,
                          pressureSize: pressureSize ?? s.pressureSize, pressureOpacity: pressureOpacity ?? s.pressureOpacity)
    }

    // MARK: Brushes as settings

    func testEveryBrushHasANameAndItsSettingsStayInsideTheirLimits() throws {
        XCTAssertEqual(Set(PaintMedium.allCases.map(\.label)).count, PaintMedium.allCases.count)
        let wild = PaintBrush(medium: .charcoal, size: 9000, opacity: 0, flow: 7, spread: -1, grain: .nan, pressureSize: true, pressureOpacity: true)
        XCTAssertEqual(wild.size, 240)
        XCTAssertEqual(wild.opacity, 0.05)
        XCTAssertEqual(wild.flow, 1)
        XCTAssertEqual(wild.spread, 0)
        XCTAssertEqual(wild.grain, 0)
        let read = try JSONDecoder().decode(PaintBrush.self, from: JSONEncoder().encode(brush(.pastel, size: 60, spread: 0.5)))
        XCTAssertEqual(read, brush(.pastel, size: 60, spread: 0.5))
        let bare = try JSONDecoder().decode(PaintBrush.self, from: Data("{\"medium\":\"oil\"}".utf8))
        XCTAssertEqual(bare, PaintBrush.standard(.oil), "a brush saved with nothing but its name comes back as it comes")
        XCTAssertTrue(PaintMedium.smudge.takesNoColor && PaintMedium.eraser.takesNoColor && !PaintMedium.oil.takesNoColor)
    }

    // MARK: A stroke

    func testAStrokePaintsAlongItsLineAndNowhereElseAndSaysWhatItChanged() {
        let s = surface()
        let stroke = line(on: s, brush(.paint, size: 20))
        XCTAssertGreaterThan(alpha(s, 160, 100), 200, "the middle of the line is covered")
        XCTAssertEqual(alpha(s, 160, 60), 0, "40 pixels above it nothing is")
        XCTAssertEqual(alpha(s, 10, 100), 0, "nor before its start")
        let rect = stroke.changed
        for y in 0..<s.height {
            for x in 0..<s.width where alpha(s, x, y) > 0 {
                XCTAssertTrue(x >= rect.x && x < rect.x + rect.width && y >= rect.y && y < rect.y + rect.height, "every painted pixel is inside what the stroke says it changed")
            }
        }
        XCTAssertLessThan(rect.height, 30)
    }

    func testTheSameStrokeAlwaysPaintsTheSamePixels() {
        let a = surface(), b = surface(), c = surface()
        line(on: a, brush(.charcoal, spread: 0.6), seed: 9)
        line(on: b, brush(.charcoal, spread: 0.6), seed: 9)
        line(on: c, brush(.charcoal, spread: 0.6), seed: 10)
        XCTAssertEqual(a.pixels, b.pixels)
        XCTAssertNotEqual(a.pixels, c.pixels, "another seed scatters the marks elsewhere")
    }

    func testOneStrokeNeverCoversMoreThanItsOpacityAndASecondStrokeAddsToIt() {
        let s = surface()
        let half = brush(.pastel, size: 40, opacity: 0.5, flow: 1, grain: 0, pressureOpacity: false)
        let stroke = PaintStroke(surface: s, brush: half, color: black)
        stroke.begin(PaintSample(x: 60, y: 100))
        for _ in 0..<6 {
            stroke.move(to: PaintSample(x: 260, y: 100))
            stroke.move(to: PaintSample(x: 60, y: 100))
        }
        let once = alpha(s, 160, 100)
        XCTAssertGreaterThan(once, 118)
        XCTAssertLessThanOrEqual(once, 129, "six passes in one stroke stop at half")
        line(on: s, half)
        XCTAssertGreaterThan(alpha(s, 160, 100), once + 40, "a new stroke goes on top")
    }

    func testALowFlowNeedsMorePassesThanAHighOne() {
        let low = surface(), high = surface()
        line(on: low, brush(.pastel, flow: 0.1, grain: 0, pressureOpacity: false))
        line(on: high, brush(.pastel, flow: 1, grain: 0, pressureOpacity: false))
        XCTAssertLessThan(Double(alpha(low, 160, 100)), Double(alpha(high, 160, 100)) * 0.6)
    }

    func testSpreadScattersTheMarksAwayFromTheLine() {
        let tight = surface(), wide = surface()
        line(on: tight, brush(.airbrush, size: 20, spread: 0))
        line(on: wide, brush(.airbrush, size: 20, spread: 1))
        XCTAssertEqual(cover(tight, x: 60...260, y: 60...84).painted, 0, "without spread nothing lands 16 pixels off the line")
        XCTAssertGreaterThan(cover(wide, x: 60...260, y: 60...84).painted, 200)
    }

    func testGrainLeavesThePaperShowingAndLightPressureLeavesMoreOfIt() {
        let smooth = surface(), grainy = surface(), light = surface()
        line(on: smooth, brush(.charcoal, size: 30, spread: 0, grain: 0))
        line(on: grainy, brush(.charcoal, size: 30, spread: 0, grain: 1))
        line(on: light, brush(.charcoal, size: 30, spread: 0, grain: 1), force: 0.2)
        let all = cover(smooth, x: 80...240, y: 92...108).painted
        let some = cover(grainy, x: 80...240, y: 92...108).painted
        let few = cover(light, x: 80...240, y: 92...108).painted
        XCTAssertEqual(all, 161 * 17, "without grain every pixel inside the stroke takes charcoal")
        XCTAssertLessThan(Double(some), Double(all) * 0.9)
        XCTAssertLessThan(Double(few), Double(some) * 0.85)
        XCTAssertGreaterThan(few, 0)
    }

    func testThePaperChangesWhereCharcoalCatches() {
        let fine = surface(), canvas = surface()
        line(on: fine, brush(.charcoal, size: 30, spread: 0, grain: 1), paper: .fine)
        line(on: canvas, brush(.charcoal, size: 30, spread: 0, grain: 1), paper: .canvas)
        XCTAssertNotEqual(fine.pixels, canvas.pixels)
        XCTAssertEqual(Set(PaperGrain.allCases.map(\.label)).count, 3)
    }

    func testPressingHarderMakesTheMarkWiderOrMoreSolidWhereTheBrushSaysSo() {
        let soft = surface(), hard = surface()
        let widens = brush(.oil, size: 40, pressureSize: true)
        line(on: soft, widens, force: 0.1)
        line(on: hard, widens, force: 1)
        XCTAssertEqual(alpha(soft, 160, 84), 0, "a light touch does not reach 16 pixels from the line")
        XCTAssertGreaterThan(alpha(hard, 160, 84), 0)

        let softer = surface(), harder = surface()
        let darkens = brush(.airbrush, size: 60, spread: 0, pressureOpacity: true)
        line(on: softer, darkens, force: 0.1)
        line(on: harder, darkens, force: 1)
        XCTAssertLessThan(Double(alpha(softer, 160, 100)), Double(alpha(harder, 160, 100)) * 0.6)
    }

    func testCharcoalOnItsSideIsWiderAndFainter() {
        let upright = surface(), leaning = surface()
        let stick = brush(.charcoal, size: 20, spread: 0, grain: 0, pressureOpacity: false)
        line(on: upright, stick, tilt: 0)
        line(on: leaning, stick, tilt: 1)
        XCTAssertEqual(alpha(upright, 160, 84), 0)
        XCTAssertGreaterThan(alpha(leaning, 160, 84), 0, "the side of the stick reaches further out")
        XCTAssertLessThan(alpha(leaning, 160, 100), alpha(upright, 160, 100))
    }

    // MARK: The Pencil's pressure as a setting

    func testThePencilsPressureIsScaledForTheHandAndBentByTheStrength() {
        XCTAssertEqual(PencilPressure.force(share: 0.25), 0.55, accuracy: 0.0001, "as the brushes come: 2.2 times the share of the Pencil's range")
        XCTAssertEqual(PencilPressure.force(share: 0.5), 1, "a little under half of the range is a full press")
        XCTAssertEqual(PencilPressure.force(share: 0), PencilPressure.least, "a Pencil that only just touches still leaves a mark")

        XCTAssertEqual(PencilPressure.force(share: 0.3, hand: .light), 1, accuracy: 0.0001, "a light hand presses fully at three tenths")
        XCTAssertEqual(PencilPressure.force(share: 0.7, hand: .firm), 1, accuracy: 0.0001, "a firm hand at seven tenths")
        XCTAssertLessThan(PencilPressure.force(share: 0.3, hand: .firm), PencilPressure.force(share: 0.3, hand: .normal))
        XCTAssertEqual(PencilHand.allCases.map(\.label), ["Light", "Normal", "Firm"])

        let touch = PencilPressure.force(share: 0.2)
        XCTAssertEqual(touch, 0.44, accuracy: 0.0001)
        XCTAssertEqual(PencilPressure.force(share: 0.2, strength: 2), touch * touch, accuracy: 0.0001, "at twice the strength a light touch counts for less")
        XCTAssertGreaterThan(PencilPressure.force(share: 0.2, strength: 0.25), 0.8, "at a quarter it counts for most of a full press")
        XCTAssertEqual(PencilPressure.force(share: 0.6, strength: 2), 1, "a full press is a full press at every strength")
        XCTAssertEqual(PencilPressure.force(share: 0.2, strength: 99), PencilPressure.force(share: 0.2, strength: 2), "a strength past the limits is brought inside them")
        XCTAssertEqual(PencilPressure.force(share: 0.2, strength: .nan), touch)

        XCTAssertEqual(PencilPressure.force(share: 0.1, on: false), 1, "with pressure turned off every touch presses fully")
        XCTAssertEqual(PencilPressure.force(share: .nan), 1)
    }

    func testTheEraserGetsWiderWithPressureAsItComesAndKeepsOneWidthWhenToldTo() {
        func rubbed(_ eraser: PaintBrush, force: Double) -> PaintSurface {
            let s = surface()
            line(on: s, brush(.paint, size: 80, grain: 0, pressureSize: false))
            line(on: s, eraser, force: force)
            return s
        }
        XCTAssertTrue(PaintBrush.standard(.eraser).pressureSize, "the eraser comes with pressure on")
        let painted = surface()
        line(on: painted, brush(.paint, size: 80, grain: 0, pressureSize: false))
        XCTAssertGreaterThan(alpha(painted, 160, 86), 200)

        let firm = rubbed(.standard(.eraser), force: 1)
        let light = rubbed(.standard(.eraser), force: 0.1)
        XCTAssertLessThan(alpha(firm, 160, 86), 40, "a firm rub clears 14 pixels out from its line")
        XCTAssertGreaterThan(alpha(light, 160, 86), 200, "a light one leaves that far out alone")
        XCTAssertLessThan(alpha(light, 160, 100), 40, "and still clears under the tip")

        let even = rubbed(brush(.eraser, pressureSize: false), force: 0.1)
        XCTAssertLessThan(alpha(even, 160, 86), 40, "with the eraser's pressure off a light rub is as wide as a firm one")
    }

    // MARK: Wet brushes and the eraser

    func testOilDragsTheColorItCrossesAlongAndPaintDoesNot() {
        func crossing(_ medium: PaintMedium) -> PaintSurface {
            let s = surface()
            // A wide yellow bar down the left part of the page, then a blue stroke through it.
            let bar = PaintStroke(surface: s, brush: brush(.paint, size: 80, grain: 0, pressureSize: false), color: yellow)
            bar.begin(PaintSample(x: 100, y: 20))
            bar.move(to: PaintSample(x: 100, y: 180))
            line(on: s, brush(medium, size: 30, grain: 0, pressureSize: false), color: blue)
            return s
        }
        // Colors are stored multiplied by how solid the pixel is, so they are read as shares of that.
        let oil = crossing(.oil).pixel(x: 190, y: 100), paint = crossing(.paint).pixel(x: 190, y: 100)
        XCTAssertGreaterThan(oil.alpha, 100)
        XCTAssertLessThan(Double(paint.red) / Double(paint.alpha), 0.05, "paint past the yellow is plain blue")
        XCTAssertGreaterThan(Double(oil.red) / Double(oil.alpha), 0.12, "oil past the yellow still carries some of it")
        XCTAssertGreaterThan(Double(oil.blue) / Double(oil.alpha), 0.6, "but is mostly its own blue again")
    }

    func testASmudgePullsPaintIntoBarePaperAndAddsNothingOfItsOwn() {
        let bare = surface()
        line(on: bare, brush(.smudge))
        XCTAssertTrue(bare.isBlank, "a smudge over bare paper leaves bare paper")

        let s = surface()
        let patch = PaintStroke(surface: s, brush: brush(.paint, size: 60, grain: 0, pressureSize: false), color: blue)
        patch.begin(PaintSample(x: 80, y: 100))
        patch.move(to: PaintSample(x: 100, y: 100))
        XCTAssertEqual(alpha(s, 170, 100), 0)
        line(on: s, brush(.smudge, size: 40), from: 90, to: 220)
        XCTAssertGreaterThan(alpha(s, 170, 100), 20, "paint was dragged 40 pixels past where it lay")
        let dragged = s.pixel(x: 170, y: 100)
        XCTAssertGreaterThan(dragged.blue, dragged.red + 10, "and it is the blue that was there")
    }

    func testTheEraserTakesPaintAwayAndUndoPutsBackWhatAStrokeChanged() {
        let s = surface()
        line(on: s, brush(.paint, size: 30, grain: 0))
        let painted = s.pixels
        XCTAssertGreaterThan(alpha(s, 160, 100), 200)
        let rub = line(on: s, PaintBrush.standard(.eraser), from: 120, to: 200)
        XCTAssertEqual(alpha(s, 160, 100), 0)
        XCTAssertGreaterThan(alpha(s, 60, 100), 200, "what the eraser did not cross is still there")
        let step = rub.undoPatch()
        XCTAssertFalse(step.rect.isEmpty)
        let after = s.patch(step.rect)
        s.put(step.before, in: step.rect)
        XCTAssertEqual(s.pixels, painted, "putting the patch back is the surface before the rub")
        s.put(after, in: step.rect)
        XCTAssertEqual(alpha(s, 160, 100), 0, "and putting the other patch back is Redo")
    }

    func testTheMirrorPaintsTheSameOnBothSidesOfThePage() {
        let s = surface()
        line(on: s, brush(.paint, size: 16, grain: 0, pressureSize: false), y: 60, from: 30, to: 120, mirror: true)
        XCTAssertGreaterThan(alpha(s, 80, 60), 200)
        for x in stride(from: 20, through: 130, by: 5) {
            XCTAssertEqual(alpha(s, x, 60), alpha(s, 319 - x, 60), accuracy: 2, "column \(x) and its mirror")
        }
    }

    // MARK: The surface

    func testASurfaceComesBackFromItsPNGAndKnowsWhenItIsBlank() throws {
        let s = surface()
        XCTAssertTrue(s.isBlank)
        line(on: s, brush(.pastel), color: InkColor(red: 0.8, green: 0.3, blue: 0.1))
        XCTAssertFalse(s.isBlank)
        let data = try XCTUnwrap(s.pngData())
        let read = try XCTUnwrap(PaintSurface(png: data, width: 320, height: 200))
        for index in stride(from: 0, to: s.pixels.count, by: 37) {
            XCTAssertEqual(Int(read.pixels[index]), Int(s.pixels[index]), accuracy: 3)
        }
        XCTAssertNil(PaintSurface(png: Data("not a picture".utf8), width: 10, height: 10))
        let copy = s.copy()
        s.clear()
        XCTAssertTrue(s.isBlank)
        XCTAssertFalse(copy.isBlank, "a copy has pixels of its own")
    }

    func testAPixelRectJoinsAndClips() {
        let a = PixelRect(x: 10, y: 10, width: 20, height: 20)
        XCTAssertEqual(a.union(.empty), a)
        XCTAssertEqual(PixelRect.empty.union(a), a)
        XCTAssertEqual(a.union(PixelRect(x: 25, y: 5, width: 20, height: 10)), PixelRect(x: 10, y: 5, width: 35, height: 25))
        XCTAssertEqual(PixelRect(x: -5, y: 190, width: 20, height: 20).clipped(width: 320, height: 200), PixelRect(x: 0, y: 190, width: 15, height: 10))
        XCTAssertTrue(PixelRect(x: 400, y: 0, width: 5, height: 5).clipped(width: 320, height: 200).isEmpty)
    }

    // MARK: Fill

    func testFillStaysInsideAClosedOutlineAndRunsOutOfAnOpenOne() {
        // A picture of the page: clear, with a black box outline from (100, 50) to (220, 150), two pixels thick.
        func page(gap: Bool) -> [UInt8] {
            var seen = [UInt8](repeating: 0, count: 320 * 200 * 4)
            func ink(_ x: Int, _ y: Int) { let at = (y * 320 + x) * 4; seen[at + 3] = 255 }
            for x in 100...220 { for t in 0...1 { ink(x, 50 + t); ink(x, 149 + t) } }
            for y in 50...150 where !(gap && (95...105).contains(y)) { for t in 0...1 { ink(100 + t, y); ink(219 + t, y) } }
            return seen
        }
        let closed = surface()
        let rect = closed.fill(x: 160, y: 100, color: blue, seen: page(gap: false))
        XCTAssertGreaterThan(alpha(closed, 160, 100), 250)
        XCTAssertGreaterThan(alpha(closed, 104, 54), 250, "right up to the outline")
        XCTAssertEqual(alpha(closed, 60, 100), 0, "nothing outside the box")
        XCTAssertEqual(alpha(closed, 160, 20), 0)
        XCTAssertGreaterThan(alpha(closed, 102, 100), 250, "and one pixel under the outline, so no pale seam shows")
        XCTAssertLessThanOrEqual(rect.width, 124)

        let open = surface()
        open.fill(x: 160, y: 100, color: blue, seen: page(gap: true))
        XCTAssertGreaterThan(alpha(open, 60, 100), 250, "a gap in the outline lets the paint out")
        XCTAssertTrue(surface().fill(x: 900, y: 0, color: blue, seen: page(gap: false)).isEmpty, "a tap outside the page fills nothing")
    }

    func testFillLaysASeeThroughColorOverWhatIsThere() {
        let s = surface()
        let seen = [UInt8](repeating: 0, count: 320 * 200 * 4)
        s.fill(x: 10, y: 10, color: InkColor(red: 1, green: 0, blue: 0, alpha: 0.5), seen: seen)
        let once = s.pixel(x: 50, y: 50)
        XCTAssertEqual(Int(once.alpha), 128, accuracy: 2)
        XCTAssertEqual(Int(once.red), 128, accuracy: 2, "the color is stored multiplied by how solid it is")
        s.fill(x: 10, y: 10, color: InkColor(red: 1, green: 0, blue: 0, alpha: 0.5), seen: seen)
        XCTAssertEqual(Int(s.pixel(x: 50, y: 50).alpha), 191, accuracy: 3, "a second half-solid fill covers three quarters")
    }
}
