// SPDX-License-Identifier: AGPL-3.0-or-later
// What each of Home's moments says («Una pregunta a la vez»): HomeUpper is the bike's half, over the map; HomeLower
// the rider's, over the amber button.

import SwiftUI
import OpenCfMotoCore
import OpenCfMotoAppModel

// MARK: - The bike's half

struct HomeUpper: View {
    let moment: HomeMoment

    var body: some View {
        switch moment {
        case .firstTime:
            EmptyView()
        case .ready:
            HomeTopMetrics()
        case .today:
            HomeTodayHead()
        case .destination:
            HomeDestinationHead()
        case .joining, .failed:
            HomeJoining(moment: moment)
        case .waiting:
            HomeWaiting()
                .frame(maxHeight: .infinity, alignment: .top)
        case .linked, .mirroring:
            VStack(alignment: .leading, spacing: 20) {
                HomeBikeFrame()
                HomeTopMetrics()
            }
            .frame(maxHeight: .infinity, alignment: .top)
        case .riding:
            VStack(alignment: .leading, spacing: 12) {
                HomeBikeFrame()
                HomeTripMetrics()
            }
            .frame(maxHeight: .infinity, alignment: .top)
        case .guided:
            VStack(alignment: .leading, spacing: 16) {
                HomeRouteTitle()
                HomeTripMetrics()
            }
        case .paused:
            HomePausedHead()
        case .arrived:
            HomeArrivedHead()
        }
    }
}

/// The picked place: when you get there, and what the road is.
private struct HomeDestinationHead: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let p = model.navigation.snapshot.preview {
            let units = model.fuel.units
            let route = p.selectedRoute
            VStack(alignment: .leading, spacing: 12) {
                HomeTitle(p.place.name)
                if let route {
                    TimelineView(.everyMinute) { context in
                        HomeMetric(label: Text("Arrival"),
                                   value: DashEcoFormat.clock(context.date.addingTimeInterval(route.durationSec), timeZone: .current), size: 40) {
                            Text("if you leave now")
                        }
                    }
                    let way = HomeFigure(HomeText.distance(route.distanceM, units))
                    HomeMetric(label: Text("Road"), value: way.value, unit: way.unit, size: 40) {
                        if let top = model.home.previewInsights?.climbsTo?.elevationM {
                            Text("\(DeckFormat.duration(Int(route.durationSec))) · climbs to \(HomeText.altitudeText(top, units))")
                        } else {
                            Text(verbatim: DeckFormat.duration(Int(route.durationSec)))
                        }
                    }
                } else if p.loading {
                    HStack(spacing: 10) {
                        ProgressView().tint(Theme.brand)
                        Text("Finding the way…").homeFont(15).foregroundStyle(HomeStyle.soft)
                    }
                } else {
                    Text("No route found to this place").homeFont(15).foregroundStyle(HomeStyle.soft)
                }
            }
            .frame(maxWidth: 250, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// A place's name as the page's title.
struct HomeTitle: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(verbatim: text)
            .homeFont(31, .heavy, limit: 1.3)
            .tracking(-1)
            .foregroundStyle(Theme.text)
            .lineLimit(2)
            .minimumScaleFactor(0.7)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
    }
}

