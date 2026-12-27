// SPDX-License-Identifier: AGPL-3.0-or-later
// «Ruta» while navigating (docs/spec/deck.md, design «Deck · Ruta viva»): the whole deck is the road ahead.
// The header — ALTITUD (and where the road climbs to), AHORA (the sky and the temperature here), LLEGADA (the clock
// time, distance and time left) — with «En la moto · Perfil» (the same chart on the dash) and «Lugares». Under it
// the profile (RouteProfileChart, the dash draws the same one): the line coloured by the temperature expected when
// the rider gets there, drawn in on entry (1.8 s); what is behind dimmed; the wet stretch with falling drops; the
// coldest and the warmest points as pills; the refuel ring; the flag; the rider breathing on the line («Tú»); the
// clock times under it. Three cards rise one after the other: the rain, the coldest, the warmest.
// Following a trip with stops the header is the next stop's (PRÓXIMA PARADA, LLEGAS, A CASA, «Paradas»; design
// «DeckViene»), the stops are numbered on the line, the sharp curves are coral and the cards start with what the road
// does next: the climb, the curves, the descent.
// Reduce Motion: no draw-in, still drops, no pulse, no rise.

import SwiftUI
import UIKit
import OpenCfMotoAppModel
import OpenCfMotoCore

/// The design's sizes are for a 702 × 384-pt panel; `u` scales them to the deck.
enum DeckRouteStyle {
    static let label = Color(hex: 0x8A919C)
    static let faint = Color(hex: 0x5D646E)
    static let sub = Color(hex: 0xA3A9B3)
    static let soft = Color(hex: 0xC9CED6)
    static let climb = Color(hex: 0x8FCBFF)
    static let cold = Color(hex: 0x5FB8FF)
    static let coldText = Color(hex: 0x8FCBFF)
    static let coldLabel = Color(hex: 0x9CCBFF)
    static let warm = Color(hex: 0xFF8A3D)
    static let warmText = Color(hex: 0xFFB07A)
    static let warmLabel = Color(hex: 0xFFC08A)
    static let rain = Color(hex: 0x4D9CFF)
    static let drop = Color(hex: 0x7DB8FF)
    static let chipText = Color(hex: 0xBFDCFF)
    static let grid = Color(hex: 0x1A1E24)
    static let blueCard = Color(hex: 0x0B1420)
    static let warmCard = Color(hex: 0x1A1208)
    static let chipFill = Color(hex: 0x0B1A2E)
    static let button = Color(hex: 0x11151A)
    static let amberCard = Color(hex: 0x17130A)
    static let amberLabel = Color(hex: 0xFFCF74)
    static let coral = Color(hex: 0xFF6A62)
    static let coralCard = Color(hex: 0x1C0F0E)
    static let coralLabel = Color(hex: 0xFF9A94)

    static func unit(_ size: CGSize) -> CGFloat {
        min(max(min(size.width / 702, size.height / 384), 0.78), 1.3)
    }
}

struct DeckRouteView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let eco = model.deck.eco
        let insights = eco.insights
        let profile = eco.chartProfile
        let cards = eco.roadCards
        GeometryReader { proxy in
            let u = DeckRouteStyle.unit(proxy.size)
            VStack(alignment: .leading, spacing: 0) {
                DeckRouteHeader(insights: insights, profile: profile, u: u)
                    .frame(height: 94 * u, alignment: .bottom)
                if let insights, let profile {
                    DeckRouteChart(profile: profile, u: u)
                        .frame(maxHeight: .infinity)
                        .accessibilityElement()
                        .accessibilityLabel(Text("Altitude profile of the route, coloured by the expected temperature"))
                    DeckRouteCards(cards: cards, insights: insights, u: u)
                        .frame(height: 94 * u)
                        .padding(.top, 6 * u)
                    if insights.hasWeather {
                        Text("Weather data by Open-Meteo.com")
                            .font(.system(size: 10 * u, weight: .medium))
                            .foregroundStyle(DeckRouteStyle.faint)
                            .frame(maxWidth: .infinity, alignment: .trailing)
                            .padding(.top, 3 * u)
                    }
                } else {
                    DeckEmptyState(symbol: "cloud.sun", title: Text("No altitude or weather for this route yet"),
                                   detail: Text("They come with the trip pack when there is signal."))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    // The curves need no altitude.
                    if !cards.isEmpty {
                        DeckRouteCards(cards: cards, insights: nil, u: u).frame(height: 94 * u)
                    }
                }
            }
        }
    }
}

// MARK: - Header

private struct DeckRouteHeader: View {
    @Environment(AppModel.self) private var model
    let insights: RouteSkyInsights?
    let profile: DashEco.Profile?
    let u: CGFloat

