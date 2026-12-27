// SPDX-License-Identifier: AGPL-3.0-or-later
// The rider's petrol habits on the phone: half a tank, extra, what the bike's own range says, and the bike's last level.
import Foundation
import XCTest
@testable import OpenCfMotoAppModel
@testable import OpenCfMotoCore

@MainActor
final class FuelHabitsModelTests: XCTestCase {
    func testA450MTStartsWithHalfATankExtraAndTheManualsReserve() async throws {
        let env = FuelTestEnv()
        env.setUp450MT(habits: true)
        let s = env.fuel.state(for: env.bike.id)
        let p = try XCTUnwrap(s.profile)
        XCTAssertEqual(p.refuelAt, .half)
        XCTAssertEqual(p.grade, .premium)
        XCTAssertEqual(p.reservePct, 16)
        let toHalf = try XCTUnwrap(s.estimate.kmToRefuel), toReserve = try XCTUnwrap(s.estimate.kmValue)
        XCTAssertEqual(toHalf / toReserve, 0.5 / 0.84, accuracy: 0.005)
        env.fuel.setRefuelAt(.quarter, for: env.bike.id)
        XCTAssertEqual(try XCTUnwrap(env.fuel.state(for: env.bike.id).estimate.kmToRefuel) / toReserve, 0.75 / 0.84, accuracy: 0.005)
        env.fuel.setGrade(.regular, for: env.bike.id)
        XCTAssertEqual(env.fuel.state(for: env.bike.id).profile?.grade, .regular)
        // Kept over a relaunch.
        let again = FuelTestEnv(kv: env.kv, secrets: env.secrets, wall: env.wall, seedBike: false)
        XCTAssertEqual(again.fuel.state(for: env.bike.id).profile?.refuelAt, .quarter)
    }

    func testWhatTheBikeShowsCalibratesTheRange() async throws {
        let env = FuelTestEnv()
        env.setUp450MT(habits: true)
        let id = env.bike.id
        env.fuel.lastFixProvider = { nil }
        let seed = env.fuel.state(for: id).estimate.kmPerL
        XCTAssertTrue(env.fuel.logReading(rangeKm: 330, kmPerL: 20, for: id).isLogged)
        let e = env.fuel.state(for: id).estimate
        guard case let .dash(readings) = e.kmPerLSource else { return XCTFail("\(String(describing: e.kmPerLSource))") }
        XCTAssertEqual(readings, 1)
        XCTAssertNotEqual(e.kmPerL, seed)
        XCTAssertEqual(env.fuel.state(for: id).log.filter(\.kind.isRefuel).count, 1, "a reading is not a refuel")
        XCTAssertFalse(env.fuel.logReading(rangeKm: 9_000, for: id).isLogged)
    }

    func testTheBikesLastLevelStaysWhenTheLinkEnds() async throws {
        let env = FuelTestEnv()
        env.setUp450MT(habits: true)
        let id = env.bike.id
        env.startCountable()
        env.advance(60)
        env.fuel.noteBikeFuel(percent: 40)
        env.fuel.noteBikeFuel(percent: nil)
        let e = env.fuel.state(for: id).estimate
        XCTAssertNil(e.bikePercent, "not live any more")
        XCTAssertEqual(e.levelSource, .bikeLink)
        XCTAssertEqual(try XCTUnwrap(e.tankFraction), 0.4, accuracy: 0.01)
        XCTAssertNotNil(env.kv.data(forKey: "fuel_bike_level_v1#\(id)"))
        // A refuel after it wins.
        env.advance(60)
        XCTAssertTrue(env.fuel.logTap(RefuelInput(kind: .full), for: id).isLogged)
        XCTAssertEqual(env.fuel.state(for: id).estimate.levelSource, .refuel)
    }

    func testTheGradeAtAStationIsRemembered() async throws {
        let env = FuelTestEnv()
        env.setUp450MT(habits: true)
        XCTAssertTrue(env.fuel.logLevel(.reserve, for: env.bike.id).isLogged)
        env.fuel.lastFixProvider = { [weak ride = env.ride] in ride?.lastFix }
        env.emit([FuelFix.at(env.nowMs + 1000, north: 0, speed: 20)])
        let flow = env.model.refuelFlow
        flow.isRiding = { true }
        XCTAssertEqual(flow.grade, .premium)
        let place = Place(name: "Estación Norte", lat: FuelFix.baseLat + 0.01, lon: FuelFix.baseLon, category: "fuel")
        env.fuel.noteStation(place, premium: false)
        XCTAssertEqual(env.fuel.stations.hasPremium(place), false)
        env.fuel.noteStation(place, premium: true)
        XCTAssertEqual(env.fuel.stations.hasPremium(place), true, "the last word counts")
        flow.grade = .regular
        flow.send(.refueled(nil))
        XCTAssertEqual(env.fuel.state(for: env.bike.id).log.last?.grade, .regular)
        XCTAssertEqual(flow.grade, .premium, "back to the usual")
        XCTAssertEqual(env.fuel.stations.hasPremium(place), true, "not at a station of the flow: nothing noted")
    }

    func testNothingOfItReachesTheLog() async {
        let env = FuelTestEnv()
        env.setUp450MT(habits: true)
        let place = Place(name: "Estación Norte", lat: 4.61, lon: -74.08, category: "fuel")
        let lines = await FuelTestEnv.captureLog {
            env.fuel.noteStation(place, premium: true)
            _ = env.fuel.logReading(rangeKm: 287, kmPerL: 23.4, for: env.bike.id)
        }
        XCTAssertFalse(lines.isEmpty)
        for l in lines { for secret in ["Norte", "4.61", "74.08", "287", "23.4"] { XCTAssertFalse(l.contains(secret), l) } }
    }
}
