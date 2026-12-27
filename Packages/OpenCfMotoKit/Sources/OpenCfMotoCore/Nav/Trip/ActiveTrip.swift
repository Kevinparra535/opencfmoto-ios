// SPDX-License-Identifier: AGPL-3.0-or-later
// Trip continuity (docs/spec/navigation-dash.md §15 «Trip continuity»): a rider who stops to refuel or eat always switches the
// bike off. The dash link drops with the ignition, the phone may be locked for an hour and iOS may end the
// app. The trip must still be there when the bike comes back, with no network needed.
//
// - `ActiveTrip`: what is needed to go on without asking a server again — the destination (or the GPX track)
//   and the road route already computed, how far along it the rider was, and the planned refuel stop.
// - `ActiveTripStore`: one JSON file in the app's support folder, written atomically. Never logged, never
//   exported: it holds positions.
// - `TripResumePolicy`: at launch, go on by itself, ask, or drop the saved trip.
// - `TripPauseTracker`: «bike off» = the dash link is down while the bike is stopped. Guidance pauses then
//   (no voice, no reroute while the rider walks around) and resumes when the link is back or the bike rides
//   away without it.

import Foundation

/// The trip in progress, saved so it survives an ignition cycle and the app being ended by iOS.
public struct ActiveTrip: Sendable, Equatable, Codable {
    public static let schemaVersion = 1

    public enum Target: Sendable, Equatable, Codable {
        /// Navigating to a place (a road route).
        case place(Place)
        /// Following a GPX track.
        case track(GpxTrack)
    }

    public var schema: Int
    public var target: Target
    /// The road route being followed (nil while a place route was still being requested).
    public var route: Route?
    /// Polyline metres done along `route` at `savedAtMs`.
    public var doneM: Double
    /// Wall-clock milliseconds of the trip start and of this save.
    public var startedAtMs: Int64
    public var savedAtMs: Int64
    /// The rider's last known position.
    public var lastPoint: GeoPoint?
    /// The refuel stop the rider accepted (fuel flow), kept across the stop at the station.
    public var refuelStop: Place?
    /// Wall-clock milliseconds the guidance paused with the bike switched off; nil while riding.
    public var pausedAtMs: Int64?
    /// The next stop on the way (Places), until reached; a trip saved before stops existed has none. Kept beside
    /// `stops` so a file saved with one stop still reads.
    public var stop: Place?
    /// Every stop on the way in riding order (nil in a file saved before several stops existed: `stop` then).
    public var stops: [Place]?
    /// The plan's own avoids, for a reroute after resuming (nil: the rider's usual ones).
    public var options: RouteOptions?
    /// What the plan says about the stops left, the stops done, and the stay when the bike was switched off at one
    /// (nil in a file from build 18).
    public var planned: [PlannedStop]?
    public var stopsDone: [StopDone]?
    public var stay: StopStay?

    public init(target: Target, route: Route?, doneM: Double = 0, startedAtMs: Int64, savedAtMs: Int64,
                lastPoint: GeoPoint? = nil, refuelStop: Place? = nil, pausedAtMs: Int64? = nil, stop: Place? = nil,
                stops: [Place]? = nil, options: RouteOptions? = nil, planned: [PlannedStop]? = nil, stopsDone: [StopDone]? = nil,
                stay: StopStay? = nil) {
        schema = Self.schemaVersion
        self.target = target; self.route = route; self.doneM = doneM; self.startedAtMs = startedAtMs
        self.savedAtMs = savedAtMs; self.lastPoint = lastPoint; self.refuelStop = refuelStop; self.pausedAtMs = pausedAtMs
        let all = stops ?? stop.map { [$0] }
        self.stops = all
        self.stop = all?.first ?? stop
        self.options = options
        self.planned = planned; self.stopsDone = stopsDone; self.stay = stay
    }

    /// The trip's stops in riding order, from either field.
    public var allStops: [Place] { stops ?? stop.map { [$0] } ?? [] }

    /// Destination name for the resume texts («Seguir a Villa de Leyva»).
    public var name: String {
        switch target {
        case let .place(p): return p.name
        case let .track(t): return t.name
        }
    }

    /// Where the trip ends: the place, or the track's last point.
    public var endPoint: GeoPoint? {
        switch target {
        case let .place(p): return p.point
        case let .track(t): return t.points.last?.point
        }
    }

