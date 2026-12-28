// SPDX-License-Identifier: AGPL-3.0-or-later
// What Home opens over itself (MainRouter.homeSheet, presented by RootView): the search, what the bike shows, and
// the help for a link that does not come up.
//
// The search is the Map hub's own (NavigateSearchPanel, one NavigationModel): a picked place becomes Home's
// destination. It is also where the rider types for the dash (Android MainActivity.kt:580-631, app-features §7.5.7):
// every edit feeds the dash's results, and Search leaves the list there. A request that comes while the sheet is
// already open is taken by it.

import SwiftUI
import UIKit
import OpenCfMotoCore
import OpenCfMotoAppModel

struct HomeSheetView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.mainRouter) private var router
    let sheet: HomeSheet

    var body: some View {
        switch sheet {
        case .search, .searchForDash:
            HomeSearchSheet()
        case .onBike:
            HomeOnBikeSheet().homeFittedSheet()
        case .help:
            HomeHelpSheet().homeFittedSheet()
        case .manualPairing:
            // Connect once this sheet is gone (RootView), as after a scan.
            ManualWifiPairingSheet { _ in router?.pendingFollowUp = .connect }
        case .newPlan:
            PlanNewSheet().homeFittedSheet()
        case .planPlace:
            if let plan { HomeSearchSheet(plan: plan, night: router?.sheetNight) }
        case .planDate:
            if let plan { PlanDateSheet(plan: plan) { router?.homeSheet = nil }.homeFittedSheet() }
        case .planNight:
            if let plan, case let .instead(night)? = router?.sheetNight { PlanNightSheet(plan: plan, night: night).homeFittedSheet() }
        case .planShare:
            if let plan { PlanShareSheet(plan: plan) { router?.homeSheet = nil } }
        case .partyAdd:
            if let plan { PartyAddSheet(plan: plan, tab: router?.partyTab ?? .scan) { router?.homeSheet = nil } }
        }
    }

    /// Open already: its page is under the sheet.
    private var plan: PlanModel? { router?.sheetPlan.flatMap { model.plans.open($0) } }
}

// MARK: - «¿A dónde vamos?»

private struct HomeSearchSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.mainRouter) private var router
    /// A stop for this plan instead of a destination.
    var plan: PlanModel?
    /// The place is to sleep.
    var night: MainRouter.NightPick?
    @FocusState private var isFocused: Bool
    @State private var showsNearby = false
    /// The dash asked for the phone's keyboard.
    @State private var typesForDash = false

    var body: some View {
        VStack(spacing: 14) {
            HStack(spacing: 8) {
                field
                Button {
                    dismiss()
                } label: {
                    Text("Close").homeFont(15, .bold, limit: 1.4).foregroundStyle(HomeStyle.soft).frame(minWidth: 48, minHeight: 48)
                }
                .buttonStyle(HomePressStyle())
            }
            if let plan, night == nil {
                PlanTileButton(symbol: "hand.tap.fill", title: Text("Touch the map")) {
                    router?.afterSheet = { [router] in router?.open(.planTouch(plan.id)) }
                    dismiss()
                }
            }
            NavigateSearchPanel(showingNearby: showsNearby, onChosen: { dismiss() }, onChip: searchNearby,
                                onPick: plan.map { plan in { place in put(place, in: plan) } }, maxHeight: .infinity)
        }
        .padding(.horizontal, HomeStyle.side)
        .padding(.top, 20)
        .background(Color.black.ignoresSafeArea())
        .presentationDragIndicator(.visible)
        .onAppear {
            model.navigation.searchArea = plan?.searchArea
            // A nearby tile of Home already asked: show its places, without the keyboard over them.
            showsNearby = model.navigation.query.isEmpty && (model.navigation.isSearching || !model.navigation.results.isEmpty)
            if !showsNearby { isFocused = true }
        }
        .onChange(of: isAskedByDash, initial: true) { _, asked in
            if asked { typeForDash() }
        }
        .onDisappear {
            model.navigation.searchArea = nil
            // The dash keeps the list it asked for.
            if !typesForDash { model.navigation.clearSearch() }
        }
    }

    private func put(_ place: Place, in plan: PlanModel) {
        let fits: Bool
        switch night {
        case nil: fits = plan.add(place)
        case .new: fits = plan.addNight(at: place)
        case let .instead(old):
            plan.sleep(at: place, instead: old)
            fits = true
        }
        if !fits { model.showBanner(String(localized: "That day already has all the stops it can have")) }
    }

    private var field: some View {
        let query = Binding(get: { model.navigation.query }, set: {
            model.navigation.query = $0
            if !$0.isEmpty { showsNearby = false }
        })
        return HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(Theme.brand)
                .accessibilityHidden(true)
            TextField(text: query, prompt: typesForDash ? Text("Bike dash search — type here") : night != nil ? Text("Where do you sleep?") : plan != nil ? Text("Where do you want to pass?") : Text("Where are we going?")) {
                Text("Search a place or address…")
            }
            .homeFont(17, .semibold, limit: 1.4)
            .focused($isFocused)
            .submitLabel(.search)
            .onSubmit(search)
            .autocorrectionDisabled()
            .textInputAutocapitalization(.words)
            .foregroundStyle(Theme.text)
            if !model.navigation.query.isEmpty {
                Button {
                    model.navigation.clearSearch()
                    isFocused = true
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(HomeStyle.muted)
                        .frame(minWidth: 36, minHeight: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("Clear search"))
            }
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 56)
        .homeTile(20, fill: HomeStyle.field, line: typesForDash ? Theme.brand : HomeStyle.line, lineWidth: typesForDash ? 2 : 1)
    }

    private func search() {
        let text = model.navigation.query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            model.showBanner(String(localized: "Type a place to search on the map"))
            return
        }
        model.navigation.searchNow()
        guard typesForDash else { return }
        model.showBanner(String(localized: "Searching \"\(text)\" on the dash"))
        dismiss()
    }

    private func searchNearby(_ chip: PlaceSearch.PoiChip) {
        if !model.navigation.query.isEmpty { model.navigation.clearSearch() }
        isFocused = false
        showsNearby = true
        model.navigation.searchNearby(chip)
    }

    private var isAskedByDash: Bool { model.navigation.typeOnPhoneRequested && scenePhase == .active }

    private func typeForDash() {
        model.navigation.acknowledgeTypeOnPhone()
        typesForDash = true
        showsNearby = false
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        model.showBanner(String(localized: "Bike search open — type here. Results appear on the dash."))
        isFocused = true
        // SwiftUI drops a focus asked before the field is on screen: ask once more shortly after.
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(500))
            if typesForDash, !isFocused { isFocused = true }
        }
    }
}