/// Guiding on the phone alone: where to.
private struct HomeRouteTitle: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let snap = model.navigation.snapshot
        VStack(alignment: .leading, spacing: 6) {
            HomeCaption(Text("On the way to"))
            if let name = snap.destination?.name { HomeTitle(name) } else { Text("Your route").homeFont(31, .heavy, limit: 1.3) }
            if let cue = snap.cue {
                Label { Text(verbatim: cue.distanceText) } icon: { Image(systemName: MainStrings.turnSymbol(cue.dir)) }
                    .homeFont(17, .bold)
                    .foregroundStyle(Theme.brand)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The bike is off at a stop: how much is left.
private struct HomePausedHead: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let snap = model.navigation.snapshot
        let units = model.fuel.units
        let since = model.continuity.pausedSince
        TimelineView(.everyMinute) { context in
            VStack(alignment: .leading, spacing: 8) {
                HomeCaption(snap.destination.map { Text("Left to \($0.name)") } ?? Text("To go"))
                let left = snap.progress.map { HomeFigure(HomeText.distance($0.remainM, units)) }
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(verbatim: left?.value ?? "—").homeFont(68, .heavy, limit: 1.15).tracking(-3)
                    Text(verbatim: left?.unit ?? "").homeFont(30, .bold, limit: 1.15).foregroundStyle(HomeStyle.muted)
                }
                .foregroundStyle(Theme.text)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                if let s = snap.tripSecLeft(now: context.date) {
                    Text("Arrival \(DashEcoFormat.clock(context.date.addingTimeInterval(Double(s)), timeZone: .current)) if you leave now")
                        .homeFont(15)
                        .foregroundStyle(HomeStyle.soft)
                }
                if let since {
                    let m = max(0, Int(context.date.timeIntervalSince(since) / 60))
                    Text("Stopped for \(DeckFormat.duration(m * 60))").homeFont(13).foregroundStyle(HomeStyle.muted)
                }
            }
            .accessibilityElement(children: .combine)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The trip that just ended.
private struct HomeArrivedHead: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let trip = model.home.summary {
            VStack(alignment: .leading, spacing: 8) {
                HomeCaption(Text("You arrived · \(DashEcoFormat.clock(trip.arrivedAt, timeZone: .current))"), tint: HomeStyle.mint)
                HomeTitle(trip.place.name)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

// MARK: - The rider's half

struct HomeLower: View {
    @Environment(AppModel.self) private var model
    let moment: HomeMoment

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            switch moment {
            case .firstTime, .joining, .failed:
                EmptyView()
            case .ready:
                HomeOffer()
                if model.home.isFuelLow { HomeRefuelCard() }
                HomeSearchButton()
                if model.home.fuelReach != nil {
                    Text("The marked area is about how far you get before the reserve.")
                        .homeFont(13)
                        .foregroundStyle(HomeStyle.muted)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 2)
                        .padding(.top, 2)
                } else {
                    HomePlaces()
                }
            case .today:
                HomeTodayCards()
            case .waiting:
                HomeSearchButton()
                HomePlaces()
            case .linked, .mirroring:
                HomeOffer()
                if model.home.isFuelLow { HomeRefuelCard() }
                HomeSearchButton()
                HomePlaces()
            case .destination:
                if let p = model.navigation.snapshot.preview, p.stop == nil, !p.isCircuit {
                    PlaceCard(place: p.place, elevationM: model.home.previewArrival?.elevationM)
                }
                HomeRoutePicker()
                HomeNotices(title: Text("Before setting off"), list: model.home.checklist)
            case .riding:
                HomeProfileStrip()
                if let next = model.home.nextAhead { HomeNoticeRow(notice: next, underway: true) }
                HomeTripActions()
            case .guided:
                if let next = model.home.nextAhead { HomeNoticeRow(notice: next, underway: true) }
                HomeTripActions()
            case .paused:
                HomeNotices(title: Text("Before going on"), list: Array(model.home.ahead.filter(Self.matters).prefix(2)),
                            underway: true, atStop: true)
                HomeRefueledRow()
            case .arrived:
                HomeArrivedCards()
            }
            if let id = model.garage.selected?.id { FuelUndoBar(bikeId: id) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// At a stop only what changes something: what to wear, where to refuel.
    private static func matters(_ n: HomeNotice) -> Bool {
        switch n {
        case .rain, .cold, .fuelStop: return true
        case .loadingSky, .noSky, .clear, .fuelOK, .fuelTight: return false
        }
    }
}

/// «¿A dónde vamos?»
private struct HomeSearchButton: View {
    @Environment(\.mainRouter) private var router

    var body: some View {
        Button {
            router?.homeSheet = .search
        } label: {
            HStack(spacing: 14) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 21, weight: .bold))
                    .foregroundStyle(Theme.brand)
                    .accessibilityHidden(true)
                Text("Where are we going?")
                    .homeFont(19, .bold, limit: 1.4)
                    .foregroundStyle(Theme.text)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 20)
            .frame(maxWidth: .infinity, minHeight: 62)
            .homeTile(24, fill: HomeStyle.field)
        }
        .buttonStyle(HomePressStyle())
        .accessibilityHint(Text("Search a place or address…"))
    }
}

/// Up to three places one tap away.
private struct HomePlaces: View {
    @Environment(AppModel.self) private var model
    @Environment(\.mainRouter) private var router
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let places = model.home.places
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
        layout {
            ForEach(Array(places.enumerated()), id: \.element.id) { i, p in
                Button {
                    open(p)
                } label: {
                    tile(p)
                }
                .buttonStyle(HomePressStyle())
                .homeRise(Double(i) * 0.07)
            }
        }
        // As tall as the longest name asks for, all three alike; the spare height is the map's.
        .fixedSize(horizontal: false, vertical: true)
    }

    private func open(_ p: HomePlace) {
        if let place = p.place {
            model.home.pick(place)
        } else if case let .nearby(chip) = p.kind, model.navigation.poiChips.indices.contains(chip) {
            model.navigation.searchNearby(model.navigation.poiChips[chip])
            router?.homeSheet = .search
        }
    }

    private func tile(_ p: HomePlace) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: symbol(p))
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(HomeStyle.soft)
                    .accessibilityHidden(true)
                Spacer(minLength: 0)
                Text(verbatim: p.distanceM.map { HomeText.away($0, model.fuel.units) } ?? "")
                    .homeFont(13, .bold, limit: 1.3)
                    .foregroundStyle(p.isReachable ? Theme.brand : HomeStyle.dim)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .accessibilityLabel(p.distanceM.map { Text("about \(HomeText.distance($0, model.fuel.units))") } ?? Text(verbatim: ""))
            }
            Spacer(minLength: 0)
            Text(verbatim: title(p))
                .homeFont(14, .bold, limit: 1.4)
                .foregroundStyle(p.isReachable ? Theme.text : HomeStyle.muted)
                .multilineTextAlignment(.leading)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, minHeight: 84, maxHeight: .infinity, alignment: .topLeading)
        .homeTile(22)
        .accessibilityElement(children: .combine)
        .accessibilityHint(Text("Shows the route preview"))
    }

    private func title(_ p: HomePlace) -> String {
        if case let .nearby(chip) = p.kind { return DeckLabels.nearbyTitle(DeckModel.nearbyChips.firstIndex(of: chip) ?? 0) }
        return p.place?.name ?? ""
    }

    private func symbol(_ p: HomePlace) -> String {
        switch p.kind {
        case .home: return "house.fill"
        case .favorite: return "star.fill"
        case .recent: return "clock"
        case let .nearby(chip): return DeckLabels.nearbySymbol(DeckModel.nearbyChips.firstIndex(of: chip) ?? 0)
        }
    }
}

