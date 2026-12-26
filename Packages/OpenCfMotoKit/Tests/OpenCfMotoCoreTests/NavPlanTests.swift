// SPDX-License-Identifier: AGPL-3.0-or-later
// Riding a plan (docs/spec/rutas.md): the stops in the plan's own order, a round trip that ends where it starts, the way
// back beside the way out, a stop far from any road, the plan's avoids on a reroute, and the saved trip. Made-up places.

import XCTest
@testable import OpenCfMotoCore

final class NavPlanTests: XCTestCase {
    static let home = Place(name: "Casa", lat: 44.4300, lon: 26.1000)
    static let cafe = NavMultiStopTests.cafe, lagoon = NavMultiStopTests.lagoon, shop = NavMultiStopTests.shop

    private func start(_ stops: [Place], to place: Place = home, at: (Double, Double) = (home.lat, home.lon), route: Route? = nil,
                       options: RouteOptions? = nil,
                       handler: @escaping @Sendable (HTTPRequest) throws -> HTTPResponse = NavMultiStopTests.handler) async -> (NavSessionEnv, NavFakeHTTPClient) {
        let http = NavFakeHTTPClient(handler)
        let env = NavSessionEnv(http: http, language: .es)
        env.session.updateLocation(env.fix(at.0, at.1, speed: 0))
        env.session.startPlan(name: "Domingo de páramo", stops: stops, to: place, route: route, options: options)
        await env.session.waitUntilIdle()
        return (env, http)
    }

    private func ride(_ env: NavSessionEnv, _ places: [Place]) {
        for (a, b) in zip(places, places.dropFirst()) { env.ride((a.lat, a.lon), (b.lat, b.lon), stepM: 25) }
    }

    func testARoundTripStartsAtHomeAndEndsThere() async throws {
        let (env, http) = await start([Self.lagoon, Self.cafe])
        let s = env.session
        XCTAssertEqual(s.snapshot.stops, [Self.lagoon, Self.cafe], "the plan's order, not the nearest first")
        XCTAssertEqual(NavMultiStopTests.pointCounts(http), [4])
        XCTAssertEqual(env.rec.spoken.first, "Arrancamos: Domingo de páramo. Primera parada, Laguna Verde")
        XCTAssertFalse(env.rec.spoken.contains { $0.contains("cerca") }, "\(env.rec.spoken)")
        XCTAssertEqual(try XCTUnwrap(s.snapshot.progress).doneM, 0, accuracy: 30, "at the start, not at the end")
        // The café is passed on the way out: it is the second stop, so it does not count yet.
        ride(env, [Self.home, Self.cafe, Self.lagoon])
        XCTAssertEqual(s.snapshot.stops, [Self.cafe])
        XCTAssertNil(s.snapshot.arrival)
        ride(env, [Self.lagoon, Self.cafe])
        XCTAssertEqual(s.snapshot.stops, [])
        env.rec.clear()
        ride(env, [Self.cafe, Self.home])
        XCTAssertTrue(env.rec.spoken.contains { $0.hasPrefix("Llegaste") || $0.contains("destino") }, "\(env.rec.spoken)")
    }

