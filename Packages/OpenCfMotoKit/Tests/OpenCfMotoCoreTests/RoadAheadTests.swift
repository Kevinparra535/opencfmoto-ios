// SPDX-License-Identifier: AGPL-3.0-or-later
// «Avisos en marcha»: the curves and the long slopes of made-up roads, and which alert shows when
// (docs/spec/navigation-dash.md §17).

import XCTest
@testable import OpenCfMotoCore

/// A road drawn with straights and bends, from a point in the middle of nowhere.
struct RoadDrawing {
    private(set) var points: [TrackPoint] = [TrackPoint(lat: 5, lon: -75)]
    private var heading = 0.0
    private(set) var lengthM = 0.0

    private mutating func step(_ m: Double) {
        let last = points[points.count - 1]
        let lat = last.lat + m * cos(heading) / GeoMath.metresPerDegree
        let lon = last.lon + m * sin(heading) / (GeoMath.metresPerDegree * cos(last.lat * .pi / 180))
        points.append(TrackPoint(lat: lat, lon: lon))
        lengthM += m
    }

    mutating func straight(_ m: Double) {
        let n = max(1, Int(m / 40))
        for _ in 0 ..< n { step(m / Double(n)) }
    }

    /// Turns `deg` (right positive) over `m` metres.
    mutating func bend(_ deg: Double, over m: Double) {
        let n = max(2, Int(m / 6))
        for _ in 0 ..< n {
            heading += deg * .pi / 180 / Double(n)
            step(m / Double(n))
        }
    }

    func route(steps: [RouteStep] = [], durationSec: Double = 0) -> Route {
        Route(points: points, distanceM: GeoMath.pathLength(points), durationSec: durationSec, steps: steps)
    }
}

final class RoadAheadTests: XCTestCase {
    private func curves(_ d: RoadDrawing, turns: [Double] = []) -> [RoadCurves] {
        RoadAheadReader.curves(RefuelRoute(d.route()), turnsAlongM: turns)
    }

    // MARK: Curves

    func testASharpCurveIsFoundWhereItIsAndWhichWayItGoes() {
        var d = RoadDrawing()
        d.straight(1_000); d.bend(-90, over: 60); d.straight(1_000)
        let found = curves(d)
        XCTAssertEqual(found.count, 1)
        XCTAssertEqual(found[0].count, 1)
        XCTAssertEqual(found[0].startM, 1_000, accuracy: 25)
        XCTAssertEqual(found[0].endM, 1_060, accuracy: 25)
        XCTAssertEqual(found[0].curves[0].turnDeg, -90, accuracy: 6)
        XCTAssertFalse(found[0].curves[0].toTheRight)
    }

    func testAnOpenCurveIsNotSharp() {
        var d = RoadDrawing()
        d.straight(500); d.bend(55, over: 60); d.straight(500) // too little
        d.bend(90, over: 260); d.straight(500)                 // too slowly: about 42° in 120 m
        XCTAssertEqual(curves(d), [])
    }

    func testTheRuleIsSixtyDegreesInAHundredAndTwentyMetres() {
        var under = RoadDrawing(), over = RoadDrawing()
        under.straight(500); under.bend(50, over: 100); under.straight(500)
        over.straight(500); over.bend(70, over: 100); over.straight(500)
        XCTAssertEqual(curves(under).count, 0)
        XCTAssertEqual(curves(over).count, 1)
    }

    func testCurvesInARowAreOneAlertAndFarOnesAreTwo() {
        var d = RoadDrawing()
        d.straight(600)
        for side in [90.0, -90, 90, -90, 90] { d.bend(side, over: 50); d.straight(100) } // 100 m apart
        d.straight(500)
        d.bend(-80, over: 50)
        d.straight(400)
        let found = curves(d)
        XCTAssertEqual(found.map(\.count), [5, 1])
        XCTAssertTrue(found[0].curves[0].toTheRight)
        XCTAssertFalse(found[1].curves[0].toTheRight)
    }

