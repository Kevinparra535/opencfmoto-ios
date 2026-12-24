// SPDX-License-Identifier: AGPL-3.0-or-later
// Bike telemetry: a live level from the dash replaces the log's arithmetic; the signal map decodes only
// confirmed fields, named as the telemetry lab lists them.
import Foundation
import XCTest
@testable import OpenCfMotoCore

final class BikeTelemetryTests: XCTestCase {
    private let now = FuelT.now

    private func estimate(_ log: [RefuelEntry], odo: Double, bike: BikeFuelReading?,
                          profile: FuelProfile? = FuelT.mt450()) -> FuelEstimate {
        var o = FuelT.odometer(odo)
        o.totalKm = odo
        return RangeEstimator.estimate(profile: profile, log: log, odometer: o, stats: .empty, nowMs: now, bike: bike)
    }

    private func reading(_ percent: Double, ageMs: Int64 = 1_000) -> BikeFuelReading {
        BikeFuelReading(percent: percent, atMs: now - ageMs)
    }

    func testALiveLevelReplacesTheLog() {
        // The log alone says reserve (full at 1000 km, 330 km ridden); the bike says half a tank.
        let log = [FuelT.full("f", odo: 1000)]
        XCTAssertEqual(estimate(log, odo: 1330, bike: nil).state, .reserve)
        let e = estimate(log, odo: 1330, bike: reading(50))
        guard case let .ok(km) = e.state else { return XCTFail("\(e.state)") }
        XCTAssertEqual(km, (0.50 - 0.12) * 17.5 * 20.5, accuracy: 1e-9)
        XCTAssertEqual(e.bikePercent, 50)
        XCTAssertNil(e.aged)
        XCTAssertTrue(e.isTrustworthy)
        XCTAssertEqual(e.kmSinceAnchor ?? -1, 330, accuracy: 1e-9)
        XCTAssertEqual(e.fullRangeToReserveKm ?? 0, 315.7, accuracy: 1e-9)
    }

    func testNoRefuelLoggedStillGivesARangeButNoProfileDoesNot() {
        let e = estimate([], odo: 0, bike: reading(15))
        guard case let .low(km) = e.state else { return XCTFail("\(e.state)") }
        XCTAssertEqual(km, 0.03 * 17.5 * 20.5, accuracy: 1e-9)
        XCTAssertNil(e.anchorAtMs)
        XCTAssertEqual(estimate([], odo: 0, bike: reading(12)).state, .reserve)
        XCTAssertEqual(estimate([], odo: 0, bike: reading(0)).state, .reserve)
        XCTAssertEqual(estimate([], odo: 0, bike: reading(50), profile: nil).state, .unknown(.noProfile))
    }

    func testStaleFutureAndOutOfRangeReadingsFallBackToTheLog() {
        let log = [FuelT.full("f", odo: 1000)]
        let fromLog = estimate(log, odo: 1000, bike: nil)
        for bad in [reading(50, ageMs: RangeEstimator.bikeFreshMs + 1), reading(50, ageMs: -5_001), reading(100.5),
                    reading(-1), reading(.nan)] {
            XCTAssertEqual(estimate(log, odo: 1000, bike: bad), fromLog, "\(bad)")
        }
        XCTAssertNotNil(estimate(log, odo: 1000, bike: reading(50, ageMs: RangeEstimator.bikeFreshMs)).bikePercent)
        XCTAssertNotNil(estimate(log, odo: 1000, bike: reading(50, ageMs: -5_000)).bikePercent)
    }

    func testTheMapDecodesOnlyConfirmedFields() {
        let map = BikeSignalMap(entries: [
            .init(command: 0x88801, path: "data.oilLevel", signal: .fuelPercent),
            .init(command: 0x88802, path: "bars.[].n", signal: .fuelPercent, scale: 100.0 / 6),
            .init(command: 0x88801, path: "data.acc", signal: .ignition),
        ])
        XCTAssertTrue(map.covers(0x88801))
        XCTAssertFalse(map.covers(0x88803))
        let one = map.readings(command: 0x88801, payload: Data(#"{"data":{"oilLevel":62.5,"acc":true,"lat":4.6}}"#.utf8))
        XCTAssertEqual(one.map(\.0), [.fuelPercent, .ignition])
        XCTAssertEqual(one.map(\.1), [62.5, 1])
        let off = map.readings(command: 0x88801, payload: Data(#"{"data":{"acc":0}}"#.utf8))
        XCTAssertEqual(off.map(\.1), [0])
        let bars = map.readings(command: 0x88802, payload: Data(#"{"bars":[{"n":3},{"n":5}]}"#.utf8))
        XCTAssertEqual(bars.first?.1 ?? 0, 50, accuracy: 1e-9)
        // Out of range, a string, another command, broken or oversized JSON: nothing.
        XCTAssertTrue(map.readings(command: 0x88801, payload: Data(#"{"data":{"oilLevel":140}}"#.utf8)).isEmpty)
        XCTAssertTrue(map.readings(command: 0x88801, payload: Data(#"{"data":{"oilLevel":"62"}}"#.utf8)).isEmpty)
        XCTAssertTrue(map.readings(command: 0x88803, payload: Data(#"{"data":{"oilLevel":62}}"#.utf8)).isEmpty)
        XCTAssertTrue(map.readings(command: 0x88801, payload: Data("broken".utf8)).isEmpty)
        XCTAssertTrue(map.readings(command: 0x88801,
                                   payload: Data(repeating: 0x20, count: LocalTelemetryLab.jsonLimit + 1)).isEmpty)
    }

    func testNoDashFieldIsConfirmedYet() {
        // Upstream field notes: a 450NK without a T-Box sends no vehicle data; the 450MT awaits a capture.
        XCTAssertTrue(BikeSignalMap.confirmed.isEmpty)
        XCTAssertFalse(BikeSignalMap.confirmed.covers(PxcCmd.periodicNotify))
    }
}
