// SPDX-License-Identifier: AGPL-3.0-or-later
// The deck's living panel (docs/spec/deck.md, «Un solo ser»): the subject the dash shows, in more depth.
// «Mapa»: a wider map with the dash's frame in amber. «Ruta»: the altitude and the weather of the road ahead (the
// trip pack's stored sky, read again as the rider moves). «Música»: the cover and, stopped, the song's own lyrics.
// «Gasolina»: the range and where to refuel. Paused: what waits ahead and whether the trip is ready to go on.
// Everything is read from the app model; nothing here asks the network.

import SwiftUI
import UIKit
import OpenCfMotoAppModel
import OpenCfMotoCore

struct DeckLivePanel: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let page: DeckPage

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            DeckGlanceStrip()
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .id(contentID)
                .transition(reduceMotion ? .opacity
                                         : .asymmetric(insertion: .opacity.combined(with: .offset(y: 12)), removal: .opacity))
            if model.navigation.typeOnPhoneRequested {
                Label("Bike search open — leave the deck to type", systemImage: "keyboard")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.brand)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(14)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .animation(reduceMotion ? nil : .snappy(duration: 0.3), value: contentID)
    }

    @ViewBuilder private var content: some View {
        switch page {
        case let .paused(info, _):
            DeckPausePanel(info: info)
        default:
            switch model.deck.view {
            case .map: DeckMapPanel()
            case .route: DeckRoutePanel()
            case .music: DeckMusicPanel()
            case .fuel: DeckFuelPanel()
            }
        }
    }

    private var contentID: String {
        if case .paused = page { return "paused" }
        return model.deck.view.rawValue
    }
}

// MARK: - Formats

enum DeckFormat {
    static var language: DashLanguage { DashLanguage.preferred(from: Locale.preferredLanguages) }

    static func distance(_ m: Double, _ units: MapUnits) -> String {
        let separator: Character = Locale.current.decimalSeparator?.first ?? "."
        return NavFormat.formatDistance(max(0, m), units: units, decimalSeparator: separator)
    }

    static func temperature(_ c: Double, _ units: MapUnits) -> String {
        DashEcoFormat.temperature(c, imperial: units == .imperial)
    }

    static func clock(_ t: TimeInterval) -> String {
        DashEcoFormat.clock(Date(timeIntervalSince1970: t), timeZone: .current)
    }

    static func color(_ c: DashColor) -> Color {
        let argb = c.argb
        return Color(.sRGB, red: Double((argb >> 16) & 0xFF) / 255, green: Double((argb >> 8) & 0xFF) / 255,
                     blue: Double(argb & 0xFF) / 255, opacity: Double((argb >> 24) & 0xFF) / 255)
    }

    static func temperatureColor(_ c: Double?) -> Color { color(DashEcoFormat.temperatureColor(c)) }

    static let rainText = Color(hex: 0x8FC2FF)
    static let rainBand = Color(hex: 0x3E8EF7)
    static let routeBlue = Color(hex: 0x3E8EF7)
    static let rainDrops = Color(hex: 0xCFE8FF)
}

// MARK: - The glance strip: link, speed, next turn