    /// The polyline the rider follows: the road route, else the track.
    public var polyline: [TrackPoint] {
        if let r = route, r.points.count >= 2 { return r.points }
        if case let .track(t) = target { return t.points }
        return []
    }

    /// Metres left along the polyline from `doneM` (straight lines from the last point through the stops when there is none).
    public var remainingM: Double? {
        let line = polyline
        if line.count >= 2 {
            let total = GeoMath.cumulativeDistances(line).last ?? 0
            return max(0, total - max(0, doneM))
        }
        guard let a = lastPoint, let b = endPoint else { return nil }
        let chain = [a] + allStops.map(\.point) + [b]
        return zip(chain, chain.dropFirst()).reduce(0) { $0 + GeoMath.haversineM($1.0, $1.1) }
    }
}

// MARK: - Store

/// The saved trip: one file, replaced atomically on every save. A file that cannot be read is removed.
public final class ActiveTripStore: @unchecked Sendable {
    public let fileURL: URL
    private let lock = NSLock()

    public init(directory: URL) {
        fileURL = directory.appendingPathComponent("active-trip.json", isDirectory: false)
    }

    public func load() -> ActiveTrip? {
        lock.lock(); defer { lock.unlock() }
        guard let data = try? Data(contentsOf: fileURL) else { return nil }
        guard let trip = try? JSONDecoder().decode(ActiveTrip.self, from: data), trip.schema == ActiveTrip.schemaVersion else {
            try? FileManager.default.removeItem(at: fileURL)
            return nil
        }
        return trip
    }

    @discardableResult
    public func save(_ trip: ActiveTrip) -> Bool {
        lock.lock(); defer { lock.unlock() }
        do {
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(trip)
            try data.write(to: fileURL, options: [.atomic])
            return true
        } catch {
            return false
        }
    }

    public func clear() {
        lock.lock(); defer { lock.unlock() }
        try? FileManager.default.removeItem(at: fileURL)
    }
}

// MARK: - Resume at launch

public enum TripResumeDecision: Sendable, Equatable {
    /// Go on by itself: recent, and the rider is where the trip stopped (or the position is not known yet).
    case resume
    /// Offer it («¿Seguir a …?»): older, or the rider is somewhere else.
    case ask
    /// Forget it.
    case discard(Reason)

    public enum Reason: String, Sendable, Equatable { case stale, arrived, empty }
}

public struct TripResumePolicy: Sendable, Equatable {
    /// Resume by itself within this age (a meal, a refuel, a viewpoint).
    public var autoMaxAge: TimeInterval
    /// Offer to resume up to this age (the next morning); older trips are dropped.
    public var askMaxAge: TimeInterval
    /// Closer than this to the end of the trip: it is over.
    public var arrivedM: Double
    /// The rider is «where the trip stopped» within this distance of the last point or of the route ahead.
    public var nearM: Double

    public static let standard = TripResumePolicy(autoMaxAge: 6 * 3600, askMaxAge: 24 * 3600, arrivedM: 300, nearM: 3_000)

    public init(autoMaxAge: TimeInterval, askMaxAge: TimeInterval, arrivedM: Double, nearM: Double) {
        self.autoMaxAge = autoMaxAge; self.askMaxAge = askMaxAge; self.arrivedM = arrivedM; self.nearM = nearM
    }

    public func decide(_ trip: ActiveTrip, nowMs: Int64, position: GeoPoint?) -> TripResumeDecision {
        guard trip.endPoint != nil else { return .discard(.empty) }
        let age = Double(nowMs - trip.savedAtMs) / 1000
        guard age.isFinite, age <= askMaxAge else { return .discard(.stale) }
        if let left = trip.remainingM, left < arrivedM { return .discard(.arrived) }
        // With stops left the rider may well be at the end: a round trip that has just started.
        if trip.allStops.isEmpty, let p = position, let end = trip.endPoint, GeoMath.haversineM(p, end) < arrivedM {
            return .discard(.arrived)
        }
        guard age <= autoMaxAge else { return .ask }
        guard let p = position else { return .resume }
        return isNear(p, trip) ? .resume : .ask
    }

