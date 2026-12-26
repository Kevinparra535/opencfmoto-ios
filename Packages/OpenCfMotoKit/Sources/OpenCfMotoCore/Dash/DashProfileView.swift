// SPDX-License-Identifier: AGPL-3.0-or-later
// «Moto · Perfil de la ruta» (the ecosystem design's DashPerfil, 800 × 384): the dash's whole picture while the deck
// asks for the profile and the map shows no buttons (DashUIController decides when; a handlebar press brings the map
// back for a while).
//
// Top: the compact turn card (left) and the limit sign (right). Then the numbers — altitude, the temperature now with
// the weather, the coldest point ahead and when — rising in over 0.5 s. Under them the route profile, the full width
// (RouteProfileChart, `.dash` style): the line and the area under it coloured by the temperature expected there, the
// part already ridden dimmed, the wet stretch as a band with falling drops, the coldest and the warmest points as
// pills, the flag at the end, the rider with a slow pulse. At the bottom the deck's thread, in two halves that breathe.
//
// The renderer has no gradients: the temperature gradient is drawn in thin columns, the thread halves in steps.
// The looping animations step at `loopFPS` so the encoder sees at most that many new pictures a second.

import Foundation

extension DashEcoDraw {
    /// The design's colours.
    static let perfilCard = DashColor(rgb: 0x0B0D10)
    static let perfilGrey = DashColor(rgb: 0xA3A9B3)
    static let perfilLabel = DashColor(rgb: 0x8A919C)
    static let perfilCloud = DashColor(rgb: 0xC9CED6)
    static let perfilBand = DashColor(rgb: 0x4D9CFF, alpha: 0.14)
    static let perfilDrop = DashColor(rgb: 0x7DB8FF)

    /// The pulse, the drops and the breathing thread move in steps of 1 / loopFPS s.
    public static let loopFPS = 20.0
    /// The numbers rise in over this long when the profile appears.
    public static let profileRiseDuration = 0.5

    /// The whole profile picture at `now`; `since`: when it appeared (the numbers rise in from there).
    static func profileScreen(_ p: DashEco.Profile, model: DashModel, c: DashLayoutContext, since: TimeInterval,
                              now: TimeInterval) -> [DashDrawCommand] {
        let s = c.safe
        let loop = (now * loopFPS).rounded(.down) / loopFPS
        var out: [DashDrawCommand] = [.fill(DashPath.rect(DashRect(x: 0, y: 0, width: c.canvas.width, height: c.canvas.height)),
                                            .black, .nonZero)]
        // The limit sign: top right, 50 dp.
        var cardRight = s.maxX - c.dp(14)
        if let limit = DashSceneBuilder.speedLimitLabel(model) {
            let d = c.dp(50)
            let rect = DashRect(x: s.maxX - c.dp(14) - d, y: s.minY + c.dp(14), width: d, height: d)
            out.append(.fill(DashPath.circle(center: DashPoint(rect.midX, rect.midY), radius: d / 2), DashPalette.limitRed, .nonZero))
            out.append(.fill(DashPath.circle(center: DashPoint(rect.midX, rect.midY), radius: d / 2 - c.dp(6)), DashPalette.limitInner,
                             .nonZero))
            out.append(.text(limit, rect.insetBy(dx: c.dp(6), dy: 0),
                             DashTextStyle(font: c.font(22, .bold), color: DashPalette.limitText, alignment: .center,
                                           letterSpacingEm: -0.03)))
            cardRight = rect.minX - c.dp(16)
        }
        let card = profileTurnCard(model, c: c, maxRight: cardRight)
        out += card.commands
        // The chart hugs the bottom (226 of 384), the numbers sit 114 dp over it (and under the turn card).
        let chartH = c.dp(120)
        let chartTop = s.maxY - c.dp(158)
        let statsTop = max(card.frame.maxY + c.dp(19), min(s.minY + c.dp(112), chartTop - c.dp(114)),
                           chartTop - c.dp(114))
        let stats = profileStats(p, model: model, c: c, top: statsTop, t: now - since)
        out += stats.commands
        let top = max(chartTop, stats.bottom + c.dp(12))
        let chart = DashRect(x: s.minX, y: top, width: s.width, height: min(chartH, s.maxY - c.dp(4) - top))
        out += profileChart(p, model: model, c: c, in: chart, loop: loop)
        return out
    }

