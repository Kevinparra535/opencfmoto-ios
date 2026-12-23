// SPDX-License-Identifier: AGPL-3.0-or-later
// Fuel step 1: the refuel plan along the route — the need and its window (agreeing with the route verdict), the
// reserve, unknown cases, stations placed on the route, the pick and its alternatives, the corridor query.
import Foundation
import XCTest
@testable import OpenCfMotoCore

final class RefuelPlannerTests: XCTestCase {
    /// Metres per degree of longitude on the equator for the haversine the route uses.
    private static let mPerDegLon = GeoMath.earthRadiusM * .pi / 180

    /// A straight route east along the equator, one vertex per km.
    private func route(km: Int, distanceM: Double? = nil, label: String = "Fast") -> RefuelRoute {
        let pts = (0 ... km).map { TrackPoint(lat: 0, lon: Double($0) * 1000 / Self.mPerDegLon) }
        return RefuelRoute(Route(points: pts, distanceM: distanceM ?? Double(km) * 1000, durationSec: 0, label: label))
    }

    /// A station `offM` metres north of km `km`.
    private func station(_ name: String, km: Double, offM: Double) -> Place {
        Place(name: name, lat: offM / GeoMath.metresPerDegree, lon: km * 1000 / Self.mPerDegLon, category: "fuel")
    }

    private func estimate(_ km: Double, aged: FuelAgedReason? = nil) -> FuelEstimate {
        FuelEstimate(state: km > RangeEstimator.lowThresholdKm ? .ok(kmToReserve: km) : .low(kmToReserve: km), aged: aged,
                     kmPerL: 20, kmPerLSource: .seed, fullRangeToReserveKm: 300)
    }

    private func need(_ plan: RefuelPlan, file: StaticString = #filePath, line: UInt = #line) -> RefuelNeed? {
        guard case let .needed(n) = plan else {
            XCTFail("expected a need, got \(plan)", file: file, line: line)
            return nil
        }
        return n
    }

    // MARK: Need

    func testNeedAgreesWithTheRouteVerdict() {
        let e = estimate(315.7)
        let r1 = route(km: 290, distanceM: 290_650)
        guard case let .notNeeded(m) = RefuelPlanner.need(estimate: e, route: r1) else { return XCTFail() }
        XCTAssertEqual(m, 25.05, accuracy: 1e-6)
        XCTAssertEqual(FuelVerdictRule.verdict(estimate: e, routeDistanceM: 290_650), .reaches(marginKm: m))
        let r2 = route(km: 290, distanceM: 290_750)
        guard let n = need(RefuelPlanner.need(estimate: e, route: r2)) else { return }
        XCTAssertTrue(n.tight, "the reserve begins past the destination")
        XCTAssertEqual(n.window.endM, 290_750, accuracy: 1e-6)
        XCTAssertEqual(n.window.startM, 230_750, accuracy: 1e-6)
        guard case .tight = FuelVerdictRule.verdict(estimate: e, routeDistanceM: 290_750) else { return XCTFail() }
    }

    func testWindowEndsAtTheReserve() {
        guard let n = need(RefuelPlanner.need(estimate: estimate(200), route: route(km: 300))) else { return }
        XCTAssertEqual(n.reserveAtM, 200_000, accuracy: 1e-6)
        XCTAssertEqual(n.window, RefuelWindow(startM: 140_000, endM: 200_000))
        XCTAssertFalse(n.tight)
        XCTAssertFalse(n.onReserve)
        XCTAssertTrue(n.trusted)
        XCTAssertNil(n.pick)
        XCTAssertFalse(n.early)
    }

    func testProgressMovesTheWindowAndShortRangesStartAtTheRider() {
        let r = route(km: 300)
        guard let a = need(RefuelPlanner.need(estimate: estimate(150), route: r, progressM: 50_000)) else { return }
        XCTAssertEqual(a.window, RefuelWindow(startM: 140_000, endM: 200_000))
        guard let b = need(RefuelPlanner.need(estimate: estimate(40), route: r, progressM: 100_000)) else { return }
        XCTAssertEqual(b.window, RefuelWindow(startM: 100_000, endM: 140_000))
        XCTAssertNil(RefuelPlanner.fallbackSearch(b), "nothing before a window that starts at the rider")
        XCTAssertEqual(RefuelPlanner.fallbackSearch(a), 80_000 ... 140_000)
        guard let c = need(RefuelPlanner.need(estimate: estimate(200), route: r, progressM: 20_000)) else { return }
        XCTAssertEqual(c.window, RefuelWindow(startM: 160_000, endM: 220_000))
        XCTAssertEqual(RefuelPlanner.fallbackSearch(c), 100_000 ... 160_000)
        guard let d = need(RefuelPlanner.need(estimate: estimate(100), route: r, progressM: 20_000)) else { return }
        XCTAssertEqual(RefuelPlanner.fallbackSearch(d), 20_000 ... 60_000, "never behind the rider")
    }