    /// Within `nearM` of the last point or of the polyline still ahead.
    func isNear(_ p: GeoPoint, _ trip: ActiveTrip) -> Bool {
        if let last = trip.lastPoint, GeoMath.haversineM(p, last) <= nearM { return true }
        let line = trip.polyline
        guard line.count >= 2 else { return false }
        let cum = GeoMath.cumulativeDistances(line)
        for i in 1..<line.count where cum[i] >= trip.doneM - nearM {
            let a = line[i - 1], b = line[i]
            let proj = GeoMath.projectOntoSegment(lat: p.lat, lon: p.lon, aLat: a.lat, aLon: a.lon, bLat: b.lat, bLon: b.lon)
            if proj.distanceM <= nearM { return true }
        }
        return false
    }
}

// MARK: - Bike off / on

/// «Bike off» from what the phone sees: the dash link is down and the bike is stopped for `offDelay`.
/// «Back on»: the link is up again, or the bike rides away without it (`awaySpeedMps` for `awayFor`). After
/// riding away without the link, stops do not pause again until the link has come back and dropped once more
/// (a red light must never silence the next turn). A Wi-Fi blip while riding never pauses (the bike is not
/// stopped). Pure: the caller feeds the link changes, the fixes and a periodic tick, in monotonic seconds.
public struct TripPauseTracker: Sendable, Equatable {
    public enum Event: Sendable, Equatable { case pause, resume }

    public var offDelay: TimeInterval = 15
    /// At or below this speed the bike counts as stopped (m/s, 5 km/h).
    public var stoppedSpeedMps = 5 / 3.6
    /// A fix older than this says nothing about the speed: the bike counts as stopped.
    public var fixMaxAge: TimeInterval = 20
    public var awaySpeedMps = 15 / 3.6
    public var awayFor: TimeInterval = 10

    public private(set) var pausedSince: TimeInterval?
    private var linkUp: Bool?
    private var linkDownSince: TimeInterval?
    private var lastSpeedMps: Double?
    private var lastSpeedAt: TimeInterval?
    private var fastSince: TimeInterval?

    public init() {}

    public var isPaused: Bool { pausedSince != nil }

    /// The dash link state (repeats are ignored). Up resumes a pause; a drop arms the bike-off check.
    public mutating func link(up: Bool, now: TimeInterval) -> Event? {
        guard up != linkUp else { return check(now) }
        linkUp = up
        if up {
            linkDownSince = nil
            return endPause()
        }
        linkDownSince = now
        return check(now)
    }

    /// A GPS fix (`speedMps` nil = unknown).
    public mutating func fix(speedMps: Double?, now: TimeInterval) -> Event? {
        let speed = speedMps.flatMap { $0.isFinite && $0 >= 0 ? $0 : nil }
        if let v = speed { lastSpeedMps = v; lastSpeedAt = now }
        if let v = speed, v >= awaySpeedMps {
            if fastSince == nil { fastSince = now }
        } else {
            fastSince = nil
        }
        if isPaused, let since = fastSince, now - since >= awayFor {
            linkDownSince = nil // riding without the dash: no new pause until the link drops again
            return endPause()
        }
        return check(now)
    }

    /// Call every few seconds: a stop with no new fix still becomes a pause.
    public mutating func tick(now: TimeInterval) -> Event? { check(now) }

    /// A trip resumed while the bike is still off starts paused; the next link up (or riding away) resumes it.
    public mutating func assumePaused(now: TimeInterval) {
        pausedSince = now
        linkUp = nil
        linkDownSince = nil
        fastSince = nil
    }

    /// The rider resumes by hand (the deck's «Retomar ruta»): no new pause until the link drops again.
    public mutating func resumeByHand() -> Event? {
        linkDownSince = nil
        return endPause()
    }

    /// Forget everything (the trip ended or a new one started).
    public mutating func reset() {
        pausedSince = nil; linkUp = nil; linkDownSince = nil; lastSpeedMps = nil; lastSpeedAt = nil; fastSince = nil
    }

    func isStopped(_ now: TimeInterval) -> Bool {
        guard let v = lastSpeedMps, let at = lastSpeedAt, now - at <= fixMaxAge else { return true }
        return v <= stoppedSpeedMps
    }

    private mutating func check(_ now: TimeInterval) -> Event? {
        guard !isPaused, let down = linkDownSince, now - down >= offDelay, isStopped(now) else { return nil }
        pausedSince = now
        fastSince = nil
        return .pause
    }

    private mutating func endPause() -> Event? {
        guard isPaused else { return nil }
        pausedSince = nil
        fastSince = nil
        return .resume
    }
}
