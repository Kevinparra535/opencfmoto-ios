// SPDX-License-Identifier: AGPL-3.0-or-later
// The trip pack (docs/spec/navigation-dash.md §15 «Trip pack»): everything the ride needs, fetched once when the
// rider starts the trip, so the map never goes blank in a valley without signal and the app does not keep
// asking servers while riding.
//
// - Map tiles along the route, in zoom bands (`TripPackPolicy`): the riding zooms close to the route, the
//   overview zooms wider. Ordered by distance along the route, so the first kilometres are ready first. A
//   budget caps the count; whole bands are dropped from the least useful end when a route is too long.
// - Fuel stations along the whole route (RefuelPlanModel) and speed limits along it (SpeedLimitService.prefill).
// Pure maths here; the downloads happen in the tile cache and the services.

import Foundation

/// One map tile (Web-Mercator z/x/y).
public struct TripPackTile: Hashable, Sendable, Codable {
    public var z: Int
    public var x: Int
    public var y: Int
    public init(z: Int, x: Int, y: Int) { self.z = z; self.x = x; self.y = y }
}

/// Tiles of one zoom within `radiusM` of the route.
public struct TripPackBand: Sendable, Equatable {
    public var zoom: Int
    public var radiusM: Double
    public init(zoom: Int, radiusM: Double) { self.zoom = zoom; self.radiusM = radiusM }
}

public struct TripPackPolicy: Sendable, Equatable {
    /// Most useful first: a band that does not fit the budget is dropped with every band after it… except the
    /// first, which is cut at the budget (the start of the route first).
    public var bands: [TripPackBand]
    public var maxTiles: Int
    /// Tiles are ordered by stretches of this length along the route, every band of a stretch together.
    public var stretchM: Double

    /// The dash follows the bike at zoom ≈ 15.5–18 (speed ladder) and draws a deeper zoom from its parent tile:
    /// z16 close to the route covers riding speeds, z17 sharpens towns, z14 / z12 keep the map drawn when the
    /// rider looks around or leaves the route.
    public static let standard = TripPackPolicy(
        bands: [TripPackBand(zoom: 16, radiusM: 350), TripPackBand(zoom: 14, radiusM: 1_500),
                TripPackBand(zoom: 12, radiusM: 6_000), TripPackBand(zoom: 17, radiusM: 160),
                TripPackBand(zoom: 15, radiusM: 700)],
        maxTiles: 4_000, stretchM: 5_000)

    public init(bands: [TripPackBand], maxTiles: Int, stretchM: Double) {
        self.bands = bands; self.maxTiles = maxTiles; self.stretchM = stretchM
    }
}

public struct TripPackTilePlan: Sendable, Equatable {
    /// In download order.
    public var tiles: [TripPackTile]
    /// Zooms left out (or cut) by the budget.
    public var droppedZooms: [Int]
    /// The first band was cut: the pack covers the route only up to this many metres.
    public var coveredM: Double?
}

public enum TripPackPlanner {
    /// The tiles for `route` (untrusted points: NaN and out-of-range coordinates are skipped).
    public static func tiles(route raw: [TrackPoint], policy: TripPackPolicy = .standard, maxZoom: Int = 19) -> TripPackTilePlan {
        let route = raw.filter { GeoMath.isValidCoordinate(lat: $0.lat, lon: $0.lon) }
        guard route.count >= 1, policy.maxTiles > 0 else { return TripPackTilePlan(tiles: [], droppedZooms: [], coveredM: nil) }
        var accepted: [(tile: TripPackTile, along: Double, band: Int)] = []
        var dropped: [Int] = []
        var coveredM: Double?
        var seen = Set<TripPackTile>()
        for (bandIndex, band) in policy.bands.enumerated() {
            guard band.zoom >= 0, band.zoom <= min(maxZoom, 22) else { dropped.append(band.zoom); continue }
            let keys = cover(route, zoom: band.zoom, radiusM: band.radiusM).filter { !seen.contains($0.tile) }
            let room = policy.maxTiles - accepted.count
            if keys.count <= room {
                for k in keys { seen.insert(k.tile); accepted.append((k.tile, k.along, bandIndex)) }
            } else if bandIndex == 0 {
                let cut = keys.prefix(room)
                for k in cut { seen.insert(k.tile); accepted.append((k.tile, k.along, bandIndex)) }
                coveredM = cut.last?.along ?? 0
                dropped.append(band.zoom)
                dropped += policy.bands.dropFirst().map(\.zoom)
                break
            } else {
                dropped.append(band.zoom)
            }
        }
        let stretch = max(policy.stretchM, 1)
        let ordered = accepted.enumerated().sorted { a, b in
            let sa = Int(a.element.along / stretch), sb = Int(b.element.along / stretch)
            if sa != sb { return sa < sb }
            if a.element.band != b.element.band { return a.element.band < b.element.band }
            return a.offset < b.offset
        }
        return TripPackTilePlan(tiles: ordered.map(\.element.tile), droppedZooms: dropped, coveredM: coveredM)
    }

