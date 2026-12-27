// SPDX-License-Identifier: AGPL-3.0-or-later
// The alerts of the road on a real trip (RoadAheadModel): the engine follows fixes along a made-up road and the dash
// gets the right card, one at a time (docs/spec/navigation-dash.md §17).

import Foundation
import XCTest
import OpenCfMotoCore
@testable import OpenCfMotoAppModel

@MainActor
final class RoadAheadModelTests: XCTestCase {
    nonisolated private static let m = GeoMath.metresPerDegree
    nonisolated private static let base = GeoPoint(lat: FuelFix.baseLat, lon: FuelFix.baseLon)

    /// 20 km: north, a hairpin to the left and one to the right at 3 km, then north to the end.
    private static func road() -> Route {
        var lat = base.lat, lon = base.lon, heading = 0.0
        var pts = [TrackPoint(lat: lat, lon: lon)]
        func step(_ d: Double) {
            lat += d * cos(heading) / m
            lon += d * sin(heading) / (m * cos(lat * .pi / 180))
            pts.append(TrackPoint(lat: lat, lon: lon))
        }
        func bend(_ deg: Double) { for _ in 0 ..< 12 { heading += deg * .pi / 180 / 12; step(6) } }
        for _ in 0 ..< 60 { step(50) }
        bend(-150)
        for _ in 0 ..< 2 { step(40) }
        bend(150)
        for _ in 0 ..< 336 { step(50) }
        return Route(points: pts, distanceM: GeoMath.pathLength(pts), durationSec: 1_200, label: "Fast")
    }

    private func start(_ env: FuelTestEnv, stopAtM: Double? = nil, wet: Bool = false) async -> Route {
        let pack = env.model.tripPack
        pack.tileTemplate = { "https://tiles.example.com/{z}/{x}/{y}.png" }
        pack.speedQuery = { _ in [] }
        pack.stationQuery = { _ in [] }
        // Flat to 6 km, 560 m up to 14 km, flat.
        pack.elevationQuery = { $0.map { RouteSkyElevation(alongM: $0.alongM, elevationM: 1_000 + 560 * min(1, max(0, ($0.alongM - 6_000) / 8_000))) } }
        let now = env.core.services.now().timeIntervalSince1970
        pack.forecastQuery = { samples in
            samples.map { s in
                RouteSkyPoint(alongM: s.alongM, hours: [RouteSkyHour(time: now + 600, tempC: s.alongM > 12_000 ? 7 : 18, precipMm: wet ? 3 : 0, code: wet ? 63 : 1)])
            }
        }
        let route = Self.road()
        let end = route.points.last!
        let dest = Place(name: "Pueblo Demo", lat: end.lat, lon: end.lon, category: "city")
        if let stopAtM {
            let p = RefuelPlanner.point(RefuelRoute(route), at: stopAtM)
            let cafe = Place(name: "Café La Curva", lat: p.lat, lon: p.lon, category: "")
            env.core.navigation.startPlan(name: "Demo", stops: [cafe], to: dest, route: route,
                                          planned: [PlannedStop(place: cafe, kind: .food, stayMin: 30)])
        } else {
            env.core.navigation.resumeTrip(ActiveTrip(target: .place(dest), route: route, doneM: 0, startedAtMs: env.nowMs,
                                                      savedAtMs: env.nowMs, lastPoint: Self.base, pausedAtMs: nil))
        }
        let ready = await eventually { env.model.deck.eco.insights?.hasWeather == true && !env.model.deck.eco.roadAhead.road.slopes.isEmpty }
        XCTAssertTrue(ready)
        return route
    }

    private var tick: Int64 = 0

    /// The rider at `m` metres, `sec` seconds after the last time.
    private func ride(_ env: FuelTestEnv, _ route: Route, to m: Double, after sec: Double = 5, speed: Double = 20) async {
        let p = RefuelPlanner.point(RefuelRoute(route), at: m)
        env.clock.jump(sec)
        env.advance(sec)
        tick += 1
        env.emit([LocationFix(lat: p.lat, lon: p.lon, speedMps: speed, accuracyM: 5, timeMs: env.nowMs + tick)])
        let there = await eventually { abs((env.core.navigation.snapshot.progress?.doneM ?? -1) - m) < 80 && abs(env.model.deck.eco.roadAhead.doneM - m) < 80 }
        XCTAssertTrue(there, "the engine follows to \(m) m")
    }

