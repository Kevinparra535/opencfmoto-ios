// SPDX-License-Identifier: AGPL-3.0-or-later
import XCTest
@testable import OpenCfMotoCore

final class GroupFuelPlanTests: XCTestCase {
    private func station(_ km: Double, off: Double = 0) -> RouteStation {
        RouteStation(place: Place(name: "Estación \(Int(km))", lat: 4.5 + km / 200, lon: -73.9, category: "fuel"), alongM: km * 1000, offRouteM: off)
    }
    private func inPlan(_ km: Double, ours: Bool = false) -> GroupFuelPlan.Planned { .init(id: UUID(), station: station(km), isOurs: ours) }
    private func make(_ range: Double, _ length: Double, planned: [GroupFuelPlan.Planned] = [], at kms: [Double]) -> GroupFuelPlan.Result? {
        GroupFuelPlan.make(rangeKm: range, lengthM: length * 1000, planned: planned, stations: kms.map { station($0) })
    }
    private func plan(_ r: GroupFuelPlan.Result?, file: StaticString = #filePath, line: UInt = #line) throws -> GroupFuelPlan {
        guard case let .plan(p)? = r else { XCTFail("no plan: \(String(describing: r))", file: file, line: line); throw CancellationError() }
        return p
    }

    /// The Sunday of the design: 340 km, a bike of 200 km, a station in the plan and the same one on the way down.
    func testTheSundayOfTheDesign() throws {
        let own = inPlan(80)
        let p = try plan(make(200, 340, planned: [own], at: [20, 81, 129, 206, 282]))
        XCTAssertEqual(p.refuels.map { ($0.alongM / 1000).rounded() }, [80, 206])
        XCTAssertEqual(p.refuels.map { $0.leftKm.rounded() }, [120, 74])
        XCTAssertEqual(p.refuels.map(\.planned), [own.id, nil])
        XCTAssertEqual(p.missing.count, 1)
        XCTAssertEqual(p.lastLegKm, 134, accuracy: 0.01)
        XCTAssertEqual(p.leastLeftKm, 66, accuracy: 0.01)
    }

    func testAShortTripNeedsNobodyToStop() throws {
        let p = try plan(make(200, 140, at: [30, 70, 100]))
        XCTAssertTrue(p.refuels.isEmpty)
        XCTAssertEqual(p.leastLeftKm, 60, accuracy: 0.01)
        XCTAssertTrue(GroupFuelPlan.isEnough(planned: [], lengthM: 140_000, rangeKm: 200))
        XCTAssertFalse(GroupFuelPlan.isEnough(planned: [], lengthM: 141_000, rangeKm: 200))
        XCTAssertTrue(GroupFuelPlan.isEnough(planned: [inPlan(130)], lengthM: 260_000, rangeKm: 200))
        XCTAssertFalse(GroupFuelPlan.isEnough(planned: [inPlan(130, ours: true)], lengthM: 260_000, rangeKm: 200), "what the app added may change")
    }

    func testTheFewestStopsAndThenTheMostLeft() throws {
        let p = try plan(make(300, 400, at: [50, 120, 180, 210, 290, 350]))
        XCTAssertEqual(p.refuels.map { $0.alongM / 1000 }, [210], "one stop, nearest to the middle")
        // Two in the same place for the tank: the one by the road.
        let near = GroupFuelPlan.make(rangeKm: 300, lengthM: 400_000, planned: [], stations: [station(200, off: 1_200), station(200, off: 20)])
        XCTAssertEqual(try plan(near).refuels.first?.place.name, "Estación 200")
        XCTAssertEqual(try plan(near).refuels.first?.legKm ?? 0, 200.02, accuracy: 0.001)
    }

    func testTheMarginGivesWayOnlyWhereThereIsNoStation() throws {
        // 200 km of range wants 60 left; the only station leaves 45: half the margin will do.
        XCTAssertEqual(try plan(make(200, 300, at: [155])).leastLeftKm, 45, accuracy: 0.01)
        // And with 5 left it still gets there.
        XCTAssertEqual(try plan(make(200, 390, at: [195])).leastLeftKm, 5, accuracy: 0.01)
        // A small tank keeps a share of its range, not 60 km.
        XCTAssertEqual(GroupFuelPlan.marginKm(100), 30)
        XCTAssertEqual(GroupFuelPlan.marginKm(400), 60)
    }

