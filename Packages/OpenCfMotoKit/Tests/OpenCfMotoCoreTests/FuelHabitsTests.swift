// SPDX-License-Identifier: AGPL-3.0-or-later
// The rider's refuel point (half a tank by default) and premium petrol: the profile, the estimate, the alert, the
// verdict, the plan along the route, and what is known of each station.
import Foundation
import XCTest
@testable import OpenCfMotoCore

final class FuelHabitsTests: XCTestCase {
    private static let mPerDegLon = GeoMath.earthRadiusM * .pi / 180

    private func bike(_ point: RefuelPoint = .half, reserve: Int = 16) -> FuelProfile {
        var p = FuelT.mt450(reserve: reserve)
        p.refuelAt = point
        return p
    }

    /// The 450MT `km` after filling up.
    private func after(_ km: Double, _ point: RefuelPoint = .half) -> FuelEstimate {
        RangeEstimator.estimate(profile: bike(point), log: [FuelT.full("a", odo: 100)], odometer: FuelT.odometer(100 + km),
                                stats: .empty, nowMs: FuelT.now)
    }

    private func route(km: Int) -> RefuelRoute {
        let pts = (0 ... km).map { TrackPoint(lat: 0, lon: Double($0) * 1000 / Self.mPerDegLon) }
        return RefuelRoute(Route(points: pts, distanceM: Double(km) * 1000, durationSec: 0, label: "Fast"))
    }

    private func station(_ name: String, km: Double, offM: Double = 100, premium: Bool? = nil) -> Place {
        Place(name: name, lat: offM / GeoMath.metresPerDegree, lon: km * 1000 / Self.mPerDegLon, category: "fuel", hasPremium: premium)
    }

    // MARK: Profile

