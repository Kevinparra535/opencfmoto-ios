// SPDX-License-Identifier: AGPL-3.0-or-later
// «Mis rutas» (docs/spec/rutas.md): a trip the rider prepares before riding it — where it starts, when, the
// stops in order with what they are for, how long and a note, and whether it comes back to the start.
//
// The plan never keeps the drawn road: it is asked again when the plan opens and stored whole with the trip pack
// before leaving. `PlanOutline` is a thinned line only for the small picture in the list.
//
// Plans hold places and notes: they are never logged and never exported with the settings.

import Foundation

/// What a stop is for. Told apart by its icon, never by colour.
public enum PlanStopKind: String, Sendable, Codable, CaseIterable, Equatable {
    case food, fuel, photo, rest, sleep, other

    /// A kind written by a newer version reads as «other».
    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = PlanStopKind(rawValue: raw) ?? .other
    }

    /// Minutes suggested for a new stop of this kind.
    public var usualStayMin: Int {
        switch self {
        case .food: return 45
        case .fuel: return 10
        case .photo: return 15
        case .rest: return 20
        case .sleep: return 600
        case .other: return 20
        }
    }
}

public struct PlannedStop: Sendable, Equatable, Codable, Identifiable {
    public var id: UUID
    public var place: Place
    public var kind: PlanStopKind
    /// Minutes the rider means to stay.
    public var stayMin: Int
    public var note: String

    public static let maxStayMin = 24 * 60
    public static let maxNoteLength = 280

    public init(id: UUID = UUID(), place: Place, kind: PlanStopKind = .other, stayMin: Int? = nil, note: String = "") {
        self.id = id; self.place = place; self.kind = kind; self.note = note
        self.stayMin = Self.clampStay(stayMin ?? kind.usualStayMin)
    }

    public static func clampStay(_ minutes: Int) -> Int { min(max(minutes, 0), maxStayMin) }

    /// The next step up or down of the stay buttons: 5 min up to half an hour, 15 up to two hours, 30 up to four,
    /// then whole hours.
    public static func step(_ minutes: Int, up: Bool) -> Int {
        let m = clampStay(minutes)
        func size(_ at: Int) -> Int { at < 30 ? 5 : at < 120 ? 15 : at < 240 ? 30 : 60 }
        if up {
            let s = size(m)
            return clampStay((m / s + 1) * s)
        }
        guard m > 0 else { return 0 }
        let s = size(m - 1)
        return clampStay(m % s == 0 ? m - s : (m / s) * s)
    }

    /// What the category of a place says it is (OSM amenities and the app's own categories); nil when it says nothing.
    public static func kind(forCategory category: String) -> PlanStopKind? {
        let c = category.lowercased()
        func has(_ words: String...) -> Bool { words.contains { c.contains($0) } }
        if has("fuel", "gas station") { return .fuel }
        if has("restaurant", "cafe", "café", "fast_food", "food", "bakery", "bar", "pub") { return .food }
        if has("viewpoint", "attraction", "museum", "peak", "waterfall", "artwork") { return .photo }
        if has("hotel", "hostel", "motel", "guest_house", "camp", "chalet") { return .sleep }
        if has("rest_area", "picnic", "park") && !has("parking") { return .rest }
        return nil
    }
}

/// Where a plan starts.
public enum PlanStart: Sendable, Equatable {
    /// Wherever the rider is when leaving.
    case here
    /// The rider's saved home, as it is on the day.
    case home
    case place(Place)
}

extension PlanStart: Codable {
    private enum Key: String, CodingKey { case type, place }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Key.self)
        switch try c.decode(String.self, forKey: .type) {
        case "home": self = .home
        case "place": self = .place(try c.decode(Place.self, forKey: .place))
        default: self = .here
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Key.self)
        switch self {
        case .here: try c.encode("here", forKey: .type)
        case .home: try c.encode("home", forKey: .type)
        case let .place(p):
            try c.encode("place", forKey: .type)
            try c.encode(p, forKey: .place)
        }
    }
}

/// How the last road drawn for a plan looked: the figures and the small picture of the list.
public struct PlanOutline: Sendable, Equatable, Codable {
    public var distanceM: Double
    public var durationSec: Double
    public var points: [GeoPoint]
    /// Straight lines: there was no internet when it was measured.
    public var isEstimate: Bool

    public static let maxPoints = 60

