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

    /// The places beside the road, in riding order. More than `limit`: some of each stretch, so that a city at the
    /// start does not use up the list and the far end is there too.
    func beside(_ places: [Place], limit: Int = .max) -> [Place] {
        let all = places.compactMap { p in alongM(p.point).map { (place: p, at: $0) } }.sorted { $0.at < $1.at }
        guard all.count > limit, limit > 0, let lengthM = road?.lengthM, lengthM > 0 else { return all.map(\.place) }
        var stretches = [[Int]](repeating: [], count: max(1, limit / 4))
        for (i, p) in all.enumerated() {
            stretches[min(stretches.count - 1, max(0, Int(p.at / lengthM * Double(stretches.count))))].append(i)
        }
        // In turns, one of each stretch, while there is room; inside a stretch, spaced out.
        stretches = stretches.map(Self.spacedOut)
        var taken: [Int] = []
        for turn in 0 ..< all.count where taken.count < limit {
            for s in stretches where turn < s.count && taken.count < limit { taken.append(s[turn]) }
        }
        return taken.sorted().map { all[$0].place }
    }

    /// The same items, so that any first few of them are spread over the list: the first, the middle, the quarters…
    private static func spacedOut(_ s: [Int]) -> [Int] {
        var out: [Int] = [], left = Set(s), step = s.count
        while step > 0, !left.isEmpty {
            for i in Swift.stride(from: 0, to: s.count, by: step) where left.remove(s[i]) != nil { out.append(s[i]) }
            step /= 2
        }
        return out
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
