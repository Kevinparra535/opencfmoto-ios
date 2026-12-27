// SPDX-License-Identifier: AGPL-3.0-or-later
// «Avisos en marcha» (docs/spec/navigation-dash.md §17): what the road does ahead — sharp curves from the shape of
// the route, long climbs and descents from its altitude profile — and which one alert the dash shows now.
//
// - A sharp curve turns 60° or more within 120 m. Curves less than 150 m apart are one alert («5 seguidas»). A curve
//   on a maneuver is the turn itself: the turn card already says it.
// - On a road full of curves only what stands out is announced: the first one after 500 m without any, or one clearly
//   sharper than the last ones. Measured on real roads (RoadAheadMeasureTests): with every group, a mountain pass
//   gives 100–125 alerts per 100 km, one a minute; this way 35–45.
// - A long climb or descent gains or drops 200 m or more at 5 % or more on average, from altitudes 1.5 km apart or
//   less. Without them there is none: never half a profile.
// - One alert at a time, by priority: turn, fuel, curve, the rider's stop, rain, slope; 12 s of rest between two;
//   none within 300 m of a turn; no curve under 30 km/h.
//
// Pure maths, in router metres along the route (RefuelRoute). The road is read once per route; the picker runs on
// each fix. Nothing here is logged with positions.

import Foundation

/// The starting values of the design («Reglas y datos»), to be tuned with real rides.
public struct RoadAheadPolicy: Sendable, Equatable {
    /// A sharp curve turns this much…
    public var curveTurnDeg = 60.0
    /// … within this stretch.
    public var curveWithinM = 120.0
    /// Curves closer than this (end to start) are one alert.
    public var curveGapM = 150.0
    /// On a road full of curves only what stands out is announced: the first one after this many metres without any…
    public var curveCalmM = 500.0
    /// … or one that turns this much more than the sharpest of the last `curveMemoryM`.
    public var curveSharperDeg = 50.0
    public var curveMemoryM = 2_000.0
    /// Warned this long before the curve, held to `curveLeadM`.
    public var curveLeadSec = 12.0
    public var curveLeadM: ClosedRange<Double> = 150 ... 400
    /// Slower than this, no curve is announced (30 km/h).
    public var curveMinSpeedMps = 30 / 3.6
    /// A curve this near is no longer worth announcing: the rider is looking at it.
    public var curveTooLateSec = 4.0
    /// The shape within this many metres of a maneuver is the turn.
    public var maneuverBeforeM = 40.0
    public var maneuverAfterM = 60.0

    /// A long climb or descent: this much height…
    public var slopeHeightM = 200.0
    /// … at this average grade or steeper (%).
    public var slopeGradePct = 5.0
    /// Altitudes farther apart than this say too little about where a slope starts.
    public var slopeMaxSpacingM = 1_500.0
    /// Announced from this far before its start, and until this far into it.
    public var slopeLeadM = 400.0
    public var slopeIntoM = 1_000.0
    public var slopeShownSec = 12.0

    /// The rider's stop shows up this long before it, held to `stopLeadM`.
    public var stopLeadSec = 45.0
    public var stopLeadM: ClosedRange<Double> = 500 ... 1_200

    /// Between the end of an alert and the start of the next.
    public var restSec = 12.0
    /// Nothing shows with a turn this near.
    public var turnClearM = 300.0
    /// The rain card's time on the dash.
    public var rainShownSec = 12.0

    public init() {}
    public static let standard = RoadAheadPolicy()
}

/// One sharp curve.
public struct RoadCurve: Sendable, Equatable {
    public var startM: Double
    public var endM: Double
    /// Degrees turned from start to end: to the right when positive.
    public var turnDeg: Double
    public var toTheRight: Bool { turnDeg > 0 }
    public init(startM: Double, endM: Double, turnDeg: Double) {
        self.startM = startM; self.endM = endM; self.turnDeg = turnDeg
    }
}