    public init(distanceM: Double, durationSec: Double, points: [GeoPoint], isEstimate: Bool = false) {
        self.distanceM = distanceM; self.durationSec = durationSec; self.isEstimate = isEstimate
        self.points = Self.thin(points)
    }

    public init(_ route: Route) {
        self.init(distanceM: route.distanceM, durationSec: route.durationSec, points: route.points.map(\.point),
                  isEstimate: route.isDirectFallback)
    }

    /// Evenly spread along the list, both ends kept, rounded to ~11 m (a picture a few centimetres wide).
    static func thin(_ points: [GeoPoint]) -> [GeoPoint] {
        func round4(_ p: GeoPoint) -> GeoPoint {
            GeoPoint(lat: (p.lat * 10_000).rounded() / 10_000, lon: (p.lon * 10_000).rounded() / 10_000)
        }
        let valid = points.filter { GeoMath.isValidCoordinate(lat: $0.lat, lon: $0.lon) }
        guard valid.count > maxPoints else { return valid.map(round4) }
        return (0 ..< maxPoints).map { round4(valid[$0 * (valid.count - 1) / (maxPoints - 1)]) }
    }
}

public struct PlannedRoute: Sendable, Equatable, Codable, Identifiable {
    /// At most this many stops: the best order tries every combination of them.
    public static let maxStops = 8
    public static let maxNameLength = 60

    public var id: UUID
    /// Empty until the rider names it (the list shows the last place then).
    public var name: String
    public var start: PlanStart
    /// When it leaves (seconds since 1970); nil: no date, leaving now.
    public var departAt: TimeInterval?
    /// In riding order. One way: the last one is where the trip ends.
    public var stops: [PlannedStop]
    /// Comes back to the start after the last stop.
    public var roundTrip: Bool
    public var avoidTolls: Bool
    public var avoidHighways: Bool
    public var avoidFerries: Bool
    public var avoidUnpaved: Bool
    /// «Divertida»: more curves instead of the quickest road.
    public var curvy: Bool
    /// Minutes for a new stop, from the idea the plan began with (nil: the usual of its kind).
    public var usualStayMin: Int?
    /// «Cómo vas esta vez»; nil: as almost always on that bike.
    public var load: RideLoad?
    /// Left unfinished: kept so nothing is lost, listed first.
    public var isDraft: Bool
    public var createdAt: TimeInterval
    public var updatedAt: TimeInterval
    /// Trips finished with it.
    public var timesRidden: Int
    public var lastRiddenAt: TimeInterval?
    public var outline: PlanOutline?

    public init(id: UUID = UUID(), name: String = "", start: PlanStart = .here, departAt: TimeInterval? = nil,
                stops: [PlannedStop] = [], roundTrip: Bool = false, avoidTolls: Bool = false, avoidHighways: Bool = false,
                avoidFerries: Bool = false, avoidUnpaved: Bool = false, curvy: Bool = false,
                usualStayMin: Int? = nil, load: RideLoad? = nil, isDraft: Bool = true, createdAt: TimeInterval, updatedAt: TimeInterval? = nil,
                timesRidden: Int = 0, lastRiddenAt: TimeInterval? = nil, outline: PlanOutline? = nil) {
        self.id = id; self.name = name; self.start = start; self.departAt = departAt
        self.stops = Array(stops.prefix(Self.maxStops)); self.roundTrip = roundTrip
        self.avoidTolls = avoidTolls; self.avoidHighways = avoidHighways
        self.avoidFerries = avoidFerries; self.avoidUnpaved = avoidUnpaved; self.curvy = curvy
        self.usualStayMin = usualStayMin
        self.load = load
        self.isDraft = isDraft; self.createdAt = createdAt; self.updatedAt = updatedAt ?? createdAt
        self.timesRidden = timesRidden; self.lastRiddenAt = lastRiddenAt; self.outline = outline
    }

    private enum Key: String, CodingKey {
        case id, name, start, departAt, stops, roundTrip, avoidTolls, avoidHighways, avoidFerries, avoidUnpaved, curvy
        case usualStayMin, load, isDraft
        case createdAt, updatedAt, timesRidden, lastRiddenAt, outline
    }

