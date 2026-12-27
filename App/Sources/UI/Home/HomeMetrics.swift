// SPDX-License-Identifier: AGPL-3.0-or-later
// Home's large figures: the range, the sky, the trip. The range follows the fuel rules (FuelUIText): always «~»,
// counted to the reserve, grey with «?» when the estimate has aged — and the bike's own gauge has the final word.
// While the bike moves nothing here opens a sheet.

import SwiftUI
import OpenCfMotoCore
import OpenCfMotoAppModel

/// «AUTONOMÍA» with what it asks for: the bike's model, a refuel, or a check of the level.
struct HomeRangeMetric: View {
    @Environment(AppModel.self) private var model
    var size: CGFloat = 44
    /// The riding page: no buttons, only whether it reaches the end.
    var remainingM: Double?
    var isCompact = false

    var body: some View {
        let fuel = model.fuel
        let units = fuel.units
        if let state = fuel.current {
            content(state, units)
        } else {
            HomeMetric(label: Text("Fuel range"), value: "—", tint: HomeStyle.dim, size: size) { Text("Add your bike") }
        }
    }

    @ViewBuilder
    private func content(_ s: FuelBikeState, _ units: MapUnits) -> some View {
        let e = s.estimate
        switch e.state {
        case .unknown(.noProfile):
            empty(Text("Which bike is it?"), "questionmark.circle.fill") { model.fuel.present(.picker(bikeId: s.bikeId, fromPrompt: true)) }
        case let .unknown(reason):
            empty(Text("I refueled"), "fuelpump.fill",
                  note: reason == .partialWithoutAmount ? Text("your last refuel has no liters") : nil) { model.fuel.present(.refuel(bikeId: s.bikeId, late: false)) }
        case .checkRefuel:
            empty(Text("Did you refuel?"), "fuelpump.fill") { model.fuel.present(.refuel(bikeId: s.bikeId, late: true)) }
        case .reserve:
            let grey = e.aged != nil
            metric(value: String(localized: "Reserve"), tint: grey ? HomeStyle.muted : HomeStyle.coral, s, size: size * 0.72)
        case let .ok(km), let .low(km):
            let d = FuelFormat.range(km, units: units)
            let isLow: Bool = { if case .low = e.state { return true }; return false }()
            metric(value: "\(d.isUnderStep ? d.step : d.value)\(e.aged == nil ? "" : "?")", unit: d.unit, prefix: d.isUnderStep ? "<" : "~",
                   tint: e.aged != nil ? HomeStyle.muted : isLow ? HomeStyle.coral : Theme.text, s, size: size)
        }
    }

    private func metric(value: String, unit: String = "", prefix: String = "", tint: Color, _ s: FuelBikeState, size: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HomeMetric(label: Text("Fuel range"), value: value, unit: unit, prefix: prefix, tint: tint, size: size) {
                sub(s.estimate)
            }
            if !isCompact, model.fuel.canLogNow {
                if s.estimate.aged != nil {
                    link(Text("Correct level"), "gauge.with.dots.needle.50percent") { model.fuel.present(.level(bikeId: s.bikeId)) }
                } else {
                    link(Text("I refueled"), "fuelpump.fill") { model.fuel.present(.refuel(bikeId: s.bikeId, late: false)) }
                }
            }
        }
    }

    @ViewBuilder
    private func sub(_ e: FuelEstimate) -> some View {
        if let left = remainingM, let km = e.kmToReserve, e.aged == nil {
            if km * 1000 >= left { Text("you make it").foregroundStyle(HomeStyle.mint) } else { Text("not enough").foregroundStyle(HomeStyle.coral) }
        } else if e.aged != nil {
            Text("check your bike's gauge")
        } else if case .reserve = e.state {
            Text("refuel as soon as you can")
        } else if e.refuelAt != .reserve, let km = e.kmToRefuel, km < 1 {
            Text("below \(FuelUIText.pointWords(e.refuelAt)): refuel soon").foregroundStyle(Theme.brand)
        } else if let percent = e.bikePercent {
            Text("bike level \("\(Int(percent.rounded()))%")")
        } else if e.refuelAt != .reserve, let km = e.kmToRefuel {
            Text("refuel in \(FuelFormat.range(km, units: model.fuel.units).text)")
        } else {
            Text("to the reserve")
        }
    }

    private func empty(_ title: Text, _ symbol: String, note: Text? = nil, _ action: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HomeMetric(label: Text("Fuel range"), value: "—", tint: HomeStyle.dim, size: size) { note }
            if model.fuel.canLogNow, !isCompact {
                link(title, symbol, action)
            } else {
                Text("no estimate yet").homeFont(13.5).foregroundStyle(HomeStyle.muted)
            }
        }
    }

    private func link(_ title: Text, _ symbol: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label { title } icon: { Image(systemName: symbol) }
                .homeFont(14.5, .bold)
                .foregroundStyle(Theme.brand)
                .frame(minHeight: 40)
                .contentShape(Rectangle())
        }
        .buttonStyle(HomePressStyle())
    }
}

