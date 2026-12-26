// SPDX-License-Identifier: AGPL-3.0-or-later
// Home (docs/spec/app-features.md §16, design «Home»): the deck stood upright. One moment at a time (HomeModel):
// the bike on top, the rider below, one amber button at the thumb — connect, set off, resume, open the deck — and
// the map behind it all. Turned sideways while the dash is live or a route runs, the phone becomes the deck.
//
// The pieces: HomeStyle (look), HomeText (words), HomeMetrics (figures), HomeBike (header, live dash, the way to
// it), HomeCards (search, places, road, trip), HomeDock (the amber button), HomeMap (background), HomeSheets.
// UI/UX P0 rules kept: planning never waits for the bike (UX-04), Stop never looks like Connect (UX-11), dark text
// on amber (UX-06), a link that drops at a stop reads calm.

import SwiftUI
import OpenCfMotoAppModel

struct HomeScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.mainRouter) private var router
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// When the rider left the deck: the turn back to portrait must not open it again.
    @State private var deckLeftAt = Date.distantPast

    var body: some View {
        let moment = shownMoment
        Group {
            if moment == .firstTime {
                HomeFirstTime()
            } else if verticalSizeClass == .compact {
                sideways(moment)
            } else {
                upright(moment)
            }
        }
        .overlay(alignment: .top) { HomeThread(mode: thread(moment)) }
        .backgroundPreferenceValue(HomeGapKey.self) { anchor in
            GeometryReader { proxy in
                HomeMap(moment: moment, gap: anchor.map { proxy[$0] }, size: proxy.size)
            }
            .ignoresSafeArea()
        }
        .background(Color.black.ignoresSafeArea())
        .animation(reduceMotion ? nil : .snappy(duration: 0.4), value: moment)
        .navigationTitle(Text(verbatim: "RoadTrip"))
        .toolbar(.hidden, for: .navigationBar)
        .onChange(of: isOnScreen, initial: true) { _, on in model.home.setVisible(on) }
        .onDisappear { model.home.setVisible(false) }
        .mainTypeOnPhone(isVisible: router?.path.isEmpty == true) {
            // The dash's search asks for the phone's keyboard (HomeSearchSheet takes the request).
            router?.homeSheet = .searchForDash
        }
        .onChange(of: model.ride.isDeckActive) { was, isNow in
            if was, !isNow { deckLeftAt = Date() }
        }
        .onChange(of: verticalSizeClass) { old, new in
            if old == .regular, new == .compact { turnedSideways() }
        }
    }

    /// «Explorar sin moto»: the planning page, without a bike to connect to.
    private var shownMoment: HomeMoment {
        let m = model.home.moment
        return m == .firstTime && router?.exploresWithoutBike == true ? .ready : m
    }

    /// Nothing pushed over Home, nothing covering it, the app in front.
    private var isOnScreen: Bool {
        router?.path.isEmpty == true && scenePhase == .active && !model.ride.isDeckActive && !model.ride.isRideModeActive
    }

    private func thread(_ moment: HomeMoment) -> HomeThread.Mode {
        let phase = model.connection.phase
        if phase.isLive { return .on }
        return phase == .error ? .broken : .off
    }

    /// Turning the phone opens the deck, as on the bike's mount — only with something for it to do, never right after
    /// the rider left it, and never over a sheet.
    private func turnedSideways() {
        let busy = model.connection.phase.isLive || model.navigation.snapshot.mode.isNavigating
        guard busy, isOnScreen, router?.homeSheet == nil, model.fuel.sheet == nil, router?.scanRequest == nil,
              Date().timeIntervalSince(deckLeftAt) > 4 else { return }
        MainDeck.enter(model.ride)
    }

    // MARK: Layout

    private func upright(_ moment: HomeMoment) -> some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(spacing: 0) {
                    HomeHeader(moment: moment)
                        .padding(.bottom, 16)
                    if moment == .destination || moment == .paused {
                        // The words at the left, the road beside them.
                        ZStack(alignment: .topLeading) {
                            gap
                            HomeUpper(moment: moment).allowsHitTesting(false)
                        }
                    } else {
                        HomeUpper(moment: moment)
                        if hasGap(moment) { gap }
                    }
                    if moment != .joining, moment != .failed {
                        HomeLower(moment: moment)
                            .padding(.top, 12)
                    }
                }
                .padding(.horizontal, HomeStyle.side)
                .frame(maxWidth: 600, minHeight: proxy.size.height)
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollIndicators(.hidden)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 12) {
                HomeDock(moment: moment)
                HomeTabBar(current: nil)
            }
            .padding(.horizontal, HomeStyle.side)
            .padding(.top, HomeDock.fade)
            .padding(.bottom, 4)
            .frame(maxWidth: 600)
            .frame(maxWidth: .infinity)
            .background {
                VStack(spacing: 0) {
                    LinearGradient(colors: [.black.opacity(0), .black], startPoint: .top, endPoint: .bottom)
                        .frame(height: HomeDock.fade + 10)
                    Color.black
                }
                .ignoresSafeArea()
            }
        }
    }

    private func sideways(_ moment: HomeMoment) -> some View {
        HStack(alignment: .top, spacing: 20) {
            ScrollView {
                VStack(spacing: 14) {
                    HomeHeader(moment: moment)
                    HomeUpper(moment: moment)
                }
                .padding(.vertical, 10)
            }
            .frame(maxWidth: .infinity)
            ScrollView {
                VStack(spacing: 12) {
                    HomeLower(moment: moment)
                    HomeDock(moment: moment)
                    HomeTabBar(current: nil)
                }
                .padding(.vertical, 10)
            }
            .frame(maxWidth: 420)
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollIndicators(.hidden)
        .padding(.horizontal, HomeStyle.side)
    }

    /// The moments with a map between the cards; on the others the dash's own picture is the map.
    private func hasGap(_ moment: HomeMoment) -> Bool {
        switch moment {
        case .ready, .today, .destination, .paused, .guided, .arrived: return true
        case .firstTime, .joining, .failed, .waiting, .linked, .mirroring, .riding: return false
        }
    }

    /// The map between the cards: a tap opens the Map hub.
    private var gap: some View {
        Button {
            router?.open(.navigate)
        } label: {
            Color.clear.contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity, minHeight: 150, maxHeight: .infinity)
        // Edge to edge, whatever the cards' margins.
        .padding(.horizontal, -HomeStyle.side)
        .anchorPreference(key: HomeGapKey.self, value: .bounds) { $0 }
        .accessibilityLabel(Text("Map"))
        .accessibilityHint(Text("Search places, plan a route or load a GPX track"))
    }
}

#Preview {
    NavigationStack {
        HomeScreen()
    }
    .environment(AppModel.preview())
    .preferredColorScheme(.dark)
}
