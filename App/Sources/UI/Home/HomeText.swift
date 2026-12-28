// SPDX-License-Identifier: AGPL-3.0-or-later
// Home's words: how the bike is, and one line per thing worth knowing about the road (HomeNotice). Distances to a
// place are straight lines, so they carry «~»; the ones along a route do not.

import SwiftUI
import OpenCfMotoCore
import OpenCfMotoAppModel

enum HomeText {
    /// "128 km", "3.2 km", "350 m": whole kilometres from ten on.
    static func distance(_ m: Double, _ units: MapUnits) -> String {
        m >= (units == .imperial ? 16_094 : 10_000) ? FuelFormat.distance(m / 1000, units: units) : DeckFormat.distance(m, units)
    }

    /// As the crow flies: "~38 km".
    static func away(_ m: Double, _ units: MapUnits) -> String { "~" + distance(m, units) }

    static func altitude(_ m: Double, _ units: MapUnits) -> HomeFigure {
        let v = DashEcoFormat.altitude(m, imperial: units == .imperial, language: DeckFormat.language)
        return HomeFigure("\(v.value) \(v.unit)")
    }

    static func altitudeText(_ m: Double, _ units: MapUnits) -> String {
        let v = altitude(m, units)
        return "\(v.value) \(v.unit)"
    }

    /// «2:38 h», «38 min»: a duration as a figure.
    static func time(_ seconds: Double) -> HomeFigure {
        let m = max(1, Int((seconds / 60).rounded()))
        return HomeFigure(m >= 60 ? String(format: "%d:%02d h", m / 60, m % 60) : "\(m) min")
    }

    // MARK: How the bike is

    struct Status {
        var words: Text
        var tint: Color
    }

    @MainActor
    static func status(_ model: AppModel, moment: HomeMoment) -> Status {
        let connection = model.connection
        if let notice = connection.linkLossNotice, notice.isQuiet {
            return Status(words: notice == .bikeOffWhileStopped ? Text("Bike off") : Text("Waiting for the dash"), tint: HomeStyle.muted)
        }
        switch connection.phase {
        case .idle, .stopped:
            if model.garage.bikes.isEmpty { return Status(words: Text("No bike yet"), tint: HomeStyle.muted) }
            return Status(words: Text("Not connected"), tint: HomeStyle.muted)
        case .joiningWifi, .linking: return Status(words: Text("Joining…"), tint: Theme.brand)
        case .reconnecting: return Status(words: Text("Reconnecting…"), tint: Theme.brand)
        case .waitingForBike: return Status(words: Text("Bike off"), tint: HomeStyle.muted)
        case .error: return Status(words: Text("No answer"), tint: HomeStyle.coral)
        case .mirroring: return Status(words: Text("Mirroring"), tint: HomeStyle.mint)
        case .streaming:
            if moment == .riding, let name = model.navigation.snapshot.destination?.name {
                return Status(words: Text("On the way to \(name)"), tint: HomeStyle.mint)
            }
            return Status(words: Text("Connected"), tint: HomeStyle.mint)
        }
    }

    // MARK: The road

    static func rainTitle(_ r: RouteSkyRain, at when: String) -> Text {
        switch r.intensity {
        case .light: return Text("Light rain at \(when)")
        case .moderate: return Text("Rain at \(when)")
        case .heavy: return Text("Heavy rain at \(when)")
        }
    }

    static func rainTitle(_ r: RouteSkyRain, inside distance: String) -> Text {
        switch r.intensity {
        case .light: return Text("Light rain in \(distance)")
        case .moderate: return Text("Rain in \(distance)")
        case .heavy: return Text("Heavy rain in \(distance)")
        }
    }
}

/// One `HomeNotice` as a row. `underway`: the trip is on its way (distances ahead instead of clock times).
struct HomeNoticeRow: View {
    @Environment(AppModel.self) private var model
    let notice: HomeNotice
    var underway = false
    /// At a stop: what to put on before going on.
    var atStop = false

