// SPDX-License-Identifier: AGPL-3.0-or-later
// What the road brings, on the dash (docs/spec/navigation-dash.md §17; design «DashCurva», «DashSubida», «DashBajada»,
// «DashParada»): one card at a time in the bottom-right corner, over the map. RoadAlertPicker says which and when.
//
// - Sharp curve (coral): the metres left counting down, the side and how many follow, the curve as it really is
//   (the route's own points) and a bar that empties as it comes; its stretch is coral on the map.
// - Long climb / descent (amber): how high or how far, how steep, the temperature at the top, the profile drawing
//   itself once; going down, «Frena con el motor».
// - Your stop (amber): the place, how long the plan stays, when it leaves and how far the next one is; on the map its
//   disc with what the stop is for, the road beyond it dimmed, and the trip line says when you get there.
//
// The card slides in (450 ms, small overshoot) and out (220 ms). It takes the corner: the fuel chip, the rain card and
// its chip wait under it; the refuel card and the turn near always win (RoadAlertPicker).

import Foundation

public extension DashEco {
    /// A card of the road is up (the refuel card talks over it).
    var roadTakesTheCorner: Bool {
        guard let road, road.leavingAt == nil, profile == nil else { return false }
        return fuel.map { $0.look == .chip } ?? true
    }

    struct Road: Sendable, Equatable {
        public enum Card: Sendable, Equatable {
            case curves(Curves)
            case slope(Slope)
            case stop(Stop)
        }

        public struct Curves: Sendable, Equatable {
            public var count: Int
            /// The side the first one turns to.
            public var toTheRight: Bool
            /// The road through them, the rider at the first point heading up (y grows down), any unit.
            public var shape: [DashPoint]
            /// How far the first one was when the card came up: the full bar.
            public var announcedM: Double
            /// Route vertices of the stretch (coral on the map).
            public var routePoints: ClosedRange<Int>?
            public init(count: Int, toTheRight: Bool, shape: [DashPoint], announcedM: Double, routePoints: ClosedRange<Int>? = nil) {
                self.count = count; self.toTheRight = toTheRight; self.shape = shape; self.announcedM = announcedM
                self.routePoints = routePoints
            }
        }

        public struct Slope: Sendable, Equatable {
            public var isClimb: Bool
            public var heightM: Double
            public var lengthM: Double
            public var gradePct: Double
            /// The temperature expected at the end of a climb.
            public var endTempC: Double?
            /// Altitudes at even steps from its start to a little past its end.
            public var profile: [Double]
            public init(isClimb: Bool, heightM: Double, lengthM: Double, gradePct: Double, endTempC: Double? = nil, profile: [Double]) {
                self.isClimb = isClimb; self.heightM = heightM; self.lengthM = lengthM; self.gradePct = gradePct
                self.endTempC = endTempC; self.profile = profile
            }
        }

        public struct Stop: Sendable, Equatable {
            public var place: GeoPoint
            public var name: String
            public var kind: PlanStopKind
            public var arriveAt: Date?
            /// Minutes the plan stays (nil or 0: not said).
            public var stayMin: Int?
            /// From this stop to the next one, or to the end of the trip.
            public var nextM: Double?
            public var nextIsEnd: Bool
            /// The route vertex at the stop: the road beyond is dimmed.
            public var routeIndex: Int?
            public init(place: GeoPoint, name: String, kind: PlanStopKind, arriveAt: Date? = nil, stayMin: Int? = nil,
                        nextM: Double? = nil, nextIsEnd: Bool = false, routeIndex: Int? = nil) {
                self.place = place; self.name = name; self.kind = kind; self.arriveAt = arriveAt; self.stayMin = stayMin
                self.nextM = nextM; self.nextIsEnd = nextIsEnd; self.routeIndex = routeIndex
            }
        }