    /// Only the id and the stops are required, so a plan written by another version still reads.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Key.self)
        let created = try c.decodeIfPresent(TimeInterval.self, forKey: .createdAt) ?? 0
        let stops = try c.decode([PlannedStop].self, forKey: .stops)
        self.init(id: try c.decode(UUID.self, forKey: .id),
                  name: try c.decodeIfPresent(String.self, forKey: .name) ?? "",
                  start: try c.decodeIfPresent(PlanStart.self, forKey: .start) ?? .here,
                  departAt: try c.decodeIfPresent(TimeInterval.self, forKey: .departAt),
                  stops: stops.filter { GeoMath.isValidCoordinate(lat: $0.place.lat, lon: $0.place.lon) },
                  roundTrip: try c.decodeIfPresent(Bool.self, forKey: .roundTrip) ?? false,
                  avoidTolls: try c.decodeIfPresent(Bool.self, forKey: .avoidTolls) ?? false,
                  avoidHighways: try c.decodeIfPresent(Bool.self, forKey: .avoidHighways) ?? false,
                  avoidFerries: try c.decodeIfPresent(Bool.self, forKey: .avoidFerries) ?? false,
                  avoidUnpaved: try c.decodeIfPresent(Bool.self, forKey: .avoidUnpaved) ?? false,
                  curvy: try c.decodeIfPresent(Bool.self, forKey: .curvy) ?? false,
                  usualStayMin: try c.decodeIfPresent(Int.self, forKey: .usualStayMin),
                  load: try? c.decodeIfPresent(RideLoad.self, forKey: .load),
                  isDraft: try c.decodeIfPresent(Bool.self, forKey: .isDraft) ?? false,
                  createdAt: created,
                  updatedAt: try c.decodeIfPresent(TimeInterval.self, forKey: .updatedAt),
                  timesRidden: max(0, try c.decodeIfPresent(Int.self, forKey: .timesRidden) ?? 0),
                  lastRiddenAt: try c.decodeIfPresent(TimeInterval.self, forKey: .lastRiddenAt),
                  outline: try c.decodeIfPresent(PlanOutline.self, forKey: .outline))
    }

    // MARK: What it means

    /// The name to show: the rider's, else the place it goes to (the farthest from the first stop on a round trip
    /// would need the road: the last stop is what the rider added as the goal). nil: nothing yet.
    public var title: String? {
        let own = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !own.isEmpty { return own }
        return stops.last?.place.name
    }

    public var isEmpty: Bool { stops.isEmpty && name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    public var isFull: Bool { stops.count >= Self.maxStops }
    /// Enough to ride: somewhere to go.
    public var isRideable: Bool { !stops.isEmpty }

    /// Where the rider sets off, given what the phone knows. nil: not known yet (no position, no home saved).
    public func startPlace(here: Place?, home: Place?) -> Place? {
        switch start {
        case .here: return here
        case .home: return home ?? here
        case let .place(p): return p
        }
    }

    /// The trip for the navigation from `start`: the places on the way and where it ends.
    public func trip(from start: Place) -> (stops: [Place], destination: Place)? {
        guard let last = stops.last else { return nil }
        if roundTrip { return (stops.map(\.place), start) }
        return (stops.dropLast().map(\.place), last.place)
    }

    /// Every point of the trip in order, the start first (and last on a round trip).
    public func chain(from start: GeoPoint) -> [GeoPoint] {
        [start] + stops.map(\.place.point) + (roundTrip && !stops.isEmpty ? [start] : [])
    }

    /// What decides the road: the plan is measured again only when this changes (not for a note, a name or a time).
    public struct RoadKey: Sendable, Equatable, Hashable {
        public var chain: [GeoPoint]
        public var avoids: Set<RoadKind>
        public var curvy: Bool
    }

    public func roadKey(from start: GeoPoint) -> RoadKey {
        RoadKey(chain: chain(from: start), avoids: options().avoids, curvy: curvy)
    }

    public func options(base: RouteOptions = RouteOptions()) -> RouteOptions {
        var o = base
        o.mode = .fast
        o.avoidTolls = avoidTolls
        o.avoidHighways = avoidHighways
        o.avoidFerries = avoidFerries
        o.avoidUnpaved = avoidUnpaved
        o.curvy = curvy
        return o
    }

    // MARK: Changes

    /// Adds `place` before the stop at `index`, or at the end (one way: it becomes where the trip ends). False when full
    /// or already there.
    @discardableResult
    public mutating func add(_ place: Place, kind: PlanStopKind? = nil, at index: Int? = nil) -> Bool {
        guard !isFull, GeoMath.isValidCoordinate(lat: place.lat, lon: place.lon) else { return false }
        let at = min(max(index ?? stops.count, 0), stops.count)
        let beside = [at - 1, at].filter(stops.indices.contains)
        if beside.contains(where: { stops[$0].place.isSameLocation(as: place) }) { return false }
        let k = kind ?? PlannedStop.kind(forCategory: place.category) ?? .other
        // The idea's usual time is for places to visit, not for filling the tank or sleeping.
        let stay = k == .fuel || k == .sleep ? k.usualStayMin : usualStayMin ?? k.usualStayMin
        stops.insert(PlannedStop(place: place, kind: k, stayMin: stay), at: at)
        return true
    }

    /// Moves the stop at `from` so it ends up at `to`.
    public mutating func move(from: Int, to: Int) {
        guard stops.indices.contains(from), from != to else { return }
        let s = stops.remove(at: from)
        stops.insert(s, at: min(max(to, 0), stops.count))
    }

    /// A copy to change without touching this one: new id, no date, never ridden.
    public func duplicate(name: String, now: TimeInterval) -> PlannedRoute {
        var p = self
        p.id = UUID()
        p.name = String(name.prefix(Self.maxNameLength))
        p.stops = stops.map { PlannedStop(place: $0.place, kind: $0.kind, stayMin: $0.stayMin, note: $0.note) }
        p.departAt = nil
        p.createdAt = now
        p.updatedAt = now
        p.timesRidden = 0
        p.lastRiddenAt = nil
        return p
    }
}

