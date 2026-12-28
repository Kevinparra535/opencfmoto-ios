// SPDX-License-Identifier: AGPL-3.0-or-later
// Home on the day of a plan (design «HomeHoy», docs/spec/rutas.md): what time it leaves, when it ends, the way and
// its first stop over the map, and what to know before setting off. ✕ in the header puts it away for today.

import SwiftUI
import OpenCfMotoCore
import OpenCfMotoAppModel

struct HomeTodayHead: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let plan = model.plans.today {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 3) {
                    TimelineView(.everyMinute) { context in
                        leaving(plan, now: context.date.timeIntervalSince1970).homeFont(14.5, .bold).foregroundStyle(Theme.brand)
                    }
                    if let title = plan.plan.title { HomeTitle(title) }
                    if plan.days.count > 1 {
                        Text("Day \(plan.focusDay + 1) of \(plan.days.count)").homeFont(15, .bold).foregroundStyle(HomeStyle.soft)
                    }
                }
                PlanFigures {
                    PlanArrivalFigure(plan: plan, day: plan.oneDay)
                    PlanRoadFigure(plan: plan, showsTime: false, day: plan.oneDay)
                    if let next = plan.focusedStops.first, let stops = plan.timeline?.stops, stops.indices.contains(next.index) {
                        let first = stops[next.index], stop = next.stop
                        let way = HomeFigure(HomeText.distance(first.leg.distanceM, model.fuel.units))
                        HomeMetric(label: Text("First stop"), value: way.value, unit: way.unit, tint: PlanArrivalFigure.tint(plan.timeline), size: 38) {
                            Text(verbatim: stop.place.name).lineLimit(1)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .id(plan.id)
            .planOnScreen(plan, sky: true)
        }
    }

    private func leaving(_ plan: PlanModel, now: TimeInterval) -> Text {
        let at = plan.plan.departAt == nil ? now : plan.nextDepartAt, minutes = Int(((at - now) / 60).rounded())
        if minutes > 0 { return Text("Today · leaves in \(DeckFormat.duration(minutes * 60))") }
        if minutes > -5 { return Text("Today · time to go") }
        return Text("Today · it was for \(PlanText.clock(at))")
    }
}

struct HomeTodayCards: View {
    @Environment(AppModel.self) private var model
    @Environment(\.mainRouter) private var router

    var body: some View {
        if let plan = model.plans.today {
            PlanNotices(plan: plan)
            Button {
                router?.open(.plan(plan.id))
            } label: {
                HStack(spacing: 8) {
                    Text("See the whole route").homeFont(15, .bold).foregroundStyle(Theme.brand)
                    Image(systemName: "chevron.right").font(.system(size: 12, weight: .bold)).foregroundStyle(Theme.brand).accessibilityHidden(true)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(HomePressStyle())
        }
    }
}
