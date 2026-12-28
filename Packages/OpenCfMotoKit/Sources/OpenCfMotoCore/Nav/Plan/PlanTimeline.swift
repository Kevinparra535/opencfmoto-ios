// SPDX-License-Identifier: AGPL-3.0-or-later
// The hours of a plan: when the rider gets to each stop and leaves it, and when the trip ends; and whether the
// tank lasts between the stations of the plan. Pure: from the plan, its road (or straight lines without internet)
// and the time it leaves.

import Foundation

public struct PlanTimeline: Sendable, Equatable {
    public struct Leg: Sendable, Equatable {
        public var distanceM: Double
        public var durationSec: Double
        public init(distanceM: Double, durationSec: Double) { self.distanceM = distanceM; self.durationSec = durationSec }
    }

    public struct Stop: Sendable, Equatable, Identifiable {
        public var id: UUID
        /// The road from the previous point.
        public var leg: Leg
        /// Metres from the start.
        public var alongM: Double
        public var arriveAt: TimeInterval
        public var leaveAt: TimeInterval
    }

    /// From one night to the next: one for a plan of a single day.
    public struct Day: Sendable, Equatable {
        /// Indices of its stops, the night included. Empty: only the way back.
        public var stops: Range<Int>
        public var departAt: TimeInterval
        public var arriveAt: TimeInterval
        /// Metres from the start of the trip.
        public var fromM: Double
        public var distanceM: Double
        /// On the move, without the stops.
        public var ridingSec: Double
        /// Stations of the plan in it.
        public var refuels: Int
        /// It is night already where it ends.
        public var endsDark: Bool
    }

    public var departAt: TimeInterval
    public var stops: [Stop]
    public var days: [Day] = []
    /// The way back to the start (round trip only).
    public var returnLeg: Leg?
    public var arriveAt: TimeInterval
    public var distanceM: Double
    /// On the move, without the stops.
    public var ridingSec: Double
    public var stayMin: Int
    /// Measured with straight lines (no internet): roughly.
    public var isEstimate: Bool

    /// Roads are longer than the straight line, and slower than a motorway.
    public static let roadFactor = 1.3
    public static let estimateSpeedMps = 50 / 3.6

    public static func estimate(_ a: GeoPoint, _ b: GeoPoint) -> Leg {
        let d = GeoMath.haversineM(a, b) * roadFactor
        return Leg(distanceM: d, durationSec: d / estimateSpeedMps)
    }

    /// Rest before riding again, whatever the hour of leaving says.
    static let leastNightSec = 4 * 3600.0

    /// The first `leaveMin` o'clock with a night's rest before it.
    static func morning(after arrival: TimeInterval, leaveMin: Int, calendar: Calendar) -> TimeInterval {
        var day = calendar.startOfDay(for: Date(timeIntervalSince1970: arrival))
        for _ in 0 ..< 3 {
            let at = (calendar.date(bySettingHour: leaveMin / 60, minute: leaveMin % 60, second: 0, of: day) ?? day).timeIntervalSince1970
            if at >= arrival + leastNightSec { return at }
            day = calendar.date(byAdding: .day, value: 1, to: day) ?? day.addingTimeInterval(86_400)
        }
        return arrival + 10 * 3600
    }

