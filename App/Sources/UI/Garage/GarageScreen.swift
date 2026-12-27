// SPDX-License-Identifier: AGPL-3.0-or-later
// «Garaje» (docs/spec/rutas.md «Cómo vas», design «GarajeCarga»): the bike Connect uses, how far a full tank takes it,
// what the rider and the passenger weigh, and what each way of loading it takes away. Its photo, name, connection and
// refuels are one tap away (GarageBikeDetailView), the other bikes behind «Cambiar» (GarageBikesScreen).
//
// Ported from OpenCfMoto (Android) GarageActivity.kt + res/layout/activity_garage.xml (app-features §4.2, §4.5): every
// remembered bike, the active one is the bike Connect uses, bikes are added by QR or manual Wi-Fi.

import SwiftUI
import OpenCfMotoAppModel
import OpenCfMotoCore

struct GarageScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.mainRouter) private var router
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let garage = model.garage
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if let bike = garage.selected {
                    GarageBikePage(bike: bike)
                } else {
                    empty
                }
                GarageAddButton(isFirst: garage.bikes.isEmpty)
            }
            .padding(.horizontal, HomeStyle.side)
            .padding(.top, 14)
            .padding(.bottom, 24)
            .frame(maxWidth: 600)
            .frame(maxWidth: .infinity)
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            header(garage.selected, others: garage.bikes.count > 1)
        }
        .background(Color.black.ignoresSafeArea())
        .overlay(alignment: .top) { HomeThread(mode: model.connection.phase.isLive ? .on : .off) }
        .navigationTitle("Garage")
        .toolbar(.hidden, for: .navigationBar)
        .homeTabBar(.garage)
        .planSwipeBack(!isTab)
        .tint(Theme.brand)
        .onAppear {
            // Android refreshes the garage on resume.
            model.garage.reload()
        }
    }

    private var isTab: Bool { router?.path == [.garage] }

    private func header(_ bike: GarageBike?, others: Bool) -> some View {
        HStack(spacing: 10) {
            if !isTab {
                HomeHeaderButton { dismiss() } content: { Image(systemName: "chevron.left").accessibilityLabel(Text("Back")) }
            }
            GaragePageTitle(text: bike.map { Text(verbatim: $0.name) } ?? Text("Garage"))
            if others {
                NavigationLink {
                    GarageBikesScreen()
                } label: {
                    HStack(spacing: 8) {
                        MainRideGlyph().frame(width: 20, height: 18)
                        Text("Change").homeFont(15, .bold, limit: 1.15)
                    }
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
                    .padding(.horizontal, 14)
                    .frame(minHeight: 48)
                    .homeTile(16, line: HomeStyle.line, lineWidth: 1.5)
                }
                .buttonStyle(HomePressStyle())
                .fixedSize(horizontal: true, vertical: false)
                .accessibilityLabel(Text("Change bike"))
            }
        }
        .frame(minHeight: 48)
        .padding(.horizontal, HomeStyle.side)
        .padding(.top, 8)
        .padding(.bottom, 10)
        .frame(maxWidth: 600)
        .frame(maxWidth: .infinity)
        .background(Color.black.ignoresSafeArea(edges: .top))
    }

    private var empty: some View {
        VStack(alignment: .leading, spacing: 14) {
            MainRideGlyph().frame(width: 52, height: 48).foregroundStyle(Theme.brand).accessibilityHidden(true)
            Text("No bikes yet").homeFont(24, .heavy).tracking(-0.5).foregroundStyle(Theme.text)
            Text("Scan your dash QR, or enter Wi-Fi name + password (TRK).").homeFont(15.5).foregroundStyle(HomeStyle.muted)
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .homeTile(22)
    }
}

struct GaragePageTitle: View {
    let text: Text