/// A trip left half-way: go on with it, or not.
private struct HomeOffer: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let offer = model.continuity.offer {
            HomeRow(tone: .amber, symbol: "arrow.uturn.forward", title: Text("Go on to \(offer.name)?"),
                    detail: offer.remaining.map { Text("\($0) to go") }) {
                HStack(spacing: 8) {
                    Button {
                        model.continuity.declineOffer()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(HomeStyle.muted)
                            .frame(width: 44, height: 44)
                    }
                    .buttonStyle(HomePressStyle())
                    .accessibilityLabel(Text("No, thanks"))
                    HomeRowButton(title: Text("Go on"), filled: true) { model.continuity.acceptOffer() }
                }
            }
            .homeRise()
        }
    }
}

/// The range is low: the nearest station, one tap away.
private struct HomeRefuelCard: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let station = model.home.station
        HomeRow(tone: .coral, symbol: "fuelpump.fill", title: Text("Refuel before you go"),
                detail: station?.place.map { p in
                    Text(verbatim: [p.name, station?.distanceM.map { HomeText.away($0, model.fuel.units) }]
                        .compactMap { $0 }.joined(separator: " · "))
                }) {
            if let place = station?.place {
                HomeRowButton(title: Text("Go refuel"), tint: HomeStyle.coral, filled: true) { model.home.pick(place) }
            }
        }
        .homeRise()
    }
}

