// SPDX-License-Identifier: AGPL-3.0-or-later
// Several stops on one trip (docs/spec/deck.md «Lugares», app-features 15.10.1): each new stop goes where it lengthens
// the trip least, the route passes them all in order, each is announced and dropped when reached, the refuel flow's
// station replaces only an earlier station, «Quitar» drops one, at most eight (the refuel stop on top), and the saved trip keeps them all.
// The fake OSRM draws straight roads through whatever points it is asked for; the places are made up.

import XCTest
@testable import OpenCfMotoCore

final class NavMultiStopTests: XCTestCase {
    // The rider rides north 4.4 km to the destination; the stops sit just off that road.
    static let rider = (44.4300, 26.1000)
    static let dest = Place(name: "Mirador del Alto", lat: 44.4700, lon: 26.1000)
    static let cafe = Place(name: "Café La Curva", lat: 44.4400, lon: 26.1010)
    static let lagoon = Place(name: "Laguna Verde", lat: 44.4600, lon: 26.1010)
    static let shop = Place(name: "Taller Moto Sur", lat: 44.4350, lon: 26.0995)
    static let station = Place(name: "Estación Norte", lat: 44.4500, lon: 26.1005)
    static let station2 = Place(name: "Estación del Alto", lat: 44.4550, lon: 26.0995)

    /// OSRM through the asked points: straight lines every ~50 m, one leg per pair.
    static let handler: @Sendable (HTTPRequest) throws -> HTTPResponse = { r in
        let u = r.url.absoluteString
        if u.contains("overpass") { return .navOK(fixture: "overpass_empty.json") }
        guard u.contains("project-osrm") else { throw NavFakeNetworkError("offline") }
        let coords = u.components(separatedBy: "/driving/")[1].components(separatedBy: "?")[0].split(separator: ";").map { c in
            let p = c.split(separator: ",").compactMap { Double($0) }
            return (p[1], p[0])
        }
        var pts: [(Double, Double)] = [coords[0]]
        var ends: [Int] = []
        for (a, b) in zip(coords, coords.dropFirst()) {
            let n = max(1, Int(GeoMath.haversineM(a.0, a.1, b.0, b.1) / 50))
            for k in 1 ... n {
                let t = Double(k) / Double(n)
                pts.append((a.0 + (b.0 - a.0) * t, a.1 + (b.1 - a.1) * t))
            }
            ends.append(pts.count - 1)
        }
        let dist = (0 ..< pts.count - 1).reduce(0.0) { $0 + GeoMath.haversineM(pts[$1].0, pts[$1].1, pts[$1 + 1].0, pts[$1 + 1].1) }
        return .navOK(NavStopTests.osrm(pts, duration: dist / 12, ends: ends))
    }

    static func pointCounts(_ http: NavFakeHTTPClient) -> [Int] { NavStopTests.pointCounts(http) }

    private func navigating() async -> (NavSessionEnv, NavFakeHTTPClient) {
        let http = NavFakeHTTPClient(Self.handler)
        let env = NavSessionEnv(http: http, language: .es)
        env.session.updateLocation(env.fix(Self.rider.0, Self.rider.1, speed: 10, course: 0))
        env.session.navigate(to: Self.dest)
        await env.session.waitUntilIdle()
        return (env, http)
    }

    private func add(_ place: Place, _ s: NavigationSession) async {
        s.previewStop(place)
        await s.waitUntilIdle()
        s.go()
        await s.waitUntilIdle()
    }

    // MARK: Order

    func testANewStopGoesWhereItLengthensTheTripLeast() {
        let o = GeoPoint(lat: Self.rider.0, lon: Self.rider.1), d = Self.dest.point
        XCTAssertEqual(NavigationSession.insertStop(Self.cafe, into: [], from: o, to: d), [Self.cafe])
        XCTAssertEqual(NavigationSession.insertStop(Self.lagoon, into: [Self.cafe], from: o, to: d), [Self.cafe, Self.lagoon],
                       "farther along: after")
        XCTAssertEqual(NavigationSession.insertStop(Self.shop, into: [Self.cafe, Self.lagoon], from: o, to: d),
                       [Self.shop, Self.cafe, Self.lagoon], "nearer: first")
        XCTAssertEqual(NavigationSession.insertStop(Self.station, into: [Self.shop, Self.cafe, Self.lagoon], from: o, to: d),
                       [Self.shop, Self.cafe, Self.station, Self.lagoon], "between")
        XCTAssertEqual(NavigationSession.insertStop(Self.cafe, into: [Self.cafe], from: o, to: d), [Self.cafe], "never twice")
    }

