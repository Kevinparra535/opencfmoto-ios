// SPDX-License-Identifier: AGPL-3.0-or-later
// «Mis rutas» core (docs/spec/rutas.md): the plan and what it means for the navigation, its hours, the fuel check,
// the best order of the stops, the list and today's trip, ideas, GPX import and the store. Places are made up.

import XCTest
@testable import OpenCfMotoCore

final class PlanCoreTests: XCTestCase {
    static let home = Place(name: "Casa", lat: 4.60, lon: -74.10, category: "home")
    static let cafe = Place(name: "Café La Curva", lat: 4.80, lon: -74.10, category: "cafe")
    static let station = Place(name: "Estación Norte", lat: 5.00, lon: -74.10, category: "fuel")
    static let lookout = Place(name: "Mirador del Alto", lat: 5.20, lon: -74.10, category: "viewpoint")
    static let lagoon = Place(name: "Laguna Verde", lat: 5.40, lon: -74.10)

    static var bogota: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "America/Bogota")!
        return c
    }()
    /// Friday 2026-05-15 18:30 in Bogotá.
    static let friday = Date(timeIntervalSince1970: 1_778_887_800)

    static func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> TimeInterval {
        bogota.date(from: DateComponents(year: 2026, month: 5, day: day, hour: hour, minute: minute))!.timeIntervalSince1970
    }

    static func plan(_ places: [Place], roundTrip: Bool = true, draft: Bool = false) -> PlannedRoute {
        var p = PlannedRoute(name: "Domingo de páramo", start: .home, roundTrip: roundTrip, isDraft: draft, createdAt: 1_000)
        for x in places { p.add(x) }
        return p
    }

    // MARK: The plan

    func testAddGuessesTheKindAndItsStay() {
        let p = Self.plan([Self.cafe, Self.station, Self.lookout, Self.lagoon])
        XCTAssertEqual(p.stops.map(\.kind), [.food, .fuel, .photo, .other])
        XCTAssertEqual(p.stops.map(\.stayMin), [45, 10, 15, 20])
        XCTAssertNil(PlannedStop.kind(forCategory: "parking"), "a car park is not a rest")
    }

    func testAnIdeasStayIsNotForFuelOrSleep() {
        var p = PlanIdea.expedition.plan(now: Self.friday, calendar: Self.bogota)
        p.add(Self.lookout)
        p.add(Self.station)
        p.add(Self.lagoon, kind: .sleep)
        XCTAssertEqual(p.stops.map(\.stayMin), [60, 10, 600])
    }

    func testAPlanHoldsEightStopsAndNoRepeatInARow() {
        var p = Self.plan([Self.cafe])
        XCTAssertFalse(p.add(Self.cafe), "the same place twice in a row is a slip")
        for k in 0 ..< 7 { XCTAssertTrue(p.add(Place(name: "P\(k)", lat: 5 + 0.1 * Double(k), lon: -74))) }
        XCTAssertTrue(p.isFull)
        XCTAssertFalse(p.add(Self.lagoon))
        XCTAssertFalse(p.add(Place(name: "x", lat: .nan, lon: 0)))
        XCTAssertEqual(p.stops.count, 8)
    }

    func testTheTripOfAOneWayAndOfARoundTrip() throws {
        let round = try XCTUnwrap(Self.plan([Self.cafe, Self.lagoon]).trip(from: Self.home))
        XCTAssertEqual(round.stops, [Self.cafe, Self.lagoon])
        XCTAssertEqual(round.destination, Self.home)
        let one = try XCTUnwrap(Self.plan([Self.cafe, Self.lagoon], roundTrip: false).trip(from: Self.home))
        XCTAssertEqual(one.stops, [Self.cafe])
        XCTAssertEqual(one.destination, Self.lagoon)
        XCTAssertNil(Self.plan([]).trip(from: Self.home))
    }

    func testMoveAndDuplicate() {
        var p = Self.plan([Self.cafe, Self.station, Self.lookout])
        p.stops[0].note = "La arepa"
        p.move(from: 0, to: 2)
        XCTAssertEqual(p.stops.map(\.place), [Self.station, Self.lookout, Self.cafe])
        p.move(from: 2, to: -3)
        XCTAssertEqual(p.stops.map(\.place), [Self.cafe, Self.station, Self.lookout])
        p.move(from: 9, to: 0)
        XCTAssertEqual(p.stops.count, 3)
        p.departAt = 5
        p.timesRidden = 4
        let d = p.duplicate(name: "Otra", now: 9_000)
        XCTAssertNotEqual(d.id, p.id)
        XCTAssertTrue(Set(d.stops.map(\.id)).isDisjoint(with: p.stops.map(\.id)))
        XCTAssertEqual(d.stops.map(\.note), ["La arepa", "", ""])
        XCTAssertNil(d.departAt)
        XCTAssertEqual(d.timesRidden, 0)
    }

    func testTheRoadIsMeasuredAgainOnlyWhenItChanges() {
        var p = Self.plan([Self.cafe, Self.lagoon])
        let k = p.roadKey(from: Self.home.point)
        p.stops[0].note = "x"; p.stops[0].stayMin = 90; p.name = "y"; p.departAt = 1
        XCTAssertEqual(p.roadKey(from: Self.home.point), k)
        p.roundTrip = false
        XCTAssertNotEqual(p.roadKey(from: Self.home.point), k)
    }

    func testStayStepsGoUpAndDownTheSameWay() {
        var m = 0, up = [0]
        while m < 300 { m = PlannedStop.step(m, up: true); up.append(m) }
        XCTAssertEqual(Array(up.prefix(12)), [0, 5, 10, 15, 20, 25, 30, 45, 60, 75, 90, 105])
        var down = [m]
        while m > 0 { m = PlannedStop.step(m, up: false); down.append(m) }
        XCTAssertEqual(down.reversed(), up)
        XCTAssertEqual(PlannedStop.step(37, up: true), 45)
        XCTAssertEqual(PlannedStop.step(37, up: false), 30)
        XCTAssertEqual(PlannedStop.step(PlannedStop.maxStayMin, up: true), PlannedStop.maxStayMin)
    }

    // MARK: The hours

    /// Points every ~1.1 km through `chain`.
    static func road(_ chain: [GeoPoint], legs: [RouteLeg]?, secPerKm: Double = 60) -> Route {
        var pts = [TrackPoint(lat: chain[0].lat, lon: chain[0].lon)]
        for (a, b) in zip(chain, chain.dropFirst()) {
            let n = max(1, Int(GeoMath.haversineM(a, b) / 1_100))
            for k in 1 ... n {
                let t = Double(k) / Double(n)
                pts.append(TrackPoint(lat: a.lat + (b.lat - a.lat) * t, lon: a.lon + (b.lon - a.lon) * t))
            }
        }
        let d = legs.map { $0.reduce(0) { $0 + $1.distanceM } } ?? GeoMath.pathLength(pts)
        return Route(points: pts, distanceM: d, durationSec: legs.map { $0.reduce(0) { $0 + $1.durationSec } } ?? d / 1000 * secPerKm, legs: legs)
    }

    func testTheHoursOfTheDesignsSundayTrip() throws {
        var p = Self.plan([Self.cafe, Self.station, Self.lookout, Self.lagoon])
        for (i, m) in [30, 10, 20, 60].enumerated() { p.stops[i].stayMin = m }
        let legs = [(38.0, 41.0), (42, 45), (63, 68), (133, 144), (64, 69)].map { RouteLeg(distanceM: $0.0 * 1000, durationSec: $0.1 * 60) }
        let t = try XCTUnwrap(PlanTimeline.build(p, from: Self.home.point, route: Self.road(p.chain(from: Self.home.point), legs: legs),
                                                 departAt: Self.at(17, 7)))
        XCTAssertEqual(t.stops.map(\.arriveAt), [Self.at(17, 7, 41), Self.at(17, 8, 56), Self.at(17, 10, 14), Self.at(17, 12, 58)])
        XCTAssertEqual(t.stops.map(\.leaveAt), [Self.at(17, 8, 11), Self.at(17, 9, 6), Self.at(17, 10, 34), Self.at(17, 13, 58)])
        XCTAssertEqual(t.arriveAt, Self.at(17, 15, 7))
        XCTAssertEqual(t.distanceM, 340_000)
        XCTAssertEqual(t.ridingSec, 367 * 60)
        XCTAssertEqual(t.stayMin, 120)
        XCTAssertFalse(t.isEstimate)
        // Refuelling at 80 km with 300 km to the reserve: 260 km left to ride.
        XCTAssertEqual(PlanFuelCheck.check(p, timeline: t, fullRangeKm: 300), .enough(spareKm: 40, refuels: 1))
        XCTAssertEqual(PlanFuelCheck.check(p, timeline: t, fullRangeKm: 70), .shortOfStation(stop: 1, missingKm: 10))
        XCTAssertEqual(PlanFuelCheck.check(p, timeline: t, fullRangeKm: 200), .shortOfEnd(afterKm: 280, missingKm: 60))
        XCTAssertEqual(PlanFuelCheck.check(p, timeline: t, fullRangeKm: nil), .unknown)
    }

    func testOneWayTheLastStayDoesNotCount() throws {
        let p = Self.plan([Self.cafe, Self.lagoon], roundTrip: false)
        let t = try XCTUnwrap(PlanTimeline.build(p, from: Self.home.point, route: nil, departAt: 0))
        XCTAssertNil(t.returnLeg)
        XCTAssertEqual(t.arriveAt, t.stops[1].arriveAt)
        XCTAssertEqual(t.stops[1].leaveAt, t.stops[1].arriveAt)
        XCTAssertEqual(t.stayMin, 45)
        XCTAssertTrue(t.isEstimate, "no road: straight lines")
        XCTAssertNil(PlanTimeline.build(Self.plan([]), from: Self.home.point, route: nil, departAt: 0))
    }

    func testARoadWithoutLegsIsSharedByLengthInRidingOrderOutAndBack() throws {
        // Out and back on the same road: every stop is passed twice, and counts on the way out.
        let p = Self.plan([Self.cafe, Self.lagoon])
        let r = Self.road(p.chain(from: Self.home.point), legs: nil)
        let t = try XCTUnwrap(PlanTimeline.build(p, from: Self.home.point, route: r, departAt: 0))
        XCTAssertFalse(t.isEstimate)
        XCTAssertEqual(t.stops[0].leg.distanceM, r.distanceM / 8, accuracy: 1_200)
        XCTAssertEqual(t.stops[1].leg.distanceM, r.distanceM * 3 / 8, accuracy: 1_200)
        XCTAssertEqual(try XCTUnwrap(t.returnLeg).distanceM, r.distanceM / 2, accuracy: 1_200)
        XCTAssertEqual(t.distanceM, r.distanceM, accuracy: 1)
    }

    func testAStraightLineFallbackIsAnEstimate() throws {
        let p = Self.plan([Self.cafe])
        let r = RouteOrchestrator.beeline(through: p.chain(from: Self.home.point)).withLabel("Direct")
        XCTAssertTrue(try XCTUnwrap(PlanTimeline.build(p, from: Self.home.point, route: r, departAt: 0)).isEstimate)
        XCTAssertTrue(PlanOutline(r).isEstimate)
    }

    // MARK: Best order

    private func brute(_ m: TravelMatrix, roundTrip: Bool) -> Double {
        let n = m.count - 1
        var best = Double.infinity
        func go(_ left: [Int], _ order: [Int]) {
            if left.isEmpty { best = min(best, StopOrder.seconds(roundTrip ? order : order + [n - 1], m, roundTrip: roundTrip)); return }
            for k in left { go(left.filter { $0 != k }, order + [k]) }
        }
        go(Array(0 ..< (roundTrip ? n : n - 1)), [])
        return best
    }

    func testTheBestOrderIsTheBestOfAllOfThem() {
        var seed: UInt64 = 7
        func rnd() -> Double { seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407; return Double(seed >> 40) / Double(1 << 24) }
        for n in 1 ... 6 {
            for round in [true, false] {
                for _ in 0 ..< 12 {
                    let s = (0 ... n).map { i in (0 ... n).map { i == $0 ? 0 : 600 + rnd() * 9_000 } }
                    let m = TravelMatrix(seconds: s, metres: s)
                    let order = StopOrder.best(m, roundTrip: round)
                    XCTAssertEqual(order.sorted(), Array(0 ..< n))
                    if !round { XCTAssertEqual(order.last, n - 1, "the end stays the end") }
                    let mine = StopOrder.seconds(order, m, roundTrip: round), best = brute(m, roundTrip: round)
                    // Within the noise it may keep the rider's own order or its reverse.
                    XCTAssertLessThan(mine - best, StopOrder.worthSec)
                }
            }
        }
    }

    func testEightStopsAreSolvedAndAZigzagIsUntangled() {
        let line = (1 ... 8).map { GeoPoint(lat: 4.6 + 0.1 * Double($0), lon: -74.1) }
        let zigzag = [0, 7, 1, 6, 2, 5, 3, 4].map { line[$0] }
        let m = TravelMatrix.straightLines([Self.home.point] + zigzag)
        // Out and back along one line, every order that goes out and comes back once costs the same: only the length counts.
        let order = StopOrder.best(m, roundTrip: true)
        XCTAssertEqual(StopOrder.metres(order, m, roundTrip: true), 2 * PlanTimeline.estimate(Self.home.point, line[7]).distanceM, accuracy: 10)
        let one = StopOrder.best(m, roundTrip: false)
        XCTAssertEqual(one.last, 7)
        XCTAssertLessThan(StopOrder.seconds(one, m, roundTrip: false), StopOrder.seconds(Array(0 ..< 8), m, roundTrip: false))
    }

    func testANoiseSizedSavingKeepsTheRidersOrder() {
        let m = TravelMatrix(seconds: [[0, 100, 90], [100, 0, 100], [100, 100, 0]], metres: [[0, 1, 1], [1, 0, 1], [1, 1, 0]])
        XCTAssertEqual(StopOrder.best(m, roundTrip: true), [0, 1])
        var bad = m
        bad.seconds[0][1] = .nan
        XCTAssertEqual(StopOrder.best(bad, roundTrip: true), [0, 1])
    }

    func testTheOsrmTableIsAskedAndRead() async throws {
        let pts = [GeoPoint(lat: 4.5, lon: -74.25), GeoPoint(lat: 5.5, lon: -73.75)]
        let http = NavFakeHTTPClient { _ in
            .navOK(Data(#"{"code":"Ok","durations":[[0,60.5],[61,0]],"distances":[[0,1000],[1010.2,0]]}"#.utf8))
        }
        let m = try await OsrmTable(http: http).matrix(pts)
        XCTAssertEqual(http.requests.first?.url.absoluteString,
                       "https://router.project-osrm.org/table/v1/driving/-74.25,4.5;-73.75,5.5?annotations=duration,distance")
        XCTAssertEqual(m, TravelMatrix(seconds: [[0, 60.5], [61, 0]], metres: [[0, 1000], [1010.2, 0]]))
        for bad in [#"{"code":"NoTable"}"#, #"{"code":"Ok","durations":[[0,null],[61,0]],"distances":[[0,1],[1,0]]}"#,
                    #"{"code":"Ok","durations":[[0,1]],"distances":[[0,1]]}"#, #"{"code":"Ok","durations":[[0,1],[1,0]]}"#] {
            XCTAssertThrowsError(try OsrmTable.parse(Data(bad.utf8), count: 2), bad)
        }
    }

    // MARK: The list and today

    func testDraftsThenDatesThenTheLatest() {
        func p(_ name: String, draft: Bool = false, depart: TimeInterval? = nil, updated: TimeInterval) -> PlannedRoute {
            PlannedRoute(name: name, departAt: depart, isDraft: draft, createdAt: 0, updatedAt: updated)
        }
        let list = [p("vieja", updated: 5), p("domingo", depart: Self.at(17, 7), updated: 1), p("nueva", updated: 9),
                    p("borrador", draft: true, updated: 2), p("ayer", depart: Self.at(14, 7), updated: 7), p("sábado", depart: Self.at(16, 6), updated: 1)]
        XCTAssertEqual(PlannedRouteList.sorted(list, now: Self.friday, calendar: Self.bogota).map(\.name),
                       ["borrador", "sábado", "domingo", "nueva", "ayer", "vieja"])
    }

    func testTodaysTrip() {
        var a = Self.plan([Self.cafe]); a.departAt = Self.at(17, 7)
        var b = Self.plan([Self.lagoon]); b.departAt = Self.at(17, 15)
        var c = Self.plan([Self.lagoon], draft: true); c.departAt = Self.at(17, 7)
        func today(_ t: TimeInterval) -> UUID? {
            PlannedRouteList.today([a, b, c], now: Date(timeIntervalSince1970: t), calendar: Self.bogota)?.id
        }
        XCTAssertNil(today(Self.at(16, 23, 59)))
        XCTAssertEqual(today(Self.at(17, 0, 5)), a.id)
        XCTAssertEqual(today(Self.at(17, 8, 30)), a.id, "late, still today's")
        XCTAssertEqual(today(Self.at(17, 11, 30)), b.id)
        XCTAssertNil(today(Self.at(17, 19, 30)))
    }

    func testIdeasLeaveThePreferencesReady() {
        let sunday = PlanIdea.sunday.plan(now: Self.friday, calendar: Self.bogota)
        XCTAssertEqual(sunday.departAt, Self.at(17, 7))
        XCTAssertTrue(sunday.roundTrip && sunday.avoidHighways && sunday.isDraft && sunday.stops.isEmpty)
        XCTAssertEqual(PlanIdea.weekend.plan(now: Self.friday, calendar: Self.bogota).departAt, Self.at(16, 7))
        let long = PlanIdea.longTrip.plan(now: Self.friday, calendar: Self.bogota)
        XCTAssertFalse(long.roundTrip || long.avoidHighways)
        XCTAssertNil(long.departAt)
        // On Sunday at 8 the next one is a week away.
        XCTAssertEqual(PlanIdea.sunday.plan(now: Date(timeIntervalSince1970: Self.at(17, 8)), calendar: Self.bogota).departAt, Self.at(24, 7))
    }

    // MARK: GPX

    static let names = PlanImport.Names(start: "Salida", end: "Llegada", point: { "Punto \($0)" })

    private func line(_ from: Double, _ to: Double, _ n: Int) -> [TrackPoint] {
        (0 ... n).map { TrackPoint(lat: from + (to - from) * Double($0) / Double(n), lon: -74.1) }
    }

    func testAGpxWithNamedPointsBecomesItsStopsInRidingOrder() throws {
        let t = GpxTrack(name: "  Vuelta al páramo ", points: line(4.6, 5.4, 200), waypoints: [
            TrackPoint(lat: 5.2, lon: -74.101, name: "Mirador del Alto"), TrackPoint(lat: 4.8, lon: -74.099, name: "Café La Curva"),
            TrackPoint(lat: 5.0, lon: -73.9, name: "Lejos de la vía")])
        let (p, dropped) = try XCTUnwrap(PlanImport.plan(t, names: Self.names, now: 1))
        XCTAssertEqual(p.name, "Vuelta al páramo")
        XCTAssertEqual(p.stops.map(\.place.name), ["Café La Curva", "Mirador del Alto", "Llegada"])
        XCTAssertFalse(p.roundTrip)
        XCTAssertEqual(dropped, 0)
        guard case let .place(start) = p.start else { return XCTFail("starts where the track does") }
        XCTAssertEqual(start.name, "Salida")
    }

    func testALoopWithoutNamesKeepsItsShape() throws {
        let t = GpxTrack(name: "", points: line(4.6, 5.4, 200) + line(5.4, 4.6, 200).dropFirst())
        let (p, _) = try XCTUnwrap(PlanImport.plan(t, names: Self.names, now: 1))
        XCTAssertTrue(p.roundTrip)
        XCTAssertEqual(p.stops.map(\.place.name), ["Punto 1", "Punto 2", "Punto 3", "Punto 4"])
        XCTAssertEqual(p.stops[1].place.lat, 4.6 + 1.6 * 0.4, accuracy: 0.02)
        XCTAssertNil(p.title.flatMap { $0 == "" ? $0 : nil })
    }

    func testAShortListOfRoutePointsIsThePlanAndTooManyAreThinned() throws {
        let few = GpxTrack(name: "r", points: line(4.6, 5.4, 4))
        XCTAssertEqual(try XCTUnwrap(PlanImport.plan(few, names: Self.names, now: 1)).plan.stops.count, 4)
        let many = GpxTrack(name: "r", points: line(4.6, 5.4, 300),
                            waypoints: (1 ... 20).map { TrackPoint(lat: 4.6 + 0.038 * Double($0), lon: -74.1, name: "W\($0)") })
        let (p, dropped) = try XCTUnwrap(PlanImport.plan(many, names: Self.names, now: 1))
        XCTAssertEqual(p.stops.count, 8)
        XCTAssertEqual(dropped, 13)
        XCTAssertEqual(p.stops.first?.place.name, "W1")
        XCTAssertEqual(p.stops.last?.place.name, "Llegada")
        XCTAssertNil(PlanImport.plan(GpxTrack(name: "x", points: [TrackPoint(lat: 4, lon: -74)]), names: Self.names, now: 1))
        XCTAssertNil(PlanImport.plan(GpxTrack(name: "x", points: []), names: Self.names, now: 1))
        let marks = GpxTrack(name: "m", points: [], waypoints: [TrackPoint(lat: 4.6, lon: -74.1, name: "A"), TrackPoint(lat: 4.8, lon: -74.1, name: "B"), TrackPoint(lat: 5, lon: -74.1, name: "C")])
        XCTAssertEqual(try XCTUnwrap(PlanImport.plan(marks, names: Self.names, now: 1)).plan.stops.map(\.place.name), ["B", "C"])
    }

    // MARK: The store

    private func directory() -> URL {
        let d = FileManager.default.temporaryDirectory.appendingPathComponent("plans-\(UUID().uuidString)", isDirectory: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: d) }
        return d
    }

    func testTheStoreKeepsEverythingAcrossALaunch() {
        let dir = directory()
        var p = Self.plan([Self.cafe, Self.station])
        p.stops[0].note = "Prueba la arepa"; p.departAt = 77; p.avoidTolls = true
        let s = PlannedRouteStore(directory: dir)
        let calls = Locked(0)
        s.onChange { calls.withLock { $0 += 1 } }
        XCTAssertTrue(s.save(p))
        XCTAssertTrue(s.save(p), "the same again: nothing to write")
        XCTAssertEqual(calls.current, 1)
        XCTAssertTrue(s.startRiding(p.id, at: 50))
        let again = PlannedRouteStore(directory: dir)
        XCTAssertEqual(again.all(), [p])
        XCTAssertEqual(again.ridingNow, .init(id: p.id, startedAt: 50))
        again.endRiding(arrived: true, at: 99)
        XCTAssertNil(again.ridingNow)
        XCTAssertEqual(again.route(p.id)?.timesRidden, 1)
        XCTAssertEqual(again.route(p.id)?.lastRiddenAt, 99)
        XCTAssertNil(again.route(p.id)?.departAt, "done: no longer for that day")
        again.startRiding(p.id, at: 100)
        again.endRiding(arrived: false, at: 101)
        XCTAssertEqual(again.route(p.id)?.timesRidden, 1)
        again.delete(p.id)
        XCTAssertEqual(PlannedRouteStore(directory: dir).all(), [])
    }

    func testABadPlanIsSkippedAndAnUnreadableFileIsMovedAside() throws {
        let dir = directory()
        let s = PlannedRouteStore(directory: dir)
        s.save(Self.plan([Self.cafe]))
        var root = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: s.fileURL)) as? [String: Any])
        var list = try XCTUnwrap(root["routes"] as? [Any])
        list.append(["id": "nope"])
        // A plan from a later version: a new kind of stop and a field nobody knows here.
        var later = try XCTUnwrap(list[0] as? [String: Any])
        later["id"] = UUID().uuidString
        later["days"] = 3
        var stops = try XCTUnwrap(later["stops"] as? [[String: Any]])
        stops[0]["kind"] = "ferry"
        later["stops"] = stops
        list.append(later)
        root["routes"] = list
        try JSONSerialization.data(withJSONObject: root).write(to: s.fileURL)
        let t = PlannedRouteStore(directory: dir)
        XCTAssertEqual(t.all().count, 2)
        XCTAssertEqual(t.all().last?.stops.first?.kind, .other)
        XCTAssertFalse(FileManager.default.fileExists(atPath: t.backupURL.path), "nothing is touched by reading")
        t.save(Self.plan([Self.lagoon]))
        XCTAssertTrue(FileManager.default.fileExists(atPath: t.backupURL.path))

        for bad in ["{not json", #"{"schema":99,"routes":[]}"#] {
            let dir = directory()
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let u = PlannedRouteStore(directory: dir)
            try Data(bad.utf8).write(to: u.fileURL)
            let v = PlannedRouteStore(directory: dir)
            XCTAssertEqual(v.all(), [])
            XCTAssertTrue(v.save(Self.plan([Self.cafe])))
            XCTAssertEqual(try Data(contentsOf: v.backupURL), Data(bad.utf8))
            XCTAssertEqual(PlannedRouteStore(directory: dir).all().count, 1)
        }
    }

    func testAtMostTwoHundredPlansTheOldestDraftGoesFirst() {
        let s = PlannedRouteStore(directory: directory())
        let draft = PlannedRoute(name: "d", stops: [], isDraft: true, createdAt: 9_999)
        s.save(draft)
        for k in 0 ..< PlannedRouteStore.maxRoutes { s.save(PlannedRoute(name: "\(k)", isDraft: false, createdAt: Double(k))) }
        XCTAssertEqual(s.all().count, PlannedRouteStore.maxRoutes)
        XCTAssertNil(s.route(draft.id))
        XCTAssertEqual(s.all().first?.name, "0")
    }

    func testThePictureIsThinAndRounded() {
        let o = PlanOutline(Self.road([Self.home.point, Self.lagoon.point], legs: nil))
        XCTAssertLessThanOrEqual(o.points.count, PlanOutline.maxPoints)
        XCTAssertEqual(o.points.first, Self.home.point)
        XCTAssertEqual(o.points.last, Self.lagoon.point)
    }
}
