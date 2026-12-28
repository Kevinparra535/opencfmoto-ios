// SPDX-License-Identifier: AGPL-3.0-or-later
// «Tocar el mapa»: every touch adds a stop to the plan, in order. The names come later, on each stop.

import SwiftUI
import OpenCfMotoCore
import OpenCfMotoAppModel

struct PlanTouchScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let plan: PlanModel

    var body: some View {
        PlanPage(share: 0.72) {
            PlanMap(plan: plan) { point in
                if !plan.add(Place(name: model.plans.pointOnMap, lat: point.lat, lon: point.lon)) {
                    model.showBanner(String(localized: "That day already has all the stops it can have"))
                }
            }
        } header: {
            PlanHeader(title: Text("Touch the map"), subtitle: Text("Mark where you want to pass"), back: { dismiss() }) { EmptyView() }
        } content: {
            VStack(alignment: .leading, spacing: 10) {
                PlanFigures {
                    HomeMetric(label: Text("Stops"), value: "\(plan.plan.stops.count)", size: 34) {
                        if plan.plan.isFull { Text("no more fit") }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    PlanRoadFigure(plan: plan, size: 34)
                }
                if let last = plan.plan.stops.last {
                    PlanTileButton(symbol: "arrow.uturn.backward", title: Text("Remove the last one")) {
                        plan.remove(last.id)
                        plan.forgetUndo()
                    }
                }
            }
            .padding(.horizontal, HomeStyle.side)
        } dock: {
            HomePrimaryButton(symbol: "checkmark", title: Text("Done")) { dismiss() }
        }
        .planSwipeBack(false) // the map is dragged near the edge
        .planOnScreen(plan)
        .sensoryFeedback(.impact(weight: .medium), trigger: plan.plan.stops.count)
    }
}
