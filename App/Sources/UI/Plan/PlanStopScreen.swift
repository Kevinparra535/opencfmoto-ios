// SPDX-License-Identifier: AGPL-3.0-or-later
// One stop of a plan (design «RutaParada»): what it is for, how long, and a note. Every change is kept as it is made;
// «Listo» only goes back.

import SwiftUI
import OpenCfMotoCore
import OpenCfMotoAppModel

struct PlanStopScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    let plan: PlanModel
    let stopID: UUID
    @State private var note = ""
    @State private var isNaming = false
    @State private var name = ""
    @FocusState private var writes: Bool

    var body: some View {
        // Gone while its page closes, after removing it.
        if let i = plan.plan.stops.firstIndex(where: { $0.id == stopID }) { page(i, plan.plan.stops[i]) } else { Color.black.ignoresSafeArea() }
    }

    private func page(_ i: Int, _ stop: PlannedStop) -> some View {
        PlanPage(share: 0.26) {
            PlanMap(plan: plan, focus: stopID, isInteractive: false)
        } header: {
            PlanHeader(title: Text(verbatim: stop.place.name), subtitle: where_(i), onTitle: { name = stop.place.name; isNaming = true },
                       back: { dismiss() }) {
                HomeHeaderButton(tint: HomeStyle.coral) {
                    plan.remove(stopID)
                    dismiss()
                } content: {
                    Image(systemName: "trash").accessibilityLabel(Text("Remove this stop"))
                }
            }
        } content: {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if model.stories.story(of: stop.place) != nil { PlaceCard(place: stop.place, lines: 2) }
                    kinds(stop)
                    if plan.plan.roundTrip || i < plan.plan.stops.count - 1 {
                        if stop.kind == .sleep { leaves(i, stop) } else { stay(i, stop) }
                    }
                    noteField(stop)
                }
                .padding(.horizontal, HomeStyle.side)
                .padding(.vertical, 8)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.interactively)
        } dock: {
            HomePrimaryButton(symbol: "checkmark", title: Text("Done")) {
                writes = false
                dismiss()
            }
        }
        .planSwipeBack()
        .planOnScreen(plan)
        .onAppear {
            note = stop.note
            model.stories.open(stop.place)
        }
        .onChange(of: note) { _, text in plan.setNote(text, of: stopID) }
        .alert(Text("Name of the stop"), isPresented: $isNaming) {
            TextField(text: $name) { Text("Name of the stop") }
            Button("Save") { plan.rename(stopID, name) }
            Button("Cancel", role: .cancel) {}
        }
    }

    /// «Parada 3 · a 143 km de la salida».
    private func where_(_ i: Int) -> Text {
        guard let t = plan.timeline?.stops, t.indices.contains(i) else { return Text("Stop \(i + 1)") }
        let far = HomeText.distance(t[i].alongM, model.fuel.units)
        return plan.plan.start == .home ? Text("Stop \(i + 1) · \(far) from home") : Text("Stop \(i + 1) · \(far) from the start")
    }

    private func kinds(_ stop: PlannedStop) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HomeCaption(Text("What you do here"))
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: typeSize.isAccessibilitySize ? 2 : 3), spacing: 8) {
                ForEach(PlanStopKind.allCases, id: \.self) { kind in
                    let isOn = kind == stop.kind
                    Button {
                        plan.setKind(kind, of: stopID)
                    } label: {
                        VStack(spacing: 7) {
                            Image(systemName: PlanText.symbol(kind)).font(.system(size: 19, weight: .bold)).frame(height: 22).accessibilityHidden(true)
                            PlanText.kind(kind).homeFont(13.5, .bold, limit: 1.4).lineLimit(2).minimumScaleFactor(0.7)
                        }
                        .foregroundStyle(isOn ? Theme.brand : Theme.text)
                        .frame(maxWidth: .infinity, minHeight: 72)
                        .homeTile(18, fill: isOn ? Color(hex: 0x17130A) : HomeStyle.tile, line: isOn ? Theme.brand : HomeStyle.line, lineWidth: isOn ? 1.5 : 1)
                    }
                    .buttonStyle(HomePressStyle())
                    .accessibilityAddTraits(isOn ? .isSelected : [])
                }
            }
        }
    }

    private func stay(_ i: Int, _ stop: PlannedStop) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HomeCaption(Text("How long you stay"))
            HStack(spacing: 8) {
                step("minus", Text("Less time"), up: false, stop)
                VStack(spacing: 2) {
                    Text(verbatim: PlanText.stay(stop.stayMin))
                        .homeFont(27, .heavy, limit: 1.4).tracking(-0.6).foregroundStyle(Theme.text).contentTransition(.numericText())
                    if let t = plan.timeline?.stops, t.indices.contains(i) {
                        Text("Arrive \(PlanText.clock(t[i].arriveAt)) · leave \(PlanText.clock(t[i].leaveAt))")
                            .homeFont(13.5, limit: 1.4).foregroundStyle(HomeStyle.muted)
                    }
                }
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .combine)
                step("plus", Text("More time"), up: true, stop)
            }
            .padding(7)
            .homeTile(22)
        }
    }

    /// A night: what counts is when the next day leaves.
    private func leaves(_ i: Int, _ stop: PlannedStop) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HomeCaption(Text("When you leave"))
            HStack(spacing: 8) {
                step("minus", Text("Leave earlier")) { plan.setLeave(stop.leavesAtMin - 30, of: stopID) }
                VStack(spacing: 2) {
                    Text(verbatim: PlanText.clock(minutes: stop.leavesAtMin))
                        .homeFont(27, .heavy, limit: 1.4).tracking(-0.6).foregroundStyle(Theme.text).contentTransition(.numericText())
                    if let t = plan.timeline?.stops, t.indices.contains(i) {
                        Text("Arrive \(PlanText.clock(t[i].arriveAt)) · leave on \(PlanText.weekday(t[i].leaveAt, wide: true).localizedLowercase)")
                            .homeFont(13.5, limit: 1.4).foregroundStyle(HomeStyle.muted)
                    }
                }
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .combine)
                step("plus", Text("Leave later")) { plan.setLeave(stop.leavesAtMin + 30, of: stopID) }
            }
            .padding(7)
            .homeTile(22)
        }
    }

    private func step(_ symbol: String, _ label: Text, up: Bool, _ stop: PlannedStop) -> some View {
        step(symbol, label) { plan.setStay(PlannedStop.step(stop.stayMin, up: up), of: stopID) }
    }

    private func step(_ symbol: String, _ label: Text, action: @escaping () -> Void) -> some View {
        Button {
            withAnimation(.snappy(duration: 0.2)) { action() }
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(Theme.text)
                .frame(width: 64, height: 64)
                .homeTile(17, fill: HomeStyle.tileHigh)
        }
        .buttonStyle(HomePressStyle())
        .buttonRepeatBehavior(.enabled)
        .accessibilityLabel(label)
    }

    private func noteField(_ stop: PlannedStop) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HomeCaption(Text("Note"))
            TextField(text: $note, prompt: Text("Where to park, what to order…"), axis: .vertical) { Text("Note") }
                .homeFont(16, .semibold, limit: 1.5)
                .foregroundStyle(Theme.text)
                .lineLimit(1 ... 5)
                .focused($writes)
                .padding(.horizontal, 16)
                .padding(.vertical, 13)
                .frame(minHeight: 50)
                .homeTile(18, fill: HomeStyle.field, line: writes ? Theme.brand.opacity(0.6) : HomeStyle.line)
        }
    }
}