    // MARK: The turn card

    /// Arrow 44, «2,4» 34 bold + «km», the street under it; padding 12 / 18 / 12 / 14, radius 20.
    static func profileTurnCard(_ model: DashModel, c: DashLayoutContext, maxRight: Double)
        -> (commands: [DashDrawCommand], frame: DashRect) {
        let L = model.language
        var dir = TurnDir.arrive
        var distance = model.nav.metrics.left
        var road = ""
        if let cue = model.nav.cue, !cue.text.isEmpty || !cue.distanceText.isEmpty {
            dir = cue.dir; distance = cue.distanceText; road = cue.text
        }
        if road.isEmpty { road = dir == .arrive ? DashSceneBuilder.routeName(model) : DashStrings.maneuverWord(dir, L) }
        if road.isEmpty { road = DashStrings.maneuverWord(dir, L) }
        // «2,4 km» → «2,4» big, «km» small.
        var value = distance.trimmingCharacters(in: .whitespaces), unit = ""
        if let space = value.lastIndex(of: " "), value[value.index(after: space)...].allSatisfy(\.isLetter) {
            unit = String(value[value.index(after: space)...])
            value = String(value[..<space])
        }
        if value.isEmpty || value == "—" { value = "—"; unit = "" }
        let big = c.font(34, .bold, digits: true), small = c.font(16, .semibold), street = c.font(15, .semibold)
        let x = c.safe.minX + c.dp(14), y = c.safe.minY + c.dp(14)
        let icon = c.dp(44), gap = c.dp(14)
        let textX = x + c.dp(14) + icon + gap
        let maxText = max(c.dp(80), min(c.dp(360), maxRight - c.dp(18) - textX))
        let vw = min(c.width(value, big, letterSpacingEm: -0.02), maxText)
        let uw = unit.isEmpty ? 0 : c.width(unit, small)
        let rw = min(c.width(road, street), maxText)
        let textW = min(maxText, max(vw + (unit.isEmpty ? 0 : c.dp(5) + uw), rw))
        // CSS line-height 1 for the big figure: its box is 34 dp, the street line follows 3 dp under it.
        let bigBox = c.dp(34), streetH = c.lineHeight(street)
        let textH = bigBox + c.dp(3) + streetH
        let inner = max(icon, textH)
        let frame = DashRect(x: x, y: y, width: c.dp(14) + icon + gap + textW + c.dp(18), height: c.dp(24) + inner)
        var out: [DashDrawCommand] = [
            .fill(DashPath.roundedRect(frame, radius: c.dp(20)), perfilCard, .nonZero),
            .stroke(DashPath.roundedRect(frame.insetBy(dx: 0.5, dy: 0.5), radius: c.dp(20) - 0.5),
                    DashStroke(width: 1, color: DashColor(rgb: 0xFFFFFF, alpha: 0.07))),
        ]
        out += DashIcons.commands(DashIcons.icon(for: dir), in: DashRect(x: x + c.dp(14), y: frame.midY - icon / 2, width: icon, height: icon),
                                  tint: text)
        let textTop = frame.midY - textH / 2
        let bigRect = DashRect(x: textX, y: textTop + (bigBox - c.lineHeight(big)) / 2, width: vw, height: c.lineHeight(big))
        out.append(.text(value, bigRect, DashTextStyle(font: big, color: text, letterSpacingEm: -0.02)))
        if !unit.isEmpty {
            let baseline = bigRect.minY + ascent(big, c)
            out.append(.text(unit, DashRect(x: textX + vw + c.dp(5), y: baseline - ascent(small, c), width: uw, height: c.lineHeight(small)),
                             DashTextStyle(font: small, color: perfilGrey)))
        }
        out.append(.text(road, DashRect(x: textX, y: textTop + bigBox + c.dp(3), width: textW, height: streetH),
                         DashTextStyle(font: street, color: text)))
        return (out, frame)
    }

    static func ascent(_ font: DashFont, _ c: DashLayoutContext) -> Double {
        DashTextLayout.metrics(font: font, measurer: c.measurer).ascent
    }

