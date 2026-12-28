// SPDX-License-Identifier: AGPL-3.0-or-later
// Ported from OpenCfMoto (Android) MainActivity.kt (first-run gate, error dialogs §7.5.8, scanner
// on "no bike", mirror / map hand-offs) adapted to one SwiftUI NavigationStack.
//
// RootView owns:
// - the NavigationStack (typed `MainRoute` destinations; Home pushes them),
// - the onboarding gate (`permissions.hasCompletedOnboarding`),
// - the app-wide overlays: transient banner, ConnectionIssue alerts, the "Import settings?"
//   confirmation of a pack opened from another app, the manual Wi-Fi join sheet, the root QR
//   scanner sheet and the pocket-mode («Modo bolsillo») full-screen cover,
// - the dash's "type on phone" request when the top screen has no search field (back to Home),
// - Home's own sheets (`MainRouter.homeSheet`: search, what the bike shows, help, a bike by hand — HomeSheets.swift),
// - the fuel sheets (`FuelModel.sheet`: «¿Cuál es tu moto?», «Cargué gasolina», «Corregir nivel», the
//   profile editor), presented only after a rider tap (`FuelModel.present`), never by themselves,
// - UI/UX P0: the «Modo bolsillo» countdown card after Connect / Go (PocketCountdownCard.swift) and
//   what only the UI knows about it — the keyboard or a root sheet is up, or the rider moved to
//   another screen, or touched it anywhere (WindowTouchObserver.swift): the phone is in use, so no
//   countdown runs then (UX-01); an opened GPX track opens the Map hub, which shows it as a preview (UX-17).
// Alerts are attached to exactly one level at a time (the root when nothing is presented, else
// inside the presented sheet / cover) because a view that is already presenting cannot present an
// alert on iOS.

import SwiftUI
import UIKit
import Combine
import OpenCfMotoAppModel
import OpenCfMotoCore

struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    @State private var router = MainRouter()
    /// `-uiScreen` / `-uiOrientation` launch arguments (CI screenshots); nil / false in normal use.
    private let launchScreen: RootLaunchScreen?
    private let launchLandscape: Bool
    /// `-uiDashSheet` (with `-uiScreen dash`): a dash sheet to open on the Dash view ("music").
    private let launchDashSheet: String?
    /// `-uiSettingsAnchor` (with `-uiScreen settings`): the Settings section to scroll to ("music").
    private let launchSettingsAnchor: String?
    @State private var launchApplied = false

    init(launchScreen: RootLaunchScreen? = nil, launchLandscape: Bool = false, launchDashSheet: String? = nil,
         launchSettingsAnchor: String? = nil) {
        self.launchScreen = launchScreen
        self.launchLandscape = launchLandscape
        self.launchDashSheet = launchDashSheet
        self.launchSettingsAnchor = launchSettingsAnchor
    }

    var body: some View {
        NavigationStack(path: $router.path) {
            Group {
                if model.permissions.hasCompletedOnboarding {
                    HomeScreen()
                } else {
                    OnboardingScreen()
                }
            }
            .navigationDestination(for: MainRoute.self) { route in
                destination(for: route)
            }
        }
        .environment(\.mainRouter, router)
        .overlay(alignment: .top) {
            RootBannerOverlay()
        }
        .overlay(alignment: .bottom) {
            PocketCountdownOverlay()
        }
        .background {
            // Any touch on the phone ends a running «Modo bolsillo» countdown (review PH-2).
            WindowTouchObserver { model.ride.phoneTouched() }
                .frame(width: 0, height: 0)
                .accessibilityHidden(true)
        }
        .connectionIssueAlert(isActive: !isRootPresenting)
        .pendingImportAlert(isActive: !isRootPresenting)
        .sheet(item: $router.scanRequest, onDismiss: runScanFollowUp) { request in
            NavigationStack {
                ScanScreen(showsCancelButton: true, forRoute: request.forRoute) { _ in
                    router.pendingFollowUp = request.followUp
                }
            }
            .connectionIssueAlert(isActive: true)
            .pendingImportAlert(isActive: true)
        }
        .sheet(item: $router.homeSheet, onDismiss: homeSheetClosed) { sheet in
            HomeSheetView(sheet: sheet)
                .environment(\.mainRouter, router)
                .connectionIssueAlert(isActive: true)
                .pendingImportAlert(isActive: true)
        }
        .sheet(item: manualJoinBinding) { prompt in
            ManualJoinPromptSheet(prompt: prompt)
                .connectionIssueAlert(isActive: true)
                .pendingImportAlert(isActive: true)
        }
        .sheet(item: fuelSheetBinding) { sheet in
            FuelSheetView(sheet: sheet)
                .connectionIssueAlert(isActive: true)
                .pendingImportAlert(isActive: true)
        }
        .fullScreenCover(item: rootCoverBinding) { cover in
            // One cover for both: switching between pocket mode and the deck swaps what it shows.
            Group {
                switch cover {
                case .pocket: RideModeOverlay()
                case .deck: DeckScreen()
                }
            }
            .connectionIssueAlert(isActive: true)
            .pendingImportAlert(isActive: true)
        }
        .onChange(of: model.permissions.hasCompletedOnboarding) { _, completed in
            // Settings ▸ "Show onboarding again": show it right away instead of under the stack.
            if !completed { router.path.removeAll() }
            if completed { showPendingGpx(); showArrivedRoute(); showArrivedCard() }
        }
        .onChange(of: router.path) { old, new in
            // A plan none of the pages shows any more is closed (what was not saved goes back).
            for id in Set(old.compactMap(\.planID)).subtracting(new.compactMap(\.planID)) { model.plans.close(id) }
        }
        .modifier(RootP0Hooks(router: router, showPendingGpx: showPendingGpx, showArrivedRoute: showArrivedRoute,
                               showArrivedCard: showArrivedCard))
        .onChange(of: model.connection.issue, initial: true) { _, issue in
            // Android: Connect without a saved bike opens the QR scanner (§7.5.4).
            guard issue == .noBikePaired else { return }
            model.connection.dismissIssue()
            if model.permissions.hasCompletedOnboarding {
                router.scan(then: .connect)
            }
        }
        .onChange(of: typeOnPhoneNeedsHome, initial: true) { _, needsHome in
            // The dash asked to type on the phone but the top screen has no search field.
            if needsHome { router.path.removeAll() }
        }
        .task { await applyLaunchOptions() }
    }

    /// The dash's "type on phone" request can be shown now, but the top screen (Settings, Trips,
    /// Controls, Garage, Logs, About, Mirror) has no search field: go back to Home, whose search sheet takes
    /// it (MainTypeOnPhone.swift). The Map hub and the Dash view — or the one of them they pushed —
    /// take it themselves.
    private var typeOnPhoneNeedsHome: Bool {
        guard model.permissions.hasCompletedOnboarding, let top = router.path.last,
              MainTypeOnPhone.isActionable(model: model, router: router, scenePhase: scenePhase) else { return false }
        return top != .navigate && top != .dashPreview
    }

    // MARK: - Launch arguments (CI screenshots)

    /// Opens the `-uiScreen` destination once, after the first layout pass. A launched screen stays
    /// as launched: no «Modo bolsillo» countdown covers it (CI screenshots).
    private func applyLaunchOptions() async {
        guard !launchApplied, launchScreen != nil || launchLandscape else { return }
        launchApplied = true
        if launchScreen != nil { model.ride.offersPocketMode = false }
        try? await Task.sleep(for: .milliseconds(400))
        if launchLandscape { RootLaunchOrientation.applyLandscape() }
        guard let screen = launchScreen else { return }
        switch screen {
        case .home:
            Log.i("UI", "-uiScreen home")
        case let .route(route):
            Log.i("UI", "-uiScreen \(route)")
            if route == .trips { router.tripsPane = .done }
            router.path = [route]
            if route == .dashPreview, let sheet = launchDashSheet { await openDashSheet(sheet) }
        case .onboarding:
            Log.i("UI", "-uiScreen onboarding")
            model.permissions.resetOnboarding()
        case .scan:
            Log.i("UI", "-uiScreen scan")
            router.scan(then: .none)
        case .ride:
            Log.i("UI", "-uiScreen ride")
            MainRideMode.enter(model.ride)
        case .gpxPreview:
            Log.i("UI", "-uiScreen gpx")
            await openDemoGpxPreview()
        case .pocketOffer:
            Log.i("UI", "-uiScreen pocketOffer")
            model.ride.showPocketOfferForScreenshot()
        case .fuel:
            guard let id = model.garage.selected?.id else {
                Log.w("UI", "-uiScreen fuel: no bike in the garage")
                return
            }
            Log.i("UI", "-uiScreen fuel")
            router.path = [.garage, .garageBike(id)]
        case .garageBikes:
            Log.i("UI", "-uiScreen garagebikes")
            router.path = [.garage, .garageBikes]
        case .garageLoad:
            guard let id = model.garage.selected?.id else { return }
            Log.i("UI", "-uiScreen garageload")
            model.fuel.setUsualLoad(RideLoad(passenger: true, luggage: true), for: id)
            router.path = [.garage]
        case .controlsStar:
            Log.i("UI", "-uiScreen controlsstar")
            if let bars = model.core.services.handlebar as? PreviewHandlebar {
                model.controls.setRemoteEnabled(true)
                model.controls.setVolumeButtonsEnabled(true)
                bars.sound = .other
                let now = model.core.services.clock.now()
                for k in 0 ..< 4 { bars.emit(HandlebarSignal(event: .select, time: now + Double(k), steps: 1)) }
            }
            router.path = [.controls]
        case .garageRange, .garageAdapter:
            guard let id = model.garage.selected?.id else { return }
            Log.i("UI", "-uiScreen \(screen)")
            if screen == .garageAdapter {
                // The demo's adapter, already chosen: its level waits for the rider's word.
                model.obd.open(bikeId: id)
                model.obd.search()
                if let a = model.obd.found.first { model.obd.choose(a) }
            }
            router.path = [.garage, screen == .garageRange ? .garageRange(id) : .garageAdapter(id)]
        case .refuel, .fuelPicker, .fuelEdit, .fuelLevel, .fuelReading:
            guard let id = model.garage.selected?.id else {
                Log.w("UI", "-uiScreen \(screen): no bike in the garage")
                return
            }
            let sheet: FuelSheet
            switch screen {
            case .fuelPicker: sheet = .picker(bikeId: id, fromPrompt: true)
            case .fuelEdit: sheet = .editProfile(bikeId: id)
            case .fuelLevel: sheet = .level(bikeId: id)
            case .fuelReading: sheet = .reading(bikeId: id)
            default: sheet = .refuel(bikeId: id, late: false)
            }
            let outcome = model.fuel.present(sheet) ? "opened" : "refused while moving"
            Log.i("UI", "-uiScreen \(screen) (sheet \(outcome))")
        case .fuelMoving:
            // The demo GPS only reports while something needs it: the location preview turns it on, so
            // the fuel card sees the 45 km/h ride and shows its moving lock.
            model.ride.startLocationPreview()
            Log.i("UI", "-uiScreen fuelMoving (location preview on)")
        case .routeVerdict:
            await openRouteVerdict()
        case .deck:
            // The demo GPS reports while something needs it: the location preview shows the speed and cue.
            Log.i("UI", "-uiScreen deck")
            model.ride.startLocationPreview()
            MainDeck.enter(model.ride)
        case .deckRoute:
            Log.i("UI", "-uiScreen deckroute")
            model.ride.startLocationPreview()
            MainDeck.enter(model.ride)
            model.deck.select(.route)
        case .deckPreview:
            await openDeckPreview()
        case .deckMusic:
            // No location preview: the rider stands still, so the deck shows the demo song's lyrics.
            Log.i("UI", "-uiScreen deckmusic")
            MainDeck.enter(model.ride)
            model.deck.select(.music)
        case .deckRide, .deckPlaces, .deckStop:
            await openDeckRide(places: screen == .deckPlaces, stop: screen == .deckStop)
        case .dashRoute:
            await openDashRoute()
        case let .deckTrip(stage):
            MainDeck.enter(model.ride)
            model.ride.startLocationPreview()
            await model.rideDemoPlan(stage) { AppPlatform.shared.demoStand(at: $0) }
            Log.i("UI", "-uiScreen deck\(stage.rawValue)")
        case let .homeMoment(moment):
            await openHome(moment)
        case let .place(shot):
            await openPlace(shot)
        case let .cloud(shot):
            if shot != .off { model.useDemoCloud(found: shot == .found) }
            router.open(.cloudCopy)
            Log.i("UI", "-uiScreen cloud\(shot.rawValue)")
        case let .plans(page):
            openPlans(page)
        case let .homeSheet(sheet):
            Log.i("UI", "-uiScreen home + \(sheet.rawValue)")
            router.homeSheet = sheet
        }
    }

    /// `-uiScreen plans`, `planedit`…: «Mis rutas» with the demo's plans (DemoPlans: made-up roads and sky).
    private func openPlans(_ page: RootLaunchScreen.PlansPage) {
        let plans = model.plans
        router.tripsPane = .todo
        if page == .received || page == .receivedbad {
            // «Domingo de páramo», as it leaves another phone.
            router.path = [.trips]
            guard let id = plans.routes.first(where: { $0.stops.count == 4 })?.id, let mine = plans.open(id) else { return }
            Task { @MainActor in
                for _ in 0 ..< 60 where !mine.isMeasured { try? await Task.sleep(for: .milliseconds(100)) }
                let link = mine.shared(.init(includesNotes: true)).link
                plans.delete(id)
                plans.forgetDeleted()
                if let url = URL(string: page == .received ? link : String(link.dropLast(4))) {
                    model.handleOpenURL(url)
                    // Its notice goes by itself: said again for the picture.
                    for _ in 0 ..< 5 where page == .receivedbad {
                        try? await Task.sleep(for: .seconds(3))
                        model.handleOpenURL(url)
                    }
                }
                Log.i("UI", "-uiScreen plans: \(page.rawValue)")
            }
            return
        }
        guard page != .list, page != .empty, page != .new, let loop = plans.routes.first(where: { $0.stops.count == 4 }), let plan = plans.open(loop.id) else {
            if page == .empty { plans.routes.map(\.id).forEach { plans.delete($0) }; plans.forgetDeleted() }
            router.path = [.trips]
            if page == .new { router.homeSheet = .newPlan }
            Log.i("UI", "-uiScreen plans: \(page.rawValue)")
            return
        }
        if page.isDays {
            // «Vuelta al páramo»: three days.
            guard let plan = plans.open(model.useDemoDays()) else { return }
            switch page {
            case .days: router.path = [.trips, .planEditor(plan.id), .planDays(plan.id)]
            case .daysplan: router.path = [.trips, .planEditor(plan.id)]
            case .daysdetail:
                router.path = [.trips, .plan(plan.id)]
                plan.focus(day: 1)
            case .dayslist: router.path = [.trips]
            case .daysleep: router.path = [.trips, .planEditor(plan.id), .planStop(plan.id, plan.plan.stops[2].id)]
            default:
                router.path = [.trips, .planEditor(plan.id), .planDays(plan.id)]
                Task { @MainActor in
                    for _ in 0 ..< 60 where !plan.isMeasured { try? await Task.sleep(for: .milliseconds(100)) }
                    router.show(.planNight, of: plan.id, night: .instead(plan.plan.stops[2].id))
                }
            }
            Log.i("UI", "-uiScreen plans: \(page.rawValue)")
            return
        }
        if page.isParty { return openParty(page, plan) }
        let stop = plan.plan.stops[min(2, plan.plan.stops.count - 1)].id
        if page == .noway || page == .nowayedit {
            // Around town there is no road without tolls: «Cómo ir» and the planner say so.
            guard let errand = plans.routes.first(where: { $0.stops.count == 2 && $0.timesRidden > 0 }), let plan = plans.open(errand.id) else { return }
            plan.setAvoids(.toll, true)
            router.path = [.trips, .planEditor(plan.id)] + (page == .noway ? [.planRoad(plan.id)] : [])
            Log.i("UI", "-uiScreen plans: \(page.rawValue)")
            return
        }
        switch page {
        case .list, .new, .empty, .noway, .nowayedit, .received, .receivedbad, .days, .daysplan, .daysdetail, .dayslist, .daysleep, .daysnight,
             .party, .partyused, .partyempty, .partygap, .partyadd, .partyhand, .partymine: break
        case .detail: router.path = [.trips, .plan(plan.id)]
        case .edit, .order:
            // The station before the café: 61 km more.
            plan.move(from: 0, to: 1)
            router.path = [.trips, .plan(plan.id), .planEditor(plan.id)]
            if page == .order {
                Task { @MainActor in
                    for _ in 0 ..< 60 {
                        if case .better = plan.order { break }
                        try? await Task.sleep(for: .milliseconds(100))
                    }
                    plan.applyBetterOrder()
                }
            }
        case .stop: router.path = [.trips, .planEditor(plan.id), .planStop(plan.id, stop)]
        case .start: router.path = [.trips, .planEditor(plan.id), .planStart(plan.id)]
        case .road:
            // As in the design: with a passenger and luggage the tank does not make it back from the station.
            plan.setLoad(passenger: true, luggage: true)
            router.path = [.trips, .planEditor(plan.id), .planRoad(plan.id)]
        case .touch: router.path = [.trips, .planEditor(plan.id), .planTouch(plan.id)]
        case .search, .town, .nothing:
            router.path = [.trips, .planEditor(plan.id)]
            Task { @MainActor in
                for _ in 0 ..< 60 where !plan.isMeasured { try? await Task.sleep(for: .milliseconds(100)) }
                model.navigation.searchArea = plan.searchArea
                if page == .search {
                    model.navigation.searchNearby(PlaceSearch.poiChips[0])
                } else {
                    model.navigation.query = page == .town ? "EDS Valle Dorado" : "Altos de Quebrada Honda"
                }
                router.show(.planPlace, of: plan.id)
            }
        case .share:
            router.path = [.trips, .plan(plan.id)]
            router.show(.planShare, of: plan.id)
        case .date, .place:
            router.path = [.trips, .planEditor(plan.id)]
            router.show(page == .date ? .planDate : .planPlace, of: plan.id)
        }
        Log.i("UI", "-uiScreen plans: \(page.rawValue)")
    }

    /// `-uiScreen plansparty…`: «Rodada» with the bikes of the design (DemoPlans.party).
    private func openParty(_ page: RootLaunchScreen.PlansPage, _ plan: PlanModel) {
        let bikes = page == .partyempty ? [] : page == .partygap ? [BikeCard(name: "Scooter 125", rangeKm: 118)].compactMap { $0 } : DemoPlans.party
        // The last one is the card just read.
        for b in page == .partyadd ? Array(bikes.dropLast()) : bikes { plan.party.add(b) }
        router.path = [.trips, .plan(plan.id), .planParty(plan.id)]
        switch page {
        case .partyused:
            Task { @MainActor in
                for _ in 0 ..< 80 where !plan.party.hasNews { try? await Task.sleep(for: .milliseconds(100)) }
                plan.party.use()
            }
        case .partyadd:
            router.addToParty(of: plan.id, .scan)
            if let last = bikes.last { model.handleOpenURL(URL(string: last.link)!) }
        case .partyhand: router.addToParty(of: plan.id, .byHand)
        case .partymine: router.addToParty(of: plan.id, .mine)
        default: break
        }
        Log.i("UI", "-uiScreen plans: \(page.rawValue)")
    }

    /// `-uiScreen homedestination`, `homeriding`…: Home in one of its moments. The link is only pretended; the trip
    /// to the demo favourite «Autódromo de Tocancipá» is a real route over the made-up sky (DemoSky).
    private func openHome(_ moment: HomeMoment) async {
        let navigation = model.navigation, connection = model.connection
        switch moment {
        case .ready: break
        case .today: model.useDemoPlanToday()
        case .firstTime: model.garage.bikes.map(\.id).forEach { model.garage.remove($0) }
        case .joining: connection.showForScreenshot(.linking)
        case .failed: connection.showForScreenshot(.error)
        case .waiting: connection.showForScreenshot(.waitingForBike, reachedDash: true)
        case .linked: connection.showForScreenshot(.streaming)
        case .mirroring: connection.showForScreenshot(.mirroring)
        case .destination, .riding, .guided, .paused, .arrived:
            guard let place = navigation.favorites.first(where: { $0.category == "racetrack" }) ?? navigation.favorites.first else {
                Log.w("UI", "-uiScreen home\(moment.rawValue): no favourite")
                return
            }
            await pickForScreenshot(place)
            let route = navigation.snapshot.preview?.selectedRoute
            if moment == .arrived {
                navigation.cancelPreview()
                let end = GeoPoint(lat: place.lat + 0.004, lon: place.lon + 0.003)
                AppPlatform.shared.demoStand(at: end)
                model.home.showSummaryForScreenshot(Place(name: "Mirador del Alto", lat: end.lat, lon: end.lon, category: "viewpoint"),
                                                    distanceM: 128_000, movingSec: 9_480,
                                                    track: (route?.points ?? []).map(\.point))
            } else if moment != .destination {
                navigation.go()
                if moment == .riding { connection.showForScreenshot(.streaming) }
                if moment == .paused {
                    connection.showForScreenshot(.waitingForBike, reachedDash: true)
                    for _ in 0 ..< 50 where !navigation.snapshot.mode.isNavigating {
                        try? await Task.sleep(for: .milliseconds(100))
                    }
                    AppPlatform.shared.demoStand()
                    model.continuity.showPauseForScreenshot()
                }
            }
        }
        Log.i("UI", "-uiScreen home\(moment.rawValue) (now \(model.home.moment.rawValue))")
    }

    /// `-uiScreen placecard`, `placephoto`, `placeplain`: the demo's lookout picked on Home, its page, and the page of a
    /// place nobody wrote about.
    private func openPlace(_ shot: RootLaunchScreen.PlaceShot) async {
        let place = shot == .plain ? DemoPlans.lake() : DemoPlans.lookout()
        await pickForScreenshot(place)
        if shot != .card { router.open(.place(place)) }
        Log.i("UI", "-uiScreen place\(shot.rawValue)")
    }

    /// The route needs a position: waits for the demo GPS (≤ 5 s), then for the routes (≤ 10 s).
    private func pickForScreenshot(_ place: Place) async {
        model.ride.startLocationPreview()
        for _ in 0 ..< 50 where model.ride.lastFix == nil { try? await Task.sleep(for: .milliseconds(100)) }
        model.navigation.preview(place)
        for _ in 0 ..< 100 where model.navigation.snapshot.preview?.selectedRoute == nil { try? await Task.sleep(for: .milliseconds(100)) }
    }

    /// `-uiScreen deckride` / `deckplaces`: the deck riding to the demo favourite «Monserrate» on «Ruta» (the
    /// made-up sky of DemoSky), optionally with «Lugares» open over it.
    private func openDeckRide(places: Bool, stop: Bool = false) async {
        let navigation = model.navigation
        guard let place = navigation.favorites.first(where: { $0.name == "Monserrate" }) ?? navigation.favorites.first else {
            Log.w("UI", "-uiScreen deckride: no favourite")
            return
        }
        MainDeck.enter(model.ride)
        model.ride.startLocationPreview()
        // The route needs a position: wait for the demo GPS (≤ 5 s), then for the routes (≤ 10 s).
        for _ in 0 ..< 50 where model.ride.lastFix == nil {
            try? await Task.sleep(for: .milliseconds(100))
        }
        navigation.preview(place)
        for _ in 0 ..< 100 where navigation.snapshot.preview?.selectedRoute == nil {
            try? await Task.sleep(for: .milliseconds(100))
        }
        navigation.go()
        // «Ruta» holds the dash's overview only once the trip runs, after Go's own recenter (≤ 5 s, then 1 s).
        for _ in 0 ..< 50 where !navigation.snapshot.mode.isNavigating {
            try? await Task.sleep(for: .milliseconds(100))
        }
        try? await Task.sleep(for: .seconds(1))
        model.deck.select(.route)
        if places { model.deck.perform(.places) }
        if stop, let park = navigation.favorites.first(where: { $0.name == "Parque Simón Bolívar" }) {
            // Picked while riding: the deck asks stop or destination; the dash previews both routes (≤ 10 s).
            navigation.previewStop(park)
            for _ in 0 ..< 100 where navigation.snapshot.preview?.stop?.viaArrival == nil {
                try? await Task.sleep(for: .milliseconds(100))
            }
        }
        Log.i("UI", stop ? "-uiScreen deckstop" : places ? "-uiScreen deckplaces" : "-uiScreen deckride")
    }

    /// `-uiScreen dashroute`: the ride of `deckride` with the profile on the dash, saved pixel by pixel as the dash gets
    /// it (800 × 384, the encoder's renderer and font): with the demo song playing (the dash's own media pill keeps its
    /// place) and without music (the road takes the whole width).
    private func openDashRoute() async {
        await openDeckRide(places: false)
        // The profile needs the altitudes along the route (≤ 5 s).
        for _ in 0 ..< 50 where !model.deck.eco.canShowProfile {
            try? await Task.sleep(for: .milliseconds(100))
        }
        if !model.deck.eco.showsProfileOnDash { model.deck.eco.toggleProfileOnDash() }
        await saveDashPicture("dash-route-music")
        await model.music.setEnabled(false)
        await saveDashPicture("dash-route")
        Log.i("UI", "-uiScreen dashroute: profile on the dash = \(model.deck.eco.showsProfileOnDash)")
    }

    /// The dash's picture 3 s from now, as Documents/<name>.png. It is asked for all along, as the encoder does: the
    /// profile's numbers rise in from the first picture that shows them.
    private func saveDashPicture(_ name: String) async {
        for _ in 0 ..< 30 {
            _ = model.ride.displayList(now: AppPlatform.shared.now())
            try? await Task.sleep(for: .milliseconds(100))
        }
        let list = model.ride.displayList(now: AppPlatform.shared.now())
        guard let image = AppPlatform.shared.dashRenderer.makeImage(list), let png = UIImage(cgImage: image).pngData() else { return }
        do {
            try png.write(to: URL.documentsDirectory.appending(path: "\(name).png"))
        } catch {
            Log.w("UI", "\(name).png not saved: \(error.localizedDescription)")
        }
    }

    /// `-uiScreen deckpreview`: the deck answering a route preview to the demo favourite «Monserrate».
    private func openDeckPreview() async {
        let navigation = model.navigation
        guard let place = navigation.favorites.first(where: { $0.name == "Monserrate" }) ?? navigation.favorites.first else {
            Log.w("UI", "-uiScreen deckpreview: no favourite")
            return
        }
        MainDeck.enter(model.ride)
        model.ride.startLocationPreview()
        // The preview needs a position: wait for the demo GPS (≤ 5 s).
        for _ in 0 ..< 50 where model.ride.lastFix == nil {
            try? await Task.sleep(for: .milliseconds(100))
        }
        navigation.preview(place)
        Log.i("UI", "-uiScreen deckpreview")
    }

    /// `-uiScreen routeverdict`: the Map hub previewing a route to the demo favourite «Monserrate», so the
    /// preview card shows the fuel verdict line once the route arrives (a straight-line fallback shows none).
    private func openRouteVerdict() async {
        let navigation = model.navigation
        guard let place = navigation.favorites.first(where: { $0.name == "Monserrate" }) ?? navigation.favorites.first else {
            Log.w("UI", "-uiScreen routeverdict: no favourite to preview")
            router.path = [.navigate]
            return
        }
        // The preview needs a position: wait for the demo GPS (≤ 5 s).
        for _ in 0 ..< 50 where model.ride.lastFix == nil {
            try? await Task.sleep(for: .milliseconds(100))
        }
        navigation.preview(place)
        router.path = [.navigate]
        Log.i("UI", "-uiScreen routeverdict")
    }

    /// `-uiScreen gpx`: the demo loop opened as a GPX file while a route to Home runs, as when a track
    /// arrives from Files or AirDrop mid-ride — the Map hub shows it as a preview, nothing replaced. The
    /// track opens once the route runs (≤ 5 s), so the hub frames the track, not the route (review PH-4).
    private func openDemoGpxPreview() async {
        if let home = model.navigation.home { model.navigation.navigate(to: home) }
        for _ in 0 ..< 50 where !model.navigation.snapshot.mode.isNavigating {
            try? await Task.sleep(for: .milliseconds(100))
        }
        let points = DemoRoutePlayer.defaultRoute.map { TrackPoint(lat: $0.lat, lon: $0.lon) }
        var waypoints: [TrackPoint] = []
        if let first = points.first { waypoints.append(TrackPoint(lat: first.lat, lon: first.lon, name: "Start")) }
        if points.count > 2 {
            let middle = points[points.count / 2]
            waypoints.append(TrackPoint(lat: middle.lat, lon: middle.lon, name: "Café"))
        }
        let track = GpxTrack(name: "Demo loop", points: points, waypoints: waypoints)
        model.navigation.previewGpx(data: Data(GpxWriter.write(track).utf8), fileName: "Demo loop.gpx")
    }

    /// `-uiDashSheet music`: once the Dash view shows music on the dash (≤ 5 s), open the dash's
    /// Music sheet as if the rider tapped the now-playing tile (CI screenshots). The sheet closes
    /// itself after 10 s without dash input while the bike moves (contract §3.7; the demo GPS rides)
    /// and the screenshot comes an unknown time after launch (`simctl launch` itself takes 2–9 s on
    /// CI), so the hook taps it open again every 3 s for 45 s — like a rider who keeps using it.
    private func openDashSheet(_ name: String) async {
        guard name == "music" else {
            Log.w("UI", "-uiDashSheet \(name): unknown sheet (music)")
            return
        }
        for _ in 0 ..< 50 where !model.music.isShownOnDash {
            try? await Task.sleep(for: .milliseconds(100))
        }
        guard model.music.isShownOnDash else {
            Log.w("UI", "-uiDashSheet music: no music on the dash after 5 s")
            return
        }
        model.ride.performDashIntent(.openMusic)
        Log.i("UI", "-uiDashSheet music (dash sheet: \(model.ride.dashUIState.sheet.rawValue))")
        for _ in 0 ..< 15 {
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            if model.music.isShownOnDash { model.ride.performDashIntent(.openMusic) }
        }
    }

    // MARK: - Destinations

    @ViewBuilder
    private func destination(for route: MainRoute) -> some View {
        switch route {
        case .navigate: NavigateScreen()
        case .dashPreview: DashPreviewScreen()
        case .controls: ControlsScreen(opensAtTester: launchSettingsAnchor == "tester")
        case .settings: SettingsScreen(scrollAnchor: launchSettingsAnchor)
        case .garage: GarageScreen()
        case .trips: TripsScreen()
        case .logs: LogsScreen()
        case .about: AboutScreen()
        case .mirror: MirrorScreen()
        case let .garageBike(id): GarageBikeDetailView(bikeID: id, scrollAnchor: GarageFuelSection.anchorID)
        case .garageBikes: GarageBikesScreen()
        case let .garageRange(id): GarageRangeScreen(bikeID: id)
        case let .garageAdapter(id): GarageAdapterScreen(bikeID: id)
        case let .plan(id): PlanHost(id: id) { PlanDetailScreen(plan: $0) }
        case let .planEditor(id): PlanHost(id: id) { PlanEditorScreen(plan: $0) }
        case let .planStop(id, stop): PlanHost(id: id) { PlanStopScreen(plan: $0, stopID: stop) }
        case let .planStart(id): PlanHost(id: id) { PlanStartScreen(plan: $0) }
        case let .planRoad(id): PlanHost(id: id) { PlanRoadScreen(plan: $0) }
        case let .planTouch(id): PlanHost(id: id) { PlanTouchScreen(plan: $0) }
        case let .planDays(id): PlanHost(id: id) { PlanDaysScreen(plan: $0) }
        case let .planParty(id): PlanHost(id: id) { PartyScreen(plan: $0) }
        case let .planReceived(id): PlanHost(id: id) { PlanReceivedScreen(plan: $0) }
        case let .place(place): PlaceScreen(place: place)
        case .cloudCopy: CloudCopyScreen()
        }
    }

    // MARK: - Presentations

    private func homeSheetClosed() {
        // A plan shared from the list has no page to close it.
        if let id = router.sheetPlan, !router.path.contains(where: { $0.planID == id }) { model.plans.close(id) }
        let next = router.afterSheet
        router.afterSheet = nil
        next?()
        runScanFollowUp()
    }

    /// Something is presented from the root (the root itself cannot show an alert then).
    private var isRootPresenting: Bool {
        router.scanRequest != nil || router.homeSheet != nil || model.connection.manualJoin != nil
            || model.ride.isRideModeActive || model.ride.isDeckActive || model.fuel.sheet != nil
    }

    /// The fuel sheet: shown while the model has one (set only by a rider tap); a swipe-down closes it.
    private var fuelSheetBinding: Binding<FuelSheet?> {
        Binding(
            get: { model.fuel.sheet },
            set: { newValue in
                if newValue == nil, model.fuel.sheet != nil { model.fuel.dismissSheet() }
            }
        )
    }

    /// Brings the Map hub up for a GPX track waiting as a preview (after the onboarding): back to the newest
    /// hub in the stack — popping what was pushed over it, such as its Dash view — or a new one on top
    /// (review PH-1: a hub under the Dash view used to keep the card hidden).
    private func showPendingGpx() {
        guard model.navigation.pendingGpx != nil, model.permissions.hasCompletedOnboarding else { return }
        if let hub = router.path.lastIndex(of: .navigate) {
            if hub < router.path.count - 1 { router.path = Array(router.path.prefix(through: hub)) }
        } else {
            router.path.append(.navigate)
        }
    }

    /// A route somebody shared (its link, its file or its code): its page opens over whatever is there.
    private func showArrivedRoute() {
        guard let id = model.plans.arrived, model.permissions.hasCompletedOnboarding else { return }
        model.plans.arrivedShown()
        if model.ride.isDeckActive { model.ride.exitDeck() }
        router.receive(id)
    }

    /// The card of somebody's bike (its link, or its code read by another scanner): it joins the group on screen, or waits
    /// among the bikes of before.
    private func showArrivedCard() {
        guard let card = model.plans.arrivedCard, model.permissions.hasCompletedOnboarding else { return }
        // The sheet is there already and takes it.
        if router.homeSheet == .partyAdd { return }
        if case let .planParty(id)? = router.path.last, router.homeSheet == nil, !model.ride.isDeckActive {
            router.addToParty(of: id, .scan)
            return
        }
        model.plans.cardTaken(keeping: true)
        model.showBanner(card.name.isEmpty ? String(localized: "Bike saved. Open a route and tap Group ride to add it")
            : String(localized: "\(card.name) saved. Open a route and tap Group ride to add it"))
    }

    /// The manual join prompt: shown while the model has one; a swipe-down means Cancel.
    private var manualJoinBinding: Binding<ManualWifiJoinPrompt?> {
        Binding(
            get: { model.connection.manualJoin },
            set: { newValue in
                if newValue == nil, model.connection.manualJoin != nil {
                    model.connection.cancelManualJoin()
                }
            }
        )
    }

    /// The full-screen cover: the deck or «Modo bolsillo» (never both — RideModel).
    private var rootCoverBinding: Binding<RootCover?> {
        Binding(
            get: { model.ride.isDeckActive ? .deck : (model.ride.isRideModeActive ? .pocket : nil) },
            set: { cover in
                guard cover == nil else { return }
                if model.ride.isDeckActive { model.ride.exitDeck() }
                if model.ride.isRideModeActive { model.ride.exitRideMode() }
            }
        )
    }

    /// Runs after the scanner sheet is gone (never while it is still animating out).
    private func runScanFollowUp() {
        let followUp = router.pendingFollowUp
        router.pendingFollowUp = .none
        switch followUp {
        case .none:
            break
        case .connect:
            model.connection.connect()
        case .mirror:
            model.connection.startMirror()
        }
    }
}

