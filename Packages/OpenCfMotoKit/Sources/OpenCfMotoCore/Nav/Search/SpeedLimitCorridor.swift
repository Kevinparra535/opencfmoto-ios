// SPDX-License-Identifier: AGPL-3.0-or-later
// The trip pack's speed limits (docs/spec/navigation-dash.md §15 «Trip pack»): instead of one Overpass lookup
// every 12 s for the whole ride, the limits along the route are fetched once, a stretch at a time, when the trip
// starts. Each answer holds every way with a `maxspeed` near the stretch, with its geometry; the route is then
// sampled and each SpeedLimitService cell it crosses gets the limit of the nearest way (or "—" when none is
// within the radius, as a live lookup that finds nothing). Lookups in a packed cell never reach the network.

import Foundation

/// A way with a speed limit, as Overpass returns it with `out tags geom`.
public struct SpeedLimitWay: Sendable, Equatable {
    public var limit: SpeedLimit
    public var points: [TrackPoint]
    public init(limit: SpeedLimit, points: [TrackPoint]) { self.limit = limit; self.points = points }
}

public enum SpeedLimitCorridor {
    /// A way counts for a route point within this distance (the live lookup's 25 m, plus GPS and geometry slack).
    public static let radiusM = 30
    /// One Overpass request covers this much route.
    public static let stretchM = 25_000.0
    /// Vertices closer than this to the previous one are left out of the query.
    public static let vertexSpacingM = 30.0
    /// The route is sampled this often to find the cells it crosses.
    public static let sampleSpacingM = 20.0

    /// Stretches of the route, one request each.
    public static func stretches(lengthM: Double) -> [ClosedRange<Double>] {
        guard lengthM.isFinite, lengthM > 0 else { return [] }
        var out: [ClosedRange<Double>] = []
        var lo = 0.0
        while lo < lengthM {
            let hi = min(lengthM, lo + stretchM)
            out.append(lo ... hi)
            lo = hi
        }
        return out
    }

    /// The route between `range` metres (haversine along the polyline), thinned to `vertexSpacingM`, ends kept.
    public static func polyline(_ route: [TrackPoint], range: ClosedRange<Double>) -> [TrackPoint] {
        let pts = route.filter { GeoMath.isValidCoordinate(lat: $0.lat, lon: $0.lon) }
        guard pts.count >= 2 else { return pts }
        let cum = GeoMath.cumulativeDistances(pts)
        var out: [TrackPoint] = []
        func at(_ m: Double) -> TrackPoint {
            guard let i = cum.firstIndex(where: { $0 >= m }) else { return pts[pts.count - 1] }
            if i == 0 { return pts[0] }
            let span = cum[i] - cum[i - 1]
            let k = span > 0 ? (m - cum[i - 1]) / span : 0
            return TrackPoint(lat: pts[i - 1].lat + (pts[i].lat - pts[i - 1].lat) * k,
                              lon: pts[i - 1].lon + (pts[i].lon - pts[i - 1].lon) * k)
        }
        out.append(at(range.lowerBound))
        var last = range.lowerBound
        for (i, m) in cum.enumerated() where m > range.lowerBound && m < range.upperBound && m - last >= vertexSpacingM {
            out.append(pts[i])
            last = m
        }
        let end = at(range.upperBound)
        if out.last != end { out.append(end) }
        return out
    }

    /// `way(around:R,lat1,lon1,…)["maxspeed"]; out tags geom;` — 5 decimals (≈ 1 m) against a 30 m radius.
    public static func query(polyline: [TrackPoint], radiusM: Int = radiusM) -> String? {
        var coords: [String] = []
        for p in polyline where GeoMath.isValidCoordinate(lat: p.lat, lon: p.lon) {
            let c = NavNumberFormat.javaString(PlaceSearch.roundedCoordinate(p.lat, decimals: 5)) + ","
                + NavNumberFormat.javaString(PlaceSearch.roundedCoordinate(p.lon, decimals: 5))
            if coords.last != c { coords.append(c) }
        }
        guard !coords.isEmpty else { return nil }
        return """
        [out:json][timeout:25];
        way(around:\(radiusM),\(coords.joined(separator: ",")))["maxspeed"];
        out tags geom;
        """
    }

    /// The ways of an answer (no geometry, no valid point or an empty `maxspeed` → left out).
    static func parse(_ root: NavJSON) -> [SpeedLimitWay] {
        var out: [SpeedLimitWay] = []
        for el in root["elements"].elements {
            let raw = el["tags"]["maxspeed"].string("").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !raw.isEmpty else { continue }
            var pts: [TrackPoint] = []
            for g in el["geometry"].elements {
                guard let lat = g["lat"].doubleOrNil, let lon = g["lon"].doubleOrNil,
                      GeoMath.isValidCoordinate(lat: lat, lon: lon) else { continue }
                pts.append(TrackPoint(lat: lat, lon: lon))
            }
            guard !pts.isEmpty else { continue }
            out.append(SpeedLimitWay(limit: SpeedLimit(kmh: SpeedLimitParsing.parseMaxspeedKmh(raw), label: raw), points: pts))
        }
        return out
    }

