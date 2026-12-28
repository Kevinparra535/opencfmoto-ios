// SPDX-License-Identifier: AGPL-3.0-or-later
// «Cómo ir» (docs/spec/rutas.md, design «RutaComo»): the quickest road or the one with more curves, what the road keeps
// off, with what that costs on this trip, and how the rider goes this time. Every change is measured at once, and the
// figures above follow; the button only goes back to the planner, where the plan is saved.

import SwiftUI
import OpenCfMotoCore
import OpenCfMotoAppModel

struct PlanRoadScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.mainRouter) private var router
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let plan: PlanModel

    var body: some View {
        VStack(spacing: 0) {
            PlanHeader(title: Text("How to go"), subtitle: plan.plan.title.map { Text(verbatim: $0) } ?? Text("New route"), back: { dismiss() }) {
                if isBusy { ProgressView().tint(HomeStyle.muted).padding(.trailing, 6).accessibilityLabel(Text("Measuring the road…")) }
            }
            .padding(.horizontal, HomeStyle.side)
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    figures.padding(.top, 12).padding(.bottom, 6)
                    PlanWayPicker(plan: plan)
                    HomeCaption(Text("Avoid")).padding(.leading, 2).padding(.top, 8)
                    grid
                    notes
                    if let reach = plan.reach {
                        HomeCaption(Text("How you go this time")).padding(.leading, 2).padding(.top, 10)
                        load(reach)
                    }
                    if typeSize.isAccessibilitySize { short }
                }
                .padding(.horizontal, HomeStyle.side)
                .padding(.bottom, 12)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollIndicators(.hidden)
            VStack(spacing: 8) {
                // Always in sight, unless the text is so large that it would take the page.
                if !typeSize.isAccessibilitySize { short }
                HomePrimaryButton(symbol: "checkmark", title: Text("Use this route")) { dismiss() }
            }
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
        .onAppear { plan.readsWays(true) }
        .onDisappear { plan.readsWays(false) }
        .animation(reduceMotion ? nil : .snappy(duration: 0.3), value: plan.ways)
        .animation(reduceMotion ? nil : .snappy(duration: 0.3), value: plan.fuel)
        .sensoryFeedback(.selection, trigger: plan.avoids)
        .sensoryFeedback(.selection, trigger: plan.plan.curvy)
        .sensoryFeedback(.selection, trigger: plan.load)
    }

    private var units: MapUnits { model.fuel.units }
    private var isBusy: Bool { plan.isMeasuring || plan.ways.isLoading }

    // MARK: Figures

    private var figures: some View {
        PlanFigures {
            let t = plan.timeline, time = t.map { HomeText.time($0.ridingSec) }
            let road = t.map { HomeFigure(HomeText.distance($0.distanceM, units)) }, about = t?.isEstimate == true ? "~" : ""
            HomeMetric(label: Text("Riding"), value: time?.value ?? "—", unit: time?.unit ?? "", prefix: about,
                       tint: PlanArrivalFigure.tint(t), size: 38) {
                if plan.plan.curvy, let quick = plan.ways.quick { Text("Quick: \(DeckFormat.duration(Int(quick.durationSec)))") }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            HomeMetric(label: Text("Road"), value: road?.value ?? "—", unit: road?.unit ?? "", prefix: about,
                       tint: PlanArrivalFigure.tint(t), size: 38) {
                if plan.plan.curvy, let quick = plan.ways.quick, let curvy = plan.ways.curvy { more(curvy.distanceM - quick.distanceM) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let reach = plan.reach {
                let km = HomeFigure(PlanText.km(reach.km, units))
                HomeMetric(label: Text("Fuel range"), value: km.value, unit: km.unit, tint: Theme.brand, size: 38) {
                    if plan.load != .solo { Text("\(HomeFigure(PlanText.km(reach.soloKm, units)).value) riding alone") }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    /// How much longer than the quick one. nil: the same.
    private func more(_ m: Double) -> Text? {
        guard abs(m) >= 1_000 else { return nil }
        let far = HomeText.distance(abs(m), units)
        return m > 0 ? Text("\(far) more") : Text("\(far) less")
    }

    // MARK: Avoid

    private var grid: some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: typeSize.isAccessibilitySize ? 1 : 2)
        return LazyVGrid(columns: columns, spacing: 8) {
            ForEach(PlanRoadText.order, id: \.self) { kind in
                PlanAvoidTile(kind: kind, note: plan.ways.notes[kind], isBusy: isBusy, isOn: plan.avoids.contains(kind), units: units) {
                    plan.setAvoids(kind, !plan.avoids.contains(kind))
                }
            }
        }
    }

    @ViewBuilder
    private var notes: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let all = plan.ways.extraSec { Text("All together: \(DeckFormat.duration(Int(all))) more").foregroundStyle(HomeStyle.soft) }
            if let ignored = PlanRoadText.ignored(plan, units) { ignored.foregroundStyle(Theme.brand) }
            if plan.timeline?.isEstimate == true, !isBusy { Text("Without internet: distances and hours are rough") }
            Text("The map does not know every unpaved stretch.")
        }
        .homeFont(13.5)
        .foregroundStyle(HomeStyle.muted)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 2)
    }

    // MARK: How the rider goes

    private func load(_ reach: PlanModel.FuelReach) -> some View {
        VStack(spacing: 0) {
            toggle("person.2.fill", Text("With a passenger"), reach.passengerKm, isOn: Binding(get: { plan.load.passenger }, set: { plan.setLoad(passenger: $0) }))
            HomeStyle.line.frame(height: 1).padding(.horizontal, 14)
            toggle("suitcase.fill", Text("With luggage"), reach.luggageKm, isOn: Binding(get: { plan.load.luggage }, set: { plan.setLoad(luggage: $0) }))
        }
        .homeTile(22)
    }

    private func toggle(_ symbol: String, _ title: Text, _ km: Double, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            HStack(spacing: 12) {
                Image(systemName: symbol)
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(isOn.wrappedValue ? Theme.brand : HomeStyle.soft)
                    .frame(width: 38, height: 38)
                    .background((isOn.wrappedValue ? Theme.brand : HomeStyle.soft).opacity(0.17), in: Circle())
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    title.homeFont(16, .bold).foregroundStyle(Theme.text)
                    if km >= 1 { Text("\(PlanText.km(km, units)) less").homeFont(13.5).foregroundStyle(HomeStyle.muted) }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .tint(Theme.brand)
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .frame(minHeight: 66)
    }

    /// The fuel does not last this way: a station goes into the plan from here.
    @ViewBuilder
    private var short: some View {
        if let fuel = PlanFuelLine(plan, units: units), !fuel.isEnough { shortRow(fuel) }
    }

    private func shortRow(_ fuel: PlanFuelLine) -> some View {
        HomeRow(tone: .coral, symbol: "fuelpump.fill", title: fuel.missing.map { Text("Like this you are \($0) short") } ?? fuel.text, detail: fuel.advice) {
            if !plan.plan.isFull {
                HomeRowButton(title: Text("Add")) {
                    model.navigation.searchArea = plan.searchArea
                    model.navigation.searchNearby(PlaceSearch.poiChips[0])
                    router?.show(.planPlace, of: plan.id)
                }
                .accessibilityLabel(Text("Add a station"))
            }
        }
    }
}

// MARK: - The two ways

/// «Rápida 5 h 41 | Divertida 6 h 07».
private struct PlanWayPicker: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let plan: PlanModel

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: 0))
        VStack(alignment: .leading, spacing: 8) {
            layout {
                way(Text("Quick"), plan.ways.quick, isOn: !plan.plan.curvy) { plan.setCurvy(false) }
                way(Text("Twisty"), plan.ways.curvy, isOn: plan.plan.curvy) { plan.setCurvy(true) }
            }
            .padding(4)
            .homeTile(20, fill: HomeStyle.field)
            if plan.ways.isOneRoad {
                Text("Here both take the same road.").homeFont(13.5).foregroundStyle(HomeStyle.muted).padding(.horizontal, 2)
            }
        }
    }

    private func way(_ title: Text, _ way: PlanWay?, isOn: Bool, choose: @escaping () -> Void) -> some View {
        Button(action: choose) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                title.homeFont(15.5, .bold, limit: 1.5).foregroundStyle(isOn ? Theme.text : HomeStyle.muted)
                if let way {
                    Text(verbatim: DeckFormat.duration(Int(way.durationSec))).homeFont(13.5, limit: 1.5).monospacedDigit()
                        .foregroundStyle(isOn ? HomeStyle.soft : HomeStyle.muted)
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background {
                if isOn { Color.clear.homeTile(16, fill: HomeStyle.tileHigh, line: Theme.brand.opacity(0.6), lineWidth: 1.5) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(HomePressStyle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

// MARK: - One thing to keep off

private struct PlanAvoidTile: View {
    let kind: RoadKind
    let note: AvoidNote?
    let isBusy: Bool
    let isOn: Bool
    let units: MapUnits
    let toggle: () -> Void

    var body: some View {
        Button(action: toggle) {
            VStack(alignment: .leading, spacing: 9) {
                HStack {
                    PlanRoadGlyph(kind: kind).foregroundStyle(isOn ? Theme.brand : HomeStyle.soft)
                    Spacer(minLength: 0)
                    Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 23, weight: isOn ? .semibold : .regular))
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(isOn ? Color.black : Color(hex: 0x4A505A), Theme.brand)
                        .accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: 3) {
                    PlanRoadText.name(kind).homeFont(15.5, .bold).foregroundStyle(Theme.text)
                    PlanRoadText.caption(note, kind, isBusy: isBusy, units)
                        .homeFont(13)
                        .foregroundStyle(isLeft ? Theme.brand : HomeStyle.muted)
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            .multilineTextAlignment(.leading)
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, minHeight: 98, maxHeight: .infinity, alignment: .topLeading)
            .homeTile(22, fill: isOn ? Color(hex: 0x17130A) : HomeStyle.tile, line: isOn ? Theme.brand.opacity(0.55) : HomeStyle.line, lineWidth: isOn ? 1.5 : 1)
        }
        .buttonStyle(HomePressStyle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isOn ? [.isToggle, .isSelected] : .isToggle)
    }

    private var isLeft: Bool {
        if case .left? = note { return true }
        return false
    }
}

/// The design's own drawings: two lanes, the barrier, the gravel, the ship.
private struct PlanRoadGlyph: View {
    let kind: RoadKind

    var body: some View {
        switch kind {
        case .motorway: LineGlyph(lines: "M7 3L3.5 21M17 3l3.5 18M12 4v3M12 10.5v3M12 17v3.5", size: 24)
        case .toll: LineGlyph(lines: "M4 20V9h7v11M11 13l9-6M4 20h16M7.5 5v4", dots: [(7.5, 4.5, 1.6)], size: 24)
        case .unpaved:
            LineGlyph(lines: "M8 3L4 21M16 3l4 18", dots: [(11, 6, 1.2), (13.5, 10, 1.5), (10, 13.5, 1.4), (14, 17, 1.7), (9.5, 19.5, 1.2)], size: 24)
        case .ferry: LineGlyph(lines: "M4 13l8-3 8 3-2.5 5h-11zM7 11.5V7h10v4.5M12 7V4M3 21c2 0 2-1 4.5-1s2.5 1 4.5 1 2-1 4.5-1 2.5 1 4.5 1", size: 24)
        }
    }
}

// MARK: - Words

enum PlanRoadText {
    /// As the design has them.
    static let order: [RoadKind] = [.motorway, .toll, .unpaved, .ferry]
    /// A toll is a gate more often than a stretch of road: its metres say nothing.
    private static let gateM = 1_000.0

    /// «9 km», «45 km»: how much road there is of something, never to the decimal; below one, as any distance.
    static func length(_ m: Double, _ units: MapUnits) -> String {
        m >= (units == .imperial ? 1_609.344 : 1_000) ? FuelFormat.distance(m / 1000, units: units) : DeckFormat.distance(m, units)
    }

    /// «Divertida, sin autopistas ni peajes». Empty: the quickest road, whatever it has.
    static func howToGo(_ p: PlannedRoute) -> String {
        let off = order.filter { p.options().avoids.contains($0) }.map { kind -> String in
            switch kind {
            case .motorway: return String(localized: "no motorways")
            case .toll: return String(localized: "no tolls")
            case .unpaved: return String(localized: "nothing unpaved")
            case .ferry: return String(localized: "no ferries")
            }
        }
        let all = (p.curvy ? [String(localized: "twisty road")] : []) + off
        let line = all.joined(separator: ", ")
        return line.prefix(1).localizedUppercase + line.dropFirst()
    }

    static func name(_ kind: RoadKind) -> Text {
        switch kind {
        case .motorway: return Text("Motorways")
        case .toll: return Text("Tolls")
        case .unpaved: return Text("Unpaved")
        case .ferry: return Text("Ferries")
        }
    }

    static func caption(_ note: AvoidNote?, _ kind: RoadKind, isBusy: Bool, _ units: MapUnits) -> Text {
        func far(_ m: Double?) -> String? { m.flatMap { kind == .toll && $0 < gateM ? nil : length($0, units) } }
        switch note {
        case nil:
            return isBusy ? Text("Looking at the road…") : Text("Not known yet")
        case .absent?:
            return Text("None on this route")
        case let .has(m)?:
            return far(m).map { Text("\($0) on this route") } ?? Text("Part of this route")
        case let .takesOff(m)?:
            guard let far = far(m) else { return Text("Off this route") }
            return kind == .unpaved ? Text("Takes off \(far) unpaved") : Text("Takes off \(far)")
        case let .costs(s)?:
            return Text("\(DeckFormat.duration(Int(s))) more")
        case let .left(m)?:
            return far(m).map { Text("\($0) left: no other way") } ?? Text("Still some: no other way")
        }
    }

    /// The road has some of what it was asked to keep off. nil: it kept off everything.
    @MainActor
    static func ignored(_ plan: PlanModel, _ units: MapUnits) -> Text? {
        guard plan.avoidsIgnored else { return nil }
        let left = plan.avoidsLeft
        guard !left.isEmpty else { return Text("Another road could not be looked for now: this one may have some of what you avoid") }
        let list = left.map { kind, amount -> String in
            var far: String?
            if case let .metres(m) = amount, kind != .toll || m >= gateM { far = length(m, units) }
            switch kind {
            case .motorway: return far.map { String(localized: "\($0) of motorway") } ?? String(localized: "motorway")
            case .toll: return far.map { String(localized: "\($0) of toll road") } ?? String(localized: "tolls")
            case .unpaved: return far.map { String(localized: "\($0) unpaved") } ?? String(localized: "unpaved road")
            case .ferry: return String(localized: "a ferry")
            }
        }
        return Text("There is no other way: the route has \(list.formatted(.list(type: .and)))")
    }
}
