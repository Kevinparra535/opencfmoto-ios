// SPDX-License-Identifier: AGPL-3.0-or-later
// «La moto marca 210 km»: the dash's own range as the level, how optimistic it is, and the consumption it teaches.
import Foundation
import XCTest
@testable import OpenCfMotoCore

final class DashCalibrationTests: XCTestCase {
    private func reading(_ id: String, odo: Double, _ range: Double, avg: Double? = nil, load: Double? = nil,
                         unseen: Bool = false, at: Int64 = FuelT.now) -> RefuelEntry {
        RefuelEntry(id: id, atMs: at, kind: .reading, odometerKm: odo, unseenSincePrev: unseen ? true : nil,
                    shownRangeKm: range, shownKmPerL: avg, loadFactor: load)
    }

    private func compute(_ log: [RefuelEntry]) -> DashCalibration { DashCalibration.compute(log: log, seedKmPerL: 20, tankL: 17.5) }

    private func estimate(_ log: [RefuelEntry], odo: Double, load: Double = 1) -> FuelEstimate {
        var p = FuelT.mt450(reserve: 16)
        p.seedKmPerL = 20
        return RangeEstimator.estimate(profile: p, log: log, odometer: FuelT.odometer(odo),
                                       stats: FuelStats.compute(log: log, seedKmPerL: 20, tankL: 17.5), nowMs: FuelT.now, loadFactor: load)
    }

    func testAReadingAloneIsTheLevel() throws {
        // The first thing the rider ever says: no refuel logged. 200 km to empty, the 16 % reserve (56 km) off.
        let e = estimate([reading("a", odo: 1000, 200)], odo: 1030)
        XCTAssertEqual(try XCTUnwrap(e.kmToReserve), 200 - 30 - 56, accuracy: 1e-9)
        XCTAssertEqual(e.levelSource, .dashRange)
        XCTAssertEqual(e.kmPerLSource, .seed)
        XCTAssertTrue(e.isTrustworthy)
        // More than the tank gives by the app's figure: a full tank, never more.
        XCTAssertEqual(try XCTUnwrap(estimate([reading("a", odo: 1000, 900)], odo: 1000).kmToReserve), 17.5 * 0.84 * 20, accuracy: 1e-9)
    }

    func testTheRatioComesFromTheKmBetweenReadings() {
        // 80 km ridden while the dash took 100 off: it promises too much.
        let log = [reading("a", odo: 1000, 250), reading("b", odo: 1080, 150)]
        let c = compute(log)
        XCTAssertEqual(c.ratio, 0.8, accuracy: 1e-9)
        XCTAssertEqual(c.pairs, 1)
        // 150 shown are 120, less the reserve.
        XCTAssertEqual(estimate(log, odo: 1080).kmToReserve ?? 0, 120 - 56, accuracy: 1e-9)
    }

    func testPairsNeedDistanceTheSameTankAndNoGap() {
        XCTAssertEqual(compute([reading("a", odo: 0, 250), reading("b", odo: 20, 200)]).pairs, 0, "too close")
        // The short hop adds up with the next one.
        let sum = compute([reading("a", odo: 0, 250), reading("b", odo: 20, 200), reading("c", odo: 60, 190)])
        XCTAssertEqual(sum.pairs, 1)
        XCTAssertEqual(sum.ratio, 1, accuracy: 1e-9)
        XCTAssertEqual(compute([reading("a", odo: 0, 100), FuelT.full("f", odo: 40), reading("b", odo: 80, 20)]).pairs, 0, "another tank")
        XCTAssertEqual(compute([reading("a", odo: 0, 250), reading("b", odo: 80, 150, unseen: true)]).pairs, 0, "km nobody saw")
        XCTAssertEqual(compute([reading("a", odo: 0, 250), reading("b", odo: 80, 245)]).pairs, 0, "the dash moved nothing")
        XCTAssertEqual(compute([reading("a", odo: 0, 300), reading("b", odo: 40, 100)]).ratio, 0.6, "held")
        XCTAssertEqual(compute([]), .none)
    }

    func testTheConsumptionFromTheAverageOrFromAFullTank() throws {
        let avg = compute([reading("a", odo: 0, 250, avg: 21)])
        XCTAssertEqual(try XCTUnwrap(avg.kmPerL), 21, accuracy: 1e-9)
        XCTAssertEqual(avg.readings, 1)
        // Full at 1000, 100 km later the dash shows 236: 336 km a tank.
        let full = compute([FuelT.full("f", odo: 1000), reading("a", odo: 1100, 236)])
        XCTAssertEqual(try XCTUnwrap(full.kmPerL), 336 / 17.5, accuracy: 1e-9)
        XCTAssertNil(compute([reading("a", odo: 0, 236)]).kmPerL, "how full it was is unknown")
        XCTAssertNil(compute([FuelT.full("f", odo: 0), FuelT.partial("p", odo: 60, litres: 3), reading("a", odo: 100, 236)]).kmPerL)
        XCTAssertEqual(try XCTUnwrap(compute([reading("a", odo: 0, 250, avg: 35)]).kmPerL), 23, accuracy: 1e-9, "15 % over the start at most")
        // With a passenger the average is of that ride.
        XCTAssertEqual(try XCTUnwrap(compute([reading("a", odo: 0, 250, avg: 18.4, load: 0.92)]).kmPerL), 20, accuracy: 1e-9)
    }