    // MARK: The numbers

    /// Three columns 24 dp apart: labels 13 dp spaced capitals, values 64 dp bold (smaller only when one would not fit).
    static func profileStats(_ p: DashEco.Profile, model: DashModel, c: DashLayoutContext, top: Double, t: Double)
        -> (commands: [DashDrawCommand], bottom: Double) {
        let L = model.language
        let imperial = model.preferences.units == .imperial
        struct Cell { var label: String; var value: String; var unit = ""; var suffix = ""; var icon: WeatherKind?; var tint: DashColor
            var labelTint: DashColor }
        var cells: [Cell] = []
        let alt = p.altitudeM.map { DashEcoFormat.altitude($0, imperial: imperial, language: L) }
        cells.append(Cell(label: DashEcoText.altitude.text(L), value: alt?.value ?? "—", unit: alt?.unit ?? "", tint: text,
                          labelTint: perfilLabel))
        let weather: WeatherKind? = p.rainingNow ? .rain : p.codeNow.map { WeatherKind(wmo: $0) }
        cells.append(Cell(label: DashEcoText.now.text(L), value: p.tempNowC.map { DashEcoFormat.temperature($0, imperial: imperial) } ?? "—",
                          icon: weather, tint: text, labelTint: perfilLabel))
        if let cold = p.coldC {
            // The cold's own colour, lighter: 7° reads #8FCBFF-ish, like the design.
            let tint = DashEcoFormat.lighten(DashEcoFormat.temperatureColor(cold), 0.25)
            cells.append(Cell(label: DashEcoText.coldAhead.text(L), value: DashEcoFormat.temperature(cold, imperial: imperial),
                              suffix: p.coldInMin.map { DashEcoFormat.minutes($0) } ?? "", tint: tint, labelTint: tint))
        } else if let arrival = p.arrival {
            cells.append(Cell(label: DashText.arrive.localized(L), value: DashEcoFormat.clock(arrival, timeZone: model.timeZone), tint: text,
                              labelTint: perfilLabel))
        }
        let s = c.safe
        let x0 = s.minX + c.dp(24), gap = c.dp(24)
        let colW = (s.width - 2 * c.dp(24) - 2 * gap) / 3
        let label = c.font(13, .medium)
        let unitFont = c.font(22, .semibold), suffixFont = c.font(24, .bold, digits: true)
        let iconSide = c.dp(40)
        func width(_ cell: Cell, _ big: DashFont) -> Double {
            var w = c.width(cell.value, big, letterSpacingEm: -0.04)
            if cell.icon != nil { w += iconSide + c.dp(12) }
            if !cell.unit.isEmpty { w += c.dp(7) + c.width(cell.unit, unitFont) }
            if !cell.suffix.isEmpty { w += c.dp(10) + c.width(cell.suffix, suffixFont) }
            return w
        }
        var sp = 64.0
        while sp > 28, cells.contains(where: { width($0, c.font(sp, .bold, digits: true)) > colW }) { sp -= 4 }
        let big = c.font(sp, .bold, digits: true)
        // The rise: from 14 dp lower and transparent, ease-out.
        let k = t >= profileRiseDuration ? 1 : ease(max(0, t) / profileRiseDuration)
        let dy = c.dp(14) * (1 - k)
        func fade(_ color: DashColor) -> DashColor { k >= 1 ? color : color.withAlpha(color.alpha * k) }
        let labelH = c.lineHeight(label)
        // CSS line-height 1: the value's box is `sp` dp high, 8 dp under the label.
        let box = c.dp(sp)
        let boxTop = top + labelH + c.dp(8) + dy
        let bigRect = { (x: Double, w: Double) in
            DashRect(x: x, y: boxTop + (box - c.lineHeight(big)) / 2, width: w, height: c.lineHeight(big))
        }
        let baseline = boxTop + (box - c.lineHeight(big)) / 2 + ascent(big, c)
        var out: [DashDrawCommand] = []
        for (i, cell) in cells.enumerated() {
            var x = x0 + (colW + gap) * Double(i)
            out.append(.text(cell.label, DashRect(x: x, y: top + dy, width: colW, height: labelH),
                             DashTextStyle(font: label, color: fade(cell.labelTint), letterSpacingEm: 0.16)))
            if let icon = cell.icon {
                out += weatherIcon(icon, in: DashRect(x: x, y: boxTop + (box - iconSide) / 2, width: iconSide, height: iconSide), alpha: k)
                x += iconSide + c.dp(12)
            }
            let vw = min(c.width(cell.value, big, letterSpacingEm: -0.04), x0 + (colW + gap) * Double(i) + colW - x)
            out.append(.text(cell.value, bigRect(x, vw), DashTextStyle(font: big, color: fade(cell.tint), letterSpacingEm: -0.04)))
            x += vw
            if !cell.unit.isEmpty {
                let w = c.width(cell.unit, unitFont)
                out.append(.text(cell.unit, DashRect(x: x + c.dp(7), y: baseline - ascent(unitFont, c), width: w, height: c.lineHeight(unitFont)),
                                 DashTextStyle(font: unitFont, color: fade(perfilGrey))))
            }
            if !cell.suffix.isEmpty {
                let w = c.width(cell.suffix, suffixFont)
                out.append(.text(cell.suffix, DashRect(x: x + c.dp(10), y: baseline - ascent(suffixFont, c), width: w,
                                                       height: c.lineHeight(suffixFont)),
                                 DashTextStyle(font: suffixFont, color: fade(perfilCloud))))
            }
        }
        return (out, top + labelH + c.dp(8) + box)
    }