        public var card: Card
        /// Metres to the curve or the stop at `at` (DashUIController's clock), closing at `speedMps`.
        public var inM: Double
        public var at: TimeInterval
        public var speedMps: Double
        /// When the card came up, and when it began to leave (DashUIController's clock).
        public var since: TimeInterval
        public var leavingAt: TimeInterval?

        public init(card: Card, inM: Double = 0, at: TimeInterval = 0, speedMps: Double = 0, since: TimeInterval,
                    leavingAt: TimeInterval? = nil) {
            self.card = card; self.inM = inM; self.at = at; self.speedMps = speedMps; self.since = since; self.leavingAt = leavingAt
        }

        public static let slideIn = 0.45
        public static let slideOut = 0.22
        public static let profileDraw = 1.6

        /// The metres left now: run forward between two fixes, never more than two seconds.
        public func metresLeft(at now: TimeInterval) -> Double {
            max(0, inM - max(0, speedMps) * min(2, max(0, now - at)))
        }

        public func isShown(at now: TimeInterval) -> Bool {
            now >= since && (leavingAt.map { now - $0 < Self.slideOut } ?? true)
        }

        func isAnimating(at now: TimeInterval) -> Bool {
            if let out = leavingAt { return now - out >= 0 && now - out < Self.slideOut }
            let t = now - since
            guard t >= 0 else { return false }
            switch card {
            case .curves: return t < Self.slideIn || (speedMps > 0.5 && inM > 0 && now - at < 2)
            case .slope: return t < Self.profileDraw + 0.1
            case .stop: return t < Self.slideIn
            }
        }

        var stopCard: Stop? { if case let .stop(s) = card, leavingAt == nil { return s } else { return nil } }
        var curveCard: Curves? { if case let .curves(c) = card, leavingAt == nil { return c } else { return nil } }
    }
}

// MARK: - Texts

public enum DashRoadText {
    public static func curveTitle(_ l: DashLanguage) -> String { l == .es ? "CURVA CERRADA" : "SHARP CURVE" }
    public static func climbTitle(_ l: DashLanguage) -> String { l == .es ? "SUBIDA LARGA" : "LONG CLIMB" }
    public static func descentTitle(_ l: DashLanguage) -> String { l == .es ? "BAJADA LARGA" : "LONG DESCENT" }
    public static func stopTitle(_ l: DashLanguage) -> String { l == .es ? "TU PARADA" : "YOUR STOP" }
    public static func engineBrake(_ l: DashLanguage) -> String { l == .es ? "Frena con el motor" : "Use engine braking" }

    /// «A la izquierda, y una más» / «y 4 más».
    public static func curve(toTheRight: Bool, count: Int, _ l: DashLanguage) -> String {
        let side = l == .es ? (toTheRight ? "A la derecha" : "A la izquierda") : (toTheRight ? "To the right" : "To the left")
        guard count > 1 else { return side }
        let more = count - 1
        return l == .es ? "\(side), y \(more == 1 ? "una" : "\(more)") más" : "\(side), \(more == 1 ? "one" : "\(more)") more"
    }

    public static func inDistance(_ d: String, _ l: DashLanguage) -> String { l == .es ? "en \(d)" : "in \(d)" }
    public static func atTheTop(_ t: String, _ l: DashLanguage) -> String { l == .es ? "arriba \(t)" : "\(t) at the top" }
    public static func drops(_ d: String, _ l: DashLanguage) -> String { l == .es ? "baja \(d)" : "drops \(d)" }
    public static func average(_ pct: Int, _ l: DashLanguage) -> String { l == .es ? "al \(pct) % de media" : "\(pct)% average" }

    public static func stay(_ l: DashLanguage) -> String { l == .es ? "te quedas" : "to stay" }
    public static func leave(_ l: DashLanguage) -> String { l == .es ? "sales" : "you leave" }
    public static func arrive(_ l: DashLanguage) -> String { l == .es ? "llegas" : "you arrive" }
    public static func next(isEnd: Bool, _ l: DashLanguage) -> String {
        l == .es ? (isEnd ? "hasta el final" : "la siguiente") : (isEnd ? "to the end" : "to the next")
    }

