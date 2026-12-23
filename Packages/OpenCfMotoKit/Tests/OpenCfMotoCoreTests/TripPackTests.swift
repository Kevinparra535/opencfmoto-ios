// SPDX-License-Identifier: AGPL-3.0-or-later
// Trip pack (docs/spec/navigation-dash.md §15 «Trip pack»): the tiles along the route by zoom band and budget,
// the station stretches, and the speed limits along the route fetched once and answered without the network.

import Foundation
import XCTest
@testable import OpenCfMotoCore

final class TripPackTests: XCTestCase {
    /// A synthetic road: `km` long, heading north-east from a fake origin with a gentle zigzag.
    static func route(km: Double, from origin: TrackPoint = TrackPoint(lat: 44.30, lon: 26.00)) -> [TrackPoint] {
        var out: [TrackPoint] = []
        let stepM = 200.0
        let n = Int(km * 1000 / stepM)
        for i in 0 ... n {
            let d = Double(i) * stepM
            let lat = origin.lat + d * 0.7 / GeoMath.metresPerDegree
            let lon = origin.lon + (d * 0.7 + 400 * sin(d / 3_000)) / (GeoMath.metresPerDegree * cos(origin.lat * .pi / 180))
            out.append(TrackPoint(lat: lat, lon: lon))
        }
        return out
    }

    func testTileNumbersMatchWebMercator() {
        XCTAssertEqual(TripPackPlanner.tileX(lon: 0, zoom: 1), 1)
        XCTAssertEqual(TripPackPlanner.tileY(lat: 0, zoom: 1), 1)
        XCTAssertEqual(TripPackPlanner.tileX(lon: -180, zoom: 4), 0)
        XCTAssertEqual(TripPackPlanner.tileX(lon: 180, zoom: 4), 15) // clamped to the last column
        XCTAssertEqual(TripPackPlanner.tileY(lat: 89, zoom: 4), 0)
        XCTAssertEqual(TripPackPlanner.tileY(lat: -89, zoom: 4), 15)
        // Same tile MapProjection draws: world pixel / 256.
        let p = GeoPoint(lat: 44.4268, lon: 26.1025)
        let w = MapProjection.worldPoint(p, zoom: 16)
        XCTAssertEqual(TripPackPlanner.tileX(lon: p.lon, zoom: 16), Int(w.x / 256))
        XCTAssertEqual(TripPackPlanner.tileY(lat: p.lat, zoom: 16), Int(w.y / 256))
    }

    func testEveryRoutePointIsCoveredAtEveryBandZoom() {
        let r = Self.route(km: 40)
        let plan = TripPackPlanner.tiles(route: r)
        XCTAssertNil(plan.coveredM)
        XCTAssertEqual(plan.droppedZooms, [])
        let set = Set(plan.tiles)
        XCTAssertEqual(set.count, plan.tiles.count, "no duplicates")
        for band in TripPackPolicy.standard.bands {
            for p in r {
                let t = TripPackTile(z: band.zoom, x: TripPackPlanner.tileX(lon: p.lon, zoom: band.zoom),
                                     y: TripPackPlanner.tileY(lat: p.lat, zoom: band.zoom))
                XCTAssertTrue(set.contains(t), "z\(band.zoom) misses a route point")
            }
        }
    }

    func testTheStartOfTheRouteComesFirst() {
        let r = Self.route(km: 60)
        let plan = TripPackPlanner.tiles(route: r)
        func index(_ p: TrackPoint, _ z: Int) -> Int? {
            plan.tiles.firstIndex(of: TripPackTile(z: z, x: TripPackPlanner.tileX(lon: p.lon, zoom: z),
                                                   y: TripPackPlanner.tileY(lat: p.lat, zoom: z)))
        }
        XCTAssertEqual(plan.tiles.first?.z, 16, "the riding zoom of the first stretch first")
        XCTAssertLessThan(index(r[0], 12)!, index(r[r.count - 1], 16)!, "every band of the first stretch before the end")
        XCTAssertLessThan(index(r[0], 17)!, index(r[r.count - 1], 16)!, "z17 at the start before z16 at the end")
        XCTAssertLessThan(index(r[r.count / 2], 16)!, index(r[r.count - 1], 16)!)
    }