    // MARK: Weather icons (24 × 24, original geometry)

    static let cloudPath = "M7.5 18.5h9.5a4 4 0 0 0 .4-8A6 6 0 0 0 6 9.6a4.5 4.5 0 0 0 1.5 8.9z"

    static let weatherLayers: [WeatherKind: [(String, DashIconLayer.Paint, DashTransform)]] = {
        let cloud = perfilCloud, sun = DashColor(rgb: 0xFFD36B), drop = perfilDrop
        let up = DashTransform.translation(0, -3.5)
        let rays = "M12 1.8v2.6M12 19.6v2.6M1.8 12h2.6M19.6 12h2.6M4.8 4.8l1.8 1.8M17.4 17.4l1.8 1.8M4.8 19.2l1.8-1.8M17.4 6.6l1.8-1.8"
        let stroke = { (c: DashColor) in DashIconLayer.Paint.stroke(c, width: 2, cap: .round, join: .round) }
        return [
            .clear: [("M12 7.2a4.8 4.8 0 1 1 0 9.6a4.8 4.8 0 1 1 0-9.6z", .fill(sun, .nonZero), .identity), (rays, stroke(sun), .identity)],
            .partlyCloudy: [("M8.5 3.5a4.5 4.5 0 1 1 0 9a4.5 4.5 0 1 1 0-9z", .fill(sun, .nonZero), .identity),
                            (cloudPath, .fill(cloud, .nonZero), DashTransform.scale(0.85, 0.85).concatenating(.translation(3.4, 3.6)))],
            .cloudy: [(cloudPath, .fill(cloud, .nonZero), .identity)],
            .fog: [("M4 8h16M6 12.5h12M4 17h16", stroke(cloud), .identity)],
            .drizzle: [(cloudPath, .fill(cloud, .nonZero), up), ("M9.5 18.5l-.6 1.6M14.5 18.5l-.6 1.6", stroke(drop), .identity)],
            .rain: [(cloudPath, .fill(cloud, .nonZero), up), ("M8.5 18l-1.2 3.2M12.5 18l-1.2 3.2M16.5 18l-1.2 3.2", stroke(drop), .identity)],
            .snow: [(cloudPath, .fill(cloud, .nonZero), up),
                    ("M8.5 19.5a1.1 1.1 0 1 1 0 .01zM12.5 21a1.1 1.1 0 1 1 0 .01zM16.5 19.5a1.1 1.1 0 1 1 0 .01z", .fill(.white, .nonZero), .identity)],
            .storm: [(cloudPath, .fill(cloud, .nonZero), up), ("M13.2 15.2l-3.4 4.6h2.9l-1.3 3.7 4.3-5.3h-2.9l1.6-3z", .fill(sun, .nonZero), .identity)],
        ]
    }()