    /// Metres that count down: in tens (feet in fifties); kilometres from 1,000 m.
    public static func countdown(_ m: Double, imperial: Bool, _ l: DashLanguage) -> (value: String, unit: String) {
        if imperial {
            let ft = m * 3.28084
            if ft < 1_000 { return ("\(Int((ft / 50).rounded()) * 50)", "ft") }
        } else if m < 1_000 {
            return ("\(Int((m / 10).rounded()) * 10)", "m")
        }
        return split(DashEcoFormat.distance(m, imperial: imperial, language: l))
    }

    /// A height in tens of metres (feet in fifties).
    public static func height(_ m: Double, imperial: Bool, _ l: DashLanguage) -> (value: String, unit: String) {
        imperial ? (DashEcoFormat.grouped(Int((m * 3.28084 / 50).rounded()) * 50, l), "ft")
            : (DashEcoFormat.grouped(Int((m / 10).rounded()) * 10, l), "m")
    }

    static func split(_ s: String) -> (value: String, unit: String) {
        guard let k = s.lastIndex(of: " ") else { return (s, "") }
        return (String(s[..<k]), String(s[s.index(after: k)...]))
    }

    /// «30 min», «1 h», «1 h 30».
    public static func duration(_ minutes: Int) -> String {
        let m = max(0, minutes)
        guard m >= 60 else { return "\(m) min" }
        return m % 60 == 0 ? "\(m / 60) h" : "\(m / 60) h \(m % 60)"
    }
}

// MARK: - Drawing

extension DashEcoDraw {
    static let curveInk = DashColor(rgb: 0xFF6A62)
    static let curveLabel = DashColor(rgb: 0xFF8A83)
    static let curveTrack = DashColor(rgb: 0x24100F)
    static let coldText = DashColor(rgb: 0x8FCBFF)
    static let bodyText = DashColor(rgb: 0xC9CED6)
    /// The road beyond the stop being reached.
    public static let routeBeyondStop = DashColor(rgb: 0x6A5A34)
    static let chevronInk = DashColor(rgb: 0x0A0C0F)

