// SPDX-License-Identifier: AGPL-3.0-or-later
// «Manejar por día» (docs/spec/rutas.md): where to cut a long way into days and where to sleep. Pure: from the plan, its
// hours and its road, the stretch where the day should end, and from the towns and lodgings of the map near that
// stretch, the best one. `OverpassClient.nights` asks for them.

import Foundation

/// The stretch of the road where a day should end.
public struct PlanNightSpot: Sendable, Equatable {
    /// The night goes before this stop of the plan.
    public var index: Int
    /// Metres of the trip where the day would end if there were a bed anywhere.
    public var targetM: Double
    /// From here to here there is still day enough behind and not too much.
    public var windowM: ClosedRange<Double>
    public init(index: Int, targetM: Double, windowM: ClosedRange<Double>) {
        self.index = index; self.targetM = targetM; self.windowM = windowM
    }
}

/// Somewhere to sleep near the road.
public struct PlanNightPlace: Sendable, Equatable, Identifiable {
    public var place: Place
    /// Hotels and the like the map knows in the town; 1 for a lodging itself.
    public var lodgings: Int
    /// Where the road passes nearest, in metres of the trip, and how far from it.
    public var alongM: Double
    public var offM: Double
    /// Riding that day up to here.
    public var ridingSec: Double
    /// A stop of the plan already.
    public var stop: UUID?
    /// A town, not a lodging.
    public var isTown: Bool

    public var id: String { "\(place.name)|\(place.lat)|\(place.lon)" }
}

public enum PlanNights {
    /// «Hasta 5 h» still takes 5 h 15 without cutting the day.
    public static let slack = 1.05
    /// Days are measured shorter than asked: the town is hardly ever where the day should end.
    static let aim = 0.95
    /// Towns and lodgings this close to the road.
    public static let nearRoadM = 6_000

    public static func isTooLong(_ ridingSec: Double, hours: Double) -> Bool { ridingSec > hours * 3600 * slack }

    /// Where day `day` should end when it is longer than `hours`, riding from `fromM` (nil: from its start). nil: it fits.
    public static func spot(_ plan: PlannedRoute, timeline t: PlanTimeline, day: Int, fromM: Double? = nil, hours: Double) -> PlanNightSpot? {
        guard t.days.indices.contains(day), t.stops.count == plan.stops.count else { return nil }
        let d = t.days[day]
        let start = t.ridingSec(at: max(fromM ?? d.fromM, d.fromM)), end = t.ridingSec(at: d.fromM + d.distanceM)
        let left = end - start, most = hours * 3600
        guard hours > 0, isTooLong(left, hours: hours) else { return nil }
        let share = left / max(2, (left / (most * aim)).rounded(.up))
        let target = t.alongM(ridingSec: start + share)
        let low = t.alongM(ridingSec: start + share * 0.6), high = t.alongM(ridingSec: start + min(share * 1.25, most * slack))
        let index = t.stops.indices.first { d.stops.contains($0) && t.stops[$0].alongM > target } ?? d.stops.upperBound
        return PlanNightSpot(index: index, targetM: target, windowM: low ... max(high, target))
    }

    /// The road of the stretch, as the map is asked for it: a point every few kilometres.
    public static func queryLine(_ road: RefuelRoute, window: ClosedRange<Double>) -> [TrackPoint] {
        var policy = RefuelPolicy.standard
        policy.querySpacingM = 4_000
        policy.maxQueryPoints = 50
        return RefuelPlanner.queryPolyline(road, range: window, policy: policy)
    }

