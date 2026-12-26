// SPDX-License-Identifier: AGPL-3.0-or-later
// Home's background: the map around the rider, with what the moment is about — the places one tap away, the road to
// the picked one (its rain in blue, its coldest point, the refuel stop), how far the fuel reaches, or the trip that
// just ended. It never takes a touch: the gap between the cards opens the Map hub (HomeScreen). Where the cards leave
// no gap there is no map either, only contour lines: names of streets behind the figures would make them harder to read.

import SwiftUI
import MapKit
import UIKit
import OpenCfMotoCore
import OpenCfMotoAppModel

/// Where the map shows between the cards; the screen reports it, the map frames its content there.
struct HomeGapKey: PreferenceKey {
    static let defaultValue: Anchor<CGRect>? = nil
    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        value = value ?? nextValue()
    }
}

struct HomeMap: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    let moment: HomeMoment
    /// The free part of the screen; nil when the cards cover it all.
    let gap: CGRect?
    let size: CGSize

    @State private var camera: MapCameraPosition = .automatic
    /// Where the map puts each place now: the marks are drawn over it and follow it.
    @State private var projection: HomeProjection?

    var body: some View {
        let road = HomeRoad(moment: moment, model: model)
        let area = window
        let look = framing(road, area)
        ZStack(alignment: .topLeading) {
            if let area {
                map(road, area, Settling(look: look, area: area))
                    .frame(width: area.width, height: area.height)
                    .clipped()
                    .offset(x: area.minX, y: area.minY)
                    .transition(.opacity)
            } else {
                HomeValley()
                    .transition(.opacity)
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onChange(of: look, initial: true) { old, new in
            let animated = !reduceMotion && old != new && old.points.isEmpty == false
            withAnimation(animated ? .easeInOut(duration: 0.8) : nil) { camera = new.position }
        }
    }

    private struct Settling: Equatable {
        var look: HomeFraming
        var area: CGRect?
    }

    /// The map gets where it was sent a moment after SwiftUI asked, and it does not always say so (a new size, a
    /// camera moved from here): the marks look again until it is at rest.
    private func follow(_ proxy: MapProxy, _ size: CGSize) async {
        let steps = Array(repeating: 33, count: 40) + [500, 1_000, 2_000, 4_000]
        for ms in steps {
            try? await Task.sleep(for: .milliseconds(ms))
            guard !Task.isCancelled else { return }
            read(proxy, size)
        }
    }

    /// Never while drawing: the map's place on the screen depends on what is drawn over it, and SwiftUI answers such a
    /// circle with old values (a road or a house left where they were).
    private func read(_ proxy: MapProxy, _ size: CGSize) {
        guard let now = HomeProjection(proxy, size, in: .named(Self.space)), now != projection else { return }
        projection = now
    }

    /// The words of a picked place and of a stop are at the left, the road beside them.
    private var isBesideWords: Bool { moment == .destination || moment == .paused }

    /// The map is only as large as what one sees of it. Safe-area padding would do the same to the camera, but
    /// `MapProxy` leaves that padding out of its points: the marks would land beside their places.
    private var window: CGRect? {
        guard let gap, gap.height > 60, size.width > 240 else { return nil }
        let x: CGFloat = isBesideWords ? (typeSize.isAccessibilitySize ? 230 : 170) : 0
        return CGRect(x: x, y: gap.minY, width: size.width - x, height: gap.height + 8)
    }

    /// Lifts Apple's name and the legal link over the fade. At the bottom only: it does not move the origin.
    private static let nameInset: CGFloat = 34

    /// Almost black and without colour, so that the road and the places are what one sees. They are drawn over it:
    /// the map's own marks would lose their colour with it.
    private func map(_ road: HomeRoad?, _ window: CGRect, _ settling: Settling) -> some View {
        MapReader { proxy in
            ZStack {
                Map(position: $camera, interactionModes: []) {}
                    .mapStyle(.standard(elevation: .flat, emphasis: .muted, pointsOfInterest: .excludingAll))
                    .mapControlVisibility(.hidden)
                    .safeAreaPadding(.bottom, Self.nameInset)
                    .onMapCameraChange(frequency: .continuous) { _ in read(proxy, window.size) }
                    .saturation(0.05)
                    .contrast(1.25)
                Color.black.opacity(0.25)
                fades
                if let projection { marks(projection, road, width: window.width) }
            }
            .coordinateSpace(.named(Self.space))
            .task(id: settling) { @MainActor in await follow(proxy, window.size) }
        }
    }

    private static let space = "homeMap"

    // MARK: What is drawn

    private func marks(_ at: HomeProjection, _ road: HomeRoad?, width: CGFloat) -> some View {
        ZStack {
            if let road {
                HomeRoadLines(road: road, at: at)
                HomeRoadMarks(road: road, at: at)
            } else if showsPlaces {
                reachZone(at)
                places(at, width: width)
            }
            if let here = riderPoint, moment != .today, moment != .arrived || road == nil {
                HomePuck(bearing: model.navigation.snapshot.mode.isNavigating ? model.navigation.snapshot.puckBearingDeg : nil)
                    .position(at(NavigateGeometry.coordinate(here)))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private func reachZone(_ at: HomeProjection) -> some View {
        if let reach = model.home.fuelReach {
            let c = at(NavigateGeometry.coordinate(reach.center))
            let edge = at(NavigateGeometry.coordinate(GeoPoint(lat: reach.center.lat + reach.radiusM / GeoMath.metresPerDegree,
                                                               lon: reach.center.lon)))
            let r = hypot(edge.x - c.x, edge.y - c.y)
            Circle()
                .fill(HomeStyle.coral.opacity(0.1))
                .overlay(Circle().strokeBorder(HomeStyle.coral, style: StrokeStyle(lineWidth: 1.6, dash: [6, 6])))
                .frame(width: r * 2, height: r * 2)
                .position(c)
        }
    }

    private struct Pin: Identifiable {
        var id: String
        var at: CGPoint
        var name: String?
        var detail: String?
        var isReachable = true
        var isStation = false
        var width: CGFloat = 0
        var side: HomeLabels.Side?
    }

    /// The station first, then the places in the cards' order: when two names do not fit, the first one stays.
    private func placed(_ at: HomeProjection, width: CGFloat) -> [Pin] {
        let units = model.fuel.units
        var out: [Pin] = []
        if let station = model.home.station, let place = station.place {
            out.append(Pin(id: "station", at: at(NavigateGeometry.coordinate(place)), detail: station.distanceM.map { HomeText.away($0, units) }, isStation: true))
        }
        for pin in pins {
            guard let place = pin.place else { continue }
            out.append(Pin(id: pin.id, at: at(NavigateGeometry.coordinate(place)), name: place.name,
                           detail: pin.isReachable ? pin.distanceM.map { HomeText.away($0, units) } : String(localized: "out of reach"),
                           isReachable: pin.isReachable))
        }
        for i in out.indices { out[i].width = HomePinLabel.width(out[i].name, out[i].detail) }
        let rider = riderPoint.map { at(NavigateGeometry.coordinate($0)) }
        let sides = HomeLabels.sides(out.map { .init(x: $0.at.x, y: $0.at.y, width: $0.width) }, screenWidth: width,
                                     keepClear: rider.map { [DashRect(x: $0.x - 14, y: $0.y - 14, width: 28, height: 28)] } ?? [])
        for i in out.indices { out[i].side = sides[i] }
        return out
    }

    @ViewBuilder
    private func places(_ at: HomeProjection, width: CGFloat) -> some View {
        // The most important on top.
        ForEach(placed(at, width: width).reversed()) { p in
            if p.isStation {
                HomeFuelDot().position(p.at)
            } else {
                HomeRing(tint: p.isReachable ? Theme.text : HomeStyle.dim).position(p.at)
            }
            if let side = p.side {
                let r = HomeLabels.rect(.init(x: p.at.x, y: p.at.y, width: p.width), side)
                HomePinLabel(name: p.name, detail: p.detail, tint: p.isStation ? Theme.brand : p.isReachable ? Theme.text : HomeStyle.dim,
                             isLeft: side == .left)
                    .position(x: r.midX, y: r.midY)
            }
        }
    }

    // MARK: Where it looks

    private var riderPoint: GeoPoint? {
        let snap = model.navigation.snapshot
        return snap.mode.isNavigating ? snap.puck ?? model.home.here : model.home.here
    }

    /// The places belong to the moments with nowhere to go yet; a live frame of the dash covers them.
    private var showsPlaces: Bool { moment == .ready }

    /// Far places would zoom the map out to a continent: they stay in the cards.
    private var pins: [HomePlace] {
        model.home.places.filter { $0.place != nil && ($0.distanceM ?? 0) < 200_000 }
    }

    private func framing(_ road: HomeRoad?, _ window: CGRect?) -> HomeFraming {
        var points: [GeoPoint] = []
        var side = 3_000.0
        if let road {
            points = road.bounds
            side = 1_000
        } else if showsPlaces, let reach = model.home.fuelReach {
            points = Self.box(reach.center, radiusM: reach.radiusM * 1.08)
        } else {
            points = [riderPoint].compactMap { $0 }
            if showsPlaces { points += pins.compactMap { $0.place.map { GeoPoint(lat: $0.lat, lon: $0.lon) } } }
        }
        return HomeFraming(points: points.map(HomeFraming.rounded), minimumSideM: side,
                           width: Self.step(window?.width), height: Self.step(window.map { $0.height - Self.nameInset }),
                           top: moment == .paused ? 56 : 36, side: isBesideWords ? 32 : 36,
                           // Beside the words the rider stands over Apple's name.
                           bottom: isBesideWords ? 36 : 14)
    }

    /// Steps of 8 pt: a card that grows by a hair does not move the map.
    private static func step(_ v: CGFloat?) -> Double {
        let points = Double(v ?? 0)
        return (points / 8).rounded() * 8
    }

    private static func box(_ c: GeoPoint, radiusM r: Double) -> [GeoPoint] {
        let dLat = r / GeoMath.metresPerDegree
        let dLon = r / (GeoMath.metresPerDegree * max(0.1, cos(c.lat * .pi / 180)))
        return [GeoPoint(lat: c.lat - dLat, lon: c.lon - dLon), GeoPoint(lat: c.lat + dLat, lon: c.lon + dLon)]
    }

    // MARK: Fades

    /// Into black towards the header, the cards and the words beside it.
    private var fades: some View {
        ZStack {
            VStack(spacing: 0) {
                LinearGradient(colors: [.black, .black.opacity(0)], startPoint: .top, endPoint: .bottom).frame(height: 46)
                Spacer(minLength: 0)
                LinearGradient(colors: [.black.opacity(0), .black], startPoint: .top, endPoint: .bottom).frame(height: 38)
            }
            if isBesideWords {
                HStack(spacing: 0) {
                    LinearGradient(colors: [.black, .black.opacity(0)], startPoint: .leading, endPoint: .trailing).frame(width: 74)
                    Spacer(minLength: 0)
                }
            }
        }
    }
}

// MARK: - The road

/// The road the moment is about, ready to draw (long routes lose points nobody would see).
struct HomeRoad {
    var line: [CLLocationCoordinate2D] = []
    /// Behind the rider.
    var done: [CLLocationCoordinate2D] = []
    var wet: [CLLocationCoordinate2D] = []
    var others: [[CLLocationCoordinate2D]] = []
    var cold: (at: CLLocationCoordinate2D, text: String)?
    var fuel: CLLocationCoordinate2D?
    var start: CLLocationCoordinate2D?
    var end: CLLocationCoordinate2D?
    var isFinished = false
    /// Straight lines: the road is not known yet.
    var isRough = false
    /// The stops of a plan, numbered, and the mark of where it starts.
    var stops: [CLLocationCoordinate2D] = []
    var startSymbol: String?
    /// What to frame.
    var bounds: [GeoPoint] = []

    @MainActor
    init?(moment: HomeMoment, model: AppModel) {
        let nav = model.navigation.snapshot
        switch moment {
        case .destination:
            guard let p = nav.preview, let route = p.selectedRoute, route.points.count > 1 else { return nil }
            others = NavigateGeometry.alternativeIndices(p).map { NavigateGeometry.coordinates(p.routes[$0].points, maxPoints: 400) }
            fill(route, from: 0, wet: model.home.previewRainVertices, cold: model.home.previewInsights?.coldAhead, model: model)
            if !model.refuel.isActiveRoute { fuel = Self.station(model) }
        case .guided, .paused:
            guard let route = nav.route, route.points.count > 1 else { return nil }
            fill(route, from: nav.progress?.nearestIndex ?? 0, wet: model.deck.eco.rainVertices,
                 cold: model.deck.eco.insights?.coldAhead, model: model)
            if model.refuel.isActiveRoute { fuel = Self.station(model) }
        case .today:
            guard let plan = model.plans.today, let from = plan.start else { return nil }
            if let route = plan.road, !route.isDirectFallback, route.points.count > 1 {
                fill(route, from: 0, wet: plan.rainVertices, cold: plan.isBeyondForecast ? nil : plan.insights?.coldAhead, model: model)
            } else {
                line = plan.chain.map(NavigateGeometry.coordinate)
                isRough = true
                bounds = Self.box(plan.chain)
            }
            start = NavigateGeometry.coordinate(from)
            startSymbol = PlanText.startSymbol(plan.plan)
            stops = plan.plan.stops.map { NavigateGeometry.coordinate($0.place) }
            end = nil // the last number, or the start
        case .arrived:
            guard let trip = model.home.summary, trip.track.count > 1 else { return nil }
            line = Self.thin(trip.track.map(NavigateGeometry.coordinate))
            start = line.first
            end = line.last
            isFinished = true
            bounds = Self.box(trip.track)
        case .firstTime, .ready, .joining, .failed, .waiting, .linked, .mirroring, .riding:
            return nil
        }
    }

    @MainActor
    private mutating func fill(_ route: Route, from first: Int, wet rain: ClosedRange<Int>?, cold spot: RouteSkySpot?, model: AppModel) {
        let points = route.points
        let k = min(max(0, first), points.count - 1)
        line = NavigateGeometry.coordinates(Array(points[k...]), maxPoints: 400)
        if k > 0 { done = NavigateGeometry.coordinates(Array(points[...k]), maxPoints: 400) }
        if let rain {
            let a = max(rain.lowerBound, k), b = min(rain.upperBound, points.count - 1)
            if b > a { wet = NavigateGeometry.coordinates(Array(points[a ... b]), maxPoints: 400) }
        }
        if let spot, let t = spot.tempC {
            let along = RefuelRoute(route).alongM
            if let i = along.firstIndex(where: { $0 >= spot.alongM }) {
                cold = (CLLocationCoordinate2D(latitude: points[i].lat, longitude: points[i].lon),
                        DeckFormat.temperature(t, model.fuel.units))
            }
        }
        end = line.last
        bounds = Self.box(points[k...].map { GeoPoint(lat: $0.lat, lon: $0.lon) })
    }

    @MainActor
    private static func station(_ model: AppModel) -> CLLocationCoordinate2D? {
        model.refuel.plan.need?.pick.map { NavigateGeometry.coordinate($0.station.place) }
    }

    /// At most about 400 points, the last one always.
    private static func thin(_ c: [CLLocationCoordinate2D]) -> [CLLocationCoordinate2D] {
        guard c.count > 400, let last = c.last else { return c }
        return stride(from: 0, to: c.count - 1, by: c.count / 400 + 1).map { c[$0] } + [last]
    }

    /// The two corners around every point.
    static func box(_ points: [GeoPoint]) -> [GeoPoint] {
        guard let first = points.first else { return [] }
        var lo = first, hi = first
        for p in points {
            lo = GeoPoint(lat: min(lo.lat, p.lat), lon: min(lo.lon, p.lon))
            hi = GeoPoint(lat: max(hi.lat, p.lat), lon: max(hi.lon, p.lon))
        }
        return [lo, hi]
    }
}

/// What the camera should show; it moves only when this changes.
struct HomeFraming: Equatable {
    var points: [GeoPoint]
    var minimumSideM: Double
    /// The part of the map the camera fills (pt), and the margins the content keeps in it.
    var width: Double
    var height: Double
    var top: Double
    var side: Double
    var bottom: Double

    /// About 100 m: the rider's own jitter does not move the map.
    static func rounded(_ p: GeoPoint) -> GeoPoint {
        GeoPoint(lat: (p.lat * 1000).rounded() / 1000, lon: (p.lon * 1000).rounded() / 1000)
    }

    var position: MapCameraPosition {
        let c = points.map(NavigateGeometry.coordinate).filter(CLLocationCoordinate2DIsValid)
        let at = c.map { MKMapPoint($0) }
        guard let west = at.map(\.x).min(), let east = at.map(\.x).max(), let north = at.map(\.y).min(),
              let south = at.map(\.y).max(), width > 0, height > 0 else { return .automatic }
        let middle = MKMapPoint(x: (west + east) / 2, y: (north + south) / 2)
        let least = minimumSideM * MKMapPointsPerMeterAtLatitude(middle.coordinate.latitude)
        let freeWidth = max(40, width - 2 * side), freeHeight = max(40, height - top - bottom)
        // Map points per point of the screen; the rectangle has the window's own shape, so nothing is cut or added.
        let scale = max(max(east - west, least) / freeWidth, max(south - north, least) / freeHeight)
        return .rect(MKMapRect(x: middle.x - (side + freeWidth / 2) * scale, y: middle.y - (top + freeHeight / 2) * scale,
                               width: width * scale, height: height * scale))
    }
}

/// Where the map puts a place, in points of the screen. It looks north and straight down, so two of its points say it all.
struct HomeProjection: Equatable {
    /// Points of the screen: `x = x0 + mapX · scaleX`.
    private var x0, scaleX, y0, scaleY: Double

    @MainActor
    init?(_ proxy: MapProxy, _ size: CGSize, in space: NamedCoordinateSpace) {
        let a = CGPoint(x: size.width * 0.25, y: size.height * 0.25), b = CGPoint(x: size.width * 0.75, y: size.height * 0.75)
        guard let ca = proxy.convert(a, from: space), let cb = proxy.convert(b, from: space) else { return nil }
        let ma = MKMapPoint(ca), mb = MKMapPoint(cb)
        guard mb.x > ma.x, mb.y > ma.y else { return nil }
        scaleX = Double(b.x - a.x) / (mb.x - ma.x)
        scaleY = Double(b.y - a.y) / (mb.y - ma.y)
        x0 = Double(a.x) - ma.x * scaleX
        y0 = Double(a.y) - ma.y * scaleY
    }

    func callAsFunction(_ c: CLLocationCoordinate2D) -> CGPoint {
        let m = MKMapPoint(c)
        return CGPoint(x: x0 + m.x * scaleX, y: y0 + m.y * scaleY)
    }
}

// MARK: - Marks

private struct HomeRoadLines: View {
    let road: HomeRoad
    let at: HomeProjection

    var body: some View {
        let others = road.others.map(path), done = path(road.done), line = path(road.line), wet = path(road.wet)
        let isRough = road.isRough
        Canvas { context, _ in
            for p in others { context.stroke(p, with: .color(Color(hex: 0x4A515C)), style: Self.style(4)) }
            context.stroke(done, with: .color(Color(hex: 0x4A3D1E)), style: Self.style(5))
            guard !isRough else {
                context.stroke(line, with: .color(Theme.brand.opacity(0.6)),
                               style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round, dash: [2, 8]))
                return
            }
            context.stroke(line, with: .color(.black.opacity(0.7)), style: Self.style(10))
            context.stroke(line, with: .color(Theme.brand), style: Self.style(6))
            context.stroke(wet, with: .color(HomeStyle.rain), style: Self.style(6))
            context.stroke(wet, with: .color(Color(hex: 0xDCEBFF)), style: StrokeStyle(lineWidth: 2.4, lineCap: .round, dash: [0.5, 9]))
        }
    }

    private static func style(_ width: CGFloat) -> StrokeStyle {
        StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round)
    }

    private func path(_ c: [CLLocationCoordinate2D]) -> Path {
        var p = Path()
        guard c.count > 1 else { return p }
        p.addLines(c.map { at($0) })
        return p
    }
}

private struct HomeRoadMarks: View {
    let road: HomeRoad
    let at: HomeProjection

    var body: some View {
        ZStack {
            if let p = road.start.map({ at($0) }) {
                if let symbol = road.startSymbol { PlanStartMark(symbol: symbol).position(p) } else { HomeRing(tint: HomeStyle.muted).position(p) }
            }
            ForEach(road.stops.indices, id: \.self) { i in
                PlanNumber(number: i + 1).position(at(road.stops[i]))
            }
            if let p = road.fuel.map({ at($0) }) { HomeFuelDot().position(p) }
            if let cold = road.cold {
                let p = at(cold.at)
                Text(verbatim: cold.text)
                    .font(.system(size: 15, weight: .heavy))
                    .foregroundStyle(Color(hex: 0x04121F))
                    .padding(.horizontal, 12)
                    .frame(height: 26)
                    .background(HomeStyle.cold, in: Capsule())
                    .fixedSize()
                    // Clear of the number of a stop at the top.
                    .position(x: p.x, y: p.y - (road.stops.isEmpty ? 26 : 32))
            }
            if let p = road.end.map({ at($0) }) {
                Image(systemName: "flag.fill")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(road.isFinished ? HomeStyle.mint : Theme.text)
                    .shadow(color: .black, radius: 3)
                    .fixedSize()
                    // The foot of the pole on the point.
                    .position(x: p.x + 9, y: p.y - 12)
            }
        }
    }
}

/// The moments without a map: the design's valley in contour lines, so faint that it is only depth.
private struct HomeValley: View {
    var body: some View {
        Canvas { context, size in
            let k: Double = max(Double(size.width) / HomeContours.width, Double(size.height) / HomeContours.height)
            func path(_ lines: [HomeContours.Segment]) -> Path {
                var p = Path()
                for s in lines {
                    p.move(to: CGPoint(x: s.x0 * k, y: s.y0 * k))
                    p.addLine(to: CGPoint(x: s.x1 * k, y: s.y1 * k))
                }
                return p
            }
            context.stroke(path(HomeContours.lines.minor), with: .color(Color(hex: 0x12171D)), style: StrokeStyle(lineWidth: 1, lineCap: .round))
            context.stroke(path(HomeContours.lines.major), with: .color(Color(hex: 0x1A2028)), style: StrokeStyle(lineWidth: 1.3, lineCap: .round))
        }
        .overlay(LinearGradient(colors: [.black.opacity(0.75), .black.opacity(0)], startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.3)))
        .drawingGroup()
    }
}

private struct HomeRing: View {
    let tint: Color

    var body: some View {
        Circle()
            .fill(Color(hex: 0x0A0C0F))
            .overlay(Circle().strokeBorder(tint, lineWidth: 3))
            .frame(width: 16, height: 16)
    }
}

private struct HomeFuelDot: View {
    var body: some View {
        Image(systemName: "fuelpump.fill")
            .font(.system(size: 13, weight: .bold))
            .foregroundStyle(Theme.brand)
            .frame(width: 28, height: 28)
            .background(Color(hex: 0x0A0C0F), in: Circle())
            .overlay(Circle().strokeBorder(Theme.brand, lineWidth: 2.5))
    }
}

private struct HomePinLabel: View {
    let name: String?
    let detail: String?
    let tint: Color
    let isLeft: Bool

    var body: some View {
        VStack(alignment: isLeft ? .trailing : .leading, spacing: 1) {
            if let name {
                Text(verbatim: name)
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(tint)
            }
            if let detail {
                Text(verbatim: detail)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(name == nil ? tint : tint == Theme.text ? HomeStyle.muted : HomeStyle.dim)
            }
        }
        .lineLimit(1)
        .fixedSize()
        .shadow(color: .black, radius: 2)
        .shadow(color: .black, radius: 4)
    }

    static func width(_ name: String?, _ detail: String?) -> CGFloat {
        func w(_ s: String?, _ font: UIFont) -> CGFloat { s.map { ($0 as NSString).size(withAttributes: [.font: font]).width } ?? 0 }
        return max(w(name, .systemFont(ofSize: 13, weight: .bold)), w(detail, .systemFont(ofSize: 12, weight: .semibold))).rounded(.up)
    }
}

/// The rider: an arrow while riding a route, a dot while there is no heading to show.
private struct HomePuck: View {
    let bearing: Double?

    var body: some View {
        ZStack {
            Circle()
                .fill(RadialGradient(colors: [Theme.brand.opacity(0.6), Theme.brand.opacity(0)],
                                     center: .center, startRadius: 0, endRadius: 36))
                .frame(width: 72, height: 72)
            if let bearing {
                Image(systemName: "location.north.fill")
                    .font(.system(size: 25, weight: .bold))
                    .foregroundStyle(Theme.text)
                    .shadow(color: .black, radius: 2)
                    .rotationEffect(.degrees(bearing))
            } else {
                Circle()
                    .fill(Theme.text)
                    .overlay(Circle().strokeBorder(Theme.brand, lineWidth: 5))
                    .frame(width: 20, height: 20)
                    .shadow(color: .black, radius: 2)
            }
        }
    }
}