    var body: some View {
        let units = model.fuel.units
        let imperial = units == .imperial
        let deck = model.deck
        let snap = model.navigation.snapshot
        if let next = deck.nextStop { stopHeader(next, units) } else {
        // The three figures keep their room (never «sube a 3.1…»); the gap before the buttons gives first.
        HStack(alignment: .bottom, spacing: 0) {
            HStack(alignment: .bottom, spacing: 30 * u) {
                // ALTITUD · where the road climbs (or drops) to.
                DeckHeadStat(label: Text("Altitude"), u: u) {
                    let altitude = insights?.altitudeM ?? model.ride.lastFix?.altitudeM
                    if let altitude {
                        let v = DashEcoFormat.altitude(altitude, imperial: imperial, language: DeckFormat.language)
                        HStack(alignment: .firstTextBaseline, spacing: 6 * u) {
                            DeckBigNumber(text: v.value, u: u)
                            Text(verbatim: v.unit)
                                .font(.system(size: 18 * u, weight: .semibold))
                                .foregroundStyle(DeckRouteStyle.sub)
                        }
                    } else {
                        DeckBigNumber(text: "—", u: u)
                    }
                } sub: {
                    if let climb = trend(imperial: imperial) {
                        Label {
                            Text(verbatim: climb.text)
                        } icon: {
                            Image(systemName: climb.up ? "arrow.up" : "arrow.down")
                                .font(.system(size: 12 * u, weight: .heavy))
                        }
                        .labelStyle(DeckTightLabelStyle(spacing: 5 * u))
                        .foregroundStyle(DeckRouteStyle.climb)
                    } else {
                        Text(verbatim: " ")
                    }
                }
                // AHORA · the sky here.
                DeckHeadStat(label: Text("Now"), u: u) {
                    HStack(spacing: 10 * u) {
                        if let code = insights?.codeNow {
                            Image(systemName: DeckWeather.symbol(WeatherKind(wmo: code)))
                                .font(.system(size: 26 * u, weight: .semibold))
                                .foregroundStyle(DeckRouteStyle.soft)
                                .accessibilityHidden(true)
                        }
                        DeckBigNumber(text: insights?.tempNowC.map { DeckFormat.temperature($0, units) } ?? "—", u: u)
                    }
                } sub: {
                    if let code = insights?.codeNow {
                        Text(verbatim: DeckWeather.word(WeatherKind(wmo: code)) + " · "
                            + (insights?.rainingNow == true ? String(localized: "wet") : String(localized: "dry")))
                            .foregroundStyle(DeckRouteStyle.sub)
                    } else {
                        Text(verbatim: " ")
                    }
                }
                // LLEGADA · the clock time, then distance and time left.
                DeckHeadStat(label: Text("Arrival"), u: u) {
                    DeckBigNumber(text: profile?.arrival.map { DashEcoFormat.clock($0, timeZone: .current) }
                        ?? NavFormat.formatArrival(snap.tripSecLeft(now: .now)), u: u)
                } sub: {
                    Text(verbatim: left(units, snap))
                        .foregroundStyle(DeckRouteStyle.sub)
                }
            }
            .layoutPriority(1)
            Spacer(minLength: 16 * u)
            HStack(spacing: 10 * u) {
                DeckPlacesButton(u: u) { act(.places) }
                DeckProfileToggle(isOn: deck.eco.showsProfileOnDash, isEnabled: deck.eco.canShowProfile, u: u) {
                    act(.dashProfile)
                }
            }
        }
        }
    }

    /// «PRÓXIMA PARADA · LLEGAS · A CASA» and «Paradas» (design «DeckViene»); the profile's switch keeps only its symbol.
    private func stopHeader(_ next: DeckNextStop, _ units: MapUnits) -> some View {
        func figure(_ m: Double?) -> HomeFigure { m.map { HomeFigure(HomeText.distance($0, units)) } ?? HomeFigure("—") }
        func clock(_ d: Date?) -> String { d.map { DashEcoFormat.clock($0, timeZone: .current) } ?? "—" }
        let deck = model.deck
        return HStack(alignment: .bottom, spacing: 0) {
            HStack(alignment: .bottom, spacing: 30 * u) {
                DeckHeadStat(label: Text("Next stop"), u: u) {
                    let f = figure(next.inM)
                    HStack(alignment: .firstTextBaseline, spacing: 6 * u) {
                        DeckBigNumber(text: f.value, u: u)
                        Text(verbatim: f.unit).font(.system(size: 18 * u, weight: .semibold)).foregroundStyle(DeckRouteStyle.sub)
                    }
                } sub: {
                    // A long name gives way, never the time the plan stays.
                    HStack(spacing: 0) {
                        Text(verbatim: next.name)
                        if let min = next.stayMin { Text(verbatim: " · " + PlanText.stay(min)).fixedSize() }
                    }
                    .foregroundStyle(DeckRouteStyle.sub)
                }
                .frame(maxWidth: 190 * u, alignment: .leading)
                DeckHeadStat(label: Text("Arrive"), u: u) {
                    DeckBigNumber(text: clock(next.arriveAt), u: u)
                } sub: {
                    (next.leaveAt.map { Text("you leave at \(clock($0))") } ?? Text(verbatim: " ")).foregroundStyle(DeckRouteStyle.sub)
                }
                .layoutPriority(1)
                DeckHeadStat(label: next.endIsHome ? Text("Back home") : Text("Arrival"), u: u) {
                    DeckBigNumber(text: clock(next.endAt), u: u)
                } sub: {
                    Text(verbatim: next.endM.map { HomeText.distance($0, units) } ?? " ").foregroundStyle(DeckRouteStyle.sub)
                }
                .layoutPriority(1)
            }
            .layoutPriority(1)
            Spacer(minLength: 12 * u)
            HStack(spacing: 10 * u) {
                DeckProfileToggle(isOn: deck.eco.showsProfileOnDash, isEnabled: deck.eco.canShowProfile, isCompact: true, u: u) { act(.dashProfile) }
                Button { act(.stops) } label: {
                    HStack(spacing: 9 * u) {
                        Image(systemName: "arrow.up.arrow.down").font(.system(size: 17 * u, weight: .bold)).foregroundStyle(DeckRouteStyle.soft)
                        Text("Stops").font(.system(size: 15 * u, weight: .bold)).foregroundStyle(Theme.text).lineLimit(1).minimumScaleFactor(0.8)
                    }
                    .frame(width: 124 * u, height: 66 * u)
                    .background(DeckRouteStyle.button, in: RoundedRectangle(cornerRadius: 20 * u, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 20 * u, style: .continuous).strokeBorder(Color.white.opacity(0.08), lineWidth: 1))
                }
                .buttonStyle(DeckRoutePressStyle())
            }
        }
    }

    private func act(_ action: DeckAction) {
        DeckHaptics.tap()
        model.deck.perform(action)
    }

