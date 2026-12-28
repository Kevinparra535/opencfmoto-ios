// SPDX-License-Identifier: AGPL-3.0-or-later
// CONTRACT FILE — navigation data model shared by the nav engine (Nav/), the dash UI (Dash/),
// trips and the app. Mirrors the Android models (docs/spec/navigation-dash.md §2).

import Foundation

public struct GeoPoint: Sendable, Equatable, Hashable, Codable, CustomStringConvertible {
    public var lat: Double
    public var lon: Double
    public init(lat: Double, lon: Double) { self.lat = lat; self.lon = lon }
    public var description: String { String(format: "%.5f,%.5f", lat, lon) }
}

/// One GPX / route vertex (Android `GpxPoint`).
public struct TrackPoint: Sendable, Equatable, Codable {
    public var lat: Double
    public var lon: Double
    public var ele: Double?
    public var name: String?
    public init(lat: Double, lon: Double, ele: Double? = nil, name: String? = nil) {
        self.lat = lat; self.lon = lon; self.ele = ele; self.name = name
    }
    public var point: GeoPoint { GeoPoint(lat: lat, lon: lon) }
}

/// Android `GpxTrack`.
public struct GpxTrack: Sendable, Equatable, Codable {
    public var name: String
    public var points: [TrackPoint]
    public var waypoints: [TrackPoint]
    public init(name: String, points: [TrackPoint], waypoints: [TrackPoint] = []) {
        self.name = name; self.points = points; self.waypoints = waypoints
    }
}

/// Android `MapPlace` (MapPlaces.kt:10-16). Categories: "" / home / parking / pin / gpx / mode / wpt / lap / poi…
public struct Place: Sendable, Equatable, Hashable, Codable {
    public var name: String
    public var lat: Double
    public var lon: Double
    public var category: String
    public var subtitle: String
    /// A fuel station: whether it has premium petrol, when known (`StationGrade`, `StationMemory`).
    public var hasPremium: Bool?
    public init(name: String, lat: Double, lon: Double, category: String = "", subtitle: String = "", hasPremium: Bool? = nil) {
        self.name = name; self.lat = lat; self.lon = lon; self.category = category; self.subtitle = subtitle
        self.hasPremium = hasPremium
    }
    public var point: GeoPoint { GeoPoint(lat: lat, lon: lon) }
    /// Android: same place if |dlat| and |dlon| < 1e-5.
    public func isSameLocation(as other: Place) -> Bool {
        abs(lat - other.lat) < 1e-5 && abs(lon - other.lon) < 1e-5
    }
}

public struct Lane: Sendable, Equatable, Codable {
    public var valid: Bool
    public var indications: [String]
    public init(valid: Bool, indications: [String]) { self.valid = valid; self.indications = indications }
}

/// Router-independent step (Android `RouteStep`, OsrmRouter.kt:17-40). `maneuverType`/`modifier`
/// use OSRM vocabulary (Valhalla/ORS are mapped into it).
public struct RouteStep: Sendable, Equatable, Codable {
    public var maneuverType: String
    public var modifier: String?
    public var roadName: String
    public var maneuverLat: Double
    public var maneuverLon: Double
    public var distanceM: Double
    public var exit: Int?
    public var lanes: [Lane]?
    public init(maneuverType: String, modifier: String? = nil, roadName: String = "", maneuverLat: Double,
                maneuverLon: Double, distanceM: Double = 0, exit: Int? = nil, lanes: [Lane]? = nil) {
        self.maneuverType = maneuverType; self.modifier = modifier; self.roadName = roadName
        self.maneuverLat = maneuverLat; self.maneuverLon = maneuverLon; self.distanceM = distanceM
        self.exit = exit; self.lanes = lanes
    }
}

/// One stretch of a route through several points: from one to the next.
public struct RouteLeg: Sendable, Equatable, Codable {
    public var distanceM: Double
    public var durationSec: Double
    public init(distanceM: Double, durationSec: Double) { self.distanceM = distanceM; self.durationSec = durationSec }
}