/// «Rápida · Divertida»; a place picked on the way: as a stop, or instead.
private struct HomeRoutePicker: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let options = model.home.routeOptions
        if options.count > 1 {
            Group {
                if typeSize.isAccessibilitySize {
                    VStack(spacing: 4) { segments(options, stacked: false) }
                } else {
                    // Two: name and time side by side. Three: one over the other, so that no name is cut.
                    HStack(spacing: 4) { segments(options, stacked: options.count > 2) }
                }
            }
            .padding(4)
            .homeTile(22, fill: HomeStyle.bar)
        }
    }

    private func segments(_ options: [HomeRouteOption], stacked: Bool) -> some View {
        ForEach(options) { o in
            let layout = stacked ? AnyLayout(VStackLayout(spacing: 1)) : AnyLayout(HStackLayout(spacing: 7))
            Button {
                DeckHaptics.select()
                model.navigation.selectRoute(o.id)
            } label: {
                layout {
                    title(o).homeFont(15, .bold, limit: 1.4)
                    Text(verbatim: DeckFormat.duration(Int(o.durationSec))).homeFont(stacked ? 12 : 13, limit: 1.4)
                }
                .foregroundStyle(o.isSelected ? Theme.text : HomeStyle.muted)
                .lineLimit(1)
                .padding(.horizontal, 8)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(o.isSelected ? HomeStyle.tileHigh : .clear, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay {
                    if o.isSelected {
                        RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Theme.brand.opacity(0.55), lineWidth: 1.5)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(HomePressStyle())
            .accessibilityAddTraits(o.isSelected ? .isSelected : [])
        }
    }

    private func title(_ o: HomeRouteOption) -> Text {
        switch o.kind {
        case let .route(name): return Text(verbatim: name)
        case .asStop: return Text("As a stop")
        case .asDestination: return Text("Go there")
        }
    }
}

/// «ANTES DE SALIR» / «ANTES DE SEGUIR».
private struct HomeNotices: View {
    let title: Text
    let list: [HomeNotice]
    var underway = false
    var atStop = false

    var body: some View {
        if !list.isEmpty {
            HomeCreditedCaption(title: title, showsCredit: list.contains { $0.id != "fuel" && $0 != .loadingSky && $0 != .noSky })
            .padding(.horizontal, 2)
            .padding(.top, 6)
            ForEach(Array(list.enumerated()), id: \.element.id) { i, notice in
                HomeNoticeRow(notice: notice, underway: underway, atStop: atStop)
                    .homeRise(0.1 + Double(i) * 0.09)
            }
        }
    }
}

/// «Cambiar destino · Terminar ruta».
private struct HomeTripActions: View {
    @Environment(AppModel.self) private var model
    @Environment(\.mainRouter) private var router

    var body: some View {
        HStack(spacing: 8) {
            tile("star.fill", Text("Change destination")) { router?.homeSheet = .search }
            tile("flag.fill", Text("End route")) { model.navigation.endNavigation() }
        }
    }

    private func tile(_ symbol: String, _ title: Text, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 9) {
                Image(systemName: symbol).font(.system(size: 14, weight: .bold)).foregroundStyle(HomeStyle.soft).accessibilityHidden(true)
                title.homeFont(14.5, .bold, limit: 1.4).foregroundStyle(Theme.text)
            }
            .lineLimit(2)
            .minimumScaleFactor(0.7)
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, minHeight: 54)
            .homeTile(18)
        }
        .buttonStyle(HomePressStyle())
    }
}

/// At a stop, the range asks whether the rider refuelled.
private struct HomeRefueledRow: View {
    @Environment(AppModel.self) private var model
    var atEnd = false

    var body: some View {
        if let state = model.fuel.current, state.isSetUp, let km = state.estimate.kmToReserve {
            let range = FuelFormat.range(km, units: model.fuel.units).text
            HomeRow(tone: .amber, symbol: "fuelpump.fill", title: Text("Range \(range)"),
                    detail: atEnd ? Text("To the reserve") : Text("Did you use the stop?")) {
                if model.fuel.canLogNow {
                    HomeRowButton(title: Text("Refueled")) { model.fuel.present(.refuel(bikeId: state.bikeId, late: false)) }
                }
            }
            .homeRise(0.28)
        }
    }
}

/// The finished trip's figures, and what is worth keeping of it.
private struct HomeArrivedCards: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if let trip = model.home.summary {
            let units = model.fuel.units
            Group {
                if typeSize.isAccessibilitySize {
                    VStack(alignment: .leading, spacing: 14) { figures(trip, units) }
                } else {
                    // Each as wide as it needs; only when they do not fit, in equal parts.
                    ViewThatFits(in: .horizontal) {
                        HStack(alignment: .top, spacing: 14) { figures(trip, units) }.fixedSize()
                        HStack(alignment: .top, spacing: 10) { figures(trip, units) }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 2)
            .padding(.bottom, 12)
            if !model.navigation.favorites.contains(where: { $0.isSameLocation(as: trip.place) }) {
                Button {
                    model.navigation.saveFavorite(trip.place)
                } label: {
                    HomeRow(tone: .plain, symbol: "star.fill", title: Text("Save this place"),
                            detail: Text("To come back with one tap")) {
                        Image(systemName: "chevron.right").font(.system(size: 14, weight: .bold)).foregroundStyle(HomeStyle.muted)
                    }
                }
                .buttonStyle(HomePressStyle())
                .homeRise()
            }
            HomeRefueledRow(atEnd: true)
        }
    }

