// SPDX-License-Identifier: AGPL-3.0-or-later
// The route profile chart of the ecosystem design («Deck · Ruta viva», «Moto · Perfil de la ruta»): ONE layout for
// the deck (SwiftUI) and the dash (display list), so both draw the same chart.
//
// Top row: «Tú» over the rider, the rain chip (drop + start time) over the wet stretch. The plot: a smoothed line
// (and the area under it) coloured by the temperature expected when the rider gets there, the part already ridden
// dimmed, the wet stretch as a band, the coldest and the warmest points ahead as pills on the line, the refuel pick
// as a ring, the flag at the end, dashed altitude levels. Under it the time axis: now (at the rider), the cold, the
// refuel, the warm point, the arrival — a label that would touch another one is left out.
//
// All sizes scale with `unit` (1 = the design's 702 × 190 pt chart; the dash passes its dp).

import Foundation

public enum RouteProfileChart {
    public enum PillKind: Sendable, Equatable { case you, rain, cold, warm }

    public struct Pill: Sendable, Equatable {
        public var kind: PillKind
        public var text: String
        public var rect: DashRect
        /// The point on the line it belongs to (cold / warm); nil for the top row.
        public var anchor: DashPoint?
    }

    public struct GridLine: Sendable, Equatable {
        public var y: Double
        public var label: String
    }

    public struct TimeLabel: Sendable, Equatable {
        public var x: Double
        public var text: String
        public var isNow: Bool
        /// The label ends at `x` (the arrival) instead of centring on it.
        public var trailing: Bool
    }

    /// The temperature along the line, for its colour: `fraction` across the line's width (0…1).
    public struct Stop: Sendable, Equatable {
        public var fraction: Double
        public var tempC: Double?
    }

    public struct Layout: Sendable, Equatable {
        /// The line's area: the area under the line closes on `plot.maxY`.
        public var plot: DashRect
        /// The smoothed line, left to right.
        public var curve: [DashPoint]
        public var stops: [Stop]
        /// The rider: everything left of `doneX` is behind.
        public var doneX: Double
        public var rider: DashPoint
        public var rainBand: DashRect?
        public var grid: [GridLine]
        public var pills: [Pill]
        public var fuel: DashPoint?
        public var flag: DashPoint?
        public var times: [TimeLabel]
        /// The y of the time axis' text centre (nil: no axis).
        public var timesY: Double?
    }

    /// Metrics of the design, in units.
    static let topRow = 30.0, pillH = 24.0, tempPillH = 26.0, axisH = 14.0, sideInset = 8.0