private struct DeckGlanceStrip: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let connection = model.connection
        let ride = model.ride
        HStack(alignment: .center, spacing: 12) {
            Circle()
                .fill(MainStrings.statusTint(connection))
                .frame(width: 10, height: 10)
                .accessibilityLabel(Text(MainStrings.statusLabel(connection)))
            if !ride.speedText.isEmpty {
                Text(verbatim: ride.speedText)
                    .font(.system(size: 34, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            } else {
                Text(MainStrings.statusLabel(connection))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            Spacer(minLength: 8)
            if let cue = model.navigation.snapshot.cue {
                HStack(spacing: 8) {
                    Image(systemName: MainStrings.turnSymbol(cue.dir))
                        .font(.system(size: 24, weight: .bold))
                        .foregroundStyle(Theme.brand)
                        .contentTransition(.symbolEffect(.replace))
                        .accessibilityHidden(true)
                    Text(verbatim: cue.distanceText)
                        .font(.system(size: 26, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(Theme.text)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel(Text("Next: \(cue.distanceText), \(cue.text)"))
            }
        }
        .frame(height: 40)
    }
}

// MARK: - «Mapa»: the dash's frame on a wider map

private struct DeckMapPanel: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let eco = model.deck.eco
        let snapshot = model.navigation.snapshot
        if let viewport = eco.dashViewport {
            // A route preview shows the whole proposed route (the dash fits it beside its card, so its frame
            // is far wider than the route); otherwise the dash's frame on a wider map.
            let previewed = snapshot.preview?.selectedRoute
            ZStack(alignment: .bottomLeading) {
                DeckContextMap(viewport: viewport, route: (previewed ?? snapshot.route)?.points ?? [],
                               doneIndex: previewed == nil ? (snapshot.progress?.nearestIndex ?? 0) : 0,
                               wet: previewed == nil ? eco.rainVertices : nil,
                               puck: snapshot.puck, puckBearing: snapshot.puckBearingDeg,
                               destination: snapshot.preview?.place ?? snapshot.destination,
                               fitsRoute: previewed != nil)
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .accessibilityLabel(previewed != nil ? Text("Map of the proposed route")
                                                         : Text("Map around you, with what the dash shows framed in amber"))
                if previewed == nil {
                    DeckOnDashLabel()
                }
            }
        } else {
            DeckEmptyState(symbol: "location.slash", title: Text("Waiting for GPS"),
                           detail: Text("The map shows up with the first position."))
        }
    }
}

private struct DeckOnDashLabel: View {
    var body: some View {
        Label("On the dash", systemImage: "rectangle.dashed")
            .font(.caption.weight(.bold))
            .foregroundStyle(Theme.brand)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Color.black.opacity(0.65), in: Capsule())
            .padding(10)
    }
}

/// North up, about 2.6 times the dash's span, centred on the dash's view: the route (done grey, ahead blue, rain
/// as drops), the rider, the destination, and the dash's frame — turned with the dash when it is heading up.
private struct DeckContextMap: View {
    let viewport: DeckDashViewport
    let route: [TrackPoint]
    let doneIndex: Int
    let wet: ClosedRange<Int>?
    let puck: GeoPoint?
    let puckBearing: Double
    let destination: Place?
    /// A route preview: the map fits the route, the rider and the destination, and the dash's frame is left out.
    var fitsRoute = false

    static let context = 2.6
    /// At most this many route vertices drawn (a long route stays light).
    static let maxVertices = 900
    /// Grid spacings, in metres.
    static let gridSteps: [Double] = [250, 500, 1_000, 2_000, 5_000, 10_000, 20_000, 50_000]

    var body: some View {
        Canvas { ctx, size in
            guard size.width > 1, size.height > 1, viewport.widthM > 0, viewport.heightM > 0 else { return }
            var mPerPt = max(viewport.widthM * Self.context / size.width, viewport.heightM * Self.context / size.height)
            var center = viewport.center
            if fitsRoute, let box = routeBox() {
                center = GeoPoint(lat: (box.minLat + box.maxLat) / 2, lon: (box.minLon + box.maxLon) / 2)
                let c = cos(center.lat * .pi / 180)
                let wM = (box.maxLon - box.minLon) * GeoMath.metresPerDegree * c
                let hM = (box.maxLat - box.minLat) * GeoMath.metresPerDegree
                mPerPt = max(wM / (size.width * 0.8), hM / (size.height * 0.8), 0.5)
            }
            let cosLat = cos(center.lat * .pi / 180)
            func pt(_ lat: Double, _ lon: Double) -> CGPoint {
                CGPoint(x: size.width / 2 + (lon - center.lon) * GeoMath.metresPerDegree * cosLat / mPerPt,
                        y: size.height / 2 - (lat - center.lat) * GeoMath.metresPerDegree / mPerPt)
            }
            // Ground and a faint grid that moves with the map: the first of 250 m … 50 km at least 36 pt apart.
            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(hex: 0x0E1116)))
            let gridM = Self.gridSteps.first { $0 / mPerPt >= 36 } ?? Self.gridSteps[Self.gridSteps.count - 1]
            let stepPt = gridM / mPerPt
            if stepPt > 14 {
                var grid = Path()
                let ox = (center.lon * GeoMath.metresPerDegree * cosLat / gridM).truncatingRemainder(dividingBy: 1) * stepPt
                let oy = (center.lat * GeoMath.metresPerDegree / gridM).truncatingRemainder(dividingBy: 1) * stepPt
                var x = size.width / 2 - ox
                while x > 0 { x -= stepPt }
                while x < size.width { grid.move(to: CGPoint(x: x, y: 0)); grid.addLine(to: CGPoint(x: x, y: size.height)); x += stepPt }
                var y = size.height / 2 + oy
                while y > 0 { y -= stepPt }
                while y < size.height { grid.move(to: CGPoint(x: 0, y: y)); grid.addLine(to: CGPoint(x: size.width, y: y)); y += stepPt }
                ctx.stroke(grid, with: .color(.white.opacity(0.05)), lineWidth: 1)
            }
            // The route.
            if route.count >= 2 {
                let step = max(1, route.count / Self.maxVertices)
                let k = min(max(0, doneIndex), route.count - 1)
                func line(_ range: ClosedRange<Int>) -> Path {
                    var p = Path()
                    var i = range.lowerBound
                    p.move(to: pt(route[i].lat, route[i].lon))
                    while i < range.upperBound {
                        i = min(range.upperBound, i + step)
                        p.addLine(to: pt(route[i].lat, route[i].lon))
                    }
                    return p
                }
                let round = StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round)
                if k > 0 { ctx.stroke(line(0 ... k), with: .color(Color(hex: 0x6B7280)), style: round) }
                if k < route.count - 1 {
                    ctx.stroke(line(k ... route.count - 1), with: .color(.white), style: StrokeStyle(lineWidth: 8, lineCap: .round, lineJoin: .round))
                    ctx.stroke(line(k ... route.count - 1), with: .color(DeckFormat.routeBlue), style: round)
                }
                if let wet {
                    let a = max(wet.lowerBound, k), b = min(wet.upperBound, route.count - 1)
                    if b > a {
                        ctx.stroke(line(a ... b), with: .color(DeckFormat.rainDrops),
                                   style: StrokeStyle(lineWidth: 4, lineCap: .round, dash: [0.5, 8]))
                    }
                }
            }
            // The destination.
            if let destination {
                let d = pt(destination.lat, destination.lon)
                ctx.fill(Path(ellipseIn: CGRect(x: d.x - 8, y: d.y - 8, width: 16, height: 16)), with: .color(Theme.error))
                ctx.fill(Path(ellipseIn: CGRect(x: d.x - 3.5, y: d.y - 3.5, width: 7, height: 7)), with: .color(.white))
            }
            // The dash's frame, turned with a heading-up dash.
            if !fitsRoute {
                let fw = viewport.widthM / mPerPt, fh = viewport.heightM / mPerPt
                var frame = ctx
                frame.translateBy(x: size.width / 2, y: size.height / 2)
                frame.rotate(by: .degrees(viewport.bearingDeg))
                let rect = CGRect(x: -fw / 2, y: -fh / 2, width: fw, height: fh)
                frame.fill(Path(roundedRect: rect, cornerRadius: 10), with: .color(Theme.brand.opacity(0.07)))
                frame.stroke(Path(roundedRect: rect, cornerRadius: 10), with: .color(Theme.brand), lineWidth: 2.5)
            }
            // The rider.
            if let puck {
                let p = pt(puck.lat, puck.lon)
                var rider = ctx
                rider.translateBy(x: p.x, y: p.y)
                rider.rotate(by: .degrees(puckBearing))
                var arrow = Path()
                arrow.move(to: CGPoint(x: 0, y: -13))
                arrow.addLine(to: CGPoint(x: 10, y: 10))
                arrow.addLine(to: CGPoint(x: 0, y: 4))
                arrow.addLine(to: CGPoint(x: -10, y: 10))
                arrow.closeSubpath()
                rider.fill(arrow, with: .color(Theme.brand))
                rider.stroke(arrow, with: .color(.black.opacity(0.8)), lineWidth: 1.5)
            }
        }
    }
}

