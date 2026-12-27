// SPDX-License-Identifier: AGPL-3.0-or-later
// Horizonte (iOS): design A of the dash proposal, on landscape canvases (the CFDL16's 800×384).
// - The turn card is compact far from the turn («↱ 2,4 km · Av. Calle 26», one row). From `horizonNearM`
//   it grows: an amber arrow, the distance in big type, the road, «luego …» when the next maneuver follows
//   within `NavigationSession.thenWithinM`, and a countdown bar that empties as the turn comes.
// - The trip numbers are one line in the bottom-left corner («14:31 llegada · 103 km · 2 h 03»), kept to the
//   left third: the bike draws its own warnings (SIDE STAND…) over the bottom centre of the picture.
// - No speed gauge: the bike shows the speed. The speed-limit sign, which the bike does not show, sits at the
//   top right; its room is always kept so the turn card never jumps.
// - The route is amber with a near-black casing.
// Portrait canvases keep the classic banner and bar.

import Foundation

/// The dash's design (Settings ▸ Dash design).
public enum DashLook: String, Sendable, Equatable, CaseIterable {
    case horizon
    case classic

    /// KeyValueStore key of the rider's choice (global, iOS-only; not in the settings export).
    public static let settingsKey = "ios.dash_look"
    /// The stored choice, Horizonte when none (or an unknown value) is stored.
    public static func stored(_ raw: String?) -> DashLook { raw.flatMap(DashLook.init(rawValue:)) ?? .horizon }
}

/// Settings ▸ «Botones del mapa en el tablero» (`DashModel.mapButtons`).
public enum DashMapButtons {
    /// KeyValueStore key (Bool; global, iOS-only; not in the settings export). Missing = off: the dash shows
    /// no buttons on the map.
    public static let settingsKey = "ios.dash_map_buttons"
    public static func stored(_ value: Bool?) -> Bool { value ?? false }
}

public extension DashLayout {
    /// From this distance to the turn the Horizonte card grows and its countdown bar runs.
    static let horizonNearM = 300.0
    static let horizonRoute = DashColor(rgb: 0xFFB627)
    static let horizonCasing = DashColor(argb: 0xFF07_090B)
    static let horizonAmber = DashColor(rgb: 0xFFB627)
    static let horizonTrack = DashColor(argb: 0x33FF_FFFF)
    static let horizonDistanceSp = (far: 30.0, near: 56.0)
    static let horizonRoadSp = (far: 22.0, near: 24.0)

    /// The right edge of the Horizonte chrome at the top: left of the FAB lane while the buttons show,
    /// else the safe edge.
    static func horizonRightX(_ c: DashLayoutContext, buttons: Bool) -> Double {
        buttons ? c.safe.maxX - c.dp(DashDimens.fabLane) : c.safe.maxX - c.dp(DashDimens.edge)
    }

    /// The speed-limit sign at the top right (no gauge). Without a known limit the frame is empty at the
    /// sign's place.
    static func horizonLimitSign(_ c: DashLayoutContext, hasLimit: Bool, rightX: Double) -> DashSpeedChipLayout {
        let lim = c.dp(DashDimens.limitSign)
        let sign = DashRect(x: rightX - lim, y: c.safe.minY + c.dp(DashDimens.edge), width: lim, height: lim)
        let none = DashRect(x: sign.maxX, y: sign.minY, width: 0, height: 0)
        return DashSpeedChipLayout(frame: hasLimit ? sign : none, gaugeRect: none,
                                   speedFont: c.font(speedSp.landscape, .bold, digits: true), unitFont: c.font(13, .bold),
                                   limitRect: hasLimit ? sign : nil, limitFont: c.font(20, .bold, digits: true))
    }

    /// Whether the cue's turn is close enough for the big card.
    static func horizonNear(_ cue: HudCue) -> Bool {
        guard let m = cue.distanceM else { return false }
        return m <= horizonNearM
    }

