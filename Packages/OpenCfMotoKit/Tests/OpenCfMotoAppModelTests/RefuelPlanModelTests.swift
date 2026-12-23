// SPDX-License-Identifier: AGPL-3.0-or-later
// Fuel step 1: RefuelPlanModel — one corridor search per window, the fallback search, the retry wait, no search
// for a plan that needs none, the active route's progress, a new route, and the wiring to the preview.
import Foundation
import XCTest
@testable import OpenCfMotoAppModel
@testable import OpenCfMotoCore

@MainActor
final class RefuelPlanModelTests: XCTestCase {
    nonisolated private static let mPerDegLon = GeoMath.earthRadiusM * .pi / 180

    /// A straight route east along the equator, one vertex per km.
    private func route(km: Int, startLon: Double = 0) -> Route {
        let pts = (0 ... km).map { TrackPoint(lat: 0, lon: startLon + Double($0) * 1000 / Self.mPerDegLon) }
        return Route(points: pts, distanceM: Double(km) * 1000, durationSec: 0, label: "Fast")
    }

    private func station(_ name: String, km: Double, offM: Double = 100) -> Place {
        Place(name: name, lat: offM / GeoMath.metresPerDegree, lon: km * 1000 / Self.mPerDegLon, category: "fuel")
    }

    private func ok(_ km: Double) -> FuelEstimate {
        FuelEstimate(state: km > RangeEstimator.lowThresholdKm ? .ok(kmToReserve: km) : .low(kmToReserve: km),
                     kmPerL: 20, kmPerLSource: .seed, fullRangeToReserveKm: 300)
    }

    /// The fake corridor search: records each polyline's first / last longitude in km and answers from `answer`.
    private final class Search: @unchecked Sendable {
        let calls = Locked<[(Double, Double)]>([])
        let answer: Locked<(Int) throws -> [Place]>
        init(_ answer: @escaping (Int) throws -> [Place]) { self.answer = Locked(answer) }
        func run(_ polyline: [TrackPoint]) throws -> [Place] {
            let n = calls.withLock { c -> Int in
                c.append(((polyline.first?.lon ?? 0) * RefuelPlanModelTests.mPerDegLon / 1000,
                          (polyline.last?.lon ?? 0) * RefuelPlanModelTests.mPerDegLon / 1000))
                return c.count
            }
            return try answer.current(n)
        }
    }

    private struct Boom: Error {}

    private func make(_ env: FuelTestEnv, route r: Route, estimate: FuelEstimate, active: Bool = false,
                      doneM: Double = 0, search: Search) -> RefuelPlanModel {
        let m = env.model.refuel
        let input = Locked(RefuelPlanModel.Inputs(route: r, active: active, doneM: doneM, estimate: estimate, reserveRangeKm: nil))
        m.inputs = { input.current }
        m.search = { try search.run($0) }
        return m
    }

    func testOneSearchOverTheWindowThenRankedOnEveryRefresh() async {
        let env = FuelTestEnv()
        let s = Search { _ in [self.station("late", km: 190), self.station("mid", km: 170, offM: 50)] }
        let m = make(env, route: route(km: 300), estimate: ok(200), search: s)
        m.refresh()
        XCTAssertTrue(m.isSearching)
        XCTAssertEqual(m.plan.need?.window, RefuelWindow(startM: 140_000, endM: 200_000))
        let found = await eventually { m.plan.need?.pick != nil }
        XCTAssertTrue(found)
        XCTAssertFalse(m.isSearching)
        XCTAssertEqual(m.plan.need?.options.map(\.station.place.name), ["mid", "late"])
        XCTAssertEqual(s.calls.current.count, 1)
        XCTAssertEqual(s.calls.current[0].0, 140, accuracy: 0.01)
        XCTAssertEqual(s.calls.current[0].1, 200, accuracy: 0.01)
        m.refresh()
        m.refresh()
        try? await Task.sleep(nanoseconds: 50_000_000)
        XCTAssertEqual(s.calls.current.count, 1, "the window is inside what was searched")
    }

    func testAnEmptyWindowSearchesTheStretchBeforeIt() async {
        let env = FuelTestEnv()
        let s = Search { n in n == 1 ? [] : [self.station("earlier", km: 110)] }
        let m = make(env, route: route(km: 300), estimate: ok(200), search: s)
        m.refresh()
        let found = await eventually { m.plan.need?.pick != nil }
        XCTAssertTrue(found)
        XCTAssertEqual(s.calls.current.count, 2)
        XCTAssertEqual(s.calls.current[1].0, 80, accuracy: 0.01)
        XCTAssertEqual(s.calls.current[1].1, 140, accuracy: 0.01)
        XCTAssertEqual(m.plan.need?.early, true)
        m.refresh()
        try? await Task.sleep(nanoseconds: 50_000_000)
        XCTAssertEqual(s.calls.current.count, 2, "both stretches searched: no more")
    }