    /// «sube a 3.120 m» when the road climbs ≥ 150 m ahead, else «baja a 1.450 m» when it drops as much.
    private func trend(imperial: Bool) -> (up: Bool, text: String)? {
        guard let insights else { return nil }
        func alt(_ m: Double) -> String {
            let v = DashEcoFormat.altitude(m, imperial: imperial, language: DeckFormat.language)
            return "\(v.value) \(v.unit)"
        }
        if let top = insights.climbsTo?.elevationM { return (true, String(localized: "climbs to \(alt(top))")) }
        let here = insights.altitudeM ?? insights.profile.first { $0.alongM >= insights.doneM }?.elevationM
        let ahead = insights.profile.filter { $0.alongM >= insights.doneM }
        if let here, let low = ahead.min(by: { $0.elevationM < $1.elevationM }), low.elevationM <= here - 150 {
            return (false, String(localized: "drops to \(alt(low.elevationM))"))
        }
        return nil
    }

    /// «128 km · 2 h 18».
    private func left(_ units: MapUnits, _ snap: NavSnapshot) -> String {
        var parts: [String] = []
        if let m = snap.progress?.remainM { parts.append(DeckFormat.distance(m, units)) }
        if let s = snap.tripSecLeft(now: .now) { parts.append(DeckFormat.duration(s)) }
        return parts.isEmpty ? " " : parts.joined(separator: " · ")
    }
}

private struct DeckHeadStat<Value: View, Sub: View>: View {
    let label: Text
    let u: CGFloat
    @ViewBuilder var value: () -> Value
    @ViewBuilder var sub: () -> Sub

    var body: some View {
        VStack(alignment: .leading, spacing: 6 * u) {
            label
                .font(.system(size: 11.5 * u, weight: .medium, design: .monospaced))
                .tracking(1.8 * u)
                .textCase(.uppercase)
                .foregroundStyle(DeckRouteStyle.label)
            value()
            sub()
                .font(.system(size: 13 * u, weight: .semibold))
                .minimumScaleFactor(0.8)
        }
        .lineLimit(1)
        .accessibilityElement(children: .combine)
    }
}

private struct DeckBigNumber: View {
    let text: String
    let u: CGFloat

    var body: some View {
        Text(verbatim: text)
            .font(.system(size: 46 * u, weight: .bold))
            .tracking(-1.4 * u)
            .monospacedDigit()
            .contentTransition(.numericText())
            .foregroundStyle(Theme.text)
            .minimumScaleFactor(0.6)
    }
}

private struct DeckTightLabelStyle: LabelStyle {
    let spacing: CGFloat
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: spacing) { configuration.icon; configuration.title }
    }
}

/// «En la moto · Perfil»: the same chart on the dash, or the map back.
private struct DeckProfileToggle: View {
    let isOn: Bool
    let isEnabled: Bool
    /// Only the screen: the words give their room to the next stop.
    var isCompact = false
    let u: CGFloat
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12 * u) {
                Image(systemName: "display")
                    .font(.system(size: 24 * u, weight: .semibold))
                    .foregroundStyle(isOn ? Theme.brand : DeckRouteStyle.sub)
                if !isCompact { VStack(alignment: .leading, spacing: 2 * u) {
                    Text("On the bike")
                        .font(.system(size: 14 * u, weight: .bold))
                        .foregroundStyle(Theme.text)
                    Text(isOn ? LocalizedStringKey("Profile") : LocalizedStringKey("Map"))
                        .font(.system(size: 12.5 * u, weight: .semibold))
                        .foregroundStyle(isOn ? Theme.brand : DeckRouteStyle.sub)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.8) }
            }
            .padding(.horizontal, isCompact ? 0 : 16 * u)
            .frame(width: (isCompact ? 62 : 150) * u, height: 66 * u, alignment: isCompact ? .center : .leading)
            .background(isOn ? Theme.brand.opacity(0.08) : DeckRouteStyle.button,
                        in: RoundedRectangle(cornerRadius: 20 * u, style: .continuous))
            .overlay {
                if isOn {
                    RoundedRectangle(cornerRadius: 20 * u, style: .continuous)
                        .strokeBorder(Theme.brand.opacity(0.65), lineWidth: 1.5)
                }
            }
            .animation(.snappy(duration: 0.25), value: isOn)
        }
        .buttonStyle(DeckRoutePressStyle())
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1 : 0.4)
        .accessibilityLabel(Text("Profile on the dash"))
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// «Lugares»: home, favourites, nearby, recent — and Recalculate / End.
private struct DeckPlacesButton: View {
    let u: CGFloat
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 5 * u) {
                Image(systemName: "star.fill")
                    .font(.system(size: 22 * u, weight: .bold))
                    .foregroundStyle(Theme.brand)
                Text("Places")
                    .font(.system(size: 12.5 * u, weight: .bold))
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .frame(width: 80 * u, height: 66 * u)
            .background(DeckRouteStyle.button, in: RoundedRectangle(cornerRadius: 20 * u, style: .continuous))
        }
        .buttonStyle(DeckRoutePressStyle())
    }
}

struct DeckRoutePressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .brightness(configuration.isPressed ? -0.12 : 0)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
    }
}

// MARK: - The chart

