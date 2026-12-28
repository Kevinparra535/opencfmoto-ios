// SPDX-License-Identifier: AGPL-3.0-or-later
// «Mirror orientation» while mirroring (issue #5): sizes of the rider's report (888×1920 screen, 800×400 dash).
import XCTest
@testable import OpenCfMotoCore

final class MirrorOrientationHoldTests: XCTestCase {
    private typealias Hold = MirrorOrientationHold
    private let end = Hold.holdSeconds

    func testLandscapeKeepsTheLastPictureThenShowsTheWholeScreen() {
        var h = Hold()
        XCTAssertEqual(h.decide(width: 1920, height: 888, orientation: .landscape, fit: .fill, now: 10), .draw(.fill))
        // The bump: portrait pictures arrive; the dash keeps the landscape one.
        XCTAssertEqual(h.decide(width: 888, height: 1920, orientation: .landscape, fit: .fill, now: 20), .keepLast(until: 20 + end))
        XCTAssertEqual(h.decide(width: 888, height: 1920, orientation: .landscape, fit: .fill, now: 19.9 + end), .keepLast(until: 20 + end))
        // Still portrait: the whole screen, never the slice FILL would cut.
        XCTAssertEqual(h.decide(width: 888, height: 1920, orientation: .landscape, fit: .fill, now: 20 + end), .draw(.fit))
        XCTAssertEqual(h.decide(width: 888, height: 1920, orientation: .landscape, fit: .fill, now: 21 + end), .draw(.fit))
        // Landscape again: at once, with the rider's fit; and the next turn is held again.
        XCTAssertEqual(h.decide(width: 1920, height: 888, orientation: .landscape, fit: .fill, now: 40), .draw(.fill))
        XCTAssertEqual(h.decide(width: 888, height: 1920, orientation: .landscape, fit: .fill, now: 41), .keepLast(until: 41 + end))
    }

    func testABumpThatComesBackNeverShows() {
        var h = Hold()
        _ = h.decide(width: 1920, height: 888, orientation: .landscape, fit: .fit, now: 0)
        XCTAssertEqual(h.decide(width: 888, height: 1920, orientation: .landscape, fit: .fit, now: 1), .keepLast(until: 1 + end))
        XCTAssertEqual(h.decide(width: 1920, height: 888, orientation: .landscape, fit: .fit, now: 2), .draw(.fit))
        // A later turn has its own time.
        XCTAssertEqual(h.decide(width: 888, height: 1920, orientation: .landscape, fit: .fit, now: 3), .keepLast(until: 3 + end))
    }

    func testWithoutALandscapePictureThereIsNothingToHold() {
        var h = Hold()
        XCTAssertEqual(h.decide(width: 888, height: 1920, orientation: .landscape, fit: .fill, now: 0), .draw(.fit))
        XCTAssertEqual(h.decide(width: 888, height: 1920, orientation: .landscape, fit: .stretch, now: 1), .draw(.fit))
    }

    func testFollowAndMatchDashShowThePhoneAsItTurns() {
        for o in [MirrorOrientation.follow, .matchDash] {
            var h = Hold()
            XCTAssertEqual(h.decide(width: 1920, height: 888, orientation: o, fit: .fill, now: 0), .draw(.fill))
            XCTAssertEqual(h.decide(width: 888, height: 1920, orientation: o, fit: .fill, now: 1), .draw(.fill))
        }
    }

    func testPortraitIsTheMirrorImage() {
        var h = Hold()
        XCTAssertEqual(h.decide(width: 888, height: 1920, orientation: .portrait, fit: .fill, now: 0), .draw(.fill))
        XCTAssertEqual(h.decide(width: 1920, height: 888, orientation: .portrait, fit: .fill, now: 1), .keepLast(until: 1 + end))
        XCTAssertEqual(h.decide(width: 1920, height: 888, orientation: .portrait, fit: .fill, now: 1 + end), .draw(.fit))
        XCTAssertFalse(Hold.isAcross(.portrait, width: 500, height: 500))
        XCTAssertFalse(Hold.isAcross(.landscape, width: 500, height: 500))
    }
}