    func testStandingOffTheRoadAtHomeDoesNotJumpToTheWayBack() async throws {
        // The way back comes in 40 m to the west of the way out: from a car park further west it is the nearer one.
        let out = (0 ... 40).map { TrackPoint(lat: 44.43 + 0.001 * Double($0), lon: 26.1000) }
        let back = (0 ... 40).map { TrackPoint(lat: 44.47 - 0.001 * Double($0), lon: 26.0995) }
        let far = Place(name: "Mirador del Alto", lat: 44.47, lon: 26.1000)
        let pts = out + back
        let route = Route(points: pts, distanceM: GeoMath.pathLength(pts), durationSec: 700, label: "Fast")
        let (env, http) = await start([far], at: (44.4300, 26.0985), route: route)
        XCTAssertEqual(NavMultiStopTests.pointCounts(http), [], "the road drawn in the planner is the one ridden")
        XCTAssertEqual(try XCTUnwrap(env.session.snapshot.progress).doneM, 0, accuracy: 30)
        XCTAssertEqual(env.session.snapshot.mode, .navTo(Self.home))
        // Riding out nearer to the other carriageway: still on the way out.
        for k in 0 ..< 35 { env.session.updateLocation(env.fix(44.43 + 0.001 * Double(k), 26.0996, speed: 14, course: 0)); env.clock.advance(8) }
        XCTAssertEqual(try XCTUnwrap(env.session.snapshot.progress).doneM, 34 * 111.2, accuracy: 60)
        XCTAssertEqual(env.session.snapshot.stops, [far])
    }

    func testSkippingTheStopsAndRidingOnCatchesUp() async throws {
        let (env, _) = await start([Self.cafe], to: NavMultiStopTests.dest)
        // Cuts across and joins the road 2 km past the café.
        for k in 0 ... 6 { env.session.updateLocation(env.fix(44.4600 + 0.0005 * Double(k), 26.1002, speed: 12, course: 0)); env.clock.advance(3) }
        XCTAssertEqual(env.session.snapshot.stops, [])
        XCTAssertGreaterThan(try XCTUnwrap(env.session.snapshot.progress).doneM, 3_000)
    }

    func testAStopFarFromAnyRoadStillEndsTheTrip() async throws {
        // The lookout is 800 m up a path; the router leaves it at the nearest road.
        let lookout = Place(name: "Mirador del Alto", lat: 44.4500, lon: 26.1100)
        let pts = (0 ... 40).map { TrackPoint(lat: 44.43 + 0.001 * Double($0), lon: 26.1000) }
        let d = GeoMath.pathLength(pts)
        let end = Place(name: "Laguna Verde", lat: 44.47, lon: 26.1)
        let legs = [RouteLeg(distanceM: d / 2, durationSec: 200), RouteLeg(distanceM: d / 2, durationSec: 200)]
        for withLegs in [true, false] {
            let route = Route(points: pts, distanceM: d, durationSec: 400, label: "Fast", legs: withLegs ? legs : nil)
            let (env, _) = await start([lookout], to: end, route: route)
            env.ride((44.43, 26.1), (44.4520, 26.1), stepM: 25)
            XCTAssertEqual(env.session.snapshot.stops, withLegs ? [] : [lookout])
            env.rec.clear()
            env.ride((44.4520, 26.1), (44.47, 26.1), stepM: 25)
            XCTAssertFalse(env.rec.spoken.isEmpty, "it ends (legs: \(withLegs))")
            XCTAssertTrue(env.session.snapshot.arrival != nil || env.session.snapshot.mode == .freeRide || env.rec.spoken.contains { $0.contains("destino") || $0.hasPrefix("Llegaste") }, "\(env.rec.spoken)")
        }
    }

    func testWithoutInternetTheStraightLinesGoThroughTheStops() async throws {
        let (env, _) = await start([Self.cafe, Self.lagoon], handler: { _ in throw NavFakeNetworkError("offline") })
        let r = try XCTUnwrap(env.session.snapshot.route)
        XCTAssertTrue(r.isDirectFallback)
        XCTAssertGreaterThan(r.distanceM, 6_000, "there and back, not nothing")
        XCTAssertEqual(env.session.snapshot.stops, [Self.cafe, Self.lagoon])
        XCTAssertEqual(env.session.snapshot.mode, .navTo(Self.home))
    }