    static let weatherDrawings: [WeatherKind: DashIconDrawing] = weatherLayers.mapValues { layers in
        DashIconDrawing(viewport: DashSize(width: 24, height: 24), layers: layers.compactMap { svg, paint, t in
            (try? DashPath(svg: svg)).map { DashIconLayer(path: $0.applying(t), paint: paint) }
        })
    }

    static func weatherIcon(_ kind: WeatherKind, in rect: DashRect, alpha: Double = 1) -> [DashDrawCommand] {
        guard let d = weatherDrawings[kind] else { return [] }
        let (t, s) = DashIcons.fitTransform(viewport: d.viewport, into: rect)
        func a(_ c: DashColor) -> DashColor { alpha >= 1 ? c : c.withAlpha(c.alpha * max(0, alpha)) }
        return d.layers.map { l in
            switch l.paint {
            case let .fill(c, rule): return .fill(l.path.applying(t), a(c), rule)
            case let .stroke(c, w, cap, join): return .stroke(l.path.applying(t), DashStroke(width: w * s, color: a(c), cap: cap, join: join))
            }
        }
    }

    // MARK: The chart

    static func profileChart(_ p: DashEco.Profile, model: DashModel, c: DashLayoutContext, in r: DashRect, loop: Double)
        -> [DashDrawCommand] {
        let imperial = model.preferences.units == .imperial
        let pillFont = c.font(17, .bold, digits: true)
        // The dash's own media pill covers the chart's left part while the phone plays: the rider stays right of it.
        // Nothing has played: no pill, and the road takes the whole width.
        let pill = model.mediaPill ? DashLayout.dashMediaPill(c).flatMap { $0.intersects(r) ? $0 : nil } : nil
        guard let l = RouteProfileChart.layout(
            p, in: r, unit: c.dp(1), style: .dash, showTimes: false, imperial: imperial,
            riderMinX: pill.map { $0.maxX + c.dp(18) }, you: "",
            clock: { DashEcoFormat.clock($0, timeZone: model.timeZone) },
            temperature: { DashEcoFormat.temperature($0, imperial: imperial) },
            altitude: { DashEcoFormat.altitude($0, imperial: imperial, language: model.language).value },
            textWidth: { t, _ in c.width(t, pillFont) }) else { return [] }
        var out: [DashDrawCommand] = []
        // The wet stretch: a band behind the line.
        if let band = l.rainBand {
            out.append(.fill(DashPath.roundedRect(band, radius: c.dp(6)), perfilBand, .nonZero))
        }
        // The line and the area under it, in columns coloured by the temperature (no gradients on the dash).
        out += temperatureColumns(l, c: c)
        // The part already ridden: dimmed.
        if l.doneX > r.minX {
            out.append(.fill(DashPath.rect(DashRect(x: r.minX, y: r.minY, width: l.doneX - r.minX, height: min(r.height, c.dp(110)))),
                             DashColor(rgb: 0x000000, alpha: 0.6), .nonZero))
        }
        // Drops falling in the band (1 s each, five per 53 dp, clipped to the band).
        if let band = l.rainBand {
            out.append(.save)
            out.append(.clip(DashPath.roundedRect(band, radius: c.dp(6))))
            out += drops(in: band, top: r.minY, c: c, loop: loop)
            out.append(.restore)
        }
        // The coldest and the warmest points: a pill and a ring on the line.
        for pill in l.pills {
            guard let anchor = pill.anchor, pill.kind == .cold || pill.kind == .warm else { continue }
            let mark = pill.kind == .cold ? p.cold : p.warm
            let color = DashEcoFormat.temperatureColor(mark?.tempC)
            out.append(.fill(DashPath.roundedRect(pill.rect, radius: pill.rect.height / 2), color, .nonZero))
            out.append(.text(pill.text, pill.rect, DashTextStyle(font: pillFont, color: DashColor(rgb: pill.kind == .cold ? 0x04121F : 0x1F0D00),
                                                                 alignment: .center)))
            // Its ring, unless the refuel mark or the flag stands right there: two marks touching read as one smudge.
            if let fuel = l.fuel, hypot(fuel.x - anchor.x, fuel.y - anchor.y) < c.dp(22) { continue }
            if let end = l.flag, end.x - anchor.x < c.dp(16) { continue }
            out.append(.fill(DashPath.circle(center: anchor, radius: c.dp(5.5)), .black, .nonZero))
            out.append(.stroke(DashPath.circle(center: anchor, radius: c.dp(5.5)), DashStroke(width: c.dp(3), color: color)))
        }
        // The refuel pick: the map's station marker, a pump in an amber ring.
        if let fuel = l.fuel { out += pumpDisc(at: fuel, radius: c.dp(11), rim: c.dp(2.5), ring: amber, filled: false, c: c) }
        // The flag at the end: a 22-dp pole 6 dp in, a 13-dp pennant.
        if let end = l.flag {
            let px = end.x - c.dp(RouteProfileChart.Style.flagInset), py = RouteProfileChart.curveY(l.curve, at: px)
            out.append(.stroke(DashPath.polyline([DashPoint(px, py), DashPoint(px, py - c.dp(RouteProfileChart.Style.flagPole))]),
                               DashStroke(width: c.dp(2.5), color: text, cap: .round)))
            let t = py - c.dp(RouteProfileChart.Style.flagPole)
            out.append(.fill(DashPath.polyline([DashPoint(px, t), DashPoint(px + c.dp(13), t), DashPoint(px + c.dp(9.5), t + c.dp(4.5)),
                                                DashPoint(px + c.dp(13), t + c.dp(9)), DashPoint(px, t + c.dp(9))], closed: true),
                             text, .nonZero))
        }
        // The rider: a pulse every 2 s (r 8 → 27, fading out), the dot with a black rim.
        let k = ease(loop.truncatingRemainder(dividingBy: 2) / 2)
        out.append(.fill(DashPath.circle(center: l.rider, radius: c.dp(8) * (1 + 2.4 * k)), text.withAlpha(0.75 * (1 - k)), .nonZero))
        out.append(.fill(DashPath.circle(center: l.rider, radius: c.dp(8)), text, .nonZero))
        out.append(.stroke(DashPath.circle(center: l.rider, radius: c.dp(8)), DashStroke(width: c.dp(3.5), color: .black)))
        out.append(.fill(DashPath.circle(center: l.rider, radius: c.dp(8) - c.dp(1.75)), text, .nonZero))
        return out
    }