    /// The card at the map's bottom-right corner. `room`: the height free above its bottom edge (a card that would
    /// cover the top chrome leaves its drawing out).
    static func road(_ r: DashEco.Road, model: DashModel, c: DashLayoutContext, right rawRight: Double, avoid: [DashRect], topY: Double,
                     now: TimeInterval) -> [DashDrawCommand] {
        guard r.isShown(at: now) else { return [] }
        let L = model.language, imperial = model.preferences.units == .imperial
        let right = min(rawRight, c.safe.maxX - c.dp(14))
        let w = min(c.dp(330), right - c.safe.minX - c.dp(10))
        guard w >= c.dp(240) else { return [] }
        let bottom = min(cardBottom(right - w, right, avoid: avoid, c: c), c.safe.maxY - c.dp(14))
        let padX = c.dp(18), padT = c.dp(14), padB = c.dp(15)

        // In: slides from the right with a small overshoot; out: back the same way, quicker.
        let t = now - r.since
        var slide = t < DashEco.Road.slideIn ? 1 - easeBack(t / DashEco.Road.slideIn) : 0
        var alpha = min(1, max(0, t / (DashEco.Road.slideIn * 0.5)))
        if let out = r.leavingAt {
            let k = min(1, max(0, (now - out) / DashEco.Road.slideOut))
            slide = k
            alpha = 1 - k
        }
        let dx = slide * c.dp(40)

        let kicker = c.font(12, .bold), big = c.font(44, .bold, digits: true), unit = c.font(20, .bold)
        let kickerH = c.lineHeight(kicker), bigH = c.dp(44)
        func ink(_ color: DashColor) -> DashColor { color.withAlpha(color.alpha * alpha) }

        var body: [DashDrawCommand] = []
        var height = 0.0
        let edge: DashColor
        /// Everything is laid out from the card's top left corner, moved into place at the end.
        func label(_ s: String, _ color: DashColor) {
            body.append(.text(s, DashRect(x: padX, y: padT, width: w - 2 * padX, height: kickerH),
                              DashTextStyle(font: kicker, color: ink(color), letterSpacingEm: 0.1)))
        }
        /// The big number with its unit on one baseline; returns its right edge.
        @discardableResult
        func number(_ n: (value: String, unit: String), y: Double) -> Double {
            let lh = c.lineHeight(big), uh = c.lineHeight(unit)
            let nw = c.width(n.value, big), uw = c.width(n.unit, unit)
            let top = y + (bigH - lh) / 2
            body.append(.text(n.value, DashRect(x: padX, y: top, width: nw + c.dp(2), height: lh), DashTextStyle(font: big, color: ink(text))))
            body.append(.text(n.unit, DashRect(x: padX + nw + c.dp(5), y: top + lh - uh - (lh - uh) * 0.18, width: uw + c.dp(2), height: uh),
                              DashTextStyle(font: unit, color: ink(text))))
            return padX + nw + c.dp(5) + uw
        }

        switch r.card {
        case let .curves(cv):
            edge = curveInk
            label(DashRoadText.curveTitle(L), curveLabel)
            let left = r.metresLeft(at: now)
            let numberY = padT + kickerH + c.dp(9)
            number(DashRoadText.countdown(left, imperial: imperial, L), y: numberY)
            let side = c.font(16, .bold)
            let drawing = DashRect(x: w - padX - c.dp(92), y: padT + c.dp(1), width: c.dp(92), height: c.dp(84))
            let sideY = numberY + bigH + c.dp(8)
            body.append(.text(DashRoadText.curve(toTheRight: cv.toTheRight, count: cv.count, L),
                              DashRect(x: padX, y: sideY, width: drawing.minX - padX, height: c.lineHeight(side)),
                              DashTextStyle(font: side, color: ink(bodyText))))
            body += curveShape(cv.shape, in: drawing, c: c, ink: ink)
            let barY = max(sideY + c.lineHeight(side), drawing.maxY) + c.dp(11)
            let track = DashRect(x: padX, y: barY, width: w - 2 * padX, height: c.dp(5))
            body.append(.fill(DashPath.roundedRect(track, radius: track.height / 2), ink(curveTrack), .nonZero))
            let k = min(1, max(0, left / max(cv.announcedM, 1)))
            if k > 0.005 {
                body.append(.fill(DashPath.roundedRect(DashRect(x: track.minX, y: track.minY, width: max(track.height, track.width * k), height: track.height),
                                                       radius: track.height / 2), ink(curveInk), .nonZero))
            }
            height = track.maxY + padB
        case let .slope(s):
            edge = amber
            label(s.isClimb ? DashRoadText.climbTitle(L) : DashRoadText.descentTitle(L), amber)
            let numberY = padT + kickerH + c.dp(8)
            let far = DashEcoFormat.distance(s.lengthM, imperial: imperial, language: L)
            let high = DashRoadText.height(s.heightM, imperial: imperial, L)
            let used = number(s.isClimb ? high : DashRoadText.split(far), y: numberY)
            var side: [(String, DashColor)] = []
            if s.isClimb {
                side.append((DashRoadText.inDistance(far, L), bodyText))
                if let temp = s.endTempC {
                    side.append((DashRoadText.atTheTop(DashEcoFormat.temperature(temp, imperial: imperial), L), coldText))
                } else {
                    side.append((DashRoadText.average(Int(s.gradePct.rounded()), L), bodyText))
                }
            } else {
                side.append((DashRoadText.drops("\(high.value) \(high.unit)", L), bodyText))
                side.append((DashRoadText.average(Int(s.gradePct.rounded()), L), bodyText))
            }
            let sideFont = c.font(17, .bold), lineH = c.dp(24.6)
            for (i, line) in side.enumerated() {
                body.append(.text(line.0, DashRect(x: used + c.dp(8), y: padT + c.dp(1) + Double(i) * lineH, width: w - padX - used - c.dp(8), height: c.lineHeight(sideFont)),
                                  DashTextStyle(font: sideFont, color: ink(line.1), alignment: .right)))
            }
            var y = max(numberY + bigH, padT + 2 * lineH)
            let brake = s.isClimb ? 0 : c.dp(8) + c.lineHeight(c.font(15, .bold))
            let chart = DashRect(x: padX, y: y + c.dp(10), width: w - 2 * padX, height: c.dp(70))
            // On a low canvas the drawing goes first, the words stay.
            if s.profile.count >= 2, bottom - (chart.maxY + brake + padB) >= topY + c.dp(6) {
                body += slopeProfile(s.profile, in: chart, drawn: ease((now - r.since) / DashEco.Road.profileDraw), c: c, ink: ink)
                y = chart.maxY
            }
            if !s.isClimb {
                let f = c.font(15, .bold)
                body.append(.text(DashRoadText.engineBrake(L), DashRect(x: padX, y: y + c.dp(8), width: w - 2 * padX, height: c.lineHeight(f)),
                                  DashTextStyle(font: f, color: ink(amber))))
                y += brake
            }
            height = y + padB
        case let .stop(s):
            edge = amber
            label(DashRoadText.stopTitle(L), amber)
            let title = c.font(25, .bold)
            let titleY = padT + kickerH + c.dp(6)
            body.append(.text(c.truncate(s.name, w - 2 * padX, title), DashRect(x: padX, y: titleY, width: w - 2 * padX, height: c.lineHeight(title)),
                              DashTextStyle(font: title, color: ink(text))))
            var columns: [(String, String)] = []
            if let stay = s.stayMin, stay > 0 {
                columns.append((DashRoadText.duration(stay), DashRoadText.stay(L)))
                if let at = s.arriveAt {
                    columns.append((DashEcoFormat.clock(at.addingTimeInterval(Double(stay) * 60), timeZone: model.timeZone), DashRoadText.leave(L)))
                }
            } else if let at = s.arriveAt {
                columns.append((DashEcoFormat.clock(at, timeZone: model.timeZone), DashRoadText.arrive(L)))
            }
            if let m = s.nextM {
                columns.append((DashEcoFormat.distance(m, imperial: imperial, language: L), DashRoadText.next(isEnd: s.nextIsEnd, L)))
            }
            let value = c.font(23, .bold, digits: true), caption = c.font(14, .bold)
            let valueY = titleY + c.lineHeight(title) + c.dp(8)
            let captionY = valueY + c.lineHeight(value)
            let widths = columns.map { max(c.width($0.0, value), c.width($0.1, caption)) + c.dp(1) }
            let room = w - 2 * padX - widths.reduce(0, +)
            let gap = columns.count > 1 ? min(c.dp(26), max(c.dp(8), room / Double(columns.count - 1))) : 0
            var x = padX
            for (i, col) in columns.enumerated() where x + widths[i] <= w - c.dp(8) {
                body.append(.text(col.0, DashRect(x: x, y: valueY, width: widths[i], height: c.lineHeight(value)), DashTextStyle(font: value, color: ink(text))))
                body.append(.text(col.1, DashRect(x: x, y: captionY, width: widths[i], height: c.lineHeight(caption)),
                                  DashTextStyle(font: caption, color: ink(textMuted))))
                x += widths[i] + gap
            }
            height = (columns.isEmpty ? titleY + c.lineHeight(title) : captionY + c.lineHeight(caption)) + padB - c.dp(2)
        }

        let frame = DashRect(x: right - w, y: bottom - height, width: w, height: height)
        guard frame.minY > c.safe.minY else { return [] }
        let box = DashRect(x: 0, y: 0, width: w, height: height)
        return [.save, .transform(.translation(frame.minX + dx, frame.minY)),
                .fill(DashPath.roundedRect(box, radius: c.dp(22)), DashColor(rgb: 0x000000, alpha: 0.96 * alpha), .nonZero),
                .stroke(DashPath.roundedRect(box.insetBy(dx: c.dp(0.75), dy: c.dp(0.75)), radius: c.dp(21.25)),
                        DashStroke(width: c.dp(1.5), color: edge.withAlpha(0.8 * alpha)))]
            + body + [.restore]
    }