/// «AHORA»: the sky over the rider and when it changes. Nothing until it is known.
struct HomeNowMetric: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let w = model.home.weather {
            VStack(alignment: .leading, spacing: 4) {
                HomeMetric(label: Text("Now"), value: DeckFormat.temperature(w.tempC, model.fuel.units),
                           symbol: DeckWeather.symbol(WeatherKind(wmo: w.code))) {
                    switch w.outlook {
                    case let .dryUntil(t): Text("Dry until \(DeckFormat.clock(t))")
                    case let .wetUntil(t): Text("Rain until \(DeckFormat.clock(t))").foregroundStyle(HomeStyle.blue)
                    case .dry: Text("Dry for hours")
                    case .wet: Text("Rain for hours").foregroundStyle(HomeStyle.blue)
                    }
                }
                HomeSkyCredit(short: true)
            }
            .transition(.opacity)
        }
    }
}

/// Range and sky, side by side (stacked at the largest text sizes).
struct HomeTopMetrics: View {
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 16))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 16))
        layout {
            HomeRangeMetric()
                .frame(maxWidth: .infinity, alignment: .leading)
            HomeNowMetric()
        }
        .padding(.horizontal, 2)
    }
}

/// «LLEGADA · FALTAN · AUTONOMÍA» on the way.
struct HomeTripMetrics: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let snap = model.navigation.snapshot
        let p = snap.progress
        // The time standing at the stops counts.
        let sec = snap.tripSecLeft(now: .now)
        let units = model.fuel.units
        let size: CGFloat = 38
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 14))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 10))
        layout {
            HomeMetric(label: Text("Arrival"), value: arrival(sec), size: size) {
                if let s = sec { Text("in \(DeckFormat.duration(s))") }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            let left = p.map { HomeFigure(HomeText.distance($0.remainM, units)) }
            HomeMetric(label: Text("To go"), value: left?.value ?? "—", unit: left?.unit ?? "", size: size) {
                if let p { Text("of \(HomeText.distance(p.doneM + p.remainM, units))") }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            HomeRangeMetric(size: size, remainingM: p?.remainM, isCompact: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 2)
    }

    private func arrival(_ sec: Int?) -> String {
        guard let s = sec else { return "—" }
        return DashEcoFormat.clock(Date().addingTimeInterval(Double(s)), timeZone: .current)
    }
}

/// The road's altitude with its rain and cold; a tap opens the deck on «Ruta».
struct HomeProfileStrip: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let profile = model.deck.eco.chartProfile {
            Button {
                model.deck.select(.route)
                MainDeck.enter(model.ride)
            } label: {
                DeckRouteChart(profile: profile, u: 0.6, style: .dash, showTimes: false)
                    .frame(height: 74)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 5)
                    .homeTile(22)
            }
            .buttonStyle(HomePressStyle())
            .accessibilityLabel(Text("Altitude profile of the route, coloured by the expected temperature"))
            .accessibilityHint(Text("Opens the deck on the route"))
        }
    }
}