    @ViewBuilder
    private func figures(_ trip: HomeTripSummary, _ units: MapUnits) -> some View {
        let way = HomeFigure(HomeText.distance(trip.distanceM, units))
        HomeMetric(label: Text("Road"), value: way.value, unit: way.unit, size: 36) {
            if trip.isRecorded { Text("saved in Trips") }
        }
        let time = HomeText.time(trip.movingSec)
        HomeMetric(label: Text("Riding"), value: time.value, unit: time.unit, size: 36) {
            switch trip.stops {
            case 0: Text("without a stop")
            case 1: Text("one stop")
            default: Text("\(trip.stops) stops")
            }
        }
        if let high = trip.highestM {
            let top = HomeText.altitude(high, units)
            HomeMetric(label: Text("Highest"), value: top.value, unit: top.unit, size: 36) {
                if let c = trip.coldestC { Text("down to \(DeckFormat.temperature(c, units))") }
            }
        }
    }
}

// MARK: - First time

/// No bike yet: what to do, once.
struct HomeFirstTime: View {
    @Environment(\.mainRouter) private var router

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 10) {
                        MainBrandMark(height: 30).foregroundStyle(Theme.brand)
                        Text(verbatim: "RoadTrip").homeFont(18, .bold, limit: 1.4).foregroundStyle(Theme.text)
                    }
                    .frame(minHeight: 48)
                    .accessibilityElement(children: .combine)
                    Spacer(minLength: 28)
                    HomeScanPicture()
                        .frame(maxWidth: .infinity)
                    Spacer(minLength: 36)
                    Text("Let's start with your bike")
                        .homeFont(44, .heavy, limit: 1.15)
                        .tracking(-1.8)
                        .foregroundStyle(Theme.text)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    Text("Turn it on, open MotoPlay on the dash and point the phone at the QR code. Only once.")
                        .homeFont(17, .medium)
                        .foregroundStyle(HomeStyle.soft)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 14)
                    Spacer(minLength: 28)
                    HomePrimaryButton(symbol: "qrcode.viewfinder", title: Text("Scan the code"), height: 80, symbolSize: 26, glows: true) {
                        router?.scan(then: .connect)
                    }
                    Button {
                        router?.homeSheet = .manualPairing
                    } label: {
                        Text("Type the details by hand")
                            .homeFont(16, .bold)
                            .foregroundStyle(Theme.text)
                            .frame(maxWidth: .infinity, minHeight: 52)
                            .homeTile(20, fill: HomeStyle.tile)
                    }
                    .buttonStyle(HomePressStyle())
                    .padding(.top, 12)
                    Button {
                        router?.exploresWithoutBike = true
                    } label: {
                        Text("Explore without a bike")
                            .homeFont(15, .bold)
                            .foregroundStyle(HomeStyle.soft)
                            .frame(maxWidth: .infinity, minHeight: 48)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(HomePressStyle())
                    .padding(.top, 6)
                }
                .padding(.horizontal, 20)
                .frame(maxWidth: 600, minHeight: proxy.size.height)
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }
}

/// The dash with its code between the camera's corners.
private struct HomeScanPicture: View {
    var body: some View {
        Image(systemName: "qrcode")
            .font(.system(size: 66, weight: .medium))
            .foregroundStyle(.black)
            .frame(width: 84, height: 84)
            .background(Theme.text, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .padding(18)
            .overlay {
                Image(systemName: "viewfinder")
                    .font(.system(size: 128, weight: .ultraLight))
                    .foregroundStyle(Theme.brand)
            }
            .frame(width: 270, height: 142)
            .homeTile(18, fill: Color(hex: 0x0E1116), line: Color.white.opacity(0.18), lineWidth: 2)
            .accessibilityHidden(true)
    }
}