/// The road's altitude and weather. The deck draws it large with its labels; Home's strip leaves them out (`.dash`).
struct DeckRouteChart: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let profile: DashEco.Profile
    let u: CGFloat
    var style: RouteProfileChart.Style = .deck
    var showTimes = true
    /// The line drawn so far (0 → 1 on entry).
    @State private var drawn: CGFloat = 0

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            if let l = layout(size) {
                let stops = DeckChartPaint.stops(l, width: size.width)
                ZStack(alignment: .topLeading) {
                    Canvas { ctx, _ in DeckChartPaint.under(ctx, l, size: size, stops: stops, u: u) }
                        .accessibilityHidden(true)
                    DeckChartLine(points: l.curve.map { CGPoint(x: $0.x, y: $0.y) })
                        .trim(from: 0, to: drawn)
                        .stroke(LinearGradient(stops: stops, startPoint: .leading, endPoint: .trailing),
                                style: StrokeStyle(lineWidth: 3.5 * u, lineCap: .round, lineJoin: .round))
                    TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reduceMotion)) { timeline in
                        Canvas { ctx, _ in
                            DeckChartPaint.over(ctx, l, size: size, u: u,
                                                t: reduceMotion ? nil : timeline.date.timeIntervalSinceReferenceDate)
                        }
                    }
                    .accessibilityHidden(true)
                }
                .frame(width: size.width, height: size.height)
            }
        }
        .onAppear {
            guard drawn < 1 else { return }
            if reduceMotion {
                drawn = 1
            } else {
                withAnimation(.timingCurve(0.3, 0, 0.2, 1, duration: 1.8)) { drawn = 1 }
            }
        }
    }

    private func layout(_ size: CGSize) -> RouteProfileChart.Layout? {
        let imperial = model.fuel.units == .imperial
        let you = String(localized: "You")
        return RouteProfileChart.layout(
            profile, in: DashRect(x: 0, y: 0, width: size.width, height: size.height), unit: u, style: style,
            showTimes: showTimes,
            imperial: imperial, you: you,
            clock: { DashEcoFormat.clock($0, timeZone: .current) },
            temperature: { DashEcoFormat.temperature($0, imperial: imperial) },
            altitude: { m in
                let v = DashEcoFormat.altitude(m, imperial: imperial, language: DeckFormat.language)
                return "\(v.value) \(v.unit)"
            },
            textWidth: { text, small in
                let font = UIFont.systemFont(ofSize: (small ? 11 : 13) * u, weight: small ? .semibold : .bold)
                return Double((text as NSString).size(withAttributes: [.font: font]).width)
            })
    }
}

private struct DeckChartLine: Shape {
    let points: [CGPoint]

    func path(in rect: CGRect) -> Path {
        var p = Path()
        guard let first = points.first else { return p }
        p.move(to: first)
        for q in points.dropFirst() { p.addLine(to: q) }
        return p
    }
}

/// The chart's layers, in the design's order.
private enum DeckChartPaint {
    /// The temperature along the line as gradient stops across the chart's width (amber without a forecast).
    static func stops(_ l: RouteProfileChart.Layout, width: CGFloat) -> [Gradient.Stop] {
        guard width > 0, let x0 = l.curve.first?.x, let x1 = l.curve.last?.x, x1 > x0,
              l.stops.contains(where: { $0.tempC != nil }) else {
            return [Gradient.Stop(color: Theme.brand, location: 0), Gradient.Stop(color: Theme.brand, location: 1)]
        }
        var last = l.stops.first { $0.tempC != nil }?.tempC
        return l.stops.map { s in
            if let t = s.tempC { last = t }
            let x = x0 + (x1 - x0) * s.fraction
            return Gradient.Stop(color: DeckFormat.temperatureColor(last), location: CGFloat(min(1.0, max(0.0, x / Double(width)))))
        }
    }

    static func cg(_ p: DashPoint) -> CGPoint { CGPoint(x: p.x, y: p.y) }
    static func cg(_ r: DashRect) -> CGRect { CGRect(x: r.x, y: r.y, width: r.width, height: r.height) }

    /// Under the line: dashed levels, the wet band, the coloured area fading to black.
    static func under(_ ctx: GraphicsContext, _ l: RouteProfileChart.Layout, size: CGSize, stops: [Gradient.Stop],
                      u: CGFloat) {
        let x0 = l.curve.first?.x ?? 0, x1 = l.curve.last?.x ?? Double(size.width)
        for g in l.grid {
            var line = Path()
            line.move(to: CGPoint(x: x0, y: g.y))
            line.addLine(to: CGPoint(x: x1, y: g.y))
            ctx.stroke(line, with: .color(DeckRouteStyle.grid), style: StrokeStyle(lineWidth: 1, dash: [3 * u, 5 * u]))
        }
        if let band = l.rainBand {
            ctx.fill(Path(roundedRect: cg(band), cornerRadius: 6 * u), with: .color(DeckRouteStyle.rain.opacity(0.12)))
        }
        let area = Self.area(l)
        let faded = stops.map { Gradient.Stop(color: $0.color.opacity(0.34), location: $0.location) }
        ctx.fill(area, with: .linearGradient(Gradient(stops: faded), startPoint: .zero, endPoint: CGPoint(x: size.width, y: 0)))
        // The design's fade to black (0 → 75 %) on its black page; here only inside the area, so a cover's tint
        // behind the deck shows around the chart instead of a dark box.
        let top: CGFloat = l.plot.minY + 10 * u
        let bottom: CGFloat = l.plot.maxY + 4 * u
        var fade = ctx
        fade.clip(to: area)
        fade.fill(Path(CGRect(x: 0, y: top, width: size.width, height: bottom - top)),
                  with: .linearGradient(Gradient(colors: [.black.opacity(0), .black.opacity(0.75)]),
                                        startPoint: CGPoint(x: 0, y: top), endPoint: CGPoint(x: 0, y: bottom)))
    }

    /// Under the line, down to the plot's floor.
    static func area(_ l: RouteProfileChart.Layout) -> Path {
        var area = Path()
        if let first = l.curve.first, let last = l.curve.last {
            area.move(to: CGPoint(x: first.x, y: l.plot.maxY))
            for p in l.curve { area.addLine(to: cg(p)) }
            area.addLine(to: CGPoint(x: last.x, y: l.plot.maxY))
            area.closeSubpath()
        }
        return area
    }