    /// - Parameters:
    ///   - unit: 1 for the design's size (pt); the dash passes `c.dp(1)`.
    ///   - showTimes: the time axis under the plot (the deck; the dash leaves it out).
    ///   - textWidth: the width of a pill's / label's text (`small` = the time axis and the grid labels).
    public static func layout(_ p: DashEco.Profile, in r: DashRect, unit u: Double, showTimes: Bool, imperial: Bool,
                              you: String, clock: (Date) -> String, temperature: (Double) -> String,
                              altitude: (Double) -> String, textWidth: (String, _ small: Bool) -> Double) -> Layout? {
        guard p.points.count >= 2, r.width > 60 * u, r.height > 60 * u else { return nil }
        let plot = DashRect(x: r.minX, y: r.minY + topRow * u, width: r.width,
                            height: r.height - topRow * u - (showTimes ? axisH * u : 0))
        guard plot.height > 30 * u else { return nil }
        let x0 = plot.minX + sideInset * u, x1 = plot.maxX - sideInset * u
        func x(_ f: Double) -> Double { x0 + (x1 - x0) * max(0, min(1, f)) }

        // Smooth: average into bins about 10 units wide, then a Catmull-Rom spline through the bin centres.
        let nodes = bins(p.points, count: max(12, min(90, Int((x1 - x0) / (10 * u)))))
        let lo = nodes.map(\.e).min() ?? 0, hi = nodes.map(\.e).max() ?? 0
        let span = max(hi - lo, 60)
        let top = plot.minY + 6 * u, bottom = plot.maxY - min(28 * u, plot.height * 0.22)
        func y(_ e: Double) -> Double { bottom - (bottom - top) * (e - lo) / span }
        let curve = spline(nodes.map { DashPoint(x($0.f), y($0.e)) }, steps: 6).map {
            DashPoint($0.x, max(plot.minY + 2 * u, min(plot.maxY - 1, $0.y)))
        }
        func onCurve(_ px: Double) -> DashPoint { DashPoint(px, curveY(curve, at: px)) }
        let stops = nodes.map { Stop(fraction: $0.f, tempC: $0.t) }

        let done = max(0, min(1, p.doneFraction))
        let doneX = x(done)
        let rider = onCurve(doneX)

        // The wet stretch ahead (never behind the rider).
        var band: DashRect?
        if let wet = p.rain {
            let a = max(x(wet.lowerBound), doneX), b = x(wet.upperBound)
            if b - a >= 2 * u { band = DashRect(x: a, y: r.minY + 6 * u, width: b - a, height: plot.maxY - r.minY - 6 * u) }
        }

        // Pills: the top row first («Tú», the rain chip), then the temperatures on the line.
        var pills: [Pill] = []
        func clamp(_ rect: DashRect) -> DashRect {
            var q = rect
            q.x = max(r.minX, min(r.maxX - q.width, q.x))
            return q
        }
        let youW = max(32 * u, textWidth(you, false) + 20 * u)
        pills.append(Pill(kind: .you, text: you, rect: clamp(DashRect(x: rider.x - youW / 2, y: r.minY + 4 * u, width: youW,
                                                                      height: pillH * u)), anchor: nil))
        if let band, let start = p.rainStart {
            let text = clock(start)
            let w = textWidth(text, false) + 40 * u
            var rect = clamp(DashRect(x: band.midX - w / 2, y: r.minY + 4 * u, width: w, height: pillH * u))
            if let you = pills.first?.rect, rect.intersects(you.insetBy(dx: -4 * u, dy: 0)) {
                rect = clamp(rect.offsetBy(dx: you.maxX + 6 * u - rect.minX, dy: 0))
            }
            if !(pills.first.map { rect.intersects($0.rect) } ?? false) {
                pills.append(Pill(kind: .rain, text: text, rect: rect, anchor: nil))
            }
        }
        // The warm pill only when it is worth telling apart from the cold one.
        var temps: [(PillKind, DashEco.Mark)] = []
        if let cold = p.cold, cold.tempC != nil, cold.fraction > done { temps.append((.cold, cold)) }
        if let warm = p.warm, let wt = warm.tempC, warm.fraction > done,
           p.cold?.tempC.map({ wt - $0 >= 2 }) ?? true { temps.append((.warm, warm)) }
        for (kind, mark) in temps {
            let anchor = onCurve(x(mark.fraction))
            let text = temperature(mark.tempC ?? 0)
            let w = max(46 * u, textWidth(text, false) + 22 * u), h = tempPillH * u
            let options = [
                DashRect(x: anchor.x - w / 2, y: anchor.y - 12 * u - h, width: w, height: h),       // above
                DashRect(x: anchor.x + 8 * u, y: anchor.y - 6 * u - h / 2, width: w, height: h),    // right
                DashRect(x: anchor.x - 8 * u - w, y: anchor.y - 6 * u - h / 2, width: w, height: h), // left
                DashRect(x: anchor.x - w / 2, y: anchor.y + 12 * u, width: w, height: h),            // below
            ]
            let riderZone = DashRect(x: rider.x - 8 * u, y: rider.y - 8 * u, width: 16 * u, height: 16 * u)
            let ok = options.first { o in
                o.minX >= r.minX && o.maxX <= r.maxX && o.minY >= r.minY && o.maxY <= plot.maxY
                    && !pills.contains { $0.rect.insetBy(dx: -3 * u, dy: -3 * u).intersects(o) } && !o.intersects(riderZone)
            }
            if let ok { pills.append(Pill(kind: kind, text: text, rect: ok, anchor: anchor)) }
        }

        let fuel = p.fuel.flatMap { $0.fraction > done ? onCurve(x($0.fraction)) : nil }
        let flag = curve.last

        // Dashed altitude levels: the smallest round step that leaves one or two levels inside the line's height.
        var grid: [GridLine] = []
        let steps: [Double] = imperial ? [100, 200, 250, 500, 1_000, 2_000, 5_000].map { $0 * 0.3048 }
            : [50, 100, 200, 250, 500, 1_000, 2_000]
        for step in steps {
            var levels: [Double] = []
            var level = (lo / step).rounded(.up) * step
            while level <= lo + span {
                let ly = y(level)
                if ly >= plot.minY + 12 * u, ly <= plot.maxY - 10 * u { levels.append(level) }
                level += step
            }
            if (1 ... 2).contains(levels.count) {
                grid = levels.map { GridLine(y: y($0), label: altitude($0)) }
                break
            }
        }

        // The time axis: now, then the arrival, then the cold, the warm point and the refuel, each where it fits.
        var times: [TimeLabel] = []
        var timesY: Double?
        if showTimes, let now = p.now {
            timesY = plot.maxY + axisH * u / 2 + 1 * u
            var taken: [ClosedRange<Double>] = []
            func place(_ px: Double, _ text: String, now isNow: Bool = false, trailing: Bool = false) {
                let w = textWidth(text, true)
                let a = trailing ? px - w : max(r.minX, px - w / 2), b = trailing ? px : min(r.maxX, a + w)
                let range = (a - 6 * u) ... (b + 6 * u)
                guard !taken.contains(where: { $0.overlaps(range) }) else { return }
                taken.append(range)
                times.append(TimeLabel(x: trailing ? px : (a + b) / 2, text: text, isNow: isNow, trailing: trailing))
            }
            place(doneX, clock(now), now: true)
            if let arrival = p.arrival { place(x1, clock(arrival), trailing: true) }
            for (_, mark) in temps { if let t = mark.time { place(x(mark.fraction), clock(t)) } }
            if let f = p.fuel, f.fraction > done, let t = f.time { place(x(f.fraction), clock(t)) }
        }

        return Layout(plot: plot, curve: curve, stops: stops, doneX: doneX, rider: rider, rainBand: band, grid: grid,
                      pills: pills, fuel: fuel, flag: flag, times: times, timesY: timesY)
    }

