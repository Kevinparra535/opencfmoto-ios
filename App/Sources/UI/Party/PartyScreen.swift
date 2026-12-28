// SPDX-License-Identifier: AGPL-3.0-or-later
// «Rodada» (docs/spec/rutas.md, design «Rodada»): the bikes that go together, the one that decides because it goes the
// least on a tank, and where everybody refuels. The amber button puts those stations in the route; then it shares it.

import SwiftUI
import OpenCfMotoCore
import OpenCfMotoAppModel

struct PartyScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.mainRouter) private var router
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let plan: PlanModel

    private var party: PartyModel { plan.party }
    private var units: MapUnits { model.fuel.units }

    var body: some View {
        VStack(spacing: 0) {
            PlanHeader(title: Text("Group ride"), subtitle: subtitle, back: { dismiss() }) {
                if !party.isEmpty, !party.isFull {
                    HomeHeaderButton(tint: Theme.brand) { add(.scan) } content: {
                        Label("Add rider", systemImage: "plus").labelStyle(.titleAndIcon)
                    }
                }
            }
            .padding(.horizontal, HomeStyle.side)
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if party.isEmpty { PartyEmpty(add: add) } else { group }
                }
                .padding(.horizontal, HomeStyle.side)
                .padding(.top, 14)
                .padding(.bottom, 12)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollIndicators(.hidden)
            dock
                .padding(.horizontal, HomeStyle.side)
                .padding(.top, 8)
                .padding(.bottom, 6)
        }
        .frame(maxWidth: 600)
        .frame(maxWidth: .infinity)
        .background(Color.black.ignoresSafeArea())
        .overlay(alignment: .top) { HomeThread(mode: .off) }
        .toolbar(.hidden, for: .navigationBar)
        .tint(Theme.brand)
        .planSwipeBack()
        .planOnScreen(plan)
        .onAppear { party.opened() }
        .onDisappear { party.closed() }
        // Set up in the Garage, or corrected by a refuel, while this page is open.
        .onChange(of: party.mine) { _, _ in party.refresh() }
        .animation(reduceMotion ? nil : .snappy(duration: 0.35), value: party.bikes)
        .animation(reduceMotion ? nil : .snappy(duration: 0.35), value: party.state)
        .sensoryFeedback(.success, trigger: plan.plan.stops.count)
    }

    private var subtitle: Text {
        let name = plan.plan.title.map { Text(verbatim: $0) } ?? Text("New route")
        // The count first: a long name is what may be cut.
        return party.isEmpty ? name : PartyText.bikes(party.bikes.count) + Text(verbatim: " \u{00B7} ") + name
    }

    private func add(_ tab: PartyAddTab) { router?.addToParty(of: plan.id, tab) }

    // MARK: The group

    @ViewBuilder
    private var group: some View {
        if let lead = party.lead {
            VStack(alignment: .leading, spacing: 5) {
                title(lead).homeFont(27, .heavy, limit: 1.35).tracking(-0.8).foregroundStyle(Theme.text).accessibilityAddTraits(.isHeader)
                Text("It has the shortest range: \(PartyText.km(Double(lead.rangeKm ?? 0), units)) without refueling.")
                    .homeFont(14.5).foregroundStyle(HomeStyle.muted)
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 2)
            .padding(.bottom, 2)
        }
        PartyBars(plan: plan, showMine: { add(.mine) })
        stops
        if party.leftOut > 0 {
            HomeRow(tone: .amber, symbol: "exclamationmark", title: party.leftOut == 1 ? Text("1 refuel did not fit") : Text("\(party.leftOut) refuels did not fit"),
                    detail: Text("A day takes \(PlannedRoute.maxStops) stops"))
        }
    }

    private func title(_ lead: PartyModel.Bike) -> Text {
        if lead.isMine { return Text("Yours decides") }
        return lead.name.isEmpty ? Text("The shortest range decides") : Text("The \(lead.name) decides")
    }

    // MARK: Where they refuel

    @ViewBuilder
    private var stops: some View {
        switch party.state {
        case .alone: EmptyView()
        case .measuring: HomeRow(tone: .plain, symbol: "road.lanes", title: Text("Measuring the road…"), busy: true)
        case .searching: HomeRow(tone: .plain, symbol: "fuelpump.fill", title: Text("Looking for stations on the way…"), busy: true)
        case .noRoad: again(Text("I could not measure the road"))
        case .failed: again(Text("I could not look for stations"))
        case let .gap(g): gap(g)
        case let .plan(g): refuels(g)
        }
    }

    private func again(_ title: Text) -> some View {
        HomeRow(tone: .amber, symbol: "wifi.slash", title: title, detail: Text("It needs internet")) {
            HomeRowButton(title: Text("Retry")) { party.retry() }
        }
    }

    private func gap(_ g: GroupFuelGap) -> some View {
        let km = PartyText.km(g.km, units), from = PartyText.km(g.fromM / 1000, units)
        return VStack(alignment: .leading, spacing: 8) {
            HomeRow(tone: .coral, symbol: "fuelpump.exclamationmark.fill", title: doesNotMakeIt,
                    detail: g.fromM < 500 ? Text("\(km) without a station, from the start") : Text("\(km) without a station, \(from) into the route"))
            Text("Try another road, or take fuel with you for that stretch.")
                .homeFont(13.5).foregroundStyle(HomeStyle.muted).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 2)
        }
    }

    private var doesNotMakeIt: Text {
        guard let lead = party.lead, !lead.name.isEmpty || lead.isMine else { return Text("The group does not make it") }
        return lead.isMine ? Text("Yours does not make it") : Text("The \(lead.name) does not make it")
    }

    @ViewBuilder
    private func refuels(_ g: GroupFuelPlan) -> some View {
        let list = party.refuels
        if !list.isEmpty {
            HomeCaption(Text("Refueling together")).padding(.leading, 2).padding(.top, 8)
            PartyLine(legsKm: g.refuels.map(\.legKm) + [g.lastLegKm])
            VStack(spacing: 0) {
                ForEach(list) { r in
                    if r.id > 0 { HomeStyle.line.frame(height: 1).padding(.horizontal, 14) }
                    PartyRefuelRow(refuel: r, left: left(r.leftKm), isLongTrip: plan.days.count > 1)
                }
            }
            .homeTile(22)
        }
        verdict(g, isDirect: list.isEmpty)
    }

    private func left(_ km: Double) -> Text {
        let far = PartyText.km(km, units)
        guard let lead = party.lead, lead.isMine || !lead.name.isEmpty else { return Text("\(far) left") }
        return lead.isMine ? Text("yours has \(far) left") : Text("the \(lead.name) has \(far) left")
    }

    @ViewBuilder
    private func verdict(_ g: GroupFuelPlan, isDirect: Bool) -> some View {
        // Down to the ten below: nobody counts on the last kilometre.
        let least = PartyText.km(party.isTight ? g.leastLeftKm : (g.leastLeftKm / 10).rounded(.down) * 10, units)
        let loads = Text("Counting each bike's passenger and luggage")
        if party.isTight {
            HomeRow(tone: .amber, symbol: "exclamationmark", title: Text("Tight: down to \(least)"), detail: Text("There are no closer stations on this road"))
        } else if isDirect {
            HomeRow(tone: .mint, symbol: "checkmark", title: Text("Nobody has to refuel"), detail: loads)
        } else {
            HomeRow(tone: .mint, symbol: "checkmark", title: Text("Nobody goes below \(least)"), detail: loads)
        }
    }

    // MARK: At the thumb

    @ViewBuilder
    private var dock: some View {
        if party.isEmpty {
            HomePrimaryButton(symbol: "plus", title: Text("Add a bike to the group")) { add(.scan) }
        } else if case .gap = party.state {
            HomePrimaryButton(symbol: "arrow.triangle.branch", title: Text("Try another road")) { router?.open(.planRoad(plan.id)) }
        } else if party.hasNews, case let .plan(g) = party.state {
            HomePrimaryButton(symbol: "checkmark", title: g.missing.isEmpty ? Text("Update the refuels") : Text("Use these refuels")) { party.use() }
        } else if case .plan = party.state {
            HomePrimaryButton(symbol: "qrcode", title: Text("Share with the group")) { router?.show(.planShare, of: plan.id) }
        }
    }
}

