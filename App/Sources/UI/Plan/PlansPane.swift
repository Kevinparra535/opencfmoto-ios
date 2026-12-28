// SPDX-License-Identifier: AGPL-3.0-or-later
// «Viajes · Por hacer» (design «ViajesPorHacer»): the plans in order — the ones left unfinished, the next by date,
// the rest — and «Nueva ruta». Swiping a plan duplicates or deletes it; what was deleted can come back.

import SwiftUI
import OpenCfMotoCore
import OpenCfMotoAppModel

struct PlansPane: View {
    @Environment(AppModel.self) private var model
    @Environment(\.mainRouter) private var router

    var body: some View {
        let plans = model.plans
        List {
            if plans.routes.isEmpty {
                empty.plansRow()
            } else {
                ForEach(plans.routes) { p in
                    Group {
                        if p.isDraft { PlanDraftRow(plan: p) { router?.open(.planEditor(p.id)) } }
                        else { PlanCard(plan: p) { router?.open(.plan(p.id)) } }
                    }
                    .plansRow()
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        Button(role: .destructive) { plans.delete(p.id) } label: { Label("Delete", systemImage: "trash") }
                            .tint(Theme.error)
                        Button { plans.duplicate(p.id) } label: { Label("Duplicate", systemImage: "plus.square.on.square") }
                            .tint(HomeStyle.tileHigh)
                        if !p.isDraft {
                            Button { router?.show(.planShare, of: p.id) } label: { Label("Share", systemImage: "square.and.arrow.up") }
                                .tint(Color(hex: 0x3A4048))
                        }
                    }
                    .contextMenu {
                        if !p.isDraft {
                            Button { router?.show(.planShare, of: p.id) } label: { Label("Share", systemImage: "square.and.arrow.up") }
                        }
                        Button { plans.duplicate(p.id) } label: { Label("Duplicate", systemImage: "plus.square.on.square") }
                        Button(role: .destructive) { plans.delete(p.id) } label: { Label("Delete", systemImage: "trash") }
                    }
                }
                Text("Swipe a route to share, duplicate or delete it.")
                    .homeFont(13.5)
                    .foregroundStyle(HomeStyle.dim)
                    .padding(.horizontal, 2)
                    .plansRow()
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .scrollIndicators(.hidden)
        .environment(\.defaultMinListRowHeight, 10)
        .animation(.snappy(duration: 0.3), value: plans.routes.map(\.id))
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 8) {
                if let gone = plans.deleted {
                    PlanToast(text: Text("\(gone.title ?? String(localized: "Route")) deleted")) { plans.undoDelete() }
                        .task(id: gone.id) {
                            try? await Task.sleep(for: .seconds(7))
                            if !Task.isCancelled { plans.forgetDeleted() }
                        }
                }
                HomePrimaryButton(symbol: "plus", title: Text("New route")) { router?.homeSheet = .newPlan }
            }
            .padding(.horizontal, HomeStyle.side)
            .padding(.top, 14)
            .background {
                LinearGradient(colors: [.black.opacity(0), .black], startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.35)).ignoresSafeArea()
            }
            .animation(.snappy(duration: 0.3), value: plans.deleted?.id)
        }
        .onAppear { plans.refresh() }
        .onDisappear { plans.forgetDeleted() }
    }

    private var empty: some View {
        VStack(alignment: .leading, spacing: 10) {
            Image(systemName: "point.topleft.down.to.point.bottomright.curvepath").font(.system(size: 30, weight: .bold)).foregroundStyle(Theme.brand)
                .accessibilityHidden(true)
            Text("Your next ride starts here").homeFont(21, .heavy).foregroundStyle(Theme.text)
            Text("Choose the stops, see what time you get to each one and whether the fuel is enough. On the day, set off with one tap.")
                .homeFont(15).foregroundStyle(HomeStyle.muted)
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .homeTile(26)
    }
}

private extension View {
    func plansRow() -> some View {
        listRowInsets(EdgeInsets(top: 4, leading: HomeStyle.side, bottom: 4, trailing: HomeStyle.side))
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
    }
}

