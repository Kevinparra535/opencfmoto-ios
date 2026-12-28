// SPDX-License-Identifier: AGPL-3.0-or-later
// A saved plan (design «RutaDetalle»): the whole way, its altitude and its sky at the hours of the plan, the stops
// with their notes, and setting off.

import SwiftUI
import OpenCfMotoCore
import OpenCfMotoAppModel

struct PlanDetailScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.mainRouter) private var router
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    let plan: PlanModel

    var body: some View {
        PlanPage(share: 0.31) {
            PlanMap(plan: plan, marksDay: true, framesDay: true)
        } header: {
            PlanHeader(title: plan.plan.title.map { Text(verbatim: $0) } ?? Text("New route"),
                       subtitle: Text("\(PlanText.leaving(plan)) · \(PlanText.from(plan.plan))"), back: { dismiss() }) { more }
        } content: {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    PlanDayChips(plan: plan)
                    figures
                    PlanAltitudeStrip(plan: plan)
                    PlanNotices(plan: plan)
                    stops
                    actions
                }
                .padding(.horizontal, HomeStyle.side)
                .padding(.bottom, 12)
            }
            .scrollIndicators(.hidden)
        } dock: {
            HStack(alignment: .bottom, spacing: 8) {
                PlanRideButton(plan: plan)
                HomeSideButton(symbol: "square.grid.3x2.fill", title: Text("Deck")) { MainDeck.enter(model.ride) }
                    .accessibilityHint(Text("Landscape screen with big buttons to control the dash."))
            }
        }
        .planSwipeBack()
        .planOnScreen(plan, sky: true)
    }

    private var more: some View {
        Menu {
            if plan.plan.daysDone > 0 {
                Button { plan.restart() } label: { Label("Start the trip over", systemImage: "arrow.counterclockwise") }
            }
            Button { router?.show(.planShare, of: plan.id) } label: { Label("Share", systemImage: "square.and.arrow.up") }
            Button { duplicate() } label: { Label("Duplicate", systemImage: "plus.square.on.square") }
            Button(role: .destructive) {
                let id = plan.id
                dismiss()
                model.plans.delete(id) // it can come back from the list
            } label: {
                Label("Delete", systemImage: "trash")
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(HomeStyle.soft)
                .frame(width: 48, height: 48)
                .homeTile(16, fill: HomeStyle.tile.opacity(0.92), lineWidth: 1.5)
        }
        .accessibilityLabel(Text("More"))
    }

    private var actions: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
        return layout {
            PlanTileButton(symbol: "pencil", title: Text("Edit")) { router?.open(.planEditor(plan.id)) }
            PlanTileButton(symbol: "square.and.arrow.up", title: Text("Share")) { router?.show(.planShare, of: plan.id) }
            PlanTileButton(symbol: "person.2.fill", title: group) { router?.open(.planParty(plan.id)) }
        }
    }

    /// «Rodada», with how many when somebody goes.
    private var group: Text {
        let n = plan.plan.party.count
        return n == 0 ? Text("Group ride") : Text("Group ride") + Text(verbatim: " \u{00B7} \(n + 1)")
    }

    private func duplicate() {
        model.plans.duplicate(plan.id)
        dismiss()
    }

    private var figures: some View {
        PlanFigures {
            PlanArrivalFigure(plan: plan, day: plan.oneDay)
            PlanRoadFigure(plan: plan, day: plan.oneDay)
            let peak = plan.highest
            let top = peak.map { HomeText.altitude($0.elevationM, model.fuel.units) }
            HomeMetric(label: Text("Highest"), value: top?.value ?? "—", unit: top?.unit ?? "", tint: top == nil ? HomeStyle.dim : Theme.text, size: 38) {
                if let peak {
                    peak.alongM < 500 ? Text("at the start") : Text("after \(HomeText.distance(peak.alongM, model.fuel.units))")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var stops: some View {
        VStack(alignment: .leading, spacing: 0) {
            let own = plan.focusedStops
            ForEach(own, id: \.stop.id) { i, stop in
                if i > own[0].index { Rectangle().fill(HomeStyle.line).frame(height: 1) }
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Image(systemName: PlanText.symbol(stop.kind)).font(.system(size: 15, weight: .bold)).foregroundStyle(HomeStyle.soft).frame(width: 22)
                        .accessibilityLabel(PlanText.kind(stop.kind))
                    VStack(alignment: .leading, spacing: 3) {
                        Text(verbatim: stop.place.name).homeFont(16, .bold).foregroundStyle(Theme.text)
                        if !stop.note.isEmpty {
                            Text(verbatim: stop.note).homeFont(13.5).foregroundStyle(HomeStyle.muted).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    Spacer(minLength: 8)
                    if let t = plan.timeline?.stops, t.indices.contains(i) {
                        let isEnd = !plan.plan.roundTrip && i == plan.plan.stops.count - 1
                        let after = isEnd ? "" : stop.kind == .sleep ? " – " + PlanText.clock(t[i].leaveAt) : " · " + PlanText.stay(stop.stayMin)
                        Text(verbatim: PlanText.clock(t[i].arriveAt) + after)
                            .homeFont(14, .semibold, limit: 1.4).foregroundStyle(HomeStyle.muted).lineLimit(1)
                    }
                }
                .padding(.vertical, 12)
                .accessibilityElement(children: .combine)
            }
        }
        .padding(.horizontal, 4)
    }
}

/// The way's altitude, with its rain and cold at the hours of the plan.
struct PlanAltitudeStrip: View {
    let plan: PlanModel

    var body: some View {
        if let profile = plan.chartProfile {
            DeckRouteChart(profile: profile, u: 0.6, style: .dash, showTimes: false)
                .id(plan.focusedStops.map(\.stop.id) + [plan.id]) // another road: drawn again
                .frame(height: 74)
                .padding(.horizontal, 6)
                .padding(.vertical, 5)
                .homeTile(22)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text("Altitude profile of the route, coloured by the expected temperature"))
        }
    }
}

/// «Antes de salir»: where to refuel, and what the sky brings.
struct PlanNotices: View {
    @Environment(AppModel.self) private var model
    @Environment(\.mainRouter) private var router
    let plan: PlanModel
    /// Somebody else's: what it is with this bike, and how far it begins.
    var isReceived = false

    var body: some View {
        let sky = plan.skyNotices, fuel = fuelRow
        if fuel != nil || !sky.isEmpty || plan.isBeyondForecast || plan.wayToStart != nil {
            VStack(alignment: .leading, spacing: 8) {
                HomeCreditedCaption(title: caption, showsCredit: !plan.isBeyondForecast && plan.insights?.hasWeather == true)
                fuel
                wayRow
                if plan.isBeyondForecast { PlanSkyRow(plan: plan) } else {
                    ForEach(Array(sky.enumerated()), id: \.offset) { _, n in HomeNoticeRow(notice: n) }
                }
            }
        }
    }

    private var caption: Text {
        if isReceived, let bike = model.garage.selected?.name, plan.fuel != .unknown { return Text("With your \(bike)") }
        return Text("Before setting off")
    }

    /// «Estás a 38 km de la primera parada».
    @ViewBuilder
    private var wayRow: some View {
        if isReceived, let way = plan.wayToStart {
            let far = (way.isRough ? "~" : "") + HomeText.distance(way.meters, model.fuel.units)
            HomeRow(tone: .plain, symbol: "location.north.fill",
                    title: plan.plan.start == .here ? Text("You are \(far) from the first stop") : Text("You are \(far) from where it begins"),
                    detail: way.seconds.map { Text("Leaving now, you get there in \(DeckFormat.duration(Int($0)))") })
        }
    }

    private var stations: [PlannedStop] { plan.focusedStops.map(\.stop).filter { $0.kind == .fuel } }

    /// Its own type for each case: a row that asks for something carries its button.
    private var fuelRow: AnyView? {
        let units = model.fuel.units
        switch plan.fuel {
        case .shortOfStation, .shortOfEnd:
            guard let line = PlanFuelLine(plan, units: units) else { return nil }
            if isReceived { return AnyView(HomeRow(tone: .coral, symbol: "fuelpump.fill", title: Text("The fuel is not enough"), detail: line.text)) }
            return AnyView(HomeRow(tone: .coral, symbol: "fuelpump.fill", title: Text("The fuel is not enough"), detail: line.text) {
                HomeRowButton(title: Text("Edit")) { router?.open(.planEditor(plan.id)) }
            })
        case .enough, .unknown:
            if let first = stations.first {
                return AnyView(HomeRow(tone: .amber, symbol: "fuelpump.fill", title: Text("Refuel at \(first.place.name)"),
                                       detail: stations.count > 1 ? Text("and \(stations.count - 1) more on the way") : PlanFuelLine(plan, units: units)?.text))
            }
            guard let line = PlanFuelLine(plan, units: units) else { return nil }
            if isReceived, let under = line.goesUnder {
                return AnyView(HomeRow(tone: .amber, symbol: "fuelpump.fill", title: Text("Refuel on the way"), detail: under))
            }
            if let under = line.goesUnder {
                return AnyView(HomeRow(tone: .amber, symbol: "fuelpump.fill", title: Text("Refuel on the way"), detail: under) {
                    HomeRowButton(title: Text("Edit")) { router?.open(.planEditor(plan.id)) }
                })
            }
            return AnyView(HomeRow(tone: .mint, symbol: "fuelpump.fill", title: Text("The fuel is enough"), detail: line.text))
        }
    }
}