    func testABudgetCutsTheFirstBandAtTheStartAndDropsTheRest() {
        let r = Self.route(km: 80)
        var policy = TripPackPolicy.standard
        policy.maxTiles = 120
        let plan = TripPackPlanner.tiles(route: r, policy: policy)
        XCTAssertEqual(plan.tiles.count, 120)
        XCTAssertTrue(plan.tiles.allSatisfy { $0.z == 16 })
        XCTAssertEqual(plan.droppedZooms, [16, 14, 12, 17, 15])
        let covered = try? XCTUnwrap(plan.coveredM)
        XCTAssertNotNil(covered)
        XCTAssertGreaterThan(covered ?? 0, 0)
        XCTAssertLessThan(covered ?? .infinity, 80_000)
    }

    func testABandThatDoesNotFitIsDroppedAndSmallerOnesStillCome() {
        let r = Self.route(km: 30)
        let full = TripPackPlanner.tiles(route: r)
        let z17 = full.tiles.filter { $0.z == 17 }.count
        var policy = TripPackPolicy.standard
        policy.maxTiles = full.tiles.count - z17 + z17 / 2 // room for everything but z17
        let plan = TripPackPlanner.tiles(route: r, policy: policy)
        XCTAssertEqual(plan.droppedZooms, [17])
        XCTAssertNil(plan.coveredM)
        XCTAssertFalse(plan.tiles.contains { $0.z == 17 })
        XCTAssertTrue(plan.tiles.contains { $0.z == 15 }, "z15 comes after z17 in the policy and still fits")
    }

    func testUntrustedPointsAndEmptyRoutes() {
        XCTAssertEqual(TripPackPlanner.tiles(route: []).tiles, [])
        let bad = [TrackPoint(lat: .nan, lon: 1), TrackPoint(lat: 91, lon: 0), TrackPoint(lat: 0, lon: .infinity)]
        XCTAssertEqual(TripPackPlanner.tiles(route: bad).tiles, [])
        let one = TripPackPlanner.tiles(route: [TrackPoint(lat: 44.4, lon: 26.1)] + bad)
        XCTAssertFalse(one.tiles.isEmpty)
        var policy = TripPackPolicy.standard
        policy.maxTiles = 0
        XCTAssertEqual(TripPackPlanner.tiles(route: Self.route(km: 5), policy: policy).tiles, [])
    }

    /// The standard policy keeps a long day's ride inside the budget (and says how much it costs).
    func testTheStandardBudgetFitsALongRide() {
        for km in [100.0, 300.0] {
            let plan = TripPackPlanner.tiles(route: Self.route(km: km))
            let byZoom = Dictionary(grouping: plan.tiles, by: \.z).mapValues(\.count)
            print("trip pack \(Int(km)) km: \(plan.tiles.count) tiles \(byZoom.sorted { $0.key < $1.key }) dropped \(plan.droppedZooms)")
            XCTAssertLessThanOrEqual(plan.tiles.count, TripPackPolicy.standard.maxTiles)
            XCTAssertNil(plan.coveredM, "\(Int(km)) km: the riding zoom covers the whole route")
        }
        let short = TripPackPlanner.tiles(route: Self.route(km: 100))
        XCTAssertEqual(short.droppedZooms, [], "100 km gets every band")
    }

    func testStationStretchesCoverTheRoute() {
        let ranges = TripPackPlanner.stationRanges(lengthM: 400_000)
        XCTAssertEqual(ranges.first?.lowerBound, 0)
        XCTAssertEqual(ranges.last?.upperBound, 400_000)
        for (a, b) in zip(ranges, ranges.dropFirst()) { XCTAssertEqual(a.upperBound, b.lowerBound) }
        XCTAssertEqual(TripPackPlanner.stationRanges(lengthM: 0), [])
        XCTAssertEqual(TripPackPlanner.stationRanges(lengthM: .nan), [])
    }
}

