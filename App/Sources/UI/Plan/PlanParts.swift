// SPDX-License-Identifier: AGPL-3.0-or-later
// The pieces «Mis rutas» shares (docs/spec/rutas.md): the page (map on top, what it says below, one amber button),
// its header, the words of a plan and the button that rides it. The look is Home's (HomeStyle).

import SwiftUI
import UIKit
import OpenCfMotoCore
import OpenCfMotoAppModel

// MARK: - Words

enum PlanText {
    static func clock(_ t: TimeInterval) -> String { DashEcoFormat.clock(Date(timeIntervalSince1970: t), timeZone: .current) }

    /// «Hoy 07:00», «Mañana 07:00», «Domingo 07:00», «12 ene 07:00».
    static func day(_ t: TimeInterval, now: Date = Date()) -> Text {
        let date = Date(timeIntervalSince1970: t), hour = clock(t), calendar = Calendar.current
        if calendar.isDate(date, inSameDayAs: now) { return Text("Today \(hour)") }
        if let next = calendar.date(byAdding: .day, value: 1, to: now), calendar.isDate(date, inSameDayAs: next) {
            return Text("Tomorrow \(hour)")
        }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date)).day ?? 99
        let name = (2 ... 6).contains(days) ? date.formatted(.dateTime.weekday(.wide)) : date.formatted(.dateTime.day().month(.abbreviated))
        return Text(verbatim: name.prefix(1).localizedUppercase + name.dropFirst() + " " + hour)
    }

    /// When a plan leaves, on its header: its date, or «Ahora».
    @MainActor
    static func leaving(_ m: PlanModel) -> Text { m.hasDepartureAhead ? day(m.nextDepartAt) : Text("Now") }

    /// «sáb», «sábado».
    static func weekday(_ t: TimeInterval, wide: Bool = false) -> String {
        let name = Date(timeIntervalSince1970: t).formatted(.dateTime.weekday(wide ? .wide : .abbreviated))
        return name.prefix(1).localizedUppercase + name.dropFirst()
    }

    /// «08:00» of minutes from midnight.
    static func clock(minutes: Int) -> String {
        let day = Calendar.current.startOfDay(for: Date())
        let at = Calendar.current.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: day) ?? day
        return clock(at.timeIntervalSince1970)
    }

    static func from(_ p: PlannedRoute) -> Text {
        switch p.start {
        case .home: return Text("from home")
        case .here: return Text("from where you are")
        case let .place(place): return Text("from \(place.name)")
        }
    }

    static func startName(_ p: PlannedRoute) -> Text {
        switch p.start {
        case .home: return Text("Home")
        case .here: return Text("Where you are")
        case let .place(place): return Text(verbatim: place.name)
        }
    }

    static func startSymbol(_ p: PlannedRoute) -> String {
        switch p.start {
        case .home: return "house.fill"
        case .here: return "location.fill"
        case .place: return "mappin"
        }
    }

    static func stops(_ n: Int) -> Text { n == 1 ? Text("1 stop") : Text("\(n) stops") }

    static func kind(_ k: PlanStopKind) -> Text {
        switch k {
        case .food: return Text("Eat")
        case .fuel: return Text("Refuel")
        case .photo: return Text("Photos")
        case .rest: return Text("Rest")
        case .sleep: return Text("Sleep")
        case .other: return Text("Something else")
        }
    }

    static func symbol(_ k: PlanStopKind) -> String {
        switch k {
        case .food: return "fork.knife"
        case .fuel: return "fuelpump.fill"
        case .photo: return "camera.fill"
        case .rest: return "leaf.fill"
        case .sleep: return "bed.double.fill"
        case .other: return "mappin"
        }
    }

    /// «45 min», «1 h», «1 h 30».
    static func stay(_ minutes: Int) -> String {
        minutes >= 60 && minutes % 60 == 0 ? "\(minutes / 60) h" : DeckFormat.duration(minutes * 60)
    }

    static func km(_ km: Double, _ units: MapUnits) -> String { HomeText.distance(km * 1000, units) }
}

