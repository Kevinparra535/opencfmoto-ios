// SPDX-License-Identifier: AGPL-3.0-or-later
// The one amber button («Un solo botón ámbar»), always in the same place under the thumb: what it does is the
// moment's next step. Beside it, at most one quiet button. While something runs it turns into an outline with the
// word that stops it, so Stop never looks like Connect (UX-11).

import SwiftUI
import OpenCfMotoCore
import OpenCfMotoAppModel

struct HomeDock: View {
    @Environment(AppModel.self) private var model
    @Environment(\.mainRouter) private var router
    let moment: HomeMoment

    var body: some View {
        HStack(alignment: .bottom, spacing: 8) {
            switch moment {
            case .firstTime:
                EmptyView()
            case .ready:
                if model.garage.bikes.isEmpty {
                    HomePrimaryButton(symbol: "qrcode.viewfinder", title: Text("Scan the code")) { router?.scan(then: .connect) }
                } else {
                    connect
                }
                deckSide()
            case .today:
                if let plan = model.plans.today { PlanRideButton(plan: plan) }
                deckSide()
            case .destination:
                if let preview = model.navigation.snapshot.preview { HomeSetOffButton(preview: preview) }
                deckSide()
            case .joining:
                HomeWaitingButton(symbol: "antenna.radiowaves.left.and.right", title: Text("Joining…"), cancel: Text("Cancel")) {
                    model.connection.stop()
                }
            case .failed:
                HomePrimaryButton(symbol: "arrow.clockwise", title: Text("Retry now")) { model.home.retry() }
                    .accessibilityHint(Text("Tries the bike again right away instead of waiting for the automatic retry"))
                HomeSideButton(symbol: "questionmark", title: Text("Help")) { router?.homeSheet = .help }
            case .waiting:
                HomeWaitingButton(symbol: "moon.zzz.fill", title: Text("Waiting…"), cancel: Text("Stop")) {
                    model.connection.stop()
                }
                deckSide()
            case .linked, .riding:
                openDeck
                pocketSide(height: 84)
            case .mirroring:
                HomePrimaryButton(symbol: "map.fill", title: Text("Back to the map"),
                                  detail: Text("Your iPhone's screen leaves the dash"), height: 84) {
                    model.connection.connect()
                }
            case .guided:
                if model.connection.isSessionActive || model.garage.bikes.isEmpty {
                    openDeck
                } else {
                    connect
                    deckSide()
                }
            case .paused:
                HomePrimaryButton(symbol: "play.fill", title: Text("Resume route"),
                                  detail: Text("or turn the bike on: it goes on by itself"), height: 112, symbolSize: 30, glows: true) {
                    model.home.resumeTrip()
                }
            case .arrived:
                afterTheTrip
            }
        }
        .overlay(alignment: .topLeading) {
            // On the way to the dash the thread starts at the button.
            if moment == .joining || moment == .failed {
                Rectangle()
                    .fill(Theme.brand)
                    .frame(width: 2, height: HomeDock.fade)
                    .offset(x: HomeJoining.threadX - 1, y: -HomeDock.fade)
                    .accessibilityHidden(true)
            }
        }
    }

    /// The space over the buttons where the cards fade out.
    static let fade: CGFloat = 14

    // MARK: Amber

    private var connect: some View {
        HomePrimaryButton(symbol: "power", title: Text("Connect")) { model.connection.toggle() }
            .accessibilityHint(Text("Joins the bike Wi-Fi and shows the RoadTrip map on the dash"))
    }

    private var openDeck: some View {
        HomePrimaryButton(symbol: "square.grid.3x2.fill", title: Text("Open the deck"), detail: Text("or turn the phone"),
                          height: 84, symbolSize: 26, glows: true) {
            MainDeck.enter(model.ride)
        }
        .accessibilityHint(Text("Landscape screen with big buttons to control the dash."))
    }

    /// Home again, when there is a home and it is not here; else just done.
    @ViewBuilder
    private var afterTheTrip: some View {
        if let home = model.home.places.first(where: { $0.kind == .home }), let place = home.place {
            HomePrimaryButton(symbol: "house.fill", title: Text("Ride home"), detail: wayHome(home), height: 84) {
                model.home.pick(place)
            }
        } else {
            HomePrimaryButton(symbol: "checkmark", title: Text("Done"), height: 72) { model.home.closeSummary() }
        }
    }

    private func wayHome(_ home: HomePlace) -> Text? {
        guard let m = home.distanceM else { return nil }
        let away = HomeText.away(m, model.fuel.units)
        guard let e = model.fuel.current?.estimate, e.isTrustworthy, let km = e.kmToReserve else { return Text(verbatim: away) }
        // The road is longer than the straight line: about a third.
        return km * 1000 >= m * 1.35 ? Text("\(away) · your fuel is enough") : Text("\(away) · you need to refuel")
    }

    // MARK: Quiet

    private func deckSide(height: CGFloat = 72) -> some View {
        HomeSideButton(symbol: "square.grid.3x2.fill", title: Text("Deck"), height: height) { MainDeck.enter(model.ride) }
            .accessibilityHint(Text("Landscape screen with big buttons to control the dash."))
    }

    @ViewBuilder
    private func pocketSide(height: CGFloat) -> some View {
        if model.ride.isProjecting || model.connection.phase == .streaming {
            HomeSideButton(symbol: "moon.zzz.fill", title: Text("Pocket"), height: height) { MainRideMode.enter(model.ride) }
                .accessibilityLabel(Text("Pocket mode"))
                .accessibilityHint(Text("Black screen that keeps the dash live. Press and hold to exit."))
        }
    }
}

/// To the picked place: with the bike when there is one to connect, else on the phone.
struct HomeSetOffButton: View {
    @Environment(AppModel.self) private var model
    let preview: RoutePreview
    /// The page it is on is done.
    var then: () -> Void = {}

    var body: some View {
        let connects = !model.connection.isSessionActive && !model.garage.bikes.isEmpty
        Group {
            if preview.stop != nil {
                HomePrimaryButton(symbol: preview.selectedIndex == 0 ? "plus" : "flag.fill",
                                  title: preview.selectedIndex == 0 ? Text("Add stop") : Text("Go there")) { go() }
            } else if connects {
                HomePrimaryButton(symbol: "power", title: Text("Connect and set off")) {
                    model.home.connectAndGo()
                    then()
                }
            } else {
                HomePrimaryButton(symbol: "location.north.fill", title: Text("Set off")) { go() }
            }
        }
        .disabled(preview.selectedRoute == nil)
    }

    private func go() {
        model.navigation.go()
        then()
    }
}
