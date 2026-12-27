// SPDX-License-Identifier: AGPL-3.0-or-later
// The deck ⇄ dash ecosystem on the dash (docs/spec/deck.md §«Ecosistema»): what the phone on the handlebar adds to the
// bike's screen, drawn over the scene every frame (DashUIController.overlays) so its few short animations need no
// scene rebuild. Nothing here is interactive and nothing moves for ever: a still dash encodes nothing new.
//
// - The thread: a thin amber line along the bottom edge while the deck is up; a deck command sweeps a bright spark
//   along it (260 ms) that lands at the end (320 ms, a small overshoot) — the rider sees the tap arrive.
// - «Giro cerca»: from 300 m the turn card beats (an amber ring, the thread with it) in step with the deck's edge,
//   faster as the turn comes (1 s, 0.6 s under 150 m, 0.35 s under 60 m); taking it sweeps the card once (450 ms).
// - «Apagas y enciendes»: when the trip resumes the route ahead draws itself again from the rider (900 ms, 18 steps:
//   DashSceneBuilder, DashUIController.redrawFrame).
// - What the road brings (DashRoadCard): a sharp curve, a long climb or descent, the stop coming up.
// - Rain ahead: a blue card slides in (360 ms, small overshoot) for 12 s, then folds into a chip with the distance;
//   the wet stretch of the route is drawn blue on the map (DashSceneBuilder.drawMap).
// - A song changed from the deck: a card unfolds from its top edge (380 ms) with a ring flash, in the cover's colour
//   when the app has measured it, stays 4 s, fades.
// - The profile (asked from the deck): altitude, temperature now and the cold ahead in big numbers over a strip of the
//   route's profile coloured by the temperature the rider meets there.
// Texts are EN / ES like DashStrings; units follow the map preferences.

import Foundation

/// What the ecosystem adds to the dash (nil in `DashModel.eco` = nothing, the dash of build 8).
public struct DashEco: Sendable, Equatable {
    /// The deck is up: draw the thread.
    public var deckLinked: Bool
    /// Last deck command (DashUIController's clock).
    public var pulseAt: TimeInterval?
    /// A song changed from the deck (DashUIController's clock): the song card.
    public var songCardAt: TimeInterval?
    public var rain: Rain?
    /// The profile view, asked from the deck.
    public var profile: Profile?
    /// «Giro cerca»: metres to the next turn when within `turnNearM` — the turn card and the thread beat, faster
    /// as it comes (the deck's edge beats with them).
    public var turnInM: Double?
    /// The rider took the turn (DashUIController's clock): a sweep over the turn card, then quiet.
    public var turnPassedAt: TimeInterval?
    /// «Apagas y enciendes»: the trip resumed after the bike was off (DashUIController's clock): the route ahead
    /// draws itself again from the rider in `redrawDuration`.
    public var resumedAt: TimeInterval?
    /// «Canción nueva»: the new cover's colour (0xRRGGBB) — the song card takes it.
    public var songTint: UInt32?

    /// The refuel flow (RefuelFlowText.dashCue): a chip, a card or a toast over the map's bottom-right corner.
    public var fuel: Fuel?
    /// What the road brings (DashRoadCard): a sharp curve, a long climb or descent, the stop coming up.
    public var road: Road?

    public init(deckLinked: Bool = false, pulseAt: TimeInterval? = nil, songCardAt: TimeInterval? = nil, rain: Rain? = nil,
                profile: Profile? = nil, turnInM: Double? = nil, turnPassedAt: TimeInterval? = nil,
                resumedAt: TimeInterval? = nil, songTint: UInt32? = nil, fuel: Fuel? = nil, road: Road? = nil) {
        self.deckLinked = deckLinked; self.pulseAt = pulseAt; self.songCardAt = songCardAt; self.rain = rain
        self.profile = profile; self.turnInM = turnInM; self.turnPassedAt = turnPassedAt; self.resumedAt = resumedAt
        self.songTint = songTint; self.fuel = fuel; self.road = road
    }

    /// The refuel flow on the dash (design «Flujo de tanqueo»): a border = a suggestion, filled = the rider's stop,
    /// coral = urgent, mint = done.
    public struct Fuel: Sendable, Equatable {
        public enum Look: Sendable, Equatable { case chip, card, toast }
        public enum Tone: Sendable, Equatable { case suggest, stop, urgent, ok, muted }
        public var look: Look
        public var tone: Tone
        /// The chip is filled (the accepted stop).
        public var filled: Bool
        /// The chip's first word ("Parada", "Siguiente").
        public var prefix: String?
        /// The card's small capitals line.
        public var kicker: String?
        public var title: String
        public var meta: String?
        public var distance: String?
        /// When this look started (DashUIController's clock): the slide-in.
        public var since: TimeInterval
        /// The station on the map: a pump marker there, or at the map's edge pointing to it when off screen.
        public var station: GeoPoint?

        public init(look: Look, tone: Tone, filled: Bool = false, prefix: String? = nil, kicker: String? = nil,
                    title: String, meta: String? = nil, distance: String? = nil, since: TimeInterval,
                    station: GeoPoint? = nil) {
            self.look = look; self.tone = tone; self.filled = filled; self.prefix = prefix; self.kicker = kicker
            self.title = title; self.meta = meta; self.distance = distance; self.since = since; self.station = station
        }
    }

    public struct Rain: Sendable, Equatable {
        /// Metres to the wet stretch (0 = raining here).
        public var inM: Double
        public var start: Date
        public var durationMin: Int
        public var intensity: RouteSkyRain.Intensity
        /// The temperature after the rain when it is the coldest ahead (the «luego 7° en el alto» part).
        public var coldAfterC: Double?
        /// Route vertices of the wet stretch (drawn blue on the map).
        public var routePoints: ClosedRange<Int>?
        /// When the card appeared (DashUIController's clock); 12 s later it folds into a chip. nil: it waits for its
        /// turn (RoadAlertPicker), only the map shows the wet stretch.
        public var cardSince: TimeInterval?

