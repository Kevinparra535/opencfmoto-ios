// SPDX-License-Identifier: AGPL-3.0-or-later
// Navigation state of the root stack (Android: the activities started from MainActivity).
//
// Home pushes typed `MainRoute`s onto the one NavigationStack owned by `RootView`; the QR scanner
// is a sheet (a self-contained task) whose follow-up (Connect / Mirror) runs only once the sheet
// is fully dismissed, so a second presentation (the manual Wi-Fi join prompt) never collides with
// the closing scanner.

import SwiftUI
import OpenCfMotoCore
import Observation

/// Typed destinations of the root navigation stack.
enum MainRoute: Hashable {
    case navigate
    case dashPreview
    case controls
    case settings
    case garage
    case trips
    case logs
    case about
    case mirror
    /// A Garage bike's detail by bike id, scrolled to «Combustible» (`-uiScreen fuel`).
    case garageBike(String)
    /// The Garage's other bikes (`-uiScreen garagebikes`).
    case garageBikes
    /// «Autonomía y gasolina» and «Nivel por Bluetooth» of a bike (`-uiScreen garagerange`, `garageadapter`).
    case garageRange(String)
    case garageAdapter(String)
    /// «Mis rutas» (docs/spec/rutas.md): a saved plan, the planner, one of its stops, where and when it starts, how to
    /// go, and adding stops by touching the map.
    case plan(UUID)
    case planEditor(UUID)
    case planStop(UUID, UUID)
    case planStart(UUID)
    case planRoad(UUID)
    case planTouch(UUID)
    /// The same trip in several days.
    case planDays(UUID)
    /// The bikes that go together on it.
    case planParty(UUID)
    /// A route somebody shared, not saved yet.
    case planReceived(UUID)
    /// A place with its photo (docs/spec/rutas.md §12): the one picked on Home, or a plan's stop.
    case place(Place)
    /// «Copia en iCloud», from Settings (docs/spec/rutas.md §13).
    case cloudCopy

    /// The plan this page is about.
    var planID: UUID? {
        switch self {
        case let .plan(id), let .planEditor(id), let .planStop(id, _), let .planStart(id), let .planRoad(id), let .planTouch(id), let .planDays(id), let .planParty(id), let .planReceived(id): return id
        default: return nil
        }
    }
}

/// «Viajes»: the plans, or what was ridden.
enum TripsPane: Hashable { case todo, done }

/// What to start once a scanner sheet paired a bike (Android: Connect, or the mirror link if the
/// scan was for Mirror — app-features §7.5.5).
enum MainScanFollowUp: Equatable {
    case none
    case connect
    case mirror
}

struct MainScanRequest: Identifiable, Equatable {
    let id = UUID()
    var followUp: MainScanFollowUp
    /// The code of a shared route, not of a bike.
    var forRoute = false
}

/// What Home opens over itself (RootView presents them, so the alerts and the «type on phone» rules know).
enum HomeSheet: String, Identifiable {
    /// «¿A dónde vamos?»
    case search
    /// The same, typing for the dash's own search.
    case searchForDash
    /// «¿Qué ve la moto?»: the map or the iPhone's screen.
    case onBike
    /// It does not connect: what to check.
    case help
    /// A bike without a QR.
    case manualPairing
    /// «¿Cómo empezamos?»
    case newPlan
    /// A place for the plan open (`MainRouter.sheetPlan`), and its day and hour.
    case planPlace
    case planDate
    /// Another place to sleep (`MainRouter.sheetNight`).
    case planNight
    /// The code of a plan, its link and its file.
    case planShare
    /// One more bike for the group (`MainRouter.partyTab`).
    case partyAdd

    var id: String { rawValue }
}

@MainActor
@Observable
final class MainRouter {
    /// The root NavigationStack path.
    var path: [MainRoute] = []
    /// Non-nil while one of Home's sheets is shown.
    var homeSheet: HomeSheet?
    /// The plan its sheets are about.
    @ObservationIgnored private(set) var sheetPlan: UUID?
    /// The place looked for is to sleep: instead of this night, or a new one.
    @ObservationIgnored private(set) var sheetNight: NightPick?
    /// How the bike is added: its code, by hand, or the rider's own card to show.
    @ObservationIgnored private(set) var partyTab: PartyAddTab = .scan
    /// What opens once the sheet is gone.
    @ObservationIgnored var afterSheet: (() -> Void)?
    /// What «Viajes» shows.
    var tripsPane: TripsPane = .todo
    /// «Explorar sin moto»: Home without a bike, until the app closes or one is paired.
    var exploresWithoutBike = false
    /// The software keyboard is up (the bottom bar hides under it).
    var isKeyboardUp = false
    /// Non-nil while the root scanner sheet is shown.
    var scanRequest: MainScanRequest?
    /// Set by the scanner sheet when it paired a bike; performed in the sheet's `onDismiss`.
    @ObservationIgnored var pendingFollowUp: MainScanFollowUp = .none

    func open(_ route: MainRoute) {
        path.append(route)
    }

    enum NightPick: Equatable { case new, instead(UUID) }

    func show(_ sheet: HomeSheet, of plan: UUID, night: NightPick? = nil) {
        sheetPlan = plan
        sheetNight = night
        homeSheet = sheet
    }

    func addToParty(of plan: UUID, _ tab: PartyAddTab) {
        partyTab = tab
        show(.partyAdd, of: plan)
    }

    /// The bottom bar: Home (nil) or one of its pages, with no push animation.
    func switchTab(to route: MainRoute?) {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) { path = route.map { [$0] } ?? [] }
    }

    func scan(then followUp: MainScanFollowUp, forRoute: Bool = false) {
        guard scanRequest == nil else { return }
        pendingFollowUp = .none
        scanRequest = MainScanRequest(followUp: followUp, forRoute: forRoute)
    }

    /// The page of a route somebody shared, over whatever is there; one at a time.
    func receive(_ id: UUID) {
        homeSheet = nil
        scanRequest = nil
        path.removeAll { if case .planReceived = $0 { return true } else { return false } }
        path.append(.planReceived(id))
    }

    /// It is in «Mis rutas» now: its page is that of any other.
    func kept(_ id: UUID) {
        guard let i = path.lastIndex(of: .planReceived(id)) else { return }
        path[i] = .plan(id)
    }
}

private struct MainRouterKey: EnvironmentKey {
    static let defaultValue: MainRouter? = nil
}

extension EnvironmentValues {
    /// The root router; nil when a screen is shown outside `RootView` (previews, other stacks).
    var mainRouter: MainRouter? {
        get { self[MainRouterKey.self] }
        set { self[MainRouterKey.self] = newValue }
    }
}

extension View {
    /// The bottom bar on the pages it opens (`route`), while they are the first one over Home; deeper, or opened from
    /// another page, they keep the usual back button.
    func homeTabBar(_ route: MainRoute) -> some View { modifier(HomeTabBarHost(route: route)) }
}

private struct HomeTabBarHost: ViewModifier {
    @Environment(\.mainRouter) private var router
    let route: MainRoute

    func body(content: Content) -> some View {
        let isTab = router?.path == [route]
        content
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if isTab, router?.isKeyboardUp != true {
                    HomeTabBar(current: route)
                        .padding(.horizontal, HomeStyle.side)
                        .padding(.top, 10)
                        .padding(.bottom, 6)
                        .background {
                            LinearGradient(colors: [Theme.background.opacity(0), Theme.background], startPoint: .top, endPoint: .center)
                                .ignoresSafeArea()
                        }
                }
            }
            .navigationBarBackButtonHidden(isTab)
    }
}
