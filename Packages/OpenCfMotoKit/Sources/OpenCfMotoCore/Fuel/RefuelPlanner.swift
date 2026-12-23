// SPDX-License-Identifier: AGPL-3.0-or-later
// Fuel step 1: where to refuel on the route (iOS addition, docs/spec/app-features.md §15.10).
//
// A plan that assumes a full tank at the start (one stop every «range» km) is wrong as soon as the rider leaves
// with half a tank. This one starts from what the rider has left to the reserve (the estimate today, a measured
// level once the bike provides one) and plans only the NEXT refuel: after it the rider logs the refuel and the
// plan starts again from the new level.
//
// All distances are along the route, in the router's metres: the polyline's haversine metres scaled by
// `route.distanceM / polyline length`, so «needed or not» agrees with `FuelVerdictRule` for a preview.
//
// 1. Need. unknown / checkRefuel estimate, a straight-line fallback route or no geometry → `.unknown`.
//    left = km to the reserve (0 on reserve), routeLeft = route length − progress; left − routeLeft ≥ 25 km
//    (`FuelVerdictRule.marginKm`) → `.notNeeded`. Else the reserve begins at reserveAt = progress + left
//    (on reserve: progress + the reserve's own range, default 30 km) and the window to refuel in is
//    [max(progress, end − 60 km), end] with end = min(reserveAt, route length).
// 2. Stations. Each candidate is projected on its nearest route segment (only segments within 2 km of the
//    searched stretch) → alongM, offRouteM. Kept when offRouteM ≤ 1.5 km, alongM ≥ progress and
//    alongM + offRouteM ≤ end: ahead, and reachable before the reserve counting the way in.
// 3. Pick. In the window the smallest detour (2 × offRouteM) wins; detours within 250 m of the smallest count
//    as equal and then the earliest wins (it leaves backups after it). Nothing in the window → the last
//    reachable station before it (`early`: refuel sooner, nothing known closer to the reserve). Options, ≤ 3:
//    the pick, the next kept station after it (the backup), the one before it, then the rest of the window in
//    route order. `lastChance`: no kept station after it.

import Foundation

public struct RefuelPolicy: Sendable, Equatable {
    /// The stretch before the reserve where a refuel is wanted.
    public var windowKm: Double = 60
    /// Farthest a station may be from the route.
    public var corridorM: Double = 1_500
    /// Detours closer than this count as equal.
    public var equalDetourM: Double = 250
    /// Range of the reserve itself when the profile does not give one.
    public var reserveRangeKm: Double = 30
    public var maxOptions: Int = 3
    /// The station search sends one vertex every this many metres (and never more than `maxQueryPoints`).
    public var querySpacingM: Double = 2_000
    public var maxQueryPoints: Int = 80

    public init() {}
    public static let standard = RefuelPolicy()
}

/// A station placed on the route.
public struct RouteStation: Sendable, Equatable {
    public var place: Place
    /// From the route start to the station's projection on the route.
    public var alongM: Double
    /// From the route to the station.
    public var offRouteM: Double
    /// There and back.
    public var detourM: Double { offRouteM * 2 }

    public init(place: Place, alongM: Double, offRouteM: Double) {
        self.place = place; self.alongM = alongM; self.offRouteM = offRouteM
    }
}

public struct RefuelWindow: Sendable, Equatable {
    public var startM: Double
    public var endM: Double
    public init(startM: Double, endM: Double) { self.startM = startM; self.endM = endM }
    public func contains(_ m: Double) -> Bool { m >= startM && m <= endM }
}

public struct RefuelOption: Sendable, Equatable {
    public var station: RouteStation
    public var inWindow: Bool
    /// No other kept station after this one before the reserve.
    public var lastChance: Bool
}

public struct RefuelNeed: Sendable, Equatable {
    public var window: RefuelWindow
    /// Where the reserve begins along the route; past the route's end when the margin is only tight.
    public var reserveAtM: Double
    public var routeLengthM: Double
    public var progressM: Double
    public var onReserve: Bool
    /// The estimate is not aged (`FuelEstimate.isTrustworthy`).
    public var trusted: Bool
    /// Best first. Empty until stations were searched, or when none is reachable.
    public var options: [RefuelOption] = []

    public var pick: RefuelOption? { options.first }
    /// The pick is before the window: refuel sooner than needed.
    public var early: Bool { pick.map { !$0.inWindow } ?? false }
    /// The destination is inside the reserve's reach: a refuel is advised, not required.
    public var tight: Bool { reserveAtM >= routeLengthM }
}