    // MARK: Geometry

    struct Node: Equatable { var f: Double; var e: Double; var t: Double? }

    /// Averages of elevation and temperature in `count` equal slices of the route, plus both ends.
    static func bins(_ points: [DashEco.ProfilePoint], count: Int) -> [Node] {
        let sorted = points.sorted { $0.fraction < $1.fraction }
        guard let first = sorted.first, let last = sorted.last else { return [] }
        var out = [Node(f: 0, e: elevation(sorted, at: 0), t: first.tempC)]
        for k in 0 ..< count {
            let a = Double(k) / Double(count), b = Double(k + 1) / Double(count)
            let inside = sorted.filter { $0.fraction >= a && $0.fraction < b }
            let mid = (a + b) / 2
            if inside.isEmpty {
                out.append(Node(f: mid, e: elevation(sorted, at: mid), t: temperature(sorted, at: mid)))
            } else {
                let temps = inside.compactMap(\.tempC)
                out.append(Node(f: mid, e: inside.map(\.elevationM).reduce(0, +) / Double(inside.count),
                                t: temps.isEmpty ? nil : temps.reduce(0, +) / Double(temps.count)))
            }
        }
        out.append(Node(f: 1, e: elevation(sorted, at: 1), t: last.tempC))
        return out
    }

    static func elevation(_ s: [DashEco.ProfilePoint], at f: Double) -> Double {
        guard let first = s.first, let last = s.last else { return 0 }
        if f <= first.fraction { return first.elevationM }
        if f >= last.fraction { return last.elevationM }
        let k = s.firstIndex { $0.fraction >= f } ?? s.count - 1
        let a = s[max(0, k - 1)], b = s[k]
        let t = b.fraction > a.fraction ? (f - a.fraction) / (b.fraction - a.fraction) : 0
        return a.elevationM + (b.elevationM - a.elevationM) * t
    }

    static func temperature(_ s: [DashEco.ProfilePoint], at f: Double) -> Double? {
        let known = s.filter { $0.tempC != nil }
        guard let first = known.first, let last = known.last else { return nil }
        if f <= first.fraction { return first.tempC }
        if f >= last.fraction { return last.tempC }
        let k = known.firstIndex { $0.fraction >= f } ?? known.count - 1
        let a = known[max(0, k - 1)], b = known[k]
        let t = b.fraction > a.fraction ? (f - a.fraction) / (b.fraction - a.fraction) : 0
        return a.tempC! + (b.tempC! - a.tempC!) * t
    }

    /// A Catmull-Rom spline through `p` (x strictly increasing stays increasing), `steps` segments per span.
    static func spline(_ p: [DashPoint], steps: Int) -> [DashPoint] {
        guard p.count >= 3 else { return p }
        var out: [DashPoint] = [p[0]]
        for i in 0 ..< p.count - 1 {
            let p0 = p[max(0, i - 1)], p1 = p[i], p2 = p[i + 1], p3 = p[min(p.count - 1, i + 2)]
            for s in 1 ... steps {
                let t = Double(s) / Double(steps), t2 = t * t, t3 = t2 * t
                func c(_ a: Double, _ b: Double, _ cc: Double, _ d: Double) -> Double {
                    0.5 * (2 * b + (-a + cc) * t + (2 * a - 5 * b + 4 * cc - d) * t2 + (-a + 3 * b - 3 * cc + d) * t3)
                }
                // x stays linear so the line never folds back.
                out.append(DashPoint(p1.x + (p2.x - p1.x) * t, c(p0.y, p1.y, p2.y, p3.y)))
            }
        }
        return out
    }

    /// The line's y at `x` (linear between its points).
    public static func curveY(_ curve: [DashPoint], at x: Double) -> Double {
        guard let first = curve.first, let last = curve.last else { return 0 }
        if x <= first.x { return first.y }
        if x >= last.x { return last.y }
        let k = curve.firstIndex { $0.x >= x } ?? curve.count - 1
        let a = curve[max(0, k - 1)], b = curve[k]
        let t = b.x > a.x ? (x - a.x) / (b.x - a.x) : 0
        return a.y + (b.y - a.y) * t
    }
}