/// Whether the tank lasts, in one line. nil: nothing to say (no bike set up).
struct PlanFuelLine {
    var text: Text
    var isEnough: Bool
    /// How far it falls short, and what to do about it.
    var missing: String?
    var advice: Text?
    /// It is enough, but the tank goes below the rider's refuel point on the way.
    var goesUnder: Text?

    @MainActor
    init?(_ m: PlanModel, units: MapUnits) {
        switch m.fuel {
        case .unknown:
            return nil
        case let .enough(spare, refuels):
            let left = PlanText.km(spare, units)
            text = refuels > 0 ? Text("Refueling there, you have \(left) to spare")
                : m.fuelIsToday ? Text("With today's fuel you have \(left) to spare") : Text("On one tank you have \(left) to spare")
            isEnough = true
            if let a = m.fuelAdvice {
                let point = FuelUIText.pointWords(a.point)
                goesUnder = a.atKm < 1 ? Text("You leave below \(point): better to refuel first")
                    : Text("After \(PlanText.km(a.atKm, units)) you go below \(point): add a station there")
            }
        case let .shortOfStation(i, missing):
            let name = m.plan.stops.indices.contains(i) ? m.plan.stops[i].place.name : ""
            text = Text("You do not make it to \(name): \(PlanText.km(missing, units)) short")
            self.missing = PlanText.km(missing, units)
            advice = Text("Refuel before \(name) too")
            isEnough = false
        case let .shortOfEnd(after, missing):
            self.missing = PlanText.km(missing, units)
            if let last = m.plan.stops.last(where: { $0.kind == .fuel }) {
                text = Text("After \(last.place.name) you are \(PlanText.km(missing, units)) short: add another station")
                advice = Text("Refuel after \(last.place.name) too")
            } else {
                text = Text("The fuel lasts about \(PlanText.km(after, units)): add a station")
                advice = text
            }
            isEnough = false
        }
    }
}

// MARK: - The page

/// The map on top, what the page says below and its buttons at the thumb; side by side with the phone on its side.
struct PlanPage<MapView: View, Header: View, Content: View, Dock: View>: View {
    @Environment(\.verticalSizeClass) private var vertical
    @Environment(\.dynamicTypeSize) private var typeSize
    /// Part of the height the map takes.
    var share: CGFloat = 0.3
    @ViewBuilder var map: () -> MapView
    @ViewBuilder var header: () -> Header
    @ViewBuilder var content: () -> Content
    @ViewBuilder var dock: () -> Dock

    var body: some View {
        GeometryReader { proxy in
            if vertical == .compact {
                HStack(spacing: 0) {
                    top(proxy.safeAreaInsets.top).frame(width: proxy.size.width * 0.48)
                    lower.padding(.top, 14)
                }
            } else {
                VStack(spacing: 0) {
                    top(proxy.safeAreaInsets.top).frame(height: max(150, proxy.size.height * (typeSize.isAccessibilitySize ? min(share, 0.24) : share)))
                    lower
                }
            }
        }
        .background(Color.black.ignoresSafeArea())
        .overlay(alignment: .top) { HomeThread(mode: .off) }
        .toolbar(.hidden, for: .navigationBar)
        .tint(Theme.brand)
    }

    /// The map goes on under the clock (`inset`), and the fades with it.
    private func top(_ inset: CGFloat) -> some View {
        map()
            .overlay {
                // Into black towards the header and what is below.
                ZStack {
                    VStack(spacing: 0) {
                        LinearGradient(stops: [.init(color: .black.opacity(0.92), location: 0), .init(color: .black.opacity(0.72), location: 0.55),
                                               .init(color: .black.opacity(0), location: 1)], startPoint: .top, endPoint: .bottom)
                            .frame(height: 84 + inset)
                        Spacer(minLength: 0)
                        LinearGradient(colors: [.black.opacity(0), .black], startPoint: .top, endPoint: .bottom).frame(height: 36)
                    }
                    if vertical == .compact {
                        HStack(spacing: 0) {
                            Spacer(minLength: 0)
                            LinearGradient(colors: [.black.opacity(0), .black], startPoint: .leading, endPoint: .trailing).frame(width: 36)
                        }
                    }
                }
                .ignoresSafeArea()
                .allowsHitTesting(false)
            }
            .overlay(alignment: .top) { header().padding(.horizontal, HomeStyle.side) }
    }