/// Sharp curves in a row: one alert.
public struct RoadCurves: Sendable, Equatable {
    /// In riding order; never empty.
    public var curves: [RoadCurve]
    public var startM: Double { curves.first?.startM ?? 0 }
    public var endM: Double { curves.last?.endM ?? 0 }
    public var count: Int { curves.count }
    /// Degrees of the one that turns most.
    public var sharpestDeg: Double { curves.map { abs($0.turnDeg) }.max() ?? 0 }
    public init(curves: [RoadCurve]) { self.curves = curves }
}

/// A long climb or a long descent.
public struct RoadSlope: Sendable, Equatable {
    public var startM: Double
    public var endM: Double
    /// Metres climbed (or dropped), positive.
    public var heightM: Double
    public var isClimb: Bool
    public var lengthM: Double { endM - startM }
    /// The average grade, %.
    public var gradePct: Double { lengthM > 0 ? heightM / lengthM * 100 : 0 }
    public init(startM: Double, endM: Double, heightM: Double, isClimb: Bool) {
        self.startM = startM; self.endM = endM; self.heightM = heightM; self.isClimb = isClimb
    }
}

/// What the road does from start to end.
public struct RoadAhead: Sendable, Equatable {
    public var curves: [RoadCurves]
    public var slopes: [RoadSlope]

    public init(curves: [RoadCurves] = [], slopes: [RoadSlope] = []) { self.curves = curves; self.slopes = slopes }

    /// These curves stand out from what the rider just rode: after a calm stretch, or clearly sharper.
    public func standsOut(_ i: Int, policy: RoadAheadPolicy = .standard) -> Bool {
        guard curves.indices.contains(i) else { return false }
        guard i > 0, curves[i].startM - curves[i - 1].endM < policy.curveCalmM else { return true }
        let lately = curves[..<i].reversed().prefix { curves[i].startM - $0.endM <= policy.curveMemoryM }
        return curves[i].sharpestDeg >= (lately.map(\.sharpestDeg).max() ?? 0) + policy.curveSharperDeg
    }

    /// The next curves worth announcing, the next climb and the next descent not yet over.
    public func nextCurves(from doneM: Double, policy: RoadAheadPolicy = .standard) -> RoadCurves? {
        curves.indices.first { curves[$0].startM > doneM && standsOut($0, policy: policy) }.map { curves[$0] }
    }
    public func nextClimb(from doneM: Double) -> RoadSlope? { slopes.first { $0.isClimb && $0.endM > doneM + 200 } }
    public func nextDescent(from doneM: Double) -> RoadSlope? { slopes.first { !$0.isClimb && $0.endM > doneM + 200 } }
}

// MARK: - Reading the road

public enum RoadAheadReader {
    /// The shape is read every this many metres, each heading over twice as much: a GPS track's jitter is not a curve.
    static let stepM = 10.0

    /// The curves of `route`. `turnsAlongM`: where the router's real turns are (router metres).
    public static func curves(_ route: RefuelRoute, turnsAlongM: [Double] = [], policy: RoadAheadPolicy = .standard) -> [RoadCurves] {
        guard !route.isStraightLine, route.points.count >= 3, route.lengthM.isFinite, route.lengthM > 3 * stepM else { return [] }
        let delta = headingChanges(route)
        guard !delta.isEmpty else { return [] }
        // A bend turns one way: runs of the same sign, a couple of straight steps inside allowed.
        var found: [RoadCurve] = []
        let still = 1.5 * .pi / 180, window = max(1, Int((policy.curveWithinM / stepM).rounded()))
        let need = policy.curveTurnDeg * .pi / 180
        var i = 0
        while i < delta.count {
            guard abs(delta[i]) > still else { i += 1; continue }
            let right = delta[i] > 0
            var end = i, quiet = 0, j = i + 1
            while j < delta.count, quiet <= 2 {
                if abs(delta[j]) <= still { quiet += 1 } else if (delta[j] > 0) == right { end = j; quiet = 0 } else { break }
                j += 1
            }
            if let c = sharpPart(delta, from: i, to: end, window: window, need: need) { found.append(c) }
            i = end + 1
        }
        let turns = turnsAlongM.sorted()
        let own = found.filter { c in
            !turns.contains { c.endM > $0 - policy.maneuverBeforeM && c.startM < $0 + policy.maneuverAfterM }
        }
        var groups: [RoadCurves] = []
        for c in own {
            if let last = groups.last, c.startM - last.endM < policy.curveGapM {
                groups[groups.count - 1].curves.append(c)
            } else {
                groups.append(RoadCurves(curves: [c]))
            }
        }
        return groups
    }