private extension DeckContextMap {
    /// The box around the route, the rider and the destination (nil: nothing to fit).
    func routeBox() -> (minLat: Double, maxLat: Double, minLon: Double, maxLon: Double)? {
        var lats = route.map(\.lat), lons = route.map(\.lon)
        if let puck { lats.append(puck.lat); lons.append(puck.lon) }
        if let destination { lats.append(destination.lat); lons.append(destination.lon) }
        guard let minLat = lats.min(), let maxLat = lats.max(), let minLon = lons.min(), let maxLon = lons.max() else { return nil }
        return (minLat, maxLat, minLon, maxLon)
    }
}

// MARK: - «Ruta»: the road ahead, alive

private struct DeckRoutePanel: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let eco = model.deck.eco
        let units = model.fuel.units
        if let insights = eco.insights, insights.profile.count >= 2 {
            VStack(alignment: .leading, spacing: 10) {
                DeckSkyTrio(insights: insights, units: units)
                DeckProfileChart(insights: insights)
                    .frame(maxHeight: .infinity)
                    .accessibilityHidden(true)
                DeckRainLine(insights: insights, units: units)
                if insights.hasWeather {
                    Text("Weather data by Open-Meteo.com")
                        .font(.caption2)
                        .foregroundStyle(Theme.textSecondary)
                }
            }
        } else if model.navigation.snapshot.mode.isNavigating {
            DeckEmptyState(symbol: "cloud.sun", title: Text("No altitude or weather for this route yet"),
                           detail: Text("They come with the trip pack when there is signal."))
        } else {
            DeckEmptyState(symbol: "point.topleft.down.to.point.bottomright.curvepath", title: Text("No route"),
                           detail: Text("Pick home or a favourite on the right."))
        }
    }
}