    private var lower: some View {
        VStack(spacing: 0) {
            content().frame(maxHeight: .infinity, alignment: .top)
            dock()
                .padding(.horizontal, HomeStyle.side)
                .padding(.top, 8)
                .padding(.bottom, 6)
        }
        .frame(maxWidth: 600)
        .frame(maxWidth: .infinity)
    }
}

struct PlanHeader<Trailing: View>: View {
    let title: Text
    var subtitle: Text?
    /// The title is a button: rename.
    var onTitle: (() -> Void)?
    var onSubtitle: (() -> Void)?
    let back: () -> Void
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack(spacing: 12) {
            HomeHeaderButton(action: back) { Image(systemName: "chevron.left").accessibilityLabel(Text("Back")) }
            VStack(alignment: .leading, spacing: 1) {
                if let onTitle {
                    Button(action: onTitle) {
                        HStack(spacing: 6) {
                            name
                            Image(systemName: "pencil").font(.system(size: 13, weight: .bold)).foregroundStyle(HomeStyle.muted).accessibilityHidden(true)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(HomePressStyle())
                    .accessibilityHint(Text("Changes the name"))
                } else {
                    name.accessibilityAddTraits(.isHeader)
                }
                if let subtitle {
                    if let onSubtitle {
                        Button(action: onSubtitle) { line(subtitle).foregroundStyle(HomeStyle.soft).contentShape(Rectangle()) }
                            .buttonStyle(HomePressStyle())
                            .accessibilityHint(Text("Changes where it starts and when"))
                    } else {
                        line(subtitle).foregroundStyle(HomeStyle.muted)
                    }
                }
            }
            .shadow(color: .black, radius: 3)
            .frame(maxWidth: .infinity, alignment: .leading)
            trailing().fixedSize(horizontal: true, vertical: false)
        }
        .frame(minHeight: 48)
        .padding(.top, 6)
    }

    private var name: some View {
        title.homeFont(19, .heavy, limit: 1.25).tracking(-0.3).foregroundStyle(Theme.text).lineLimit(1).minimumScaleFactor(0.7)
    }

    private func line(_ t: Text) -> some View { t.homeFont(13.5, limit: 1.25).lineLimit(1).minimumScaleFactor(0.75) }
}

/// Three figures side by side, stacked at the largest text sizes.
struct PlanFigures<Content: View>: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @ViewBuilder var content: () -> Content

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 10))
        layout { content() }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 2)
    }
}

/// «LLEGAS», «CAMINO» of a plan: grey while they come from straight lines.
struct PlanArrivalFigure: View {
    @Environment(AppModel.self) private var model
    let plan: PlanModel
    var size: CGFloat = 38
    /// Of a trip of several, only this one.
    var day: PlanTimeline.Day?

