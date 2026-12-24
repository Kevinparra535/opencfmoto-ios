// SPDX-License-Identifier: AGPL-3.0-or-later
// One stop on the way (Places while navigating, docs/spec/deck.md «Lugares»): the stop-or-destination preview,
// Add stop, Change destination, the dash's Go, routes through the stop until it is reached or passed, the trip
// saved with its stop. Fake OSRM answers by the number of points asked for; the places are made up.

import XCTest
@testable import OpenCfMotoCore

final class NavStopTests: XCTestCase {
    // The rider rides north; the destination is 2.2 km north; the stop is off to the east halfway.
    static let rider = (44.4300, 26.1000)
    static let dest = Place(name: "Mirador del Alto", lat: 44.4500, lon: 26.1000)
    static let stop = Place(name: "Café La Curva", lat: 44.4400, lon: 26.1050)

    static func line(_ from: (Double, Double), dLat: Double, dLon: Double, steps: Int, skipFirst: Bool = false) -> [(Double, Double)] {
        var out: [(Double, Double)] = []
        for k in (skipFirst ? 1 : 0) ... steps {
            let t = Double(k)
            out.append((from.0 + dLat * t, from.1 + dLon * t))
        }
        return out
    }

    static let toDest: [(Double, Double)] = line((44.4300, 26.1000), dLat: 0.001, dLon: 0, steps: 20)
    static let toStop: [(Double, Double)] = line((44.4300, 26.1000), dLat: 0.001, dLon: 0, steps: 10)
        + line((44.4400, 26.1000), dLat: 0, dLon: 0.001, steps: 5, skipFirst: true)
    static let throughStop: [(Double, Double)] = toStop
        + line((44.4400, 26.1050), dLat: 0.001, dLon: 0, steps: 10, skipFirst: true)
        + line((44.4500, 26.1050), dLat: 0, dLon: -0.001, steps: 5, skipFirst: true)

    /// An OSRM answer along `pts` (lat, lon), one leg per stretch between `ends` (indices of each leg's end).
    static func osrm(_ pts: [(Double, Double)], duration: Double, ends: [Int]) -> Data {
        func dist(_ a: Int, _ b: Int) -> Double {
            (a ..< b).reduce(0) { $0 + GeoMath.haversineM(pts[$1].0, pts[$1].1, pts[$1 + 1].0, pts[$1 + 1].1) }
        }
        var legs: [[String: Any]] = []
        var from = 0
        for end in ends {
            legs.append(["steps": [
                ["name": "Calle", "distance": dist(from, end), "maneuver": ["type": "depart", "location": [pts[from].1, pts[from].0]]],
                ["name": "Calle", "distance": 0, "maneuver": ["type": "arrive", "location": [pts[end].1, pts[end].0]]],
            ]])
            from = end
        }
        let route: [String: Any] = ["geometry": ["coordinates": pts.map { [$0.1, $0.0] }], "distance": dist(0, pts.count - 1),
                                    "duration": duration, "legs": legs]
        return try! JSONSerialization.data(withJSONObject: ["code": "Ok", "routes": [route]])
    }

    static let handler: @Sendable (HTTPRequest) throws -> HTTPResponse = { r in
        let u = r.url.absoluteString
        if u.contains("overpass") { return .navOK(fixture: "overpass_empty.json") }
        guard u.contains("project-osrm") else { throw NavFakeNetworkError("offline") }
        let coords = u.components(separatedBy: "/driving/")[1].components(separatedBy: "?")[0].split(separator: ";")
        if coords.count == 3 { return .navOK(osrm(throughStop, duration: 360, ends: [15, throughStop.count - 1])) }
        if coords.last.map({ $0.hasPrefix("26.105") }) == true { return .navOK(osrm(toStop, duration: 180, ends: [toStop.count - 1])) }
        return .navOK(osrm(toDest, duration: 240, ends: [toDest.count - 1]))
    }

    /// Points asked of OSRM, request by request.
    static func pointCounts(_ http: NavFakeHTTPClient) -> [Int] {
        http.requests.map(\.url.absoluteString).filter { $0.contains("project-osrm") }.map {
            $0.components(separatedBy: "/driving/")[1].components(separatedBy: "?")[0].split(separator: ";").count
        }
    }

