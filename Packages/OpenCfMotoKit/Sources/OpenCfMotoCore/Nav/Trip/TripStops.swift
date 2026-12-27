// SPDX-License-Identifier: AGPL-3.0-or-later
// The stops of the trip being ridden (docs/spec/navigation-dash.md §16, docs/spec/deck.md «Tus paradas»): the ones
// ahead with what the plan says about each, the ones done, the stay at the one the rider is at, and the hours that
// follow from all of it — the same on the dash («Tu parada», the arrival) and on the deck.
//
// - At a stop: reached, and then the bike off or still for 10 s. Riding off (150 m) ends the stay.
// - Ridden past without stopping: the deck offers to go back for the next 3 km, then it counts as skipped.
// - Hours: the riding time left shared by length, plus the stays ahead and what is left of this one.
//
// These hold places and notes: never logged.

import Foundation

/// A stop ahead.
public struct StopAhead: Sendable, Equatable {
    /// The plan's words about it. A stop added on the way has the kind its category says and `hasStay` false.
    public var stop: PlannedStop
    /// The plan says how long.
    public var hasStay: Bool
    /// Polyline metres from the start of the route (nil: the route is still being asked, or never comes near it).
    public var alongM: Double?
    /// The refuel flow's station.
    public var isRefuel: Bool

    public init(stop: PlannedStop, hasStay: Bool, alongM: Double? = nil, isRefuel: Bool = false) {
        self.stop = stop; self.hasStay = hasStay; self.alongM = alongM; self.isRefuel = isRefuel
    }

    public var place: Place { stop.place }
    /// Minutes the plan stays there (nil: not said).
    public var stayMin: Int? { hasStay ? stop.stayMin : nil }
}

/// A stop left behind.
public struct StopDone: Sendable, Equatable, Codable {
    public enum Outcome: String, Sendable, Codable {
        /// The rider stopped there.
        case visited
        /// Ridden past.
        case passed
        /// The rider said so, or did not go back after riding past.
        case skipped
    }

    public var stop: PlannedStop
    public var outcome: Outcome
    /// Wall clock (ms) when the rider got there, rode past or skipped it, and when they left (visited).
    public var atMs: Int64
    public var leftMs: Int64?
    /// The plan said how long.
    public var hasStay: Bool

    public init(stop: PlannedStop, outcome: Outcome, atMs: Int64, leftMs: Int64? = nil, hasStay: Bool) {
        self.stop = stop; self.outcome = outcome; self.atMs = atMs; self.leftMs = leftMs; self.hasStay = hasStay
    }
}

/// The rider is at the last stop done.
public struct StopStay: Sendable, Equatable, Codable {
    public var sinceMs: Int64
    /// Minutes the plan stays (nil: not said) and the ones the rider added («10 min más»).
    public var plannedMin: Int?
    public var extraMin: Int

    public init(sinceMs: Int64, plannedMin: Int?, extraMin: Int = 0) {
        self.sinceMs = sinceMs; self.plannedMin = plannedMin; self.extraMin = extraMin
    }

    /// Minutes in all (nil: nobody said).
    public var minutes: Int? { plannedMin.map { $0 + extraMin } ?? (extraMin > 0 ? extraMin : nil) }

    public var leaveAt: Date? {
        minutes.map { Date(timeIntervalSince1970: Double(sinceMs) / 1000 + Double($0) * 60) }
    }

    /// Seconds left of it; negative: staying longer than planned.
    public func leftSec(now: Date) -> TimeInterval? { leaveAt.map { $0.timeIntervalSince(now) } }

    /// 1 on arriving … 0 when it is time to go (nil: nobody said how long).
    public func fractionLeft(now: Date) -> Double? {
        guard let m = minutes, m > 0, let left = leftSec(now: now) else { return nil }
        return min(1, max(0, left / (Double(m) * 60)))
    }
}

public struct TripStops: Sendable, Equatable {
    public var ahead: [StopAhead]
    public var done: [StopDone]
    /// At the last of `done`, the bike off or still.
    public var stay: StopStay?
    /// The last of `done` was ridden past a moment ago: the rider may want to go back.
    public var offersReturn: Bool