    var body: some View {
        let units = model.fuel.units
        switch notice {
        case .loadingSky:
            HomeRow(tone: .plain, symbol: "cloud", title: Text("Checking the weather on the way…"), busy: true)
        case .noSky:
            HomeRow(tone: .plain, symbol: "cloud", title: Text("No weather for this road"),
                    detail: Text("It could not be fetched. The route works the same."))
        case let .rain(rain):
            rainRow(rain, units)
        case let .cold(spot):
            HomeRow(tone: .blue, symbol: "thermometer.low", symbolTint: HomeStyle.cold, title: coldTitle(spot, units),
                    detail: Text("Winter gloves and neck warmer"))
        case let .clear(lo, hi):
            HomeRow(tone: .mint, symbol: "checkmark", title: Text("No rain on the way"),
                    detail: Text("Between \(DeckFormat.temperature(lo, units)) and \(DeckFormat.temperature(hi, units))"))
        case let .fuelOK(margin):
            HomeRow(tone: .mint, symbol: "fuelpump.fill", title: Text("The fuel is enough"),
                    detail: Text("You arrive with about \(FuelFormat.range(margin, units: units).number) to spare"))
        case .fuelTight:
            HomeRow(tone: .amber, symbol: "fuelpump.fill", title: Text("You arrive close to the reserve"),
                    detail: Text("Better refuel before you set off"))
        case let .fuelStop(inM, searching):
            if let inM {
                HomeRow(tone: .amber, symbol: "fuelpump.fill", title: Text("Refuel in \(HomeText.distance(inM, units))"),
                        detail: underway ? model.refuel.plan.need?.pick.map { Text(verbatim: $0.station.place.name) }
                            : Text("There is a station on the way"))
            } else if searching {
                HomeRow(tone: .amber, symbol: "fuelpump.fill", title: Text("You need to refuel on the way"),
                        detail: Text("Looking for a station…"), busy: true)
            } else {
                HomeRow(tone: .amber, symbol: "fuelpump.fill", title: Text("You need to refuel on the way"),
                        detail: Text("No station found on this road yet"))
            }
        }
    }

    private func rainRow(_ rain: RouteSkyRain, _ units: MapUnits) -> some View {
        let clock = DeckFormat.clock(rain.startTime)
        let long = DeckFormat.duration(Int(rain.durationSec))
        let title: Text
        let detail: Text
        if rain.inM < 300 {
            title = Text("It is raining here")
            detail = Text("About \(long) more")
        } else if underway {
            title = HomeText.rainTitle(rain, inside: HomeText.distance(rain.inM, units))
            detail = atStop ? Text("Put the rain suit on before you go") : Text("From \(clock), about \(long)")
        } else {
            title = HomeText.rainTitle(rain, at: clock)
            detail = Text("\(long). Keep the rain suit at hand")
        }
        return HomeRow(tone: .blue, symbol: "drop.fill", title: title, detail: detail)
    }

    private func coldTitle(_ spot: RouteSkySpot, _ units: MapUnits) -> Text {
        let t = DeckFormat.temperature(spot.tempC ?? 0, units)
        guard let e = spot.elevationM else { return Text("Down to \(t) on the way") }
        return Text("\(t) up at \(HomeText.altitudeText(e, units))")
    }
}

/// The heading of a list and, when some of it is the sky, the credit at its end; under it when both do not fit in a line.
struct HomeCreditedCaption: View {
    let title: Text
    let showsCredit: Bool

    var body: some View {
        let caption = HomeCaption(title).accessibilityAddTraits(.isHeader)
        if showsCredit {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 0) {
                    caption
                    Spacer(minLength: 8)
                    HomeSkyCredit()
                }
                VStack(alignment: .leading, spacing: 3) {
                    caption
                    HomeSkyCredit()
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        } else {
            caption.frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// «Datos del tiempo: Open-Meteo.com», wherever Home shows the sky.
struct HomeSkyCredit: View {
    /// Under a figure: only the name, in one line.
    var short = false

    var body: some View {
        Group {
            if short { Text(verbatim: "Open-Meteo.com") } else { Text("Weather data by Open-Meteo.com") }
        }
        .homeFont(10.5, .medium, limit: 1.3)
        .foregroundStyle(HomeStyle.dim)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .accessibilityLabel(Text("Weather data by Open-Meteo.com"))
    }
}
