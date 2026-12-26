// SPDX-License-Identifier: AGPL-3.0-or-later
//
// Where a search looks when it is for a planned route and not for where the rider is now
// (docs/spec/navigation-dash.md §7.7).

import Foundation

public struct SearchArea: Sendable, Equatable {
    /// The last place of the plan: names near it come first.
    public var near: GeoPoint?
    /// The plan's road: a kind of place is looked for along it.
    public var road: RefuelRoute?

    public init(near: GeoPoint? = nil, road: RefuelRoute? = nil) { self.near = near; self.road = road }

    /// Beside the road: farther than this, going there is a detour.
    public static let besideRoadM = 2_000.0
    /// A stop this close along the road is the same place.
    public static let samePlaceM = 300.0
    /// Two passes by the same place (out and back) differ by the width of the road, not more.
    static let samePassM = 50.0

    /// Metres along the road to the first pass by `p`. nil: no road, or it does not go by.
    public func alongM(_ p: GeoPoint) -> Double? {
        guard let road, road.points.count >= 2 else { return nil }
        let points = road.points, along = road.alongM
        var passes: [(along: Double, off: Double)] = []
        var least = Double.infinity
        for i in 0 ..< points.count - 1 {
            let s = GeoMath.projectOntoSegment(lat: p.lat, lon: p.lon, aLat: points[i].lat, aLon: points[i].lon,
                                               bLat: points[i + 1].lat, bLon: points[i + 1].lon)
            guard s.distanceM <= Self.besideRoadM, s.distanceM < least + Self.samePassM else { continue }
            least = min(least, s.distanceM)
            passes.append((along[i] + s.t * (along[i + 1] - along[i]), s.distanceM))
        }
        return passes.first { $0.off <= least + Self.samePassM }?.along
    }

    /// The places beside the road, in riding order.
    func beside(_ places: [Place]) -> [Place] {
        places.compactMap { p in alongM(p.point).map { (p, $0) } }.sorted { $0.1 < $1.1 }.map(\.0)
    }

    /// The road as a station query takes it: a whole day fits, and curves are not cut.
    var queryLine: [TrackPoint] {
        guard let road else { return [] }
        var policy = RefuelPolicy.standard
        policy.querySpacingM = 1_500
        policy.maxQueryPoints = 250
        return RefuelPlanner.queryPolyline(road, range: 0 ... max(0, road.lengthM), policy: policy)
    }
}