    private func navigating() async -> (NavSessionEnv, NavFakeHTTPClient) {
        let http = NavFakeHTTPClient(Self.handler)
        let env = NavSessionEnv(http: http, language: .es)
        env.session.updateLocation(env.fix(Self.rider.0, Self.rider.1, speed: 10, course: 0))
        env.session.navigate(to: Self.dest)
        await env.session.waitUntilIdle()
        return (env, http)
    }

    func testAPlacePickedWhileNavigatingIsPreviewedAsAStopAndAsTheDestination() async throws {
        let (env, http) = await navigating()
        let s = env.session
        XCTAssertEqual(s.snapshot.route?.points.count, Self.toDest.count)
        let remain = try XCTUnwrap(s.snapshot.progress?.etaSec)
        s.previewStop(Self.stop)
        XCTAssertEqual(s.snapshot.preview?.loading, true)
        XCTAssertEqual(s.snapshot.preview?.stop?.destination, Self.dest)
        await s.waitUntilIdle()

        let pv = try XCTUnwrap(s.snapshot.preview)
        let choice = try XCTUnwrap(pv.stop)
        XCTAssertEqual(pv.place, Self.stop)
        XCTAssertEqual(pv.routes.map(\.label), ["Stop", "Destination"])
        XCTAssertEqual(pv.routes.map(\.points.count), [Self.throughStop.count, Self.toStop.count])
        XCTAssertEqual(pv.selectedIndex, 0, "the dash shows the trip through the stop first")
        XCTAssertEqual(pv.chipLabels.first?.hasPrefix("★ Parada"), true)
        let now = NavSessionEnv.wallBase.addingTimeInterval(env.clock.now() - 1000)
        let utc = TimeZone(identifier: "UTC")!
        XCTAssertEqual(choice.viaArrival, NavFormat.formatArrival(360, now: now, timeZone: utc))
        XCTAssertEqual(choice.directArrival, NavFormat.formatArrival(180, now: now, timeZone: utc))
        XCTAssertEqual(choice.viaExtraSec, Double(360 - remain))
        XCTAssertEqual(choice.toPlaceSec, 180)
        XCTAssertEqual(try XCTUnwrap(choice.toPlaceM), 1_533, accuracy: 30)
        XCTAssertEqual(Self.pointCounts(http).suffix(2).sorted(), [2, 3], "the route through the stop and the one straight to it")
        // Nothing changed yet: the trip still runs to its destination, without a stop.
        XCTAssertEqual(s.snapshot.destination, Self.dest)
        XCTAssertNil(s.snapshot.stop)
    }

    func testAddStopRidesThroughItAndDropsItWhenReached() async throws {
        let (env, http) = await navigating()
        let s = env.session
        s.previewStop(Self.stop)
        await s.waitUntilIdle()
        env.rec.clear()
        s.go() // the dash shows the trip through the stop: its Go adds it
        XCTAssertNil(s.snapshot.preview)
        XCTAssertEqual(s.snapshot.destination, Self.dest)
        XCTAssertEqual(s.snapshot.stop, Self.stop)
        XCTAssertEqual(s.snapshot.route?.points.count, Self.throughStop.count, "the previewed route, no second request")
        XCTAssertEqual(env.rec.spoken.first, "Navegando a Mirador del Alto pasando por Café La Curva")

        // A reroute keeps the stop on the way.
        s.recalc()
        await s.waitUntilIdle()
        XCTAssertEqual(Self.pointCounts(http).last, 3)

        env.rec.clear()
        env.ride((44.4300, 26.1000), (44.4400, 26.1000), stepM: 25)
        XCTAssertEqual(s.snapshot.stop, Self.stop)
        env.ride((44.4400, 26.1000), (44.4400, 26.1046), stepM: 25)
        XCTAssertNil(s.snapshot.stop, "within 50 m of the stop")
        XCTAssertTrue(env.rec.spoken.contains("Llegaste a Café La Curva. Seguimos a Mirador del Alto"), "\(env.rec.spoken)")
        XCTAssertEqual(s.snapshot.destination, Self.dest, "the trip goes on")
        XCTAssertEqual(s.snapshot.mode.isNavigating, true)

        s.recalc()
        await s.waitUntilIdle()
        XCTAssertEqual(Self.pointCounts(http).last, 2, "no stop any more")
    }