public struct Route: Sendable, Equatable, Codable {
    public var points: [TrackPoint]
    public var distanceM: Double
    public var durationSec: Double
    public var steps: [RouteStep]
    /// Fast / Fun / Alt / Circuit / Direct / No highway / No toll / No hwy/toll …
    public var label: String
    /// The router's own figures for each stretch of a route with points on the way (nil: a single stretch, or not given).
    public var legs: [RouteLeg]?
    /// What the road has of motorway, toll, unpaved and ferry; nil: the router does not say.
    public var roadUse: RouteRoadUse?
    public init(points: [TrackPoint], distanceM: Double, durationSec: Double, steps: [RouteStep] = [], label: String = "",
                legs: [RouteLeg]? = nil, roadUse: RouteRoadUse? = nil) {
        self.points = points; self.distanceM = distanceM; self.durationSec = durationSec; self.steps = steps; self.label = label
        self.legs = legs
        self.roadUse = roadUse
    }
    /// Straight-line fallback ("Direct").
    public var isStraightLine: Bool { label == "Direct" }
}

public extension Route {
    /// The roads of several days, or the pieces of one, as one: to look at and to measure, not to ride (it has no steps).
    /// `ends`: the vertex where each part ends. nil: a part is missing.
    static func joined(_ parts: [Route]) -> (route: Route, ends: [Int])? {
        guard !parts.isEmpty, parts.allSatisfy({ $0.points.count >= 2 && !$0.isDirectFallback }) else { return nil }
        var points: [TrackPoint] = [], ends: [Int] = [], legs: [RouteLeg] = []
        for p in parts {
            points += points.isEmpty ? p.points : Array(p.points.dropFirst())
            ends.append(points.count - 1)
            legs += p.legs ?? [RouteLeg(distanceM: p.distanceM, durationSec: p.durationSec)]
        }
        let uses = parts.compactMap(\.roadUse)
        return (Route(points: points, distanceM: parts.reduce(0) { $0 + $1.distanceM }, durationSec: parts.reduce(0) { $0 + $1.durationSec },
                      label: parts[0].label, legs: legs, roadUse: uses.count == parts.count ? RouteRoadUse.sum(uses) : nil), ends)
    }
}

/// What a rider may want to keep off, and what a road may have.
public enum RoadKind: String, Sendable, Codable, CaseIterable, Hashable {
    case motorway, toll, unpaved, ferry
}

/// How much of each kind a road has, as far as the map knows (nil: not known).
public struct RouteRoadUse: Sendable, Equatable, Codable {
    public enum Amount: Sendable, Equatable, Codable {
        case absent
        /// It has some; how much is not known.
        case present
        case metres(Double)

        /// Below `measuredFrom` the length says nothing (a toll is often marked only at the booth): `present`.
        static func of(_ metres: Double, measuredFrom: Double = 0) -> Amount {
            if metres <= 0 { return .absent }
            return metres < measuredFrom ? .present : .metres(metres)
        }
    }

    public var motorway: Amount?
    public var toll: Amount?
    public var unpaved: Amount?
    public var ferry: Amount?

    public init(motorway: Amount? = nil, toll: Amount? = nil, unpaved: Amount? = nil, ferry: Amount? = nil) {
        self.motorway = motorway; self.toll = toll; self.unpaved = unpaved; self.ferry = ferry
    }

    /// One after the other: what is not known of one is not known of all, unless another has it.
    static func sum(_ all: [RouteRoadUse]) -> RouteRoadUse {
        var out = RouteRoadUse()
        for k in RoadKind.allCases {
            let amounts = all.map { $0[k] }
            let metres = amounts.reduce(0.0) { if case let .metres(m) = $1 { return $0 + m } else { return $0 } }
            if metres > 0 { out[k] = .metres(metres) } else if amounts.contains(.present) { out[k] = .present } else {
                out[k] = amounts.contains(nil) ? nil : .absent
            }
        }
        return out
    }

    public subscript(kind: RoadKind) -> Amount? {
        get {
            switch kind {
            case .motorway: return motorway
            case .toll: return toll
            case .unpaved: return unpaved
            case .ferry: return ferry
            }
        }
        set {
            switch kind {
            case .motorway: motorway = newValue
            case .toll: toll = newValue
            case .unpaved: unpaved = newValue
            case .ferry: ferry = newValue
            }
        }
    }
}

public struct RouteResult: Sendable, Equatable {
    public var routes: [Route]
    public var avoidHonored: Bool
    public var warning: String?
    public init(routes: [Route], avoidHonored: Bool = true, warning: String? = nil) {
        self.routes = routes; self.avoidHonored = avoidHonored; self.warning = warning
    }
}