    func testDistancesAlongFollowTheRidingOrder() {
        // Out east and back: the road passes B's point on the way out, but B is the second stop, after A at the turn.
        var pts: [TrackPoint] = []
        for k in 0 ... 20 { pts.append(TrackPoint(lat: 44.43, lon: 26.10 + 0.0005 * Double(k))) }
        for k in 1 ... 20 { pts.append(TrackPoint(lat: 44.4301, lon: 26.11 - 0.0005 * Double(k))) }
        let a = GeoPoint(lat: 44.43, lon: 26.11), b = GeoPoint(lat: 44.43, lon: 26.103)
        let along = NavigationSession.alongM(pts, stops: [a, b])
        let ab = try! XCTUnwrap(along[0]), bb = try! XCTUnwrap(along[1])
        XCTAssertGreaterThan(bb, ab, "B is counted on the way back, after A")
        XCTAssertNil(NavigationSession.alongM(pts, stops: [GeoPoint(lat: 44.5, lon: 26.1)])[0], "far from the road")
    }

    // MARK: The trip

    func testStopsAreRiddenInOrderAndEachIsDroppedWhenReached() async throws {
        let (env, http) = await navigating()
        let s = env.session
        await add(Self.lagoon, s)
        await add(Self.cafe, s)
        XCTAssertEqual(s.snapshot.stops, [Self.cafe, Self.lagoon], "the café comes first on the road")
        XCTAssertEqual(s.snapshot.stop, Self.cafe)
        // The preview asks both routes at once, in either order: through the stops, and straight to the place.
        XCTAssertEqual(Self.pointCounts(http).suffix(2).sorted(), [2, 4], "rider, café, lagoon, destination")
        await add(Self.shop, s)
        XCTAssertEqual(s.snapshot.stops, [Self.shop, Self.cafe, Self.lagoon])

        env.rec.clear()
        env.ride(Self.rider, (Self.shop.lat, Self.shop.lon), stepM: 25)
        XCTAssertEqual(s.snapshot.stops, [Self.cafe, Self.lagoon])
        XCTAssertTrue(env.rec.spoken.contains("Llegaste a Taller Moto Sur. Seguimos a Café La Curva"), "\(env.rec.spoken)")
        env.ride((Self.shop.lat, Self.shop.lon), (Self.cafe.lat, Self.cafe.lon), stepM: 25)
        XCTAssertEqual(s.snapshot.stops, [Self.lagoon])
        env.rec.clear()
        env.ride((Self.cafe.lat, Self.cafe.lon), (Self.lagoon.lat, Self.lagoon.lon), stepM: 25)
        XCTAssertEqual(s.snapshot.stops, [])
        XCTAssertTrue(env.rec.spoken.contains("Llegaste a Laguna Verde. Seguimos a Mirador del Alto"), "\(env.rec.spoken)")
        XCTAssertEqual(s.snapshot.destination, Self.dest)

        s.recalc()
        await s.waitUntilIdle()
        XCTAssertEqual(Self.pointCounts(http).last, 2, "no stops any more")
    }

    func testARerouteKeepsTheStopsLeft() async throws {
        let (env, http) = await navigating()
        let s = env.session
        await add(Self.cafe, s)
        await add(Self.lagoon, s)
        env.ride(Self.rider, (Self.cafe.lat, Self.cafe.lon), stepM: 25)
        XCTAssertEqual(s.snapshot.stops, [Self.lagoon])
        s.recalc()
        await s.waitUntilIdle()
        XCTAssertEqual(Self.pointCounts(http).last, 3, "rider, lagoon, destination")
    }

    func testRemoveDropsOneStopAndRoutesThroughTheOthers() async throws {
        let (env, http) = await navigating()
        let s = env.session
        await add(Self.cafe, s)
        await add(Self.lagoon, s)
        s.removeStop(Self.cafe)
        await s.waitUntilIdle()
        XCTAssertEqual(s.snapshot.stops, [Self.lagoon])
        XCTAssertEqual(Self.pointCounts(http).last, 3)
        s.removeStop(Self.shop) // not a stop: nothing
        await s.waitUntilIdle()
        XCTAssertEqual(s.snapshot.stops, [Self.lagoon])
        XCTAssertEqual(Self.pointCounts(http).last, 3)
        _ = env
    }