    func testTheCurveComesOnTheDashAndLeavesWhenItIsReached() async {
        let env = FuelTestEnv()
        let route = await start(env)
        let eco = env.model.deck.eco
        XCTAssertEqual(eco.roadAhead.road.curves.count, 1, "the two hairpins are one alert")
        await ride(env, route, to: 2_400)
        XCTAssertNil(eco.dashEco()?.road)
        await ride(env, route, to: 2_800)
        guard let road = eco.dashEco()?.road, case let .curves(c) = road.card else { return XCTFail("no curve card") }
        XCTAssertEqual(c.count, 2)
        XCTAssertFalse(c.toTheRight)
        XCTAssertEqual(road.inM, 200, accuracy: 40)
        XCTAssertEqual(c.announcedM, road.inM, accuracy: 1, "the bar starts full")
        XCTAssertEqual(road.speedMps, 20)
        XCTAssertTrue((55 ... 62).contains(c.routePoints?.lowerBound ?? 0), "\(String(describing: c.routePoints))")
        // Its drawing: up, then to the left.
        XCTAssertGreaterThan(c.shape.count, 20)
        XCTAssertLessThan(c.shape[4].y, -15)
        XCTAssertLessThan(c.shape.map(\.x).min() ?? 0, -20)
        await ride(env, route, to: 2_900)
        XCTAssertEqual(eco.dashEco()?.road?.inM ?? 0, 100, accuracy: 40)
        XCTAssertEqual(eco.dashEco()?.road?.since, road.since, "the same card")
        await ride(env, route, to: 3_060)
        XCTAssertNotNil(eco.dashEco()?.road?.leavingAt, "sliding out")
        env.clock.jump(0.5)
        XCTAssertNil(eco.dashEco()?.road)
    }

    func testTheClimbTellsItsHeightAndTheTemperatureAtTheTop() async {
        let env = FuelTestEnv()
        let route = await start(env)
        let eco = env.model.deck.eco
        await ride(env, route, to: 5_990, after: 30)
        guard let road = eco.dashEco()?.road, case let .slope(s) = road.card else { return XCTFail("no climb card") }
        XCTAssertTrue(s.isClimb)
        XCTAssertEqual(s.heightM, 560, accuracy: 30)
        XCTAssertEqual(s.lengthM, 8_000, accuracy: 700)
        XCTAssertEqual(s.endTempC ?? 0, 7, accuracy: 0.5)
        XCTAssertGreaterThan(s.profile.count, 30)
        XCTAssertGreaterThan(s.profile.last ?? 0, (s.profile.first ?? 0) + 500)
        // Twelve seconds and it goes; the same climb is not said again.
        await ride(env, route, to: 6_100, after: 13)
        await ride(env, route, to: 6_200, after: 20)
        XCTAssertNil(eco.dashEco()?.road)
    }

    func testYourStopSaysHowLongYouStayAndWhenYouLeave() async {
        let env = FuelTestEnv()
        let route = await start(env, stopAtM: 10_000)
        let eco = env.model.deck.eco
        await ride(env, route, to: 9_000, after: 30)
        XCTAssertNil(eco.dashEco()?.road?.stopCardForTests)
        await ride(env, route, to: 9_500, after: 30)
        guard let road = eco.dashEco()?.road, case let .stop(s) = road.card else { return XCTFail("no stop card") }
        XCTAssertEqual(s.name, "Café La Curva")
        XCTAssertEqual(s.kind, .food)
        XCTAssertEqual(s.stayMin, 30)
        XCTAssertTrue(s.nextIsEnd)
        XCTAssertEqual(s.nextM ?? 0, route.distanceM - 10_000, accuracy: 100)
        XCTAssertEqual(road.inM, 500, accuracy: 40)
        XCTAssertEqual(s.arriveAt?.timeIntervalSince(env.core.services.now()) ?? 0, 30, accuracy: 15, "500 m at 60 km/h")
        XCTAssertNotNil(s.routeIndex)
    }

    func testTheRainWaitsForItsTurn() async {
        let env = FuelTestEnv()
        let route = await start(env, wet: true)
        let eco = env.model.deck.eco
        XCTAssertNotNil(eco.dashEco()?.rain, "the wet stretch is on the map")
        XCTAssertNil(eco.dashEco()?.rain?.cardSince)
        await ride(env, route, to: 2_800)
        if case .curves? = eco.dashEco()?.road?.card {} else { XCTFail("the curve goes first") }
        XCTAssertNil(eco.dashEco()?.rain?.cardSince)
        await ride(env, route, to: 3_060)
        await ride(env, route, to: 3_300, after: 5)
        XCTAssertNil(eco.dashEco()?.rain?.cardSince, "a rest between two")
        await ride(env, route, to: 3_500, after: 10)
        XCTAssertNotNil(eco.dashEco()?.rain?.cardSince)
    }

    func testTheEndOfTheTripForgetsTheRoad() async {
        let env = FuelTestEnv()
        _ = await start(env)
        env.core.navigation.endNavigation()
        let gone = await eventually { env.model.deck.eco.roadAhead.road == RoadAhead() }
        XCTAssertTrue(gone)
        XCTAssertNil(env.model.deck.eco.dashEco()?.road)
    }
}

private extension DashEco.Road {
    var stopCardForTests: Stop? { if case let .stop(s) = card { return s } else { return nil } }
}
