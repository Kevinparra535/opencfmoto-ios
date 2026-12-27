// SPDX-License-Identifier: AGPL-3.0-or-later
// The route profile chart of the ecosystem design («Deck · Ruta viva», «Moto · Perfil de la ruta»): ONE layout for
// the deck (SwiftUI) and the dash (display list), so both draw the same chart.
//
// Top row: «Tú» over the rider, the rain chip (drop + start time) over the wet stretch. The plot: a smoothed line
// (and the area under it) coloured by the temperature expected when the rider gets there, the part already ridden
// dimmed, the wet stretch as a band, the stops of the trip numbered and the sharp curves in coral (deck only), the coldest and the warmest points ahead as pills on the line, the refuel pick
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

    /// A stop of the trip on the line (its number in a disc of radius `stopRadius`).
    public struct Numbered: Sendable, Equatable {
        public var number: Int
        public var at: DashPoint
    }
    public static let stopRadius = 12.0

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
        public var tripStops: [Numbered] = []
        /// The parts of the line with sharp curves.
        public var bends: [[DashPoint]] = []
        public var flag: DashPoint?
        public var times: [TimeLabel]
        /// The y of the time axis' text centre (nil: no axis).
        public var timesY: Double?
    }

    /// How the chart is drawn: the deck's («Deck · Ruta viva»: the top row, the dashed levels, the time axis) or the
    /// dash's («Moto · Perfil de la ruta», 800 × 120 under the numbers: no top row, bigger pills, the line from 24 dp in).
    public struct Style: Sendable, Equatable {
        /// Height of the row over the plot («Tú», the rain chip); 0 = none.
        var topRow: Double
        /// The line starts and ends this far inside the chart.
        var sideInset: Double
        /// The highest point of the line, under the plot's top.
        var curveTop: Double
        /// The lowest point of the line, from the chart's top (nil: 28 units, at most 22 %, over the plot's bottom).
        var curveBottom: Double?
        /// The plot (and the area under the line) ends here, from the chart's top (nil: over the time axis).
        var plotHeight: Double?
        /// The wet band starts this far under the chart's top.
        var bandTop: Double
        var tempPillH: Double, tempPillMinW: Double, tempPillPad: Double
        /// A temperature pill beside its point: the gap, and how far above centred it sits.
        var sideGap: Double, sideRaise: Double
        /// «Tú», the rain chip and the dashed levels.
        var labels: Bool
        /// The refuel pick's mark on the line: its radius (a temperature pill never covers it).
        var fuelRadius: Double

        public static let deck = Style(topRow: 30, sideInset: 8, curveTop: 6, curveBottom: nil, plotHeight: nil, bandTop: 6,
                                       tempPillH: 26, tempPillMinW: 46, tempPillPad: 22, sideGap: 8, sideRaise: 6, labels: true, fuelRadius: 6)
        /// DashPerfil: the line between y 15 and 86 of 120, the area down to 104, pills 28 high.
        public static let dash = Style(topRow: 0, sideInset: 24, curveTop: 15, curveBottom: 86, plotHeight: 104, bandTop: 0,
                                       tempPillH: 28, tempPillMinW: 50, tempPillPad: 24, sideGap: 10, sideRaise: 0, labels: false, fuelRadius: 11)
        /// The flag at the end of the line: the pole's height, where it stands left of the end, the pennant's width.
        static let flagPole = 22.0, flagInset = 6.0, pennant = 13.0
    }

    /// Metrics of the design, in units.
    static let pillH = 24.0, axisH = 14.0

    /// - Parameters:
    ///   - unit: 1 for the design's size (pt); the dash passes `c.dp(1)`.
    ///   - showTimes: the time axis under the plot (the deck; the dash leaves it out).
    ///   - riderMinX: the rider is never left of this x (the dash's own media pill covers the chart's left part): the
    ///     road ahead keeps one scale from the rider to the end, the part behind is squeezed to fit when it must.
    ///   - textWidth: the width of a pill's / label's text (`small` = the time axis and the grid labels).
    public static func layout(_ p: DashEco.Profile, in r: DashRect, unit u: Double, style: Style = .deck, showTimes: Bool,
                              imperial: Bool, riderMinX: Double? = nil,
                              you: String, clock: (Date) -> String, temperature: (Double) -> String,
                              altitude: (Double) -> String, textWidth: (String, _ small: Bool) -> Double) -> Layout? {
        guard p.points.count >= 2, r.width > 60 * u, r.height > 60 * u else { return nil }
        let plotH = style.plotHeight.map { $0 * u } ?? (r.height - style.topRow * u - (showTimes ? axisH * u : 0))
        let plot = DashRect(x: r.minX, y: r.minY + style.topRow * u, width: r.width, height: plotH)
        guard plot.height > 30 * u else { return nil }
        let x0 = plot.minX + style.sideInset * u, x1 = plot.maxX - style.sideInset * u
        let done = max(0, min(1, p.doneFraction))
        // Along the route → x: one scale, unless the rider would sit left of `riderMinX`: then the rider sits there, the
        // road ahead fills the rest, and the part behind keeps that scale (or is squeezed into what is left of it).
        let linearDone = x0 + (x1 - x0) * done
        let anchor = riderMinX.flatMap { a in a > x0 && a < x1 - 40 * u && linearDone < a && done < 1 ? a : nil }
        let ahead = anchor.map { (x1 - $0) / (1 - done) } ?? (x1 - x0)
        let squeezed = anchor.map { done * ahead > $0 - x0 } ?? false
        func x(_ f: Double) -> Double {
            let f = max(0, min(1, f))
            guard let a = anchor else { return x0 + (x1 - x0) * f }
            if f >= done || !squeezed { return a + (f - done) * ahead }
            return x0 + (a - x0) * f / done
        }

        // Smooth: average into bins about 10 units wide, then a Catmull-Rom spline through the bin centres.
        let nodes = bins(p.points, count: max(12, min(90, Int((x1 - x0) / (10 * u)))))
        let lo = nodes.map(\.e).min() ?? 0, hi = nodes.map(\.e).max() ?? 0
        let span = max(hi - lo, 60)
        let top = plot.minY + style.curveTop * u
        let bottom = style.curveBottom.map { r.minY + $0 * u } ?? (plot.maxY - min(28 * u, plot.height * 0.22))
        func y(_ e: Double) -> Double { bottom - (bottom - top) * (e - lo) / span }
        let curve = spline(nodes.map { DashPoint(x($0.f), y($0.e)) }, steps: 6).map {
            DashPoint($0.x, max(plot.minY + 2 * u, min(plot.maxY - 1, $0.y)))
        }
        func onCurve(_ px: Double) -> DashPoint { DashPoint(px, curveY(curve, at: px)) }
        let stops = nodes.map { Stop(fraction: x1 > x0 ? (x($0.f) - x0) / (x1 - x0) : 0, tempC: $0.t) }

        let doneX = x(done)
        let rider = onCurve(doneX)

        // The wet stretch ahead (never behind the rider).
        var band: DashRect?
        if let wet = p.rain {
            let a = max(x(wet.lowerBound), doneX), b = x(wet.upperBound)
            if b - a >= 2 * u {
                band = DashRect(x: a, y: r.minY + style.bandTop * u, width: b - a, height: plot.maxY - r.minY - style.bandTop * u)
            }
        }

        // Pills: the top row first («Tú», the rain chip), then the temperatures on the line.
        var pills: [Pill] = []
        func clamp(_ rect: DashRect) -> DashRect {
            var q = rect
            q.x = max(r.minX, min(r.maxX - q.width, q.x))
            return q
        }
        if style.labels {
            let youW = max(32 * u, textWidth(you, false) + 20 * u)
            pills.append(Pill(kind: .you, text: you, rect: clamp(DashRect(x: rider.x - youW / 2, y: r.minY + 4 * u, width: youW,
                                                                          height: pillH * u)), anchor: nil))
        }
        if style.labels, let band, let start = p.rainStart {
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
        // The stops of the trip (the deck's chart): the later one gives way when two would touch.
        var stopMarks: [Numbered] = []
        if style.labels {
            for s in p.stops where s.fraction > done {
                let at = onCurve(x(s.fraction))
                if at.x - rider.x < 16 * u || stopMarks.contains(where: { at.x - $0.at.x < 2 * stopRadius * u }) { continue }
                stopMarks.append(Numbered(number: s.number, at: at))
            }
        }
        // The sharp curves: each stretch at least a few units long, the ones that touch as one.
        var bends: [[DashPoint]] = []
        if style.labels {
            var spans: [ClosedRange<Double>] = []
            for c in p.curves where c.upperBound > done {
                var a = max(doneX, x(max(c.lowerBound, done))), b = x(c.upperBound)
                if b - a < 5 * u { let mid = (a + b) / 2; a = max(doneX, mid - 2.5 * u); b = min(x1, mid + 2.5 * u) }
                if let last = spans.last, a - last.upperBound < 3 * u {
                    spans[spans.count - 1] = last.lowerBound ... max(last.upperBound, b)
                } else if b > a { spans.append(a ... b) }
            }
            bends = spans.map { s in [onCurve(s.lowerBound)] + curve.filter { $0.x > s.lowerBound && $0.x < s.upperBound } + [onCurve(s.upperBound)] }
        }
        // A refuel that is one of the stops has its number already.
        let fuel = p.fuel.flatMap { $0.fraction > done ? onCurve(x($0.fraction)) : nil }
            .flatMap { f in stopMarks.contains { abs($0.at.x - f.x) < 20 * u } ? nil : f }
        let flag = curve.last
        // What a temperature pill never covers: the rider, the flag at the end, the refuel mark.
        var marks = [DashRect(x: rider.x - 8 * u, y: rider.y - 8 * u, width: 16 * u, height: 16 * u)]
        if let flag {
            let px = flag.x - Style.flagInset * u, py = curveY(curve, at: px)
            marks.append(DashRect(x: px - 2 * u, y: py - (Style.flagPole + 2) * u, width: (Style.pennant + 4) * u,
                                  height: (Style.flagPole + 2) * u))
        }
        if let fuel {
            let fr = style.fuelRadius * u
            marks.append(DashRect(x: fuel.x - fr, y: fuel.y - fr, width: 2 * fr, height: 2 * fr))
        }

        for s in stopMarks {
            let sr = (stopRadius + 2) * u
            marks.append(DashRect(x: s.at.x - sr, y: s.at.y - sr, width: 2 * sr, height: 2 * sr))
        }

        // The warm pill only when it is worth telling apart from the cold one.
        var temps: [(PillKind, DashEco.Mark)] = []
        if let cold = p.cold, cold.tempC != nil, cold.fraction > done { temps.append((.cold, cold)) }
        if let warm = p.warm, let wt = warm.tempC, warm.fraction > done,
           p.cold?.tempC.map({ wt - $0 >= 2 }) ?? true { temps.append((.warm, warm)) }
        for (kind, mark) in temps {
            let anchor = onCurve(x(mark.fraction))
            let text = temperature(mark.tempC ?? 0)
            let w = max(style.tempPillMinW * u, textWidth(text, false) + style.tempPillPad * u), h = style.tempPillH * u
            let gap = style.sideGap * u, raise = style.sideRaise * u
            let options = [
                DashRect(x: anchor.x - w / 2, y: anchor.y - 12 * u - h, width: w, height: h),     // above
                DashRect(x: anchor.x + gap, y: anchor.y - raise - h / 2, width: w, height: h),     // right
                DashRect(x: anchor.x - gap - w, y: anchor.y - raise - h / 2, width: w, height: h), // left
                DashRect(x: anchor.x - w / 2, y: anchor.y + 12 * u, width: w, height: h),          // below
            ]
            let ok = options.first { o in
                o.minX >= r.minX && o.maxX <= r.maxX && o.minY >= r.minY && o.maxY <= plot.maxY
                    && !pills.contains { $0.rect.insetBy(dx: -3 * u, dy: -3 * u).intersects(o) } && !marks.contains { $0.intersects(o) }
            }
            if let ok { pills.append(Pill(kind: kind, text: text, rect: ok, anchor: anchor)) }
        }

        // Dashed altitude levels: the smallest round step that leaves one or two levels inside the line's height.
        var grid: [GridLine] = []
        let steps: [Double] = imperial ? [100, 200, 250, 500, 1_000, 2_000, 5_000].map { $0 * 0.3048 }
            : [50, 100, 200, 250, 500, 1_000, 2_000]
        for step in steps where style.labels {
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
            for s in stopMarks { if let t = p.stops.first(where: { $0.number == s.number })?.time { place(s.at.x, clock(t)) } }
            for (_, mark) in temps { if let t = mark.time { place(x(mark.fraction), clock(t)) } }
            if let f = p.fuel, f.fraction > done, let t = f.time { place(x(f.fraction), clock(t)) }
        }

        return Layout(plot: plot, curve: curve, stops: stops, doneX: doneX, rider: rider, rainBand: band, grid: grid,
                      pills: pills, fuel: fuel, tripStops: stopMarks, bends: bends, flag: flag, times: times, timesY: timesY)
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
