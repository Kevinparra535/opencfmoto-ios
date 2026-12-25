// SPDX-License-Identifier: AGPL-3.0-or-later
// Home's background: the map around the rider, with what the moment is about — the places one tap away, the road to
// the picked one (its rain in blue, its coldest point, the refuel stop), how far the fuel reaches, or the trip that
// just ended. It never takes a touch: the gap between the cards opens the Map hub (HomeScreen).

import SwiftUI
import MapKit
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
    let moment: HomeMoment
    /// The free part of the screen; nil when the cards cover it all.
    let gap: CGRect?
    let size: CGSize

    @State private var camera: MapCameraPosition = .automatic

    var body: some View {
        let road = HomeRoad(moment: moment, model: model)
        let look = framing(road)
        ZStack {
            Map(position: $camera, interactionModes: []) {
                reachZone
                if let road { roadLines(road) }
                if let road { roadMarks(road) }
                if road == nil { places }
                rider(road)
            }
            .mapStyle(.standard(elevation: .flat, emphasis: .muted, pointsOfInterest: .excludingAll))
            .mapControlVisibility(.hidden)
            .safeAreaPadding(insets)
            .allowsHitTesting(false)
            Color.black.opacity(gap == nil ? 0.55 : 0.28)
            scrims
        }
        .accessibilityHidden(true)
        .onChange(of: look, initial: true) { old, new in
            let animated = !reduceMotion && old != new && old.points.isEmpty == false
            withAnimation(animated ? .easeInOut(duration: 0.8) : nil) { camera = new.position }
        }
    }

    // MARK: What is drawn

    @MapContentBuilder
    private var reachZone: some MapContent {
        if showsPlaces, let reach = model.home.fuelReach {
            MapCircle(center: NavigateGeometry.coordinate(reach.center), radius: reach.radiusM)
                .foregroundStyle(HomeStyle.coral.opacity(0.09))
                .stroke(HomeStyle.coral, style: StrokeStyle(lineWidth: 2, dash: [7, 6]))
        }
    }

    private static func stroke(_ width: CGFloat) -> StrokeStyle {
        StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round)
    }

    @MapContentBuilder
    private func roadLines(_ road: HomeRoad) -> some MapContent {
        ForEach(road.others.indices, id: \.self) { i in
            MapPolyline(coordinates: road.others[i]).stroke(Color(hex: 0x59606B), style: Self.stroke(4))
        }
        if road.done.count > 1 {
            MapPolyline(coordinates: road.done).stroke(Color(hex: 0x59606B), style: Self.stroke(5))
        }
        if road.line.count > 1 {
            MapPolyline(coordinates: road.line).stroke(Theme.brand, style: Self.stroke(6))
        }
        if road.wet.count > 1 {
            MapPolyline(coordinates: road.wet).stroke(HomeStyle.rain, style: Self.stroke(6))
            MapPolyline(coordinates: road.wet)
                .stroke(Color(hex: 0xCFE8FF), style: StrokeStyle(lineWidth: 2.5, lineCap: .round, dash: [0.5, 9]))
        }
    }

    @MapContentBuilder
    private func roadMarks(_ road: HomeRoad) -> some MapContent {
        if let start = road.start {
            Annotation("", coordinate: start) { HomeRing(tint: HomeStyle.muted) }
        }
        if let fuel = road.fuel {
            Annotation("", coordinate: fuel) { HomeFuelDot() }
        }
        if let cold = road.cold {
            Annotation("", coordinate: cold.at, anchor: .bottom) {
                Text(verbatim: cold.text)
                    .font(.system(size: 15, weight: .heavy))
                    .foregroundStyle(Color(hex: 0x04121F))
                    .padding(.horizontal, 12)
                    .frame(height: 26)
                    .background(HomeStyle.cold, in: Capsule())
                    .padding(.bottom, 10)
            }
        }
        if let end = road.end {
            Annotation("", coordinate: end, anchor: .bottomLeading) {
                Image(systemName: "flag.fill")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(road.isFinished ? HomeStyle.mint : Theme.text)
                    .shadow(color: .black, radius: 3)
            }
        }
    }

    @MapContentBuilder
    private var places: some MapContent {
        if showsPlaces {
            let units = model.fuel.units
            let middle = pinMiddle
            ForEach(pins) { p in
                if let place = p.place {
                    Annotation("", coordinate: NavigateGeometry.coordinate(place)) {
                        HomeRing(tint: p.isReachable ? Theme.text : HomeStyle.dim)
                            .overlay(alignment: place.lon > middle ? .trailing : .leading) {
                                HomePinLabel(name: place.name,
                                             detail: p.isReachable ? p.distanceM.map { HomeText.away($0, units) }
                                                 : String(localized: "out of reach"),
                                             isDim: !p.isReachable, isLeft: place.lon > middle)
                                    .fixedSize()
                                    .offset(x: place.lon > middle ? -24 : 24)
                            }
                    }
                }
            }
            if let station = model.home.station, let place = station.place {
                Annotation("", coordinate: NavigateGeometry.coordinate(place)) {
                    HomeFuelDot()
                        .overlay(alignment: .leading) {
                            Text(verbatim: station.distanceM.map { HomeText.away($0, units) } ?? "")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(Theme.brand)
                                .shadow(color: .black, radius: 3)
                                .fixedSize()
                                .offset(x: 34)
                        }
                }
            }
        }
    }

    @MapContentBuilder
    private func rider(_ road: HomeRoad?) -> some MapContent {
        if let at = riderPoint, moment != .arrived || road == nil {
            Annotation("", coordinate: NavigateGeometry.coordinate(at)) {
                HomePuck(bearing: model.navigation.snapshot.mode.isNavigating ? model.navigation.snapshot.puckBearingDeg : nil)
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

    private var pinMiddle: Double {
        let lons = pins.compactMap { $0.place?.lon } + [riderPoint?.lon].compactMap { $0 }
        guard let lo = lons.min(), let hi = lons.max() else { return 0 }
        return (lo + hi) / 2
    }

    private func framing(_ road: HomeRoad?) -> HomeFraming {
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
                           insets: [insets.top, insets.leading, insets.bottom, insets.trailing].map { Int($0) })
    }

    private static func box(_ c: GeoPoint, radiusM r: Double) -> [GeoPoint] {
        let dLat = r / GeoMath.metresPerDegree
        let dLon = r / (GeoMath.metresPerDegree * max(0.1, cos(c.lat * .pi / 180)))
        return [GeoPoint(lat: c.lat - dLat, lon: c.lon - dLon), GeoPoint(lat: c.lat + dLat, lon: c.lon + dLon)]
    }

    /// Keeps the content in the gap (steps of 8 pt: a card that grows by a hair does not move the map).
    private var insets: EdgeInsets {
        guard let gap, gap.height > 60 else { return EdgeInsets() }
        func step(_ v: CGFloat) -> CGFloat { max(0, (v / 8).rounded() * 8) }
        let isRoad = moment == .destination || moment == .paused
        return EdgeInsets(top: step(gap.minY), leading: isRoad ? 150 : 0, bottom: step(size.height - gap.maxY), trailing: 0)
    }

    // MARK: Scrims

    /// Black behind the header and the cards, clear over the gap.
    private var scrims: some View {
        ZStack {
            VStack(spacing: 0) {
                LinearGradient(stops: [.init(color: .black.opacity(0.94), location: 0),
                                       .init(color: .black.opacity(0.7), location: 0.62),
                                       .init(color: .black.opacity(0), location: 1)],
                               startPoint: .top, endPoint: .bottom)
                    .frame(height: max(170, (gap?.minY ?? 150) + 34))
                Spacer(minLength: 0)
            }
            if let gap {
                VStack(spacing: 0) {
                    Color.clear.frame(height: max(0, gap.maxY - 72))
                    LinearGradient(colors: [.black.opacity(0), .black], startPoint: .top, endPoint: .bottom)
                        .frame(height: 84)
                    Color.black
                }
            }
            if moment == .destination || moment == .paused {
                HStack(spacing: 0) {
                    LinearGradient(stops: [.init(color: .black.opacity(0.92), location: 0),
                                           .init(color: .black.opacity(0.7), location: 0.55),
                                           .init(color: .black.opacity(0), location: 1)],
                                   startPoint: .leading, endPoint: .trailing)
                        .frame(width: 256)
                    Spacer(minLength: 0)
                }
            }
        }
        .allowsHitTesting(false)
    }
}

// MARK: - The road

/// The road the moment is about, ready to draw.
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
    /// What to frame.
    var bounds: [GeoPoint] = []

    @MainActor
    init?(moment: HomeMoment, model: AppModel) {
        let nav = model.navigation.snapshot
        switch moment {
        case .destination:
            guard let p = nav.preview, let route = p.selectedRoute, route.points.count > 1 else { return nil }
            others = NavigateGeometry.alternativeIndices(p).map { NavigateGeometry.coordinates(p.routes[$0].points) }
            fill(route, from: 0, wet: model.home.previewRainVertices, cold: model.home.previewInsights?.coldAhead, model: model)
            if !model.refuel.isActiveRoute { fuel = Self.station(model) }
        case .guided, .paused:
            guard let route = nav.route, route.points.count > 1 else { return nil }
            fill(route, from: nav.progress?.nearestIndex ?? 0, wet: model.deck.eco.rainVertices,
                 cold: model.deck.eco.insights?.coldAhead, model: model)
            if model.refuel.isActiveRoute { fuel = Self.station(model) }
        case .arrived:
            guard let trip = model.home.summary, trip.track.count > 1 else { return nil }
            line = trip.track.map(NavigateGeometry.coordinate)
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
        line = NavigateGeometry.coordinates(Array(points[k...]))
        if k > 0 { done = NavigateGeometry.coordinates(Array(points[...k])) }
        if let rain {
            let a = max(rain.lowerBound, k), b = min(rain.upperBound, points.count - 1)
            if b > a { wet = NavigateGeometry.coordinates(Array(points[a ... b])) }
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

    /// The two corners around every point.
    private static func box(_ points: [GeoPoint]) -> [GeoPoint] {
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
private struct HomeFraming: Equatable {
    var points: [GeoPoint]
    var minimumSideM: Double
    var insets: [Int]

    /// About 100 m: the rider's own jitter does not move the map.
    static func rounded(_ p: GeoPoint) -> GeoPoint {
        GeoPoint(lat: (p.lat * 1000).rounded() / 1000, lon: (p.lon * 1000).rounded() / 1000)
    }

    var position: MapCameraPosition {
        let rect = NavigateGeometry.framingRect(points.map(NavigateGeometry.coordinate), minimumSideMeters: minimumSideM,
                                                bottomPadding: 0.18)
        return rect.map { .rect($0) } ?? .automatic
    }
}

// MARK: - Marks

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
    let name: String
    let detail: String?
    let isDim: Bool
    let isLeft: Bool

    var body: some View {
        VStack(alignment: isLeft ? .trailing : .leading, spacing: 1) {
            Text(verbatim: name)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(isDim ? HomeStyle.dim : Theme.text)
            if let detail {
                Text(verbatim: detail)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(isDim ? HomeStyle.dim : HomeStyle.muted)
            }
        }
        .lineLimit(1)
        .shadow(color: .black, radius: 2)
        .shadow(color: .black, radius: 4)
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
                    .overlay(Circle().strokeBorder(.black, lineWidth: 3))
                    .frame(width: 20, height: 20)
            }
        }
    }
}