/// Altitude · now · the cold ahead (or the highest point), big.
private struct DeckSkyTrio: View {
    let insights: RouteSkyInsights
    let units: MapUnits

    var body: some View {
        let imperial = units == .imperial
        let altitude = insights.altitudeM.map { DashEcoFormat.altitude($0, imperial: imperial, language: DeckFormat.language) }
        HStack(alignment: .top, spacing: 14) {
            DeckStat(title: Text("Altitude"), value: altitude?.value ?? "—", unit: altitude?.unit ?? "", tint: Theme.text)
            DeckStat(title: Text("Now"),
                     value: insights.tempNowC.map { DeckFormat.temperature($0, units) } ?? "—", unit: "",
                     tint: insights.tempNowC == nil ? Theme.textSecondary : DeckFormat.temperatureColor(insights.tempNowC))
            if let cold = insights.coldAhead, let temp = cold.tempC {
                DeckStat(title: Text("Cold in \(DeckFormat.distance(cold.inM, units))"),
                         value: DeckFormat.temperature(temp, units), unit: "", tint: DeckFormat.temperatureColor(temp))
            } else if let high = insights.climbsTo, let top = high.elevationM {
                let value = DashEcoFormat.altitude(top, imperial: imperial, language: DeckFormat.language)
                DeckStat(title: Text("Top in \(DeckFormat.distance(high.inM, units))"), value: value.value, unit: value.unit,
                         tint: Theme.text)
            }
        }
    }
}

private struct DeckStat: View {
    let title: Text
    let value: String
    let unit: String
    let tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            title
                .font(.caption.weight(.bold))
                .textCase(.uppercase)
                .foregroundStyle(Theme.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(verbatim: value)
                    .font(.system(size: 34, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .foregroundStyle(tint)
                if !unit.isEmpty {
                    Text(verbatim: unit)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.textSecondary)
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// The profile of the whole route: rain as blue bands, the line coloured by temperature, the part done grey,
/// and the rider breathing on it.
private struct DeckProfileChart: View {
    let insights: RouteSkyInsights
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 15, paused: reduceMotion)) { timeline in
            let phase = reduceMotion ? 0.0
                : timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.8) / 1.8
            Canvas { ctx, size in draw(ctx, size, phase: phase) }
        }
    }