    func testAFailedSearchWaitsBeforeTryingAgain() async {
        let env = FuelTestEnv()
        let s = Search { n in
            if n == 1 { throw Boom() }
            return [self.station("ok", km: 180)]
        }
        let m = make(env, route: route(km: 300), estimate: ok(200), search: s)
        m.refresh()
        let failed = await eventually { m.searchFailed }
        XCTAssertTrue(failed)
        XCTAssertNil(m.plan.need?.pick)
        m.refresh()
        try? await Task.sleep(nanoseconds: 50_000_000)
        XCTAssertEqual(s.calls.current.count, 1, "waits retryAfter")
        env.clock.jump(61)
        m.refresh()
        let found = await eventually { m.plan.need?.pick != nil }
        XCTAssertTrue(found)
        XCTAssertFalse(m.searchFailed)
        XCTAssertEqual(s.calls.current.count, 2)
    }

    func testNoSearchWithoutANeedAndNothingWithoutInputs() async {
        let env = FuelTestEnv()
        let s = Search { _ in [] }
        let m = make(env, route: route(km: 300), estimate: ok(400), search: s)
        m.refresh()
        guard case let .notNeeded(margin) = m.plan else { return XCTFail("\(m.plan)") }
        XCTAssertEqual(margin, 100, accuracy: 1e-6)
        XCTAssertFalse(m.isSearching)
        m.inputs = { nil }
        m.refresh()
        XCTAssertEqual(m.plan, .unknown)
        try? await Task.sleep(nanoseconds: 50_000_000)
        XCTAssertEqual(s.calls.current.count, 0)
    }

    func testTheActiveRouteStartsFromTheRidersProgress() async {
        let env = FuelTestEnv()
        let s = Search { _ in [self.station("behind", km: 20), self.station("ahead", km: 160)] }
        let m = make(env, route: route(km: 300), estimate: ok(150), active: true, doneM: 50_000, search: s)
        m.refresh()
        XCTAssertTrue(m.isActiveRoute)
        XCTAssertEqual(m.plan.need?.window.startM ?? 0, 140_000, accuracy: 0.01)
        XCTAssertEqual(m.plan.need?.window.endM ?? 0, 200_000, accuracy: 0.01)
        let found = await eventually { m.plan.need?.pick != nil }
        XCTAssertTrue(found)
        XCTAssertEqual(m.plan.need?.options.map(\.station.place.name), ["ahead"], "never a station behind the rider")
    }

    func testANewRouteForgetsTheStations() async {
        let env = FuelTestEnv()
        let s = Search { _ in [self.station("a", km: 180)] }
        let m = make(env, route: route(km: 300), estimate: ok(200), search: s)
        m.refresh()
        _ = await eventually { m.plan.need?.pick != nil }
        let other = Locked(RefuelPlanModel.Inputs(route: route(km: 310, startLon: 0.001), active: false, doneM: 0,
                                                  estimate: ok(200), reserveRangeKm: nil))
        m.inputs = { other.current }
        m.refresh()
        XCTAssertNil(m.plan.need?.pick, "the old route's stations are gone")
        let again = await eventually { m.plan.need?.pick != nil }
        XCTAssertTrue(again)
        XCTAssertEqual(s.calls.current.count, 2)
    }

    func testLogsCarryNoNamesOrPositions() async {
        let env = FuelTestEnv()
        let s = Search { _ in [self.station("Estación Secreta", km: 180)] }
        let m = make(env, route: route(km: 300), estimate: ok(200), search: s)
        let lines = await FuelTestEnv.captureLog {
            m.refresh()
            _ = await eventually { m.plan.need?.pick != nil }
        }
        let fuelLines = lines.filter { $0.hasPrefix("FUEL") }
        XCTAssertTrue(fuelLines.contains { $0.contains("plan needed window km 140–200 pick km 180") }, "\(fuelLines)")
        XCTAssertFalse(fuelLines.contains { $0.contains("Secreta") || $0.contains("0.0009") })
    }

    // MARK: Wiring

    func testFollowsThePreviewAndTheEstimate() async {
        let http = PreviewHTTPClient()
        http.respond(toPrefix: OsrmRouter.baseURL, with: HTTPResponse(status: 200, headers: ["content-type": "application/json"],
                                                                      body: Data(FuelModelTests.osrm333m.utf8)))
        let env = FuelTestEnv { $0.http = http }
        let nav = env.model.navigation
        env.core.navigation.updateLocation(FuelFix.at(env.nowMs, north: 0, speed: 0))
        nav.preview(Place(name: "Destino", lat: 4.603, lon: -74.08, category: "city"))
        await env.core.navigation.waitUntilIdle()
        _ = await eventually { nav.snapshot.preview?.selectedRoute != nil }
        XCTAssertEqual(env.model.refuel.plan, .unknown, "no fuel profile: no plan")
        env.setUp450MT()
        let planned = await eventually {
            if case .notNeeded = env.model.refuel.plan { return true }
            return false
        }
        XCTAssertTrue(planned, "\(env.model.refuel.plan)")
        XCTAssertFalse(env.model.refuel.isActiveRoute)
        nav.cancelPreview()
        await env.core.navigation.waitUntilIdle()
        let cleared = await eventually { env.model.refuel.plan == .unknown }
        XCTAssertTrue(cleared)
    }
}