    func testBeforeTheRoadArrivesTheArrowPointsAtTheFirstStop() {
        let gate = NavGatedHTTPClient { _ in throw NavFakeNetworkError("offline") } // the road waits until the arrow is read
        defer { gate.openGate() }
        let env = NavSessionEnv(http: gate, language: .es)
        env.session.updateLocation(env.fix(Self.home.lat, Self.home.lon, speed: 10, course: 0))
        env.session.startPlan(name: "", stops: [Self.lagoon], to: Self.home)
        XCTAssertEqual(env.session.snapshot.mode, .navTo(Self.home), "home is right here, but the trip is only starting")
        XCTAssertEqual(env.session.snapshot.cue?.dir, .straight, "north, to the lagoon")
    }

    func testThePlansAvoidsHoldForARerouteAndAreSavedWithTheTrip() async throws {
        let (env, http) = await start([Self.cafe], to: NavMultiStopTests.dest, options: RouteOptions(avoidHighways: true))
        let s = env.session
        func valhalla() -> Int { http.requests.filter { $0.url.absoluteString.contains("valhalla") }.count }
        XCTAssertEqual(valhalla(), 1)
        XCTAssertEqual(s.snapshot.tripOptions, RouteOptions(avoidHighways: true))
        s.recalc()
        await s.waitUntilIdle()
        XCTAssertEqual(valhalla(), 2, "the reroute avoids them too")
        // The rider changes the avoids on the way: that is the latest word.
        var prefs = s.preferences
        prefs.avoidTolls = true
        s.updatePreferences(prefs)
        XCTAssertNil(s.snapshot.tripOptions)

        let trip = ActiveTrip(target: .place(Self.home), route: nil, startedAtMs: 1, savedAtMs: 2, stops: [Self.cafe],
                              options: RouteOptions(avoidHighways: true))
        let back = try JSONDecoder().decode(ActiveTrip.self, from: JSONEncoder().encode(trip))
        XCTAssertEqual(back.options, RouteOptions(avoidHighways: true))
        s.resumeTrip(back)
        XCTAssertEqual(s.snapshot.tripOptions, back.options)
        s.navigate(to: NavMultiStopTests.dest)
        XCTAssertNil(s.snapshot.tripOptions, "another trip: the rider's usual ones")
        await s.waitUntilIdle()
    }

    func testARoundTripJustStartedIsResumedNotForgotten() {
        let near = Self.home.point
        let trip = ActiveTrip(target: .place(Self.home), route: nil, startedAtMs: 0, savedAtMs: 0, lastPoint: near, stops: [Self.cafe])
        XCTAssertNotEqual(TripResumePolicy.standard.decide(trip, nowMs: 60_000, position: near), .discard(.arrived))
        let done = ActiveTrip(target: .place(Self.home), route: nil, startedAtMs: 0, savedAtMs: 0, lastPoint: near)
        XCTAssertEqual(TripResumePolicy.standard.decide(done, nowMs: 60_000, position: near), .discard(.arrived))
    }

    func testARoundTripIsNotAPlaceToRemember() async {
        let (env, _) = await start([Self.cafe])
        XCTAssertFalse(env.places.history().contains { $0.isSameLocation(as: Self.home) })
        env.session.startPlan(name: "x", stops: [Self.cafe], to: NavMultiStopTests.dest)
        XCTAssertTrue(env.places.history().contains { $0.isSameLocation(as: NavMultiStopTests.dest) })
        await env.session.waitUntilIdle()
    }

    func testRoutersGiveTheStretchesBetweenStops() throws {
        let osrm = try XCTUnwrap(OsrmRouter.parse(Data(#"{"code":"Ok","routes":[{"distance":30,"duration":3,"geometry":{"coordinates":[[26,44],[26.1,44]]},"legs":[{"distance":10,"duration":1,"steps":[]},{"distance":20,"duration":2,"steps":[]}]}]}"#.utf8)).first)
        XCTAssertEqual(osrm.legs, [RouteLeg(distanceM: 10, durationSec: 1), RouteLeg(distanceM: 20, durationSec: 2)])
        XCTAssertEqual(osrm.distanceM, 30)
    }
}