    /// The temperature colour at `x` across the line (the stops are fractions of the line's width).
    static func stopColor(_ l: RouteProfileChart.Layout, at x: Double) -> DashColor {
        guard let first = l.curve.first, let last = l.curve.last, last.x > first.x else { return perfilCloud }
        let f = (x - first.x) / (last.x - first.x)
        let known = l.stops.compactMap { s in s.tempC.map { (s.fraction, $0) } }
        guard let a = known.first, let b = known.last else { return perfilCloud }
        if f <= a.0 { return DashEcoFormat.temperatureColor(a.1) }
        if f >= b.0 { return DashEcoFormat.temperatureColor(b.1) }
        let k = known.firstIndex { $0.0 >= f } ?? known.count - 1
        let lo = known[max(0, k - 1)], hi = known[k]
        let t = hi.0 > lo.0 ? (f - lo.0) / (hi.0 - lo.0) : 0
        return DashEcoFormat.temperatureColor(lo.1 + (hi.1 - lo.1) * t)
    }

    /// Columns 6 px wide on whole pixels (no seams at 1:1): the area at 26 %, then the 5-dp line, each in its colour.
    static func temperatureColumns(_ l: RouteProfileChart.Layout, c: DashLayoutContext) -> [DashDrawCommand] {
        guard let first = l.curve.first, let last = l.curve.last, last.x > first.x else { return [] }
        let base = l.plot.maxY
        let step = max(2, c.dp(6).rounded())
        var cuts: [Double] = [first.x]
        var xc = (first.x / step).rounded(.down) * step + step
        while xc < last.x { cuts.append(xc); xc += step }
        cuts.append(last.x)
        var areas: [DashDrawCommand] = [], lines: [DashDrawCommand] = []
        for (a, b) in zip(cuts, cuts.dropFirst()) where b > a {
            let color = stopColor(l, at: (a + b) / 2)
            var pts = [DashPoint(a, RouteProfileChart.curveY(l.curve, at: a))]
            pts += l.curve.filter { $0.x > a && $0.x < b }
            pts.append(DashPoint(b, RouteProfileChart.curveY(l.curve, at: b)))
            areas.append(.fill(DashPath.polyline([DashPoint(a, base)] + pts + [DashPoint(b, base)], closed: true),
                               color.withAlpha(0.26), .nonZero))
            lines.append(.stroke(DashPath.polyline(pts), DashStroke(width: c.dp(5), color: color, cap: .round, join: .round)))
        }
        return areas + lines
    }