    func testAStretchWithoutAStationIsSaidWithItsLength() {
        guard case let .gap(g)? = make(200, 500, at: [40, 90, 304, 400]) else { return XCTFail("it reaches") }
        XCTAssertEqual(g.km, 214, accuracy: 0.01)
        XCTAssertEqual(g.fromM, 90_000)
        XCTAssertEqual(g.toM, 304_000)
        guard case let .gap(none)? = make(200, 500, at: []) else { return XCTFail("it reaches") }
        XCTAssertEqual(none.km, 500, accuracy: 0.01)
        // The longest of several.
        guard case let .gap(worst)? = make(100, 700, planned: [inPlan(150)], at: [450, 600]) else { return XCTFail("it reaches") }
        XCTAssertEqual(worst.km, 300, accuracy: 0.01)
    }

    func testStationsFarFromTheRoadDoNotCount() {
        let far = GroupFuelPlan.make(rangeKm: 200, lengthM: 300_000, planned: [], stations: [station(150, off: 1_600)])
        guard case .gap? = far else { return XCTFail("a station 1.6 km away is not on the way") }
    }

    func testWhatTheRiderPutInThePlanStays() throws {
        // Too soon and one more than needed: theirs.
        let a = inPlan(20), b = inPlan(60)
        let p = try plan(make(300, 280, planned: [a, b], at: [140]))
        XCTAssertEqual(p.refuels.compactMap(\.planned), [a.id, b.id])
        XCTAssertTrue(p.missing.isEmpty)
    }

    func testWhatTheAppAddedStaysUntilTheGroupChanges() throws {
        // Once in the plan the road moves a little: the choice does not jump to the next station.
        let ours = inPlan(152.4, ours: true)
        let same = try plan(make(260, 301, planned: [ours], at: [149, 156]))
        XCTAssertEqual(same.refuels.map(\.planned), [ours.id])
        // With a slower bike one more stop is needed.
        let slow = try plan(make(140, 301, planned: [ours], at: [75, 149, 156, 228]))
        XCTAssertEqual(slow.refuels.count, 3)
        // And without it none.
        let fast = try plan(make(500, 301, planned: [ours], at: [149, 156]))
        XCTAssertTrue(fast.refuels.isEmpty)
    }

    func testNothingToWorkWith() {
        XCTAssertNil(make(0, 300, at: [100]))
        XCTAssertNil(make(.nan, 300, at: [100]))
        XCTAssertNil(make(200, 0, at: [100]))
        XCTAssertFalse(GroupFuelPlan.isEnough(planned: [], lengthM: 10, rangeKm: .infinity))
    }

    /// Invented groups on invented roads: nobody ever arrives with less than nothing, the legs add up, no stop is
    /// needless, and when it says it does not reach there is a stretch longer than the range.
    func testInventedGroupsOnInventedRoads() throws {
        var seed: UInt64 = 42
        func next(_ n: Int) -> Int { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return Int((seed >> 33) % UInt64(n)) }
        var plans = 0, gaps = 0
        for _ in 0 ..< 400 {
            let length = Double(60 + next(2_400)), ranges = (0 ... next(6)).map { _ in Double(60 + next(500)) }, range = ranges.min()!
            let kms = (0 ..< next(60)).map { _ in Double(1 + next(Int(length) - 1)) }.sorted()
            let own = (0 ..< next(3)).map { _ in inPlan(Double(1 + next(Int(length) - 1))) }
            switch try XCTUnwrap(make(range, length, planned: own, at: kms)) {
            case let .plan(p):
                plans += 1
                XCTAssertGreaterThanOrEqual(p.leastLeftKm, -1e-6)
                XCTAssertEqual(p.refuels.reduce(p.lastLegKm) { $0 + $1.legKm }, length, accuracy: 1e-6)
                XCTAssertEqual(p.refuels.map(\.alongM), p.refuels.map(\.alongM).sorted())
                XCTAssertEqual(p.refuels.filter { $0.planned != nil }.count, own.count)
                // Two added stops one after the other are never closer than what one alone would do.
                let marks = [0] + p.refuels.map { $0.alongM / 1000 } + [length]
                for (i, r) in p.refuels.enumerated() where r.planned == nil {
                    XCTAssertGreaterThan(marks[i + 2] - marks[i], range - GroupFuelPlan.marginKm(range) - 1e-6, "a stop nobody needs")
                }
            case let .gap(g):
                gaps += 1
                XCTAssertGreaterThan(g.km, range)
                XCTAssertFalse(kms.contains { km in
                    km * 1000 > g.fromM + 1 && km * 1000 < g.toM - 1 && !own.contains { abs($0.station.alongM - km * 1000) < 1_000 }
                }, "there is a station in it")
            }
        }
        XCTAssertGreaterThan(plans, 50)
        XCTAssertGreaterThan(gaps, 50)
    }