// MARK: - Ideas

/// «O parte de una idea»: an idea only leaves the preferences ready; the rider puts the places.
public enum PlanIdea: String, Sendable, CaseIterable, Equatable {
    /// One day, there and back, no motorways: next Sunday at 7:00.
    case sunday
    /// There and back, no motorways: next Saturday at 7:00.
    case weekend
    /// One way, the quickest road.
    case longTrip
    /// One way, no motorways, an hour at each place.
    case expedition

    public func plan(now: Date, calendar: Calendar) -> PlannedRoute {
        var p = PlannedRoute(start: .here, createdAt: now.timeIntervalSince1970)
        switch self {
        case .sunday:
            p.start = .home
            p.roundTrip = true
            p.avoidHighways = true
            p.departAt = Self.next(weekday: 1, hour: 7, after: now, calendar: calendar)
        case .weekend:
            p.start = .home
            p.roundTrip = true
            p.avoidHighways = true
            p.departAt = Self.next(weekday: 7, hour: 7, after: now, calendar: calendar)
        case .longTrip:
            p.usualStayMin = 30
        case .expedition:
            p.avoidHighways = true
            p.usualStayMin = 60
        }
        return p
    }

    /// The next `weekday` (1 Sunday … 7 Saturday) at `hour`:00 after `now`.
    public static func next(weekday: Int, hour: Int, after now: Date, calendar: Calendar) -> TimeInterval? {
        calendar.nextDate(after: now, matching: DateComponents(hour: hour, minute: 0, second: 0, weekday: weekday),
                          matchingPolicy: .nextTime)?.timeIntervalSince1970
    }
}

// MARK: - The list

public enum PlannedRouteList {
    /// «Por hacer» in order: drafts, then today's and the next ones by date, then the rest by last change.
    /// A date already past counts as no date.
    public static func sorted(_ routes: [PlannedRoute], now: Date, calendar: Calendar) -> [PlannedRoute] {
        let today = calendar.startOfDay(for: now).timeIntervalSince1970
        func rank(_ p: PlannedRoute) -> (Int, Double) {
            if p.isDraft { return (0, -p.updatedAt) }
            if let d = p.departAt, d >= today { return (1, d) }
            return (2, -p.updatedAt)
        }
        return routes.enumerated().sorted { a, b in
            let x = rank(a.element), y = rank(b.element)
            if x.0 != y.0 { return x.0 < y.0 }
            if x.1 != y.1 { return x.1 < y.1 }
            return a.offset < b.offset
        }.map(\.element)
    }

    /// Today's trip for the Home: from midnight until `graceAfter` past its time (a late start is still today's
    /// trip). The nearest to now when there are several.
    public static func today(_ routes: [PlannedRoute], now: Date, calendar: Calendar,
                             graceAfter: TimeInterval = 4 * 3600) -> PlannedRoute? {
        routes.filter { p in
            guard !p.isDraft, p.isRideable, let d = p.departAt else { return false }
            return calendar.isDate(Date(timeIntervalSince1970: d), inSameDayAs: now) && now.timeIntervalSince1970 - d <= graceAfter
        }.min { abs($0.departAt! - now.timeIntervalSince1970) < abs($1.departAt! - now.timeIntervalSince1970) }
    }
}