    /// Over the line: what is behind dimmed, the drops, the levels' labels, the pills and rings, the flag, the rider,
    /// the clock times. `t` animates the drops and the rider's pulse (nil: Reduce Motion, all still).
    static func over(_ ctx: GraphicsContext, _ l: RouteProfileChart.Layout, size: CGSize, u: CGFloat, t: TimeInterval?) {
        // Behind the rider: the line and its area dimmed by 58 % (the design's black veil), as one layer so the
        // line's lower half is not dimmed twice, and only there so a cover's tint behind the deck stays even.
        if l.doneX > 0, let first = l.curve.first {
            var past = ctx
            past.clip(to: Path(CGRect(x: 0, y: 0, width: l.doneX, height: l.plot.maxY + 4 * u)))
            past.opacity = 0.58
            past.drawLayer { layer in
                layer.fill(Self.area(l), with: .color(.black))
                var line = Path()
                line.move(to: cg(first))
                for p in l.curve.dropFirst() { line.addLine(to: cg(p)) }
                layer.stroke(line, with: .color(.black), style: StrokeStyle(lineWidth: 5 * u, lineCap: .round, lineJoin: .round))
            }
        }
        // The sharp curves ahead.
        for bend in l.bends {
            var line = Path()
            line.addLines(bend.map(cg))
            ctx.stroke(line, with: .color(DeckRouteStyle.coral), style: StrokeStyle(lineWidth: 7 * u, lineCap: .round, lineJoin: .round))
        }
        // Rain falling in the wet band.
        if let band = l.rainBand { drops(ctx, cg(band), u: u, t: t) }
        // Altitude levels.
        for g in l.grid {
            ctx.draw(Text(verbatim: g.label).font(.system(size: 10.5 * u, weight: .semibold)).foregroundStyle(DeckRouteStyle.faint),
                     at: CGPoint(x: (l.curve.first?.x ?? 0) + 4 * u, y: g.y - 4 * u), anchor: .bottomLeading)
        }
        // Pills: rain chip, cold, warm (the «Tú» pill goes with the rider, on top).
        for pill in l.pills where pill.kind != .you {
            let r = cg(pill.rect)
            switch pill.kind {
            case .rain:
                let shape = Path(roundedRect: r, cornerRadius: r.height / 2)
                ctx.fill(shape, with: .color(DeckRouteStyle.chipFill))
                ctx.stroke(shape, with: .color(DeckRouteStyle.rain), lineWidth: 1.5)
                var drop = ctx.resolve(Image(systemName: "drop.fill"))
                drop.shading = .color(DeckRouteStyle.drop)
                ctx.draw(drop, in: CGRect(x: r.minX + 10 * u, y: r.midY - 6.5 * u, width: 10 * u, height: 13 * u))
                ctx.draw(Text(verbatim: pill.text).font(.system(size: 12 * u, weight: .bold)).foregroundStyle(DeckRouteStyle.chipText),
                         at: CGPoint(x: r.minX + 26 * u, y: r.midY), anchor: .leading)
            case .cold, .warm:
                let fill = pill.kind == .cold ? DeckRouteStyle.cold : DeckRouteStyle.warm
                let ink = pill.kind == .cold ? Color(hex: 0x04121F) : Color(hex: 0x1F0D00)
                ctx.fill(Path(roundedRect: r, cornerRadius: r.height / 2), with: .color(fill))
                ctx.draw(Text(verbatim: pill.text).font(.system(size: 15 * u, weight: .heavy)).foregroundStyle(ink),
                         at: CGPoint(x: r.midX, y: r.midY), anchor: .center)
                if let a = pill.anchor { ring(ctx, cg(a), radius: 5 * u, color: fill, width: 2.5 * u) }
            case .you:
                break
            }
        }
        // The refuel pick.
        if let f = l.fuel {
            ring(ctx, cg(f), radius: 12 * u, color: Theme.brand, width: 2 * u)
            var icon = ctx.resolve(Image(systemName: "fuelpump.fill"))
            icon.shading = .color(Theme.brand)
            ctx.draw(icon, in: CGRect(x: f.x - 7 * u, y: f.y - 7 * u, width: 14 * u, height: 14 * u))
        }
        // The stops of the trip, with their number.
        for s in l.tripStops {
            let c = cg(s.at), r = RouteProfileChart.stopRadius * u
            let disc = Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
            ctx.stroke(disc, with: .color(.black), lineWidth: 4 * u)
            ctx.fill(disc, with: .color(Theme.text))
            ctx.draw(Text(verbatim: "\(s.number)").font(.system(size: 14 * u, weight: .heavy)).foregroundStyle(.black), at: c, anchor: .center)
        }
        // The flag at the end.
        if let flag = l.flag {
            let x: CGFloat = flag.x - 6 * u
            let base: CGFloat = flag.y
            let top: CGFloat = max(CGFloat(l.plot.minY), base - 23 * u)
            var pole = Path()
            pole.move(to: CGPoint(x: x, y: base))
            pole.addLine(to: CGPoint(x: x, y: top))
            ctx.stroke(pole, with: .color(Theme.text), style: StrokeStyle(lineWidth: 2 * u, lineCap: .round))
            var cloth = Path()
            cloth.move(to: CGPoint(x: x, y: top))
            cloth.addLine(to: CGPoint(x: x + 11 * u, y: top))
            cloth.addLine(to: CGPoint(x: x + 8 * u, y: top + 4 * u))
            cloth.addLine(to: CGPoint(x: x + 11 * u, y: top + 8 * u))
            cloth.addLine(to: CGPoint(x: x, y: top + 8 * u))
            cloth.closeSubpath()
            ctx.fill(cloth, with: .color(Theme.text))
        }
        // The rider: the line down, «Tú», the pulse, the dot.
        var stem = Path()
        stem.move(to: CGPoint(x: l.doneX, y: l.plot.minY))
        stem.addLine(to: CGPoint(x: l.doneX, y: l.plot.maxY + 2 * u))
        ctx.stroke(stem, with: .color(Theme.text.opacity(0.55)), lineWidth: 1.5)
        if let you = l.pills.first(where: { $0.kind == .you }) {
            let r = cg(you.rect)
            ctx.fill(Path(roundedRect: r, cornerRadius: r.height / 2), with: .color(Theme.text))
            ctx.draw(Text(verbatim: you.text).font(.system(size: 12 * u, weight: .heavy)).foregroundStyle(.black),
                     at: CGPoint(x: r.midX, y: r.midY), anchor: .center)
        }
        let rider = cg(l.rider), r = 7 * u
        if let t {
            // 2-s pulse: ×1 → ×3.4, fading out (ease-out).
            let p = t.truncatingRemainder(dividingBy: 2) / 2
            let e = 1 - (1 - p) * (1 - p)
            let pr = r * (1 + 2.4 * e)
            ctx.fill(Path(ellipseIn: CGRect(x: rider.x - pr, y: rider.y - pr, width: 2 * pr, height: 2 * pr)),
                     with: .color(Theme.text.opacity(0.75 * (1 - e))))
        }
        let dot = Path(ellipseIn: CGRect(x: rider.x - r, y: rider.y - r, width: 2 * r, height: 2 * r))
        ctx.stroke(dot, with: .color(.black), lineWidth: 6 * u)
        ctx.fill(dot, with: .color(Theme.text))
        // The clock times.
        if let y = l.timesY {
            for label in l.times {
                ctx.draw(Text(verbatim: label.text).font(.system(size: 11 * u, weight: .semibold))
                    .foregroundStyle(label.isNow ? Theme.text : DeckRouteStyle.label),
                         at: CGPoint(x: label.x, y: y), anchor: label.trailing ? .trailing : .center)
            }
        }
    }