    private func draw(_ ctx: GraphicsContext, _ size: CGSize, phase: Double) {
        let points = insights.profile
        guard let first = points.first, let last = points.last, last.alongM > first.alongM, size.width > 1 else { return }
        let lo = points.map(\.elevationM).min() ?? 0, hi = points.map(\.elevationM).max() ?? 0
        let span = max(hi - lo, 60)
        let length = last.alongM - first.alongM
        func x(_ m: Double) -> CGFloat { CGFloat((m - first.alongM) / length) * size.width }
        func y(_ e: Double) -> CGFloat { size.height - 6 - CGFloat((e - lo) / span) * (size.height - 22) }
        // Rain bands.
        for (i, p) in points.enumerated() where p.wet {
            let left = i > 0 ? x((points[i - 1].alongM + p.alongM) / 2) : x(p.alongM)
            let right = i < points.count - 1 ? x((points[i + 1].alongM + p.alongM) / 2) : x(p.alongM)
            ctx.fill(Path(CGRect(x: left, y: 0, width: max(1, right - left), height: size.height)),
                     with: .color(DeckFormat.rainBand.opacity(0.2)))
        }
        // The area under the line.
        var area = Path()
        area.move(to: CGPoint(x: x(first.alongM), y: size.height))
        for p in points { area.addLine(to: CGPoint(x: x(p.alongM), y: y(p.elevationM))) }
        area.addLine(to: CGPoint(x: x(last.alongM), y: size.height))
        area.closeSubpath()
        ctx.fill(area, with: .linearGradient(Gradient(colors: [.white.opacity(0.10), .white.opacity(0.0)]),
                                             startPoint: CGPoint(x: 0, y: 0), endPoint: CGPoint(x: 0, y: size.height)))
        // The line: done grey, ahead by temperature.
        let done = insights.doneM
        for i in 1 ..< points.count {
            let a = points[i - 1], b = points[i]
            var seg = Path()
            seg.move(to: CGPoint(x: x(a.alongM), y: y(a.elevationM)))
            seg.addLine(to: CGPoint(x: x(b.alongM), y: y(b.elevationM)))
            let color = b.alongM <= done ? Color(hex: 0x6B7280) : DeckFormat.temperatureColor(b.tempC ?? a.tempC)
            ctx.stroke(seg, with: .color(color), style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
        }
        // The rider.
        let rx = x(min(max(done, first.alongM), last.alongM))
        let ry = y(elevation(at: done, points))
        ctx.stroke(Path { $0.move(to: CGPoint(x: rx, y: 0)); $0.addLine(to: CGPoint(x: rx, y: size.height)) },
                   with: .color(.white.opacity(0.35)), lineWidth: 1)
        if phase > 0 {
            let r = 7 + 10 * phase
            ctx.stroke(Path(ellipseIn: CGRect(x: rx - r, y: ry - r, width: 2 * r, height: 2 * r)),
                       with: .color(Theme.brand.opacity(1 - phase)), lineWidth: 2)
        }
        ctx.fill(Path(ellipseIn: CGRect(x: rx - 7, y: ry - 7, width: 14, height: 14)), with: .color(Theme.brand))
        ctx.fill(Path(ellipseIn: CGRect(x: rx - 3.5, y: ry - 3.5, width: 7, height: 7)), with: .color(.white))
    }

    private func elevation(at m: Double, _ points: [RouteSkyProfilePoint]) -> Double {
        guard let first = points.first else { return 0 }
        if m <= first.alongM { return first.elevationM }
        for i in 1 ..< points.count where points[i].alongM >= m {
            let a = points[i - 1], b = points[i]
            let t = b.alongM > a.alongM ? (m - a.alongM) / (b.alongM - a.alongM) : 0
            return a.elevationM + (b.elevationM - a.elevationM) * t
        }
        return points.last?.elevationM ?? 0
    }
}

private struct DeckRainLine: View {
    let insights: RouteSkyInsights
    let units: MapUnits