        public init(inM: Double, start: Date, durationMin: Int, intensity: RouteSkyRain.Intensity, coldAfterC: Double? = nil,
                    routePoints: ClosedRange<Int>? = nil, cardSince: TimeInterval?) {
            self.inM = inM; self.start = start; self.durationMin = durationMin; self.intensity = intensity
            self.coldAfterC = coldAfterC; self.routePoints = routePoints; self.cardSince = cardSince
        }
    }

    public struct Profile: Sendable, Equatable {
        public var altitudeM: Double?
        public var tempNowC: Double?
        public var coldC: Double?
        public var coldInMin: Int?
        /// 0…1 along the route.
        public var points: [ProfilePoint]
        public var doneFraction: Double
        /// The wet stretch ahead (fractions of the route) and when it starts.
        public var rain: ClosedRange<Double>?
        public var rainStart: Date?
        /// The coldest and the warmest points ahead, and the refuel pick (RouteProfileChart's pills and ring).
        public var cold: Mark?
        public var warm: Mark?
        public var fuel: Mark?
        /// Now and the arrival: the chart's time axis.
        public var now: Date?
        public var arrival: Date?
        /// The weather here (WMO code) and whether it rains here now.
        public var codeNow: Int?
        public var rainingNow: Bool
        /// The highest point ahead when the road climbs noticeably («sube a 3.120 m»).
        public var climbsToM: Double?
        /// The stops ahead with their number in the trip, and the sharp curves worth telling (fractions of the route).
        public var stops: [StopMark]
        public var curves: [ClosedRange<Double>]

        public init(altitudeM: Double?, tempNowC: Double?, coldC: Double?, coldInMin: Int?, points: [ProfilePoint],
                    doneFraction: Double, rain: ClosedRange<Double>? = nil, rainStart: Date? = nil, cold: Mark? = nil,
                    warm: Mark? = nil, fuel: Mark? = nil, now: Date? = nil, arrival: Date? = nil, codeNow: Int? = nil,
                    rainingNow: Bool = false, climbsToM: Double? = nil, stops: [StopMark] = [], curves: [ClosedRange<Double>] = []) {
            self.altitudeM = altitudeM; self.tempNowC = tempNowC; self.coldC = coldC; self.coldInMin = coldInMin
            self.points = points; self.doneFraction = doneFraction
            self.rain = rain; self.rainStart = rainStart; self.cold = cold; self.warm = warm; self.fuel = fuel
            self.now = now; self.arrival = arrival; self.codeNow = codeNow; self.rainingNow = rainingNow
            self.climbsToM = climbsToM; self.stops = stops; self.curves = curves
        }
    }

    /// A stop of the trip on the profile.
    public struct StopMark: Sendable, Equatable {
        public var number: Int
        public var fraction: Double
        public var time: Date?
        public init(number: Int, fraction: Double, time: Date? = nil) {
            self.number = number; self.fraction = fraction; self.time = time
        }
    }

    /// A point of interest on the profile.
    public struct Mark: Sendable, Equatable {
        public var fraction: Double
        public var tempC: Double?
        public var elevationM: Double?
        public var time: Date?
        public init(fraction: Double, tempC: Double? = nil, elevationM: Double? = nil, time: Date? = nil) {
            self.fraction = fraction; self.tempC = tempC; self.elevationM = elevationM; self.time = time
        }
    }

    public struct ProfilePoint: Sendable, Equatable {
        public var fraction: Double
        public var elevationM: Double
        public var tempC: Double?
        public var wet: Bool
        public init(fraction: Double, elevationM: Double, tempC: Double?, wet: Bool) {
            self.fraction = fraction; self.elevationM = elevationM; self.tempC = tempC; self.wet = wet
        }
    }

    /// «El toque viaja»: the spark crosses the thread in 260 ms and lands in 320 ms.
    public static let sparkTravel = 0.26
    public static let sparkLand = 0.32
    public static let pulseDuration = sparkTravel + sparkLand
    /// «Giro cerca» starts this far from the turn; the sweep after it lasts `turnSweepDuration`.
    public static let turnNearM = 300.0
    public static let turnSweepDuration = 0.45
    /// «Apagas y enciendes»: the route ahead draws itself again in 900 ms.
    public static let redrawDuration = 0.9

    /// The turn card's beat: one beat a second from 300 m, 0.6 s under 150 m, 0.35 s under 60 m.
    public static func turnBeatPeriod(_ m: Double) -> Double { m < 60 ? 0.35 : m < 150 ? 0.6 : 1.0 }

    /// The beat's strength at `t` (0…1), the same on the deck's edge and the dash's turn card (one clock): up over
    /// half the period, down over the other half (design «Movimiento» 03).
    public static func turnBeat(inM m: Double, at t: TimeInterval) -> Double {
        let period = turnBeatPeriod(m)
        let k = (t / period - (t / period).rounded(.down))
        return k < 0.5 ? k / 0.5 : (1 - k) / 0.5
    }
    public static let songCardDuration = 4.0
    public static let rainCardDuration = 12.0
}

// MARK: - Texts and numbers

public enum DashEcoText: String, Sendable, CaseIterable {
    case rainAhead, rainHere, rainLight, rainModerate, rainHeavy, then, atTheTop, altitude, now, coldAhead, coldIn
    case fromDeck

    public func text(_ l: DashLanguage) -> String {
        switch (self, l) {
        case (.rainAhead, .en): return "RAIN AHEAD"
        case (.rainAhead, .es): return "LLUVIA ADELANTE"
        case (.rainHere, .en): return "RAINING HERE"
        case (.rainHere, .es): return "LLUEVE AQUÍ"
        case (.rainLight, .en): return "Light rain"
        case (.rainLight, .es): return "Lluvia ligera"
        case (.rainModerate, .en): return "Rain"
        case (.rainModerate, .es): return "Lluvia"
        case (.rainHeavy, .en): return "Heavy rain"
        case (.rainHeavy, .es): return "Lluvia fuerte"
        case (.then, .en): return "then"
        case (.then, .es): return "luego"
        case (.atTheTop, .en): return "at the top"
        case (.atTheTop, .es): return "en el alto"
        case (.altitude, .en): return "ALTITUDE"
        case (.altitude, .es): return "ALTITUD"
        case (.now, .en): return "NOW"
        case (.now, .es): return "AHORA"
        case (.coldAhead, .en): return "COLD AHEAD"
        case (.coldAhead, .es): return "FRÍO ADELANTE"
        case (.coldIn, .en): return "COLD IN %d MIN"
        case (.coldIn, .es): return "FRÍO EN %d MIN"
        case (.fromDeck, .en): return "FROM THE DECK"
        case (.fromDeck, .es): return "DESDE EL DECK"
        }
    }
}