    /// nil: no stops yet. One way, the last stop is the end: its stay does not count.
    /// - Parameter resumes: a trip under way: day `day` leaves no sooner than `at` (now).
    public static func build(_ plan: PlannedRoute, from start: GeoPoint, route: Route?, departAt: TimeInterval, calendar: Calendar = .current,
                             resumes: (day: Int, at: TimeInterval)? = nil) -> PlanTimeline? {
        guard !plan.stops.isEmpty else { return nil }
        let chain = plan.chain(from: start)
        let (legs, estimated) = self.legs(chain, route: route)
        var at = departAt, along = 0.0, stay = 0
        var out: [Stop] = []
        let ranges = plan.days
        var days: [Day] = [], left = departAt, leftM = 0.0, riding = 0.0
        func close(_ point: GeoPoint) {
            let range = ranges[days.count]
            let sun = SunPosition.elevationDeg(latitude: point.lat, longitude: point.lon, date: Date(timeIntervalSince1970: at))
            days.append(Day(stops: range, departAt: left, arriveAt: at, fromM: leftM, distanceM: along - leftM, ridingSec: riding,
                            refuels: plan.stops[range].filter { $0.kind == .fuel }.count, endsDark: (sun ?? 90) < darkSunDeg))
        }
        for (i, s) in plan.stops.enumerated() {
            at += legs[i].durationSec
            along += legs[i].distanceM
            riding += legs[i].durationSec
            let ends = !plan.roundTrip && i == plan.stops.count - 1
            if s.kind == .sleep, !ends {
                close(s.place.point)
                var leave = morning(after: at, leaveMin: s.leavesAtMin, calendar: calendar)
                if let resumes, resumes.day == days.count { leave = max(leave, resumes.at) }
                out.append(Stop(id: s.id, leg: legs[i], alongM: along, arriveAt: at, leaveAt: leave))
                (at, left, leftM, riding) = (leave, leave, along, 0)
                continue
            }
            let minutes = ends ? 0 : PlannedStop.clampStay(s.stayMin)
            stay += minutes
            out.append(Stop(id: s.id, leg: legs[i], alongM: along, arriveAt: at, leaveAt: at + Double(minutes) * 60))
            at += Double(minutes) * 60
        }
        let back = plan.roundTrip ? legs.last : nil
        if let back { at += back.durationSec; along += back.distanceM; riding += back.durationSec }
        close(plan.roundTrip ? start : plan.stops[plan.stops.count - 1].place.point)
        return PlanTimeline(departAt: departAt, stops: out, days: days, returnLeg: back, arriveAt: at, distanceM: along,
                            ridingSec: legs.reduce(0) { $0 + $1.durationSec }, stayMin: stay, isEstimate: estimated)
    }

    /// The sun this far under the horizon: riding is at night.
    static let darkSunDeg = -4.0

    /// Seconds on the move from the start of the trip up to `m` metres of it, and the way round.
    public func ridingSec(at m: Double) -> Double { Self.along(m, marks.map { ($0.0, $0.1) }) }
    public func alongM(ridingSec s: Double) -> Double { Self.along(s, marks.map { ($0.1, $0.0) }) }

    /// When the rider passes `m` metres of the trip, the stops before it done.
    public func clock(at m: Double) -> TimeInterval {
        let before = stops.last { $0.alongM <= m }
        return (before?.leaveAt ?? departAt) + ridingSec(at: m) - ridingSec(at: before?.alongM ?? 0)
    }

    private var marks: [(Double, Double)] {
        var out = [(0.0, 0.0)]
        for leg in stops.map(\.leg) + [returnLeg].compactMap({ $0 }) {
            out.append((out[out.count - 1].0 + leg.distanceM, out[out.count - 1].1 + leg.durationSec))
        }
        return out
    }

    private static func along(_ x: Double, _ marks: [(Double, Double)]) -> Double {
        guard let last = marks.last, x < last.0 else { return marks.last?.1 ?? 0 }
        for (a, b) in zip(marks, marks.dropFirst()) where x < b.0 {
            return b.0 > a.0 ? a.1 + (b.1 - a.1) * max(0, x - a.0) / (b.0 - a.0) : a.1
        }
        return last.1
    }

    /// One leg per stretch of `chain`: the router's own, else the road measured between the points and its time
    /// shared by length, else straight lines (true).
    static func legs(_ chain: [GeoPoint], route: Route?) -> ([Leg], estimated: Bool) {
        let n = chain.count - 1
        func straight() -> [Leg] { (0 ..< n).map { estimate(chain[$0], chain[$0 + 1]) } }
        guard let route, route.points.count >= 2, route.distanceM.isFinite, route.distanceM > 0,
              route.durationSec.isFinite, route.durationSec > 0, !route.isDirectFallback else { return (straight(), true) }
        if let own = route.legs, own.count == n, own.allSatisfy({ $0.distanceM.isFinite && $0.durationSec.isFinite }) {
            return (own.map { Leg(distanceM: max(0, $0.distanceM), durationSec: max(0, $0.durationSec)) }, false)
        }
        if n == 1 { return ([Leg(distanceM: route.distanceM, durationSec: route.durationSec)], false) }
        let along = NavigationSession.stopsAlongM(route, stops: Array(chain[1 ..< n]))
        let total = GeoMath.pathLength(route.points)
        guard total > 0, along.allSatisfy({ $0 != nil }) else { return (straight(), true) }
        let marks = [0] + along.map { $0! } + [total]
        return ((0 ..< n).map { i in
            let share = max(0, marks[i + 1] - marks[i]) / total
            return Leg(distanceM: route.distanceM * share, durationSec: route.durationSec * share)
        }, false)
    }
}