/// Left unfinished: go on.
private struct PlanDraftRow: View {
    let plan: PlannedRoute
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(spacing: 13) {
                Image(systemName: "pencil").font(.system(size: 16, weight: .bold)).foregroundStyle(Theme.brand)
                    .frame(width: 38, height: 38).background(Theme.brand.opacity(0.17), in: Circle()).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    (plan.title.map { Text(verbatim: $0) } ?? Text("New route")).homeFont(16.5, .bold).foregroundStyle(Theme.text)
                    Text("Unfinished · \(PlanText.stops(plan.stops.count))").homeFont(13.5).foregroundStyle(HomeStyle.muted)
                }
                .lineLimit(2)
                Spacer(minLength: 0)
                Text("Go on").homeFont(14.5, .bold, limit: 1.4).foregroundStyle(Theme.brand).padding(.horizontal, 15).frame(minHeight: 44)
                    .background(Theme.brand.opacity(0.16), in: RoundedRectangle(cornerRadius: 15, style: .continuous))
            }
            .padding(.leading, 12)
            .padding(.trailing, 11)
            .frame(minHeight: 68)
            .homeTile(20, fill: Color(hex: 0x17130A), line: Theme.brand.opacity(0.35))
        }
        .buttonStyle(HomePressStyle())
        .accessibilityElement(children: .combine)
    }
}

private struct PlanCard: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    let plan: PlannedRoute
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(spacing: 14) {
                if !typeSize.isAccessibilitySize { PlanThumb(plan: plan) }
                VStack(alignment: .leading, spacing: 4) {
                    (plan.title.map { Text(verbatim: $0) } ?? Text("New route")).homeFont(17, .bold).foregroundStyle(Theme.text).lineLimit(2)
                    figures.homeFont(14).foregroundStyle(HomeStyle.muted).lineLimit(2)
                    chips.padding(.top, 5)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.system(size: 14, weight: .bold)).foregroundStyle(HomeStyle.soft).accessibilityHidden(true)
            }
            .padding(.leading, 11)
            .padding(.trailing, 16)
            .padding(.vertical, 11)
            .frame(minHeight: 110)
            .homeTile(24)
        }
        .buttonStyle(HomePressStyle())
        .accessibilityElement(children: .combine)
    }

    /// «4 paradas · 340 km · 6 h 07».
    private var figures: Text {
        guard let o = plan.outline else { return PlanText.stops(plan.stops.count) }
        let km = (o.isEstimate ? "~" : "") + HomeText.distance(o.distanceM, model.fuel.units)
        return Text("\(PlanText.stops(plan.stops.count)) · \(km) · \(DeckFormat.duration(Int(o.durationSec)))")
    }

    private var chips: some View {
        HStack(spacing: 6) {
            if plan.isUnderWay, model.plans.ridingID != plan.id {
                chip(Text("Day \(plan.nextDay + 1) is next"), Theme.brand)
            } else if plan.days.count > 1 {
                chip(Text("\(plan.days.count) days"), nil)
            }
            if model.plans.ridingID == plan.id {
                chip(Text("On its way"), HomeStyle.mint)
            } else if let date = model.plans.upcoming(plan) {
                chip(PlanText.day(date.timeIntervalSince1970), Calendar.current.isDateInToday(date) ? Theme.brand : nil)
            } else if !plan.isUnderWay {
                chip(plan.timesRidden > 0 ? done : Text("No date"), nil)
            }
        }
    }

    private var done: Text { plan.timesRidden == 1 ? Text("Done once") : Text("Done \(plan.timesRidden) times") }

    private func chip(_ text: Text, _ tint: Color?) -> some View {
        text.homeFont(12.5, .bold, limit: 1.4)
            .foregroundStyle(tint ?? HomeStyle.soft)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .padding(.horizontal, 9)
            .frame(minHeight: 25)
            .background(tint?.opacity(0.17) ?? HomeStyle.tileHigh, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}