    var body: some View {
        let t = plan.timeline
        HomeMetric(label: Text("Arrival"), value: t.map { PlanText.clock(day?.arriveAt ?? $0.arriveAt) } ?? "—", tint: PlanArrivalFigure.tint(t), size: size) {
            if day != nil, let end = plan.end(ofDay: plan.focusDay) {
                Text(verbatim: end.place.name).lineLimit(1)
            } else if day == nil, plan.days.count > 1, let t {
                Text(verbatim: PlanText.weekday(t.arriveAt, wide: true))
            } else if plan.plan.roundTrip {
                plan.plan.start == .home ? Text("back home") : Text("back at the start")
            } else if let last = plan.plan.stops.last {
                Text(verbatim: last.place.name).lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    static func tint(_ t: PlanTimeline?) -> Color { t == nil ? HomeStyle.dim : t?.isEstimate == true ? HomeStyle.muted : Theme.text }
}

struct PlanRoadFigure: View {
    @Environment(AppModel.self) private var model
    let plan: PlanModel
    var size: CGFloat = 38
    /// Under the figure the time on the road; else how many stops.
    var showsTime = true
    /// Of a trip of several, only this one.
    var day: PlanTimeline.Day?

    var body: some View {
        let t = plan.timeline
        let road = t.map { HomeFigure(HomeText.distance(day?.distanceM ?? $0.distanceM, model.fuel.units)) }
        HomeMetric(label: Text("Road"), value: road?.value ?? "—", unit: road?.unit ?? "", prefix: t?.isEstimate == true ? "~" : "",
                   tint: PlanArrivalFigure.tint(t), size: size) {
            if showsTime { t.map { Text("\(DeckFormat.duration(Int(day?.ridingSec ?? $0.ridingSec))) riding") } } else { PlanText.stops(day?.stops.count ?? plan.plan.stops.count) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Marks

/// A stop on the map: its place in the order.
struct PlanNumber: View {
    let number: Int
    var isOn = false

    var body: some View {
        Text(verbatim: "\(number)")
            .font(.system(size: 14, weight: .heavy))
            .foregroundStyle(.black)
            .frame(width: 26, height: 26)
            .background(isOn ? Theme.brand : Theme.text, in: Circle())
            .overlay(Circle().strokeBorder(.black, lineWidth: 2))
    }
}

/// Where a day ends.
struct PlanNightMark: View {
    var isOn = false

    var body: some View {
        Image(systemName: "bed.double.fill")
            .font(.system(size: 12, weight: .bold))
            .foregroundStyle(.black)
            .frame(width: 28, height: 28)
            .background(isOn ? Theme.brand : Color(hex: 0x9C7A33), in: Circle())
            .overlay(Circle().strokeBorder(.black, lineWidth: 2))
    }
}

struct PlanStartMark: View {
    let symbol: String

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 13, weight: .bold))
            .foregroundStyle(Theme.text)
            .frame(width: 30, height: 30)
            .background(Color(hex: 0x0A0C0F), in: Circle())
            .overlay(Circle().strokeBorder(Theme.text, lineWidth: 2.5))
    }
}

struct PlanDisc: View {
    let symbol: String
    var tint = HomeStyle.soft

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 15, weight: .bold))
            .foregroundStyle(tint)
            .frame(width: 36, height: 36)
            .background(HomeStyle.tileHigh, in: Circle())
            .accessibilityHidden(true)
    }
}

/// A quiet button as wide as its words, or as the space it is given.
struct PlanTileButton: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let symbol: String
    let title: Text
    var tint = Theme.text
    var line = HomeStyle.line
    var fill = HomeStyle.tile
    var isWide = true
    var busy = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                if busy {
                    ProgressView().controlSize(.small).tint(tint)
                } else {
                    Image(systemName: symbol).font(.system(size: 15, weight: .bold)).accessibilityHidden(true)
                }
                title.homeFont(15, .bold, limit: 1.35).lineLimit(typeSize.isAccessibilitySize ? 2 : 1).minimumScaleFactor(0.7).multilineTextAlignment(.leading)
            }
            .foregroundStyle(tint)
            .padding(.horizontal, 14)
            .frame(maxWidth: isWide ? .infinity : nil, minHeight: 50)
            .homeTile(18, fill: fill, line: line, lineWidth: line == HomeStyle.line ? 1 : 1.5)
        }
        .buttonStyle(HomePressStyle())
    }
}