public enum DashEcoFormat {
    /// "2.640" (ES) / "2,640" (EN); feet when imperial.
    public static func altitude(_ m: Double, imperial: Bool, language: DashLanguage) -> (value: String, unit: String) {
        let v = imperial ? m * 3.28084 : m
        return (grouped(Int(v.rounded()), language), imperial ? "ft" : "m")
    }

    public static func temperature(_ c: Double, imperial: Bool) -> String {
        let v = imperial ? c * 9 / 5 + 32 : c
        return "\(Int(v.rounded()))°"
    }

    /// "8 km" / "0,4 km" (ES) / "5 mi".
    public static func distance(_ m: Double, imperial: Bool, language: DashLanguage) -> String {
        let v = imperial ? m / 1609.344 : m / 1000
        let unit = imperial ? "mi" : "km"
        if v < 9.95 {
            let t = (v * 10).rounded() / 10
            let s = t == t.rounded() ? "\(Int(t))" : String(format: "%.1f", t)
            return "\(language == .es ? s.replacingOccurrences(of: ".", with: ",") : s) \(unit)"
        }
        return "\(grouped(Int(v.rounded()), language)) \(unit)"
    }

    public static func clock(_ d: Date, timeZone: TimeZone) -> String {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        let c = cal.dateComponents([.hour, .minute], from: d)
        return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
    }

    static func grouped(_ n: Int, _ l: DashLanguage) -> String {
        let s = String(abs(n))
        guard s.count > 3 else { return n < 0 ? "-" + s : s }
        var out = ""
        for (i, ch) in s.reversed().enumerated() {
            if i > 0, i % 3 == 0 { out.append(l == .es ? "." : ",") }
            out.append(ch)
        }
        return (n < 0 ? "-" : "") + String(out.reversed())
    }

    /// Cold blue (≤ 4 °C) → mint (14 °C) → warm orange (≥ 26 °C): the deck's gradient, as one colour.
    public static func temperatureColor(_ c: Double?) -> DashColor {
        guard let c, c.isFinite else { return DashEcoDraw.textMuted }
        let stops: [(Double, UInt32)] = [(4, 0x5FB8FF), (10, 0x8ED0EE), (14, 0xA3D6DF), (20, 0xFFD36B), (26, 0xFF8A3D)]
        if c <= stops[0].0 { return DashColor(rgb: stops[0].1) }
        for (a, b) in zip(stops, stops.dropFirst()) where c <= b.0 {
            let t = (c - a.0) / (b.0 - a.0)
            return mix(a.1, b.1, t)
        }
        return DashColor(rgb: stops[stops.count - 1].1)
    }

    static func mix(_ a: UInt32, _ b: UInt32, _ t: Double) -> DashColor {
        func ch(_ v: UInt32, _ s: UInt32) -> Double { Double((v >> s) & 0xFF) }
        func m(_ s: UInt32) -> UInt32 { UInt32((ch(a, s) + (ch(b, s) - ch(a, s)) * t).rounded()) }
        return DashColor(rgb: (m(16) << 16) | (m(8) << 8) | m(0))
    }
}

// MARK: - Drawing

public enum DashEcoDraw {
    static let amber = DashColor(rgb: 0xFFB627)
    static let amberSoft = DashColor(rgb: 0xFFE2A3)
    static let rainBlue = DashColor(rgb: 0x3E8EF7)
    static let rainText = DashColor(rgb: 0x8FC2FF)
    static let text = DashColor(rgb: 0xF4F1EA)
    static let textMuted = DashColor(rgb: 0x8A919C)
    static let cardFill = DashColor(rgb: 0x000000, alpha: 0.92)
    static let coral = DashColor(rgb: 0xFF5F57)
    static let mint = DashColor(rgb: 0x5CD69B)

    /// Rain on the map: light drops along the wet stretch, over the blue route.
    public static let routeRain = DashColor(rgb: 0xCFE8FF)
    public static let routeRainWidth = 4.5
    /// A dot every 9 dp (round caps make the 0.5-dp dashes round drops).
    public static let routeRainDash: [Double] = [0.5, 9]

    static func ease(_ t: Double) -> Double { let u = max(0, min(1, t)); return 1 - pow(1 - u, 3) }
    /// Ease-out with a small overshoot (the slide-in).
    static func easeBack(_ t: Double) -> Double {
        let u = max(0, min(1, t)), s = 1.4
        return 1 + (s + 1) * pow(u - 1, 3) + s * pow(u - 1, 2)
    }

    /// One of the short animations runs at `now` (the spark, the card slide, the song card's unfold and fade).
    public static func isAnimating(_ eco: DashEco, now: TimeInterval) -> Bool {
        if let t = eco.pulseAt.map({ now - $0 }), t >= 0, t < DashEco.pulseDuration { return true }
        if eco.deckLinked, eco.turnInM != nil { return true }
        if let t = eco.turnPassedAt.map({ now - $0 }), t >= 0, t < DashEco.turnSweepDuration { return true }
        if let t = eco.resumedAt.map({ now - $0 }), t >= 0, t < DashEco.redrawDuration { return true }
        if let t = eco.songCardAt.map({ now - $0 }), t >= 0, t < DashEco.songCardDuration { return true }
        if let f = eco.fuel, now - f.since >= 0, now - f.since < 0.4 { return true }
        if let r = eco.road, r.isAnimating(at: now) { return true }
        if let since = eco.rain?.cardSince {
            let t = now - since
            if t >= 0, t < 0.4 || (t > DashEco.rainCardDuration - 0.4 && t < DashEco.rainCardDuration + 0.4) { return true }
        }
        return false
    }

