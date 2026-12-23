import XCTest
@testable import DrawStoryCore

final class FadeTests: XCTestCase {
    func testAPanelWithoutAFadeIsNeverShaded() {
        let panel = Panel()
        XCTAssertFalse(panel.fadeIn || panel.fadeOut)
        XCTAssertFalse(panel.isAnimatedStill)
        for time in [0, 0.1, 1, 2.0] {
            XCTAssertEqual(panel.shade(at: time, duration: 2), 0)
        }
    }

    func testAFadeInStartsBlackAndIsOverAfterSixTenthsOfASecond() {
        var panel = Panel()
        panel.fadeIn = true
        XCTAssertTrue(panel.isAnimatedStill, "the exporter has to paint every video frame of it")
        XCTAssertEqual(panel.shade(at: 0, duration: 2), 1)
        XCTAssertEqual(panel.shade(at: 0.3, duration: 2), 0.5, accuracy: 1e-9)
        XCTAssertEqual(panel.shade(at: 0.6, duration: 2), 0, accuracy: 1e-9)
        XCTAssertEqual(panel.shade(at: 1.9, duration: 2), 0, "and nothing happens at its end")
    }

    func testAFadeOutEndsBlack() {
        var panel = Panel()
        panel.fadeOut = true
        XCTAssertEqual(panel.shade(at: 0, duration: 2), 0)
        XCTAssertEqual(panel.shade(at: 1.4, duration: 2), 0, accuracy: 1e-9)
        XCTAssertEqual(panel.shade(at: 1.7, duration: 2), 0.5, accuracy: 1e-9)
        XCTAssertEqual(panel.shade(at: 2, duration: 2), 1, accuracy: 1e-9)
        XCTAssertEqual(panel.shade(at: 5, duration: 2), 1, "never more than black")
    }

    func testAFadeOutIsBlackOnThePanelsLastVideoFrame() {
        var panel = Panel()
        panel.fadeOut = true
        for rate in [30.0, 10, 5] {
            let step = 1 / rate
            XCTAssertEqual(panel.shade(at: 2 - step, duration: 2, step: step), 1, accuracy: 1e-9, "\(rate) frames a second")
            XCTAssertEqual(panel.shade(at: 2 - step - 0.3, duration: 2, step: step), 0.5, accuracy: 1e-9, "the fade is as long as ever")
            XCTAssertEqual(panel.shade(at: 2 - step - 0.6, duration: 2, step: step), 0, accuracy: 1e-9)
        }
        panel.fadeIn = true
        XCTAssertEqual(panel.shade(at: 0, duration: 2, step: 1 / 30), 1, "a fade in still starts black")
        XCTAssertEqual(panel.shade(at: 0.3, duration: 2, step: 1 / 30), 0.5, accuracy: 1e-9)
        // The hardest real case: the shortest panel there is, in a GIF of 5 pictures a second. Its three
        // pictures are black, part of the way, and black again.
        let shortest = Panel.minimumDuration
        XCTAssertEqual(panel.shade(at: 0, duration: shortest, step: 0.2), 1)
        XCTAssertEqual(panel.shade(at: 0.2, duration: shortest, step: 0.2), 0.6, accuracy: 1e-9)
        XCTAssertEqual(panel.shade(at: 0.4, duration: shortest, step: 0.2), 1, accuracy: 1e-9)
    }

    func testAMoveThisVersionDoesNotKnowReadsAsNone() throws {
        let id = UUID().uuidString
        let panel = try JSONDecoder().decode(Panel.self, from: Data(#"{"id":"\#(id)","motion":"spin"}"#.utf8))
        XCTAssertEqual(panel.motion, PanelMotion.none)
        for motion in PanelMotion.allCases {
            XCTAssertEqual(try JSONDecoder().decode(PanelMotion.self, from: JSONEncoder().encode(motion)), motion)
        }
    }

    func testOnAShortPanelEachFadeTakesHalfOfItAndTheyDoNotOverlap() {
        var panel = Panel()
        panel.fadeIn = true
        panel.fadeOut = true
        XCTAssertEqual(panel.shade(at: 0.2, duration: 0.8), 0.5, accuracy: 1e-9)
        XCTAssertEqual(panel.shade(at: 0.4, duration: 0.8), 0, accuracy: 1e-9)
        XCTAssertEqual(panel.shade(at: 0.6, duration: 0.8), 0.5, accuracy: 1e-9)
        XCTAssertEqual(panel.shade(at: 0, duration: 0), 0, "a panel without a length is not shaded")
    }

    func testTheChoiceIsSavedAndAnOlderPanelHasNoFade() throws {
        var panel = Panel()
        panel.fadeIn = true
        let again = try JSONDecoder().decode(Panel.self, from: JSONEncoder().encode(panel))
        XCTAssertTrue(again.fadeIn)
        XCTAssertFalse(again.fadeOut)
        let old = try JSONDecoder().decode(Panel.self, from: Data(#"{"id":"\#(UUID().uuidString)"}"#.utf8))
        XCTAssertFalse(old.fadeIn || old.fadeOut)
    }
}