    var body: some View {
        Group {
            if let rain = insights.rain {
                Label {
                    if rain.inM <= 0 {
                        Text("Raining here · until \(DeckFormat.clock(rain.endTime))")
                    } else {
                        Text("Rain in \(DeckFormat.distance(rain.inM, units)) · \(DeckFormat.clock(rain.startTime)) · \(max(1, Int((rain.durationSec / 60).rounded()))) min")
                    }
                } icon: {
                    Image(systemName: rain.intensity == .heavy ? "cloud.heavyrain.fill" : "cloud.rain.fill")
                }
                .foregroundStyle(DeckFormat.rainText)
            } else if insights.hasWeather {
                Label("No rain on the route", systemImage: "sun.max.fill")
                    .foregroundStyle(Theme.textSecondary)
            }
        }
        .font(.headline.weight(.bold))
        .lineLimit(1)
        .minimumScaleFactor(0.7)
    }
}

// MARK: - «Música»: the cover, and the lyrics when stopped

private struct DeckMusicPanel: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let music = model.music
        let eco = model.deck.eco
        if !music.isEnabled {
            DeckEmptyState(symbol: "music.note", title: Text("Music on the dash is off"),
                           detail: Text("Turn it on in Settings."))
        } else if let track = music.snapshot.track {
            if eco.isStopped, let lyrics = eco.lyrics {
                DeckLyricsView(lyrics: lyrics)
            } else {
                DeckNowPlaying(track: track, hasLyrics: eco.lyrics != nil)
            }
        } else {
            DeckEmptyState(symbol: "music.note", title: Text("Nothing playing"),
                           detail: Text("Play something in the Music app."))
        }
    }
}

private struct DeckNowPlaying: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let track: MusicTrack
    let hasLyrics: Bool

    var body: some View {
        let music = model.music
        let playing = music.snapshot.state == .playing
        HStack(alignment: .center, spacing: 18) {
            cover
                .id(track.id)
                .transition(reduceMotion ? .opacity : .scale(scale: 0.9).combined(with: .opacity))
            VStack(alignment: .leading, spacing: 8) {
                Text(verbatim: track.title.isEmpty ? "—" : track.title)
                    .font(.title2.weight(.bold))
                    .foregroundStyle(Theme.text)
                    .lineLimit(2)
                    .minimumScaleFactor(0.7)
                if !track.artist.isEmpty {
                    Text(verbatim: track.artist)
                        .font(.headline)
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                }
                if track.duration > 0 {
                    TimelineView(.periodic(from: .now, by: 1)) { _ in
                        let position = model.deck.eco.songPosition() ?? 0
                        ProgressView(value: min(max(position / track.duration, 0), 1))
                            .tint(Theme.brand)
                    }
                    .padding(.top, 4)
                }
                Group {
                    if playing {
                        Label("Playing", systemImage: "waveform")
                    } else {
                        Label("Paused", systemImage: "pause.fill")
                    }
                }
                .font(.subheadline.weight(.semibold))
                    .foregroundStyle(playing ? Theme.brand : Theme.textSecondary)
                    .symbolEffect(.variableColor.iterative, isActive: playing && !reduceMotion)
                if hasLyrics {
                    Label("Lyrics when you stop", systemImage: "quote.bubble")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Theme.textSecondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .animation(reduceMotion ? nil : .snappy(duration: 0.35), value: track.id)
    }

    @ViewBuilder private var cover: some View {
        if let cover = model.music.cover, cover.trackID == track.id, let image = UIImage(data: cover.data) {
            Image(uiImage: image)
                .resizable()
                .aspectRatio(1, contentMode: .fill)
                .frame(width: 150, height: 150)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .shadow(color: Theme.brand.opacity(0.35), radius: 18)
                .accessibilityHidden(true)
        } else {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Theme.surfaceHigh)
                .frame(width: 150, height: 150)
                .overlay {
                    Image(systemName: "music.note")
                        .font(.system(size: 54, weight: .bold))
                        .foregroundStyle(Theme.brand)
                }
                .accessibilityHidden(true)
        }
    }
}

/// The song's own lyrics, only while stopped: the line being sung large and amber, the view following it.
private struct DeckLyricsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let lyrics: Lyrics

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("Lyrics", systemImage: "quote.bubble.fill")
                .font(.caption.weight(.bold))
                .textCase(.uppercase)
                .foregroundStyle(Theme.brand)
            TimelineView(.periodic(from: .now, by: 0.5)) { _ in
                let current = model.deck.eco.currentLyricsLine()
                ScrollViewReader { proxy in
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(alignment: .leading, spacing: 14) {
                            ForEach(Array(lyrics.lines.enumerated()), id: \.offset) { index, line in
                                Text(verbatim: line.text.isEmpty ? "♪" : line.text)
                                    .font(.system(size: index == current ? 30 : 24, weight: .bold, design: .rounded))
                                    .foregroundStyle(color(index, current))
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .id(index)
                            }
                        }
                        .padding(.vertical, 24)
                        .animation(reduceMotion ? nil : .snappy(duration: 0.3), value: current)
                    }
                    .onChange(of: current) { _, line in
                        guard let line else { return }
                        withAnimation(reduceMotion ? nil : .smooth(duration: 0.5)) { proxy.scrollTo(line, anchor: .center) }
                    }
                }
            }
        }
    }

    private func color(_ index: Int, _ current: Int?) -> Color {
        guard lyrics.isSynced else { return Theme.text }
        guard let current else { return Theme.textSecondary }
        if index == current { return Theme.brand }
        return index < current ? Theme.textSecondary.opacity(0.55) : Theme.text.opacity(0.8)
    }
}