    func testReserveUsesTheReserveRange() {
        let reserve = FuelEstimate(state: .reserve, kmPerL: 20, kmPerLSource: .seed, fullRangeToReserveKm: 300)
        let r = route(km: 300)
        guard let n = need(RefuelPlanner.need(estimate: reserve, route: r, progressM: 10_000)) else { return }
        XCTAssertTrue(n.onReserve)
        XCTAssertEqual(n.window, RefuelWindow(startM: 10_000, endM: 40_000))
        guard let m = need(RefuelPlanner.need(estimate: reserve, route: r, progressM: 10_000, reserveRangeKm: 55)) else { return }
        XCTAssertEqual(m.window, RefuelWindow(startM: 10_000, endM: 65_000))
        // On reserve even a short remaining route gets a plan.
        guard let s = need(RefuelPlanner.need(estimate: reserve, route: route(km: 5))) else { return }
        XCTAssertTrue(s.tight)
        XCTAssertEqual(s.window, RefuelWindow(startM: 0, endM: 5_000))
    }

    func testUnknownCases() {
        let r = route(km: 300)
        XCTAssertEqual(RefuelPlanner.need(estimate: .unknown(.noProfile), route: r), .unknown)
        XCTAssertEqual(RefuelPlanner.need(estimate: FuelEstimate(state: .checkRefuel(kmSinceAnchor: 400)), route: r), .unknown)
        XCTAssertEqual(RefuelPlanner.need(estimate: estimate(100), route: route(km: 300, label: "Direct")), .unknown)
        let one = RefuelRoute(Route(points: [TrackPoint(lat: 0, lon: 0)], distanceM: 0, durationSec: 0))
        XCTAssertEqual(RefuelPlanner.need(estimate: estimate(100), route: one), .unknown)
        guard let aged = need(RefuelPlanner.need(estimate: estimate(100, aged: .old(days: 40)), route: r)) else { return }
        XCTAssertFalse(aged.trusted)
    }

    func testRouterMetresScaleThePolyline() {
        let r = route(km: 100, distanceM: 120_000)
        XCTAssertEqual(r.lengthM, 120_000, accuracy: 1e-6)
        XCTAssertEqual(r.routeMetres(fromPolylineM: 50_000), 60_000, accuracy: 1)
        XCTAssertEqual(r.routeMetres(fromPolylineM: 500_000), 120_000, accuracy: 1e-6)
        let s = RefuelPlanner.project([station("A", km: 50, offM: 400)], on: r)
        XCTAssertEqual(s.first?.alongM ?? 0, 60_000, accuracy: 5)
        XCTAssertEqual(s.first?.offRouteM ?? 0, 400, accuracy: 2)
    }

    // MARK: Stations and the pick

    func testProjection() {
        let r = route(km: 300)
        let s = RefuelPlanner.project([station("A", km: 150.4, offM: 500)], on: r)
        XCTAssertEqual(s.count, 1)
        XCTAssertEqual(s[0].alongM, 150_400, accuracy: 5)
        XCTAssertEqual(s[0].offRouteM, 500, accuracy: 2)
        XCTAssertEqual(s[0].detourM, 1_000, accuracy: 4)
        // Only segments of the searched stretch (± 2 km) count: a station far from it lands far off the route
        // (and outside any corridor) instead of on the part of the route near it.
        let far = RefuelPlanner.project([station("B", km: 10, offM: 0)], on: r, range: 140_000 ... 200_000)
        XCTAssertGreaterThan(far.first?.offRouteM ?? 0, 100_000)
        XCTAssertEqual(far.first?.alongM ?? 0, 138_000, accuracy: 1)
        XCTAssertTrue(RefuelPlanner.project([Place(name: "bad", lat: .nan, lon: 0)], on: r).isEmpty)
    }

    func testPickSmallestDetourEarliestAmongEqualsWithBackups() {
        let r = route(km: 300)
        guard let n = need(RefuelPlanner.need(estimate: estimate(200), route: r, progressM: 10_000)) else { return }
        XCTAssertEqual(n.window, RefuelWindow(startM: 150_000, endM: 210_000))
        let places = [
            station("behind", km: 5, offM: 50),          // behind the rider
            station("before", km: 120, offM: 100),       // reachable, before the window
            station("far", km: 155, offM: 2_000),        // outside the corridor
            station("bigDetour", km: 160, offM: 1_000),  // detour 2 000
            station("good", km: 170, offM: 300),         // detour 600
            station("almost", km: 180, offM: 200),       // detour 400: within 250 of the least, later
            station("late", km: 205, offM: 100),         // detour 200, the least
            station("tooLate", km: 209.95, offM: 100),   // the way in passes the reserve
        ]
        let p = RefuelPlanner.plan(n, route: r, places: places)
        // Least detour 200 (late): equal within 250 m → good (600)? no: 600 > 450. almost (400) ≤ 450 → earliest.
        XCTAssertEqual(p.options.map(\.station.place.name), ["almost", "late", "good"])
        XCTAssertEqual(p.pick?.inWindow, true)
        XCTAssertFalse(p.early)
        XCTAssertEqual(p.options.map(\.lastChance), [false, true, false])
    }