    /// The Horizonte turn card, top left, its right edge at most `maxRight`.
    static func horizonTurnCard(_ c: DashLayoutContext, cue: HudCue, road: String, maxRight: Double,
                                language: DashLanguage) -> DashNavCardLayout {
        let x = c.safe.minX + c.dp(DashDimens.edge), y = c.safe.minY + c.dp(DashDimens.edge)
        let lanesFont = c.font(16, .bold)
        guard horizonNear(cue) else {
            // Far: one row — icon, distance, road.
            let padX = c.dp(14), padY = c.dp(10)
            let icon = c.dp(40), gap = c.dp(12), sep = c.dp(12)
            let distFont = c.font(horizonDistanceSp.far, .bold), roadFont = c.font(horizonRoadSp.far, .bold)
            let colMax = max(c.dp(40), maxRight - x - 2 * padX - icon - gap)
            let dist = c.truncate(cue.distanceText, colMax, distFont)
            let distW = c.width(dist, distFont)
            let roadMax = colMax - distW - sep
            let roadText = roadMax >= c.dp(48) ? c.truncate(road, roadMax, roadFont) : ""
            let roadW = roadText.isEmpty ? 0 : c.width(roadText, roadFont)
            let distH = c.lineHeight(distFont), roadH = c.lineHeight(roadFont)
            let rowH = max(icon, distH)
            let frame = DashRect(x: x, y: y, width: 2 * padX + icon + gap + distW + (roadW > 0 ? sep + roadW : 0),
                                 height: 2 * padY + rowH)
            let top = y + padY
            let iconRect = DashRect(x: x + padX, y: top + (rowH - icon) / 2, width: icon, height: icon)
            let distRect = DashRect(x: iconRect.maxX + gap, y: top + (rowH - distH) / 2, width: distW, height: distH)
            // The road's baseline near the distance's: bottom-aligned, lifted by the descent difference.
            let roadRect = DashRect(x: distRect.maxX + sep, y: distRect.maxY - roadH - (distH - roadH) * 0.18,
                                    width: roadW, height: roadH)
            var l = DashNavCardLayout(frame: frame, isBanner: false, iconRect: iconRect, distanceRect: distRect, distanceFont: distFont,
                                      distanceText: dist, roadRect: roadRect, roadFont: roadFont, roadLineCount: 1,
                                      lanesRect: nil, lanesFont: lanesFont, lanesText: nil)
            l.roadText = roadText
            return l
        }
        // Near: the big card.
        let padL = c.dp(16), padT = c.dp(12), padR = c.dp(18), padB = c.dp(12)
        let icon = c.dp(DashDimens.maneuverIcon), gap = c.dp(DashDimens.maneuverGap)
        let distFont = c.font(horizonDistanceSp.near, .bold), roadFont = c.font(horizonRoadSp.near, .bold)
        let thenFont = c.font(16, .bold)
        let colMax = max(c.dp(40), maxRight - x - padL - padR - icon - gap)
        let dist = c.truncate(cue.distanceText, colMax, distFont)
        let roadText = c.truncate(road, colMax, roadFont)
        let distH = c.lineHeight(distFont), roadH = c.lineHeight(roadFont), thenH = c.lineHeight(thenFont)
        var thenLabel: String?, thenText: String?, thenW = 0.0
        let thenIcon = c.dp(22), thenGap = c.dp(6)
        if let next = cue.then {
            let label = language == .es ? "luego" : "then"
            let labelW = c.width(label, thenFont)
            let room = colMax - labelW - 2 * thenGap - thenIcon
            if room >= c.dp(40) {
                let t = c.truncate("\(next.text) · \(next.distanceText)", room, thenFont)
                thenLabel = label; thenText = t
                thenW = labelW + 2 * thenGap + thenIcon + c.width(t, thenFont)
            }
        }
        let colW = min(colMax, max(c.width(dist, distFont), c.width(roadText, roadFont), thenW))
        let thenTop = c.dp(4)
        let colH = distH + roadH + (thenText == nil ? 0 : thenTop + thenH)
        let contentH = max(icon, colH)
        let barGap = c.dp(10), barH = c.dp(6)
        let width = padL + icon + gap + colW + padR
        let frame = DashRect(x: x, y: y, width: width, height: padT + contentH + barGap + barH + padB)
        let top = y + padT
        let iconRect = DashRect(x: x + padL, y: top + (contentH - icon) / 2, width: icon, height: icon)
        let colX = iconRect.maxX + gap, colY = top + (contentH - colH) / 2
        let distRect = DashRect(x: colX, y: colY, width: colW, height: distH)
        let roadRect = DashRect(x: colX, y: distRect.maxY, width: colW, height: roadH)
        var l = DashNavCardLayout(frame: frame, isBanner: false, iconRect: iconRect, distanceRect: distRect, distanceFont: distFont,
                                  distanceText: dist, roadRect: roadRect, roadFont: roadFont, roadLineCount: 1,
                                  lanesRect: nil, lanesFont: lanesFont, lanesText: nil)
        l.roadText = roadText
        l.near = true
        if let thenLabel, let thenText, let next = cue.then {
            let rowY = roadRect.maxY + thenTop
            let labelW = c.width(thenLabel, thenFont)
            l.thenLabel = thenLabel
            l.thenLabelRect = DashRect(x: colX, y: rowY, width: labelW, height: thenH)
            l.thenIconRect = DashRect(x: colX + labelW + thenGap, y: rowY + (thenH - thenIcon) / 2, width: thenIcon, height: thenIcon)
            l.thenDir = next.dir
            let tx = colX + labelW + 2 * thenGap + thenIcon
            l.thenRect = DashRect(x: tx, y: rowY, width: max(0, colX + colW - tx), height: thenH)
            l.thenText = thenText
            l.thenFont = thenFont
        }
        l.countdownRect = DashRect(x: x + padL, y: top + contentH + barGap, width: width - padL - padR, height: barH)
        l.countdownFraction = min(1, max(0, (cue.distanceM ?? horizonNearM) / horizonNearM))
        return l
    }