public enum RefuelPlan: Sendable, Equatable {
    case unknown
    case notNeeded(marginKm: Double)
    case needed(RefuelNeed)

    public var need: RefuelNeed? {
        if case let .needed(n) = self { return n }
        return nil
    }
}

/// The route as the planner measures it: vertices, cumulative router metres.
public struct RefuelRoute: Sendable, Equatable {
    public let points: [TrackPoint]
    /// Router metres to each vertex.
    public let alongM: [Double]
    /// Router metres per polyline (haversine) metre.
    public let scale: Double
    public var lengthM: Double { alongM.last ?? 0 }
    public let isStraightLine: Bool

    public init(_ route: Route) {
        points = route.points
        let cum = GeoMath.cumulativeDistances(route.points)
        let geo = cum.last ?? 0
        let k = geo > 0 && route.distanceM > 0 && route.distanceM.isFinite ? route.distanceM / geo : 1
        scale = k
        alongM = cum.map { $0 * k }
        isStraightLine = route.isDirectFallback
    }

    /// A `RouteProgress.doneM` (polyline metres) in router metres.
    public func routeMetres(fromPolylineM m: Double) -> Double { max(0, min(lengthM, m * scale)) }
}

public enum RefuelPlanner {
    // MARK: 1. Need

    public static func need(estimate: FuelEstimate, route: RefuelRoute, progressM: Double = 0,
                            reserveRangeKm: Double? = nil, policy: RefuelPolicy = .standard) -> RefuelPlan {
        guard !route.isStraightLine, route.points.count >= 2, route.lengthM > 0 else { return .unknown }
        switch estimate.state {
        case .unknown, .checkRefuel: return .unknown
        case .ok, .low, .reserve: break
        }
        guard let leftKm = estimate.kmToReserve, leftKm.isFinite else { return .unknown }
        let progress = max(0, min(route.lengthM, progressM.isFinite ? progressM : 0))
        let routeLeftKm = (route.lengthM - progress) / 1000
        let onReserve: Bool
        if case .reserve = estimate.state { onReserve = true } else { onReserve = false }
        if !onReserve, leftKm - routeLeftKm >= FuelVerdictRule.marginKm {
            return .notNeeded(marginKm: leftKm - routeLeftKm)
        }
        let reachKm: Double
        if onReserve {
            let r = reserveRangeKm ?? policy.reserveRangeKm
            reachKm = r.isFinite && r > 0 ? r : policy.reserveRangeKm
        } else {
            reachKm = leftKm
        }
        let reserveAt = progress + reachKm * 1000
        let end = min(reserveAt, route.lengthM)
        let start = max(progress, end - policy.windowKm * 1000)
        return .needed(RefuelNeed(window: RefuelWindow(startM: start, endM: end), reserveAtM: reserveAt,
                                  routeLengthM: route.lengthM, progressM: progress, onReserve: onReserve,
                                  trusted: estimate.isTrustworthy))
    }

    // MARK: What to search

    /// The stretch to search first: the window.
    public static func primarySearch(_ need: RefuelNeed) -> ClosedRange<Double> {
        need.window.startM ... max(need.window.startM, need.window.endM)
    }

    /// The stretch to search when the window has no station: one window length before it (never behind the
    /// rider). Nil when the window already starts at the rider.
    public static func fallbackSearch(_ need: RefuelNeed, policy: RefuelPolicy = .standard) -> ClosedRange<Double>? {
        guard need.window.startM > need.progressM + 1 else { return nil }
        return max(need.progressM, need.window.startM - policy.windowKm * 1000) ... need.window.startM
    }

    /// The polyline a corridor query follows over `range`: the vertices in it, thinned to about one every
    /// `querySpacingM` (≤ `maxQueryPoints`), plus the interpolated ends.
    public static func queryPolyline(_ route: RefuelRoute, range: ClosedRange<Double>,
                                     policy: RefuelPolicy = .standard) -> [TrackPoint] {
        guard route.points.count >= 2 else { return route.points }
        let lo = max(0, range.lowerBound), hi = min(route.lengthM, range.upperBound)
        guard hi >= lo else { return [] }
        let span = hi - lo
        let spacing = max(policy.querySpacingM, span / Double(max(2, policy.maxQueryPoints - 1)))
        var out: [TrackPoint] = [point(route, at: lo)]
        var last = lo
        for (i, m) in route.alongM.enumerated() where m > lo + 1 && m < hi - 1 && m - last >= spacing * 0.999 {
            out.append(route.points[i])
            last = m
        }
        if hi > lo { out.append(point(route, at: hi)) }
        return Array(out.prefix(policy.maxQueryPoints))
    }

