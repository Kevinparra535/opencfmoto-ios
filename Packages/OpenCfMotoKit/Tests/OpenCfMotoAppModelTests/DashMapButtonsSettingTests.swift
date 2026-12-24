// SPDX-License-Identifier: AGPL-3.0-or-later
// Settings ▸ map buttons on the dash (`ios.dash_map_buttons`): off unless the rider turns them on; the choice reaches
// the dash model at once.
import XCTest
@testable import OpenCfMotoAppModel
@testable import OpenCfMotoCore

@MainActor
final class DashMapButtonsSettingTests: XCTestCase {
    func testOffByDefaultAndTheChoiceReachesTheDashModel() async {
        let h = AppTestHarness(dashMapButtons: nil)
        XCTAssertFalse(h.model.settings.dashMapButtons)
        h.ride.flushModel()
        XCTAssertEqual(h.ride.lastModel?.mapButtons, false, "the dash shows no map buttons")
        h.model.settings.setDashMapButtons(true)
        h.ride.reloadDashLook()
        h.ride.flushModel()
        XCTAssertEqual(h.ride.lastModel?.mapButtons, true)
        XCTAssertEqual(h.core.services.keyValueStore.bool(forKey: DashMapButtons.settingsKey), true)
    }

    func testAStoredOnIsReadAtStart() async {
        let h = AppTestHarness(dashMapButtons: nil) { services in
            services.keyValueStore.set(true, forKey: DashMapButtons.settingsKey)
        }
        XCTAssertTrue(h.model.settings.dashMapButtons)
        h.ride.flushModel()
        XCTAssertEqual(h.ride.lastModel?.mapButtons, true)
    }
}