    func testThePumpWinsOverTheDash() {
        let p = FuelT.mt450()
        let dash = [reading("a", odo: 0, 250, avg: 22)]
        let s = FuelStats.compute(log: dash, seedKmPerL: 20.5, tankL: 17.5)
        XCTAssertEqual(RangeEstimator.effectiveKmPerL(profile: p, stats: s).1, .dash(readings: 1))
        let log = dash + [FuelT.full("1", odo: 10), FuelT.full("2", odo: 210, litres: 10)]
        let t = FuelStats.compute(log: log, seedKmPerL: 20.5, tankL: 17.5)
        XCTAssertEqual(RangeEstimator.effectiveKmPerL(profile: p, stats: t).1, .learned(intervals: 1))
        XCTAssertEqual(RangeEstimator.effectiveKmPerL(profile: FuelT.mt450(preferLearned: false), stats: t).1, .seed)
    }

    func testAReadingBetweenRefuelsIsNoRefuel() {
        let log = [FuelT.full("1", odo: 0), reading("r", odo: 90, 200), FuelT.full("2", odo: 200, litres: 10)]
        let s = FuelStats.compute(log: log, seedKmPerL: 20.5, tankL: 17.5)
        XCTAssertEqual(s.learnedKmPerL ?? 0, 20, accuracy: 1e-9)
        XCTAssertEqual(s.intervals.count, 1)
    }

    func testTheInputRules() {
        XCTAssertEqual(RefuelInput(kind: .reading).invalidField(), .shownRange)
        XCTAssertNil(RefuelInput(kind: .reading, shownRangeKm: 0).invalidField())
        XCTAssertEqual(RefuelInput(kind: .reading, shownRangeKm: 1600).invalidField(), .shownRange)
        XCTAssertEqual(RefuelInput(kind: .reading, shownRangeKm: 200, shownKmPerL: 3).invalidField(), .shownAverage)
        XCTAssertEqual(RefuelInput(kind: .reading, litres: 5, shownRangeKm: 200).invalidField(), .litres)
        var log = RefuelLog()
        let e = log.add(RefuelInput(kind: .reading, shownRangeKm: 200, grade: .premium), nowMs: 1, odometerKm: 10, unseen: false, loadFactor: 0.92)
        XCTAssertEqual(e.loadFactor, 0.92)
        XCTAssertNil(e.grade)
        XCTAssertTrue(e.isAnchor)
        let f = log.add(RefuelInput(kind: .full, litres: 10, shownRangeKm: 310, grade: .premium), nowMs: 2, odometerKm: 20, unseen: false)
        XCTAssertEqual(f.shownRangeKm, 310)
        XCTAssertNil(f.loadFactor)
        XCTAssertEqual(f.grade, .premium)
        // Entries written before these fields still read.
        let old = #"{"v":1,"entries":[{"id":"a","atMs":1,"kind":"full","odometerKm":5}]}"#
        XCTAssertEqual(try JSONDecoder().decode(RefuelLog.self, from: Data(old.utf8)).entries.first?.grade, nil)
    }

    func testTheBikesLastLevelGoesOnAsAnAnchor() throws {
        let p = FuelT.mt450()
        let log = [FuelT.full("1", odo: 0, at: FuelT.now - 10_000)]
        let own = BikeLevelAnchor(percent: 60, atMs: FuelT.now - 5_000, odometerKm: 100, extraKm: 0)
        func at(_ km: Double, _ log: [RefuelEntry], _ b: BikeLevelAnchor?) -> FuelEstimate {
            RangeEstimator.estimate(profile: p, log: log, odometer: FuelT.odometer(km), stats: .empty, nowMs: FuelT.now, bikeAnchor: b)
        }
        let e = at(130, log, own)
        XCTAssertEqual(try XCTUnwrap(e.kmToReserve), (0.6 - 0.12) * 17.5 * 20.5 - 30, accuracy: 1e-9)
        XCTAssertEqual(e.levelSource, .bikeLink)
        XCTAssertNil(e.bikePercent, "not live")
        XCTAssertEqual(at(130, [], own).kmToReserve ?? 0, e.kmToReserve ?? 1, accuracy: 1e-9, "no refuel needed")
        // A partial after it adds up; a full tank after it wins.
        let more = log + [FuelT.partial("p", odo: 130, litres: 3, at: FuelT.now - 1_000)]
        XCTAssertEqual(at(130, more, own).kmToReserve ?? 0, (e.kmToReserve ?? 0) + 3 * 20.5, accuracy: 1e-9)
        XCTAssertEqual(at(130, log + [FuelT.full("2", odo: 130)], own).levelSource, .refuel)
        XCTAssertEqual(at(130, log, BikeLevelAnchor(percent: .nan, atMs: FuelT.now, odometerKm: 0, extraKm: 0)).levelSource, .refuel)
    }
}