    func testTheRefuelStationJoinsTheStopsAndReplacesOnlyAnEarlierStation() async throws {
        let (env, http) = await navigating()
        let s = env.session
        await add(Self.cafe, s)
        await add(Self.lagoon, s)
        s.setStop(Self.station)
        await s.waitUntilIdle()
        XCTAssertEqual(s.snapshot.stops, [Self.cafe, Self.station, Self.lagoon])
        XCTAssertEqual(Self.pointCounts(http).last, 5)
        s.setStop(Self.station2)
        await s.waitUntilIdle()
        XCTAssertEqual(s.snapshot.stops, [Self.cafe, Self.station2, Self.lagoon], "the new station replaces the old one")
        s.setStop(nil)
        await s.waitUntilIdle()
        XCTAssertEqual(s.snapshot.stops, [Self.cafe, Self.lagoon], "the rider's own stops stay")
        let asked = Self.pointCounts(http).count
        s.setStop(nil)
        await s.waitUntilIdle()
        XCTAssertEqual(Self.pointCounts(http).count, asked, "nothing to drop: no new request")
        _ = env
    }

    func testAtMostEightStopsAndTheRefuelOnTop() async throws {
        let (env, _) = await navigating()
        let s = env.session
        for k in 0 ..< NavigationSession.maxStops {
            await add(Place(name: "Parada \(k)", lat: 44.432 + 0.004 * Double(k), lon: 26.1008), s)
        }
        XCTAssertEqual(s.snapshot.stops.count, 8)
        let own = s.snapshot.stops
        s.previewStop(Self.station)
        await s.waitUntilIdle()
        XCTAssertNil(s.snapshot.preview?.stop, "full: the place can only be the new destination")
        s.cancelPreview()
        // The refuel station still fits, and drops none of the rider's.
        s.setStop(Self.station)
        await s.waitUntilIdle()
        XCTAssertEqual(s.snapshot.stops.count, 9)
        XCTAssertEqual(s.snapshot.stops.filter { $0 != Self.station }, own)
        s.setStop(nil)
        await s.waitUntilIdle()
        XCTAssertEqual(s.snapshot.stops, own)
        _ = env
    }

    func testTheStopPreviewPlansTheWholeOrder() async throws {
        let (env, http) = await navigating()
        let s = env.session
        await add(Self.cafe, s)
        await add(Self.lagoon, s)
        s.previewStop(Self.station)
        await s.waitUntilIdle()
        let choice = try XCTUnwrap(s.snapshot.preview?.stop)
        XCTAssertEqual(choice.stops, [Self.cafe, Self.station, Self.lagoon])
        XCTAssertEqual(Self.pointCounts(http).suffix(2).sorted(), [2, 5], "through all the stops, and straight to the place")
        XCTAssertEqual(s.snapshot.stops, [Self.cafe, Self.lagoon], "nothing changes before Go")
        env.rec.clear()
        s.go()
        XCTAssertEqual(s.snapshot.stops, [Self.cafe, Self.station, Self.lagoon])
        XCTAssertEqual(env.rec.spoken.first, "Navegando a Mirador del Alto pasando por Estación Norte", "the one just added")
    }

    func testChangeDestinationDropsTheStops() async throws {
        let (env, _) = await navigating()
        let s = env.session
        await add(Self.cafe, s)
        s.previewStop(Self.lagoon)
        await s.waitUntilIdle()
        s.selectRoute(1)
        s.go()
        XCTAssertEqual(s.snapshot.destination, Self.lagoon)
        XCTAssertEqual(s.snapshot.stops, [])
        _ = env
    }

    // MARK: Saved trip

    func testASavedTripKeepsAllItsStopsAndReadsAnOldOne() async throws {
        let trip = ActiveTrip(target: .place(Self.dest), route: nil, startedAtMs: 1, savedAtMs: 2,
                              refuelStop: Self.station, stops: [Self.cafe, Self.station, Self.lagoon])
        XCTAssertEqual(trip.stop, Self.cafe, "the next one, for a reader that knows only one")
        let data = try JSONEncoder().encode(trip)
        let back = try JSONDecoder().decode(ActiveTrip.self, from: data)
        XCTAssertEqual(back.allStops, [Self.cafe, Self.station, Self.lagoon])
        var old = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        old.removeValue(forKey: "stops")
        XCTAssertEqual(try JSONDecoder().decode(ActiveTrip.self, from: JSONSerialization.data(withJSONObject: old)).allStops,
                       [Self.cafe], "a file saved with one stop")

        let env = NavSessionEnv(http: NavFakeHTTPClient(Self.handler), language: .es)
        env.session.updateLocation(env.fix(Self.rider.0, Self.rider.1))
        env.session.resumeTrip(back)
        await env.session.waitUntilIdle()
        XCTAssertEqual(env.session.snapshot.stops, [Self.cafe, Self.station, Self.lagoon])
        // The station is still the refuel stop: a new one replaces it, not the rider's.
        env.session.setStop(Self.station2)
        await env.session.waitUntilIdle()
        XCTAssertEqual(env.session.snapshot.stops, [Self.cafe, Self.station2, Self.lagoon])
    }
}