    func testAnSBendIsTwoCurves() {
        var d = RoadDrawing()
        d.straight(300); d.bend(80, over: 50); d.bend(-80, over: 50); d.straight(300)
        XCTAssertEqual(curves(d).map(\.count), [2])
    }

    func testAHairpinIsOneCurveOfAHundredAndEighty() {
        var d = RoadDrawing()
        d.straight(400); d.bend(180, over: 60); d.straight(400)
        let found = curves(d)
        XCTAssertEqual(found.map(\.count), [1])
        XCTAssertEqual(found[0].curves[0].turnDeg, 180, accuracy: 10)
    }

    func testACurveOnAManeuverIsTheTurnItself() {
        var d = RoadDrawing()
        d.straight(500); d.bend(90, over: 15); d.straight(600); d.bend(90, over: 60); d.straight(300)
        XCTAssertEqual(curves(d).count, 2)
        let left = curves(d, turns: [500])
        XCTAssertEqual(left.count, 1)
        XCTAssertEqual(left[0].startM, 1_115, accuracy: 25)
    }

    func testAShakyTrackAndAStraightLineHaveNoCurves() {
        // 3 m of jitter to each side every 15 m.
        var pts: [TrackPoint] = []
        for i in 0 ..< 200 {
            let side = [0.0, 2.5, -1.5, 3, -3, 1][i % 6]
            pts.append(TrackPoint(lat: 5 + Double(i) * 25 / GeoMath.metresPerDegree, lon: -75 + side / GeoMath.metresPerDegree))
        }
        let shaky = Route(points: pts, distanceM: GeoMath.pathLength(pts), durationSec: 0)
        XCTAssertEqual(RoadAheadReader.curves(RefuelRoute(shaky)), [])
        XCTAssertEqual(RoadAheadReader.curves(RefuelRoute(Route(points: [], distanceM: 0, durationSec: 0))), [])
    }

    func testTheRouterTurnsAreReadAndANameChangeIsNotOne() {
        var d = RoadDrawing()
        d.straight(400)
        let turn = d.points[d.points.count - 1]
        d.bend(90, over: 12); d.straight(400)
        let name = d.points[d.points.count - 1]
        d.straight(400)
        let steps = [RouteStep(maneuverType: "depart", modifier: nil, maneuverLat: 5, maneuverLon: -75),
                     RouteStep(maneuverType: "turn", modifier: "right", maneuverLat: turn.lat, maneuverLon: turn.lon),
                     RouteStep(maneuverType: "continue", modifier: "straight", maneuverLat: name.lat, maneuverLon: name.lon)]
        let r = d.route(steps: steps)
        let at = RoadAheadReader.turnsAlongM(r, scale: 1)
        XCTAssertEqual(at.count, 1)
        XCTAssertEqual(at[0], 400, accuracy: 5)
        XCTAssertEqual(RoadAheadReader.read(r, as: RefuelRoute(r), elevation: []).curves, [])
    }

    /// Into a lookout and back out the same way: the rider knows, they are stopping there.
    func testTurningRoundAtAStopIsNotACurve() {
        var d = RoadDrawing()
        d.straight(2_000)
        let stop = GeoMath.pathLength(d.points)
        d.bend(170, over: 40); d.straight(2_000); d.bend(100, over: 60); d.straight(1_000)
        let r = d.route(), s = RefuelRoute(r)
        XCTAssertEqual(RoadAheadReader.read(r, as: s, elevation: []).curves.count, 2)
        let known = RoadAheadReader.read(r, as: s, elevation: [], stopsAlongM: [stop]).curves
        XCTAssertEqual(known.count, 1)
        XCTAssertEqual(known.first?.startM ?? 0, stop + 2_040, accuracy: 40, "the curve after it stays")
        // The router's own stretches say it too.
        var legged = r
        legged.legs = [RouteLeg(distanceM: stop, durationSec: 100), RouteLeg(distanceM: r.distanceM - stop, durationSec: 100)]
        XCTAssertEqual(RoadAheadReader.read(legged, as: s, elevation: []).curves, known)
        XCTAssertEqual(RoadAheadReader.legEndsM(r, lengthM: s.lengthM), [])
    }

