// SPDX-License-Identifier: AGPL-3.0-or-later
// «Varios días» (design «RutaDias», docs/spec/rutas.md): how long the rider wants to be on the road each day, what each
// day has, and where they sleep in between. The app finds the towns; any of them can change.

import SwiftUI
import OpenCfMotoCore
import OpenCfMotoAppModel

struct PlanDaysScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.mainRouter) private var router
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    let plan: PlanModel

    var body: some View {
        PlanPage(share: 0.38) {
            PlanMap(plan: plan, marksDay: true)
        } header: {
            PlanHeader(title: plan.plan.title.map { Text(verbatim: $0) } ?? Text("Several days"), subtitle: summary, back: { dismiss() }) {
                HomeHeaderButton(tint: Theme.text) { router?.open(.planRoad(plan.id)) } content: {
                    if typeSize.isAccessibilitySize {
                        Image(systemName: "slider.horizontal.3").accessibilityLabel(Text("How to go"))
                    } else {
                        Label { Text("How to go") } icon: { Image(systemName: "slider.horizontal.3") }
                    }
                }
            }
        } content: {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    hours
                    state
                    ForEach(Array(plan.days.enumerated()), id: \.offset) { i, day in
                        PlanDayCard(plan: plan, index: i, day: day) {
                            withAnimation(.snappy(duration: 0.25)) { plan.focus(day: i) }
                        }
                        if i < plan.days.count - 1, let night = plan.end(ofDay: i) { sleeps(night) }
                    }
                    if plan.days.count > 1, plan.daySkies.count < plan.days.count - plan.plan.nextDay {
                        Text("The weather of each day appears about a week before.")
                            .homeFont(13.5).foregroundStyle(HomeStyle.muted).padding(.horizontal, 2)
                    } else if !plan.daySkies.isEmpty {
                        HomeSkyCredit()
                    }
                }
                .padding(.horizontal, HomeStyle.side)
                .padding(.bottom, 12)
                .animation(.snappy(duration: 0.3), value: plan.days.count)
            }
            .scrollIndicators(.hidden)
        } dock: {
            if plan.isDraft || plan.hasChanges {
                HomePrimaryButton(symbol: "checkmark", title: Text("Save route")) {
                    plan.save()
                    plan.forgetUndo()
                    dismiss()
                }
                .disabled(plan.nights == .looking)
            } else {
                HomePrimaryButton(symbol: "checkmark", title: Text("Done")) { dismiss() }
            }
        }
        .planSwipeBack()
        .planOnScreen(plan, sky: true)
        .sensoryFeedback(.selection, trigger: plan.focusDay)
        .task {
            // Opened to share it out: nobody has to ask for it twice. The road comes first.
            for _ in 0 ..< 40 where plan.timeline?.isEstimate != false { try? await Task.sleep(for: .milliseconds(250)) }
            if !Task.isCancelled, plan.asksForDays, plan.nights == .idle { plan.splitDays() }
        }
    }

    /// «3 días · 554 km · 6 paradas».
    private var summary: Text? {
        guard let t = plan.timeline else { return nil }
        let days = t.days.count == 1 ? Text("1 day") : Text("\(t.days.count) days")
        return Text("\(days) · \(HomeText.distance(t.distanceM, model.fuel.units)) · \(PlanText.stops(plan.plan.stops.count))")
    }

    // MARK: Hours a day

    private var hours: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
        return layout {
            VStack(alignment: .leading, spacing: 2) {
                Text("Riding per day").homeFont(16, .bold).foregroundStyle(Theme.text)
                Text("Splits the route for you").homeFont(13.5).foregroundStyle(HomeStyle.muted)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 6) {
                step("minus", Text("Fewer hours"), by: -0.5)
                Text("up to \(PlanText.stay(Int(plan.plan.hoursADay * 60)))")
                    .homeFont(18, .heavy, limit: 1.3).foregroundStyle(Theme.text).lineLimit(1).minimumScaleFactor(0.7)
                    .contentTransition(.numericText()).frame(minWidth: 92)
                step("plus", Text("More hours"), by: 0.5)
            }
        }
        .padding(.leading, 16)
        .padding(.trailing, typeSize.isAccessibilitySize ? 16 : 8)
        .padding(.vertical, 8)
        .homeTile(22)
    }

    private func step(_ symbol: String, _ label: Text, by h: Double) -> some View {
        let next = PlannedRoute.clampDayHours(plan.plan.hoursADay + h)
        return Button {
            withAnimation(.snappy(duration: 0.2)) { plan.setDayHours(next) }
        } label: {
            Image(systemName: symbol).font(.system(size: 18, weight: .bold)).foregroundStyle(Theme.text)
                .frame(width: 46, height: 46).homeTile(15, fill: HomeStyle.tileHigh)
        }
        .buttonStyle(HomePressStyle())
        .disabled(next == plan.plan.hoursADay)
        .accessibilityLabel(label)
    }

    // MARK: Looking for nights

    @ViewBuilder
    private var state: some View {
        switch plan.nights {
        case .looking:
            HomeRow(tone: .amber, symbol: "bed.double.fill", title: Text("Looking for where to sleep…"), detail: Text("Towns by the road, near where each day ends"), busy: true) { EmptyView() }
        case .failed:
            HomeRow(tone: .coral, symbol: "wifi.slash", title: Text("I could not look for places to sleep"), detail: Text("It needs internet")) {
                HomeRowButton(title: Text("Retry")) { plan.splitDays() }
            }
        case let .nowhere(day):
            HomeRow(tone: .amber, symbol: "bed.double.fill", title: Text("I found no town where day \(day + 1) should end"), detail: Text("Choose the place yourself")) {
                HomeRowButton(title: Text("Choose")) { router?.show(.planPlace, of: plan.id, night: .new) }
            }
        case .idle:
            if plan.days.count == 1, let d = plan.days.first, plan.timeline?.isEstimate == false {
                if plan.isTooLong(d) || plan.asksForDays {
                    HomeRow(tone: .amber, symbol: "bed.double.fill", title: Text("It is a lot for one day"), detail: Text("Split it and sleep on the way")) {
                        HomeRowButton(title: Text("Split")) { plan.splitDays() }
                    }
                } else {
                    HomeRow(tone: .plain, symbol: "bed.double.fill", title: Text("It fits in one day"), detail: Text("You can still sleep on the way")) {
                        HomeRowButton(title: Text("Add a night")) { router?.show(.planPlace, of: plan.id, night: .new) }
                    }
                }
            } else if let long = plan.days.indices.first(where: { $0 >= plan.plan.nextDay && plan.isTooLong(plan.days[$0]) }), plan.timeline?.isEstimate == false {
                HomeRow(tone: .amber, symbol: "bed.double.fill", title: Text("Day \(long + 1) is long"), detail: Text("Split it and sleep on the way")) {
                    HomeRowButton(title: Text("Split")) { plan.splitDays() }
                }
            }
        }
    }

    // MARK: A night

    private func sleeps(_ night: PlannedStop) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "bed.double.fill").font(.system(size: 14, weight: .bold)).foregroundStyle(HomeStyle.soft).accessibilityHidden(true)
            Text("You sleep in \(night.place.name)").homeFont(15, .bold).foregroundStyle(HomeStyle.soft).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Button {
                router?.show(.planNight, of: plan.id, night: .instead(night.id))
            } label: {
                Text("Change").homeFont(14.5, .bold, limit: 1.4).foregroundStyle(Theme.brand).frame(minWidth: 60, minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(HomePressStyle())
            .accessibilityLabel(Text("Change where you sleep: \(night.place.name)"))
        }
        .padding(.leading, 18)
        .padding(.trailing, 6)
        .padding(.vertical, -6)
    }
}