/// What just happened, with a way back for a few seconds.
struct PlanToast: View {
    let text: Text
    var undo: (() -> Void)?

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "checkmark").font(.system(size: 14, weight: .heavy)).foregroundStyle(HomeStyle.mint).accessibilityHidden(true)
            text.homeFont(15, .bold, limit: 1.35).foregroundStyle(Theme.text).frame(maxWidth: .infinity, alignment: .leading)
            if let undo {
                Button(action: undo) {
                    Text("Undo").homeFont(15, .heavy, limit: 1.35).foregroundStyle(Theme.brand).padding(.horizontal, 8).frame(minHeight: 44)
                }
                .buttonStyle(HomePressStyle())
            }
        }
        .padding(.leading, 16)
        .padding(.trailing, undo == nil ? 16 : 8)
        .frame(minHeight: 50)
        .homeTile(18, fill: Color(hex: 0x0B1712), line: HomeStyle.mint.opacity(0.35))
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }
}

extension PlanModel {
    /// The day being looked at, of a trip of several.
    var oneDay: PlanTimeline.Day? { days.count > 1 ? focused : nil }
}

// MARK: - Riding it

/// «Conectar y salir»: the plan becomes the trip. Asks first when another trip is on its way.
struct PlanRideButton: View {
    @Environment(AppModel.self) private var model
    @Environment(\.mainRouter) private var router
    let plan: PlanModel
    @State private var asksReplacing = false

    var body: some View {
        let connects = !model.connection.isSessionActive && !model.garage.bikes.isEmpty
        HomePrimaryButton(symbol: connects ? "power" : "location.north.fill",
                          title: plan.days.count > 1 ? Text("Ride day \(plan.focusDay + 1)") : connects ? Text("Connect and set off") : Text("Set off")) {
            if model.plans.replacesTrip { asksReplacing = true } else { ride() }
        }
        .disabled(!plan.canRide)
        .confirmationDialog(Text("Change to this route?"), isPresented: $asksReplacing, titleVisibility: .visible) {
            Button("Ride this route") { ride() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The trip on its way ends and this one takes its place.")
        }
    }

    private func ride() {
        if model.plans.ride(plan) { router?.switchTab(to: nil) }
    }
}

// MARK: - On screen

extension View {
    /// The plan of this page is on screen: its hours follow the clock, and its sky is asked for when the page shows it.
    func planOnScreen(_ plan: PlanModel, sky: Bool = false) -> some View {
        onAppear {
            plan.setVisible(true)
            if sky { plan.readsSky(true) }
        }
        .onDisappear {
            plan.setVisible(false)
            if sky { plan.readsSky(false) }
        }
    }

    /// The swipe from the left edge on the pages that draw their own header: hiding the bar turns it off.
    func planSwipeBack(_ isOn: Bool = true) -> some View { background { PlanSwipeBack(isOn: isOn).frame(width: 0, height: 0) } }
}

private struct PlanSwipeBack: UIViewControllerRepresentable {
    let isOn: Bool

    func makeUIViewController(context: Context) -> Controller { Controller() }
    func updateUIViewController(_ c: Controller, context: Context) { c.isOn = isOn }

    final class Controller: UIViewController, UIGestureRecognizerDelegate {
        var isOn = true
        private weak var before: UIGestureRecognizerDelegate?

        override func viewWillAppear(_ animated: Bool) {
            super.viewWillAppear(animated)
            guard let swipe = navigationController?.interactivePopGestureRecognizer, swipe.delegate !== self else { return }
            before = swipe.delegate
            swipe.delegate = self
            swipe.isEnabled = true
        }

        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            guard let swipe = navigationController?.interactivePopGestureRecognizer, swipe.delegate === self else { return }
            swipe.delegate = before
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            isOn && (navigationController?.viewControllers.count ?? 0) > 1
        }
    }
}

/// Opens the plan of a page once and keeps it; a plan deleted meanwhile leaves the page.
struct PlanHost<Content: View>: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let id: UUID
    @ViewBuilder var content: (PlanModel) -> Content
    @State private var plan: PlanModel?

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let plan { content(plan) }
        }
        .toolbar(.hidden, for: .navigationBar)
        .onAppear {
            guard plan == nil else { return }
            plan = model.plans.open(id)
            if plan == nil { dismiss() }
        }
    }
}