    /// The road through the curves, fitted in `box`, the rider (white dot) at its start.
    static func curveShape(_ shape: [DashPoint], in box: DashRect, c: DashLayoutContext, ink: (DashColor) -> DashColor) -> [DashDrawCommand] {
        let points = fit(shape, in: box.insetBy(dx: c.dp(8), dy: c.dp(8)))
        guard points.count >= 2, let start = points.first else { return [] }
        return [.stroke(DashPath.polyline(points), DashStroke(width: c.dp(9), color: ink(curveInk), cap: .round, join: .round)),
                .fill(DashPath.circle(center: start, radius: c.dp(8.25)), ink(.black), .nonZero),
                .fill(DashPath.circle(center: start, radius: c.dp(5.75)), ink(text), .nonZero)]
    }

    /// `points` scaled evenly to fill `box`, centred.
    static func fit(_ points: [DashPoint], in box: DashRect) -> [DashPoint] {
        let ok = points.filter { $0.x.isFinite && $0.y.isFinite }
        guard ok.count >= 2, let x0 = ok.map(\.x).min(), let x1 = ok.map(\.x).max(), let y0 = ok.map(\.y).min(), let y1 = ok.map(\.y).max(),
              x1 - x0 > 0 || y1 - y0 > 0 else { return [] }
        let k = min(x1 > x0 ? box.width / (x1 - x0) : .infinity, y1 > y0 ? box.height / (y1 - y0) : .infinity)
        return ok.map { DashPoint(box.midX + ($0.x - (x0 + x1) / 2) * k, box.midY + ($0.y - (y0 + y1) / 2) * k) }
    }