    /// The part of the bend `from … to` (steps) that turns `need` within `window` steps; nil: it never does.
    private static func sharpPart(_ d: [Double], from: Int, to: Int, window: Int, need: Double) -> RoadCurve? {
        var a = from, sum = 0.0
        var first: Int?, last = from
        for b in from ... to {
            sum += d[b]
            while b - a + 1 > window { sum -= d[a]; a += 1 }
            if abs(sum) >= need - 1e-9 {
                if first == nil { first = a }
                last = b
            }
        }
        guard let first else { return nil }
        let turned = d[first ... last].reduce(0, +)
        // Step k is the change of heading at (k + 1) · stepM.
        return RoadCurve(startM: Double(first) * stepM + stepM / 2, endM: Double(last + 1) * stepM + stepM / 2,
                         turnDeg: turned * 180 / .pi)
    }

    /// The change of heading (radians, right positive) at each `stepM` along the route.
    static func headingChanges(_ route: RefuelRoute) -> [Double] {
        let n = Int(route.lengthM / stepM)
        guard n >= 3, n < 2_000_000 else { return [] }
        let lat0 = route.points[0].lat
        // Flat metres around each point are enough: only directions between neighbours matter.
        var xy: [(x: Double, y: Double)] = []
        xy.reserveCapacity(n + 1)
        var k = 0
        for i in 0 ... n {
            let m = Double(i) * stepM
            while k + 2 < route.alongM.count, route.alongM[k + 1] < m { k += 1 }
            let a = route.points[k], b = route.points[min(k + 1, route.points.count - 1)]
            let seg = route.alongM[min(k + 1, route.alongM.count - 1)] - route.alongM[k]
            let t = seg > 0 ? min(1, max(0, (m - route.alongM[k]) / seg)) : 0
            let lat = a.lat + (b.lat - a.lat) * t, lon = a.lon + (b.lon - a.lon) * t
            xy.append(((lon) * cos((abs(lat - lat0) < 1 ? lat0 : lat) * .pi / 180) * GeoMath.metresPerDegree, lat * GeoMath.metresPerDegree))
        }
        var headings: [Double] = []
        headings.reserveCapacity(n)
        var before = 0.0
        for i in 0 ... n {
            let p = xy[max(0, i - 1)], q = xy[min(n, i + 1)]
            let dx = q.x - p.x, dy = q.y - p.y
            // Two points in the same place (a stop, a loop back) keep the heading.
            let h = dx * dx + dy * dy > 0.25 ? atan2(dx, dy) : before
            headings.append(h)
            before = h
        }
        return zip(headings, headings.dropFirst()).map { a, b in
            var d = b - a
            while d > .pi { d -= 2 * .pi }
            while d < -.pi { d += 2 * .pi }
            return d
        }
    }