/// One day: what it is on the road, against the hours the rider wants.
private struct PlanDayCard: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    let plan: PlanModel
    let index: Int
    let day: PlanTimeline.Day
    let open: () -> Void

    var body: some View {
        let isOn = index == plan.focusDay && plan.days.count > 1, isLong = plan.isTooLong(day), isDone = index < plan.plan.daysDone
        let rough = plan.timeline?.isEstimate == true ? "~" : ""
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(alignment: .top, spacing: 14))
        Button(action: open) {
            layout {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 5) {
                        Text("Day \(index + 1)").homeFont(16.5, .heavy).foregroundStyle(isOn ? Theme.brand : Theme.text)
                        if isDone { Image(systemName: "checkmark").font(.system(size: 11, weight: .heavy)).foregroundStyle(HomeStyle.mint).accessibilityLabel(Text("Done")) }
                    }
                    Text(verbatim: PlanText.weekday(day.departAt)).homeFont(13.5).foregroundStyle(HomeStyle.muted)
                }
                .frame(minWidth: 54, alignment: .leading)
                VStack(alignment: .leading, spacing: 8) {
                    line {
                        Text(verbatim: "\(rough)\(HomeText.distance(day.distanceM, model.fuel.units)) · \(DeckFormat.duration(Int(day.ridingSec)))")
                            .homeFont(15.5, .bold).foregroundStyle(Theme.text)
                    } end: {
                        Text(verbatim: "\(PlanText.clock(day.departAt)) – \(PlanText.clock(day.arriveAt))")
                    }
                    bar(isOn: isOn, isLong: isLong)
                    line {
                        fuel.homeFont(13.5).foregroundStyle(HomeStyle.muted)
                    } end: {
                        if let sky = plan.daySkies[index] { weather(sky) }
                    }
                    if isLong { warns("clock.fill", Text("\(DeckFormat.duration(Int(day.ridingSec))): more than you asked for"), Theme.brand) }
                    if day.endsDark { warns("moon.fill", Text("You arrive at \(PlanText.clock(day.arriveAt)), already dark. Leave earlier or ride less."), Theme.brand) }
                }
            }
            .multilineTextAlignment(.leading)
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .homeTile(22, line: isOn || isLong ? Theme.brand.opacity(isOn ? 0.7 : 0.35) : HomeStyle.line, lineWidth: isOn ? 1.5 : 1)
            .opacity(isDone && !isOn ? 0.6 : 1)
        }
        .buttonStyle(HomePressStyle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private func line(@ViewBuilder start: () -> some View, @ViewBuilder end: () -> some View) -> some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 8))
        return layout {
            start()
            if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
            end().homeFont(13.5).foregroundStyle(HomeStyle.muted)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.75)
    }

    private func bar(isOn: Bool, isLong: Bool) -> some View {
        GeometryReader { proxy in
            let share = min(1, max(0.03, day.ridingSec / (plan.plan.hoursADay * 3600)))
            ZStack(alignment: .leading) {
                Capsule().fill(HomeStyle.tileHigh)
                Capsule().fill(isOn ? Theme.brand : Color(hex: 0x8F7338)).frame(width: proxy.size.width * share)
            }
        }
        .frame(height: 6)
        .accessibilityHidden(true)
    }

    private var fuel: Text {
        switch day.refuels {
        case 0: return Text("No fuel stops")
        case 1: return Text("1 fuel stop")
        default: return Text("\(day.refuels) fuel stops")
        }
    }

    private func weather(_ sky: PlanModel.DaySky) -> some View {
        HStack(spacing: 5) {
            if sky.rain != nil {
                Image(systemName: "cloud.rain.fill").font(.system(size: 12, weight: .bold)).foregroundStyle(HomeStyle.rain).accessibilityLabel(Text("Rain"))
            }
            Text(verbatim: "\(degrees(sky.minC)) – \(degrees(sky.maxC))")
        }
    }

    private func degrees(_ c: Double) -> String { DashEcoFormat.temperature(c, imperial: model.fuel.units == .imperial) }

    private func warns(_ symbol: String, _ text: Text, _ tint: Color) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 7) {
            Image(systemName: symbol).font(.system(size: 11, weight: .bold)).accessibilityHidden(true)
            text.homeFont(13.5, .bold).fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(tint)
    }
}