    var body: some View {
        text
            .homeFont(34, .heavy, limit: 1.3)
            .tracking(-1.2)
            .foregroundStyle(Theme.text)
            .lineLimit(1)
            .minimumScaleFactor(0.55)
            .accessibilityAddTraits(.isHeader)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - The bike

/// What the Garage says about the bike Connect uses.
private struct GarageBikePage: View {
    @Environment(AppModel.self) private var model
    let bike: GarageBike

    var body: some View {
        let state = GarageFuelSection.state(model.fuel, bike.id)
        if let profile = state.profile {
            GarageFigures(state: state, profile: profile).padding(.bottom, 14)
            if !model.fuel.canLogNow { FuelMovingLine("Stop to edit") }
            HomeCaption(Text("How you ride most of the time")).padding(.horizontal, 2)
            GarageWeightsCard(weights: state.weights).disabled(!model.fuel.canLogNow)
            HomeCaption(Text("What it takes from the range")).padding(.horizontal, 2).padding(.top, 10)
            GarageLoadCard(state: state).disabled(!model.fuel.canLogNow)
            HomeRow(tone: .mint, symbol: "drop.fill", title: Text("It corrects itself"),
                    detail: Text("With every refuel it uses your real consumption, and allows for how loaded you were"))
        } else {
            VStack(alignment: .leading, spacing: 14) {
                Text("Tell us which bike it is to estimate its range.").homeFont(15.5).foregroundStyle(HomeStyle.muted)
                    .fixedSize(horizontal: false, vertical: true)
                if !model.fuel.canLogNow { FuelMovingLine("Stop to choose your bike") }
                HomePrimaryButton(symbol: "magnifyingglass", title: Text("Choose the model"), height: 62, symbolSize: 19) {
                    model.fuel.present(.picker(bikeId: bike.id, fromPrompt: false))
                }
                .disabled(!model.fuel.canLogNow)
            }
            .padding(.bottom, 6)
        }
        links(state)
    }

    private func links(_ state: FuelBikeState) -> some View {
        VStack(spacing: 0) {
            if let profile = state.profile {
                NavigationLink {
                    GarageRangeScreen(bikeID: bike.id)
                } label: {
                    GarageLinkRow(title: Text("When and with what to refuel"),
                                  detail: Text("Now: at \(FuelUIText.pointWords(profile.refuelAt)). And how to make the range exact")) {
                        Image(systemName: "gauge.with.dots.needle.50percent").font(.system(size: 16, weight: .bold)).foregroundStyle(Theme.brand)
                    }
                }
                .buttonStyle(HomePressStyle())
                HomeStyle.line.frame(height: 1).padding(.horizontal, 14)
            }
            if state.isSetUp {
                NavigationLink {
                    GarageBikeDetailView(bikeID: bike.id, scrollAnchor: GarageFuelSection.anchorID)
                } label: {
                    GarageLinkRow(title: Text("Refuels, tank and reserve"), detail: Text("Your refuel history, and the figures it starts from")) {
                        Image(systemName: "fuelpump.fill").font(.system(size: 16, weight: .bold)).foregroundStyle(HomeStyle.soft)
                    }
                }
                .buttonStyle(HomePressStyle())
                HomeStyle.line.frame(height: 1).padding(.horizontal, 14)
            }
            NavigationLink {
                GarageBikeDetailView(bikeID: bike.id)
            } label: {
                GarageLinkRow(title: Text("Photo, name and Wi-Fi"), detail: Text("And what the app learned about its dash")) {
                    if let url = model.garage.photoURL(for: bike.id) {
                        BikePhotoView(url: url, maxPixel: 140).frame(width: 38, height: 38).clipShape(Circle())
                    } else {
                        Image(systemName: "camera.fill").font(.system(size: 15, weight: .bold)).foregroundStyle(HomeStyle.soft)
                    }
                }
            }
            .buttonStyle(HomePressStyle())
        }
        .homeTile(22)
    }
}

private struct GarageLinkRow<Icon: View>: View {
    let title: Text
    let detail: Text
    @ViewBuilder var icon: () -> Icon

    var body: some View {
        HStack(spacing: 12) {
            icon().frame(width: 38, height: 38).background(HomeStyle.tileHigh, in: Circle()).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                title.homeFont(16, .bold).foregroundStyle(Theme.text)
                detail.homeFont(13.5).foregroundStyle(HomeStyle.muted)
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: "chevron.right").font(.system(size: 14, weight: .bold)).foregroundStyle(HomeStyle.soft).accessibilityHidden(true)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .frame(minHeight: 60)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// «AUTONOMÍA», «RINDE», «TANQUE».
private struct GarageFigures: View {
    @Environment(AppModel.self) private var model
    let state: FuelBikeState
    let profile: FuelProfile

    var body: some View {
        let units = model.fuel.units
        PlanFigures {
            let range = state.fullRangeKm(state.usualLoad).map { HomeFigure(FuelUIText.distance($0, units)) }
            HomeMetric(label: Text("Fuel range"), value: range?.value ?? "—", unit: range?.unit ?? "", prefix: range == nil ? "" : "~", size: 38) {
                FuelUIText.riding(state.usualLoad)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            let used = state.soloKmPerL
            let economy = used.map { HomeFigure(FuelUIText.economy($0.value, units)) }
            HomeMetric(label: Text("Fuel economy"), value: economy?.value ?? "—", unit: economy?.unit ?? "", size: 38) {
                if let used { source(used.source) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            let tank = HomeFigure(FuelUIText.volume(profile.tankL, model.fuel.volumeUnit))
            HomeMetric(label: Text("Tank"), value: tank.value, unit: tank.unit, size: 38) { EmptyView() }
                .fixedSize(horizontal: true, vertical: false)
        }
    }

    private func source(_ s: FuelKmPerLSource) -> Text {
        let n = state.stats.learnedIntervalCount
        switch s {
        case .seed: return Text("still estimated")
        case .learned, .learnedCapped: return n == 1 ? Text("from 1 refuel") : Text("from \(n) refuels")
        case .dash: return Text("from what your bike shows")
        }
    }
}

// MARK: - Adding one

private struct GarageAddButton: View {
    @Environment(AppModel.self) private var model
    let isFirst: Bool
    @State private var asksHow = false
    @State private var showsScanner = false
    @State private var showsManualEntry = false
    @State private var added: GarageBike?

    var body: some View {
        Button {
            asksHow = true
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "plus").font(.system(size: 17, weight: .bold)).foregroundStyle(Theme.brand).accessibilityHidden(true)
                (isFirst ? Text("Add bike") : Text("Add another bike")).homeFont(16, .bold).foregroundStyle(Theme.text)
            }
            .frame(maxWidth: .infinity, minHeight: 56)
            .homeTile(20)
        }
        .buttonStyle(HomePressStyle())
        .confirmationDialog(Text("Add bike"), isPresented: $asksHow, titleVisibility: .visible) {
            Button("Scan new bike") { showsScanner = true }
            Button("Enter Wi-Fi manually") { showsManualEntry = true }
            Button("Cancel", role: .cancel) {}
        }
        .sheet(isPresented: $showsScanner) {
            NavigationStack { ScanScreen(showsCancelButton: true) }
        }
        .sheet(isPresented: $showsManualEntry, onDismiss: {
            guard let bike = added else { return }
            added = nil
            model.showBanner(String(localized: "Added \(bike.name)"))
        }) {
            ManualWifiPairingSheet { added = $0 }
        }
    }
}

// MARK: - The others

/// «Tus motos»: a tap uses that bike; the button at its end opens its page (where it is renamed or removed).
struct GarageBikesScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let garage = model.garage
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                Text("Each bike keeps its own name, photo, video quality, screen fit, power mode, buttons and fuel.")
                    .homeFont(14)
                    .foregroundStyle(HomeStyle.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 2)
                    .padding(.bottom, 6)
                ForEach(garage.bikes) { bike in
                    GarageBikeRow(bike: bike, isActive: bike.id == garage.selected?.id, photoURL: garage.photoURL(for: bike.id)) {
                        if bike.id != garage.selected?.id {
                            garage.select(bike.id)
                            model.showBanner(String(localized: "Selected \(bike.name)"))
                        }
                        dismiss()
                    }
                }
            }
            .padding(.horizontal, HomeStyle.side)
            .padding(.top, 14)
            .padding(.bottom, 24)
            .frame(maxWidth: 600)
            .frame(maxWidth: .infinity)
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            HStack(spacing: 12) {
                HomeHeaderButton { dismiss() } content: { Image(systemName: "chevron.left").accessibilityLabel(Text("Back")) }
                GaragePageTitle(text: Text("Your bikes"))
            }
            .frame(minHeight: 48)
            .padding(.horizontal, HomeStyle.side)
            .padding(.top, 8)
            .padding(.bottom, 10)
            .frame(maxWidth: 600)
            .frame(maxWidth: .infinity)
            .background(Color.black.ignoresSafeArea(edges: .top))
        }
        .background(Color.black.ignoresSafeArea())
        .overlay(alignment: .top) { HomeThread(mode: model.connection.phase.isLive ? .on : .off) }
        .toolbar(.hidden, for: .navigationBar)
        .planSwipeBack()
        .tint(Theme.brand)
    }
}

/// One garage card: photo, name, SSID, active state.
private struct GarageBikeRow: View {
    let bike: GarageBike
    let isActive: Bool
    let photoURL: URL?
    let use: () -> Void

