// SPDX-License-Identifier: AGPL-3.0-or-later
// Keeping off motorways, tolls, unpaved roads and ferries, and the road with more curves. The answers imitate what
// valhalla1.openstreetmap.de gives (checked against it: `exclude_*` work there in spite of its warning, a road that
// cannot be is HTTP 400, and the only paved way between two towns may be 10 000 km long).

import Foundation
import XCTest
@testable import OpenCfMotoCore

final class RouteAvoidsTests: XCTestCase {
    private let a = GeoPoint(lat: 5.0, lon: -74.0)
    private let b = GeoPoint(lat: 5.9, lon: -74.0) // 100 km

    /// A Valhalla answer: a straight road of `km` with one stretch per flag.
    private static func trip(km: Double, minutes: Double = 60, flags: [(String, Double)] = [], summary: [String: Bool] = [:]) -> Data {
        let shape = PolylineCodec.encode([GeoPoint(lat: 5, lon: -74), GeoPoint(lat: 5.4, lon: -74), GeoPoint(lat: 5.9, lon: -74)], precision: 6)
        var ms: [[String: Any]] = [["type": 1, "length": km - flags.map(\.1).reduce(0, +), "begin_shape_index": 0, "street_names": ["Vía"]]]
        for (f, l) in flags { ms.append(["type": f == "ferry" ? 28 : 8, "length": l, "begin_shape_index": 1, f: true]) }
        ms.append(["type": 4, "length": 0, "begin_shape_index": 2])
        var s: [String: Any] = ["length": km, "time": minutes * 60]
        for (k, v) in summary { s[k] = v }
        let trip: [String: Any] = ["legs": [["shape": shape, "summary": s, "maneuvers": ms]], "summary": s]
        return try! JSONSerialization.data(withJSONObject: ["trip": trip])
    }

    private static func isValhalla(_ r: HTTPRequest) -> Bool { r.navURLText.contains("valhalla1") }

    private func body(_ o: RouteOptions, leastOf: Set<RoadKind> = []) -> [String: Any] {
        let text = ValhallaRouter.requestBody(from: a, to: b, options: o, leastOf: leastOf).jsonString
        return try! JSONSerialization.jsonObject(with: Data(text.utf8)) as! [String: Any]
    }

    private func costing(_ o: RouteOptions, leastOf: Set<RoadKind> = []) -> (String, NSDictionary) {
        let j = body(o, leastOf: leastOf)
        let c = j["costing"] as! String
        return (c, (j["costing_options"] as! [String: Any])[c] as! NSDictionary)
    }

    // MARK: What is asked

    func testEachThingToKeepOffIsExcluded() {
        XCTAssertEqual(costing(RouteOptions(avoidFerries: true)).0, "auto")
        XCTAssertEqual(costing(RouteOptions(avoidFerries: true)).1, ["shortest": false, "exclude_ferries": true, "use_ferry": 0])
        XCTAssertEqual(costing(RouteOptions(avoidUnpaved: true)).1, ["shortest": false, "exclude_unpaved": true])
        // The motorcycle knows no `exclude_unpaved`: the car's profile, with motorways out too.
        let both = costing(RouteOptions(avoidHighways: true, avoidUnpaved: true))
        XCTAssertEqual(both.0, "auto")
        XCTAssertEqual(both.1, ["shortest": false, "exclude_highways": true, "exclude_unpaved": true])
    }

    func testMoreCurvesMeansFewerBigRoadsNeverTrails() {
        let curvy = costing(RouteOptions(curvy: true))
        XCTAssertEqual(curvy.0, "motorcycle")
        XCTAssertEqual(curvy.1, ["shortest": false, "use_highways": 0.2])
        let paved = costing(RouteOptions(avoidUnpaved: true, curvy: true))
        XCTAssertEqual(paved.0, "auto")
        XCTAssertEqual(paved.1, ["shortest": false, "use_highways": 0.2, "exclude_unpaved": true])
    }

