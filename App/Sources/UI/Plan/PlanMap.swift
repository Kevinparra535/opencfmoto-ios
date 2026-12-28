// SPDX-License-Identifier: AGPL-3.0-or-later
// The map of a plan: its road (dashed while it is only straight lines), where it starts and its stops, numbered in
// order. It moves when the plan changes; the rider may move it too.

import SwiftUI
import MapKit
import OpenCfMotoCore
import OpenCfMotoAppModel

struct PlanMap: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let plan: PlanModel
    /// Only this stop and what is around it.
    var focus: UUID?
    /// The header stands over the map.
    var top: Double = 74
    var bottom: Double = 30
    var isInteractive = true
    /// Of several days, the one looked at stands out; `framesDay` also goes to it.
    var marksDay = false
    var framesDay = false
    /// A point touched.
    var onTouch: ((GeoPoint) -> Void)?
    @State private var camera: MapCameraPosition = .automatic

    var body: some View {
        GeometryReader { proxy in
            let look = framing(proxy.size)
            MapReader { reader in
                Map(position: $camera, interactionModes: isInteractive ? [.pan, .zoom] : []) {
                    PlanVeil()
                    road
                    marks
                }
                .mapStyle(.standard(elevation: .flat, emphasis: .muted, pointsOfInterest: onTouch == nil ? .excludingAll : Self.worthAStop))
                .mapControlVisibility(.hidden)
                .onTapGesture(coordinateSpace: .local) { point in
                    guard let onTouch, let c = reader.convert(point, from: .local) else { return }
                    onTouch(GeoPoint(lat: c.latitude, lon: c.longitude))
                }
            }
            .onChange(of: look, initial: true) { old, new in
                let animated = !reduceMotion && old != new && !old.points.isEmpty
                withAnimation(animated ? .easeInOut(duration: 0.7) : nil) { camera = new.position }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("Map of the route"))
    }

    /// To touch a place the rider has to see it: what one stops for on a ride.
    private static let worthAStop = PointOfInterestCategories.including([
        .gasStation, .restaurant, .cafe, .bakery, .hotel, .campground, .parking, .hospital, .pharmacy, .atm, .park, .nationalPark,
        .museum, .beach, .store, .foodMarket,
    ])

    /// Straight lines until the road is drawn.
    private var isDrawn: Bool { plan.isMeasured && plan.road != nil }

    private var line: [CLLocationCoordinate2D] {
        if isDrawn, let points = plan.road?.points { return NavigateGeometry.coordinates(points, maxPoints: 800) }
        return plan.chain.map(NavigateGeometry.coordinate)
    }

    /// The road of the day being looked at.
    private var dayLine: [CLLocationCoordinate2D]? {
        guard marksDay, let points = plan.road?.points, let r = plan.dayVertices(plan.focusDay), points.indices.contains(r.upperBound) else { return nil }
        return NavigateGeometry.coordinates(Array(points[r]), maxPoints: 500)
    }

    @MapContentBuilder
    private var road: some MapContent {
        let c = line
        if c.count > 1 {
            MapPolyline(coordinates: c)
                .stroke(.black.opacity(0.7), style: StrokeStyle(lineWidth: 9, lineCap: .round, lineJoin: .round))
                .mapOverlayLevel(level: .aboveLabels)
            MapPolyline(coordinates: c)
                .stroke(!isDrawn ? Theme.brand.opacity(0.6) : dayLine == nil ? Theme.brand : Color(hex: 0x7A6029),
                        style: StrokeStyle(lineWidth: isDrawn ? 5 : 3, lineCap: .round, lineJoin: .round, dash: isDrawn ? [] : [2, 8]))
                .mapOverlayLevel(level: .aboveLabels)
        }
        if isDrawn, let dayLine {
            MapPolyline(coordinates: dayLine)
                .stroke(Theme.brand, style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
                .mapOverlayLevel(level: .aboveLabels)
        }
        if isDrawn, let wet = plan.rainVertices, let points = plan.road?.points, points.indices.contains(wet.upperBound) {
            MapPolyline(coordinates: NavigateGeometry.coordinates(Array(points[wet]), maxPoints: 400))
                .stroke(HomeStyle.rain, style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
                .mapOverlayLevel(level: .aboveLabels)
        }
    }

    @MapContentBuilder
    private var marks: some MapContent {
        if let start = plan.start {
            Annotation(coordinate: NavigateGeometry.coordinate(start), anchor: .center) {
                PlanStartMark(symbol: PlanText.startSymbol(plan.plan))
            } label: {
                PlanText.startName(plan.plan)
            }
            .annotationTitles(.hidden) // the house says it, and it stands by Apple's name
        }
        let nights = Set(plan.plan.days.dropLast().map { $0.upperBound - 1 })
        ForEach(Array(plan.plan.stops.enumerated()), id: \.element.id) { i, stop in
            Annotation(coordinate: NavigateGeometry.coordinate(stop.place), anchor: .center) {
                if nights.contains(i) {
                    PlanNightMark(isOn: stop.id == focus || !marksDay || plan.plan.day(ofStop: i) == plan.focusDay)
                } else {
                    PlanNumber(number: i + 1 - nights.filter { $0 < i }.count, isOn: stop.id == focus)
                }
            } label: {
                Text(verbatim: stop.place.name)
            }
        }
    }

    private func framing(_ size: CGSize) -> HomeFraming {
        var points = plan.chain
        var side = 2_000.0
        if let focus, let stop = plan.plan.stops.first(where: { $0.id == focus }) {
            points = [stop.place.point]
            side = 6_000
        } else if framesDay, isDrawn, let road = plan.focusedRoad, plan.days.count > 1 {
            points = HomeRoad.box(road.route.points.map(\.point))
        } else if isDrawn, let road = plan.road {
            points += HomeRoad.box(road.points.map(\.point))
        }
        return HomeFraming(points: HomeRoad.box(points).map(HomeFraming.rounded), minimumSideM: side,
                           width: size.width.rounded(), height: size.height.rounded(), top: top, side: 40, bottom: bottom)
    }
}

/// Home's look for a map that moves under the finger: a dark sheet over the ground and the roads, under the names and
/// everything the plan draws. Its red takes away the green of the hills. (Home takes the colour off the whole map and
/// draws over it; here the road would swim behind the map while it is dragged.)
struct PlanVeil: MapContent {
    private static let world = MKMapRect.world

    var body: some MapContent {
        MapPolygon(points: [MKMapPoint(x: Self.world.minX, y: Self.world.minY), MKMapPoint(x: Self.world.maxX, y: Self.world.minY),
                            MKMapPoint(x: Self.world.maxX, y: Self.world.maxY), MKMapPoint(x: Self.world.minX, y: Self.world.maxY)])
            .foregroundStyle(Color(hex: 0x0E0002).opacity(0.68))
            .mapOverlayLevel(level: .aboveRoads)
    }
}

/// The small picture of a plan in the list, from the thinned line the store keeps.
struct PlanThumb: View {
    let plan: PlannedRoute

    var body: some View {
        Canvas { context, size in
            let line = plan.outline?.points ?? plan.stops.map(\.place.point)
            let stops = plan.stops.map(\.place.point)
            guard let place = Self.projection(line + stops, in: size, margin: 14) else { return }
            var path = Path()
            path.addLines(line.map(place))
            let style = StrokeStyle(lineWidth: 3.5, lineCap: .round, lineJoin: .round, dash: plan.outline?.isEstimate == false ? [] : [1, 6])
            context.stroke(path, with: .color(Theme.brand), style: style)
            for p in ([line.first].compactMap { $0 } + stops).map(place) {
                let dot = CGRect(x: p.x - 4.5, y: p.y - 4.5, width: 9, height: 9)
                context.fill(Path(ellipseIn: dot), with: .color(Color(hex: 0x0A0C0F)))
                context.stroke(Path(ellipseIn: dot.insetBy(dx: 1, dy: 1)), with: .color(Theme.text), lineWidth: 2)
            }
        }
        .frame(width: 88, height: 88)
        .background(Color(hex: 0x07090C), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(HomeStyle.line))
        .accessibilityHidden(true)
    }

    /// Fits the points in `size`, north up, one scale for both axes.
    private static func projection(_ points: [GeoPoint], in size: CGSize, margin: CGFloat) -> ((GeoPoint) -> CGPoint)? {
        guard let first = points.first else { return nil }
        let k = cos(first.lat * .pi / 180)
        let xs = points.map { $0.lon * k }, ys = points.map { -$0.lat }
        guard let x0 = xs.min(), let x1 = xs.max(), let y0 = ys.min(), let y1 = ys.max() else { return nil }
        let w = Double(size.width - 2 * margin), h = Double(size.height - 2 * margin)
        let scale = min(w / max(x1 - x0, 1e-6), h / max(y1 - y0, 1e-6))
        let cx = (x0 + x1) / 2, cy = (y0 + y1) / 2
        return { p in
            CGPoint(x: Double(size.width) / 2 + (p.lon * k - cx) * scale, y: Double(size.height) / 2 + (-p.lat - cy) * scale)
        }
    }
}