    static func ring(_ ctx: GraphicsContext, _ c: CGPoint, radius: CGFloat, color: Color, width: CGFloat) {
        let circle = Path(ellipseIn: CGRect(x: c.x - radius, y: c.y - radius, width: 2 * radius, height: 2 * radius))
        ctx.fill(circle, with: .color(.black))
        ctx.stroke(circle, with: .color(color), lineWidth: width)
    }

    /// The design's eight drops (x across a 48.6-unit band, start y, phase), repeated across a wider band; each falls
    /// 150 units in 1.1 s, fading in over the first quarter and out over the rest.
    private static let dropPattern: [(x: Double, y: Double, phase: Double)] = [
        (0.12, 30, 0.1), (0.31, 70, 0.5), (0.49, 44, 0.8), (0.68, 96, 0.3),
        (0.86, 58, 0.65), (0.21, 120, 0.95), (0.60, 140, 0.2), (0.95, 110, 0.4),
    ]

    static func drops(_ ctx: GraphicsContext, _ band: CGRect, u: CGFloat, t: TimeInterval?) {
        var inner = ctx
        inner.clip(to: Path(band))
        let cell = 48.6 * u
        let groups = max(1, Int((band.width / cell).rounded()))
        let w = band.width / CGFloat(groups)
        for g in 0 ..< groups {
            for d in dropPattern {
                let x = band.minX + w * (CGFloat(g) + d.x)
                var dy: CGFloat = 0, alpha = 0.7
                if let t {
                    let p = (t + d.phase).truncatingRemainder(dividingBy: 1.1) / 1.1
                    dy = (-30 + 150 * p) * u
                    alpha = p < 0.25 ? 0.95 * p / 0.25 : 0.95 * (1 - (p - 0.25) / 0.75)
                }
                let y = band.minY + (d.y - 6) * u + dy
                var line = Path()
                line.move(to: CGPoint(x: x, y: y))
                line.addLine(to: CGPoint(x: x - 3 * u, y: y + 10 * u))
                inner.stroke(line, with: .color(DeckRouteStyle.drop.opacity(alpha)),
                             style: StrokeStyle(lineWidth: 2 * u, lineCap: .round))
            }
        }
    }
}

// MARK: - The three cards

