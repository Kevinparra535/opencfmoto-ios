// SPDX-License-Identifier: AGPL-3.0-or-later
// «Cómo vas»: what a passenger and luggage take from the range, the table of weights against consumption, the learned
// consumption that stays the one of riding alone, and the documents of before that still read.
import Foundation
import XCTest
@testable import OpenCfMotoCore

final class LoadProfileTests: XCTestCase {
    private typealias T = FuelT
    private let passenger = RideLoad(passenger: true), luggage = RideLoad(luggage: true)
    private let both = RideLoad(passenger: true, luggage: true)

    // MARK: The rule

    /// A 300 km range of riding alone, as in the design.
    func testTheFiguresOfTheDesign() {
        XCTAssertEqual(RideLoad.all.map { Int((300 * LoadRule.factor($0)).rounded()) }, [300, 276, 279, 257])
    }

    /// Weight of the passenger → what is left of the range; heavier never goes farther, and nothing absurd comes out.
    func testTheTableOfWeights() {
        let table: [(Int, Double, Double)] = [(15, 0.9815, 0.9128), (30, 0.9631, 0.8957), (50, 0.9385, 0.8728), (65, 0.92, 0.8556),
                                              (80, 0.9015, 0.8384), (100, 0.8769, 0.8155), (120, 0.8523, 0.7926), (160, 0.8031, 0.7469)]
        var last = 1.0
        for (kg, alone, loaded) in table {
            let w = RiderWeights(passengerKg: kg)
            XCTAssertEqual(LoadRule.factor(passenger, weights: w), alone, accuracy: 0.0001, "\(kg) kg")
            XCTAssertEqual(LoadRule.factor(both, weights: w), loaded, accuracy: 0.0001, "\(kg) kg and luggage")
            XCTAssertLessThan(LoadRule.factor(passenger, weights: w), last)
            last = LoadRule.factor(passenger, weights: w)
        }
        XCTAssertEqual(LoadRule.factor(luggage, weights: RiderWeights(passengerKg: 160)), 0.93, "nobody behind: their weight says nothing")
        XCTAssertEqual(LoadRule.factor(.solo), 1)
    }

    func testTheRidersOwnWeightMovesOnlyTheStartingFigure() {
        XCTAssertEqual(LoadRule.seedFactor(.usual), 1)
        XCTAssertEqual(LoadRule.seedFactor(RiderWeights(riderKg: 110)), 0.9606, accuracy: 0.0001)
        XCTAssertEqual(LoadRule.seedFactor(RiderWeights(riderKg: 55)), 1.0283, accuracy: 0.0001)
        XCTAssertEqual(LoadRule.factor(passenger, weights: RiderWeights(riderKg: 180)), 0.92)
        // A learned figure was measured with the rider on it.
        let log = [T.full("a", odo: 0, litres: 15), T.full("b", odo: 300, litres: 15), T.full("c", odo: 600, litres: 15)]
        let stats = FuelStats.compute(log: log, seedKmPerL: 20.5, tankL: 17.5)
        XCTAssertEqual(stats.learnedKmPerL, 20)
        let heavy = LoadRule.seedFactor(RiderWeights(riderKg: 110))
        XCTAssertEqual(RangeEstimator.effectiveKmPerL(profile: T.mt450(), stats: stats, seedFactor: heavy).0, 20)
        XCTAssertEqual(RangeEstimator.effectiveKmPerL(profile: T.mt450(), stats: .empty, seedFactor: heavy).0, 20.5 * heavy)
    }