    /// The slope's altitudes as a line over a faint fill, drawn up to `drawn` (0…1), the rider at its start.
    static func slopeProfile(_ heights: [Double], in box: DashRect, drawn: Double, c: DashLayoutContext, ink: (DashColor) -> DashColor) -> [DashDrawCommand] {
        guard heights.count >= 2, let lo = heights.min(), let hi = heights.max(), hi > lo else { return [] }
        let r = c.dp(7)
        let x0 = box.minX + r, x1 = box.maxX - c.dp(2), y0 = box.maxY - c.dp(9), y1 = box.minY + c.dp(8)
        let pts = heights.enumerated().map { i, h in
            DashPoint(x0 + (x1 - x0) * Double(i) / Double(heights.count - 1), y0 + (y1 - y0) * (h - lo) / (hi - lo))
        }
        var line = [pts[0]]
        let end = max(0, min(1, drawn)) * Double(pts.count - 1)
        for i in 1 ..< pts.count {
            if Double(i) <= end { line.append(pts[i]); continue }
            let k = end - Double(i - 1)
            if k > 0 { line.append(DashPoint(pts[i - 1].x + (pts[i].x - pts[i - 1].x) * k, pts[i - 1].y + (pts[i].y - pts[i - 1].y) * k)) }
            break
        }
        var out: [DashDrawCommand] = []
        if line.count >= 2, let last = line.last {
            out.append(.fill(DashPath.polyline([DashPoint(pts[0].x, box.maxY)] + line + [DashPoint(last.x, box.maxY)], closed: true),
                             ink(amber.withAlpha(0.14)), .nonZero))
            out.append(.stroke(DashPath.polyline(line), DashStroke(width: c.dp(4), color: ink(amber), cap: .round, join: .round)))
        }
        out.append(.fill(DashPath.circle(center: pts[0], radius: c.dp(8.25)), ink(.black), .nonZero))
        out.append(.fill(DashPath.circle(center: pts[0], radius: c.dp(5.75)), ink(text), .nonZero))
        return out
    }