    func testAProfileSavedBeforeTheHabitsTakesTheManualsReserve() throws {
        func read(_ json: String) throws -> FuelProfile { try JSONDecoder().decode(FuelProfile.self, from: Data(json.utf8)) }
        let old = #"{"catalogId":"cfmoto-450mt","name":"CFMOTO 450MT","preferLearned":true,"reservePct":12,"seedKmPerL":20.5,"seedSource":"catalog","tankL":17.5,"updatedAtMs":1,"v":1}"#
        let p = try read(old)
        XCTAssertEqual(p.reservePct, 16)
        XCTAssertEqual(p.refuelAt, .half)
        XCTAssertEqual(p.grade, .premium)
        XCTAssertEqual(try read(old.replacingOccurrences(of: #""reservePct":12"#, with: #""reservePct":10"#)).reservePct, 10, "the rider chose it")
        XCTAssertEqual(try read(old.replacingOccurrences(of: #""tankL":17.5"#, with: #""tankL":21"#)).reservePct, 12, "another tank")
        XCTAssertEqual(try read(old.replacingOccurrences(of: "cfmoto-450mt", with: "cfmoto-450sr")).reservePct, 12, "nothing known")
        // 12 % chosen now stays.
        var mine = p
        mine.reservePct = 12
        XCTAssertEqual(try JSONDecoder().decode(FuelProfile.self, from: JSONEncoder().encode(mine)), mine)
        // A value from a later version reads as the default, never as a broken profile.
        let later = String(decoding: try JSONEncoder().encode(p), as: UTF8.self).replacingOccurrences(of: #""half""#, with: #""third""#)
        XCTAssertEqual(try read(later).refuelAt, .half)
    }

    func testThePointIsNeverUnderTheReserve() {
        XCTAssertEqual(RefuelPoint.half.fraction(reservePct: 16), 0.5)
        XCTAssertEqual(RefuelPoint.quarter.fraction(reservePct: 30), 0.3)
        XCTAssertEqual(RefuelPoint.reserve.fraction(reservePct: 16), 0.16)
    }

    // MARK: Estimate, alert, verdict

    func testTheEstimateCountsToTheReserveAndToHalf() throws {
        let e = after(50)
        XCTAssertEqual(try XCTUnwrap(e.kmToReserve), 17.5 * 0.84 * 20.5 - 50, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(e.kmToRefuel), 17.5 * 0.5 * 20.5 - 50, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(e.fullRangeToRefuelKm), 179.375, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(e.tankFraction), 1 - 50 / (17.5 * 20.5), accuracy: 1e-9)
        XCTAssertEqual(e.levelSource, .refuel)
        XCTAssertFalse(e.isBelowRefuelPoint)
        let under = after(200)
        XCTAssertEqual(under.kmToRefuel, 0)
        XCTAssertTrue(under.isBelowRefuelPoint)
        XCTAssertFalse(after(200, .quarter).isBelowRefuelPoint)
        XCTAssertFalse(after(200, .reserve).isBelowRefuelPoint)
        XCTAssertFalse(after(320).isBelowRefuelPoint, "on the reserve: the reserve speaks")
    }

    func testTheAlertAnnouncesHalfOnceThenLowThenTheReserve() {
        var latch: FuelAlertLevel?
        var said: [FuelAlertLevel] = []
        for km in stride(from: 0.0, through: 330, by: 5) {
            let e = after(km)
            latch = FuelAlertPolicy.rearmed(latch, estimate: e)
            if let l = FuelAlertPolicy.alertToFire(estimate: e, alerted: latch) {
                said.append(l)
                latch = l
            }
        }
        XCTAssertEqual(said, [.advised, .low, .reserve])
        XCTAssertLessThan(FuelAlertLevel.advised, .low)
        XCTAssertNil(FuelAlertPolicy.level(of: after(200, .reserve)))
        let range = FuelFormat.range(100, units: .metric)
        XCTAssertEqual(DashStrings.fuelToast(.advised, range: range, .es), "Medio tanque: buen momento para cargar")
        XCTAssertEqual(DashStrings.fuelVoice(.advised, range: range, point: .quarter, .es), "Vas en un cuarto de tanque. Buen momento para cargar.")
    }

    func testTheVerdictSaysWhenItGoesUnderHalf() {
        let e = after(0) // 301 km to the reserve, 179 to half
        XCTAssertEqual(FuelVerdictRule.verdict(estimate: e, routeDistanceM: 150_000), .reaches(marginKm: 17.5 * 0.84 * 20.5 - 150))
        XCTAssertEqual(FuelVerdictRule.verdict(estimate: e, routeDistanceM: 185_000), .reaches(marginKm: 17.5 * 0.84 * 20.5 - 185), "6 km under: no stop for that")
        XCTAssertEqual(FuelVerdictRule.verdict(estimate: e, routeDistanceM: 220_000), .reachesUnder(marginKm: 17.5 * 0.84 * 20.5 - 220, point: .half))
        guard case .tight = FuelVerdictRule.verdict(estimate: e, routeDistanceM: 290_000) else { return XCTFail() }
    }

    // MARK: The plan

    func testAdviceOnlyWhenTheDestinationIsWithinReach() throws {
        guard case .notNeeded = RefuelPlanner.need(estimate: after(0), route: route(km: 180)) else { return XCTFail() }
        let n = try XCTUnwrap(RefuelPlanner.need(estimate: after(0), route: route(km: 230)).need)
        XCTAssertTrue(n.advised)
        XCTAssertEqual(n.refuelAtM, 179_375, accuracy: 1e-6)
        XCTAssertEqual(n.window.startM, 119_375, accuracy: 1e-6)
        XCTAssertEqual(n.window.endM, 179_375, accuracy: 1e-6)
        XCTAssertEqual(n.limitM, 230_000, accuracy: 1e-6)
        XCTAssertEqual(n.marginKm, 301.35 - 230, accuracy: 1e-6)
        let far = try XCTUnwrap(RefuelPlanner.need(estimate: after(0), route: route(km: 400)).need)
        XCTAssertFalse(far.advised, "it does not reach: a need")
        XCTAssertEqual(far.window.endM, 179_375, accuracy: 1e-6, "still before half")
        XCTAssertEqual(far.limitM, 301_350, accuracy: 1e-6, "and at the latest before the reserve")
    }

    func testAlreadyUnderHalfTheWindowStartsAtTheRider() throws {
        let n = try XCTUnwrap(RefuelPlanner.need(estimate: after(200), route: route(km: 60)).need)
        XCTAssertTrue(n.advised)
        XCTAssertEqual(n.window, RefuelWindow(startM: 0, endM: 30_000))
        // On the way home with less than half: 8 km ask for nothing.
        guard case .notNeeded = RefuelPlanner.need(estimate: after(200), route: route(km: 8)) else { return XCTFail() }
    }

    func testThePickIsBeforeHalfThenAfterItThenEarly() throws {
        let r = route(km: 400)
        let need = try XCTUnwrap(RefuelPlanner.need(estimate: after(0), route: r).need)
        func pick(_ s: [Place]) -> RefuelNeed { RefuelPlanner.plan(need, route: r, places: s) }
        let inside = pick([station("early", km: 90), station("in", km: 150), station("late", km: 220)])
        XCTAssertEqual(inside.pick?.station.place.name, "in")
        XCTAssertEqual(inside.options.map(\.station.place.name), ["in", "late", "early"])
        XCTAssertFalse(inside.early || inside.late)
        let late = pick([station("early", km: 90), station("late", km: 220), station("later", km: 280)])
        XCTAssertEqual(late.pick?.station.place.name, "late")
        XCTAssertTrue(late.late)
        XCTAssertFalse(late.early)
        let early = pick([station("early", km: 90), station("past the reserve", km: 310)])
        XCTAssertEqual(early.pick?.station.place.name, "early")
        XCTAssertTrue(early.early)
        XCTAssertEqual(early.pick?.lastChance, true)
    }

    func testTheRoadPastHalfIsSearchedBeforeCallingAStationTheLast() throws {
        let r = route(km: 400)
        let need = try XCTUnwrap(RefuelPlanner.need(estimate: after(0), route: r).need)
        let later = RefuelPlanner.laterSearches(need)
        XCTAssertEqual(later.count, 3)
        XCTAssertEqual(later.first?.lowerBound ?? 0, need.window.endM, accuracy: 1e-6)
        XCTAssertEqual(later.last?.upperBound ?? 0, need.limitM, accuracy: 1e-6)
        let s = RefuelPlanner.project([station("in", km: 150)], on: r)
        let partly = RefuelPlanner.rank(s, for: need, knownToM: need.window.endM)
        XCTAssertEqual(partly.first?.lastChance, false)
        XCTAssertEqual(partly.first?.isLastKnown, true)
        XCTAssertEqual(RefuelPlanner.rank(s, for: need, knownToM: need.limitM).first?.lastChance, true)
    }

    // MARK: Premium

    func testPremiumWinsAmongEqualsAndNoPremiumIsLeftForLast() throws {
        let r = route(km: 400)
        let need = try XCTUnwrap(RefuelPlanner.need(estimate: after(0), route: r).need)
        func pick(_ s: [Place], _ g: FuelGrade = .premium) -> String? {
            RefuelPlanner.plan(need, route: r, places: s, grade: g).pick?.station.place.name
        }
        let a = station("sin dato", km: 130), b = station("con extra", km: 150, premium: true), c = station("solo corriente", km: 125, premium: false)
        XCTAssertEqual(pick([a, b, c]), "con extra")
        XCTAssertEqual(pick([a, b, c], .regular), "solo corriente", "the first of the equals")
        XCTAssertEqual(pick([a, c]), "sin dato")
        XCTAssertEqual(pick([c]), "solo corriente", "better than none")
        XCTAssertEqual(pick([a, station("lejos con extra", km: 150, offM: 1400, premium: true)]), "sin dato", "not at the price of a long detour")
        XCTAssertEqual(pick([c, station("más adelante", km: 230)]), "más adelante")
    }

    func testOctaneTags() throws {
        XCTAssertNil(StationGrade.hasPremium(octanes: [:]))
        XCTAssertEqual(StationGrade.hasPremium(octanes: [95: true]), true)
        XCTAssertEqual(StationGrade.hasPremium(octanes: [91: true, 97: true]), true)
        XCTAssertEqual(StationGrade.hasPremium(octanes: [91: true]), false)
        XCTAssertNil(StationGrade.hasPremium(octanes: [95: false]))
        let json = #"{"elements":[{"type":"node","lat":4.1,"lon":-74.1,"tags":{"amenity":"fuel","name":"A","fuel:octane_95":"yes"}},{"type":"node","lat":4.2,"lon":-74.1,"tags":{"amenity":"fuel","name":"B","fuel:octane_91":"yes","fuel:octane_95":"no"}},{"type":"node","lat":4.3,"lon":-74.1,"tags":{"amenity":"fuel","name":"C","fuel:diesel":"yes"}}]}"#
        let places = OverpassClient.parseNearby(try NavJSON.parse(Data(json.utf8)), value: "fuel", lat: 4, lon: -74.1, maxResults: 10)
        XCTAssertEqual(places.map(\.hasPremium), [true, false, nil])
        // A place saved before the field reads as «unknown», and one without it is written as before.
        let old = try JSONDecoder().decode(Place.self, from: Data(#"{"name":"A","lat":1,"lon":2,"category":"fuel","subtitle":""}"#.utf8))
        XCTAssertNil(old.hasPremium)
        XCTAssertFalse(String(decoding: try JSONEncoder().encode(old), as: UTF8.self).contains("hasPremium"))
    }

    func testTheRidersNoteWinsOverTheMap() {
        var m = StationMemory()
        let a = station("A", km: 10, premium: true)
        XCTAssertEqual(m.hasPremium(a), true)
        m.note(a, premium: false, atMs: 1)
        XCTAssertEqual(m.hasPremium(a), false)
        var twice = a
        twice.lat += 40 / GeoMath.metresPerDegree
        XCTAssertEqual(m.hasPremium(twice), false, "the same station mapped twice")
        m.note(twice, premium: true, atMs: 2)
        XCTAssertEqual(m.notes.count, 1)
        XCTAssertEqual(m.annotate([a, station("B", km: 20)]).map(\.hasPremium), [true, nil])
        for i in 0 ..< StationMemory.maxNotes + 5 { m.note(station("S", km: 100 + Double(i)), premium: true, atMs: Int64(10 + i)) }
        XCTAssertEqual(m.notes.count, StationMemory.maxNotes)
        XCTAssertNil(m.notes.values.first { $0.atMs == 2 }, "the oldest go first")
    }

    // MARK: A planned trip

    func testThePlanSaysWhereTheTankGetsToHalf() {
        let stop = PlannedStop(place: Place(name: "Laguna Verde", lat: 4.2, lon: -74.1))
        let p = PlannedRoute(name: "Viaje", stops: [stop], createdAt: 0)
        func line(_ km: Double) -> PlanTimeline {
            let leg = PlanTimeline.Leg(distanceM: km * 1000, durationSec: 0)
            return PlanTimeline(departAt: 0, stops: [.init(id: stop.id, leg: leg, alongM: km * 1000, arriveAt: 0, leaveAt: 0)], arriveAt: 0,
                                distanceM: km * 1000, ridingSec: 0, stayMin: 0, isEstimate: false)
        }
        let full = 301.35, leg = 179.375
        XCTAssertNil(PlanFuelAdvice.check(p, timeline: line(150), point: .half, fullRangeKm: full, legKm: leg))
        let a = PlanFuelAdvice.check(p, timeline: line(250), point: .half, fullRangeKm: full, legKm: leg)
        XCTAssertEqual(a?.atKm ?? 0, leg, accuracy: 1e-6)
        XCTAssertEqual(a?.underKm ?? 0, 250 - leg, accuracy: 1e-6)
        // Leaving with 200 km to the reserve: 78 to half.
        XCTAssertEqual(PlanFuelAdvice.check(p, timeline: line(150), point: .half, fullRangeKm: full, legKm: leg, leavingKm: 200)?.atKm ?? 0,
                       200 - (full - leg), accuracy: 1e-6)
        // Leaving under half.
        XCTAssertEqual(PlanFuelAdvice.check(p, timeline: line(60), point: .half, fullRangeKm: full, legKm: leg, leavingKm: 100)?.atKm, 0)
        XCTAssertNil(PlanFuelAdvice.check(p, timeline: line(250), point: .reserve, fullRangeKm: full, legKm: full))
    }
}
