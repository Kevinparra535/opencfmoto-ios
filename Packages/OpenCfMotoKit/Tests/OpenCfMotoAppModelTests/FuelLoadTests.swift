// SPDX-License-Identifier: AGPL-3.0-or-later
// «Cómo vas», the models: the usual load of the bike and the plan's own, which rules while that plan is ridden; the
// range follows at once, the learned consumption stays the one of riding alone, and no weight reaches the log.
import Foundation
import XCTest
@testable import OpenCfMotoAppModel
@testable import OpenCfMotoCore

@MainActor
final class FuelLoadTests: XCTestCase {
    private let passenger = RideLoad(passenger: true), both = RideLoad(passenger: true, luggage: true)

    private func range(_ env: FuelTestEnv) -> Double { env.fuel.current?.estimate.kmToReserve ?? 0 }

    /// Plans that ask for no road, from home.
    private func plans(_ env: FuelTestEnv) -> PlansModel {
        let plans = env.model.plans
        plans.roadDebounce = 0
        plans.roadQuery = { chain, _ in (DemoPlans.road(chain), true) }
        plans.tableQuery = { DemoPlans.table($0) }
        plans.elevationQuery = { _ in throw HTTPClientError.noNetwork }
        plans.forecastQuery = { _, _ in throw HTTPClientError.noNetwork }
        env.model.navigation.setHome(DemoPlaces.home(language: .es))
        return plans
    }

    func testTheUsualLoadMovesTheRangeAtOnceAndIsKept() async {
        let env = FuelTestEnv()
        env.setUp450MT()
        let alone = range(env)
        XCTAssertGreaterThan(alone, 300)
        env.fuel.setUsualLoad(both, for: env.bike.id)
        XCTAssertEqual(range(env), alone * LoadRule.factor(both), accuracy: 0.001)
        XCTAssertEqual(env.fuel.current?.fullRangeKm(.solo) ?? 0, alone, accuracy: 0.001)
        XCTAssertEqual(env.fuel.current?.lossKm(passenger) ?? 0, alone * 0.08, accuracy: 0.001)
        let again = FuelTestEnv(kv: env.kv, secrets: env.secrets, wall: env.wall)
        XCTAssertEqual(again.fuel.current?.usualLoad, both)
        XCTAssertEqual(range(again), alone * LoadRule.factor(both), accuracy: 0.001)
    }

    func testTheWeightsAreTheSameOnEveryBikeAndKept() async {
        let env = FuelTestEnv()
        env.setUp450MT()
        env.fuel.setUsualLoad(passenger, for: env.bike.id)
        let before = range(env)
        env.fuel.setWeights(RiderWeights(riderKg: 78, passengerKg: 90))
        XCTAssertLessThan(range(env), before)
        XCTAssertEqual(env.fuel.state(for: env.addOtherBike().id).weights.passengerKg, 90)
        XCTAssertEqual(FuelTestEnv(kv: env.kv, secrets: env.secrets, wall: env.wall).fuel.weights.passengerKg, 90)
    }

    func testTheKilometresWithAPassengerBurnMore() async {
        let env = FuelTestEnv()
        env.setUp450MT()
        env.startCountable()
        let full = range(env)
        env.fuel.setUsualLoad(passenger, for: env.bike.id)
        let km = FuelFix.km(env.rideKm(40, everyMs: 5_000))
        XCTAssertEqual(range(env), (full - km / 0.92) * 0.92, accuracy: 0.2)
        env.fuel.setUsualLoad(.solo, for: env.bike.id) // they get off
        XCTAssertEqual(range(env), full - km / 0.92, accuracy: 0.2)
        XCTAssertEqual(env.fuel.state(for: env.bike.id).odometerKm, km, accuracy: 0.1, "the km ridden are the real ones")
    }