    /// The long climbs and descents of an altitude profile, in riding order.
    public static func slopes(_ profile: [RouteSkyElevation], policy: RoadAheadPolicy = .standard) -> [RoadSlope] {
        let e = profile.sorted { $0.alongM < $1.alongM }
        guard e.count >= 3, zip(e, e.dropFirst()).allSatisfy({ $1.alongM - $0.alongM <= policy.slopeMaxSpacingM }) else { return [] }
        let m = e.map(\.alongM)
        // The altitude model is a 90-m grid: beside a steep hill one point can be tens of metres off the road.
        let z = e.indices.map { i -> Double in
            guard i > 0, i < e.count - 1 else { return e[i].elevationM }
            return (e[i - 1].elevationM + 2 * e[i].elevationM + e[i + 1].elevationM) / 4
        }
        let up = climbs(m, z, policy: policy).map { RoadSlope(startM: m[$0.a], endM: m[$0.b], heightM: z[$0.b] - z[$0.a], isClimb: true) }
        let down = climbs(m, z.map { -$0 }, policy: policy)
            .map { RoadSlope(startM: m[$0.a], endM: m[$0.b], heightM: z[$0.a] - z[$0.b], isClimb: false) }
        return (up + down).sorted { $0.startM < $1.startM }
    }

    private struct Climb { var a: Int; var b: Int }

    /// Runs that rise (dips under 40 m allowed), and in each the part that gains most at the grade asked for.
    private static func climbs(_ m: [Double], _ z: [Double], policy: RoadAheadPolicy) -> [Climb] {
        let dip = 40.0
        var out: [Climb] = []
        var lo = 0, hi = 0
        func close() { out += steepest(m, z, lo, hi, policy: policy) }
        for k in 1 ..< z.count {
            if z[k] > z[hi] { hi = k; continue }
            if z[hi] - z[k] > dip || z[k] < z[lo] {
                close()
                lo = k; hi = k
            }
        }
        close()
        return out
    }

    private static func steepest(_ m: [Double], _ z: [Double], _ lo: Int, _ hi: Int, policy: RoadAheadPolicy) -> [Climb] {
        guard hi > lo, z[hi] - z[lo] >= policy.slopeHeightM else { return [] }
        let grade = policy.slopeGradePct / 100
        var best: Climb?, gain = policy.slopeHeightM
        for a in lo ..< hi {
            for b in stride(from: hi, to: a, by: -1) {
                let g = z[b] - z[a]
                if g >= gain, g >= grade * (m[b] - m[a]) { best = Climb(a: a, b: b); gain = g + 1e-9 }
            }
        }
        guard var c = best else { return [] }
        // The flat ends are not the slope.
        func flat(_ i: Int) -> Bool { z[i + 1] - z[i] < 0.02 * (m[i + 1] - m[i]) }
        while c.a + 1 < c.b, flat(c.a), z[c.b] - z[c.a + 1] >= policy.slopeHeightM { c.a += 1 }
        while c.b - 1 > c.a, flat(c.b - 1), z[c.b - 1] - z[c.a] >= policy.slopeHeightM { c.b -= 1 }
        return steepest(m, z, lo, c.a, policy: policy) + [c] + steepest(m, z, c.b, hi, policy: policy)
    }

    /// Where the router's turns are, in router metres: a street that only changes its name is not one.
    public static func turnsAlongM(_ route: Route, scale: Double) -> [Double] {
        guard !route.steps.isEmpty, route.points.count >= 2 else { return [] }
        let f = RouteFollower(route: route)
        return zip(f.steps, f.stepIndex).compactMap { step, index in
            guard step.maneuverType != "depart", step.maneuverType != "arrive", f.cumDistM.indices.contains(index),
                  RouteFollower.dirFor(type: step.maneuverType, modifier: step.modifier).isTurn else { return nil }
            return f.cumDistM[index] * scale
        }
    }

    /// Where the route's stretches meet (router metres): the places it was asked to pass through.
    static func legEndsM(_ route: Route, lengthM: Double) -> [Double] {
        guard let legs = route.legs, legs.count > 1 else { return [] }
        let total = legs.reduce(0) { $0 + $1.distanceM }
        guard total.isFinite, total > 0, lengthM.isFinite else { return [] }
        var along = 0.0
        return legs.dropLast().map { along += $0.distanceM; return along * lengthM / total }
    }