public enum MapUnits: String, Sendable, Codable, CaseIterable { case metric = "METRIC", imperial = "IMPERIAL" }
public enum RouteMode: String, Sendable, Codable, CaseIterable { case fast = "FAST", fun = "FUN" }
public enum MapTheme: String, Sendable, Codable, CaseIterable { case auto = "AUTO", day = "DAY", night = "NIGHT" }

/// Background behind the map (MapPrefs.kt:13-18).
public enum MapChrome: String, Sendable, Codable, CaseIterable {
    case dark = "DARK", black = "BLACK", slate = "SLATE", forest = "FOREST"
    public var argb: UInt32 {
        switch self {
        case .dark: return 0xFF10_1418
        case .black: return 0xFF00_0000
        case .slate: return 0xFF1A_2332
        case .forest: return 0xFF0E_1A14
        }
    }
}

public struct RouteOptions: Sendable, Equatable, Codable {
    public var mode: RouteMode
    public var avoidTolls: Bool
    public var avoidHighways: Bool
    public var avoidFerries: Bool
    public var avoidUnpaved: Bool
    /// The road with more curves instead of the quickest one («Divertida» of a plan).
    public var curvy: Bool
    public var maxAlternatives: Int
    public var circuitKm: Int
    public init(mode: RouteMode = .fast, avoidTolls: Bool = false, avoidHighways: Bool = false,
                avoidFerries: Bool = false, avoidUnpaved: Bool = false, curvy: Bool = false,
                maxAlternatives: Int = 4, circuitKm: Int = 60) {
        self.mode = mode; self.avoidTolls = avoidTolls; self.avoidHighways = avoidHighways
        self.avoidFerries = avoidFerries; self.avoidUnpaved = avoidUnpaved; self.curvy = curvy
        self.maxAlternatives = maxAlternatives; self.circuitKm = circuitKm
    }

    private enum CodingKeys: String, CodingKey {
        case mode, avoidTolls, avoidHighways, avoidFerries, avoidUnpaved, curvy, maxAlternatives, circuitKm
    }

    /// Trips saved by an older version have no ferries, unpaved or curves.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(mode: try c.decode(RouteMode.self, forKey: .mode),
                  avoidTolls: try c.decode(Bool.self, forKey: .avoidTolls),
                  avoidHighways: try c.decode(Bool.self, forKey: .avoidHighways),
                  avoidFerries: try c.decodeIfPresent(Bool.self, forKey: .avoidFerries) ?? false,
                  avoidUnpaved: try c.decodeIfPresent(Bool.self, forKey: .avoidUnpaved) ?? false,
                  curvy: try c.decodeIfPresent(Bool.self, forKey: .curvy) ?? false,
                  maxAlternatives: try c.decode(Int.self, forKey: .maxAlternatives),
                  circuitKm: try c.decode(Int.self, forKey: .circuitKm))
    }

    /// Everything the road has to keep off.
    public var avoids: Set<RoadKind> {
        get {
            var s: Set<RoadKind> = []
            if avoidHighways { s.insert(.motorway) }
            if avoidTolls { s.insert(.toll) }
            if avoidUnpaved { s.insert(.unpaved) }
            if avoidFerries { s.insert(.ferry) }
            return s
        }
        set {
            avoidHighways = newValue.contains(.motorway)
            avoidTolls = newValue.contains(.toll)
            avoidUnpaved = newValue.contains(.unpaved)
            avoidFerries = newValue.contains(.ferry)
        }
    }

    public var wantsAvoids: Bool { avoidTolls || avoidHighways || avoidFerries || avoidUnpaved }
    /// Only Valhalla can do it (ORS knows nothing of unpaved roads or curves, OSRM of neither).
    public var needsValhalla: Bool { avoidUnpaved || curvy }
}

/// Android `TurnDir` (GpxNav.kt:66-70).
public enum TurnDir: String, Sendable, Codable, CaseIterable {
    case left = "LEFT", right = "RIGHT", sharpLeft = "SHARP_LEFT", sharpRight = "SHARP_RIGHT"
    case slightLeft = "SLIGHT_LEFT", slightRight = "SLIGHT_RIGHT", uturn = "UTURN", roundabout = "ROUNDABOUT"
    case mergeLeft = "MERGE_LEFT", mergeRight = "MERGE_RIGHT", forkLeft = "FORK_LEFT", forkRight = "FORK_RIGHT"
    case straight = "STRAIGHT", arrive = "ARRIVE", `continue` = "CONTINUE"
}

