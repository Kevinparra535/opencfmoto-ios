// SPDX-License-Identifier: AGPL-3.0-or-later
// «No bajar de medio tanque» in the refuel flow: the destination is within reach, so a station is advice — said once, let
// go with one «Ahora no», never urgent, and no news when there is none — until the reserve really asks for it.
import Foundation
import XCTest
@testable import OpenCfMotoCore

final class RefuelAdviceTests: XCTestCase {
    private static let mPerDegLon = GeoMath.earthRadiusM * .pi / 180
    private let route: RefuelRoute = {
        let pts = (0 ... 200).map { TrackPoint(lat: 0, lon: Double($0) * 1000 / RefuelAdviceTests.mPerDegLon) }
        return RefuelRoute(Route(points: pts, distanceM: 200_000, durationSec: 10_000, label: "Fast"))
    }()

    private func station(_ name: String, km: Double, premium: Bool? = nil) -> Place {
        var p = Place(name: name, lat: 100 / GeoMath.metresPerDegree, lon: km * 1000 / Self.mPerDegLon, category: "fuel")
        p.hasPremium = premium
        return p
    }

    /// `half`: km to half a tank; `reserve`: km to the reserve.
    private func estimate(half: Double, reserve: Double) -> FuelEstimate {
        var e = FuelEstimate(state: .ok(kmToReserve: reserve), kmPerL: 20, kmPerLSource: .seed, fullRangeToReserveKm: 300)
        e.refuelAt = .half
        e.kmToRefuel = half
        return e
    }

    private func input(_ e: FuelEstimate, at km: Double, _ stations: [Place], _ flow: RefuelFlow, grade: FuelGrade = .premium,
                       failed: Bool = false) -> RefuelFlowInput {
        var plan = RefuelPlanner.need(estimate: e, route: route, progressM: km * 1000)
        if case let .needed(n) = plan {
            let places = stations.filter { !flow.excluded.contains(RefuelFlow.key($0)) }
            plan = .needed(RefuelPlanner.plan(n, route: route, places: places, grade: grade))
        }
        let p = RefuelPlanner.point(route, at: km * 1000)
        return RefuelFlowInput(now: 1000, estimate: e, plan: plan, searchFailed: failed, navigatingTo: true,
                               fix: RefuelFix(lat: p.lat, lon: p.lon, speedMps: 20, headingDeg: 90), routeSpeedMps: 20)
    }

    func testHalfATankIsAdviceWhenTheDestinationIsWithinReach() throws {
        let e = estimate(half: 60, reserve: 260)
        guard case let .needed(n) = RefuelPlanner.need(estimate: e, route: route) else { return XCTFail("no need") }
        XCTAssertTrue(n.advised)
        XCTAssertEqual(n.point, .half)
        XCTAssertEqual(n.window, RefuelWindow(startM: 0, endM: 60_000), "before half a tank, not before the reserve")
        XCTAssertEqual(n.limitM, 200_000)
        // The same tank without the habit reaches and says nothing.
        var plain = e
        plain.refuelAt = .reserve
        XCTAssertEqual(RefuelPlanner.need(estimate: plain, route: route), .notNeeded(marginKm: 60))
        // Only a little under half at the end: not worth a stop.
        XCTAssertEqual(RefuelPlanner.need(estimate: estimate(half: 195, reserve: 395), route: route), .notNeeded(marginKm: 195))
    }

    func testAdviceIsSaidOnceAndOneNoSilencesIt() {
        var flow = RefuelFlow()
        let stops = [station("Estación Norte", km: 50), station("Estación La Curva", km: 58)]
        let near = estimate(half: 14, reserve: 214)
        let fx = flow.update(input(near, at: 46, stops, flow))
        XCTAssertEqual(fx.filter { if case .speak = $0 { return true } else { return false } }.count, 1)
        guard case let .speak(v)? = fx.first, case let .advice(name, _, point) = v else { return XCTFail("\(fx)") }
        XCTAssertEqual(name, "Estación Norte")
        XCTAssertEqual(point, .half)
        guard case let .near(t, _) = flow.stage else { return XCTFail("\(flow.stage)") }
        XCTAssertEqual(t.keeps, .half)
        XCTAssertTrue(flow.update(input(near, at: 46, stops, flow)).isEmpty, "once")
        // «Ahora no»: quiet, also about the next station.
        _ = flow.handle(.notNow, input: input(near, at: 46, stops, flow))
        XCTAssertTrue(flow.update(input(estimate(half: 6, reserve: 206), at: 54, stops, flow)).isEmpty)
        guard case .calm = flow.stage else { return XCTFail("\(flow.stage)") }
        XCTAssertTrue(flow.excluded.isEmpty, "the station is not struck out: the reserve may need it")
    }

    func testTheReserveStillSpeaksAfterTheAdviceWasDeclined() {
        var flow = RefuelFlow()
        let stops = [station("Estación Norte", km: 50), station("Estación del Alto", km: 90)]
        _ = flow.update(input(estimate(half: 14, reserve: 214), at: 46, stops, flow))
        _ = flow.handle(.notNow, input: input(estimate(half: 14, reserve: 214), at: 46, stops, flow))
        // A longer way than thought: now the destination is out of reach.
        let short = estimate(half: 0, reserve: 60)
        let fx = flow.update(input(short, at: 87, stops, flow))
        XCTAssertTrue(fx.contains { if case .speak = $0 { return true } else { return false } }, "\(flow.stage)")
        switch flow.stage {
        case let .near(t, _): XCTAssertNil(t.keeps)
        case .lastChance: break
        default: XCTFail("\(flow.stage)")
        }
    }

    func testNoStationIsNoNewsWhileItIsOnlyAdvice() {
        for failed in [false, true] {
            var flow = RefuelFlow()
            XCTAssertTrue(flow.update(input(estimate(half: 30, reserve: 260), at: 20, [], flow, failed: failed)).isEmpty)
            guard case .calm = flow.stage else { return XCTFail("\(flow.stage)") }
        }
    }

    func testAStationKnownWithoutExtraIsLeftOutWhileThereIsAnother() throws {
        let e = estimate(half: 60, reserve: 260)
        guard case let .needed(n) = RefuelPlanner.need(estimate: e, route: route) else { return XCTFail("no need") }
        let stops = [station("Sin extra", km: 55, premium: false), station("Con extra", km: 40, premium: true), station("Sin dato", km: 50)]
        let extra = RefuelPlanner.plan(n, route: route, places: stops, grade: .premium)
        XCTAssertEqual(extra.pick?.station.place.name, "Con extra")
        XCTAssertFalse(extra.options.contains { $0.station.place.name == "Sin extra" })
        // The only one there is: better that than nothing.
        XCTAssertEqual(RefuelPlanner.plan(n, route: route, places: [stops[0]], grade: .premium).pick?.station.place.name, "Sin extra")
        XCTAssertEqual(RefuelPlanner.plan(n, route: route, places: stops, grade: .regular).options.count, 3)
    }

    func testTheLinesInBothLanguages() {
        let v = RefuelVoice.advice(name: "Estación Norte", inM: 4_000, point: .half)
        for l in [DashLanguage.es, .en] {
            let line = RefuelFlowText.voice(v, language: l, imperial: false)
            XCTAssertTrue(line.contains("Estación Norte"), line)
            XCTAssertTrue(line.lowercased().contains(l == .es ? "medio tanque" : "half"), line)
        }
    }
}