    /// Everything about `route` and its altitude (nil or too coarse: no slopes). Turning in and out of a stop
    /// (`stopsAlongM`, router metres, and where the route's own stretches meet) is not a curve of the road.
    public static func read(_ route: Route, as r: RefuelRoute, elevation: [RouteSkyElevation], stopsAlongM: [Double] = [],
                            policy: RoadAheadPolicy = .standard) -> RoadAhead {
        let turns = turnsAlongM(route, scale: r.scale) + legEndsM(route, lengthM: r.lengthM) + stopsAlongM
        return RoadAhead(curves: curves(r, turnsAlongM: turns, policy: policy),
                  slopes: slopes(elevation, policy: policy))
    }
}

public extension TurnDir {
    /// The rider has to do something: not «go on» nor the arrival.
    var isTurn: Bool {
        switch self {
        case .straight, .continue, .arrive: return false
        default: return true
        }
    }
}

// MARK: - Which alert shows now

public enum RoadAlertKind: Sendable, Equatable {
    /// Index in `RoadAhead.curves`.
    case curves(Int)
    /// The next stop, by where it is (router metres, rounded): another stop is another alert.
    case stop(Int)
    case rain
    /// Index in `RoadAhead.slopes`.
    case slope(Int)

    /// Lower wins.
    var rank: Int {
        switch self {
        case .curves: return 0
        case .stop: return 1
        case .rain: return 2
        case .slope: return 3
        }
    }
}

/// The alert on the dash.
public struct RoadAlert: Sendable, Equatable {
    public var kind: RoadAlertKind
    /// When it came up (the model's monotonic clock).
    public var since: TimeInterval
    /// When it goes by itself (nil: with the road).
    public var until: TimeInterval?
    public init(kind: RoadAlertKind, since: TimeInterval, until: TimeInterval? = nil) {
        self.kind = kind; self.since = since; self.until = until
    }
}

/// What the picker looks at on each fix.
public struct RoadAlertInput: Sendable, Equatable {
    public var now: TimeInterval
    public var doneM: Double
    public var speedMps: Double
    /// On the route, guided, no preview on the dash.
    public var guided: Bool
    /// Metres to the next real turn (nil: none ahead).
    public var turnInM: Double?
    /// The fuel card (or its toast) is on the dash.
    public var fuelCard: Bool
    /// The next stop on this route.
    public var stopAlongM: Double?
    /// A wet stretch the rider has not been told about yet.
    public var rainWaiting: Bool

    public init(now: TimeInterval, doneM: Double, speedMps: Double, guided: Bool = true, turnInM: Double? = nil,
                fuelCard: Bool = false, stopAlongM: Double? = nil, rainWaiting: Bool = false) {
        self.now = now; self.doneM = doneM; self.speedMps = speedMps; self.guided = guided; self.turnInM = turnInM
        self.fuelCard = fuelCard; self.stopAlongM = stopAlongM; self.rainWaiting = rainWaiting
    }
}

/// One alert at a time, by priority, with a rest between two.
public struct RoadAlertPicker: Sendable, Equatable {
    public var policy: RoadAheadPolicy
    public private(set) var current: RoadAlert?
    /// Said already: a curve and a slope once, a stop until the rider gets there.
    private var saidCurves: Set<Int> = []
    private var saidSlopes: Set<Int> = []
    /// Nothing new before this.
    private var restUntil: TimeInterval = -.infinity

    public init(policy: RoadAheadPolicy = .standard) { self.policy = policy }

    /// Another road: everything on it is new.
    public mutating func reset() {
        current = nil
        saidCurves = []
        saidSlopes = []
        restUntil = -.infinity
    }

    /// The slopes were read again from a finer profile: what was said stays said.
    public mutating func slopesChanged(from old: [RoadSlope], to new: [RoadSlope]) {
        func same(_ i: Int) -> Set<Int> {
            guard old.indices.contains(i) else { return [] }
            let o = old[i]
            return Set(new.indices.filter { new[$0].isClimb == o.isClimb && new[$0].startM < o.endM && new[$0].endM > o.startM })
        }
        if case let .slope(i)? = current?.kind {
            if let k = same(i).min() { current?.kind = .slope(k) } else { current = nil }
        }
        saidSlopes = saidSlopes.reduce(into: []) { $0.formUnion(same($1)) }
    }