// MARK: - Fuel

/// Whether the tank lasts between the stations of the plan, leaving with it full (a plan is usually for another day)
/// or, for a trip that leaves today, with what is in it.
public enum PlanFuelCheck: Sendable, Equatable {
    /// No bike set up, or nothing to measure.
    case unknown
    /// It lasts: kilometres left at the tightest point, before the reserve; `refuels` stations in the plan.
    case enough(spareKm: Double, refuels: Int)
    /// It does not reach the plan's next station (`stop`: its index).
    case shortOfStation(stop: Int, missingKm: Double)
    /// It does not reach the end and no station is left in the plan; `afterKm`: where the reserve begins.
    case shortOfEnd(afterKm: Double, missingKm: Double)

    /// - Parameters:
    ///   - fullRangeKm: kilometres of a full tank down to the reserve (`FuelEstimate.fullRangeToReserveKm`).
    ///   - leavingKm: kilometres to the reserve when leaving (nil: a full tank).
    ///   - from: the first stop still ahead, in a trip under way.
    public static func check(_ plan: PlannedRoute, timeline: PlanTimeline, fullRangeKm: Double?,
                             leavingKm: Double? = nil, from: Int = 0) -> PlanFuelCheck {
        guard let range = fullRangeKm, range.isFinite, range > 0, !timeline.stops.isEmpty,
              timeline.stops.count == plan.stops.count else { return .unknown }
        // Leaving with less than a full tank is as having ridden what is missing.
        let used = leavingKm.map { $0.isFinite ? max(0, range - $0) : 0 } ?? 0
        var sinceFull = used, done = 0.0, spare = Double.infinity, refuels = 0
        for (i, t) in timeline.stops.enumerated().dropFirst(from) {
            sinceFull += t.leg.distanceM / 1000
            done += t.leg.distanceM / 1000
            guard plan.stops[i].kind == .fuel else { continue }
            if sinceFull > range { return .shortOfStation(stop: i, missingKm: sinceFull - range) }
            spare = min(spare, range - sinceFull)
            sinceFull = 0
            refuels += 1
        }
        if let back = timeline.returnLeg {
            sinceFull += back.distanceM / 1000
            done += back.distanceM / 1000
        }
        if sinceFull > range { return .shortOfEnd(afterKm: done - sinceFull + range, missingKm: sinceFull - range) }
        return .enough(spareKm: min(spare, range - sinceFull), refuels: refuels)
    }
}

/// Where the tank gets to the rider's refuel point (half by default) without a station in the plan before it. Advice
/// next to `PlanFuelCheck`, which counts to the reserve.
public struct PlanFuelAdvice: Sendable, Equatable {
    public var point: RefuelPoint
    /// Kilometres into the trip; 0 = it leaves under it already.
    public var atKm: Double
    /// How far under it the plan goes before the next station or the end.
    public var underKm: Double

    public init(point: RefuelPoint, atKm: Double, underKm: Double) {
        self.point = point
        self.atKm = atKm
        self.underKm = underKm
    }

    /// - Parameters:
    ///   - fullRangeKm: a full tank down to the reserve; `legKm`: down to the refuel point.
    ///   - leavingKm: kilometres to the reserve when leaving (nil: a full tank).
    public static func check(_ plan: PlannedRoute, timeline: PlanTimeline, point: RefuelPoint, fullRangeKm: Double?,
                             legKm: Double?, leavingKm: Double? = nil, from: Int = 0) -> PlanFuelAdvice? {
        guard point != .reserve, let full = fullRangeKm, let leg = legKm, full.isFinite, leg.isFinite, leg > 0 else { return nil }
        // The same count with the shorter range.
        let c = PlanFuelCheck.check(plan, timeline: timeline, fullRangeKm: leg, leavingKm: leavingKm.map { $0 - (full - leg) }, from: from)
        let at: Double, under: Double
        switch c {
        case .unknown, .enough: return nil
        case let .shortOfEnd(after, missing): (at, under) = (after, missing)
        case let .shortOfStation(stop, missing):
            at = timeline.stops[min(from, stop) ... stop].reduce(0) { $0 + $1.leg.distanceM / 1000 } - missing
            under = missing
        }
        guard under > FuelVerdictRule.underSlackKm else { return nil }
        return PlanFuelAdvice(point: point, atKm: max(0, at), underKm: under)
    }
}
