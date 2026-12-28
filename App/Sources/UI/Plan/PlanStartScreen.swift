// SPDX-License-Identifier: AGPL-3.0-or-later
// Where a plan starts and when (design «RutaSalida»): from where the rider is, from home, or from a point under the
// pin, moving the map. Below, what the sky says about that hour.

import SwiftUI
import MapKit
import OpenCfMotoCore
import OpenCfMotoAppModel

struct PlanStartScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.mainRouter) private var router
    @Environment(\.dismiss) private var dismiss
    let plan: PlanModel
    @State private var camera: MapCameraPosition = .automatic
    /// Under the pin.
    @State private var middle: GeoPoint?
    /// The map was moved: the point under the pin waits for the button.
    @State private var choosesPoint = false

    var body: some View {
        PlanPage(share: 0.44) {
            map
        } header: {
            PlanHeader(title: Text("Starting point"), subtitle: Text("Move the map to the point"), back: { dismiss() }) {
                HomeHeaderButton(tint: Theme.brand) {
                    choosesPoint = false
                    plan.startFromHere()
                    look()
                } content: {
                    Image(systemName: "location.fill").accessibilityLabel(Text("Where you are"))
                }
            }
        } content: {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    places
                    when
                    if plan.plan.isRideable { PlanSkyRow(plan: plan) }
                }
                .padding(.horizontal, HomeStyle.side)
                .padding(.vertical, 6)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollIndicators(.hidden)
        } dock: {
            HomePrimaryButton(symbol: "checkmark", title: choosesPoint ? Text("Start from here") : Text("Done")) {
                if choosesPoint, let middle {
                    plan.setStart(.place(Place(name: model.plans.pointOnMap, lat: middle.lat, lon: middle.lon)))
                }
                dismiss()
            }
        }
        .planSwipeBack()
        .planOnScreen(plan, sky: true)
        .onAppear { if !choosesPoint { look() } }
        .onChange(of: plan.start) { _, _ in if !choosesPoint { look() } }
        .onChange(of: camera.positionedByUser) { _, moved in if moved { choosesPoint = true } }
    }

    private func look() {
        guard let start = plan.start else { return }
        withAnimation(.easeInOut(duration: 0.5)) {
            camera = .region(MKCoordinateRegion(center: NavigateGeometry.coordinate(start), latitudinalMeters: 6_000, longitudinalMeters: 6_000))
        }
    }

    // MARK: The map

    private var map: some View {
        Map(position: $camera, interactionModes: [.pan, .zoom]) {
            PlanVeil()
            if let road = plan.road, !road.isDirectFallback, !choosesPoint {
                MapPolyline(coordinates: NavigateGeometry.coordinates(road.points, maxPoints: 800))
                    .stroke(Theme.brand.opacity(0.55), style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
                    .mapOverlayLevel(level: .aboveLabels)
            }
            ForEach(Array(plan.plan.stops.enumerated()), id: \.element.id) { i, stop in
                Annotation(coordinate: NavigateGeometry.coordinate(stop.place), anchor: .center) { PlanNumber(number: i + 1) } label: {
                    Text(verbatim: stop.place.name)
                }
            }
            if let home = model.navigation.home, plan.plan.start != .home || choosesPoint {
                Annotation(coordinate: NavigateGeometry.coordinate(home), anchor: .center) { PlanStartMark(symbol: "house.fill") } label: { Text("Home") }
            }
        }
        .mapStyle(.standard(elevation: .flat, emphasis: .muted, pointsOfInterest: .excludingAll))
        .mapControlVisibility(.hidden)
        .onMapCameraChange(frequency: .continuous) { context in
            let c = context.region.center
            middle = GeoPoint(lat: c.latitude, lon: c.longitude)
        }
        .overlay {
            Image(systemName: "mappin")
                .font(.system(size: 40, weight: .bold))
                .foregroundStyle(Theme.brand)
                .shadow(color: .black, radius: 4)
                // Its foot on the point.
                .offset(y: -20)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .accessibilityLabel(Text("Map of the route"))
    }

    // MARK: Where

    private var places: some View {
        VStack(alignment: .leading, spacing: 9) {
            HomeCaption(Text("It starts from"))
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    chip("location.fill", Text("Where you are"), on: !choosesPoint && plan.plan.start == .here) {
                        choosesPoint = false
                        plan.startFromHere()
                        look()
                    }
                    if model.navigation.home != nil {
                        chip("house.fill", Text("Home"), on: !choosesPoint && plan.plan.start == .home) {
                            choosesPoint = false
                            plan.setStart(.home)
                            look()
                        }
                    }
                    chip("mappin", Text("This point"), on: isPoint) { choosesPoint = true }
                }
            }
            .scrollIndicators(.hidden)
            if isPoint, let away = fromHome {
                Text("\(away) from your home").homeFont(14).foregroundStyle(HomeStyle.soft)
            }
        }
    }

    private var isPoint: Bool {
        if choosesPoint { return true }
        if case .place = plan.plan.start { return true }
        return false
    }

    private var fromHome: String? {
        guard let home = model.navigation.home, let p = choosesPoint ? middle : plan.start?.point else { return nil }
        return HomeText.away(GeoMath.haversineM(home.point, p), model.fuel.units)
    }

    // MARK: When

    private var when: some View {
        VStack(alignment: .leading, spacing: 9) {
            HomeCaption(Text("When"))
            HStack(spacing: 6) {
                let suggested = plan.hasDepartureAhead ? plan.nextDepartAt : nextSunday
                chip(nil, Text("Now"), on: !plan.hasDepartureAhead, isWide: true) { plan.setDeparture(nil) }
                if let suggested {
                    chip(nil, PlanText.day(suggested), on: plan.hasDepartureAhead, isWide: true) { plan.setDeparture(suggested) }
                }
                chip("calendar", Text("Choose"), on: false, isWide: true) { router?.show(.planDate, of: plan.id) }
            }
        }
    }

    private var nextSunday: TimeInterval? { PlanIdea.next(weekday: 1, hour: 7, after: Date(), calendar: .current) }

    private func chip(_ symbol: String?, _ title: Text, on: Bool, isWide: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 7) {
                if let symbol { Image(systemName: symbol).font(.system(size: 13, weight: .bold)).accessibilityHidden(true) }
                title.homeFont(14.5, .bold, limit: 1.4).lineLimit(1).minimumScaleFactor(0.7)
            }
            .foregroundStyle(on ? Theme.brand : Theme.text)
            .padding(.horizontal, isWide ? 10 : 12)
            .frame(maxWidth: isWide ? .infinity : nil, minHeight: 46)
            .homeTile(17, fill: on ? Color(hex: 0x17130A) : HomeStyle.tile, line: on ? Theme.brand : HomeStyle.line, lineWidth: on ? 1.5 : 1)
        }
        .buttonStyle(HomePressStyle())
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// What the sky says about the plan's hour: the first thing worth knowing.
struct PlanSkyRow: View {
    let plan: PlanModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if plan.isBeyondForecast {
                HomeRow(tone: .plain, symbol: "cloud", title: Text("No forecast for that day yet"), detail: Text("It comes about a week before"))
            } else if let first = plan.skyNotices.first {
                HomeNoticeRow(notice: first)
                if plan.insights?.hasWeather == true { HomeSkyCredit() }
            }
        }
    }
}
