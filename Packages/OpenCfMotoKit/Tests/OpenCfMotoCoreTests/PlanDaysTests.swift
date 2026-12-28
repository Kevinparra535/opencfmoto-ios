// SPDX-License-Identifier: AGPL-3.0-or-later
// A plan of several days (docs/spec/rutas.md): a night ends a day, each day leaves at its own hour, the router is asked
// day by day, where the day should end and which town is best, and what counts as today's stage.
import Foundation
import XCTest
@testable import OpenCfMotoCore

final class PlanDaysTests: XCTestCase {
    private let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "America/Bogota")!
        return c
    }()
    private let home = Place(name: "Casa", lat: 4, lon: -74)

    private func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> TimeInterval {
        calendar.date(from: DateComponents(year: 2027, month: 1, day: day, hour: hour, minute: minute))!.timeIntervalSince1970
    }

    private func place(_ name: String, _ km: Double, _ category: String = "") -> Place {
        Place(name: name, lat: 4, lon: -74 + km / 110.8, category: category)
    }

    /// Straight east: the road's km are the ground's.
    private func road(_ chain: [GeoPoint], kmh: Double = 50) -> Route {
        var points: [TrackPoint] = [], legs: [RouteLeg] = []
        for (a, b) in zip(chain, chain.dropFirst()) {
            for k in (points.isEmpty ? 0 : 1) ... 50 {
                points.append(TrackPoint(lat: a.lat + (b.lat - a.lat) * Double(k) / 50, lon: a.lon + (b.lon - a.lon) * Double(k) / 50))
            }
            let d = GeoMath.haversineM(a, b)
            legs.append(RouteLeg(distanceM: d, durationSec: d / (kmh / 3.6)))
        }
        return Route(points: points, distanceM: legs.reduce(0) { $0 + $1.distanceM }, durationSec: legs.reduce(0) { $0 + $1.durationSec },
                     label: "Fast", legs: legs)
    }

    private func plan(_ stops: [PlannedStop], roundTrip: Bool = false, departAt: TimeInterval? = nil) -> PlannedRoute {
        PlannedRoute(name: "p", start: .place(home), departAt: departAt, stops: stops, roundTrip: roundTrip, isDraft: false, createdAt: 0)
    }

    private func timeline(_ p: PlannedRoute, departAt: TimeInterval, resumes: (day: Int, at: TimeInterval)? = nil) -> PlanTimeline {
        PlanTimeline.build(p, from: home.point, route: road(p.chain(from: home.point)), departAt: departAt, calendar: calendar, resumes: resumes)!
    }

    // MARK: Days

    func testANightEndsADay() {
        let a = PlannedStop(place: place("A", 50)), n = PlannedStop(place: place("N", 200), kind: .sleep), b = PlannedStop(place: place("B", 300))
        XCTAssertEqual(plan([a, b]).days, [0 ..< 2])
        XCTAssertEqual(plan([a, n, b]).days, [0 ..< 2, 2 ..< 3])
        XCTAssertEqual(plan([a, n]).days, [0 ..< 2], "the trip ends there")
        XCTAssertEqual(plan([a, n], roundTrip: true).days, [0 ..< 2, 2 ..< 2], "the last day is only the way back")
        XCTAssertEqual(plan([]).days, [0 ..< 0])
        XCTAssertEqual(plan([a, n, b]).day(ofStop: 1), 0)
        XCTAssertEqual(plan([a, n, b]).day(ofStop: 2), 1)
    }

    func testEachDayLeavesAtItsHour() {
        let p = plan([PlannedStop(place: place("A", 50), stayMin: 60), PlannedStop(place: place("N", 200), kind: .sleep, leaveMin: 9 * 60 + 30),
                      PlannedStop(place: place("F", 250), kind: .fuel, stayMin: 10), PlannedStop(place: place("B", 300))])
        let t = timeline(p, departAt: at(9, 7))
        XCTAssertEqual(t.days.count, 2)
        XCTAssertEqual(t.days[0].arriveAt, at(9, 12), accuracy: 60, "4 h on the road and one at A")
        XCTAssertEqual(t.stops[1].leaveAt, at(10, 9, 30), accuracy: 1)
        XCTAssertEqual(t.days[1].departAt, at(10, 9, 30), accuracy: 1)
        XCTAssertEqual(t.arriveAt, at(10, 11, 40), accuracy: 60)
        XCTAssertEqual(t.days.map(\.refuels), [0, 1])
        XCTAssertEqual(t.days[0].distanceM, 200_000, accuracy: 500)
        XCTAssertEqual(t.days[1].fromM, 200_000, accuracy: 500)
        XCTAssertEqual(t.days[1].ridingSec, 2 * 3600, accuracy: 60)
        XCTAssertEqual(t.stayMin, 70, "a night is not a stay")
        XCTAssertEqual(t.ridingSec(at: 100_000), 2 * 3600, accuracy: 60)
        XCTAssertEqual(t.alongM(ridingSec: 2 * 3600), 100_000, accuracy: 500)
    }

    func testANightHasRest() {
        let morning = { PlanTimeline.morning(after: $0, leaveMin: 8 * 60, calendar: self.calendar) }
        XCTAssertEqual(morning(at(9, 18)), at(10, 8))
        XCTAssertEqual(morning(at(10, 1)), at(10, 8), "after midnight, the same morning")
        XCTAssertEqual(morning(at(10, 6)), at(11, 8), "two hours are not a night")
    }

    func testADayThatEndsAfterDark() {
        let p = plan([PlannedStop(place: place("A", 200))])
        XCTAssertFalse(timeline(p, departAt: at(9, 7)).days[0].endsDark)
        XCTAssertTrue(timeline(p, departAt: at(9, 16)).days[0].endsDark, "20:00 near the equator")
    }

    func testTheRouterIsAskedDayByDay() {
        let many = (1 ... 8).map { PlannedStop(place: place("\($0)", Double($0) * 10)) }
        let one = plan(many, roundTrip: true).roadKey(from: home.point)
        XCTAssertEqual(one.pieces, [one], "eight stops and the way back still fit in a request")
        var p = plan(many, roundTrip: true)
        p.stops[3].kind = .sleep
        let key = p.roadKey(from: home.point)
        XCTAssertNotEqual(key, one)
        XCTAssertEqual(key.days.map(\.chain.count), [5, 6])
        XCTAssertEqual(key.days[0].chain.last, key.days[1].chain.first)
        XCTAssertEqual(key.pieces, key.days)
        // A night taken away can leave a day with more than fit: it is still measured, in pieces.
        let full = plan((1 ... 14).map { PlannedStop(place: place("\($0)", Double($0) * 10)) }).roadKey(from: home.point)
        XCTAssertEqual(full.pieces.map(\.chain.count), [10, 6])
        XCTAssertEqual(full.pieces[0].chain.last, full.pieces[1].chain.first)
    }

    func testRoadsJoined() throws {
        let a = road([place("", 0).point, place("", 10).point]), b = road([place("", 10).point, place("", 30).point, place("", 40).point])
        let all = try XCTUnwrap(Route.joined([a, b]))
        XCTAssertEqual(all.ends, [50, 150])
        XCTAssertEqual(all.route.points.count, 151)
        XCTAssertEqual(all.route.legs?.count, 3)
        XCTAssertEqual(all.route.distanceM, a.distanceM + b.distanceM, accuracy: 0.1)
        XCTAssertNil(Route.joined([a, Route(points: b.points, distanceM: 1, durationSec: 1, label: "Direct")]))
        let uses = RouteRoadUse.sum([RouteRoadUse(motorway: .metres(5), toll: .absent, unpaved: .present), RouteRoadUse(motorway: .metres(7), toll: .absent)])
        XCTAssertEqual(uses, RouteRoadUse(motorway: .metres(12), toll: .absent, unpaved: .present, ferry: nil))
    }

    // MARK: Changes

    func testADayHoldsSoManyStops() {
        var p = plan((1 ... 8).map { PlannedStop(place: place("\($0)", Double($0) * 10)) })
        XCTAssertTrue(p.isFull)
        XCTAssertFalse(p.add(place("x", 95)))
        XCTAssertTrue(p.add(place("cama", 55, "hotel"), kind: .sleep, at: 5), "a night cuts the day in two")
        XCTAssertEqual(p.days.map(\.count), [6, 3])
        XCTAssertFalse(p.isFull)
        XCTAssertTrue(p.add(place("x", 95)))
    }

    func testTheTripOfEachDay() throws {
        let a = PlannedStop(place: place("A", 50)), n = PlannedStop(place: place("N", 200), kind: .sleep), b = PlannedStop(place: place("B", 300))
        let p = plan([a, n, b], roundTrip: true)
        let one = try XCTUnwrap(p.trip(day: 0, from: home)), two = try XCTUnwrap(p.trip(day: 1, from: home))
        XCTAssertEqual([one.stops.map(\.name), [one.destination.name], one.planned.map(\.place.name)], [["A"], ["N"], ["A", "N"]])
        XCTAssertEqual([two.stops.map(\.name), [two.destination.name]], [["B"], ["Casa"]])
        XCTAssertEqual(p.start(ofDay: 1, from: home).name, "N")
        XCTAssertNil(p.trip(day: 2, from: home))
        let back = try XCTUnwrap(plan([a, n], roundTrip: true).trip(day: 1, from: home))
        XCTAssertTrue(back.stops.isEmpty)
        XCTAssertEqual(back.destination.name, "Casa")
    }

    func testTheNextStageIsTodays() {
        var p = plan([PlannedStop(place: place("N", 200), kind: .sleep, leaveMin: 9 * 60), PlannedStop(place: place("B", 300))], departAt: at(9, 7))
        func today(_ t: TimeInterval) -> UUID? { PlannedRouteList.today([p], now: Date(timeIntervalSince1970: t), calendar: calendar)?.id }
        XCTAssertEqual(today(at(9, 6)), p.id)
        XCTAssertNil(today(at(9, 14)), "its hour is long past and it never left")
        p.daysDone = 1
        XCTAssertEqual(p.nextDeparture(calendar: calendar), at(10, 9))
        XCTAssertNil(today(at(9, 20)), "the first day is done; the second is tomorrow's")
        XCTAssertEqual(today(at(10, 15)), p.id)
        XCTAssertEqual(today(at(12, 8)), p.id, "two nights more there")
        XCTAssertNil(today(at(20, 8)))
        // Leaving two days late moves the rest of the trip.
        p.anchor(day: 1, now: at(12, 10), calendar: calendar)
        XCTAssertEqual(p.nextDeparture(calendar: calendar), at(12, 9))
        let t = timeline(p, departAt: p.departAt!, resumes: (1, at(12, 10)))
        XCTAssertEqual(t.days[1].departAt, at(12, 10), "not before now")
    }

    func testTheStoreCountsDays() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = PlannedRouteStore(directory: dir)
        let p = plan([PlannedStop(place: place("N", 200), kind: .sleep), PlannedStop(place: place("B", 300))], departAt: at(9, 7))
        store.save(p)
        store.startRiding(p.id, at: at(9, 7), day: 0, calendar: calendar)
        store.endRiding(arrived: true, at: at(9, 12))
        XCTAssertEqual(store.route(p.id)?.daysDone, 1)
        XCTAssertEqual(store.route(p.id)?.timesRidden, 0)
        XCTAssertEqual(store.route(p.id)?.departAt, at(9, 7))
        store.startRiding(p.id, at: at(11, 9), day: 1, calendar: calendar)
        XCTAssertEqual(store.route(p.id)?.departAt, at(10, 7), "a day late")
        XCTAssertEqual(PlannedRouteStore(directory: dir).ridingNow?.day, 1)
        store.endRiding(arrived: false, at: at(11, 10))
        XCTAssertEqual(store.route(p.id)?.daysDone, 1, "given up: that day is still to ride")
        store.startRiding(p.id, at: at(11, 11), day: 1, calendar: calendar)
        store.endRiding(arrived: true, at: at(11, 13))
        let done = try XCTUnwrap(store.route(p.id))
        XCTAssertEqual([done.daysDone, done.timesRidden], [0, 1])
        XCTAssertNil(done.departAt)
    }

    func testFuelOfTheDaysAhead() {
        let p = plan([PlannedStop(place: place("N", 200), kind: .sleep), PlannedStop(place: place("B", 300))])
        let t = timeline(p, departAt: at(9, 7))
        XCTAssertEqual(PlanFuelCheck.check(p, timeline: t, fullRangeKm: 250), .shortOfEnd(afterKm: 250, missingKm: t.distanceM / 1000 - 250))
        guard case let .enough(spare, _) = PlanFuelCheck.check(p, timeline: t, fullRangeKm: 250, leavingKm: 150, from: 1) else { return XCTFail() }
        XCTAssertEqual(spare, 50, accuracy: 0.5, "the first day is behind")
    }

    // MARK: Where to sleep

    func testWhereADayShouldEnd() throws {
        let p = plan([PlannedStop(place: place("A", 100)), PlannedStop(place: place("B", 500))])
        let t = timeline(p, departAt: at(9, 7)) // 10 h
        XCTAssertNil(PlanNights.spot(p, timeline: t, day: 0, hours: 10))
        let spot = try XCTUnwrap(PlanNights.spot(p, timeline: t, day: 0, hours: 5))
        XCTAssertEqual(spot.targetM, 500_000 / 3, accuracy: 2_000, "three days: two would be exactly at the limit")
        XCTAssertEqual(spot.index, 1)
        XCTAssertTrue(spot.windowM.contains(spot.targetM))
        XCTAssertLessThanOrEqual(t.ridingSec(at: spot.windowM.upperBound), 5 * 3600 * PlanNights.slack + 1)
        let next = try XCTUnwrap(PlanNights.spot(p, timeline: t, day: 0, fromM: 200_000, hours: 5))
        XCTAssertEqual(next.targetM, 350_000, accuracy: 2_000)
        XCTAssertNil(PlanNights.spot(p, timeline: t, day: 0, fromM: 300_000, hours: 5), "what is left fits in a day")
    }

    func testTheBestPlaceToSleep() throws {
        var stop = PlannedStop(place: place("Pueblo de la foto", 180, "village"), kind: .photo)
        var p = plan([PlannedStop(place: place("A", 100)), PlannedStop(place: place("B", 500))])
        let t = timeline(p, departAt: at(9, 7)), r = RefuelRoute(road(p.chain(from: home.point)))
        let spot = try XCTUnwrap(PlanNights.spot(p, timeline: t, day: 0, hours: 5))
        func off(_ name: String, _ km: Double, _ category: String, north: Double = 0) -> Place {
            Place(name: name, lat: 4 + north / 110.6, lon: -74 + km / 110.8, category: category)
        }
        let towns = [off("Caserío", 166, "village"), off("Valle Dorado", 180, "town"), off("Lejos", 167, "town", north: 30), off("Tarde", 400, "city")]
        let beds = (0 ..< 3).map { off("Hotel \($0)", 180 + Double($0) / 10, "hotel") }
        let best = PlanNights.ranked((towns, beds), plan: p, timeline: t, road: r, spot: spot, fromM: 0)
        XCTAssertEqual(best.first?.place.name, "Valle Dorado", "beds count more than a few minutes")
        XCTAssertEqual(best.first?.lodgings, 3)
        XCTAssertEqual(best.first?.ridingSec ?? 0, 180 / 50 * 3600, accuracy: 120)
        XCTAssertFalse(best.contains { ["Lejos", "Tarde"].contains($0.place.name) })
        XCTAssertEqual(best.filter { !$0.isTown }.count, 3)
        // Without lodgings on the map, the nearest town.
        XCTAssertEqual(PlanNights.ranked((towns, []), plan: p, timeline: t, road: r, spot: spot, fromM: 0).first?.place.name, "Valle Dorado")
        // A town the rider goes through anyway.
        stop.stayMin = 20
        p.stops.insert(stop, at: 1)
        let own = PlanNights.ranked((towns, beds), plan: p, timeline: timeline(p, departAt: at(9, 7)), road: RefuelRoute(road(p.chain(from: home.point))),
                                    spot: spot, fromM: 0)
        XCTAssertEqual(own.first?.stop, stop.id)
    }

    func testWhatTheMapIsAsked() throws {
        let line = [TrackPoint(lat: 4.123456, lon: -74.654321), TrackPoint(lat: 4.2, lon: -74.7)]
        let q = try XCTUnwrap(OverpassClient.nightsQuery(line: line))
        XCTAssertTrue(q.contains("(around:6000,4.123,-74.654,4.2,-74.7)"), q)
        XCTAssertFalse(q.contains("4.1234"), "never the exact point")
        XCTAssertNil(OverpassClient.nightsQuery(line: []))
        let json = """
        {"elements":[{"type":"node","lat":4.1,"lon":-74.6,"tags":{"place":"town","name":"Valle Dorado"}},
        {"type":"way","center":{"lat":4.2,"lon":-74.7},"tags":{"tourism":"hotel","name":"Hotel El Portal"}},
        {"type":"node","lat":4.1,"lon":-74.6,"tags":{"tourism":"hostel"}},{"type":"node","lat":4.1,"lon":-74.6,"tags":{"place":"hamlet","name":"x"}}]}
        """
        let found = OverpassClient.parseNights(try NavJSON.parse(Data(json.utf8)))
        XCTAssertEqual(found.towns.map(\.name), ["Valle Dorado"])
        XCTAssertEqual(found.lodgings.map(\.name), ["Hotel El Portal"])
    }

    func testAPlanFromBeforeReads() throws {
        let old = #"{"id":"6B1D3C1E-0000-4000-8000-000000000001","stops":[{"id":"6B1D3C1E-0000-4000-8000-000000000002","kind":"sleep","note":"","stayMin":600,"place":{"name":"N","lat":4,"lon":-73,"category":"","subtitle":""}}]}"#
        let p = try JSONDecoder().decode(PlannedRoute.self, from: Data(old.utf8))
        XCTAssertEqual(p.stops[0].leavesAtMin, 8 * 60)
        XCTAssertEqual([p.daysDone, Int(p.hoursADay)], [0, 5])
        var q = p
        q.dayHours = 6.5
        q.stops[0].leaveMin = 400
        XCTAssertEqual(try JSONDecoder().decode(PlannedRoute.self, from: JSONEncoder().encode(q)), q)
    }
}