    /// The SpeedLimitService cells the route crosses between `range`, each with the limit of the way nearest
    /// to the route there (searched at every sample in the cell; the nearest across them wins), or "—".
    public static func cells(route raw: [TrackPoint], range: ClosedRange<Double>, ways: [SpeedLimitWay],
                             radiusM: Double = Double(radiusM)) -> [String: SpeedLimit] {
        let route = raw.filter { GeoMath.isValidCoordinate(lat: $0.lat, lon: $0.lon) }
        guard !route.isEmpty else { return [:] }
        let index = SegmentIndex(ways: ways, radiusM: radiusM)
        var best: [String: (d: Double, way: Int?)] = [:]
        func visit(_ p: TrackPoint) {
            let key = SpeedLimitService.cacheKey(lat: p.lat, lon: p.lon)
            let hit = index.nearest(p, within: radiusM)
            let d = hit?.distanceM ?? .infinity
            if let old = best[key] {
                if d < old.d { best[key] = (d, hit?.way) }
            } else {
                best[key] = (d, hit?.way)
            }
        }
        if route.count == 1 {
            visit(route[0])
        } else {
            let cum = GeoMath.cumulativeDistances(route)
            for i in 1 ..< route.count {
                let a = route[i - 1], b = route[i]
                let lo = cum[i - 1], hi = cum[i]
                guard hi >= range.lowerBound, lo <= range.upperBound else { continue }
                let span = hi - lo
                let from = max(lo, range.lowerBound), to = min(hi, range.upperBound)
                var m = from
                while true {
                    let k = span > 0 ? (m - lo) / span : 0
                    visit(TrackPoint(lat: a.lat + (b.lat - a.lat) * k, lon: a.lon + (b.lon - a.lon) * k))
                    if m >= to { break }
                    m = min(to, m + sampleSpacingM)
                }
            }
        }
        var out: [String: SpeedLimit] = [:]
        for (key, v) in best {
            out[key] = v.way.map { ways[$0].limit } ?? SpeedLimit(kmh: nil, label: "—")
        }
        return out
    }

    /// Way segments bucketed on a ~55 m grid, so each route sample checks only the segments near it.
    struct SegmentIndex {
        static let cell = 0.0005
        struct Segment { var way: Int; var a: TrackPoint; var b: TrackPoint }
        var buckets: [Int64: [Segment]] = [:]

        init(ways: [SpeedLimitWay], radiusM: Double) {
            for (w, way) in ways.enumerated() {
                let pts = way.points
                let pairs = pts.count == 1 ? [(pts[0], pts[0])] : Array(zip(pts, pts.dropFirst()))
                for (a, b) in pairs {
                    let padLat = radiusM / GeoMath.metresPerDegree
                    let padLon = radiusM / (GeoMath.metresPerDegree * max(cos(GeoMath.toRadians(a.lat)), 0.01))
                    let i0 = Self.bucket(min(a.lat, b.lat) - padLat), i1 = Self.bucket(max(a.lat, b.lat) + padLat)
                    let j0 = Self.bucket(min(a.lon, b.lon) - padLon), j1 = Self.bucket(max(a.lon, b.lon) + padLon)
                    // A segment spanning a huge area (bad data) is skipped rather than flooding the grid.
                    guard (i1 - i0 + 1) * (j1 - j0 + 1) <= 40_000 else { continue }
                    for i in i0 ... i1 {
                        for j in j0 ... j1 { buckets[Self.key(i, j), default: []].append(Segment(way: w, a: a, b: b)) }
                    }
                }
            }
        }

        static func bucket(_ deg: Double) -> Int64 { Int64((deg / cell).rounded(.down)) }
        static func key(_ i: Int64, _ j: Int64) -> Int64 { (i &* 4_000_003) &+ j }

        func nearest(_ p: TrackPoint, within radiusM: Double) -> (way: Int, distanceM: Double)? {
            guard let segs = buckets[Self.key(Self.bucket(p.lat), Self.bucket(p.lon))] else { return nil }
            var best: (Int, Double)?
            for s in segs {
                let d = GeoMath.projectOntoSegment(lat: p.lat, lon: p.lon, aLat: s.a.lat, aLon: s.a.lon,
                                                   bLat: s.b.lat, bLon: s.b.lon).distanceM
                guard d <= radiusM else { continue }
                if best == nil || d < best!.1 || (d == best!.1 && s.way < best!.0) { best = (s.way, d) }
            }
            return best
        }
    }
}

extension OverpassClient {
    /// The ways with a speed limit along `polyline` (one request).
    public func maxspeedAlong(polyline: [TrackPoint], radiusM: Int = SpeedLimitCorridor.radiusM) async throws -> [SpeedLimitWay] {
        guard let q = SpeedLimitCorridor.query(polyline: polyline, radiusM: radiusM) else { return [] }
        return SpeedLimitCorridor.parse(try await post(q))
    }
}

extension SpeedLimitService {
    /// Speed limits of the trip pack: a packed cell answers every lookup without the network, for as long as
    /// the trip lasts (`clearPacked`).
    public func pack(_ cells: [String: SpeedLimit]) {
        packLock.lock()
        packed.merge(cells) { _, new in new }
        packLock.unlock()
    }

    public func clearPacked() {
        packLock.lock(); packed = [:]; packLock.unlock()
    }

    public var packedCells: [String: SpeedLimit] {
        packLock.lock(); defer { packLock.unlock() }
        return packed
    }

    func packedLimit(_ key: String) -> SpeedLimit? {
        packLock.lock(); defer { packLock.unlock() }
        return packed[key]
    }
}