    func testEarlyWhenTheWindowHasNoStation() {
        let r = route(km: 300)
        guard let n = need(RefuelPlanner.need(estimate: estimate(200), route: r)) else { return }
        let p = RefuelPlanner.plan(n, route: r, places: [station("a", km: 100, offM: 100), station("b", km: 120, offM: 900)])
        XCTAssertEqual(p.options.map(\.station.place.name), ["b", "a"])
        XCTAssertTrue(p.early)
        XCTAssertEqual(p.pick?.lastChance, true)
        XCTAssertEqual(RefuelPlanner.plan(n, route: r, places: []).options, [])
    }

    func testOneStationPerPlaceAndAtMostThreeOptions() {
        let r = route(km: 300)
        guard let n = need(RefuelPlanner.need(estimate: estimate(200), route: r)) else { return }
        let node = station("node", km: 150, offM: 100)
        let way = Place(name: "way", lat: node.lat + 0.0003, lon: node.lon, category: "fuel") // ~33 m away
        let p = RefuelPlanner.plan(n, route: r, places: [node, way] + (0 ..< 6).map { station("s\($0)", km: 160 + Double($0) * 5, offM: 100) })
        XCTAssertEqual(p.options.count, 3)
        XCTAssertEqual(p.pick?.station.place.name, "node")
        XCTAssertFalse(p.options.contains { $0.station.place.name == "way" })
    }

    // MARK: Search

    func testQueryPolylineFollowsTheStretch() {
        let r = route(km: 300)
        let pts = RefuelPlanner.queryPolyline(r, range: 140_000 ... 200_000)
        XCTAssertEqual(pts.first?.lon ?? 0, 140_000 / Self.mPerDegLon, accuracy: 1e-9)
        XCTAssertEqual(pts.last?.lon ?? 0, 200_000 / Self.mPerDegLon, accuracy: 1e-9)
        XCTAssertEqual(pts.count, 31, "one vertex every 2 km plus both ends")
        let long = RefuelPlanner.queryPolyline(route(km: 600), range: 0 ... 600_000)
        XCTAssertLessThanOrEqual(long.count, RefuelPolicy.standard.maxQueryPoints)
        XCTAssertEqual(long.last?.lon ?? 0, 600_000 / Self.mPerDegLon, accuracy: 1e-9)
    }

    func testFuelAlongQueryText() {
        let q = OverpassClient.fuelAlongQuery(polyline: [TrackPoint(lat: 4.60012, lon: -74.08049),
                                                         TrackPoint(lat: 4.60031, lon: -74.08011),
                                                         TrackPoint(lat: 4.71, lon: -74.12)],
                                              radiusM: 1_500, maxResults: 150)
        XCTAssertEqual(q, """
        [out:json][timeout:25];
        (
          node["amenity"="fuel"](around:1500,4.6,-74.08,4.71,-74.12);
          way["amenity"="fuel"](around:1500,4.6,-74.08,4.71,-74.12);
        );
        out center 150;
        """)
        XCTAssertNil(OverpassClient.fuelAlongQuery(polyline: [], radiusM: 1_500, maxResults: 150))
        XCTAssertNil(OverpassClient.fuelAlongQuery(polyline: [TrackPoint(lat: .nan, lon: 0)], radiusM: 1_500, maxResults: 150))
    }

    func testFuelAlongParsesStations() async throws {
        let c = NavFakeHTTPClient { _ in .navOK(fixture: "overpass_fuel.json") }
        let got = try await OverpassClient(http: c).fuelAlong(polyline: [TrackPoint(lat: 44.4268, lon: 26.1025),
                                                                          TrackPoint(lat: 44.44, lon: 26.11)])
        XCTAssertFalse(got.isEmpty)
        XCTAssertTrue(got.allSatisfy { $0.category == "fuel" })
        XCTAssertEqual(c.requests.count, 1)
        XCTAssertTrue(c.requests[0].navBodyText.contains("around%3A1500%2C44.427%2C26.103%2C44.44%2C26.11"))
    }
}
