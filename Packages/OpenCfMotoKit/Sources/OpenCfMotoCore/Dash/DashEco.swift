// SPDX-License-Identifier: AGPL-3.0-or-later
// The deck ⇄ dash ecosystem on the dash (docs/spec/deck.md §«Ecosistema»): what the phone on the handlebar adds to the
// bike's screen, drawn over the scene every frame (DashUIController.overlays) so its few short animations need no
// scene rebuild. Nothing here is interactive and nothing moves for ever: a still dash encodes nothing new.
//
// - The thread: a thin amber line along the bottom edge while the deck is up; a deck command sweeps a bright spark
//   along it (420 ms) — the rider sees the tap arrive.
// - Rain ahead: a blue card slides in (360 ms, small overshoot) for 12 s, then folds into a chip with the distance;
//   the wet stretch of the route is drawn blue on the map (DashSceneBuilder.drawMap).
// - A song changed from the deck: a card unfolds from its top edge (380 ms) with a ring flash, stays 4 s, fades.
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

    public init(deckLinked: Bool = false, pulseAt: TimeInterval? = nil, songCardAt: TimeInterval? = nil, rain: Rain? = nil,
                profile: Profile? = nil) {
        self.deckLinked = deckLinked; self.pulseAt = pulseAt; self.songCardAt = songCardAt; self.rain = rain
        self.profile = profile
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
        /// When the card appeared (DashUIController's clock); 12 s later it folds into a chip.
        public var cardSince: TimeInterval

        public init(inM: Double, start: Date, durationMin: Int, intensity: RouteSkyRain.Intensity, coldAfterC: Double? = nil,
                    routePoints: ClosedRange<Int>? = nil, cardSince: TimeInterval) {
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

        public init(altitudeM: Double?, tempNowC: Double?, coldC: Double?, coldInMin: Int?, points: [ProfilePoint],
                    doneFraction: Double, rain: ClosedRange<Double>? = nil, rainStart: Date? = nil, cold: Mark? = nil,
                    warm: Mark? = nil, fuel: Mark? = nil, now: Date? = nil, arrival: Date? = nil, codeNow: Int? = nil,
                    rainingNow: Bool = false, climbsToM: Double? = nil) {
            self.altitudeM = altitudeM; self.tempNowC = tempNowC; self.coldC = coldC; self.coldInMin = coldInMin
            self.points = points; self.doneFraction = doneFraction
            self.rain = rain; self.rainStart = rainStart; self.cold = cold; self.warm = warm; self.fuel = fuel
            self.now = now; self.arrival = arrival; self.codeNow = codeNow; self.rainingNow = rainingNow
            self.climbsToM = climbsToM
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

    public static let pulseDuration = 0.42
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
        if let t = eco.songCardAt.map({ now - $0 }), t >= 0, t < DashEco.songCardDuration { return true }
        if let r = eco.rain {
            let t = now - r.cardSince
            if t >= 0, t < 0.4 || (t > DashEco.rainCardDuration - 0.4 && t < DashEco.rainCardDuration + 0.4) { return true }
        }
        return false
    }

    /// Everything the ecosystem draws over the scene at `now`.
    /// - Parameters:
    ///   - avoid: the chrome on the map (cards, chips, the FAB lane) — the cards keep clear of it.
    ///   - topY: under the top chrome (nav card / search pill).
    public static func commands(_ eco: DashEco, model: DashModel, c: DashLayoutContext, avoid: [DashRect], fabs: [DashRect],
                                topY: Double, now: TimeInterval) -> [DashDrawCommand] {
        var out: [DashDrawCommand] = []
        let lane = fabs.map(\.minX).min() ?? c.safe.maxX
        let right = min(lane - c.dp(10), c.safe.maxX - c.dp(8))
        // The dash's own media pill (bottom-left on the CFDL16): no card goes under it.
        let pill = DashLayout.dashMediaPill(c)
        if let p = eco.profile, let frame = profileFrame(c: c, avoid: avoid + [pill].compactMap { $0 }, right: right, topY: topY) {
            out += profile(p, model: model, c: c, frame: frame)
        } else if let r = eco.rain {
            out += rain(r, model: model, c: c, right: right, avoid: avoid, now: now)
        }
        if let at = eco.songCardAt, let music = model.music, now >= at, now - at < DashEco.songCardDuration {
            out += songCard(music, model: model, c: c, right: right, top: c.safe.minY + c.dp(10), t: now - at)
        }
        if eco.deckLinked { out += thread(c: c, pulse: eco.pulseAt.map { now - $0 }) }
        return out
    }

    // The thread: still, faint; a deck command sweeps a spark from left to right.
    static func thread(c: DashLayoutContext, pulse: Double?) -> [DashDrawCommand] {
        let y = c.safe.maxY - c.dp(2)
        let x0 = c.safe.minX + c.dp(12), x1 = c.safe.maxX - c.dp(12)
        var out: [DashDrawCommand] = [.stroke(DashPath.polyline([DashPoint(x0, y), DashPoint(x1, y)]),
                                              DashStroke(width: c.dp(2.5), color: amber.withAlpha(0.45), cap: .round))]
        if let t = pulse, t >= 0, t < DashEco.pulseDuration {
            let k = ease(t / DashEco.pulseDuration)
            let head = x0 + (x1 - x0) * k
            let tail = max(x0, head - c.dp(90))
            out.append(.stroke(DashPath.polyline([DashPoint(tail, y), DashPoint(head, y)]),
                               DashStroke(width: c.dp(4), color: amber, cap: .round)))
            out.append(.fill(DashPath.circle(center: DashPoint(head, y), radius: c.dp(9)), amberSoft.withAlpha(0.35), .nonZero))
            out.append(.fill(DashPath.circle(center: DashPoint(head, y), radius: c.dp(4)), amberSoft, .nonZero))
        }
        return out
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
        let t = now - r.cardSince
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

    static func songCard(_ music: DashNowPlaying, model: DashModel, c: DashLayoutContext, right: Double, top: Double,
                         t: Double) -> [DashDrawCommand] {
        let w = min(c.dp(290), right - c.safe.minX - c.dp(200)), h = c.dp(78)
        guard w > c.dp(160) else { return [] }
        let frame = DashRect(x: right - w, y: top, width: w, height: h)
        let unfold = ease(t / 0.38)
        let fade = t > DashEco.songCardDuration - 0.4 ? max(0, (DashEco.songCardDuration - t) / 0.4) : 1
        var out: [DashDrawCommand] = [.save,
                                      .transform(DashTransform.translation(0, -frame.minY)
                                        .concatenating(.scale(1, max(0.05, unfold)))
                                        .concatenating(.translation(0, frame.minY)))]
        out.append(.fill(DashPath.roundedRect(frame, radius: c.dp(14)), cardFill.withAlpha(0.94 * fade), .nonZero))
        let ring = max(0, 1 - t / 0.6)
        out.append(.stroke(DashPath.roundedRect(frame.insetBy(dx: c.dp(0.75), dy: c.dp(0.75)), radius: c.dp(14)),
                           DashStroke(width: c.dp(1.5 + 2 * ring), color: amber.withAlpha((0.45 + 0.55 * ring) * fade))))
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

    /// The largest free part of the map for the profile, clear of every card, chip and the map credit: beside the
    /// turn card (a landscape dash) or the band under it (portrait); nil when neither is big enough.
    static func profileFrame(c: DashLayoutContext, avoid: [DashRect], right: Double, topY: Double) -> DashRect? {
        let gap = c.dp(8)
        func bottom(_ x0: Double, _ x1: Double, below top: Double) -> Double {
            let under = avoid.filter { $0.maxX > x0 && $0.minX < x1 && $0.minY > top + 1 }
            return (under.map(\.minY).min() ?? c.safe.maxY) - gap
        }
        var candidates: [DashRect] = []
        // Beside the cards of the left column (the landscape turn card).
        let upperLeft = avoid.filter { $0.minY < c.safe.midY && $0.midX < c.safe.midX }
        if let edge = upperLeft.map(\.maxX).max() {
            let x0 = edge + c.dp(10), top = c.safe.minY + c.dp(10)
            candidates.append(DashRect(x: x0, y: top, width: right - x0, height: bottom(x0, right, below: top) - top))
        }
        // The band under the top chrome.
        let x0 = c.safe.minX + c.dp(10)
        candidates.append(DashRect(x: x0, y: topY, width: right - x0, height: bottom(x0, right, below: topY) - topY))
        let fitting = candidates.filter { $0.width >= c.dp(260) && $0.height >= c.dp(120) }
        // A tall frame reads the profile best: the most area, with height counting double up to 220 dp.
        return fitting.max { a, b in a.width * min(a.height, c.dp(220)) * 2 < b.width * min(b.height, c.dp(220)) * 2 }
    }

    static func profile(_ p: DashEco.Profile, model: DashModel, c: DashLayoutContext, frame: DashRect) -> [DashDrawCommand] {
        let L = model.language
        let imperial = model.preferences.units == .imperial
        var out: [DashDrawCommand] = [.fill(DashPath.roundedRect(frame, radius: c.dp(16)), cardFill, .nonZero)]
        let pad = c.dp(14)
        // The trio: as big as the height allows, the strip keeps at least 44 dp.
        let label = c.font(10.5, .bold)
        let colW = (frame.width - 2 * pad) / 3
        var cells: [(String, String, String, DashColor)] = []
        let alt = p.altitudeM.map { DashEcoFormat.altitude($0, imperial: imperial, language: L) }
        cells.append((DashEcoText.altitude.text(L), alt?.value ?? "—", alt?.unit ?? "", text))
        cells.append((DashEcoText.now.text(L), p.tempNowC.map { DashEcoFormat.temperature($0, imperial: imperial) } ?? "—", "",
                      text))
        if let cold = p.coldC {
            // «FRÍO EN 36 MIN»: the when goes in the label, the value stays big.
            let title = p.coldInMin.map { String(format: DashEcoText.coldIn.text(L), $0) } ?? DashEcoText.coldAhead.text(L)
            cells.append((title, DashEcoFormat.temperature(cold, imperial: imperial), "", DashEcoFormat.temperatureColor(cold)))
        }
        // As big as the height allows, then smaller until every value fits its column.
        var bigSp: Double = frame.height >= c.dp(220) ? 40 : frame.height >= c.dp(160) ? 34 : 26
        func unitFontFor(_ sp: Double) -> DashFont { c.font(sp >= 32 ? 15 : 13, .semibold) }
        func fits(_ sp: Double) -> Bool {
            let f = c.font(sp, .bold, digits: true), u = unitFontFor(sp)
            return cells.allSatisfy { c.width($0.1, f) + ($0.2.isEmpty ? 0 : c.dp(5) + c.width($0.2, u)) <= colW - c.dp(8) }
        }
        while bigSp > 20, !fits(bigSp) { bigSp -= 2 }
        let big = c.font(bigSp, .bold, digits: true)
        let unitFont = unitFontFor(bigSp)
        let valueY = frame.minY + c.dp(10) + c.lineHeight(label)
        for (i, cell) in cells.enumerated() {
            let x = frame.minX + pad + colW * Double(i)
            out.append(.text(cell.0, DashRect(x: x, y: frame.minY + c.dp(10), width: colW - c.dp(8), height: c.lineHeight(label)),
                             DashTextStyle(font: label, color: i == 2 ? cell.3 : textMuted, letterSpacingEm: 0.14)))
            let vw = min(c.width(cell.1, big), colW - c.dp(8))
            out.append(.text(cell.1, DashRect(x: x, y: valueY, width: vw, height: c.lineHeight(big)),
                             DashTextStyle(font: big, color: cell.3)))
            if !cell.2.isEmpty {
                out.append(.text(cell.2, DashRect(x: x + vw + c.dp(5), y: valueY + c.lineHeight(big) - c.lineHeight(unitFont) - c.dp(3),
                                                  width: max(0, colW - vw - c.dp(12)), height: c.lineHeight(unitFont)),
                                 DashTextStyle(font: unitFont, color: i == 2 ? text : textMuted)))
            }
        }
        // The strip: the rest of the card, the profile filling its height.
        let stripTop = valueY + c.lineHeight(big) + c.dp(4)
        let strip = DashRect(x: frame.minX + pad, y: stripTop, width: frame.width - 2 * pad, height: frame.maxY - c.dp(10) - stripTop)
        guard p.points.count >= 2, strip.height > c.dp(24) else { return out }
        let lo = p.points.map(\.elevationM).min()!, hi = p.points.map(\.elevationM).max()!
        let span = max(hi - lo, 60)
        func pt(_ q: DashEco.ProfilePoint) -> DashPoint {
            DashPoint(strip.minX + strip.width * max(0, min(1, q.fraction)),
                      strip.maxY - c.dp(3) - (strip.height - c.dp(12)) * (q.elevationM - lo) / span)
        }
        // Wet stretches behind the line.
        for (a, b) in zip(p.points, p.points.dropFirst()) where a.wet || b.wet {
            let xa = pt(a).x, xb = pt(b).x
            out.append(.fill(DashPath.rect(DashRect(x: xa, y: strip.minY, width: max(1, xb - xa), height: strip.height)),
                             rainBlue.withAlpha(0.16), .nonZero))
        }
        // Area under the line, then the line coloured by temperature; the part done is grey.
        var area: [DashPoint] = [DashPoint(strip.minX, strip.maxY)]
        area += p.points.map(pt)
        area.append(DashPoint(strip.maxX, strip.maxY))
        out.append(.fill(DashPath.polyline(area, closed: true), DashColor(rgb: 0xFFFFFF, alpha: 0.05), .nonZero))
        for (a, b) in zip(p.points, p.points.dropFirst()) {
            let done = b.fraction <= p.doneFraction
            let color = done ? DashColor(rgb: 0x5D646E) : DashEcoFormat.temperatureColor(((a.tempC ?? 0) + (b.tempC ?? 0)) / 2)
            out.append(.stroke(DashPath.polyline([pt(a), pt(b)]), DashStroke(width: c.dp(done ? 2.5 : 3.5), color: color,
                                                                             cap: .round, join: .round)))
        }
        // The rider.
        let k = p.points.lastIndex { $0.fraction <= p.doneFraction } ?? 0
        let a = p.points[k], b = p.points[min(k + 1, p.points.count - 1)]
        let t = b.fraction > a.fraction ? (p.doneFraction - a.fraction) / (b.fraction - a.fraction) : 0
        let me = DashEco.ProfilePoint(fraction: p.doneFraction, elevationM: a.elevationM + (b.elevationM - a.elevationM) * t,
                                      tempC: nil, wet: false)
        let mp = pt(me)
        out.append(.stroke(DashPath.polyline([DashPoint(mp.x, strip.minY), DashPoint(mp.x, strip.maxY)]),
                           DashStroke(width: c.dp(1.5), color: DashColor(rgb: 0xFFFFFF, alpha: 0.35))))
        out.append(.fill(DashPath.circle(center: mp, radius: c.dp(9)), DashColor(rgb: 0xFFFFFF, alpha: 0.2), .nonZero))
        out.append(.fill(DashPath.circle(center: mp, radius: c.dp(5.5)), text, .nonZero))
        return out
    }
}