    func testWeightsStayWithinReason() throws {
        XCTAssertEqual(RiderWeights(riderKg: 5, passengerKg: 900), RiderWeights(riderKg: 40, passengerKg: 160))
        let read = try JSONDecoder().decode(RiderWeights.self, from: Data(#"{"riderKg":9000}"#.utf8))
        XCTAssertEqual(read, RiderWeights(riderKg: 180, passengerKg: 65))
        XCTAssertEqual(try JSONDecoder().decode(RideLoad.self, from: Data(#"{"luggage":true}"#.utf8)), luggage)
    }

    // MARK: The tank

    private func odometer(_ km: Double, loaded: [(km: Double, factor: Double)] = []) -> FuelOdometerState {
        var s = T.odometer(km)
        s.extraKm = loaded.reduce(0) { $0 + LoadRule.extraKm($1.km, factor: $1.factor) }
        return s
    }

    private func left(_ log: [RefuelEntry], _ o: FuelOdometerState, factor: Double) -> FuelEstimate {
        RangeEstimator.estimate(profile: T.mt450(), log: log, odometer: o, stats: .empty, nowMs: T.now, loadFactor: factor)
    }

    /// 17.5 L at 20.5 km/L with 12 % aside: 315.7 km alone.
    func testAFullTankLoadedReachesLess() {
        let e = left([T.full("f", odo: 1000)], odometer(1000), factor: 0.92)
        XCTAssertEqual(e.kmToReserve ?? 0, 315.7 * 0.92, accuracy: 1e-6)
        XCTAssertEqual(e.fullRangeToReserveKm ?? 0, 315.7 * 0.92, accuracy: 1e-6)
        XCTAssertEqual(e.kmPerL ?? 0, 20.5 * 0.92, accuracy: 1e-9)
        XCTAssertEqual(e.loadFactor, 0.92)
        XCTAssertEqual(RangeEstimator.fullRangeKm(profile: T.mt450(), stats: .empty, loadFactor: 0.92) ?? 0, 315.7 * 0.92, accuracy: 1e-6)
    }

    /// 92 km with a passenger burn what 100 alone do, whoever goes on from there.
    func testTheRangeFollowsWhoeverGetsOnOrOffInTheMiddleOfATank() {
        let o = odometer(1092, loaded: [(92, 0.92)])
        XCTAssertEqual(o.soloKm, 1100, accuracy: 1e-9)
        let log = [T.full("f", odo: 1000)]
        XCTAssertEqual(left(log, o, factor: 1).kmToReserve ?? 0, 215.7, accuracy: 1e-6)
        XCTAssertEqual(left(log, o, factor: 0.92).kmToReserve ?? 0, 215.7 * 0.92, accuracy: 1e-6)
        XCTAssertEqual(left(log, o, factor: 1).kmSinceLastEntry, 92, "the km ridden are the real ones")
    }

    func testAPartialFillKeepsWhatWasBurntLoaded() {
        var half = T.partial("p", odo: 1092, litres: 5)
        half.extraKm = 8
        let o = odometer(1092, loaded: [(92, 0.92)])
        // 100 km alone: 4.878 L gone, 5 in: brim (17.5) again.
        XCTAssertEqual(left([T.full("f", odo: 1000), half], o, factor: 1).kmToReserve ?? 0, 315.7, accuracy: 1e-6)
    }

    func testTheBikesOwnLevelIsMultipliedToo() {
        let bike = BikeFuelReading(percent: 50, atMs: T.now)
        let e = RangeEstimator.estimate(profile: T.mt450(), log: [], odometer: T.odometer(10), stats: .empty, nowMs: T.now,
                                        bike: bike, loadFactor: 0.8556)
        XCTAssertEqual(e.kmToReserve ?? 0, 0.38 * 17.5 * 20.5 * 0.8556, accuracy: 1e-6)
    }

    // MARK: What the refuels teach

    /// The same bike ridden alone and with a passenger teaches the same consumption.
    func testATankWithAPassengerTeachesTheSameAsOneAlone() {
        var b = T.full("b", odo: 276, litres: 15), c = T.full("c", odo: 576, litres: 15)
        b.extraKm = 24 // 276 km with a passenger = 300 alone
        c.extraKm = 24 // then 300 alone
        let stats = FuelStats.compute(log: [T.full("a", odo: 0, litres: 15), b, c], seedKmPerL: 20.5, tankL: 17.5)
        XCTAssertEqual(stats.learnedIntervalCount, 2)
        XCTAssertEqual(stats.learnedKmPerL ?? 0, 20, accuracy: 1e-9)
        XCTAssertEqual(stats.intervals.map(\.kmPerL), [20, 18.4], "what each tank gave is shown as it was (newest first)")
        XCTAssertEqual(stats.intervals.map(\.soloKm), [300, 300])
    }

    func testTheTripMeterTakesItsShare() {
        var b = T.full("b", odo: 276, litres: 15, trip: 280)
        b.extraKm = 24
        let stats = FuelStats.compute(log: [T.full("a", odo: 0, litres: 15), b], seedKmPerL: 20.5, tankL: 17.5)
        XCTAssertEqual(stats.intervals.first?.distanceSource, .tripMeter)
        XCTAssertEqual(stats.intervals.first?.soloKm ?? 0, 280 + 24 * 280 / 276, accuracy: 1e-9)
    }

    // MARK: The counter and the log

    func testTheCounterCountsTheLoad() {
        var o = FuelOdometer(state: FuelOdometerState())
        o.loadFactor = 0.92
        o.raiseTotalUnmarked(to: 92)
        XCTAssertEqual(o.state.totalKm, 92)
        XCTAssertEqual(o.state.extraKm, 8, accuracy: 1e-9)
        o.loadFactor = 1
        o.raiseTotalUnmarked(to: 192)
        XCTAssertEqual(o.state.extraKm, 8, accuracy: 1e-9, "alone adds nothing")
        // Lost and raised to the log: the load of the log comes back with it.
        var lost = FuelOdometer(state: FuelOdometerState())
        lost.raiseTotal(to: 92, extraKm: 8, gapAtMs: T.now)
        XCTAssertEqual(lost.state.soloKm, 100)
    }

    func testALateRefuelSitsWhereItWas() {
        var log = RefuelLog()
        log.add(RefuelInput(kind: .full, litres: 10), nowMs: T.now, odometerKm: 100, unseen: false, id: "a")
        XCTAssertNil(log.entries[0].extraKm, "alone: the document is the one of before")
        // 46 km ago, all of them with a passenger.
        let e = log.add(RefuelInput(kind: .full, litres: 10, lateKm: 46), nowMs: T.now, odometerKm: 292, unseen: false,
                        extraKm: 12, loadFactor: 0.92, id: "b")
        XCTAssertEqual(e.odometerKm, 246)
        XCTAssertEqual(e.extraKm ?? 0, 8, accuracy: 1e-9)
    }

    func testDocumentsOfBeforeStillRead() throws {
        let odometer = try JSONDecoder().decode(FuelOdometerState.self, from: Data(#"{"v":1,"totalKm":812.5}"#.utf8))
        XCTAssertEqual(odometer.extraKm, 0)
        XCTAssertEqual(odometer.soloKm, 812.5)
        let entry = try JSONDecoder().decode(RefuelEntry.self, from: Data(#"{"id":"a","atMs":1,"kind":"full","odometerKm":10}"#.utf8))
        XCTAssertNil(entry.extraKm)
        var s = FuelOdometerState()
        s.totalKm = 92
        s.extraKm = 8
        XCTAssertEqual(try JSONDecoder().decode(FuelOdometerState.self, from: JSONEncoder().encode(s)), s)
    }

    // MARK: Kept on the phone

    func testTheUsualLoadGoesWithTheBikeAndTheWeightsWithTheRider() {
        let kv = InMemoryKeyValueStore()
        let store = FuelStore(store: kv)
        store.setUsualLoad(both, bikeId: "b1")
        store.setWeights(RiderWeights(riderKg: 90, passengerKg: 60))
        XCTAssertEqual(store.usualLoad(bikeId: "b1"), both)
        XCTAssertEqual(store.usualLoad(bikeId: "b2"), .solo)
        XCTAssertEqual(FuelStore(store: kv).weights(), RiderWeights(riderKg: 90, passengerKg: 60))
        store.removeAll(bikeId: "b1")
        XCTAssertEqual(kv.allKeys(), [FuelStore.weightsKey])
        store.setWeights(.usual)
        XCTAssertEqual(kv.allKeys(), [])
        XCTAssertFalse(FuelStore.Keys.all.contains(FuelStore.weightsKey))
    }
}