final class SpeedLimitCorridorTests: XCTestCase {
    private func way(_ label: String, _ pts: [TrackPoint]) -> SpeedLimitWay {
        SpeedLimitWay(limit: SpeedLimit(kmh: SpeedLimitParsing.parseMaxspeedKmh(label), label: label), points: pts)
    }

    /// A straight road east along a fake latitude, `km` long.
    private func road(km: Double, lat: Double = 44.40, lon0: Double = 26.00) -> [TrackPoint] {
        let mLon = GeoMath.metresPerDegree * cos(lat * .pi / 180)
        return stride(from: 0.0, through: km * 1000, by: 250).map { TrackPoint(lat: lat, lon: lon0 + $0 / mLon) }
    }

    func testQueryAndStretches() {
        let q = SpeedLimitCorridor.query(polyline: [TrackPoint(lat: 44.123456, lon: 26.654321), TrackPoint(lat: 44.2, lon: 26.7)])
        XCTAssertEqual(q, """
        [out:json][timeout:25];
        way(around:30,44.12346,26.65432,44.2,26.7)["maxspeed"];
        out tags geom;
        """)
        XCTAssertNil(SpeedLimitCorridor.query(polyline: [TrackPoint(lat: .nan, lon: 0)]))
        let s = SpeedLimitCorridor.stretches(lengthM: 60_000)
        XCTAssertEqual(s, [0 ... 25_000, 25_000 ... 50_000, 50_000 ... 60_000])
    }

    func testPolylineThinsButKeepsTheEnds() {
        let r = road(km: 3)
        let full = GeoMath.pathLength(r)
        let p = SpeedLimitCorridor.polyline(r, range: 500 ... 2_500)
        XCTAssertEqual(GeoMath.haversineM(p.first!.lat, p.first!.lon, r[0].lat, r[0].lon), 500, accuracy: 1)
        XCTAssertEqual(GeoMath.haversineM(p.last!.lat, p.last!.lon, r[0].lat, r[0].lon), 2_500, accuracy: 1)
        XCTAssertGreaterThan(full, 2_900)
        for (a, b) in zip(p, p.dropFirst()).dropLast() { // the end point may follow the last vertex closely
            XCTAssertGreaterThanOrEqual(GeoMath.haversineM(a.lat, a.lon, b.lat, b.lon), SpeedLimitCorridor.vertexSpacingM - 0.5)
        }
    }

    func testParseKeepsWaysWithALimitAndAGeometry() {
        let json = """
        {"elements":[
          {"type":"way","tags":{"maxspeed":"80"},"geometry":[{"lat":44.4,"lon":26.0},{"lat":44.4,"lon":26.01}]},
          {"type":"way","tags":{"maxspeed":" "},"geometry":[{"lat":44.4,"lon":26.0}]},
          {"type":"way","tags":{"maxspeed":"30 mph"},"geometry":[]},
          {"type":"way","tags":{"maxspeed":"RO:urban"},"geometry":[{"lat":44.5,"lon":26.0},{"lat":"x","lon":1}]}
        ]}
        """
        let ways = SpeedLimitCorridor.parse(try! NavJSON.parse(Data(json.utf8)))
        XCTAssertEqual(ways.count, 2)
        XCTAssertEqual(ways[0].limit, SpeedLimit(kmh: 80, label: "80"))
        XCTAssertEqual(ways[0].points.count, 2)
        XCTAssertEqual(ways[1].limit.label, "RO:urban")
        XCTAssertEqual(ways[1].points.count, 1)
    }