    /// Tiles within `radiusM` of the polyline, each with the route distance where it is first needed.
    static func cover(_ route: [TrackPoint], zoom: Int, radiusM: Double) -> [(tile: TripPackTile, along: Double)] {
        var out: [(TripPackTile, Double)] = []
        var seen = Set<TripPackTile>()
        let r = max(0, min(radiusM, 50_000))
        func add(_ lat: Double, _ lon: Double, _ along: Double) {
            let dLat = r / GeoMath.metresPerDegree
            let dLon = r / (GeoMath.metresPerDegree * max(cos(lat * .pi / 180), 0.01))
            let x0 = tileX(lon: lon - dLon, zoom: zoom), x1 = tileX(lon: lon + dLon, zoom: zoom)
            let y0 = tileY(lat: lat + dLat, zoom: zoom), y1 = tileY(lat: lat - dLat, zoom: zoom)
            for x in x0 ... x1 {
                for y in y0 ... y1 {
                    let t = TripPackTile(z: zoom, x: x, y: y)
                    if seen.insert(t).inserted { out.append((t, along)) }
                }
            }
        }
        add(route[0].lat, route[0].lon, 0)
        var along = 0.0
        for (a, b) in zip(route, route.dropFirst()) {
            let d = GeoMath.haversineM(a.lat, a.lon, b.lat, b.lon)
            let step = max(1, min(max(r, 1), tileMeters(lat: (a.lat + b.lat) / 2, zoom: zoom) / 2))
            let n = max(1, Int((d / step).rounded(.up)))
            for k in 1 ... n {
                let t = Double(k) / Double(n)
                add(a.lat + (b.lat - a.lat) * t, a.lon + (b.lon - a.lon) * t, along + d * t)
            }
            along += d
        }
        return out
    }

    static func tileX(lon: Double, zoom: Int) -> Int {
        let n = Double(1 << zoom)
        let l = min(max(lon, -180), 180)
        return min(max(Int(((l + 180) / 360 * n).rounded(.down)), 0), (1 << zoom) - 1)
    }

    static func tileY(lat: Double, zoom: Int) -> Int {
        let n = Double(1 << zoom)
        let la = min(max(lat, -85.05112878), 85.05112878) * .pi / 180
        let y = (1 - log(tan(la) + 1 / cos(la)) / .pi) / 2 * n
        return min(max(Int(y.rounded(.down)), 0), (1 << zoom) - 1)
    }

    static func tileMeters(lat: Double, zoom: Int) -> Double {
        40_075_016.686 * max(cos(lat * .pi / 180), 0.01) / Double(1 << zoom)
    }

    /// Stretches of the route for the whole-route station search: one Overpass request each.
    public static func stationRanges(lengthM: Double, policy: RefuelPolicy = .standard) -> [ClosedRange<Double>] {
        guard lengthM.isFinite, lengthM > 0 else { return [] }
        let span = policy.querySpacingM * Double(max(2, policy.maxQueryPoints) - 1)
        var out: [ClosedRange<Double>] = []
        var lo = 0.0
        while lo < lengthM {
            let hi = min(lengthM, lo + span)
            out.append(lo ... hi)
            lo = hi
        }
        return out
    }
}

/// How far the trip pack's map download got (TileImageCache.pack).
public struct TripPackTileProgress: Sendable, Equatable {
    public enum Outcome: String, Sendable, Equatable {
        /// Still downloading.
        case running
        /// Every tile was tried.
        case finished
        /// The network went away: the rest was not tried.
        case offline
        /// The tile source does not allow downloading ahead (OpenStreetMap Foundation servers).
        case refused
        /// Cancelled, or the tile source changed.
        case cancelled
    }

    public var total: Int
    /// Already on disk and fresh.
    public var cached = 0
    public var downloaded = 0
    public var failed = 0
    /// Not tried (offline, refused, cancelled).
    public var skipped = 0
    public var outcome: Outcome = .running

    public init(total: Int, outcome: Outcome = .running) { self.total = total; self.outcome = outcome }

    /// On disk now.
    public var ready: Int { cached + downloaded }
    public var done: Int { cached + downloaded + failed + skipped }
    public var fraction: Double { total > 0 ? min(1, Double(done) / Double(total)) : 1 }
    /// The share of the tiles on disk.
    public var readyFraction: Double { total > 0 ? min(1, Double(ready) / Double(total)) : 1 }
}