    /// The point `m` router metres along the route.
    public static func point(_ route: RefuelRoute, at m: Double) -> TrackPoint {
        let a = route.alongM
        guard let first = route.points.first else { return TrackPoint(lat: 0, lon: 0) }
        if m <= 0 || a.count < 2 { return first }
        if m >= route.lengthM { return route.points[route.points.count - 1] }
        var lo = 0, hi = a.count - 1
        while hi - lo > 1 {
            let mid = (lo + hi) / 2
            if a[mid] <= m { lo = mid } else { hi = mid }
        }
        let seg = a[hi] - a[lo]
        let t = seg > 0 ? (m - a[lo]) / seg : 0
        let p = route.points[lo], q = route.points[hi]
        return TrackPoint(lat: p.lat + (q.lat - p.lat) * t, lon: p.lon + (q.lon - p.lon) * t)
    }

    // MARK: 2. Stations on the route

    /// Projects each place on its nearest segment among those overlapping `range` widened by 2 km (all of
    /// them when nil), so a station near another part of the route is never placed there; `rank` drops the
    /// ones outside the corridor.
    public static func project(_ places: [Place], on route: RefuelRoute,
                               range: ClosedRange<Double>? = nil) -> [RouteStation] {
        let pts = route.points, a = route.alongM
        guard pts.count >= 2 else { return [] }
        let lo = (range?.lowerBound ?? 0) - 2_000, hi = (range?.upperBound ?? route.lengthM) + 2_000
        var out: [RouteStation] = []
        for place in places where GeoMath.isValidCoordinate(lat: place.lat, lon: place.lon) {
            var best: (along: Double, off: Double)?
            for i in 0 ..< pts.count - 1 where a[i + 1] >= lo && a[i] <= hi {
                let s = GeoMath.projectOntoSegment(lat: place.lat, lon: place.lon, aLat: pts[i].lat, aLon: pts[i].lon,
                                                   bLat: pts[i + 1].lat, bLon: pts[i + 1].lon)
                if best == nil || s.distanceM < best!.off {
                    best = (a[i] + s.t * (a[i + 1] - a[i]), s.distanceM)
                }
            }
            if let best { out.append(RouteStation(place: place, alongM: best.along, offRouteM: best.off)) }
        }
        return out
    }

    // MARK: 3. Pick

    public static func rank(_ stations: [RouteStation], for need: RefuelNeed,
                            policy: RefuelPolicy = .standard) -> [RefuelOption] {
        let kept = dedupe(stations.filter {
            $0.offRouteM <= policy.corridorM && $0.alongM >= need.progressM && $0.alongM + $0.offRouteM <= need.window.endM
        }).sorted { $0.alongM < $1.alongM }
        guard !kept.isEmpty else { return [] }
        let inWindow = kept.filter { need.window.contains($0.alongM) }
        let pick: RouteStation
        if let least = inWindow.map(\.detourM).min(),
           let first = inWindow.first(where: { $0.detourM <= least + policy.equalDetourM }) {
            pick = first
        } else {
            pick = kept[kept.count - 1]
        }
        let lastAlong = kept[kept.count - 1].alongM
        func option(_ s: RouteStation) -> RefuelOption {
            RefuelOption(station: s, inWindow: need.window.contains(s.alongM), lastChance: s.alongM >= lastAlong)
        }
        // Alternatives: the backup after the pick, the one before it, then the rest of the window in order.
        var order: [RouteStation] = [pick]
        if let after = kept.first(where: { $0.alongM > pick.alongM }) { order.append(after) }
        if let before = kept.last(where: { $0.alongM < pick.alongM }) { order.append(before) }
        order += inWindow
        var options: [RefuelOption] = []
        for s in order where options.count < policy.maxOptions && !options.contains(where: { $0.station == s }) {
            options.append(option(s))
        }
        return options
    }

    /// One station per place (OSM maps some stations as a node and a way).
    static func dedupe(_ stations: [RouteStation]) -> [RouteStation] {
        var out: [RouteStation] = []
        for s in stations where !out.contains(where: { GeoMath.approxMetres($0.place.lat, $0.place.lon, s.place.lat, s.place.lon) < 60 }) {
            out.append(s)
        }
        return out
    }

    /// The need with its options from `places` (the stations a corridor search returned).
    public static func plan(_ need: RefuelNeed, route: RefuelRoute, places: [Place],
                            searched: ClosedRange<Double>? = nil, policy: RefuelPolicy = .standard) -> RefuelNeed {
        var n = need
        n.options = rank(project(places, on: route, range: searched), for: need, policy: policy)
        return n
    }
}