// MARK: - «¿Qué ve la moto?»

private struct HomeOnBikeSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.mainRouter) private var router
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let connection = model.connection
        let isMirror = connection.mode == .mirror
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 12))
        VStack(alignment: .leading, spacing: 14) {
            HomeSheetTitle(Text("What does the bike see?"))
                .padding(.bottom, 6)
            layout {
                card(on: !isMirror, title: Text("RoadTrip map"), detail: Text("Turns, rain and fuel")) {
                    if isMirror { connection.connect() }
                    dismiss()
                } picture: {
                    HomeMapPicture()
                }
                card(on: isMirror, title: Text("Mirror"), detail: Text("Your iPhone's screen")) {
                    go(.mirror)
                } picture: {
                    HomeMirrorPicture()
                }
                // As on Android: while the link is on its way, what the dash shows cannot be switched.
                .disabled(connection.phase.isBusy && !connection.phase.isLive)
            }
            .padding(.bottom, 6)
            line("arrow.up.left.and.arrow.down.right", Text("See the dash large"), Text("The live picture, full screen")) { go(.dashPreview) }
            line("gamecontroller.fill", Text("Handlebar buttons"), Text("What each button of the bike does")) { go(.controls) }
            if connection.phase.isLive, let said = MainStrings.diagnosticsLine(connection.diagnostics) {
                Text(verbatim: said)
                    .homeFont(12, design: .monospaced)
                    .foregroundStyle(HomeStyle.dim)
                    .padding(.horizontal, 2)
            }
            HomeSheetDone { dismiss() }
                .padding(.top, 6)
        }
    }

    private func go(_ route: MainRoute) {
        dismiss()
        router?.open(route)
    }

    private func card<Picture: View>(on: Bool, title: Text, detail: Text, action: @escaping () -> Void,
                                     @ViewBuilder picture: () -> Picture) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 12) {
                picture()
                    .frame(maxWidth: .infinity)
                    .frame(height: 90)
                    .background(Color(hex: 0x0A0C0F))
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(on ? Theme.brand : Color.white.opacity(0.14), lineWidth: on ? 2 : 1))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        title.homeFont(16, .bold, limit: 1.4).foregroundStyle(Theme.text)
                        if on {
                            Image(systemName: "checkmark.circle.fill").font(.system(size: 14, weight: .bold)).foregroundStyle(Theme.brand)
                        }
                    }
                    detail.homeFont(13, limit: 1.4).foregroundStyle(HomeStyle.muted)
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .contentShape(Rectangle())
        }
        .buttonStyle(HomePressStyle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
    }

    private func line(_ symbol: String, _ title: Text, _ detail: Text, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HomeRow(tone: .plain, symbol: symbol, title: title, detail: detail) { HomeChevron() }
        }
        .buttonStyle(HomePressStyle())
    }
}