// MARK: - «Gasolina»: the range and where to refuel

private struct DeckFuelPanel: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let units = model.fuel.units
        if let state = model.fuel.current, state.isSetUp {
            VStack(alignment: .leading, spacing: 16) {
                DeckRangeHeadline(estimate: state.estimate, units: units)
                switch model.refuel.plan {
                case let .needed(need):
                    if let pick = need.pick {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Refuel at")
                                .font(.caption.weight(.bold))
                                .textCase(.uppercase)
                                .foregroundStyle(Theme.textSecondary)
                            Text(verbatim: pick.station.place.name)
                                .font(.title2.weight(.bold))
                                .foregroundStyle(Theme.text)
                                .lineLimit(2)
                                .minimumScaleFactor(0.7)
                            Text("In \(DeckFormat.distance(pick.station.alongM - need.progressM, units))")
                                .font(.system(size: 30, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(Theme.brand)
                            if pick.lastChance {
                                Label("Last station before the reserve", systemImage: "exclamationmark.triangle.fill")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(Theme.busy)
                            }
                        }
                    } else if model.refuel.isSearching {
                        Label("Looking for stations on the route", systemImage: "magnifyingglass")
                            .font(.headline)
                            .foregroundStyle(Theme.textSecondary)
                    } else {
                        Label("No station found on the route", systemImage: "fuelpump.slash")
                            .font(.headline)
                            .foregroundStyle(Theme.busy)
                    }
                case let .notNeeded(marginKm):
                    Label("You arrive with \(DeckFormat.distance(marginKm * 1000, units)) to spare",
                          systemImage: "checkmark.seal.fill")
                        .font(.headline)
                        .foregroundStyle(Theme.live)
                case .unknown:
                    EmptyView()
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            DeckEmptyState(symbol: "fuelpump", title: Text("No range yet"),
                           detail: Text("Set up your bike's tank in Fuel, on the phone."))
        }
    }
}

private struct DeckRangeHeadline: View {
    @Environment(AppModel.self) private var model
    let estimate: FuelEstimate
    let units: MapUnits

    var body: some View {
        let aged = estimate.aged != nil
        Group {
            switch estimate.state {
            case let .ok(km), let .low(km):
                Label {
                    FuelUIText.rangeHeadline(km, units: units, aged: aged,
                                             numberFont: .system(size: 40, weight: .bold, design: .rounded))
                } icon: {
                    Image(systemName: "fuelpump.fill")
                }
                .foregroundStyle(aged ? Theme.textSecondary : (isLow ? Theme.busy : Theme.text))
            case .reserve:
                Label("On reserve", systemImage: "fuelpump.exclamationmark.fill")
                    .foregroundStyle(aged ? Theme.textSecondary : Theme.error)
            case .checkRefuel:
                Label("Did you refuel?", systemImage: "fuelpump.fill")
                    .foregroundStyle(Theme.textSecondary)
            case .unknown:
                Label("No range yet", systemImage: "fuelpump")
                    .foregroundStyle(Theme.textSecondary)
            }
        }
        .font(.title3.weight(.bold))
        .lineLimit(1)
        .minimumScaleFactor(0.6)
    }

    private var isLow: Bool {
        if case .low = estimate.state { return true }
        return false
    }
}

// MARK: - The pause

/// The bike is off at a stop on the way: how long, what waits ahead, and whether everything is ready to go on.
private struct DeckPausePanel: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let info: DeckPauseInfo
    @State private var shown = false

    var body: some View {
        let units = model.fuel.units
        let rows = checklist(units)
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 14) {
                Image(systemName: "pause.circle.fill")
                    .font(.system(size: 44, weight: .bold))
                    .foregroundStyle(Theme.brand)
                    .symbolEffect(.pulse, isActive: !reduceMotion)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Trip paused")
                        .font(.title.weight(.bold))
                        .foregroundStyle(Theme.text)
                    Text("Stopped for \(Text(info.since, style: .relative))")
                        .font(.headline)
                        .foregroundStyle(Theme.textSecondary)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                DeckCheckRow(row: row)
                    .opacity(shown ? 1 : 0)
                    .offset(y: shown || reduceMotion ? 0 : 10)
                    .animation(reduceMotion ? nil : .snappy(duration: 0.35).delay(0.05 * Double(index)), value: shown)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onAppear { shown = true }
    }

    private func checklist(_ units: MapUnits) -> [DeckCheck] {
        var rows: [DeckCheck] = []
        if let remaining = info.remainingM {
            rows.append(DeckCheck(symbol: "flag.checkered", tint: Theme.text,
                                  text: Text("\(DeckFormat.distance(remaining, units)) to go")))
        }
        if let rain = info.rain {
            if rain.inM <= 0 {
                rows.append(DeckCheck(symbol: "cloud.rain.fill", tint: DeckFormat.rainText,
                                      text: Text("Raining on the route now, until \(DeckFormat.clock(rain.endTime))")))
            } else {
                rows.append(DeckCheck(symbol: "cloud.rain.fill", tint: DeckFormat.rainText,
                                      text: Text("Rain in \(DeckFormat.distance(rain.inM, units)), at \(DeckFormat.clock(rain.startTime))")))
            }
        } else if model.deck.eco.insights?.hasWeather == true {
            rows.append(DeckCheck(symbol: "sun.max.fill", tint: Theme.live, text: Text("No rain on the route")))
        }
        if let cold = info.cold, let temp = cold.tempC {
            rows.append(DeckCheck(symbol: "thermometer.snowflake", tint: DeckFormat.temperatureColor(temp),
                                  text: Text("\(DeckFormat.temperature(temp, units)) ahead, in \(DeckFormat.distance(cold.inM, units))")))
        }
        if info.refuelNeeded {
            if let refuel = info.refuelInM {
                rows.append(DeckCheck(symbol: "fuelpump.fill", tint: Theme.busy,
                                      text: Text("Refuel in \(DeckFormat.distance(refuel, units))")))
            } else {
                rows.append(DeckCheck(symbol: "fuelpump.fill", tint: Theme.busy, text: Text("Refuel on the way")))
            }
        }
        rows.append(info.offlineReady
            ? DeckCheck(symbol: "checkmark.icloud.fill", tint: Theme.live, text: Text("Map saved for no signal"))
            : DeckCheck(symbol: "icloud.slash.fill", tint: Theme.textSecondary, text: Text("Map not fully saved for no signal")))
        return rows
    }
}

private struct DeckCheck {
    let symbol: String
    let tint: Color
    let text: Text
}

private struct DeckCheckRow: View {
    let row: DeckCheck

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: row.symbol)
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(row.tint)
                .frame(width: 34, height: 34)
                .background(row.tint.opacity(0.14), in: Circle())
                .accessibilityHidden(true)
            row.text
                .font(.headline)
                .foregroundStyle(Theme.text)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Shared

private struct DeckEmptyState: View {
    let symbol: String
    let title: Text
    let detail: Text

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 40, weight: .semibold))
                .foregroundStyle(Theme.textSecondary)
                .accessibilityHidden(true)
            title
                .font(.title3.weight(.bold))
                .foregroundStyle(Theme.text)
                .multilineTextAlignment(.center)
            detail
                .font(.subheadline)
                .foregroundStyle(Theme.textSecondary)
                .multilineTextAlignment(.center)
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
    }
}