/// What the root's full-screen cover shows.
enum RootCover: String, Identifiable {
    case pocket, deck
    var id: String { rawValue }
}

/// UI/UX P0 hooks of the root: an opened GPX track brings the Map hub up (UX-17), and what only the UI
/// knows about the «Modo bolsillo» countdown (UX-01) — the keyboard or the root scanner sheet is up, or
/// the rider moved to another screen — goes to the model, which ends a running countdown then.
private struct RootP0Hooks: ViewModifier {
    @Environment(AppModel.self) private var model
    let router: MainRouter
    let showPendingGpx: () -> Void
    let showArrivedRoute: () -> Void
    let showArrivedCard: () -> Void

    func body(content: Content) -> some View {
        content
            .onChange(of: model.navigation.pendingGpx?.id, initial: true) { _, id in
                // A GPX track opened from Files / AirDrop / Mail: the Map hub shows it as a preview with
                // «Seguir este track» / «Cancelar»; nothing is replaced before that.
                if id != nil { showPendingGpx() }
            }
            .onChange(of: model.plans.arrived, initial: true) { _, id in
                if id != nil { showArrivedRoute() }
            }
            .onChange(of: model.plans.arrivedCard, initial: true) { _, card in
                if card != nil { showArrivedCard() }
            }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
                router.isKeyboardUp = true
            }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
                router.isKeyboardUp = false
            }
            .onChange(of: isPhoneInUse, initial: true) { _, inUse in
                model.ride.isPhoneInUse = inUse
            }
            .onChange(of: router.path) { _, _ in
                // Another screen during the countdown: the rider is using the phone.
                if model.ride.pocketCountdown != nil { model.ride.cancelPocketCountdown() }
            }
            .onAppear {
                // Asked when an offer would start and when it runs out: a sheet, cover or alert opened
                // by any screen (file picker, share sheet…) — the pocket cover never goes over one.
                model.ride.isPhoneBusyNow = { RootPresentationProbe.isAnythingPresented() }
                // VoiceOver / Switch Control: a 3 × longer countdown (review PH-5).
                model.ride.isAssistiveTechnologyRunning = {
                    UIAccessibility.isVoiceOverRunning || UIAccessibility.isSwitchControlRunning
                }
                // A phone in landscape (mounted on the bike) gets the deck when the dash goes live.
                model.ride.isInterfaceLandscape = { DeckOrientation.isLandscapeNow() }
            }
    }

    /// Typing, the scanner, one of Home's sheets or a fuel sheet (the model knows its own dialogs and the manual join).
    private var isPhoneInUse: Bool {
        router.isKeyboardUp || router.scanRequest != nil || router.homeSheet != nil || model.fuel.sheet != nil
    }
}

/// Whether UIKit shows a presentation (sheet, cover, alert) in the foreground window right now.
@MainActor
enum RootPresentationProbe {
    static func isAnythingPresented() -> Bool {
        for scene in UIApplication.shared.connectedScenes {
            guard let windowScene = scene as? UIWindowScene, windowScene.activationState == .foregroundActive else {
                continue
            }
            for window in windowScene.windows where !window.isHidden {
                if window.rootViewController?.presentedViewController != nil { return true }
            }
        }
        return false
    }
}

#Preview {
    RootView()
        .environment(AppModel.preview())
        .preferredColorScheme(.dark)
}