    /// The alert to show now (nil: none).
    @discardableResult
    public mutating func update(_ x: RoadAlertInput, road: RoadAhead) -> RoadAlert? {
        let blocked = !x.guided || (x.turnInM.map { $0 < policy.turnClearM } ?? false)
        if blocked || x.fuelCard {
            // The turn or the fuel card talks: what was up goes, and the next one rests after them.
            if current != nil || x.fuelCard { end(at: x.now) }
            return nil
        }
        if let c = current, !holds(c, x, road) { end(at: x.now) }
        guard let next = candidate(x, road) else { return current }
        if let c = current {
            // Only something more important interrupts.
            guard next.rank < c.kind.rank else { return current }
        } else if x.now < restUntil {
            return nil
        }
        start(next, at: x.now)
        return current
    }

    private mutating func start(_ kind: RoadAlertKind, at now: TimeInterval) {
        var until: TimeInterval?
        switch kind {
        case let .curves(i): saidCurves.insert(i)
        case let .slope(i): saidSlopes.insert(i); until = now + policy.slopeShownSec
        case .rain: until = now + policy.rainShownSec
        case .stop: break
        }
        current = RoadAlert(kind: kind, since: now, until: until)
    }

    private mutating func end(at now: TimeInterval) {
        current = nil
        restUntil = now + policy.restSec
    }

    /// The alert on screen still has something to say.
    private func holds(_ c: RoadAlert, _ x: RoadAlertInput, _ road: RoadAhead) -> Bool {
        if let until = c.until, x.now >= until { return false }
        switch c.kind {
        case let .curves(i): return road.curves.indices.contains(i) && road.curves[i].startM > x.doneM
        case let .stop(at): return x.stopAlongM.map { Self.key($0) == at && $0 > x.doneM } ?? false
        case let .slope(i): return road.slopes.indices.contains(i)
        case .rain: return true
        }
    }

    private static func key(_ stopM: Double) -> Int { Int((stopM / 50).rounded()) }

    /// How far ahead a curve is announced at this speed.
    public func curveLeadM(speedMps: Double) -> Double {
        min(max(speedMps * policy.curveLeadSec, policy.curveLeadM.lowerBound), policy.curveLeadM.upperBound)
    }

    /// The most important thing worth saying now.
    private func candidate(_ x: RoadAlertInput, _ road: RoadAhead) -> RoadAlertKind? {
        let v = max(0, x.speedMps)
        if v >= policy.curveMinSpeedMps, let i = road.curves.firstIndex(where: { $0.startM > x.doneM }), !saidCurves.contains(i),
           road.standsOut(i, policy: policy) {
            let inM = road.curves[i].startM - x.doneM
            if inM <= curveLeadM(speedMps: v), inM >= v * policy.curveTooLateSec { return .curves(i) }
        }
        if let s = x.stopAlongM, s > x.doneM {
            let lead = min(max(v * policy.stopLeadSec, policy.stopLeadM.lowerBound), policy.stopLeadM.upperBound)
            if s - x.doneM <= lead { return .stop(Self.key(s)) }
        }
        if x.rainWaiting { return .rain }
        if v >= 3, let i = road.slopes.firstIndex(where: { x.doneM >= $0.startM - policy.slopeLeadM && x.doneM < $0.startM + policy.slopeIntoM
            && $0.endM > x.doneM }), !saidSlopes.contains(i), !curveSoon(x, road, v) {
            return .slope(i)
        }
        return nil
    }

    /// A curve would cut the slope's card short: the slope waits for it.
    private func curveSoon(_ x: RoadAlertInput, _ road: RoadAhead, _ v: Double) -> Bool {
        guard v >= policy.curveMinSpeedMps, let c = road.curves.first(where: { $0.startM > x.doneM }) else { return false }
        return c.startM - x.doneM < curveLeadM(speedMps: v) + v * policy.slopeShownSec
    }
}