    /// 13.5 L for a tank whose 100 km with a passenger count as 108.7: k comes out as if alone.
    func testTheRefuelLearnsTheConsumptionOfRidingAlone() async {
        let env = FuelTestEnv()
        env.setUp450MT()
        env.startCountable()
        env.fuel.setUsualLoad(passenger, for: env.bike.id)
        let km = FuelFix.km(env.rideKm(120, everyMs: 5_000))
        guard case let .logged(e) = env.fuel.logRefuel(RefuelInput(kind: .full, litres: 6.4), for: env.bike.id) else { return XCTFail() }
        XCTAssertEqual(e.extraKm ?? 0, km * (1 / 0.92 - 1), accuracy: 0.05)
        let stats = env.fuel.current?.stats
        XCTAssertEqual(stats?.learnedKmPerL ?? 0, km / 0.92 / 6.4, accuracy: 0.05)
        XCTAssertEqual(stats?.intervals.first?.kmPerL ?? 0, km / 6.4, accuracy: 0.05)
    }

    // MARK: The plan's own

    func testAPlanSaysHowTheRiderGoesThisTime() async {
        let env = FuelTestEnv()
        env.setUp450MT()
        let m = plans(env).new()
        m.add(DemoPlans.cafe(.es))
        let solo = m.reach?.km ?? 0
        XCTAssertEqual(solo, m.reach?.soloKm)
        m.setLoad(passenger: true)
        XCTAssertEqual(m.plan.load, passenger)
        XCTAssertEqual(m.reach?.km ?? 0, solo * 0.92, accuracy: 0.001)
        XCTAssertEqual(m.reach?.soloKm, solo)
        XCTAssertEqual(m.reach?.passengerKm ?? 0, solo * 0.08, accuracy: 0.001)
        XCTAssertEqual(m.reach?.luggageKm ?? 0, solo * 0.07, accuracy: 0.001)
        XCTAssertEqual(range(env), solo, accuracy: 0.001, "the bike goes as always until the plan is ridden")
        let ready = await eventually { m.isMeasured }
        XCTAssertTrue(ready)
        guard case let .enough(spare, _) = m.fuel else { return XCTFail("\(m.fuel)") }
        XCTAssertEqual(spare, solo * 0.92 - 38, accuracy: 0.01)
        m.setLoad(passenger: false)
        XCTAssertNil(m.plan.load, "as almost always: it follows the bike")
        env.fuel.setUsualLoad(both, for: env.bike.id)
        XCTAssertEqual(m.load, both)
        m.setLoad(luggage: false)
        m.save()
        XCTAssertEqual(env.model.plans.store.route(m.id)?.load, passenger)
    }

    func testThePlansLoadRulesOnlyWhileItIsRidden() async {
        let env = FuelTestEnv()
        env.setUp450MT()
        let plans = plans(env), home = DemoPlaces.home(language: .es).point
        plans.hereProvider = { home }
        let m = plans.new()
        m.add(DemoPlans.cafe(.es))
        m.setLoad(passenger: true, luggage: true)
        let ready = await eventually { m.isMeasured }
        XCTAssertTrue(ready)
        m.save()
        let alone = range(env)
        XCTAssertTrue(plans.ride(m))
        XCTAssertEqual(env.fuel.current?.load, both)
        XCTAssertEqual(env.fuel.current?.usualLoad, .solo)
        XCTAssertEqual(range(env), alone * LoadRule.factor(both), accuracy: 0.001)
        // The app comes back in the middle of the trip.
        let again = FuelTestEnv(kv: env.kv, secrets: env.secrets, wall: env.wall)
        XCTAssertEqual(again.model.plans.store.fileURL == plans.store.fileURL, again.fuel.current?.load == both)
        _ = await eventually { env.model.navigation.snapshot.mode.isNavigating }
        env.model.navigation.endNavigation()
        let over = await eventually { plans.ridingID == nil }
        XCTAssertTrue(over)
        XCTAssertEqual(range(env), alone, accuracy: 0.001, "as almost always again")
        env.model.connection.stop()
    }

    // MARK: Privacy

    func testNoWeightReachesTheLog() async {
        let env = FuelTestEnv()
        let all = await FuelTestEnv.captureLog {
            env.setUp450MT()
            env.fuel.setWeights(RiderWeights(riderKg: 137, passengerKg: 149))
            env.fuel.setUsualLoad(both, for: env.bike.id)
            env.startCountable()
            env.rideKm(3)
            await settle()
        }
        XCTAssertTrue(all.contains { $0.contains("usual load") })
        for word in ["137", "149", " kg"] { XCTAssertFalse(all.contains { $0.contains(word) }, "«\(word)» in the log") }
    }
}