    // MARK: On the map

    /// Dark arrowheads along the coral stretch, in the direction of travel (map-local points).
    static func chevrons(_ line: [DashPoint], c: DashLayoutContext) -> [DashDrawCommand] {
        guard line.count >= 2 else { return [] }
        let step = c.dp(48)
        var out: [DashDrawCommand] = []
        var next = step * 0.6, walked = 0.0
        for (a, b) in zip(line, line.dropFirst()) {
            let d = hypot(b.x - a.x, b.y - a.y)
            guard d > 0, d.isFinite else { continue }
            while next <= walked + d, out.count < 12 {
                let k = (next - walked) / d, dx = (b.x - a.x) / d, dy = (b.y - a.y) / d
                let p = DashPoint(a.x + (b.x - a.x) * k, a.y + (b.y - a.y) * k)
                func at(_ along: Double, _ across: Double) -> DashPoint {
                    DashPoint(p.x + dx * c.dp(along) - dy * c.dp(across), p.y + dy * c.dp(along) + dx * c.dp(across))
                }
                out.append(.stroke(DashPath.polyline([at(-4, 6), at(3.5, 0), at(-4, -6)]),
                                   DashStroke(width: c.dp(3.6), color: chevronInk, cap: .round, join: .round)))
                next += step
            }
            walked += d
        }
        return out
    }

    /// The stop being reached: a black disc with an amber ring and what the stop is for.
    static func stopDisc(at p: DashPoint, kind: PlanStopKind, c: DashLayoutContext) -> [DashDrawCommand] {
        let r = c.dp(24)
        var out: [DashDrawCommand] = [
            .fill(DashPath.circle(center: p, radius: r + c.dp(2)), amber, .nonZero),
            .fill(DashPath.circle(center: p, radius: r - c.dp(2)), .black, .nonZero),
        ]
        if kind == .fuel {
            let s = c.dp(24)
            return out + pumpIcon(DashRect(x: p.x - s * 0.44, y: p.y - s / 2, width: s * 0.9, height: s), color: amber, window: .black)
        }
        let k = c.dp(27) / 24
        out += [.save, .transform(DashTransform.scale(k, k).concatenating(.translation(p.x - 12 * k, p.y - 12 * k)))]
        out += (stopIcons[kind] ?? stopIcons[.other] ?? []).map {
            .stroke($0, DashStroke(width: 2.3, color: amber, cap: .round, join: .round))
        }
        return out + [.restore]
    }

    /// 24×24, stroked: fork and knife, camera, cup, moon, flag (own simple geometry).
    static let stopIcons: [PlanStopKind: [DashPath]] = {
        func p(_ s: String...) -> [DashPath] { s.compactMap { try? DashPath(svg: $0) } }
        return [
            .food: p("M7 3v7M4.5 3v4.5a2.5 2.5 0 0 0 5 0V3M7 10v11M17 21v-7M17 14c-2 0-3-2-3-5s1.5-6 3-6z"),
            .photo: p("M4 8.5h3.2L9 6h6l1.8 2.5H20a1 1 0 0 1 1 1V18a1 1 0 0 1-1 1H4a1 1 0 0 1-1-1V9.5a1 1 0 0 1 1-1z",
                      "M15.2 13.4a3.2 3.2 0 1 1-6.4 0a3.2 3.2 0 1 1 6.4 0z"),
            .rest: p("M5 9.5h11v5a4 4 0 0 1-4 4H9a4 4 0 0 1-4-4z", "M16 11h1.5a2 2 0 0 1 0 4H16", "M8.5 3.5v2.5M12.5 3.5v2.5"),
            .sleep: p("M19.5 14.5A8 8 0 0 1 9.5 4.5a8 8 0 1 0 10 10z"),
            .other: p("M6 21V4M6 4.5h11l-2.5 4 2.5 4H6"),
        ]
    }()
}