// MARK: - The bikes

/// How far each one goes on a tank, the one that decides in amber.
private struct PartyBars: View {
    @Environment(AppModel.self) private var model
    @Environment(\.mainRouter) private var router
    @Environment(\.dynamicTypeSize) private var typeSize
    let plan: PlanModel
    let showMine: () -> Void

    var body: some View {
        let party = plan.party, lead = party.lead?.id
        let most = Double(party.bikes.compactMap(\.rangeKm).max() ?? 1)
        VStack(spacing: 0) {
            ForEach(party.bikes) { bike in
                if bike.isMine, bike.rangeKm == nil {
                    missing
                } else if bike.isMine {
                    Button(action: showMine) { row(bike, isLead: bike.id == lead, most) }.buttonStyle(HomePressStyle())
                        .accessibilityHint(Text("Shows your bike's card"))
                } else {
                    Menu {
                        Section(content: {
                            Button(role: .destructive) { party.remove(bike.id) } label: { Label("Remove from the group", systemImage: "minus.circle") }
                        }, header: { PartyText.riding(bike.load) })
                    } label: {
                        row(bike, isLead: bike.id == lead, most)
                    }
                    .menuStyle(.button)
                    .buttonStyle(HomePressStyle())
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .homeTile(22)
    }

    private func row(_ bike: PartyModel.Bike, isLead: Bool, _ most: Double) -> some View {
        let km = Double(bike.rangeKm ?? 0)
        let name = PartyText.name(bike).homeFont(15, isLead || bike.isMine ? .bold : .semibold, limit: 1.5)
            .foregroundStyle(isLead || bike.isMine ? Theme.text : HomeStyle.soft)
        let figure = Text(verbatim: PartyText.km(km, model.fuel.units)).homeFont(15, .heavy, limit: 1.5).monospacedDigit()
            .foregroundStyle(isLead ? Theme.brand : Theme.text)
        return Group {
            if typeSize >= .xxLarge {
                VStack(spacing: 6) {
                    HStack { name; Spacer(minLength: 8); figure }
                    bar(km / most, isLead)
                }
                .padding(.vertical, 6)
            } else {
                HStack(spacing: 12) {
                    name.lineLimit(1).minimumScaleFactor(0.75).frame(width: 118, alignment: .leading)
                    bar(km / most, isLead)
                    figure.lineLimit(1).frame(width: 60, alignment: .trailing)
                }
            }
        }
        .frame(minHeight: 44)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    /// The rider's own does not count until the Garage knows it.
    private var missing: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Your bike").homeFont(15, .bold).foregroundStyle(Theme.text)
                Text("It does not count yet").homeFont(13).foregroundStyle(HomeStyle.muted)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            HomeRowButton(title: Text("Set it up")) { PartySetUp.open(model, router) }
        }
        .padding(.vertical, 6)
    }

    private func bar(_ share: Double, _ isOn: Bool) -> some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.06))
                Capsule().fill(isOn ? Theme.brand : Color(hex: 0x5A626E)).frame(width: max(10, proxy.size.width * min(max(share, 0), 1)))
            }
        }
        .frame(height: 10)
        .accessibilityHidden(true)
    }
}