/// Android `TurnCue` (GpxNav.kt:72-85).
public struct TurnCue: Sendable, Equatable {
    public var index: Int
    public var distanceAlongM: Double
    public var distanceFromRiderM: Double
    public var dir: TurnDir
    public var speak: String
    public var shortLabel: String
    public var instr: String
    public var roadName: String?
    public var laneLabel: String?
    public init(index: Int, distanceAlongM: Double, distanceFromRiderM: Double, dir: TurnDir, speak: String,
                shortLabel: String, instr: String = "", roadName: String? = nil, laneLabel: String? = nil) {
        self.index = index; self.distanceAlongM = distanceAlongM; self.distanceFromRiderM = distanceFromRiderM
        self.dir = dir; self.speak = speak; self.shortLabel = shortLabel; self.instr = instr
        self.roadName = roadName; self.laneLabel = laneLabel
    }
}

/// Android `Progress` (GpxNav.kt:87-107).
public struct RouteProgress: Sendable, Equatable {
    public var nearestIndex: Int
    public var doneM: Double
    public var remainM: Double
    public var offTrackM: Double
    public var snapLat: Double
    public var snapLon: Double
    public var nextWaypoint: TrackPoint?
    public var nextWaypointM: Double?
    public var trackBearingDeg: Double
    public var upcomingTurn: TurnCue?
    public var altitudeM: Double?
    public var remainAscentM: Double?
    public var gradePct: Double?
    public var etaSec: Int?
    public init(nearestIndex: Int, doneM: Double, remainM: Double, offTrackM: Double, snapLat: Double, snapLon: Double,
                nextWaypoint: TrackPoint? = nil, nextWaypointM: Double? = nil, trackBearingDeg: Double = 0,
                upcomingTurn: TurnCue? = nil, altitudeM: Double? = nil, remainAscentM: Double? = nil,
                gradePct: Double? = nil, etaSec: Int? = nil) {
        self.nearestIndex = nearestIndex; self.doneM = doneM; self.remainM = remainM; self.offTrackM = offTrackM
        self.snapLat = snapLat; self.snapLon = snapLon; self.nextWaypoint = nextWaypoint; self.nextWaypointM = nextWaypointM
        self.trackBearingDeg = trackBearingDeg; self.upcomingTurn = upcomingTurn; self.altitudeM = altitudeM
        self.remainAscentM = remainAscentM; self.gradePct = gradePct; self.etaSec = etaSec
    }
    public var snap: GeoPoint { GeoPoint(lat: snapLat, lon: snapLon) }
}

/// Android `SpeedLimit` (OverpassClient.kt:20). `kmh == nil` with a label means "none/variable…".
public struct SpeedLimit: Sendable, Equatable, Codable {
    public var kmh: Int?
    public var label: String
    public init(kmh: Int?, label: String) { self.kmh = kmh; self.label = label }
}

/// A GPS fix as consumed by the nav engine, trips and the dash. Produced from CLLocation on iOS.
public struct LocationFix: Sendable, Equatable, Codable {
    public var lat: Double
    public var lon: Double
    /// m/s; nil when unknown (CLLocation.speed < 0).
    public var speedMps: Double?
    /// degrees 0..360 clockwise from north; nil when unknown (course < 0).
    public var courseDeg: Double?
    /// horizontal accuracy in metres; nil when unknown.
    public var accuracyM: Double?
    public var altitudeM: Double?
    /// Wall-clock time of the fix (ms since 1970).
    public var timeMs: Int64
    public init(lat: Double, lon: Double, speedMps: Double? = nil, courseDeg: Double? = nil, accuracyM: Double? = nil,
                altitudeM: Double? = nil, timeMs: Int64) {
        self.lat = lat; self.lon = lon; self.speedMps = speedMps; self.courseDeg = courseDeg
        self.accuracyM = accuracyM; self.altitudeM = altitudeM; self.timeMs = timeMs
    }
    public var point: GeoPoint { GeoPoint(lat: lat, lon: lon) }
    /// Android "moving": hasSpeed && speed > 1.2 m/s.
    public var isMoving: Bool { (speedMps ?? 0) > 1.2 }
}