    func testEachCellTakesTheNearestWayOrADash() {
        let r = road(km: 2)
        let mLat = GeoMath.metresPerDegree
        // The road itself (80) for its first kilometre, a parallel street 12 m away (30) along all of it, and
        // one 120 m away (50) that must never match.
        let first = Array(r.prefix(5))
        let street = r.map { TrackPoint(lat: $0.lat + 12 / mLat, lon: $0.lon) }
        let far = r.map { TrackPoint(lat: $0.lat - 120 / mLat, lon: $0.lon) }
        let cells = SpeedLimitCorridor.cells(route: r, range: 0 ... 2_000,
                                             ways: [way("30", street), way("80", first), way("50", far)])
        XCTAssertFalse(cells.isEmpty)
        XCTAssertFalse(cells.values.contains { $0.label == "50" })
        let startKey = SpeedLimitService.cacheKey(lat: r[1].lat, lon: r[1].lon)
        XCTAssertEqual(cells[startKey]?.label, "80", "on the road beats a street 12 m away")
        let endKey = SpeedLimitService.cacheKey(lat: r[7].lat, lon: r[7].lon)
        XCTAssertEqual(cells[endKey]?.label, "30", "past the end of the 80 way the street is the nearest")
        // Every cell the route crosses is packed: a lookup anywhere on it never needs the network.
        for p in r { XCTAssertNotNil(cells[SpeedLimitService.cacheKey(lat: p.lat, lon: p.lon)]) }
        // No way near → the hidden sign, as a live lookup that finds nothing.
        let none = SpeedLimitCorridor.cells(route: r, range: 0 ... 2_000, ways: [way("50", far)])
        XCTAssertTrue(none.values.allSatisfy { $0 == SpeedLimit(kmh: nil, label: "—") })
    }

    func testCellsStayInsideTheRange() {
        let r = road(km: 3)
        let cells = SpeedLimitCorridor.cells(route: r, range: 1_000 ... 2_000, ways: [way("90", r)])
        XCTAssertNil(cells[SpeedLimitService.cacheKey(lat: r[0].lat, lon: r[0].lon)])
        XCTAssertNotNil(cells[SpeedLimitService.cacheKey(lat: r[6].lat, lon: r[6].lon)])
        XCTAssertNil(cells[SpeedLimitService.cacheKey(lat: r[12].lat, lon: r[12].lon)])
    }

    func testPackedCellsAnswerWithoutTheNetwork() async throws {
        let calls = Locked(0)
        let http = NavFakeHTTPClient { req in
            calls.set(calls.current + 1)
            if req.navBodyText.contains("geom") { // form-encoded: out+tags+geom
                let json = """
                {"elements":[{"type":"way","tags":{"maxspeed":"60"},
                  "geometry":[{"lat":44.4,"lon":26.0},{"lat":44.4,"lon":26.05}]}]}
                """
                return .navOK(Data(json.utf8))
            }
            throw NavFakeNetworkError("offline")
        }
        let r = road(km: 3)
        let ways = try await OverpassClient(http: http).maxspeedAlong(polyline: SpeedLimitCorridor.polyline(r, range: 0 ... 3_000))
        XCTAssertEqual(ways.count, 1)
        let svc = SpeedLimitService(http: http, clock: NavManualClock(0))
        svc.pack(SpeedLimitCorridor.cells(route: r, range: 0 ... 3_000, ways: ways))
        XCTAssertFalse(svc.packedCells.isEmpty)
        let before = calls.current
        let hit = await svc.lookup(lat: r[4].lat, lon: r[4].lon)
        XCTAssertEqual(hit, SpeedLimit(kmh: 60, label: "60"))
        XCTAssertEqual(calls.current, before, "a packed cell never reaches the network")
        // Off the route: the live lookup (offline here → hidden sign).
        let off = await svc.lookup(lat: 45.0, lon: 27.0)
        XCTAssertEqual(off.label, "—")
        XCTAssertEqual(calls.current, before + 1)
        svc.clearPacked()
        XCTAssertTrue(svc.packedCells.isEmpty)
    }
}