    /// Everything the ecosystem draws over the scene at `now`.
    /// - Parameters:
    ///   - avoid: the chrome on the map (cards, chips, the FAB lane) — the cards keep clear of it.
    ///   - topY: under the top chrome (nav card / search pill).
    ///   - profileSince: the profile covers the picture (DashUIController: asked from the deck, the map without buttons,
    ///     no sheet, preview or arrival card) since then; nil = the map.
    ///   - navCard: the map's turn card (the beat and the sweep go round it; over the profile, round its own card).
    public static func commands(_ eco: DashEco, model: DashModel, c: DashLayoutContext, avoid: [DashRect], fabs: [DashRect],
                                topY: Double, now: TimeInterval, profileSince: TimeInterval? = nil,
                                navCard: DashRect? = nil) -> [DashDrawCommand] {
        var out: [DashDrawCommand] = []
        let lane = fabs.map(\.minX).min() ?? c.safe.maxX
        let right = min(lane - c.dp(10), c.safe.maxX - c.dp(8))
        let profile = profileSince.flatMap { since in eco.profile.map { ($0, since) } }
        var card = navCard
        var cardRadius = c.dp(DashPalette.cardRadius)
        if let (p, since) = profile {
            out += profileScreen(p, model: model, c: c, since: since, now: now)
            card = profileTurnCard(model, c: c, maxRight: c.safe.maxX).frame
            cardRadius = c.dp(20)
        } else {
            // The refuel flow takes the corner first; rain moves to its left.
            var rainRight = right
            // What the road brings has the corner for itself; only the refuel card talks over it.
            let road = eco.road.flatMap { $0.isShown(at: now) && (eco.fuel.map { $0.look == .chip } ?? true) ? $0 : nil }
            if let road { out += DashEcoDraw.road(road, model: model, c: c, right: right, avoid: avoid, topY: topY, now: now) }
            if let f = eco.fuel, road == nil {
                let drawn = fuel(f, model: model, c: c, right: right, avoid: avoid, now: now)
                out += drawn.commands
                if let frame = drawn.frame { rainRight = frame.minX - c.dp(10) }
            }
            if let r = eco.rain, road == nil { out += rain(r, model: model, c: c, right: rainRight, avoid: avoid, now: now) }
        }
        // «Giro cerca»: the turn card beats from 300 m; a sweep when the rider takes the turn.
        var beat = 0.0
        if eco.deckLinked, let m = eco.turnInM, let card {
            beat = DashEco.turnBeat(inM: m, at: (now * loopFPS).rounded(.down) / loopFPS)
            out += turnBeat(card, radius: cardRadius, strength: beat, c: c)
        }
        if let at = eco.turnPassedAt, let card, now >= at, now - at < DashEco.turnSweepDuration {
            out += turnSweep(card, radius: cardRadius, t: (now - at) / DashEco.turnSweepDuration, c: c)
        }
        if let at = eco.songCardAt, let music = model.music, now >= at, now - at < DashEco.songCardDuration {
            out += songCard(music, model: model, c: c, right: right, top: c.safe.minY + c.dp(10), t: now - at, tint: eco.songTint)
        }
        if eco.deckLinked {
            // Over the profile the thread is DashPerfil's two breathing halves; the spark still runs across.
            if profile != nil { out += breathingThread(c: c, loop: (now * loopFPS).rounded(.down) / loopFPS) }
            out += thread(c: c, pulse: eco.pulseAt.map { now - $0 }, still: profile == nil, beat: beat)
        }
        return out
    }

    // The thread: still, faint; a deck command sweeps a spark from left to right.
    /// - Parameter still: the faint line under the spark (off over the profile: the breathing halves are there).
    ///   - beat: «giro cerca»: the line brightens with the turn card's beat (0…1).
    static func thread(c: DashLayoutContext, pulse: Double?, still: Bool = true, beat: Double = 0) -> [DashDrawCommand] {
        let y = c.safe.maxY - c.dp(2)
        let x0 = c.safe.minX + c.dp(12), x1 = c.safe.maxX - c.dp(12)
        var out: [DashDrawCommand] = []
        if still {
            out.append(.stroke(DashPath.polyline([DashPoint(x0, y), DashPoint(x1, y)]),
                               DashStroke(width: c.dp(2.5), color: amber.withAlpha(0.45 + 0.55 * beat), cap: .round)))
        }
        // «El toque viaja»: the spark crosses in 260 ms (cubic-bezier .5 0 .2 1, about), then lands at the end in
        // 320 ms — a bloom that overshoots a little and fades.
        if let t = pulse, t >= 0, t < DashEco.sparkTravel {
            let k = ease(t / DashEco.sparkTravel)
            let head = x0 + (x1 - x0) * k
            let tail = max(x0, head - c.dp(90))
            out.append(.stroke(DashPath.polyline([DashPoint(tail, y), DashPoint(head, y)]),
                               DashStroke(width: c.dp(4), color: amber, cap: .round)))
            out.append(.fill(DashPath.circle(center: DashPoint(head, y), radius: c.dp(9)), amberSoft.withAlpha(0.35), .nonZero))
            out.append(.fill(DashPath.circle(center: DashPoint(head, y), radius: c.dp(4)), amberSoft, .nonZero))
        } else if let t = pulse, t >= DashEco.sparkTravel, t < DashEco.pulseDuration {
            let k = (t - DashEco.sparkTravel) / DashEco.sparkLand
            let r = c.dp(4) + c.dp(12) * easeBack(k)
            out.append(.fill(DashPath.circle(center: DashPoint(x1, y), radius: r), amber.withAlpha(0.45 * (1 - k)), .nonZero))
            out.append(.fill(DashPath.circle(center: DashPoint(x1, y), radius: c.dp(4)), amberSoft.withAlpha(1 - k), .nonZero))
        }
        return out
    }