    /// The places found, best first: near where the day should end, near the road, and with beds. `fromM`: where the day
    /// starts.
    public static func ranked(_ found: (towns: [Place], lodgings: [Place]), plan: PlannedRoute, timeline t: PlanTimeline, road: RefuelRoute,
                              spot: PlanNightSpot, fromM: Double) -> [PlanNightPlace] {
        guard road.lengthM > 0, t.distanceM > 0 else { return [] }
        // The road's own metres and the sum of its legs differ by a hair.
        let k = t.distanceM / road.lengthM
        let ids = road.alongM.indices.filter { spot.windowM.contains(road.alongM[$0] * k) }
        guard !ids.isEmpty else { return [] }
        let start = t.ridingSec(at: fromM), target = t.ridingSec(at: spot.targetM)
        func nearest(_ p: GeoPoint) -> (along: Double, off: Double) {
            var best = (along: 0.0, off: Double.infinity)
            for i in ids {
                let off = GeoMath.approxMetres(p.lat, p.lon, road.points[i].lat, road.points[i].lon)
                if off < best.off { best = (road.alongM[i] * k, off) }
            }
            return best
        }
        var out: [(PlanNightPlace, Double)] = []
        func add(_ p: Place, beds: Int, isTown: Bool, stop: UUID? = nil) {
            let at = nearest(p.point)
            guard at.off <= Double(nearRoadM) * 1.3 else { return }
            let sec = t.ridingSec(at: at.along)
            let late = (sec - target) / 60
            var cost = (late > 0 ? late * 1.4 : -late) + at.off / 1000 * 3
            if beds > 0 { cost -= 25 }
            if beds >= 3 { cost -= 10 }
            // The map knows few hostels: a town without any still likely has them; a hamlet, not so.
            if isTown { cost -= p.category == "village" ? 4 : beds > 0 ? 15 : 30 }
            if stop != nil { cost -= 20 }
            out.append((PlanNightPlace(place: p, lodgings: beds, alongM: at.along, offM: at.off, ridingSec: sec - start, stop: stop, isTown: isTown), cost))
        }
        func beds(near p: Place) -> Int { found.lodgings.filter { GeoMath.approxMetres(p.lat, p.lon, $0.lat, $0.lon) <= 4_000 }.count }
        for (i, s) in plan.stops.enumerated() where s.kind != .fuel && s.kind != .sleep && t.stops.indices.contains(i) {
            guard spot.windowM.contains(t.stops[i].alongM) else { continue }
            if isTown(s.place.category) { add(s.place, beds: beds(near: s.place), isTown: true, stop: s.id) }
            else if PlannedStop.kind(forCategory: s.place.category) == .sleep { add(s.place, beds: 1, isTown: false, stop: s.id) }
        }
        let own = out.map(\.0.place)
        for p in found.towns where !own.contains(where: { GeoMath.approxMetres($0.lat, $0.lon, p.lat, p.lon) < 1_500 }) {
            add(p, beds: beds(near: p), isTown: true)
        }
        for p in found.lodgings where !own.contains(where: { $0.isSameLocation(as: p) }) { add(p, beds: 1, isTown: false) }
        return out.enumerated().sorted { ($0.element.1, $0.offset) < ($1.element.1, $1.offset) }.map(\.element.0)
    }

    static func isTown(_ category: String) -> Bool { ["city", "town", "village"].contains(category) }
}

public extension OverpassClient {
    /// Towns and places to sleep along a stretch of road.
    static func nightsQuery(line: [TrackPoint], radiusM: Int = PlanNights.nearRoadM) -> String? {
        guard !line.isEmpty else { return nil }
        // ~110 m, as every search along a road.
        let points = line.map {
            "\(NavNumberFormat.javaString(PlaceSearch.roundedCoordinate($0.lat, decimals: 3))),\(NavNumberFormat.javaString(PlaceSearch.roundedCoordinate($0.lon, decimals: 3)))"
        }.joined(separator: ",")
        return """
        [out:json][timeout:25];
        node["place"~"^(city|town|village)$"](around:\(radiusM),\(points));
        out center 150;
        nwr["tourism"~"^(hotel|hostel|motel|guest_house)$"](around:\(radiusM),\(points));
        out center 300;
        """
    }

    func nights(line: [TrackPoint]) async throws -> (towns: [Place], lodgings: [Place]) {
        guard let query = Self.nightsQuery(line: line) else { return ([], []) }
        return Self.parseNights(try await post(query))
    }

    internal static func parseNights(_ root: NavJSON) -> (towns: [Place], lodgings: [Place]) {
        var towns: [Place] = [], lodgings: [Place] = []
        for o in root["elements"].elements {
            let at = o.has("lat") ? o : o["center"]
            guard let lat = at["lat"].doubleOrNil, let lon = at["lon"].doubleOrNil, GeoMath.isValidCoordinate(lat: lat, lon: lon) else { continue }
            let tags = o["tags"], name = tags["name"].string("").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { continue }
            let town = tags["place"].string(""), bed = tags["tourism"].string("")
            if PlanNights.isTown(town) { towns.append(Place(name: name, lat: lat, lon: lon, category: town)) }
            else if !bed.isEmpty { lodgings.append(Place(name: name, lat: lat, lon: lon, category: bed)) }
        }
        return (towns, lodgings)
    }
}