    /// The Horizonte trip line, bottom left within the left third (the bike's warnings own the bottom centre):
    /// «14:31 llegada · 103 km · 2 h 03» on one line when it fits, else on two («14:31 llegada» / «103 km · 2 h 03»).
    /// Off route, the status line («OFF 95 m»…) goes above it in the warning colour.
    static func horizonTripLine(_ c: DashLayoutContext, metrics mt: HudMetrics, language: DashLanguage,
                                maxRight: Double, label own: String? = nil) -> DashMetricsLayout {
        let padX = c.dp(12), padY = c.dp(8)
        let x = c.safe.minX + c.dp(DashDimens.edge)
        let bottom = c.safe.maxY - c.dp(DashDimens.edge)
        let right = min(maxRight, c.canvas.width / 3)
        let inner = max(c.dp(60), right - x - 2 * padX)
        let bigFont = c.font(22, .bold, digits: true), smallFont = c.font(15, .bold)
        let bigH = c.lineHeight(bigFont), smallH = c.lineHeight(smallFont)
        let arrive = mt.arrive == "—" ? nil : mt.arrive
        let label = own ?? (language == .es ? "llegada" : "arrival")
        let rest = [mt.left, mt.time].filter { $0 != "—" && !$0.isEmpty }.joined(separator: " · ")
        let head = arrive == nil ? rest : " " + label + (rest.isEmpty ? "" : " · " + rest)
        // One line: [arrive (big)][ label · left · time (small)].
        let arriveW = arrive.map { c.width($0, bigFont) } ?? 0
        let headW = c.width(head, smallFont)
        var lines: [[(String, DashFont, DashTextRun.Tone)]] = []
        if arriveW + headW <= inner || arrive == nil {
            var line: [(String, DashFont, DashTextRun.Tone)] = []
            if let arrive { line.append((arrive, bigFont, .primary)) }
            if !head.isEmpty { line.append((arrive == nil ? c.truncate(head, inner, smallFont) : head, smallFont, .secondary)) }
            lines.append(line)
        } else if let arrive {
            lines.append([(arrive, bigFont, .primary), (c.truncate(" " + label, max(0, inner - arriveW), smallFont), smallFont, .secondary)])
            if !rest.isEmpty { lines.append([(c.truncate(rest, inner, smallFont), smallFont, .secondary)]) }
        }
        if mt.statusWarning, !mt.status.isEmpty {
            lines.insert([(c.truncate(mt.status, inner, smallFont), smallFont, .warning)], at: 0)
        }
        // Heights: a line with the big font is bigH tall, else smallH; 2 dp between lines.
        let heights = lines.map { line in line.contains { run in run.1 == bigFont } ? bigH : smallH }
        let lineGap = c.dp(2)
        let contentH = heights.reduce(0, +) + lineGap * Double(max(0, lines.count - 1))
        let widths = lines.map { line in line.reduce(0.0) { sum, run in sum + c.width(run.0, run.1) } }
        let frame = DashRect(x: x, y: bottom - contentH - 2 * padY, width: (widths.max() ?? 0) + 2 * padX,
                             height: contentH + 2 * padY)
        var runs: [DashTextRun] = []
        var y = frame.minY + padY
        for (i, line) in lines.enumerated() {
            var rx = x + padX
            let h = heights[i]
            for (text, font, tone) in line {
                let w = c.width(text, font)
                let fh = c.lineHeight(font)
                // Small runs beside a big one: bottom-aligned, lifted by the descent difference (baselines close).
                let ry = fh < h ? y + h - fh - (h - fh) * 0.18 : y
                runs.append(DashTextRun(text: text, rect: DashRect(x: rx, y: ry, width: w, height: fh), font: font, tone: tone))
                rx += w
            }
            y += h + lineGap
        }
        return DashMetricsLayout(frame: frame, isBar: false, columns: [], statusRect: nil, statusFont: smallFont, runs: runs)
    }
}
