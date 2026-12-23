import CoreGraphics
import XCTest
@testable import DrawStoryCore

final class CloseUpTests: XCTestCase {
    private func assertRect(_ rect: CGRect, _ x: Double, _ y: Double, _ width: Double, _ height: Double, _ what: String, line: UInt = #line) {
        XCTAssertEqual(rect.minX, x, accuracy: 1e-9, what, line: line)
        XCTAssertEqual(rect.minY, y, accuracy: 1e-9, what, line: line)
        XCTAssertEqual(rect.width, width, accuracy: 1e-9, what, line: line)
        XCTAssertEqual(rect.height, height, accuracy: 1e-9, what, line: line)
    }

    func testAPanelNobodyPlacedZoomsAsItAlwaysDid() {
        var panel = Panel()
        assertRect(panel.closeRect, 0.1, 0.1, 0.8, 0.8, "the usual close part")
        for motion in PanelMotion.allCases {
            panel.motion = motion
            for progress in [0, 0.25, 0.5, 1.0] {
                // 0.5 minus half of 0.8 is not exactly 0.1 in floating point, so the two are compared with a tolerance.
                let usual = motion.visibleRect(at: progress)
                assertRect(panel.visibleRect(at: progress), usual.minX, usual.minY, usual.width, usual.height, "\(motion) at \(progress)")
            }
        }
        panel.motion = .zoomIn
        assertRect(panel.visibleRect(at: 0), 0, 0, 1, 1, "a zoom in starts on the whole picture")
        assertRect(panel.visibleRect(at: 1), 0.1, 0.1, 0.8, 0.8, "and ends on the close part")
        assertRect(panel.visibleRect(at: 0.5), 0.05, 0.05, 0.9, 0.9, "half way")
    }

    func testTheClosePartGoesWhereItIsPlacedAndStaysInsideThePicture() {
        var panel = Panel()
        panel.zoomX = 0.25
        panel.zoomY = 0.3
        panel.zoomWidth = 0.4
        assertRect(panel.closeRect, 0.05, 0.1, 0.4, 0.4, "around its middle")
        panel.motion = .closeUp
        assertRect(panel.visibleRect(at: 0), 0.05, 0.1, 0.4, 0.4, "a close-up shows it from the start")
        assertRect(panel.visibleRect(at: 1), 0.05, 0.1, 0.4, 0.4, "to the end")
        panel.motion = .zoomOut
        assertRect(panel.visibleRect(at: 0), 0.05, 0.1, 0.4, 0.4, "a zoom out starts on it")
        assertRect(panel.visibleRect(at: 1), 0, 0, 1, 1, "and ends on the whole picture")

        panel.zoomX = 0.98
        panel.zoomY = 0.01
        assertRect(panel.closeRect, 0.6, 0, 0.4, 0.4, "a spot in a corner gives the part that touches the corner")
        panel.zoomWidth = 0.01
        XCTAssertEqual(panel.closeRect.width, 0.2, accuracy: 1e-9, "never closer than a fifth of the picture")
        panel.zoomWidth = 5
        XCTAssertEqual(panel.closeRect.width, 0.9, accuracy: 1e-9, "never wider than nine tenths")
        XCTAssertEqual(panel.closeRect.minX, 0.1, accuracy: 1e-9)
    }

    func testOnlyAMoveNeedsANewPictureForEveryVideoFrame() {
        var panel = Panel()
        XCTAssertFalse(panel.isAnimatedStill)
        panel.motion = .closeUp
        XCTAssertFalse(panel.isAnimatedStill, "a close-up holds still")
        panel.motion = .zoomIn
        XCTAssertTrue(panel.isAnimatedStill)
        XCTAssertTrue(PanelMotion.zoomIn.usesClosePart && PanelMotion.zoomOut.usesClosePart && PanelMotion.closeUp.usesClosePart)
        XCTAssertFalse(PanelMotion.none.usesClosePart || PanelMotion.slideLeft.usesClosePart || PanelMotion.slideRight.usesClosePart)
        XCTAssertEqual(PanelMotion.closeUp.label, "Close-up")
    }

    func testAPanelSavedBeforeThisReadsWithTheUsualClosePartAndTheKeysRoundTrip() throws {
        let id = UUID()
        let old = """
        {"id":"\(id.uuidString)","text":"A hill","stillDuration":2,"voiceEffect":"normal","frames":[{"id":"\(id.uuidString)","hold":2}],"motion":"zoomIn"}
        """
        var panel = try JSONDecoder().decode(Panel.self, from: Data(old.utf8))
        XCTAssertEqual([panel.zoomX, panel.zoomY, panel.zoomWidth], [0.5, 0.5, 0.8])
        panel.motion = .closeUp
        panel.zoomX = 0.7
        panel.zoomY = 0.2
        panel.zoomWidth = 0.35
        let again = try JSONDecoder().decode(Panel.self, from: JSONEncoder().encode(panel))
        XCTAssertEqual(again, panel)
        XCTAssertEqual(again.motion, .closeUp)
    }
}
