// SPDX-License-Identifier: AGPL-3.0-or-later
// Fuel step 1: where to refuel, under «¿Llego?» in the route preview (RefuelPlanModel, app-features.md §15.10).
// Only when the plan says a refuel is needed: the picked station with how far along the route it is and the
// detour, the backup / earlier alternatives, or why there is none yet (searching, no internet, none known).

import SwiftUI
import OpenCfMotoCore
import OpenCfMotoAppModel

struct RefuelPlanLine: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let refuel = model.refuel
        if let need = refuel.plan.need {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: "mappin.and.ellipse")
                    .foregroundStyle(need.pick == nil && !refuel.isSearching ? Theme.error : Theme.brand)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    content(need, refuel: refuel)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .accessibilityElement(children: .combine)
        }
    }

    @ViewBuilder
    private func content(_ need: RefuelNeed, refuel: RefuelPlanModel) -> some View {
        let units = model.fuel.units
        if let pick = need.pick {
            let name = Self.name(pick.station.place)
            title(need, name)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.text)
                .fixedSize(horizontal: false, vertical: true)
            Text(detail(pick, need: need, units: units))
                .font(.footnote)
                .monospacedDigit()
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            if need.early, need.point == .reserve {
                Text("No station known closer to the reserve")
                    .font(.footnote)
                    .foregroundStyle(Theme.busy)
            } else if need.late {
                Text("None known before \(FuelUIText.pointWords(need.point))")
                    .font(.footnote)
                    .foregroundStyle(Theme.textSecondary)
            } else if pick.isLastKnown, !need.advised {
                Text("The last one known before the reserve")
                    .font(.footnote)
                    .foregroundStyle(Theme.busy)
            }
            let others = need.options.dropFirst().map(\.station)
            if !others.isEmpty {
                Text("Also: \(others.map { "\(Self.name($0.place)) (\(along($0, need: need, units: units)))" }.joined(separator: " · "))")
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(2)
            }
        } else if refuel.isSearching {
            Text("Looking for fuel stations on the route…")
                .font(.subheadline)
                .foregroundStyle(Theme.textSecondary)
        } else if refuel.searchFailed {
            Text("Couldn't look for fuel stations. Check the internet connection.")
                .font(.subheadline)
                .foregroundStyle(Theme.textSecondary)
        } else if need.advised {
            Text("No fuel station known on the way: refuel before you leave")
                .font(.subheadline)
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        } else {
            Text("No fuel station known on the route before the reserve")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.error)
        }
    }

    private func title(_ need: RefuelNeed, _ name: String) -> Text {
        if need.advised, !need.late { return Text("Refuel at \(name) to stay above \(FuelUIText.pointWords(need.point))") }
        return need.early && need.point == .reserve ? Text("Refuel early at \(name)") : Text("Refuel at \(name)")
    }

    /// «142 km along the route · 400 m detour» / «… · on the route».
    private func detail(_ option: RefuelOption, need: RefuelNeed, units: MapUnits) -> String {
        let where_ = along(option.station, need: need, units: units)
        let grade = FuelUIText.gradeTag(option.station.place, wants: model.fuel.current?.profile?.grade)
        if option.station.detourM < 150 {
            return String(localized: "\(where_) along the route · on the route") + grade
        }
        let detour = NavFormat.formatDistance(option.station.detourM, units: units)
        return String(localized: "\(where_) along the route · \(detour) detour") + grade
    }

    /// OSM stations without a name or brand come as «Fuel» (OverpassClient.parseNearby).
    static func name(_ place: Place) -> String {
        place.name == "Fuel" ? String(localized: "a fuel station") : place.name
    }

    /// How far ahead the station is along the route (from the start for a preview).
    private func along(_ s: RouteStation, need: RefuelNeed, units: MapUnits) -> String {
        FuelFormat.distance(max(0, s.alongM - need.progressM) / 1000, units: units)
    }
}
