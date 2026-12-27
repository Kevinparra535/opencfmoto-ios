// SPDX-License-Identifier: AGPL-3.0-or-later
// `-demoSeed`: the Sunday loop of DemoPlans being ridden, for the deck's and the dash's stops in the E2E screenshots:
// made-up road, heights and sky, and a rider who stands where each picture needs them. Demo data only.

import Foundation
import OpenCfMotoCore

public enum DemoRideStage: String, CaseIterable, Sendable {
    /// Between the station and the lookout: a climb, hairpins and a long descent ahead.
    case ahead
    /// Standing at the station: «Tus paradas».
    case stops
    /// Standing at the café: «En la parada».
    case stay
    /// Just past the café: «¿Volvemos…?».
    case missed
}

extension DemoPlans {
    /// The Sunday loop as long as its line: the kilometres of the plan's roads are only the design's numbers.
    static func loop(_ plan: PlannedRoute, from home: GeoPoint) -> Route {
        var road = road(plan.chain(from: home))
        let length = zip(road.points, road.points.dropFirst()).map { GeoMath.haversineM($0.point, $1.point) }.reduce(0, +)
        road.durationSec *= length / max(road.distanceM, 1)
        road.distanceM = length
        road.legs = []
        return road
    }

    /// Where the lookout is on the loop, in router metres, and how long the loop is.
    static let lookoutAt: (m: Double, of: Double) = {
        let p = sunday(departAt: nil, now: 0, language: .es)
        let r = RefuelRoute(loop(p, from: DemoPlaces.home(language: .es).point))
        let i = r.points.indices.min { GeoMath.haversineM(r.points[$0].point, lookout(.es).point) < GeoMath.haversineM(r.points[$1].point, lookout(.es).point) }
        return (i.map { r.alongM[$0] } ?? 0, r.lengthM)
    }()

    /// The loop's heights: 640 m up in 9 km before the lookout, 1,100 m down in 14 km after it.
    static func elevation(_ samples: [RouteSkySample]) -> [RouteSkyElevation] {
        let top = lookoutAt.m
        let heights: [(at: Double, m: Double)] = [
            (0, 2_560), (top * 0.4, 2_250), (top - 32_000, 2_360), (top - 23_000, 3_000), (top, 3_120), (top + 14_000, 2_020),
            (top + 55_000, 1_620), (lookoutAt.of, 2_560),
        ]
        return samples.map { s in
            let i = max(1, heights.firstIndex { $0.at >= s.alongM } ?? heights.count - 1), a = heights[i - 1], b = heights[i]
            let t = min(1, max(0, (s.alongM - a.at) / max(b.at - a.at, 1)))
            return RouteSkyElevation(alongM: s.alongM, elevationM: a.m + (b.m - a.m) * t)
        }
    }

    /// Light rain before the lookout, 7 °C at the top and 21 °C down in the valley.
    static func sky(_ samples: [RouteSkySample], now: TimeInterval) -> [RouteSkyPoint] {
        let hour0 = (now / 3600).rounded(.down) * 3600 - 3600
        return zip(samples, elevation(samples)).map { s, h in
            let wet = s.alongM >= lookoutAt.m - 26_000 && s.alongM <= lookoutAt.m - 10_000
            let hours = (0 ..< 24).map { k in
                RouteSkyHour(time: hour0 + Double(k) * 3600, tempC: 21 - (h.elevationM - 1_620) / 1_500 * 14, precipMm: wet ? 1.2 : 0, code: wet ? 61 : 2)
            }
            return RouteSkyPoint(alongM: s.alongM, hours: hours)
        }
    }
}

public extension AppModel {
    /// Rides the Sunday loop up to `stage`; `stand` puts the demo rider somewhere, still.
    func rideDemoPlan(_ stage: DemoRideStage, stand: @escaping (GeoPoint) -> Void) async {
        let language = core.language, now = core.services.now
        let home = DemoPlaces.home(language: language)
        let plan = DemoPlans.sunday(departAt: nil, now: now().timeIntervalSince1970, language: language)
        let road = DemoPlans.loop(plan, from: home.point)
        tripPack.elevationQuery = { DemoPlans.elevation($0) }
        tripPack.finePause = 0
        tripPack.forecastQuery = { DemoPlans.sky($0, now: now().timeIntervalSince1970) }

        func wait(_ sec: Double, _ done: () -> Bool) async {
            for _ in 0 ..< Int(sec * 10) where !done() { try? await Task.sleep(for: .milliseconds(100)) }
        }
        /// There, once the engine knows it.
        func go(_ p: GeoPoint) async {
            stand(p)
            await wait(6) { [ride] in ride.lastFix.map { GeoMath.haversineM($0.point, p) < 20 } ?? false }
        }
        await go(home.point)
        core.navigation.startPlan(name: plan.name, stops: plan.stops.map(\.place), to: home, route: road, planned: plan.stops)
        await wait(6) { [navigation] in navigation.snapshot.trip.ahead.count == plan.stops.count && navigation.snapshot.route != nil }
        let r = RefuelRoute(road)
        let cafe = plan.stops[0].place.point, station = plan.stops[1].place.point
        switch stage {
        case .stay, .stops:
            await go(cafe)
            await wait(20) { [navigation] in navigation.snapshot.trip.stay != nil }
            if stage == .stops {
                await go(station)
                await wait(20) { [navigation] in navigation.snapshot.trip.stay != nil && navigation.snapshot.trip.done.count == 2 }
            }
        case .missed:
            let past = 300 + (r.points.indices.min { GeoMath.haversineM(r.points[$0].point, cafe) < GeoMath.haversineM(r.points[$1].point, cafe) }
                .map { r.alongM[$0] } ?? 0)
            await go(cafe)
            await wait(3) { [navigation] in navigation.snapshot.trip.done.count == 1 }
            await go(RefuelPlanner.point(r, at: past).point)
            await wait(4) { [navigation] in navigation.snapshot.trip.offersReturn }
        case .ahead:
            await go(cafe)
            await wait(3) { [navigation] in navigation.snapshot.trip.done.count == 1 }
            await go(station)
            await wait(3) { [navigation] in navigation.snapshot.trip.done.count == 2 }
            await go(RefuelPlanner.point(r, at: DemoPlans.lookoutAt.m - 36_000).point)
        }
        // The heights and the sky of the trip pack.
        await wait(8) { [deck] in deck.eco.insights?.hasWeather == true }
        if stage == .ahead { await wait(8) { [deck] in deck.eco.roadAhead.road.slopes.count >= 2 } }
        if stage != .missed { deck.select(.route) }
        if stage == .stops { deck.perform(.stops) }
    }
}
