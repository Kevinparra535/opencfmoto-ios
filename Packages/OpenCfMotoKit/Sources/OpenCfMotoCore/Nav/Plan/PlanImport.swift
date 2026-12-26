// SPDX-License-Identifier: AGPL-3.0-or-later
// A GPX file as a plan the rider can change («Traer una ruta»): its named points become the stops, in the order the
// track passes them. A track without points keeps a few of its own, so the road drawn between them follows it.
// The exact line is not kept: to ride a track as it is, open it in the map («Seguir el GPX tal cual»).

import Foundation

public enum PlanImport {
    /// A waypoint farther than this from the track is not on the way.
    public static let onTrackM = 1_500.0
    /// The track ends where it began: a round trip.
    public static let loopM = 500.0
    /// Points kept from a track that names none.
    static let shapePoints = 4

    public struct Names: Sendable {
        public var start: String
        public var end: String
        /// Name of the k-th point taken from the track (1-based).
        public var point: @Sendable (Int) -> String
        public init(start: String, end: String, point: @escaping @Sendable (Int) -> String) {
            self.start = start; self.end = end; self.point = point
        }
    }

    /// nil: nothing to ride (fewer than two different points). `dropped`: named points left out because a plan holds 8.
    public static func plan(_ track: GpxTrack, names: Names, now: TimeInterval) -> (plan: PlannedRoute, dropped: Int)? {
        func valid(_ p: TrackPoint) -> Bool { GeoMath.isValidCoordinate(lat: p.lat, lon: p.lon) }
        let line = track.points.filter(valid), marks = track.waypoints.filter(valid)
        guard let first = line.first ?? marks.first else { return nil }
        func place(_ p: TrackPoint, _ fallback: String) -> Place {
            let own = p.name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return Place(name: own.isEmpty ? fallback : own, lat: p.lat, lon: p.lon)
        }
        func far(_ a: TrackPoint, _ b: TrackPoint) -> Bool { GeoMath.haversineM(a.point, b.point) > 50 }

        let last = line.last ?? marks.last ?? first
        // Waypoints only, or a short list of route points: that list is the plan.
        let isLoop = GeoMath.haversineM(first.point, last.point) <= loopM && line.count > 2
        var middle: [TrackPoint]
        if line.count < 2 {
            middle = Array(marks.dropFirst(line.isEmpty ? 1 : 0).dropLast(line.isEmpty ? 1 : 0))
        } else if line.count <= PlannedRoute.maxStops + 2, marks.isEmpty {
            middle = Array(line.dropFirst().dropLast())
        } else {
            middle = alongTrack(marks, line).filter { far($0, first) && far($0, last) }
        }
        if middle.isEmpty, line.count > 2 { middle = shape(line, count: isLoop ? shapePoints : shapePoints - 1) }

        var places: [Place] = []
        for (i, p) in middle.enumerated() {
            let next = place(p, names.point(i + 1))
            if places.last?.isSameLocation(as: next) != true { places.append(next) }
        }
        let room = PlannedRoute.maxStops - (isLoop ? 0 : 1)
        let dropped = max(0, places.count - room)
        if dropped > 0 { places = (0 ..< room).map { places[$0 * (places.count - 1) / max(room - 1, 1)] } }
        if !isLoop {
            let end = place(last, names.end)
            guard far(first, last) || !places.isEmpty else { return nil }
            places.append(end)
        }
        guard !places.isEmpty else { return nil }
        var p = PlannedRoute(name: String(track.name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(PlannedRoute.maxNameLength)),
                             start: .place(place(first, names.start)), roundTrip: isLoop, createdAt: now)
        for place in places { p.add(place) }
        return (p, dropped)
    }

    /// The waypoints near the track, in the order it passes them.
    static func alongTrack(_ marks: [TrackPoint], _ line: [TrackPoint]) -> [TrackPoint] {
        let route = RefuelRoute(Route(points: line, distanceM: GeoMath.pathLength(line), durationSec: 0))
        return marks.compactMap { m -> (Double, TrackPoint)? in
            guard let hit = RefuelPlanner.project([Place(name: "", lat: m.lat, lon: m.lon)], on: route).first,
                  hit.offRouteM <= onTrackM else { return nil }
            return (hit.alongM, m)
        }.enumerated().sorted { ($0.element.0, $0.offset) < ($1.element.0, $1.offset) }.map(\.element.1)
    }

    /// `count` points evenly spread inside the track.
    static func shape(_ line: [TrackPoint], count: Int) -> [TrackPoint] {
        let cum = GeoMath.cumulativeDistances(line)
        guard let total = cum.last, total > 0 else { return [] }
        return (1 ... count).compactMap { k in
            cum.firstIndex { $0 >= total * Double(k) / Double(count + 1) }.map { line[$0] }
        }
    }
}