    /// «Giro cerca»: a 2-dp amber ring round the turn card and a soft 8-dp glow outside it, at `strength`.
    static func turnBeat(_ card: DashRect, radius r: Double, strength k: Double, c: DashLayoutContext) -> [DashDrawCommand] {
        guard k > 0.01 else { return [] }
        return [
            .stroke(DashPath.roundedRect(card.insetBy(dx: -c.dp(4), dy: -c.dp(4)), radius: r + c.dp(4)),
                    DashStroke(width: c.dp(8), color: amber.withAlpha(0.28 * k))),
            .stroke(DashPath.roundedRect(card.insetBy(dx: -c.dp(1), dy: -c.dp(1)), radius: r + c.dp(1)),
                    DashStroke(width: c.dp(2), color: amber.withAlpha(k))),
        ]
    }

    /// The turn taken: a light band sweeps across the turn card (`t` 0…1), then nothing.
    static func turnSweep(_ card: DashRect, radius: Double, t: Double, c: DashLayoutContext) -> [DashDrawCommand] {
        // A soft band (the renderer has no gradients): 5 nested bands round one centre, brightest where they overlap.
        let w = c.dp(56), bands = 5
        let mid = card.minX - w / 2 + (card.width + w) * ease(t)
        let alpha = 0.3 * (1 - t * 0.6) / Double(bands) * 1.6
        var path = [DashDrawCommand]()
        for i in 0 ..< bands {
            let bw = w * Double(bands - i) / Double(bands)
            path.append(.fill(DashPath.rect(DashRect(x: mid - bw / 2, y: card.minY, width: bw, height: card.height)),
                              DashColor(rgb: 0xFFE2A3, alpha: alpha), .nonZero))
        }
        return [.save, .clip(DashPath.roundedRect(card, radius: radius))] + path + [.restore]
    }

    static func dropPath(_ r: DashRect) -> DashPath {
        let cx = r.midX, top = r.minY, w = r.width, h = r.height
        return DashPath([
            .move(DashPoint(cx, top)),
            .cubic(DashPoint(cx + w * 0.18, top + h * 0.3), DashPoint(cx + w * 0.5, top + h * 0.5), DashPoint(cx + w * 0.5, top + h * 0.68)),
            .cubic(DashPoint(cx + w * 0.5, top + h * 0.9), DashPoint(cx + w * 0.28, top + h), DashPoint(cx, top + h)),
            .cubic(DashPoint(cx - w * 0.28, top + h), DashPoint(cx - w * 0.5, top + h * 0.9), DashPoint(cx - w * 0.5, top + h * 0.68)),
            .cubic(DashPoint(cx - w * 0.5, top + h * 0.5), DashPoint(cx - w * 0.18, top + h * 0.3), DashPoint(cx, top)),
            .close,
        ])
    }

    /// The bottom edge of a card spanning x0…x1 at the bottom of the map: 8 dp above the chrome under it in the lower
    /// half (cards, chips, the map credit, the dash's own media pill), else 8 dp above the safe area's bottom.
    static func cardBottom(_ x0: Double, _ x1: Double, avoid: [DashRect], c: DashLayoutContext) -> Double {
        let under = (avoid + [DashLayout.dashMediaPill(c)].compactMap { $0 })
            .filter { $0.minY > c.safe.midY && $0.maxX > x0 && $0.minX < x1 }
        return (under.map(\.minY).min() ?? c.safe.maxY) - c.dp(8)
    }

    static func rain(_ r: DashEco.Rain, model: DashModel, c: DashLayoutContext, right: Double, avoid: [DashRect],
                     now: TimeInterval) -> [DashDrawCommand] {
        func bottomEdge(_ x0: Double, _ x1: Double) -> Double { cardBottom(x0, x1, avoid: avoid, c: c) }
        let L = model.language
        let imperial = model.preferences.units == .imperial
        guard let since = r.cardSince else { return [] }
        let t = now - since
        let dist = DashEcoFormat.distance(r.inM, imperial: imperial, language: L)
        var out: [DashDrawCommand] = []
        if t >= 0, t < DashEco.rainCardDuration {
            // The card.
            let w = min(c.dp(300), right - c.safe.minX - c.dp(10)), h = c.dp(96)
            guard w > c.dp(180) else { return [] }
            let slide = t < 0.36 ? (1 - easeBack(t / 0.36)) : 0
            let fade = t > DashEco.rainCardDuration - 0.3 ? (DashEco.rainCardDuration - t) / 0.3 : 1
            let frame = DashRect(x: right - w + slide * (w + c.dp(20)), y: bottomEdge(right - w, right) - h, width: w, height: h)
            out.append(.save)
            out.append(.clip(DashPath.rect(DashRect(x: c.safe.minX, y: c.safe.minY, width: right - c.safe.minX + c.dp(2),
                                                    height: c.safe.height))))
            out.append(.fill(DashPath.roundedRect(frame, radius: c.dp(14)), cardFill.withAlpha(0.92 * fade), .nonZero))
            out.append(.stroke(DashPath.roundedRect(frame.insetBy(dx: c.dp(0.75), dy: c.dp(0.75)), radius: c.dp(14)),
                               DashStroke(width: c.dp(1.5), color: rainBlue.withAlpha(0.85 * fade))))
            let pad = c.dp(14)
            let labelFont = c.font(10.5, .bold)
            out.append(.text((r.inM < 50 ? DashEcoText.rainHere : .rainAhead).text(L),
                             DashRect(x: frame.minX + pad, y: frame.minY + c.dp(10), width: w - 2 * pad, height: c.lineHeight(labelFont)),
                             DashTextStyle(font: labelFont, color: rainText.withAlpha(fade), letterSpacingEm: 0.12)))
            let icon = DashRect(x: frame.minX + pad, y: frame.minY + c.dp(34), width: c.dp(30), height: c.dp(30))
            out.append(.fill(DashPath.circle(center: DashPoint(icon.midX, icon.midY), radius: icon.width / 2),
                             rainBlue.withAlpha(0.22 * fade), .nonZero))
            out.append(.fill(dropPath(icon.insetBy(dx: c.dp(9), dy: c.dp(7))), rainText.withAlpha(fade), .nonZero))
            let big = c.font(22, .bold, digits: true)
            let distW = c.width(dist, big)
            let titleFont = c.font(17, .bold)
            let title: String = {
                switch r.intensity {
                case .light: return DashEcoText.rainLight.text(L)
                case .moderate: return DashEcoText.rainModerate.text(L)
                case .heavy: return DashEcoText.rainHeavy.text(L)
                }
            }()
            let textX = icon.maxX + c.dp(10)
            if r.inM >= 50 {
                out.append(.text(dist, DashRect(x: frame.maxX - pad - distW, y: frame.minY + c.dp(30), width: distW,
                                                height: c.lineHeight(big)), DashTextStyle(font: big, color: rainText.withAlpha(fade))))
            }
            out.append(.text(title, DashRect(x: textX, y: frame.minY + c.dp(32), width: frame.maxX - pad - distW - c.dp(8) - textX,
                                             height: c.lineHeight(titleFont)), DashTextStyle(font: titleFont, color: text.withAlpha(fade))))
            var meta = "\(DashEcoFormat.clock(r.start, timeZone: model.timeZone)) · \(r.durationMin) min"
            if let cold = r.coldAfterC {
                meta += " · \(DashEcoText.then.text(L)) \(DashEcoFormat.temperature(cold, imperial: imperial)) \(DashEcoText.atTheTop.text(L))"
            }
            let metaFont = c.font(12, .medium)
            out.append(.text(meta, DashRect(x: textX, y: frame.minY + c.dp(56), width: frame.maxX - pad - textX,
                                            height: c.lineHeight(metaFont)),
                             DashTextStyle(font: metaFont, color: textMuted.withAlpha(fade))))
            out.append(.restore)
        } else if t >= DashEco.rainCardDuration {
            // The chip: a drop and the distance.
            let font = c.font(15, .bold, digits: true)
            let label = r.inM < 50 ? DashEcoText.rainHere.text(L).capitalized : dist
            let w = c.width(label, font) + c.dp(46), h = c.dp(36)
            let frame = DashRect(x: right - w, y: bottomEdge(right - w, right) - h, width: w, height: h)
            let grow = ease((t - DashEco.rainCardDuration) / 0.3)
            out.append(.fill(DashPath.roundedRect(frame, radius: h / 2), cardFill.withAlpha(0.9 * grow), .nonZero))
            out.append(.stroke(DashPath.roundedRect(frame.insetBy(dx: c.dp(0.75), dy: c.dp(0.75)), radius: h / 2),
                               DashStroke(width: c.dp(1.5), color: rainBlue.withAlpha(0.8 * grow))))
            out.append(.fill(dropPath(DashRect(x: frame.minX + c.dp(13), y: frame.minY + c.dp(9), width: c.dp(13), height: c.dp(18))),
                             rainText.withAlpha(grow), .nonZero))
            out.append(.text(label, DashRect(x: frame.minX + c.dp(32), y: frame.midY - c.lineHeight(font) / 2, width: w - c.dp(40),
                                             height: c.lineHeight(font)), DashTextStyle(font: font, color: rainText.withAlpha(grow))))
        }
        return out
    }