    func testAThousandStationsAreQuick() throws {
        let kms = (1 ..< 1_500).map { Double($0) * 2 }
        let t = Date()
        let p = try plan(make(250, 3_000, at: kms))
        XCTAssertLessThan(Date().timeIntervalSince(t), 2)
        XCTAssertEqual(p.refuels.count, Int((3_000 / 190.0).rounded(.up)) - 1)
        XCTAssertGreaterThanOrEqual(p.leastLeftKm, 60)
    }

    func testTheHourAtEachStation() {
        let home = GeoPoint(lat: 4.6, lon: -74.0)
        func stop(_ lat: Double, _ stay: Int) -> PlannedStop { PlannedStop(place: Place(name: "", lat: lat, lon: -74.0), stayMin: stay) }
        let p = PlannedRoute(stops: [stop(4.9, 30), stop(5.2, 60)], roundTrip: true, createdAt: 0)
        let legs = [(40, 40), (60, 60), (100, 90)].map { RouteLeg(distanceM: Double($0.0) * 1000, durationSec: Double($0.1) * 60) }
        let r = Route(points: [home, p.stops[0].place.point, p.stops[1].place.point, home].map { TrackPoint(lat: $0.lat, lon: $0.lon) },
                      distanceM: 200_000, durationSec: 190 * 60, legs: legs)
        let t = PlanTimeline.build(p, from: home, route: r, departAt: 0)!
        XCTAssertEqual(t.clock(at: 20_000) / 60, 20, accuracy: 0.01)
        XCTAssertEqual(t.clock(at: 40_000) / 60, 70, accuracy: 0.01, "after the stop")
        XCTAssertEqual(t.clock(at: 70_000) / 60, 100, accuracy: 0.01)
        XCTAssertEqual(t.clock(at: 150_000) / 60, 40 + 30 + 60 + 60 + 45, accuracy: 0.01)
        XCTAssertEqual(t.clock(at: 200_000), t.arriveAt, accuracy: 0.01)
    }
}

final class StationPassesTests: XCTestCase {
    /// Up 50 km and down by the same road: a station on it is passed twice, one at the top once.
    func testAStationOnARoadRiddenUpAndDownIsThereTwice() {
        let up = (0 ... 100).map { TrackPoint(lat: 4.5 + Double($0) * 0.0045, lon: -74.0) }
        let length = GeoMath.pathLength(up) * 2
        let road = RefuelRoute(Route(points: up + up.dropLast().reversed(), distanceM: length, durationSec: 7_200))
        func place(_ k: Int, _ dLon: Double = 0) -> Place { Place(name: "", lat: 4.5 + Double(k) * 0.0045, lon: -74.0 + dLon, category: "fuel") }
        let middle = RefuelPlanner.passes([place(20, 0.002)], on: road)
        XCTAssertEqual(middle.count, 2)
        XCTAssertEqual(middle.map(\.alongM).reduce(0, +), length, accuracy: 5)
        XCTAssertEqual(middle[0].alongM, length * 0.1, accuracy: 5)
        XCTAssertEqual(middle[0].offRouteM, 222, accuracy: 3)
        XCTAssertEqual(RefuelPlanner.passes([place(99)], on: road).count, 1, "round the top it is still the same pass")
        XCTAssertEqual(RefuelPlanner.passes([place(50, 0.02)], on: road).count, 0, "2 km away")
        XCTAssertEqual(RefuelPlanner.passes([Place(name: "", lat: .nan, lon: 0)], on: road).count, 0)
        XCTAssertEqual(RefuelPlanner.passes([place(1)], on: RefuelRoute(Route(points: [], distanceM: 0, durationSec: 0))).count, 0)
    }

    func testManyStationsOnALongRoadAreQuick() {
        let pts = (0 ..< 20_000).map { TrackPoint(lat: 1 + Double($0) * 0.0005, lon: -74 + sin(Double($0) / 50) * 0.01) }
        let road = RefuelRoute(Route(points: pts, distanceM: GeoMath.pathLength(pts), durationSec: 90_000))
        let all = (0 ..< 400).map { Place(name: "\($0)", lat: 1 + Double($0) * 0.025, lon: -74, category: "fuel") }
        let t = Date()
        XCTAssertEqual(RefuelPlanner.passes(all, on: road).count, 400)
        XCTAssertLessThan(Date().timeIntervalSince(t), 5)
    }
}