    // MARK: Slopes

    /// Altitudes every `spacing` metres through (metre, altitude) corners.
    private func profile(_ corners: [(Double, Double)], spacing: Double = 400, noise: Double = 0) -> [RouteSkyElevation] {
        let end = corners[corners.count - 1].0
        return stride(from: 0, through: end, by: spacing).enumerated().map { i, m in
            let k = max(1, corners.firstIndex { $0.0 >= m } ?? corners.count - 1)
            let a = corners[k - 1], b = corners[k]
            let e = a.1 + (b.1 - a.1) * (m - a.0) / (b.0 - a.0)
            return RouteSkyElevation(alongM: m, elevationM: e + (i % 2 == 0 ? noise : -noise))
        }
    }

    func testALongClimbAndALongDescentAreRead() {
        let p = profile([(0, 2_600), (4_000, 2_600), (13_000, 3_240), (20_000, 3_240), (34_000, 2_140), (40_000, 2_140)])
        let s = RoadAheadReader.slopes(p)
        XCTAssertEqual(s.map(\.isClimb), [true, false])
        XCTAssertEqual(s[0].startM, 4_000, accuracy: 450)
        XCTAssertEqual(s[0].endM, 13_000, accuracy: 450)
        XCTAssertEqual(s[0].heightM, 640, accuracy: 30)
        XCTAssertEqual(s[0].gradePct, 7.1, accuracy: 0.6)
        XCTAssertEqual(s[1].heightM, 1_100, accuracy: 40)
        XCTAssertEqual(s[1].lengthM, 14_000, accuracy: 900)
    }

    func testAShortOrAGentleSlopeSaysNothing() {
        XCTAssertEqual(RoadAheadReader.slopes(profile([(0, 0), (4_000, 0), (6_000, 180), (10_000, 180)])), [])  // 180 m only
        XCTAssertEqual(RoadAheadReader.slopes(profile([(0, 0), (30_000, 1_200)])), [])                          // 4 %
    }

    func testTheSteepPartOfALongGentleClimbIsTheSlope() {
        let s = RoadAheadReader.slopes(profile([(0, 0), (10_000, 200), (16_000, 620), (26_000, 820)]))
        XCTAssertEqual(s.count, 1)
        XCTAssertGreaterThanOrEqual(s[0].gradePct, 5)
        XCTAssertLessThan(s[0].startM, 10_400)
        XCTAssertGreaterThan(s[0].endM, 15_600)
    }

    func testANoisyFlatIsNotASlopeAndAClimbWithADipIsOne() {
        XCTAssertEqual(RoadAheadReader.slopes(profile([(0, 1_000), (30_000, 1_000)], noise: 25)), [])
        let s = RoadAheadReader.slopes(profile([(0, 1_000), (4_000, 1_300), (4_800, 1_280), (9_000, 1_600), (12_000, 1_600)]))
        XCTAssertEqual(s.count, 1)
        XCTAssertEqual(s[0].heightM, 600, accuracy: 40)
    }

    func testWithoutEnoughAltitudesThereAreNoSlopes() {
        XCTAssertEqual(RoadAheadReader.slopes([]), [])
        XCTAssertEqual(RoadAheadReader.slopes(profile([(0, 0), (30_000, 2_100)], spacing: 3_000)), [], "too far apart")
        var holed = profile([(0, 0), (30_000, 2_100)])
        holed.removeSubrange(20 ..< 30)
        XCTAssertEqual(RoadAheadReader.slopes(holed), [], "half a profile is none")
    }