    /// - Parameter tint: «canción nueva»: the cover's colour (0xRRGGBB) — the card takes it as it flips open.
    static func songCard(_ music: DashNowPlaying, model: DashModel, c: DashLayoutContext, right: Double, top: Double,
                         t: Double, tint: UInt32? = nil) -> [DashDrawCommand] {
        let w = min(c.dp(290), right - c.safe.minX - c.dp(200)), h = c.dp(78)
        guard w > c.dp(160) else { return [] }
        let frame = DashRect(x: right - w, y: top, width: w, height: h)
        let unfold = ease(t / 0.38)
        let fade = t > DashEco.songCardDuration - 0.4 ? max(0, (DashEco.songCardDuration - t) / 0.4) : 1
        var out: [DashDrawCommand] = [.save,
                                      .transform(DashTransform.translation(0, -frame.minY)
                                        .concatenating(.scale(1, max(0.05, unfold)))
                                        .concatenating(.translation(0, frame.minY)))]
        let fill = tint.map { DashEcoFormat.mix(0x000000, $0 & 0xFF_FFFF, 0.24) } ?? cardFill
        let edge = tint.map { DashEcoFormat.lighten(DashColor(rgb: $0 & 0xFF_FFFF), 0.2) } ?? amber
        out.append(.fill(DashPath.roundedRect(frame, radius: c.dp(14)), fill.withAlpha(0.94 * fade), .nonZero))
        let ring = max(0, 1 - t / 0.6)
        out.append(.stroke(DashPath.roundedRect(frame.insetBy(dx: c.dp(0.75), dy: c.dp(0.75)), radius: c.dp(14)),
                           DashStroke(width: c.dp(1.5 + 2 * ring), color: edge.withAlpha((0.45 + 0.55 * ring) * fade))))
        let art = DashRect(x: frame.minX + c.dp(10), y: frame.minY + c.dp(10), width: h - c.dp(20), height: h - c.dp(20))
        if let id = music.artworkId {
            out.append(.image(id: id, rect: art, cornerRadius: c.dp(9)))
        } else {
            out.append(.fill(DashPath.roundedRect(art, radius: c.dp(9)), DashColor(rgb: 0x2A2F37, alpha: fade), .nonZero))
        }
        let x = art.maxX + c.dp(12), tw = frame.maxX - c.dp(12) - x
        let label = c.font(10, .bold), title = c.font(17, .bold), sub = c.font(13, .medium)
        out.append(.text(DashEcoText.fromDeck.text(model.language), DashRect(x: x, y: frame.minY + c.dp(10), width: tw,
                                                                             height: c.lineHeight(label)),
                         DashTextStyle(font: label, color: amber.withAlpha(fade), letterSpacingEm: 0.12)))
        let name = music.title.isEmpty ? DashText.unknownSong.localized(model.language) : music.title
        out.append(.text(name, DashRect(x: x, y: frame.minY + c.dp(26), width: tw, height: c.lineHeight(title)),
                         DashTextStyle(font: title, color: text.withAlpha(fade))))
        if !music.artist.isEmpty {
            out.append(.text(music.artist, DashRect(x: x, y: frame.minY + c.dp(49), width: tw, height: c.lineHeight(sub)),
                             DashTextStyle(font: sub, color: textMuted.withAlpha(fade))))
        }
        out.append(.restore)
        return out
    }

