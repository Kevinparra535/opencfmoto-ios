// SPDX-License-Identifier: AGPL-3.0-or-later
// Settings ▸ Dash design (`ios.dash_look`): Horizonte unless the rider picks the classic layout; the choice is
// stored, survives a restart and reaches the dash model at once.
import Foundation
import XCTest
@testable import OpenCfMotoAppModel
@testable import OpenCfMotoCore

final class DashLookSettingTests: XCTestCase {
    func testAnUnknownOrMissingValueIsHorizonte() {
        XCTAssertEqual(DashLook.settingsKey, "ios.dash_look")
        XCTAssertEqual(DashLook.stored(nil), .horizon)
        XCTAssertEqual(DashLook.stored("panel"), .horizon)
        XCTAssertEqual(DashLook.stored("classic"), .classic)
    }

    @MainActor
    func testTheChoiceIsStoredAndReachesTheDashModel() async {
        let h = AppTestHarness()
        h.ride.flushModel()
        XCTAssertEqual(h.model.settings.dashLook, .horizon)
        XCTAssertEqual(h.ride.lastModel?.look, .horizon, "Horizonte by default")
        h.model.settings.setDashLook(.classic)
        h.ride.reloadDashLook()
        h.ride.flushModel()
        XCTAssertEqual(h.ride.lastModel?.look, .classic)
        XCTAssertEqual(h.core.services.keyValueStore.string(forKey: DashLook.settingsKey), "classic")
        let again = AppTestHarness { services in services.keyValueStore.set("classic", forKey: DashLook.settingsKey) }
        again.ride.flushModel()
        XCTAssertEqual(again.model.settings.dashLook, .classic, "kept across launches")
        XCTAssertEqual(again.ride.lastModel?.look, .classic)
    }
}
