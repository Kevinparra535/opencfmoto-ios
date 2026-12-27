// SPDX-License-Identifier: AGPL-3.0-or-later
// «Nivel por Bluetooth» (docs/spec/app-features.md §15.13): find the adapter on the diagnostic port, see the level it
// gives, and say whether it matches the bike's gauge. Until the rider says so it changes nothing. Experimental: not yet
// tried on a 450MT by this project.

import SwiftUI
import OpenCfMotoCore
import OpenCfMotoAppModel

struct GarageAdapterScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let bikeID: String

    var body: some View {
        let obd = model.obd
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if !model.fuel.canLogNow, obd.saved?.trusted != true {
                    FuelMovingLine("Stop to set it up")
                } else if obd.saved != nil {
                    level(obd)
                } else {
                    intro
                    search(obd)
                }
                notes
            }
            .padding(.horizontal, HomeStyle.side)
            .padding(.top, 14)
            .padding(.bottom, 24)
            .frame(maxWidth: 600)
            .frame(maxWidth: .infinity)
        }
        .safeAreaInset(edge: .top, spacing: 0) { GarageSubHeader(title: Text("Level over Bluetooth")) { dismiss() } }
        .background(Color.black.ignoresSafeArea())
        .overlay(alignment: .top) { HomeThread(mode: model.connection.phase.isLive ? .on : .off) }
        .toolbar(.hidden, for: .navigationBar)
        .planSwipeBack()
        .tint(Theme.brand)
        .onAppear { obd.open(bikeId: bikeID) }
        .onDisappear { obd.close() }
    }

    private var intro: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Your bike keeps its fuel level to itself: its own Bluetooth only takes orders, and does not send it.")
            Text("An ELM327 adapter on the diagnostic port, under the seat, can read it. It must say Bluetooth LE or 4.0: the older ones do not work with an iPhone.")
        }
        .homeFont(15)
        .foregroundStyle(HomeStyle.soft)
        .fixedSize(horizontal: false, vertical: true)
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .homeTile(22)
    }

    // MARK: Finding it

    @ViewBuilder
    private func search(_ obd: ObdModel) -> some View {
        switch obd.phase {
        case .searching:
            HomeRow(tone: .blue, symbol: "antenna.radiowaves.left.and.right", title: Text("Looking for adapters nearby"),
                    detail: Text("Plug it in and switch the ignition on"), busy: true)
            ForEach(obd.found) { a in
                Button { obd.choose(a) } label: {
                    HStack(spacing: 12) {
                        PlanDisc(symbol: "cable.connector")
                        Text(verbatim: a.name).homeFont(16, .bold).foregroundStyle(Theme.text).frame(maxWidth: .infinity, alignment: .leading)
                        Text("Use it").homeFont(14, .bold).foregroundStyle(Theme.brand)
                    }
                    .padding(.horizontal, 14)
                    .frame(minHeight: 60)
                    .homeTile(20)
                }
                .buttonStyle(HomePressStyle())
            }
        case let .failed(f):
            failure(f)
            searchButton(obd)
        default:
            searchButton(obd)
        }
    }

    private func searchButton(_ obd: ObdModel) -> some View {
        HomePrimaryButton(symbol: "magnifyingglass", title: Text("Look for the adapter"), height: 62, symbolSize: 19) { obd.search() }
    }

    // MARK: The level

    @ViewBuilder
    private func level(_ obd: ObdModel) -> some View {
        switch obd.phase {
        case .live:
            let shown = obd.level.map { "\(Int($0.rounded()))" } ?? "—"
            VStack(alignment: .leading, spacing: 14) {
                HomeMetric(label: Text("The bike says"), value: shown, unit: "%", size: 60) {
                    obd.saved?.trusted == true ? Text("the range counts on it") : Text("of the tank")
                }
                if obd.saved?.trusted != true {
                    Text("Does it match your bike's gauge?").homeFont(17, .bold).foregroundStyle(Theme.text)
                    HStack(spacing: 10) {
                        PlanTileButton(symbol: "checkmark", title: Text("Yes, use it"), tint: .black, line: Theme.brand, fill: Theme.brand) { obd.confirm(true) }
                        PlanTileButton(symbol: "xmark", title: Text("It doesn't")) { obd.forget() }
                    }
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .homeTile(22)
        case .noBike:
            HomeRow(tone: .amber, symbol: "key.fill", title: Text("The bike does not answer"),
                    detail: Text("Switch the ignition on. If it is on, press the adapter firmly into the port"))
        case .unsupported:
            HomeRow(tone: .coral, symbol: "xmark.circle.fill", title: Text("This bike does not give its level here"),
                    detail: Text("Type what its dash shows instead: that works on every bike"))
        case let .failed(f):
            failure(f)
        case .off, .searching, .connecting, .preparing:
            HomeRow(tone: .blue, symbol: "antenna.radiowaves.left.and.right", title: Text("Talking to the adapter"),
                    detail: Text("It takes a few seconds"), busy: true)
        }
        if obd.saved != nil {
            PlanTileButton(symbol: "trash", title: Text("Forget this adapter"), tint: HomeStyle.coral) { obd.forget() }
        }
    }

    private func failure(_ f: ObdModel.Failure) -> some View {
        let title: Text, detail: Text
        switch f {
        case .bluetoothOff: (title, detail) = (Text("Bluetooth is off"), Text("Turn it on in the Control Center"))
        case .denied: (title, detail) = (Text("RoadTrip may not use Bluetooth"), Text("Allow it in iPhone Settings, RoadTrip, Bluetooth"))
        case .unavailable: (title, detail) = (Text("This iPhone has no Bluetooth to use"), Text("Type what its dash shows instead: that works on every bike"))
        case .notAnAdapter: (title, detail) = (Text("That is not an adapter the app knows"), Text("Look for one that says ELM327 and Bluetooth LE"))
        case .lost: (title, detail) = (Text("The adapter went away"), Text("Come closer: the app tries again by itself"))
        }
        return HomeRow(tone: .coral, symbol: "exclamationmark.triangle.fill", title: title, detail: detail)
    }

    private var notes: some View {
        VStack(alignment: .leading, spacing: 9) {
            note("testtube.2", Text("Experimental: it has not been tried on every bike. The app only reads, it never changes anything in the bike."))
            note("bolt.slash.fill", Text("Unplug it when you park for days: it keeps using the battery."))
            note("exclamationmark.shield.fill", Text("Check that it does not press against the seat or a cable before you ride."))
        }
        .padding(.top, 8)
        .padding(.horizontal, 2)
    }

    private func note(_ symbol: String, _ text: Text) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: symbol).font(.system(size: 12, weight: .bold)).frame(width: 18).accessibilityHidden(true)
            text.homeFont(13.5).fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(HomeStyle.muted)
    }
}