    // MARK: The refuel flow

    static func fuelEdge(_ tone: DashEco.Fuel.Tone) -> DashColor {
        switch tone {
        case .suggest, .stop: return amber
        case .urgent: return coral
        case .ok: return mint
        case .muted: return textMuted
        }
    }

    /// The station on the map (refuel flow): a dark disc with a ring in the cue's colour and a pump; the accepted
    /// stop is filled. Off screen, the same disc sits on the map's edge with a notch pointing to the station.
    static func stationMarker(at p: DashPoint, edge direction: Double?, fuel: DashEco.Fuel, c: DashLayoutContext)
        -> [DashDrawCommand] {
        let ring = fuel.tone == .urgent ? coral : amber
        let filled = fuel.filled
        let r = c.dp(direction == nil ? 13 : 11)
        var out: [DashDrawCommand] = []
        if let a = direction {
            // The notch: a small triangle on the disc's rim, toward the station.
            let tip = DashPoint(x: p.x + cos(a) * (r + c.dp(7)), y: p.y + sin(a) * (r + c.dp(7)))
            let l = DashPoint(x: p.x + cos(a + 0.55) * r, y: p.y + sin(a + 0.55) * r)
            let rt = DashPoint(x: p.x + cos(a - 0.55) * r, y: p.y + sin(a - 0.55) * r)
            out.append(.fill(DashPath.polyline([tip, l, rt], closed: true), ring, .nonZero))
        }
        return out + pumpDisc(at: p, radius: r, rim: c.dp(2.5), ring: ring, filled: filled, c: c)
    }

    /// A pump in a disc: dark with a ring, or filled (the accepted stop).
    static func pumpDisc(at p: DashPoint, radius r: Double, rim: Double, ring: DashColor, filled: Bool, c: DashLayoutContext)
        -> [DashDrawCommand] {
        let dark = DashColor(rgb: 0x0B0D10)
        let side = r * 1.15
        return [.fill(DashPath.circle(center: p, radius: r + rim), filled ? .black : ring, .nonZero),
                .fill(DashPath.circle(center: p, radius: r), filled ? ring : dark, .nonZero)]
            + pumpIcon(DashRect(x: p.x - side / 2, y: p.y - side / 2 - c.dp(0.5), width: side * 0.9, height: side),
                       color: filled ? .black : ring, window: filled ? ring : dark)
    }

    /// Where an off-screen station's edge marker sits: the point where the line from the centre of `area` to `target`
    /// leaves `area` inset by `inset`, and the direction (radians, screen space) toward the station.
    static func edgePlacement(target: DashPoint, area: DashRect, inset: Double) -> (DashPoint, Double)? {
        let box = area.insetBy(dx: inset, dy: inset)
        guard box.width > 0, box.height > 0, !box.contains(target) else { return nil }
        let cx = box.midX, cy = box.midY
        let dx = target.x - cx, dy = target.y - cy
        guard dx.isFinite, dy.isFinite, dx != 0 || dy != 0 else { return nil }
        let tx = dx == 0 ? Double.infinity : (box.width / 2) / abs(dx)
        let ty = dy == 0 ? Double.infinity : (box.height / 2) / abs(dy)
        let t = min(tx, ty)
        return (DashPoint(x: cx + dx * t, y: cy + dy * t), atan2(dy, dx))
    }

    /// A fuel pump in `r`: the body, its window and the hose.
    static func pumpIcon(_ r: DashRect, color: DashColor, window: DashColor) -> [DashDrawCommand] {
        let bw = r.width * 0.62, bh = r.height
        let body = DashRect(x: r.minX, y: r.minY, width: bw, height: bh)
        let win = DashRect(x: body.minX + bw * 0.2, y: body.minY + bh * 0.14, width: bw * 0.6, height: bh * 0.28)
        let hx = body.maxX + r.width * 0.14
        let hose = DashPath.polyline([DashPoint(body.maxX, body.minY + bh * 0.3), DashPoint(hx, body.minY + bh * 0.42),
                                      DashPoint(hx, body.minY + bh * 0.82), DashPoint(body.maxX + r.width * 0.32, body.minY + bh * 0.82),
                                      DashPoint(body.maxX + r.width * 0.32, body.minY + bh * 0.22)])
        return [
            .fill(DashPath.roundedRect(body, radius: bw * 0.16), color, .nonZero),
            .fill(DashPath.roundedRect(win, radius: bw * 0.06), window, .nonZero),
            .stroke(hose, DashStroke(width: max(1, r.width * 0.11), color: color, cap: .round)),
        ]
    }