/// A road under a turn sign: the map as the dash draws it.
private struct HomeMapPicture: View {
    var body: some View {
        ZStack(alignment: .topLeading) {
            GeometryReader { proxy in
                let w = proxy.size.width, h = proxy.size.height
                Path { p in
                    p.move(to: CGPoint(x: w * 0.5, y: h))
                    p.addCurve(to: CGPoint(x: w * 0.95, y: h * 0.1), control1: CGPoint(x: w * 0.5, y: h * 0.45),
                               control2: CGPoint(x: w * 0.78, y: h * 0.5))
                }
                .stroke(Theme.brand, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                Image(systemName: "location.north.fill")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(Theme.text)
                    .position(x: w * 0.5, y: h * 0.78)
            }
            Image(systemName: "arrow.turn.up.right")
                .font(.system(size: 17, weight: .heavy))
                .foregroundStyle(.black)
                .frame(width: 34, height: 30)
                .background(Theme.brand, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .padding(10)
        }
    }
}

private struct HomeMirrorPicture: View {
    var body: some View {
        Image(systemName: "iphone.gen3")
            .font(.system(size: 52, weight: .light))
            .foregroundStyle(HomeStyle.soft)
            .overlay {
                Image(systemName: "square.grid.2x2.fill")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(HomeStyle.blue)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - «No conecta»

private struct HomeHelpSheet: View {
    @Environment(\.mainRouter) private var router
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HomeSheetTitle(Text("If it does not connect"))
                .padding(.bottom, 8)
            HomeRow(tone: .amber, symbol: "power", title: Text("Turn the bike on"),
                    detail: Text("And open MotoPlay on the dash: it must be showing it"))
            HomeRow(tone: .plain, symbol: "xmark.app.fill", title: Text("Close the bike maker's app"),
                    detail: Text("The dash listens to one app at a time"))
            HomeRow(tone: .plain, symbol: "network", title: Text("Allow Local Network"),
                    detail: Text("In the iPhone's settings for RoadTrip")) {
                HomeRowButton(title: Text("Open")) {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
            }
            Button {
                dismiss()
                router?.open(.logs)
            } label: {
                HomeRow(tone: .plain, symbol: "doc.plaintext", title: Text("See the log"),
                        detail: Text("What happened, step by step, to ask for help")) { HomeChevron() }
            }
            .buttonStyle(HomePressStyle())
            HomeSheetDone { dismiss() }
                .padding(.top, 8)
        }
    }
}

// MARK: - Pieces

private struct HomeChevron: View {
    var body: some View {
        Image(systemName: "chevron.right")
            .font(.system(size: 14, weight: .bold))
            .foregroundStyle(HomeStyle.muted)
            .accessibilityHidden(true)
    }
}

struct HomeSheetTitle: View {
    let text: Text

    init(_ text: Text) { self.text = text }

    var body: some View {
        text
            .homeFont(26, .heavy, limit: 1.4)
            .tracking(-0.6)
            .foregroundStyle(Theme.text)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
    }
}

struct HomeSheetDone: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text("Done")
                .homeFont(18, .heavy, limit: 1.4)
                .foregroundStyle(.black)
                .frame(maxWidth: .infinity, minHeight: 62)
                .background(Theme.brand, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
        .buttonStyle(HomePressStyle())
    }
}

/// A sheet as tall as what it holds, up to the whole screen (then it scrolls).
private struct HomeFittedSheet: ViewModifier {
    @State private var height: CGFloat = 480

    func body(content: Content) -> some View {
        ScrollView {
            content
                .padding(.horizontal, 20)
                .padding(.top, 30)
                .padding(.bottom, 14)
                .background {
                    GeometryReader { proxy in
                        Color.clear
                            .onAppear { height = proxy.size.height }
                            .onChange(of: proxy.size.height) { _, h in height = h }
                    }
                }
        }
        .scrollBounceBehavior(.basedOnSize)
        .presentationDetents([.height(height)])
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(34)
        .presentationBackground(Color(hex: 0x0E1116))
    }
}

extension View {
    func homeFittedSheet() -> some View { modifier(HomeFittedSheet()) }
}