/// The days of a trip on its page: the one shown below.
struct PlanDayChips: View {
    let plan: PlanModel

    var body: some View {
        if plan.days.count > 1 {
            ScrollView(.horizontal) {
                HStack(spacing: 7) {
                    ForEach(Array(plan.days.enumerated()), id: \.offset) { i, day in
                        let isOn = i == plan.focusDay
                        Button {
                            withAnimation(.snappy(duration: 0.25)) { plan.focus(day: i) }
                        } label: {
                            HStack(spacing: 6) {
                                if i < plan.plan.daysDone { Image(systemName: "checkmark").font(.system(size: 11, weight: .heavy)).foregroundStyle(HomeStyle.mint) }
                                Text("Day \(i + 1)").homeFont(15, .bold, limit: 1.4)
                                Text(verbatim: PlanText.weekday(day.departAt)).homeFont(13.5, limit: 1.4).foregroundStyle(HomeStyle.muted)
                            }
                            .foregroundStyle(isOn ? Theme.brand : Theme.text)
                            .padding(.horizontal, 15)
                            .frame(minHeight: 46)
                            .homeTile(16, fill: isOn ? Color(hex: 0x17130A) : HomeStyle.tile, line: isOn ? Theme.brand : HomeStyle.line, lineWidth: isOn ? 1.5 : 1)
                        }
                        .buttonStyle(HomePressStyle())
                        .accessibilityElement(children: .combine)
                        .accessibilityAddTraits(isOn ? .isSelected : [])
                    }
                }
            }
            .scrollIndicators(.hidden)
            .scrollClipDisabled()
            .sensoryFeedback(.selection, trigger: plan.focusDay)
        }
    }
}

