// SPDX-License-Identifier: AGPL-3.0-or-later
// Where the phone's sound goes, from the outputs iOS names (issue #1). Fictional names.
import XCTest
@testable import OpenCfMotoCore

final class HandlebarSoundRouteTests: XCTestCase {
    func testClassify() {
        let bike = (port: "BluetoothA2DPOutput", name: "CFMOTO-123456")
        let pods = (port: "BluetoothA2DPOutput", name: "Headphones")
        XCTAssertEqual(HandlebarSoundRoute.classify([]), .unknown)
        XCTAssertEqual(HandlebarSoundRoute.classify([bike]), .bike)
        XCTAssertEqual(HandlebarSoundRoute.classify([(port: "BluetoothHFP", name: "cfmoto-123456")]), .bike)
        XCTAssertEqual(HandlebarSoundRoute.classify([pods]), .other)
        XCTAssertEqual(HandlebarSoundRoute.classify([pods, bike]), .bike)
        XCTAssertEqual(HandlebarSoundRoute.classify([(port: "Headphones", name: "CFMOTO cable")]), .other, "not Bluetooth")
        XCTAssertEqual(HandlebarSoundRoute.classify([(port: "Speaker", name: "Speaker")]), .phone)
        XCTAssertEqual(HandlebarSoundRoute.classify([(port: "Receiver", name: "Receiver")]), .phone)
        XCTAssertEqual(HandlebarSoundRoute.classify([(port: "AirPlay", name: "TV")]), .other)
    }
}