    // MARK: Which alert

    private let road = RoadAhead(
        curves: [RoadCurves(curves: [RoadCurve(startM: 5_000, endM: 5_060, turnDeg: -90), RoadCurve(startM: 5_120, endM: 5_180, turnDeg: 80)]),
                 RoadCurves(curves: [RoadCurve(startM: 9_000, endM: 9_060, turnDeg: 90)])],
        slopes: [RoadSlope(startM: 20_000, endM: 29_000, heightM: 640, isClimb: true)])

    private func input(_ now: TimeInterval, at m: Double, kmh: Double = 60, turn: Double? = nil, fuel: Bool = false,
                       stop: Double? = nil, rain: Bool = false, guided: Bool = true) -> RoadAlertInput {
        RoadAlertInput(now: now, doneM: m, speedMps: kmh / 3.6, guided: guided, turnInM: turn, fuelCard: fuel, stopAlongM: stop, rainWaiting: rain)
    }

    func testACurveIsAnnouncedTwelveSecondsAheadBetweenTheLimits() {
        let p = RoadAlertPicker()
        XCTAssertEqual(p.curveLeadM(speedMps: 60 / 3.6), 200, accuracy: 0.1)
        XCTAssertEqual(p.curveLeadM(speedMps: 35 / 3.6), 150, accuracy: 0.1)
        XCTAssertEqual(p.curveLeadM(speedMps: 140 / 3.6), 400, accuracy: 0.1)
        var q = RoadAlertPicker()
        XCTAssertNil(q.update(input(0, at: 4_790), road: road))
        XCTAssertEqual(q.update(input(1, at: 4_805), road: road)?.kind, .curves(0))
        XCTAssertEqual(q.update(input(8, at: 4_990, kmh: 20), road: road)?.kind, .curves(0), "it stays while the rider brakes")
        XCTAssertNil(q.update(input(10, at: 5_010), road: road), "in the curve: it goes by itself")
        XCTAssertNil(q.update(input(11, at: 5_090), road: road), "the second one was in the same alert")
    }

    func testInAZoneFullOfCurvesOnlyWhatStandsOutIsAnnounced() {
        func curve(_ at: Double, _ deg: Double) -> RoadCurves { RoadCurves(curves: [RoadCurve(startM: at, endM: at + 50, turnDeg: deg)]) }
        let r = RoadAhead(curves: [curve(1_000, 70), curve(1_300, -80), curve(1_600, 135), curve(1_900, -140), curve(2_600, 65),
                                   curve(2_900, 100), curve(5_200, 90)])
        XCTAssertEqual(r.curves.indices.filter { r.standsOut($0) }, [0, 2, 4, 6],
                       "the first, the hairpin, the one after 650 m without any, the one far on")
        XCTAssertEqual(r.nextCurves(from: 1_100)?.startM, 1_600)
        XCTAssertEqual(r.nextCurves(from: 1_700)?.startM, 2_600)
        XCTAssertNil(r.nextCurves(from: 5_300))
        var p = RoadAlertPicker()
        XCTAssertNil(p.update(input(0, at: 1_150), road: r), "the second one says nothing new")
        XCTAssertEqual(p.update(input(20, at: 1_420), road: r)?.kind, .curves(2))
    }

    func testAFinerProfileDoesNotSayTheSameSlopeAgain() {
        let climb = RoadSlope(startM: 5_000, endM: 12_000, heightM: 450, isClimb: true)
        let coarse = RoadAhead(slopes: [climb])
        var p = RoadAlertPicker()
        XCTAssertEqual(p.update(input(0, at: 4_800), road: coarse)?.kind, .slope(0))
        let fine = RoadAhead(slopes: [RoadSlope(startM: 1_000, endM: 4_000, heightM: 210, isClimb: true),
                                      RoadSlope(startM: 5_200, endM: 11_800, heightM: 460, isClimb: true)])
        p.slopesChanged(from: coarse.slopes, to: fine.slopes)
        XCTAssertEqual(p.update(input(2, at: 4_850), road: fine)?.kind, .slope(1), "still the same card")
        XCTAssertNil(p.update(input(14, at: 5_100), road: fine))
        XCTAssertNil(p.update(input(40, at: 5_600), road: fine), "said")
    }