// MARK: - Another place to sleep

struct PlanNightSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.mainRouter) private var router
    let plan: PlanModel
    let night: UUID
    @State private var places: [PlanNightPlace]?

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HomeSheetTitle(Text("Where do you sleep?")).padding(.bottom, 6)
            if let places {
                if places.isEmpty {
                    Text("The map knows no other place to sleep near there.").homeFont(15).foregroundStyle(HomeStyle.muted)
                }
                ForEach(places.prefix(6)) { row($0) }
            } else {
                HStack(spacing: 10) {
                    ProgressView().tint(Theme.brand)
                    Text("Looking for where to sleep…").homeFont(15).foregroundStyle(HomeStyle.muted)
                }
                .frame(minHeight: 60)
            }
            HStack(spacing: 8) {
                PlanTileButton(symbol: "magnifyingglass", title: Text("Search")) {
                    router?.afterSheet = { [router] in router?.show(.planPlace, of: plan.id, night: .instead(night)) }
                    router?.homeSheet = nil
                }
                PlanTileButton(symbol: "trash", title: Text("Do not sleep there"), tint: HomeStyle.coral) {
                    plan.dropNight(night)
                    router?.homeSheet = nil
                }
            }
            .padding(.top, 6)
            Text("The places come from OpenStreetMap. Call before you go: the app does not know if they have a room.")
                .homeFont(13).foregroundStyle(HomeStyle.muted).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 2)
        }
        .task { places = await plan.choices(for: night) }
    }

    private var now: Place? { plan.plan.stops.first { $0.id == night }?.place }

    private func row(_ p: PlanNightPlace) -> some View {
        let isOn = now.map { $0.isSameLocation(as: p.place) } ?? false
        return Button {
            plan.sleep(at: p.place, instead: night)
            router?.homeSheet = nil
        } label: {
            HStack(spacing: 13) {
                PlanDisc(symbol: p.isTown ? "building.2.fill" : "bed.double.fill", tint: isOn ? Theme.brand : HomeStyle.soft)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: p.place.name).homeFont(16.5, .bold).foregroundStyle(Theme.text)
                    detail(p).homeFont(13.5).foregroundStyle(HomeStyle.muted)
                }
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                if isOn { Image(systemName: "checkmark").font(.system(size: 14, weight: .heavy)).foregroundStyle(Theme.brand).accessibilityHidden(true) }
            }
            .multilineTextAlignment(.leading)
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .frame(minHeight: 62)
            .homeTile(20, line: isOn ? Theme.brand.opacity(0.7) : HomeStyle.line, lineWidth: isOn ? 1.5 : 1)
        }
        .buttonStyle(HomePressStyle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    /// «A 3 h 40 ese día · 12 sitios para dormir».
    private func detail(_ p: PlanNightPlace) -> Text {
        let riding = DeckFormat.duration(Int(max(0, p.ridingSec)))
        if !p.isTown { return Text("\(riding) of riding that day") }
        switch p.lodgings {
        case 0: return Text("\(riding) of riding that day")
        case 1: return Text("\(riding) of riding that day · 1 place to sleep")
        default: return Text("\(riding) of riding that day · \(p.lodgings) places to sleep")
        }
    }
}