private struct DeckRouteCards: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// What the road does next, then the weather (EcoModel.roadCards).
    let cards: [DeckRoadCard]
    let insights: RouteSkyInsights?
    let u: CGFloat
    @State private var shown = false

    var body: some View {
        let units = model.fuel.units
        HStack(spacing: 12 * u) {
            ForEach(Array(cards.enumerated()), id: \.offset) { i, card in
                self.card(card, units).modifier(DeckRise(shown: shown, delay: 0.2 + 0.1 * Double(i), u: u, reduceMotion: reduceMotion))
            }
        }
        .onAppear { shown = true }
    }

    @ViewBuilder private func card(_ card: DeckRoadCard, _ units: MapUnits) -> some View {
        switch card {
        case let .slope(isClimb, inM, heightM, lengthM, gradePct):
            slopeCard(isClimb, inM, heightM, lengthM, gradePct, units)
        case let .curves(inM, count, lengthM, on):
            curvesCard(inM, count, lengthM, on, units)
        case .rain: if let insights { rainCard(insights, units) }
        case .cold: if let insights { coldCard(insights, units) }
        case .warm: if let insights { warmCard(insights, units) }
        case .high: if let insights { highCard(insights, units) }
        }
    }

    /// «SUBIDA EN 4 KM · 640 m · En 9 km, al 7 % de media»; on it, what is left.
    private func slopeCard(_ isClimb: Bool, _ inM: Double, _ heightM: Double, _ lengthM: Double, _ gradePct: Double, _ units: MapUnits) -> some View {
        let isOn = inM <= 0
        let away = HomeText.distance(inM, units), length = HomeText.distance(lengthM, units)
        let h = DashEcoFormat.altitude((heightM / 10).rounded() * 10, imperial: units == .imperial, language: DeckFormat.language)
        let grade = "\(Int(abs(gradePct).rounded()))" + (DeckFormat.language == .es ? " %" : "%")
        let title = isClimb ? (isOn ? Text("Climbing") : Text("Climb in \(away)")) : (isOn ? Text("Going down") : Text("Descent in \(away)"))
        let sub = isClimb ? (isOn ? Text("\(length) left, \(grade) on average") : Text("Over \(length), \(grade) on average"))
            : (isOn ? Text("\(length) left, use the engine brake") : Text("Over \(length), use the engine brake"))
        return DeckRouteCard(title: title, glyph: isClimb ? .climb : .descent, iconTint: DeckRouteStyle.amberLabel, labelTint: DeckRouteStyle.amberLabel,
                             fill: DeckRouteStyle.amberCard, stroke: Theme.brand.opacity(0.4), u: u) {
            Text(verbatim: "\(h.value) \(h.unit)").modifier(DeckCardValue(u: u))
            sub.modifier(DeckCardSub(u: u))
        }
    }

    /// «CURVAS EN 39 KM · 5 seguidas · En la bajada».
    private func curvesCard(_ inM: Double, _ count: Int, _ lengthM: Double, _ on: Bool?, _ units: MapUnits) -> some View {
        DeckRouteCard(title: Text("Curves in \(HomeText.distance(inM, units))"), glyph: .curves, iconTint: DeckRouteStyle.coralLabel,
                      labelTint: DeckRouteStyle.coralLabel, fill: DeckRouteStyle.coralCard, stroke: DeckRouteStyle.coral.opacity(0.45), u: u) {
            (count > 1 ? Text("\(count) in a row") : Text("Sharp curve")).modifier(DeckCardValue(u: u))
            (on.map { $0 ? Text("On the way up") : Text("On the way down") } ?? (count > 1 ? Text("Over \(HomeText.distance(lengthM, units))") : Text("Slow down")))
                .modifier(DeckCardSub(u: u))
        }
    }

    @ViewBuilder private func rainCard(_ insights: RouteSkyInsights, _ units: MapUnits) -> some View {
        if let rain = insights.rain {
            DeckRouteCard(title: Text("Rain"), icon: "drop.fill", iconTint: DeckRouteStyle.drop, labelTint: DeckRouteStyle.coldLabel,
                          fill: DeckRouteStyle.blueCard, stroke: DeckRouteStyle.rain.opacity(0.35), u: u) {
                if rain.inM <= 0 {
                    Text("Now").modifier(DeckCardValue(u: u))
                    Text(verbatim: String(localized: "until \(DeckFormat.clock(rain.endTime))") + " · " + DeckWeather.intensity(rain.intensity))
                        .modifier(DeckCardSub(u: u))
                } else {
                    Text("in \(DeckFormat.distance(rain.inM, units))").modifier(DeckCardValue(u: u))
                    Text(verbatim: [DeckFormat.clock(rain.startTime), "\(max(1, Int((rain.durationSec / 60).rounded()))) min",
                                    DeckWeather.intensity(rain.intensity)].joined(separator: " · "))
                        .modifier(DeckCardSub(u: u))
                }
            }
        } else if insights.hasWeather {
            DeckRouteCard(title: Text("Rain"), icon: "sun.max.fill", iconTint: DeckRouteStyle.sub, labelTint: DeckRouteStyle.label,
                          fill: DeckRouteStyle.button, stroke: Color.white.opacity(0.06), u: u) {
                Text("Dry").modifier(DeckCardValue(u: u))
                Text("No rain on the route").modifier(DeckCardSub(u: u))
            }
        } else {
            DeckRouteCard(title: Text("Weather"), icon: "cloud", iconTint: DeckRouteStyle.sub, labelTint: DeckRouteStyle.label,
                          fill: DeckRouteStyle.button, stroke: Color.white.opacity(0.06), u: u) {
                Text(verbatim: "—").modifier(DeckCardValue(u: u))
                Text("No forecast yet").modifier(DeckCardSub(u: u))
            }
        }
    }

    @ViewBuilder private func coldCard(_ insights: RouteSkyInsights, _ units: MapUnits) -> some View {
        DeckRouteCard(title: Text("Coldest"), icon: "thermometer.low", iconTint: DeckRouteStyle.cold,
                      labelTint: DeckRouteStyle.coldLabel, fill: DeckRouteStyle.blueCard,
                      stroke: DeckRouteStyle.cold.opacity(0.35), u: u) {
            if let spot = insights.coldest, let t = spot.tempC {
                HStack(alignment: .firstTextBaseline, spacing: 8 * u) {
                    Text(verbatim: DeckFormat.temperature(t, units)).modifier(DeckCardValue(u: u, tint: DeckRouteStyle.coldText))
                    Text("in \(DeckFormat.duration(Int(max(0, spot.time - insights.now))))")
                        .font(.system(size: 14 * u, weight: .semibold))
                        .foregroundStyle(DeckRouteStyle.soft)
                }
                Text(verbatim: DeckWeather.ahead(spot, units)).modifier(DeckCardSub(u: u))
            } else {
                Text(verbatim: "—").modifier(DeckCardValue(u: u))
            }
        }
    }

    @ViewBuilder private func warmCard(_ insights: RouteSkyInsights, _ units: MapUnits) -> some View {
        DeckRouteCard(title: Text("Warmest"), icon: "sun.max.fill", iconTint: DeckRouteStyle.warm,
                      labelTint: DeckRouteStyle.warmLabel, fill: DeckRouteStyle.warmCard,
                      stroke: DeckRouteStyle.warm.opacity(0.35), u: u) {
            if let spot = insights.warmest, let t = spot.tempC {
                HStack(alignment: .firstTextBaseline, spacing: 8 * u) {
                    Text(verbatim: DeckFormat.temperature(t, units)).modifier(DeckCardValue(u: u, tint: DeckRouteStyle.warmText))
                    Text("at \(DeckFormat.clock(spot.time))")
                        .font(.system(size: 14 * u, weight: .semibold))
                        .foregroundStyle(DeckRouteStyle.soft)
                }
                Text(verbatim: DeckWeather.ahead(spot, units)).modifier(DeckCardSub(u: u))
            } else {
                Text(verbatim: "—").modifier(DeckCardValue(u: u))
            }
        }
    }

    /// Without a forecast: the highest point ahead.
    @ViewBuilder private func highCard(_ insights: RouteSkyInsights, _ units: MapUnits) -> some View {
        DeckRouteCard(title: Text("Highest"), icon: "mountain.2.fill", iconTint: DeckRouteStyle.soft,
                      labelTint: DeckRouteStyle.label, fill: DeckRouteStyle.button, stroke: Color.white.opacity(0.06), u: u) {
            if let spot = insights.highest, let e = spot.elevationM {
                let v = DashEcoFormat.altitude(e, imperial: units == .imperial, language: DeckFormat.language)
                Text(verbatim: "\(v.value) \(v.unit)").modifier(DeckCardValue(u: u))
                Text("\(DeckFormat.distance(spot.inM, units)) ahead").modifier(DeckCardSub(u: u))
            } else {
                Text(verbatim: "—").modifier(DeckCardValue(u: u))
            }
        }
    }
}