    func testUnderThirtyThereIsNoCurveAlertAndTooLateNeither() {
        var p = RoadAlertPicker()
        XCTAssertNil(p.update(input(0, at: 4_900, kmh: 25), road: road))
        XCTAssertNil(p.update(input(1, at: 4_960, kmh: 60), road: road), "40 m is 2.4 s: the rider sees it")
        XCTAssertEqual(p.update(input(2, at: 8_850, kmh: 60), road: road)?.kind, .curves(1))
    }

    func testNothingShowsNearATurnAndTheTurnTakesTheScreen() {
        var p = RoadAlertPicker()
        XCTAssertNil(p.update(input(0, at: 4_850, turn: 299), road: road))
        XCTAssertNotNil(p.update(input(1, at: 4_860, turn: 301), road: road))
        XCTAssertNil(p.update(input(2, at: 4_880, turn: 280), road: road))
        XCTAssertNil(p.update(input(3, at: 4_880, guided: false), road: road))
    }

    func testTheFuelCardGoesFirstAndTheNextAlertRests() {
        var p = RoadAlertPicker()
        XCTAssertNil(p.update(input(0, at: 4_810, fuel: true), road: road))
        XCTAssertNil(p.update(input(5, at: 4_860), road: road), "5 s after the fuel card")
        XCTAssertNil(p.update(input(100, at: 8_800, fuel: true), road: road))
        XCTAssertEqual(p.update(input(112, at: 8_840), road: road)?.kind, .curves(1), "12 s after it")
    }

    func testTheRestBetweenTwoAlertsAndTheOrder() {
        var p = RoadAlertPicker()
        // The climb starts at 20 000: its card is up 12 s, then the rain that waited rests 12 s more.
        XCTAssertEqual(p.update(input(0, at: 19_700, rain: false), road: road)?.kind, .slope(0))
        XCTAssertEqual(p.update(input(11, at: 19_880), road: road)?.kind, .slope(0))
        XCTAssertNil(p.update(input(12, at: 19_900), road: road))
        XCTAssertNil(p.update(input(20, at: 20_030, rain: true), road: road))
        XCTAssertEqual(p.update(input(24, at: 20_100, rain: true), road: road)?.kind, .rain)
        // The stop is worth more than the rain.
        XCTAssertEqual(p.update(input(26, at: 20_130, stop: 20_700), road: road)?.kind, .stop(414))
        XCTAssertEqual(p.update(input(40, at: 20_650, stop: 20_700), road: road)?.kind, .stop(414))
        XCTAssertNil(p.update(input(44, at: 20_702, stop: nil), road: road), "reached")
        XCTAssertNil(p.update(input(60, at: 20_710), road: road), "the climb was said already")
    }

    func testASlopeWaitsForACurveThatWouldCutIt() {
        var r = road
        r.curves = [RoadCurves(curves: [RoadCurve(startM: 20_100, endM: 20_150, turnDeg: 90)])]
        var p = RoadAlertPicker()
        XCTAssertNil(p.update(input(0, at: 19_720), road: r))
        XCTAssertEqual(p.update(input(13, at: 19_905), road: r)?.kind, .curves(0))
        XCTAssertNil(p.update(input(25, at: 20_110), road: r))
        XCTAssertEqual(p.update(input(37, at: 20_310), road: r)?.kind, .slope(0), "still in the first kilometre")
    }