    var body: some View {
        HStack(spacing: 4) {
            Button(action: use) {
                HStack(spacing: 14) {
                    BikePhotoView(url: photoURL, maxPixel: 180)
                        .frame(width: 56, height: 56)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    VStack(alignment: .leading, spacing: 3) {
                        Text(verbatim: bike.name).homeFont(17, .bold).foregroundStyle(Theme.text).lineLimit(2)
                        Text(verbatim: bike.ssid).homeFont(13, design: .monospaced).foregroundStyle(HomeStyle.muted).lineLimit(1)
                    }
                    .multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                    if isActive {
                        Image(systemName: "checkmark.circle.fill").font(.system(size: 22, weight: .semibold)).foregroundStyle(Theme.brand)
                            .accessibilityHidden(true)
                    }
                }
                .padding(.leading, 12)
                .padding(.vertical, 10)
                .contentShape(Rectangle())
            }
            .buttonStyle(HomePressStyle())
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(isActive ? .isSelected : [])
            .accessibilityHint(isActive ? Text("Active bike") : Text("Use this bike"))
            NavigationLink {
                GarageBikeDetailView(bikeID: bike.id)
            } label: {
                Image(systemName: "slider.horizontal.3").font(.system(size: 17, weight: .bold)).foregroundStyle(HomeStyle.soft)
                    .frame(width: 52, height: 56)
                    .contentShape(Rectangle())
            }
            .buttonStyle(HomePressStyle())
            .accessibilityLabel(Text("Details of \(bike.name)"))
        }
        .homeTile(20, fill: isActive ? Color(hex: 0x17130A) : HomeStyle.tile, line: isActive ? Theme.brand : HomeStyle.line,
                  lineWidth: isActive ? 1.5 : 1)
    }
}

#Preview {
    NavigationStack {
        GarageScreen()
    }
    .environment(AppModel.preview())
    .preferredColorScheme(.dark)
}