    public init(ahead: [StopAhead] = [], done: [StopDone] = [], stay: StopStay? = nil, offersReturn: Bool = false) {
        self.ahead = ahead; self.done = done; self.stay = stay; self.offersReturn = offersReturn
    }

    public var isEmpty: Bool { ahead.isEmpty && done.isEmpty }
    public var count: Int { ahead.count + done.count }
    /// Where the rider is.
    public var here: StopDone? { stay == nil ? nil : done.last }
    /// The stop ridden past.
    public var missed: StopDone? { offersReturn ? done.last : nil }

    /// Seconds the trip still stands still: the stays ahead and what is left of this one.
    public func staySec(now: Date) -> TimeInterval {
        ahead.reduce(max(0, stay?.leftSec(now: now) ?? 0)) { $0 + Double($1.stayMin ?? 0) * 60 }
    }
}

/// The hours of the trip from here.
public struct TripSchedule: Sendable, Equatable {
    public struct Stop: Sendable, Equatable {
        public var stop: StopAhead
        /// Metres from the rider, and from the stop before it (or the rider).
        public var inM: Double?
        public var legM: Double?
        /// Riding seconds from the stop before it (or the rider).
        public var legSec: Double?
        public var arriveAt: Date?
        /// nil when the plan does not say how long it stays.
        public var leaveAt: Date?
    }

    public var stops: [Stop]
    /// From the last stop (or the rider) to the end.
    public var lastLegM: Double
    public var remainM: Double
    public var arriveAt: Date

    /// `progress`: polyline metres; `etaSec` is the riding time left, shared by length between the stops.
    public static func build(_ trip: TripStops, doneM: Double, remainM: Double, etaSec: Double, now: Date) -> TripSchedule? {
        guard remainM.isFinite, remainM >= 0, etaSec.isFinite, etaSec >= 0, doneM.isFinite else { return nil }
        let pace = remainM > 1 ? etaSec / remainM : 0
        var at = now.addingTimeInterval(max(0, trip.stay?.leftSec(now: now) ?? 0))
        var last = 0.0
        var out: [Stop] = []
        for s in trip.ahead {
            guard let along = s.alongM else {
                // Not on the route: no hours, but its stay still counts.
                out.append(Stop(stop: s))
                at = at.addingTimeInterval(Double(s.stayMin ?? 0) * 60)
                continue
            }
            let inM = min(remainM, max(last, along - doneM))
            at = at.addingTimeInterval((inM - last) * pace)
            let leave = s.stayMin.map { at.addingTimeInterval(Double($0) * 60) }
            out.append(Stop(stop: s, inM: inM, legM: inM - last, legSec: (inM - last) * pace, arriveAt: at, leaveAt: leave))
            at = leave ?? at
            last = inM
        }
        return TripSchedule(stops: out, lastLegM: remainM - last, remainM: remainM,
                            arriveAt: at.addingTimeInterval((remainM - last) * pace))
    }

    /// Seconds the rider will have stood still by the time they are `m` metres from here.
    public static func stoodSec(_ trip: TripStops, before m: Double, doneM: Double, now: Date) -> TimeInterval {
        trip.ahead.reduce(max(0, trip.stay?.leftSec(now: now) ?? 0)) { sum, s in
            guard let along = s.alongM, along - doneM < m - 1 else { return sum }
            return sum + Double(s.stayMin ?? 0) * 60
        }
    }
}

public extension NavSnapshot {
    /// The hours of the trip from here (nil: no route yet).
    func schedule(now: Date) -> TripSchedule? {
        guard mode.isNavigating, let p = progress, let eta = p.etaSec else { return nil }
        return TripSchedule.build(trip, doneM: p.doneM, remainM: p.remainM, etaSec: Double(eta), now: now)
    }

    /// Seconds to the end of the trip: the riding left and the stays.
    func tripSecLeft(now: Date) -> Int? {
        guard let eta = progress?.etaSec else { return nil }
        return eta + Int(trip.staySec(now: now).rounded())
    }
}