    func testWhatHasNoOtherWayIsKeptToTheLeast() {
        XCTAssertEqual(costing(RouteOptions(), leastOf: [.toll, .ferry, .unpaved, .motorway]).1,
                       ["shortest": false, "use_highways": 0.2, "use_tolls": 0, "toll_booth_penalty": 600, "use_ferry": 0])
    }

    func testOrsKeepsOffFerriesAndIsNotAskedForUnpavedRoads() async {
        let ors = OrsRouter.requestBody(from: a, to: b, options: RouteOptions(avoidTolls: true, avoidFerries: true), alternatives: false).jsonString
        XCTAssertTrue(ors.contains(#""avoid_features":["tollways","ferries"]"#), ors)
        let client = NavFakeHTTPClient { _ in .navOK(Self.trip(km: 110)) }
        let r = await RouteOrchestrator(http: client, orsApiKey: "k").alternatives(from: a, to: b, options: RouteOptions(avoidUnpaved: true))
        XCTAssertTrue(r.avoidHonored)
        XCTAssertTrue(client.requests.allSatisfy(Self.isValhalla))
    }

    // MARK: What the road is made of

    func testTheRoadSaysWhatItHas() throws {
        func use(_ d: Data) throws -> RouteRoadUse? { try ValhallaRouter.parse(d, options: RouteOptions()).first?.roadUse }
        XCTAssertEqual(try use(Self.trip(km: 100)), RouteRoadUse(motorway: .absent, toll: .absent, unpaved: .absent, ferry: .absent))
        XCTAssertEqual(try use(Self.trip(km: 100, flags: [("highway", 40), ("toll", 30), ("rough", 20), ("ferry", 5)])),
                       RouteRoadUse(motorway: .metres(40_000), toll: .present, unpaved: .present, ferry: .metres(5_000)))
        let named = Self.trip(km: 100).withText("\"Vía\"", "\"A 62\"")
        XCTAssertEqual(try use(named)?.motorway, .absent, "a name does not make a motorway")
        XCTAssertEqual(try use(Self.trip(km: 100, summary: ["has_toll": true, "has_ferry": true]))?.ferry, .present)
    }

    func testTheRoadIsMeasuredStretchByStretch() async throws {
        let edges = #"{"edges":[{"length":60.5,"road_class":"motorway","toll":true},{"length":9.25,"unpaved":true,"road_class":"secondary"},{"length":4,"use":"ferry"},{"length":0.1,"toll":true}]}"#
        let client = NavFakeHTTPClient { _ in .navOK(Data(edges.utf8)) }
        // 222 km: two questions.
        let route = Route(points: (0 ... 20).map { TrackPoint(lat: 5 + Double($0) * 0.1, lon: -74) }, distanceM: 222_000, durationSec: 9_000)
        let use = try await ValhallaRouter(http: client).roadUse(of: route)
        XCTAssertEqual(client.requests.count, 2)
        XCTAssertEqual(use, RouteRoadUse(motorway: .metres(121_000), toll: .metres(121_200), unpaved: .metres(18_500), ferry: .metres(8_000)))
        let sent = client.requests.map { NavGJ(try! JSONSerialization.jsonObject(with: Data($0.navBodyText.utf8))) }
        XCTAssertEqual(sent[0]["shape_match"].string, "walk_or_snap")
        let pieces = sent.map { PolylineCodec.decode($0["encoded_polyline"].string ?? "", precision: 6) }
        XCTAssertEqual(pieces[0].last, pieces[1].first, "nothing left between them")
        XCTAssertEqual(pieces[0].count + pieces[1].count, 22)
        // A toll marked only at its booth says nothing in metres.
        let booth = NavFakeHTTPClient { _ in .navOK(Data(#"{"edges":[{"length":0.05,"toll":true},{"length":50}]}"#.utf8)) }
        let short = Route(points: [TrackPoint(lat: 5, lon: -74), TrackPoint(lat: 5.4, lon: -74)], distanceM: 50_050, durationSec: 3_000)
        let boothUse = try await ValhallaRouter(http: booth).roadUse(of: short)
        XCTAssertEqual(boothUse, RouteRoadUse(motorway: .absent, toll: .present, unpaved: .absent, ferry: .absent))
        let nothing = NavFakeHTTPClient { _ in .navOK(Data(#"{"edges":[]}"#.utf8)) }
        do { _ = try await ValhallaRouter(http: nothing).roadUse(of: short); XCTFail("no edges is not «nothing on the way»") } catch {}
    }

    // MARK: When there is no other way

    /// Answers by what is excluded in the question.
    private func client(_ answer: @escaping @Sendable (_ excluded: Set<String>) -> Data?) -> NavFakeHTTPClient {
        NavFakeHTTPClient { r in
            guard Self.isValhalla(r) else { throw NavFakeNetworkError() }
            let t = r.navBodyText
            let out = Set(["exclude_highways", "exclude_tolls", "exclude_ferries", "exclude_unpaved"].filter(t.contains))
            return answer(out).map { .navOK($0) } ?? HTTPResponse(status: 400, body: Data(#"{"error_code":442}"#.utf8))
        }
    }

    func testAnIslandIsReachedByFerryAndItSaysSo() async {
        let c = client { $0.contains("exclude_ferries") ? nil : Self.trip(km: 37, flags: [("ferry", 11.8)]) }
        let r = await RouteOrchestrator(http: c).planRoute(from: a, to: b, vias: [], options: RouteOptions(avoidFerries: true))
        XCTAssertFalse(r.avoidHonored)
        XCTAssertEqual(r.route.roadUse?.ferry, .metres(11_800))
        XCTAssertEqual(c.requests.count, 2)
        XCTAssertTrue(c.requests[1].navBodyText.contains(#""use_ferry":0"#))
        // Going there without a plan, it warns.
        let p = await RouteOrchestrator(http: c).alternatives(from: a, to: b, options: RouteOptions(avoidFerries: true))
        XCTAssertFalse(p.avoidHonored)
        XCTAssertEqual(p.warning, RouteOrchestrator.warningNoOtherWay)
        XCTAssertFalse(p.routes.isEmpty)
    }

    func testOnlyWhatCannotBeKeptOffIsGivenUp() async {
        let c = client { $0.contains("exclude_ferries") ? nil : Self.trip(km: 120, flags: [("ferry", 6)]) }
        let all = RouteOptions(avoidTolls: true, avoidHighways: true, avoidFerries: true, avoidUnpaved: true)
        let r = await RouteOrchestrator(http: c).valhallaKeepingOff(from: a, to: b, opts: all, vias: [], alternatives: 0, label: "")
        XCTAssertEqual(r.left, [.ferry])
        let last = c.requests.last?.navBodyText ?? ""
        for kept in ["exclude_highways", "exclude_tolls", "exclude_unpaved"] { XCTAssertTrue(last.contains(kept), kept) }
        XCTAssertEqual(c.requests.count, 4, "everything, without motorways, without tolls, without ferries")
    }

    func testAnAbsurdDetourIsNoOtherWay() async {
        let c = client { $0.isEmpty ? Self.trip(km: 135, flags: [("rough", 107)]) : Self.trip(km: 10_228) }
        let r = await RouteOrchestrator(http: c).planRoute(from: a, to: b, vias: [], options: RouteOptions(avoidUnpaved: true))
        XCTAssertFalse(r.avoidHonored)
        XCTAssertEqual(r.route.distanceM, 135_000, accuracy: 1)
        XCTAssertEqual(r.route.roadUse?.unpaved, .present)
    }

    func testALongDetourThatMakesSenseIsKept() async {
        // Round a fjord: long for the straight line, not for the road without keeping off anything.
        let c = client { $0.isEmpty ? Self.trip(km: 260) : Self.trip(km: 420) }
        let r = await RouteOrchestrator(http: c).planRoute(from: a, to: b, vias: [], options: RouteOptions(avoidFerries: true))
        XCTAssertTrue(r.avoidHonored)
        XCTAssertEqual(r.route.distanceM, 420_000, accuracy: 1)
    }

    func testAServerThatIgnoresTheExclusionIsNotBelieved() async {
        let c = client { _ in Self.trip(km: 110, flags: [("toll", 62)]) }
        let r = await RouteOrchestrator(http: c).planRoute(from: a, to: b, vias: [], options: RouteOptions(avoidTolls: true))
        XCTAssertFalse(r.avoidHonored)
        // The start or the end of the way may be unpaved: that is still kept off.
        let d = client { _ in Self.trip(km: 110, flags: [("rough", 2), ("highway", 0.4)]) }
        let q = await RouteOrchestrator(http: d).planRoute(from: a, to: b, vias: [], options: RouteOptions(avoidHighways: true, avoidUnpaved: true))
        XCTAssertTrue(q.avoidHonored)
    }

    // MARK: The road of a plan

    func testAPlanAsksValhallaFirstAndTheOtherRouterOnlyOnceItFails() async {
        let up = client { _ in Self.trip(km: 110) }
        let r = await RouteOrchestrator(http: up).planRoute(from: a, to: b, vias: [], options: RouteOptions())
        XCTAssertTrue(r.avoidHonored)
        XCTAssertNotNil(r.route.roadUse)
        XCTAssertEqual(up.requests.count, 1)

        let down = NavFakeHTTPClient { r in
            if Self.isValhalla(r) { throw NavFakeNetworkError("valhalla down") }
            return .navOK(fixture: "osrm_reroute.json")
        }
        for (options, honored) in [(RouteOptions(), true), (RouteOptions(curvy: true), true), (RouteOptions(avoidUnpaved: true), false)] {
            let before = down.requests.filter(Self.isValhalla).count
            let q = await RouteOrchestrator(http: down).planRoute(from: a, to: b, vias: [], options: options)
            XCTAssertEqual(q.avoidHonored, honored)
            XCTAssertFalse(q.route.isDirectFallback)
            XCTAssertNil(q.route.roadUse, "that router does not say")
            XCTAssertEqual(down.requests.filter(Self.isValhalla).count - before, 1, "not asked twice")
        }
    }

    // MARK: Kept

    func testOptionsOfAnOlderTripStillRead() throws {
        let old = #"{"mode":"FAST","avoidTolls":true,"avoidHighways":false,"maxAlternatives":4,"circuitKm":60}"#
        XCTAssertEqual(try JSONDecoder().decode(RouteOptions.self, from: Data(old.utf8)), RouteOptions(avoidTolls: true))
        let all = RouteOptions(avoidTolls: true, avoidFerries: true, avoidUnpaved: true, curvy: true)
        XCTAssertEqual(try JSONDecoder().decode(RouteOptions.self, from: JSONEncoder().encode(all)), all)
        var o = RouteOptions(curvy: true)
        o.avoids = Set(RoadKind.allCases)
        XCTAssertEqual(o, RouteOptions(avoidTolls: true, avoidHighways: true, avoidFerries: true, avoidUnpaved: true, curvy: true))
        XCTAssertEqual(o.avoids, Set(RoadKind.allCases))
    }

    func testAPlanKeepsWhatItKeepsOff() throws {
        let plan = PlannedRoute(avoidFerries: true, avoidUnpaved: true, curvy: true, createdAt: 1)
        let back = try JSONDecoder().decode(PlannedRoute.self, from: JSONEncoder().encode(plan))
        XCTAssertEqual(back, plan)
        XCTAssertEqual(back.options(), RouteOptions(avoidFerries: true, avoidUnpaved: true, curvy: true))
        var other = plan
        other.curvy = false
        XCTAssertNotEqual(other.roadKey(from: a), plan.roadKey(from: a))
        XCTAssertEqual(plan.duplicate(name: "x", now: 2).options(), plan.options())
    }

    func testTheSettingsAndTheBackupKeepThem() {
        let kv = InMemoryKeyValueStore()
        SettingsStore(store: kv).update(forBike: nil) { $0.map.avoidFerries = true; $0.map.avoidUnpaved = true }
        let map = SettingsStore(store: kv).settings(forBike: nil).map
        XCTAssertEqual(map.routeOptions.avoids, [.ferry, .unpaved])
        let places = PlacesStore(store: InMemoryKeyValueStore())
        let json = MapDataBackup.exportJSON(places: places, preferences: map, buildings3d: false, appVersion: "1", now: Date(timeIntervalSince1970: 0), timeZone: .gmt)
        XCTAssertEqual(MapDataBackup.importJSON(json, into: places, preferences: MapPreferences()).preferences?.routeOptions.avoids, [.ferry, .unpaved])
    }

    // MARK: What the page says

    private func way(_ min: Double, _ motorway: RouteRoadUse.Amount = .absent, _ toll: RouteRoadUse.Amount = .absent,
                     _ unpaved: RouteRoadUse.Amount = .absent, _ ferry: RouteRoadUse.Amount = .absent) -> PlanWay {
        PlanWay(distanceM: 100_000, durationSec: min * 60, use: RouteRoadUse(motorway: motorway, toll: toll, unpaved: unpaved, ferry: ferry))
    }

    func testWhatEachThingMeans() {
        // Nothing ticked: what there is.
        XCTAssertEqual(PlanWays.notes(avoids: [], chosen: way(60, .metres(45_000), .present, .metres(60)), free: nil),
                       [.motorway: .has(metres: 45_000), .toll: .has(metres: nil), .unpaved: .absent, .ferry: .absent])
        // One thing ticked: what it costs. With nothing to take away, nothing.
        XCTAssertEqual(PlanWays.notes(avoids: [.motorway, .ferry], chosen: way(78), free: way(60, .metres(45_000))),
                       [.motorway: .costs(seconds: 1_080), .toll: .absent, .unpaved: .absent, .ferry: .absent])
        // No longer than before: what it takes away.
        XCTAssertEqual(PlanWays.notes(avoids: [.unpaved], chosen: way(60), free: way(60, .absent, .absent, .metres(9_000)))[.unpaved], .takesOff(metres: 9_000))
        // Two things ticked: the minutes are of both.
        let (chosen, free) = (way(78), way(60, .metres(45_000), .absent, .metres(9_000)))
        XCTAssertEqual(PlanWays.notes(avoids: [.motorway, .unpaved], chosen: chosen, free: free)[.motorway], .takesOff(metres: 45_000))
        XCTAssertEqual(PlanWays.extraSec(avoids: [.motorway, .unpaved], chosen: chosen, free: free), 1_080)
        XCTAssertNil(PlanWays.extraSec(avoids: [.motorway], chosen: chosen, free: free), "already said in its tile")
        // No other way.
        XCTAssertEqual(PlanWays.notes(avoids: [.ferry], chosen: way(60, .absent, .absent, .absent, .metres(5_000)), free: nil)[.ferry], .left(metres: 5_000))
        XCTAssertEqual(PlanWays.notes(avoids: [.motorway], chosen: way(60, .metres(400)), free: way(50, .metres(20_000)))[.motorway], .costs(seconds: 600))
        // What is not known is not said.
        XCTAssertEqual(PlanWays.notes(avoids: [.toll], chosen: PlanWay(distanceM: 1, durationSec: 1, use: nil), free: nil), [:])
        XCTAssertNil(PlanWays.notes(avoids: [.toll], chosen: way(60), free: nil)[.toll])
    }
}

private extension Data {
    func withText(_ a: String, _ b: String) -> Data { Data(String(decoding: self, as: UTF8.self).replacingOccurrences(of: a, with: b).utf8) }
}
