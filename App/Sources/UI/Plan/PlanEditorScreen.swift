// SPDX-License-Identifier: AGPL-3.0-or-later
// The planner (docs/spec/rutas.md, design «RutaPlan»): where it starts, the stops in order with their hours and how
// long each one takes, whether it comes back, the fuel and the best order. The stops move by their handle; every
// change is measured again on the road.
//
// A plan never saved keeps itself as a draft. A saved one changes only with «Guardar ruta»: leaving with changes asks.

import SwiftUI
import OpenCfMotoCore
import OpenCfMotoAppModel

struct PlanEditorScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.mainRouter) private var router
    @Environment(\.dismiss) private var dismiss
    @Environment(\.verticalSizeClass) private var vertical
    @Environment(\.dynamicTypeSize) private var typeSize
    let plan: PlanModel
    @State private var asksLeaving = false
    @State private var isNaming = false
    @State private var name = ""
    @State private var justSaved = false

    var body: some View {
        PlanPage(share: 0.3) {
            PlanMap(plan: plan)
        } header: {
            PlanHeader(title: plan.plan.title.map { Text(verbatim: $0) } ?? Text("New route"),
                       subtitle: Text("\(PlanText.leaving(plan)) · \(PlanText.from(plan.plan))"),
                       onTitle: { name = plan.plan.name; isNaming = true },
                       onSubtitle: { router?.open(.planStart(plan.id)) },
                       back: leave) {
                HomeHeaderButton(tint: Theme.text) { router?.open(.planRoad(plan.id)) } content: {
                    if isTight {
                        Image(systemName: "slider.horizontal.3").accessibilityLabel(Text("How to go"))
                    } else {
                        Label { Text("How to go") } icon: { Image(systemName: "slider.horizontal.3") }
                    }
                }
            }
        } content: {
            VStack(spacing: 0) {
                if !isTight {
                    figures
                        .padding(.horizontal, HomeStyle.side)
                        .padding(.bottom, 6)
                }
                list
            }
        } dock: {
            dock
        }
        .planSwipeBack(!plan.hasChanges)
        .planOnScreen(plan)
        .animation(.snappy(duration: 0.3), value: plan.undo)
        .animation(.snappy(duration: 0.3), value: justSaved)
        .alert(Text("Name of the route"), isPresented: $isNaming) {
            TextField(text: $name, prompt: Text(verbatim: plan.plan.title ?? "")) { Text("Name of the route") }
            Button("Save") { plan.setName(name) }
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog(Text("Save the changes?"), isPresented: $asksLeaving, titleVisibility: .visible) {
            Button("Save route") { plan.save(); dismiss() }
            Button("Leave it as it was", role: .destructive) { plan.discardChanges(); dismiss() }
            Button("Keep editing", role: .cancel) {}
        }
    }

    private func leave() {
        if plan.hasChanges { asksLeaving = true } else { dismiss() }
    }

    // MARK: Figures

    /// Little height, or large text: the figures scroll away with the stops, which need the room.
    private var isTight: Bool { vertical == .compact || typeSize.isAccessibilitySize }

    private var figures: some View {
        PlanFigures {
            PlanArrivalFigure(plan: plan)
            PlanRoadFigure(plan: plan)
            HomeMetric(label: Text("Stops"), value: "\(plan.plan.stops.count)", size: 38) {
                if plan.days.count > 1 { Text("in \(plan.days.count) days") } else if let stay = plan.timeline?.stayMin, stay > 0 { Text("\(PlanText.stay(stay)) stopped") }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: The list

    private var list: some View {
        List {
            if isTight { figures.padding(.bottom, 6).planRow(line: false) }
            startRow.planRow(line: !plan.plan.stops.isEmpty)
            ForEach(Array(plan.plan.stops.enumerated()), id: \.element.id) { i, stop in
                PlanStopRow(plan: plan, index: i, stop: stop) { router?.open(.planStop(plan.id, stop.id)) }
                    .planRow(line: true)
            }
            .onMove { from, to in
                guard let i = from.first else { return }
                plan.move(from: i, to: to > i ? to - 1 : to)
            }
            .deleteDisabled(true)
            if !plan.plan.stops.isEmpty { endRow.planRow(line: false) }
            if plan.maySplit { daysRow.planRow(line: false) }
            notes.planRow(line: false)
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .scrollIndicators(.hidden)
        .environment(\.defaultMinListRowHeight, 10)
        .environment(\.editMode, .constant(.active)) // the handles are always there
        .sensoryFeedback(.impact(weight: .light), trigger: plan.plan.stops.map(\.id))
    }

    /// «Parte la ruta en varios días», or the days it has.
    private var daysRow: some View {
        let asks = plan.asksForDays, n = plan.days.count
        return HomeRow(tone: asks ? .amber : .plain, symbol: "bed.double.fill",
                       title: asks ? Text("It is a lot for one day") : n > 1 ? Text("\(n) days") : Text("Several days"),
                       detail: asks || n == 1 ? Text("Split it and sleep on the way") : Text("Up to \(PlanText.stay(Int(plan.plan.hoursADay * 60))) of riding a day")) {
            HomeRowButton(title: asks ? Text("Split") : Text("See")) { router?.open(.planDays(plan.id)) }
        }
        .padding(.vertical, 6)
    }

    private var startRow: some View {
        Button {
            router?.open(.planStart(plan.id))
        } label: {
            HStack(spacing: 12) {
                PlanDisc(symbol: PlanText.startSymbol(plan.plan))
                PlanText.startName(plan.plan).homeFont(16, .bold).foregroundStyle(Theme.text).lineLimit(1)
                if plan.start == nil {
                    Text("Looking for where you are…").homeFont(13).foregroundStyle(HomeStyle.muted)
                } else {
                    Text(verbatim: PlanText.clock(plan.departAt)).homeFont(14, .bold).foregroundStyle(HomeStyle.muted)
                }
                Spacer(minLength: 0)
            }
            .frame(minHeight: 46)
            .contentShape(Rectangle())
        }
        .buttonStyle(HomePressStyle())
        .accessibilityHint(Text("Changes where it starts and when"))
    }

    private var endRow: some View {
        HStack(spacing: 12) {
            if plan.plan.roundTrip {
                PlanDisc(symbol: PlanText.startSymbol(plan.plan))
                VStack(alignment: .leading, spacing: 1) {
                    PlanText.startName(plan.plan).homeFont(16, .bold).foregroundStyle(Theme.text).lineLimit(1)
                    if let t = plan.timeline, let back = t.returnLeg {
                        Text(verbatim: "\(PlanText.clock(t.arriveAt)) · \(HomeText.distance(back.distanceM, model.fuel.units))")
                            .homeFont(13.5).foregroundStyle(HomeStyle.muted)
                    }
                }
            }
            Spacer(minLength: 0)
            Button {
                plan.setRoundTrip(!plan.plan.roundTrip)
            } label: {
                Group {
                    if plan.plan.roundTrip { Text("Do not come back") }
                    else if plan.plan.start == .home { Label("Come back home", systemImage: "arrow.uturn.backward") }
                    else { Label("Come back to the start", systemImage: "arrow.uturn.backward") }
                }
                .homeFont(14.5, .bold)
                .foregroundStyle(Theme.brand)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(HomePressStyle())
        }
        .frame(minHeight: 48)
    }

    /// What is worth knowing about the plan, one line each.
    @ViewBuilder
    private var notes: some View {
        VStack(alignment: .leading, spacing: 7) {
            if plan.plan.stops.isEmpty {
                Text("Add where you are going. You can add up to \(PlannedRoute.maxStops) stops a day and move them later.")
                    .homeFont(15).foregroundStyle(HomeStyle.muted)
            }
            if let fuel = PlanFuelLine(plan, units: model.fuel.units) {
                note(fuel.isEnough ? "checkmark" : "fuelpump.fill", fuel.text, fuel.isEnough ? HomeStyle.mint : HomeStyle.coral)
                if let under = fuel.goesUnder { note("fuelpump.fill", under, Theme.brand) }
            }
            if let ignored = PlanRoadText.ignored(plan, model.fuel.units) { note("exclamationmark.triangle.fill", ignored, Theme.brand) }
            if plan.timeline?.isEstimate == true, !plan.isMeasuring {
                note("wifi.slash", Text("Without internet: distances and hours are rough"), HomeStyle.muted)
            }
            if plan.droppedPoints > 0 {
                note("info.circle", Text("\(plan.droppedPoints) points of the file did not fit"), HomeStyle.muted)
            }
            if plan.plan.isFull { note("info.circle", Text("That is the most stops a day can have. Mark one as «Sleep» to go on the next day."), HomeStyle.muted) }
        }
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func note(_ symbol: String, _ text: Text, _ tint: Color) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: symbol).font(.system(size: 12, weight: .bold)).foregroundStyle(tint).frame(width: 18).accessibilityHidden(true)
            text.homeFont(13.5).foregroundStyle(tint == HomeStyle.coral ? tint : HomeStyle.muted).fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: Buttons

    private var dock: some View {
        VStack(spacing: 8) {
            if let undo = plan.undo {
                PlanToast(text: said(undo.what)) { plan.undoLast() }
                    .task(id: undo) {
                        try? await Task.sleep(for: .seconds(7))
                        if !Task.isCancelled { plan.forgetUndo() }
                    }
            } else if justSaved {
                PlanToast(text: Text("Saved in My routes"))
                    .task {
                        try? await Task.sleep(for: .seconds(3))
                        justSaved = false
                    }
            }
            if !plan.plan.stops.isEmpty {
                HStack(spacing: 8) {
                    PlanTileButton(symbol: "plus", title: Text("New stop"), isWide: !hasOrder) { router?.show(.planPlace, of: plan.id) }
                        .disabled(plan.plan.isFull)
                        .accessibilityLabel(Text("Add stop"))
                    orderButton
                }
            }
            primary
        }
    }

    private var hasOrder: Bool { plan.order != .none && plan.order != .unknown }

    @ViewBuilder
    private var orderButton: some View {
        switch plan.order {
        case .none, .unknown:
            EmptyView()
        case .checking:
            PlanTileButton(symbol: "arrow.up.arrow.down", title: Text("Looking for the best order…"), tint: HomeStyle.muted, busy: true) {}
                .disabled(true)
        case .best:
            PlanTileButton(symbol: "checkmark", title: Text("It is the best order"), tint: HomeStyle.muted) {}
                .disabled(true)
        case let .better(offer):
            PlanTileButton(symbol: "arrow.up.arrow.down", title: offered(offer), tint: Theme.brand, line: Theme.brand.opacity(0.6),
                           fill: Color(hex: 0x17130A)) { plan.applyBetterOrder() }
        }
    }

    private func offered(_ o: PlanModel.Offer) -> Text {
        if let m = o.savedM, m >= 1_000 { return Text("Best order · saves \(HomeText.distance(m, model.fuel.units))") }
        if let s = o.savedSec { return Text("Best order · saves \(DeckFormat.duration(Int(s)))") }
        return Text("Another order looks shorter")
    }

    private func said(_ what: PlanModel.Undo.What) -> Text {
        switch what {
        case let .removed(name):
            return Text("\(name) removed")
        case let .order(m, s):
            let time = s.map { DeckFormat.duration(Int($0)) }
            if let m, m >= 1_000, let time { return Text("You save \(HomeText.distance(m, model.fuel.units)) and \(time)") }
            if let time { return Text("You save \(time)") }
            return Text("Order changed")
        }
    }

    @ViewBuilder
    private var primary: some View {
        if !plan.plan.isRideable {
            HomePrimaryButton(symbol: "magnifyingglass", title: Text("Choose a place")) { router?.show(.planPlace, of: plan.id) }
        } else if plan.isDraft || plan.hasChanges {
            HomePrimaryButton(symbol: "checkmark", title: Text("Save route")) {
                plan.save()
                plan.forgetUndo()
                justSaved = true
            }
        } else {
            PlanRideButton(plan: plan)
        }
    }
}

private extension View {
    func planRow(line: Bool) -> some View {
        listRowInsets(EdgeInsets(top: 0, leading: HomeStyle.side, bottom: 0, trailing: HomeStyle.side))
            .listRowBackground(Color.clear)
            .listRowSeparator(line ? .visible : .hidden, edges: .bottom)
            .listRowSeparator(.hidden, edges: .top)
            .listRowSeparatorTint(HomeStyle.line)
    }
}

/// One stop: what it is for, when the rider gets there, the way to it and how long they stay.
private struct PlanStopRow: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    let plan: PlanModel
    let index: Int
    let stop: PlannedStop
    let open: () -> Void

    var body: some View {
        if let day = opensDay {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 6) {
                    HomeCaption(Text("Day \(day + 1)"), tint: Theme.brand)
                    if plan.days.indices.contains(day) {
                        HomeCaption(Text(verbatim: "· \(PlanText.weekday(plan.days[day].departAt)) \(PlanText.clock(plan.days[day].departAt))"))
                    }
                }
                .padding(.top, 10)
                row
            }
        } else {
            row
        }
    }

    /// The first stop of a day, in a trip of several.
    private var opensDay: Int? {
        let days = plan.plan.days
        return days.count > 1 ? days.firstIndex { !$0.isEmpty && $0.lowerBound == index } : nil
    }

    private var row: some View {
        HStack(spacing: 12) {
            Button(action: open) {
                HStack(spacing: 12) {
                    PlanDisc(symbol: PlanText.symbol(stop.kind), tint: isDry ? HomeStyle.coral : HomeStyle.soft)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(verbatim: stop.place.name).homeFont(16, .bold).foregroundStyle(Theme.text)
                            .lineLimit(typeSize.isAccessibilitySize ? 2 : 1)
                        HStack(spacing: 6) {
                            if let t { Text(verbatim: "\(PlanText.clock(t.arriveAt)) · \(HomeText.distance(t.leg.distanceM, model.fuel.units))") }
                            if !stop.note.isEmpty { Image(systemName: "note.text").font(.system(size: 11, weight: .bold)).accessibilityLabel(Text("With a note")) }
                        }
                        .homeFont(13.5)
                        .foregroundStyle(HomeStyle.muted)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(HomePressStyle())
            .accessibilityElement(children: .combine)
            .accessibilityHint(Text("Opens the stop"))
            if isEnd {
                Image(systemName: "flag.fill").font(.system(size: 16, weight: .bold)).foregroundStyle(HomeStyle.soft).frame(width: 44)
                    .accessibilityLabel(Text("Arrival"))
            } else if stop.kind == .sleep {
                leaves
            } else {
                stay
            }
        }
        .frame(minHeight: 57)
    }

    private var t: PlanTimeline.Stop? {
        guard let stops = plan.timeline?.stops, stops.indices.contains(index), stops[index].id == stop.id else { return nil }
        return stops[index]
    }

    /// One way: the trip ends here, nobody waits for the rider to leave.
    private var isEnd: Bool { !plan.plan.roundTrip && index == plan.plan.stops.count - 1 }

    /// The fuel does not get here.
    private var isDry: Bool {
        if case let .shortOfStation(i, _) = plan.fuel { return i == index }
        return false
    }

    private static let choices = [5, 10, 15, 20, 30, 45, 60, 90, 120, 180]

    /// A night has an hour to leave.
    private var leaves: some View {
        Menu {
            ForEach(Array(stride(from: 5 * 60, through: 12 * 60, by: 30)), id: \.self) { m in
                Button { plan.setLeave(m, of: stop.id) } label: {
                    if m == stop.leavesAtMin { Label(PlanText.clock(minutes: m), systemImage: "checkmark") } else { Text(verbatim: PlanText.clock(minutes: m)) }
                }
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "sunrise.fill").font(.system(size: 11, weight: .bold)).foregroundStyle(HomeStyle.muted)
                Text(verbatim: PlanText.clock(minutes: stop.leavesAtMin)).homeFont(14, .bold, limit: 1.35).foregroundStyle(Theme.text)
            }
            .lineLimit(1)
            .padding(.horizontal, 10)
            .frame(minWidth: 72, minHeight: 44)
            .homeTile(14, fill: HomeStyle.tileHigh)
        }
        .accessibilityLabel(Text("Hour you leave \(stop.place.name)"))
        .accessibilityValue(Text(verbatim: PlanText.clock(minutes: stop.leavesAtMin)))
    }

    private var stay: some View {
        Menu {
            ForEach(Self.choices, id: \.self) { m in
                Button {
                    plan.setStay(m, of: stop.id)
                } label: {
                    if m == stop.stayMin { Label(PlanText.stay(m), systemImage: "checkmark") } else { Text(verbatim: PlanText.stay(m)) }
                }
            }
        } label: {
            Text(verbatim: PlanText.stay(stop.stayMin))
                .homeFont(14, .bold, limit: 1.35)
                .foregroundStyle(Theme.text)
                .lineLimit(1)
                .padding(.horizontal, 12)
                .frame(minWidth: 72, minHeight: 44)
                .homeTile(14, fill: HomeStyle.tileHigh)
        }
        .accessibilityLabel(Text("Time at \(stop.place.name)"))
        .accessibilityValue(Text(verbatim: PlanText.stay(stop.stayMin)))
    }
}