    /// The refuel flow's chip, card or toast at the map's bottom-right corner; returns what it covers.
    static func fuel(_ f: DashEco.Fuel, model: DashModel, c: DashLayoutContext, right: Double, avoid: [DashRect],
                     now: TimeInterval) -> (commands: [DashDrawCommand], frame: DashRect?) {
        let t = max(0, now - f.since)
        let edge = fuelEdge(f.tone)
        var out: [DashDrawCommand] = []
        switch f.look {
        case .chip:
            let font = c.font(15, .bold, digits: true)
            let pre = c.font(12, .bold)
            let preW = f.prefix.map { c.width($0, pre) + c.dp(8) } ?? 0
            let distW = f.distance.map { c.width($0, font) + c.dp(10) } ?? 0
            let maxW = max(c.dp(120), right - c.safe.minX - c.dp(120))
            let titleW = min(c.width(f.title, font), maxW - preW - distW - c.dp(52))
            let w = c.dp(40) + preW + max(0, titleW) + distW + c.dp(14), h = c.dp(36)
            let frame = DashRect(x: right - w, y: cardBottom(right - w, right, avoid: avoid, c: c) - h, width: w, height: h)
            let grow = ease(t / 0.3)
            let filled = f.filled
            let ink = filled ? DashColor(rgb: 0x000000) : (f.tone == .muted ? textMuted : text)
            out.append(.fill(DashPath.roundedRect(frame, radius: h / 2), (filled ? edge : cardFill).withAlpha((filled ? 1 : 0.9) * grow), .nonZero))
            if !filled {
                out.append(.stroke(DashPath.roundedRect(frame.insetBy(dx: c.dp(0.75), dy: c.dp(0.75)), radius: h / 2),
                                   DashStroke(width: c.dp(1.5), color: edge.withAlpha(0.9 * grow))))
            }
            out += pumpIcon(DashRect(x: frame.minX + c.dp(13), y: frame.minY + c.dp(9), width: c.dp(16), height: c.dp(18)),
                            color: (filled ? ink : edge).withAlpha(grow), window: (filled ? edge : cardFill).withAlpha(grow))
            var x = frame.minX + c.dp(38)
            if let p = f.prefix {
                out.append(.text(p, DashRect(x: x, y: frame.midY - c.lineHeight(pre) / 2, width: preW, height: c.lineHeight(pre)),
                                 DashTextStyle(font: pre, color: (filled ? ink : edge).withAlpha(grow))))
                x += preW
            }
            if titleW > c.dp(20) {
                out.append(.text(f.title, DashRect(x: x, y: frame.midY - c.lineHeight(font) / 2, width: titleW, height: c.lineHeight(font)),
                                 DashTextStyle(font: font, color: ink.withAlpha(grow))))
                x += titleW
            }
            if let d = f.distance {
                out.append(.text(d, DashRect(x: x + c.dp(10), y: frame.midY - c.lineHeight(font) / 2, width: distW, height: c.lineHeight(font)),
                                 DashTextStyle(font: font, color: (filled ? ink : edge).withAlpha(grow))))
            }
            return (out, frame)
        case .card, .toast:
            let w = min(c.dp(316), right - c.safe.minX - c.dp(10))
            let h = c.dp(f.look == .toast ? 72 : (f.meta == nil ? 76 : 96))
            guard w > c.dp(180) else { return ([], nil) }
            let slide = t < 0.36 ? (1 - easeBack(t / 0.36)) : 0
            let frame = DashRect(x: right - w + slide * (w + c.dp(20)), y: cardBottom(right - w, right, avoid: avoid, c: c) - h,
                                 width: w, height: h)
            let filled = f.filled || f.look == .toast
            let ink = filled ? DashColor(rgb: 0x000000) : text
            let sub = filled ? DashColor(rgb: 0x000000, alpha: 0.7) : textMuted
            out.append(.save)
            out.append(.clip(DashPath.rect(DashRect(x: c.safe.minX, y: c.safe.minY, width: right - c.safe.minX + c.dp(2),
                                                    height: c.safe.height))))
            let fill = filled ? edge : (f.tone == .urgent ? DashEcoFormat.mix(0x000000, 0xFF5F57, 0.16) : cardFill)
            out.append(.fill(DashPath.roundedRect(frame, radius: c.dp(14)), fill.withAlpha(filled ? 1 : 0.94), .nonZero))
            if !filled {
                out.append(.stroke(DashPath.roundedRect(frame.insetBy(dx: c.dp(1), dy: c.dp(1)), radius: c.dp(14)),
                                   DashStroke(width: c.dp(f.tone == .urgent ? 2.5 : 1.5), color: edge)))
            }
            let pad = c.dp(14)
            let icon = DashRect(x: frame.minX + pad, y: frame.minY + (f.look == .toast ? c.dp(20) : c.dp(34)), width: c.dp(30), height: c.dp(30))
            if f.look == .toast {
                // A check in a black disc.
                out.append(.fill(DashPath.circle(center: DashPoint(icon.midX, icon.midY), radius: icon.width / 2), ink, .nonZero))
                out.append(.stroke(DashPath.polyline([DashPoint(icon.minX + icon.width * 0.28, icon.midY),
                                                      DashPoint(icon.minX + icon.width * 0.44, icon.minY + icon.height * 0.66),
                                                      DashPoint(icon.minX + icon.width * 0.74, icon.minY + icon.height * 0.34)]),
                                   DashStroke(width: c.dp(3), color: edge, cap: .round)))
            } else {
                out.append(.fill(DashPath.circle(center: DashPoint(icon.midX, icon.midY), radius: icon.width / 2),
                                 (filled ? DashColor(rgb: 0x000000, alpha: 0.18) : edge.withAlpha(0.2)), .nonZero))
                out += pumpIcon(icon.insetBy(dx: c.dp(8), dy: c.dp(7)), color: filled ? ink : edge, window: filled ? edge : cardFill)
            }
            let textX = icon.maxX + c.dp(10)
            let big = c.font(22, .bold, digits: true)
            let distW = f.distance.map { c.width($0, big) } ?? 0
            if f.look == .card, let k = f.kicker {
                let kf = c.font(10.5, .bold)
                out.append(.text(k, DashRect(x: frame.minX + pad, y: frame.minY + c.dp(10), width: w - 2 * pad, height: c.lineHeight(kf)),
                                 DashTextStyle(font: kf, color: filled ? sub : edge, letterSpacingEm: 0.12)))
            }
            if let d = f.distance {
                out.append(.text(d, DashRect(x: frame.maxX - pad - distW, y: icon.minY - c.dp(4), width: distW, height: c.lineHeight(big)),
                                 DashTextStyle(font: big, color: filled ? ink : edge)))
            }
            let titleFont = c.font(f.look == .toast ? 19 : 17, .bold)
            let titleY = f.look == .toast ? frame.minY + c.dp(14) : icon.minY - c.dp(2)
            out.append(.text(f.title, DashRect(x: textX, y: titleY, width: frame.maxX - pad - (distW > 0 ? distW + c.dp(8) : 0) - textX,
                                               height: c.lineHeight(titleFont)), DashTextStyle(font: titleFont, color: ink)))
            if let m = f.meta {
                let mf = c.font(12, .medium)
                out.append(.text(m, DashRect(x: textX, y: titleY + c.lineHeight(titleFont) + c.dp(2), width: frame.maxX - pad - textX,
                                             height: c.lineHeight(mf)), DashTextStyle(font: mf, color: sub)))
            }
            out.append(.restore)
            return (out, frame)
        }
    }
}