    /// The design's five drops per 53.2 dp of band: 10-dp slanted strokes falling from 24 dp above their spot to 90 dp
    /// under it in 1 s, fading in over the first quarter and out over the rest.
    static func drops(in band: DashRect, top: Double, c: DashLayoutContext, loop: Double) -> [DashDrawCommand] {
        let pattern: [(x: Double, y: Double, delay: Double)] = [(7.7, 20, 0.1), (18.7, 56, 0.55), (29.7, 34, 0.8), (40.7, 74, 0.3),
                                                                (49.7, 46, 0.7)]
        let tile = c.dp(53.2)
        var out: [DashDrawCommand] = []
        var x0 = band.minX
        while x0 < band.maxX {
            for d in pattern {
                let x = x0 + c.dp(d.x)
                guard x - c.dp(3) < band.maxX else { continue }
                let t = (loop + d.delay).truncatingRemainder(dividingBy: 1)
                let dy = c.dp(-24 + 114 * t)
                let alpha = t < 0.25 ? 0.95 * t / 0.25 : 0.95 * (1 - (t - 0.25) / 0.75)
                let y = top + c.dp(d.y) + dy
                out.append(.stroke(DashPath.polyline([DashPoint(x, y), DashPoint(x - c.dp(3), y + c.dp(10))]),
                                   DashStroke(width: c.dp(2.5), color: perfilDrop.withAlpha(alpha), cap: .round)))
            }
            x0 += tile
        }
        return out
    }

    // MARK: The thread, in two halves

    /// DashPerfil's bottom edge: 5 %…40 % fading in to amber, 61 %…96 % fading out, both breathing 25 % ↔ 90 % over 4 s.
    static func breathingThread(c: DashLayoutContext, loop: Double) -> [DashDrawCommand] {
        let s = c.safe
        let phase = loop.truncatingRemainder(dividingBy: 4) / 4 // 0 → 1
        let half = phase < 0.5 ? phase * 2 : (1 - phase) * 2     // 0 → 1 → 0
        let breath = 0.25 + 0.65 * (0.5 - 0.5 * cos(half * .pi))  // ease-in-out
        let y = s.maxY - c.dp(2), h = c.dp(2)
        var out: [DashDrawCommand] = []
        func ramp(_ a: Double, _ b: Double, rising: Bool) {
            let n = 14
            let w = (b - a) / Double(n)
            for i in 0 ..< n {
                let k = (Double(i) + 0.5) / Double(n)
                let alpha = breath * (rising ? k : 1 - k)
                out.append(.fill(DashPath.rect(DashRect(x: a + w * Double(i), y: y, width: w + 0.01, height: h)), amber.withAlpha(alpha),
                                 .nonZero))
            }
        }
        ramp(s.minX + s.width * 0.05, s.minX + s.width * 0.40, rising: true)
        ramp(s.minX + s.width * 0.6125, s.minX + s.width * 0.9625, rising: false)
        return out
    }
}

extension DashEcoFormat {
    /// «36 min», «1 h 05».
    public static func minutes(_ m: Int) -> String {
        let m = max(0, m)
        guard m >= 60 else { return "\(m) min" }
        return m % 60 == 0 ? "\(m / 60) h" : String(format: "%d h %02d", m / 60, m % 60)
    }

    /// `color` mixed with white by `amount` (0…1).
    static func lighten(_ color: DashColor, _ amount: Double) -> DashColor {
        let rgb = color.argb & 0x00FF_FFFF
        return mix(rgb, 0xFFFFFF, amount).withAlpha(color.alpha)
    }
}