    func testRidingPastTheStopDropsItQuietly() async throws {
        let (env, _) = await navigating()
        let s = env.session
        s.previewStop(Self.stop)
        await s.waitUntilIdle()
        s.go()
        env.ride((44.4300, 26.1000), (44.4400, 26.1000), stepM: 25)
        env.ride((44.4400, 26.1000), (44.4400, 26.1040), stepM: 20)
        XCTAssertEqual(s.snapshot.stop, Self.stop, "60 m short of it")
        env.rec.clear()
        // The next fix is already 80 m beyond it, up the road north.
        s.updateLocation(env.fix(44.44072, 26.1050, speed: 10, course: 0))
        XCTAssertNil(s.snapshot.stop)
        XCTAssertFalse(env.rec.spoken.contains { $0.hasPrefix("Llegaste a Café") })
    }

    func testChangeDestinationMakesThePlaceTheDestination() async throws {
        let (env, _) = await navigating()
        let s = env.session
        s.previewStop(Self.stop)
        await s.waitUntilIdle()
        s.selectRoute(1)
        s.go()
        XCTAssertNil(s.snapshot.preview)
        XCTAssertEqual(s.snapshot.destination, Self.stop)
        XCTAssertNil(s.snapshot.stop)
        XCTAssertEqual(s.snapshot.route?.points.count, Self.toStop.count)
    }

    func testWithoutATripAPickIsAPlainPreview() async throws {
        let env = NavSessionEnv(http: NavFakeHTTPClient(Self.handler))
        env.session.updateLocation(env.fix(Self.rider.0, Self.rider.1))
        env.session.previewStop(Self.stop)
        await env.session.waitUntilIdle()
        XCTAssertEqual(env.session.snapshot.preview?.place, Self.stop)
        XCTAssertNil(env.session.snapshot.preview?.stop)

        // Nor for the destination itself.
        let (nav, _) = await navigating()
        nav.session.previewStop(Self.dest)
        await nav.session.waitUntilIdle()
        XCTAssertNil(nav.session.snapshot.preview?.stop)
    }

    func testEndingTheTripForgetsTheStop() async throws {
        let (env, _) = await navigating()
        let s = env.session
        s.previewStop(Self.stop)
        await s.waitUntilIdle()
        s.go()
        s.endNavigation()
        XCTAssertNil(s.snapshot.stop)
        s.navigate(to: Self.dest)
        await s.waitUntilIdle()
        XCTAssertNil(s.snapshot.stop, "a new trip starts without the old stop")
    }

    func testASavedTripKeepsItsStop() async throws {
        let route = try OsrmRouter.parse(Self.osrm(Self.throughStop, duration: 360, ends: [15, Self.throughStop.count - 1])).first
        let trip = ActiveTrip(target: .place(Self.dest), route: route, startedAtMs: 1, savedAtMs: 2, stop: Self.stop)
        let data = try JSONEncoder().encode(trip)
        XCTAssertEqual(try JSONDecoder().decode(ActiveTrip.self, from: data).stop, Self.stop)
        // A trip saved before stops existed has none.
        var old = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        old.removeValue(forKey: "stop")
        XCTAssertNil(try JSONDecoder().decode(ActiveTrip.self, from: JSONSerialization.data(withJSONObject: old)).stop)

        let env = NavSessionEnv(http: NavFakeHTTPClient(Self.handler), language: .es)
        env.session.updateLocation(env.fix(Self.rider.0, Self.rider.1))
        env.session.resumeTrip(trip)
        XCTAssertEqual(env.session.snapshot.stop, Self.stop)
        XCTAssertEqual(env.session.snapshot.destination, Self.dest)
        XCTAssertEqual(env.rec.spoken.last, "Seguimos a Mirador del Alto")
    }

    func testOfflineTheRouteRunsStraightThroughTheStop() {
        let a = GeoPoint(lat: 44.43, lon: 26.10), b = Self.stop.point, c = Self.dest.point
        let r = RouteOrchestrator.beeline(through: [a, b, c])
        let ab = RouteOrchestrator.beeline(from: a, to: b), bc = RouteOrchestrator.beeline(from: b, to: c)
        XCTAssertEqual(r.distanceM, ab.distanceM + bc.distanceM, accuracy: 0.001)
        XCTAssertEqual(r.points.count, ab.points.count + bc.points.count - 1)
        XCTAssertEqual(r.steps.map(\.maneuverType), ["depart", "arrive"], "one arrival, at the end")
        XCTAssertEqual(r.points.first?.point, a)
        XCTAssertEqual(r.points.last?.point, c)
    }
}