private struct DeckRouteCard<Content: View>: View {
    let title: Text
    var icon = ""
    /// One of the design's own icons instead of an SF Symbol.
    var glyph: DeckGlyph.Kind?
    let iconTint: Color
    let labelTint: Color
    let fill: Color
    let stroke: Color
    let u: CGFloat
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 6 * u) {
            HStack(spacing: 7 * u) {
                if let glyph {
                    DeckGlyph(kind: glyph, size: 15 * u).foregroundStyle(iconTint)
                } else {
                    Image(systemName: icon)
                        .font(.system(size: 13 * u, weight: .bold))
                        .foregroundStyle(iconTint)
                }
                title
                    .font(.system(size: 11 * u, weight: .bold, design: .monospaced))
                    .tracking(1.5 * u)
                    .textCase(.uppercase)
                    .foregroundStyle(labelTint)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            content()
        }
        .padding(.vertical, 13 * u)
        .padding(.horizontal, 16 * u)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(fill, in: RoundedRectangle(cornerRadius: 22 * u, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22 * u, style: .continuous).strokeBorder(stroke, lineWidth: 1))
        .accessibilityElement(children: .combine)
    }
}

private struct DeckCardValue: ViewModifier {
    let u: CGFloat
    var tint: Color = Theme.text
    func body(content: Content) -> some View {
        content
            .font(.system(size: 28 * u, weight: .bold))
            .tracking(-0.5 * u)
            .monospacedDigit()
            .foregroundStyle(tint)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
    }
}

private struct DeckCardSub: ViewModifier {
    let u: CGFloat
    func body(content: Content) -> some View {
        content
            .font(.system(size: 12.5 * u, weight: .semibold))
            .foregroundStyle(DeckRouteStyle.sub)
            .lineLimit(1)
            .minimumScaleFactor(0.75)
    }
}

/// The cards rise one after the other (0.6 s ease-out, 10 units).
private struct DeckRise: ViewModifier {
    let shown: Bool
    let delay: Double
    let u: CGFloat
    let reduceMotion: Bool
    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .offset(y: shown || reduceMotion ? 0 : 10 * u)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.6).delay(delay), value: shown)
    }
}

// MARK: - Words for the sky

enum DeckWeather {
    static func symbol(_ kind: WeatherKind) -> String {
        switch kind {
        case .clear: return "sun.max.fill"
        case .partlyCloudy: return "cloud.sun.fill"
        case .cloudy: return "cloud.fill"
        case .fog: return "cloud.fog.fill"
        case .drizzle: return "cloud.drizzle.fill"
        case .rain: return "cloud.rain.fill"
        case .snow: return "cloud.snow.fill"
        case .storm: return "cloud.bolt.rain.fill"
        }
    }

    static func word(_ kind: WeatherKind) -> String {
        switch kind {
        case .clear: return String(localized: "Clear sky")
        case .partlyCloudy: return String(localized: "Partly cloudy")
        case .cloudy: return String(localized: "Cloudy")
        case .fog: return String(localized: "Fog")
        case .drizzle: return String(localized: "Drizzle")
        case .rain: return String(localized: "Rain")
        case .snow: return String(localized: "Snow")
        case .storm: return String(localized: "Storm")
        }
    }

    static func intensity(_ i: RouteSkyRain.Intensity) -> String {
        switch i {
        case .light: return String(localized: "light")
        case .moderate: return String(localized: "moderate")
        case .heavy: return String(localized: "heavy")
        }
    }

    /// «a 17 km · 3.120 m»: how far ahead, and how high.
    static func ahead(_ spot: RouteSkySpot, _ units: MapUnits) -> String {
        let ahead = String(localized: "\(DeckFormat.distance(spot.inM, units)) ahead")
        guard let e = spot.elevationM else { return ahead }
        let v = DashEcoFormat.altitude(e, imperial: units == .imperial, language: DeckFormat.language)
        return "\(ahead) · \(v.value) \(v.unit)"
    }
}