    func testACurveInterruptsAStop() {
        var p = RoadAlertPicker()
        XCTAssertEqual(p.update(input(0, at: 4_500, stop: 5_200), road: road)?.kind, .stop(104))
        XCTAssertEqual(p.update(input(18, at: 4_810, stop: 5_200), road: road)?.kind, .curves(0))
        XCTAssertNil(p.update(input(30, at: 5_005, stop: 5_200), road: road))
        XCTAssertEqual(p.update(input(42, at: 5_100, stop: 5_200), road: road)?.kind, .stop(104), "and it comes back")
    }

    func testAnotherRoadStartsOver() {
        var p = RoadAlertPicker()
        XCTAssertNotNil(p.update(input(0, at: 4_810), road: road))
        p.reset()
        XCTAssertNil(p.current)
        XCTAssertEqual(p.update(input(1, at: 4_830), road: road)?.kind, .curves(0))
    }
}

/// How many alerts a real road brings: `ROADS_DIR=<folder> … RoadAheadMeasureTests` (each file `{"route": <Valhalla
/// response>, "along": [m], "elevation": [m]}`, or a GPX track). Skipped without it: the roads are not in the repository.
final class RoadAheadMeasureTests: XCTestCase {
    func testAlertsPerHundredKilometres() throws {
        guard let dir = ProcessInfo.processInfo.environment["ROADS_DIR"] else { throw XCTSkip("no roads to measure") }
        for file in try FileManager.default.contentsOfDirectory(atPath: dir).sorted() where file.hasSuffix(".json") {
            let data = try Data(contentsOf: URL(fileURLWithPath: dir).appendingPathComponent(file))
            let json = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
            let raw = try JSONSerialization.data(withJSONObject: try XCTUnwrap(json["route"]))
            let route = try XCTUnwrap(try ValhallaRouter.parse(raw, options: RouteOptions()).first)
            let along = (json["along"] as? [Double]) ?? [], high = (json["elevation"] as? [Double]) ?? []
            let elevation = zip(along, high).map { RouteSkyElevation(alongM: $0, elevationM: $1) }
            let r = RefuelRoute(route)
            let started = Date()
            let turns = RoadAheadReader.turnsAlongM(route, scale: r.scale)
            let road = RoadAheadReader.read(route, as: r, elevation: elevation)
            let ms = Date().timeIntervalSince(started) * 1000
            let speed = max(8, route.distanceM / max(route.durationSec, 1))
            var picker = RoadAlertPicker(), counts = [0, 0], up = 0.0
            var last: RoadAlert?
            var t = 0.0, m = 0.0
            while m < r.lengthM {
                let turn = turns.first { $0 > m }.map { $0 - m }
                let now = picker.update(RoadAlertInput(now: t, doneM: m, speedMps: speed, turnInM: turn), road: road)
                if let now, now != last {
                    if case .curves = now.kind { counts[0] += 1 } else { counts[1] += 1 }
                }
                if now != nil { up += 1 }
                last = now
                t += 1; m += speed
            }
            let km = r.lengthM / 1000
            let all = road.curves.map(\.count).reduce(0, +)
            func per100(_ n: Int) -> String { String(format: "%.0f", Double(n) / km * 100) }
            print(String(format: "ROAD %@ %.0f km at %.0f km/h: %d sharp curves in %d groups (longest %d), %d slopes; read in %.0f ms",
                         file, km, speed * 3.6, all, road.curves.count, road.curves.map(\.count).max() ?? 0, road.slopes.count, ms))
            print("ROAD   alerts per 100 km: curves \(per100(counts[0])), slopes \(per100(counts[1])); a card is up "
                + String(format: "%.0f", up / t * 100) + " % of the time")
            for s in road.slopes {
                print(String(format: "ROAD   %@ km %.1f–%.1f: %.0f m at %.1f %%", s.isClimb ? "climb" : "descent", s.startM / 1000,
                             s.endM / 1000, s.heightM, s.gradePct))
            }
        }
    }
}