/// Which bike the rider's is: the catalogue, or the Garage when there is none yet.
@MainActor
enum PartySetUp {
    static func open(_ model: AppModel, _ router: MainRouter?) {
        if let bike = model.garage.selected {
            model.fuel.sheet = .picker(bikeId: bike.id, fromPrompt: false)
        } else {
            router?.open(.garage)
        }
    }
}

private struct PartyRefuelRow: View {
    let refuel: PartyModel.Refuel
    let left: Text
    let isLongTrip: Bool

    var body: some View {
        HStack(spacing: 13) {
            Text(verbatim: "\(refuel.id + 1)").homeFont(15, .heavy, limit: 1.2).foregroundStyle(Theme.brand)
                .frame(width: 34, height: 34).background(Theme.brand.opacity(0.17), in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: refuel.name).homeFont(16, .bold).foregroundStyle(Theme.text)
                (when + Text(verbatim: " \u{00B7} ") + left).homeFont(13.5).foregroundStyle(HomeStyle.muted)
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            if !refuel.isNew {
                Image(systemName: "checkmark").font(.system(size: 14, weight: .heavy)).foregroundStyle(HomeStyle.dim)
                    .accessibilityLabel(Text("Already in the route"))
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(minHeight: 66)
        .accessibilityElement(children: .combine)
    }

    private var when: Text {
        let hour = Text(verbatim: PlanText.clock(refuel.at))
        return isLongTrip ? Text("Day \(refuel.day + 1)") + Text(verbatim: ", ") + hour : hour
    }
}

// MARK: - Nobody yet

private struct PartyEmpty: View {
    let add: (PartyAddTab) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Refuel all together").homeFont(27, .heavy, limit: 1.35).tracking(-0.8).foregroundStyle(Theme.text).accessibilityAddTraits(.isHeader)
                Text("Add the bikes going with you. The one with the shortest range decides where everybody stops.")
                    .homeFont(15).foregroundStyle(HomeStyle.muted)
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 2)
            VStack(spacing: 8) {
                way("qrcode.viewfinder", Text("Scan their card"), Text("They open it under My card"), .scan)
                way("list.bullet", Text("Add it by hand"), Text("Choose the model, or say how far it goes"), .byHand)
                way("qrcode", Text("Show my card"), Text("For the others to add your bike"), .mine)
            }
        }
    }

    private func way(_ symbol: String, _ title: Text, _ detail: Text, _ tab: PartyAddTab) -> some View {
        Button { add(tab) } label: {
            HomeRow(tone: .plain, symbol: symbol, title: title, detail: detail) {
                Image(systemName: "chevron.right").font(.system(size: 14, weight: .bold)).foregroundStyle(HomeStyle.dim).accessibilityHidden(true)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(HomePressStyle())
        .accessibilityElement(children: .combine)
    }
}
