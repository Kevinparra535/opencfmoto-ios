// SPDX-License-Identifier: AGPL-3.0-or-later
// The deck's «Gasolina» (docs/spec/app-features.md §15.10.1, docs/spec/deck.md): the refuel flow's stage in depth —
// which station, how far, how it sits between the rider, the reserve and the destination — and, when the flow
// asks something, the whole deck for the question: «¿Tanqueaste?» at the pump or after leaving it, the ¼ ½ ¾ picker,
// the stations to choose from, the confirmation. The buttons on the right answer (DeckModel.refuelTiles).
// Station names are shown verbatim; nothing here asks the network.

import SwiftUI
import OpenCfMotoAppModel
import OpenCfMotoCore

// MARK: - The Gasolina view

struct DeckFuelPanel: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let units = model.fuel.units
        if let state = model.fuel.current, state.isSetUp {
            let stage = model.refuelFlow.stage
            let info = DeckFuelInfo(stage: stage, estimate: state.estimate, units: units, wants: state.profile?.grade)
            VStack(alignment: .leading, spacing: 12) {
                if let info {
                    DeckFuelCard(info: info)
                    if let ladder = ladder(stage: stage, estimate: state.estimate) {
                        DeckFuelLadder(ladder: ladder, tone: info.tone)
                            .frame(height: 46)
                    }
                    if case let .freeRide(list) = stage, list.count > 1 {
                        DeckFuelRows(targets: Array(list.dropFirst().prefix(2)), units: units)
                    }
                } else {
                    DeckRangeHeadline(estimate: state.estimate, units: units)
                }
                Spacer(minLength: 0)
                HStack(spacing: 10) {
                    if info != nil { DeckRangeChip(estimate: state.estimate, units: units) }
                    Spacer(minLength: 0)
                    if model.refuelFlow.logRefused {
                        Label("Not logged — pick your bike on the phone", systemImage: "exclamationmark.triangle.fill")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Theme.busy)
                            .lineLimit(2)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .animation(.snappy(duration: 0.3), value: stage.code)
        } else {
            DeckEmptyState(symbol: "fuelpump", title: Text("No range yet"),
                           detail: Text("Set up your bike's tank in Fuel, on the phone."))
        }
    }

    /// The road ahead in one line: the rider, the station, the reserve and the destination (route stages only).
    private func ladder(stage: RefuelStage, estimate: FuelEstimate) -> DeckFuelLadder.Model? {
        let snap = model.navigation.snapshot
        guard snap.mode.isNavigating, let remain = snap.progress?.remainM, remain > 0 else { return nil }
        let target: RefuelTarget?
        switch stage {
        case let .planned(t, _), let .suggested(t, _), let .near(t, _), let .next(t, _, _), let .lastChance(t), let .stop(t),
             let .arriving(t):
            target = t
        case let .noStation(t):
            target = t?.onRoute == true ? t : nil
        case .calm:
            target = nil
        default:
            return nil
        }
        return DeckFuelLadder.Model(totalM: remain, stationM: target?.inM, stationName: target?.place.name,
                                    reserveM: estimate.kmToReserve.map { $0 * 1000 },
                                    destination: snap.destination?.name ?? "")
    }
}

/// What the card says for a stage (nil: nothing to say — the range headline alone).
struct DeckFuelInfo: Equatable {
    enum Tone: Equatable { case calm, suggest, stop, urgent, muted }

    var kicker: String
    var title: String
    var meta: String?
    var distance: String?
    var eta: String?
    var tone: Tone
    var symbol: String

    init(kicker: String, title: String, meta: String? = nil, distance: String? = nil, eta: String? = nil,
         tone: Tone, symbol: String = "fuelpump.fill") {
        self.kicker = kicker
        self.title = title
        self.meta = meta
        self.distance = distance
        self.eta = eta
        self.tone = tone
        self.symbol = symbol
    }

    init?(stage: RefuelStage, estimate: FuelEstimate, units: MapUnits, wants: FuelGrade? = nil) {
        guard let info = Self.make(stage, units, wants) else { return nil }
        self = info
    }

    private static func make(_ stage: RefuelStage, _ units: MapUnits, _ wants: FuelGrade?) -> DeckFuelInfo? {
        func dist(_ m: Double) -> String { DeckFormat.distance(m, units) }
        func name(_ t: RefuelTarget) -> String {
            let n = t.place.name.trimmingCharacters(in: .whitespacesAndNewlines)
            return n.isEmpty ? String(localized: "Fuel station") : n
        }
        func routeMeta(_ t: RefuelTarget) -> String {
            let grade = FuelUIText.gradeTag(t.place, wants: wants)
            guard t.onRoute else { return String(localized: "Off the route") + grade }
            guard let d = t.detourM else { return String(localized: "On the route") + grade }
            return String(localized: "On the route · \(dist(d)) detour") + grade
        }
        /// Advice: the destination is within reach.
        func keeps(_ t: RefuelTarget) -> String? {
            t.keeps.map { String(localized: "To stay above \(FuelUIText.pointWords($0))") }
        }
        func target(_ kicker: String, _ t: RefuelTarget, _ tone: Tone, symbol: String = "fuelpump.fill",
                    meta: String? = nil) -> DeckFuelInfo {
            DeckFuelInfo(kicker: kicker, title: name(t), meta: meta ?? routeMeta(t), distance: dist(t.inM),
                         eta: t.etaSec.map { "≈ \(DeckFormat.duration(Int($0)))" }, tone: tone, symbol: symbol)
        }
        switch stage {
        case .idle:
            return nil
        case let .calm(margin):
            return DeckFuelInfo(kicker: String(localized: "No stop needed"), title: String(localized: "You arrive without stopping"),
                                meta: String(localized: "About \(dist(margin * 1000)) to spare at the destination"),
                                tone: .calm, symbol: "checkmark.seal.fill")
        case .searching:
            return DeckFuelInfo(kicker: String(localized: "Fuel"), title: String(localized: "Looking for stations on the route"),
                                tone: .muted, symbol: "magnifyingglass")
        case let .planned(t, _):
            return target(String(localized: "Planned refuel"), t, .calm, meta: String(localized: "I'll tell you when it's time"))
        case let .suggested(t, _):
            return target(keeps(t) ?? String(localized: "Suggested refuel"), t, .suggest)
        case let .near(t, _):
            return target(keeps(t) ?? String(localized: "Suggested refuel · near"), t, .suggest)
        case let .next(t, passed, _):
            return target(String(localized: "Next option"), t, .suggest, meta: passed.map { String(localized: "You passed \($0)") })
        case let .lastChance(t):
            return target(String(localized: "Last before the reserve"), t, .urgent, symbol: "exclamationmark.triangle.fill")
        case let .noStation(t):
            if let t {
                return target(String(localized: "No station on the route"), t, .urgent,
                              meta: String(localized: "The nearest · off the route"))
            }
            return DeckFuelInfo(kicker: String(localized: "No station on the route"), title: String(localized: "Finding the nearest…"),
                                tone: .urgent, symbol: "magnifyingglass")
        case let .offline(retry):
            return DeckFuelInfo(kicker: String(localized: "No connection"), title: String(localized: "No station data"),
                                meta: retry.map { String(localized: "Trying again in \($0) s") }, tone: .muted, symbol: "wifi.slash")
        case let .stop(t):
            return target(String(localized: "Stop on the way"), t, .stop, symbol: "mappin.and.ellipse")
        case let .arriving(t):
            return target(String(localized: "Arriving"), t, .stop, symbol: "mappin.and.ellipse")
        case let .atStation(p), let .askAfter(p, _):
            return DeckFuelInfo(kicker: String(localized: "Refuel stop"), title: p.name, tone: .stop, symbol: "mappin.and.ellipse")
        case let .refueled(full, _):
            return DeckFuelInfo(kicker: String(localized: "Refuel logged"),
                                title: full ? String(localized: "Full tank") : String(localized: "Refuel logged"),
                                tone: .calm, symbol: "checkmark.circle.fill")
        case let .freeRide(list):
            guard let t = list.first else {
                return DeckFuelInfo(kicker: String(localized: "Low range"), title: String(localized: "Finding the nearest…"),
                                    tone: .suggest, symbol: "magnifyingglass")
            }
            let kicker = t.ahead ? String(localized: "Nearest ahead") : String(localized: "Nearest")
            let meta = t.ahead ? String(localized: "Ahead of you") : String(localized: "Behind you")
            return target(kicker, t, .suggest, meta: meta)
        }
    }

    var color: Color {
        switch tone {
        case .calm: return Theme.live
        case .suggest, .stop: return Theme.brand
        case .urgent: return Theme.error
        case .muted: return Theme.textSecondary
        }
    }
}

private struct DeckFuelCard: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let info: DeckFuelInfo
    @State private var shown = false

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Label {
                    Text(verbatim: info.kicker.uppercased())
                } icon: {
                    Image(systemName: info.symbol)
                }
                .font(.caption.weight(.heavy))
                .tracking(1.2)
                .foregroundStyle(info.color)
                Text(verbatim: info.title)
                    .font(.system(size: 30, weight: .bold))
                    .foregroundStyle(Theme.text)
                    .lineLimit(2)
                    .minimumScaleFactor(0.6)
                if let meta = info.meta {
                    Text(verbatim: meta)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(2)
                }
            }
            Spacer(minLength: 8)
            if let distance = info.distance {
                VStack(alignment: .trailing, spacing: 2) {
                    Text(verbatim: distance)
                        .font(.system(size: 40, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(info.tone == .urgent ? Theme.error : Theme.brand)
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                        .contentTransition(.numericText())
                    if let eta = info.eta {
                        Text(verbatim: eta)
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Theme.textSecondary)
                    }
                }
            }
        }
        .padding(14)
        .background {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Theme.surfaceHigh)
            if info.tone == .urgent {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(Theme.error, lineWidth: 2)
            }
        }
        // Each new station slides in from below once.
        .opacity(shown || reduceMotion ? 1 : 0)
        .offset(y: shown || reduceMotion ? 0 : 10)
        .onAppear { withAnimation(.snappy(duration: 0.36)) { shown = true } }
        .id(info.title)
        .accessibilityElement(children: .combine)
    }
}

/// The rider, the station, the reserve and the destination on one line; the stretch to the station in the tone's
/// colour, the reserve a red tick (at the end, faded, when it lies past the destination).
struct DeckFuelLadder: View {
    struct Model: Equatable {
        var totalM: Double
        var stationM: Double?
        var stationName: String?
        var reserveM: Double?
        var destination: String
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let ladder: Model
    let tone: DeckFuelInfo.Tone
    @State private var pulse = false

    var body: some View {
        GeometryReader { proxy in
            let w = proxy.size.width - 16
            let x: (Double) -> CGFloat = { m in 8 + w * CGFloat(max(0, min(1, m / max(1, ladder.totalM)))) }
            let color: Color = tone == .urgent ? Theme.error : (tone == .calm ? Theme.live : Theme.brand)
            ZStack(alignment: .topLeading) {
                Capsule().fill(Theme.outline).frame(height: 4).offset(y: 10)
                if let s = ladder.stationM {
                    Capsule().fill(color.opacity(0.85)).frame(width: max(0, x(s) - 8), height: 4).offset(x: 8, y: 10)
                }
                Circle().strokeBorder(Theme.text, lineWidth: 3).frame(width: 14, height: 14).offset(x: 1, y: 5)
                if let r = ladder.reserveM {
                    let past = r > ladder.totalM
                    Rectangle().fill(Theme.error.opacity(past ? 0.4 : 1)).frame(width: 3, height: 18).offset(x: x(r) - 1.5, y: 3)
                    Text("Reserve")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(Theme.error.opacity(past ? 0.5 : 1))
                        .fixedSize()
                        .offset(x: min(x(r) - 20, proxy.size.width - 52), y: 26)
                }
                if let s = ladder.stationM {
                    ZStack {
                        Circle().fill(color).frame(width: 22, height: 22)
                            .scaleEffect(pulse ? 1.25 : 1)
                            .opacity(pulse ? 0.35 : 0)
                        Circle().fill(Theme.background).frame(width: 22, height: 22)
                        Circle().strokeBorder(color, lineWidth: 2).frame(width: 22, height: 22)
                        Image(systemName: "fuelpump.fill").font(.system(size: 10, weight: .bold)).foregroundStyle(color)
                    }
                    .offset(x: x(s) - 11, y: 1)
                    if let n = ladder.stationName {
                        Text(verbatim: n)
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(color)
                            .lineLimit(1)
                            .frame(maxWidth: 120, alignment: .leading)
                            .offset(x: max(0, min(x(s) - 20, proxy.size.width - 120)), y: 26)
                    }
                }
                Image(systemName: "flag.fill")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(Theme.text)
                    .offset(x: proxy.size.width - 16, y: 2)
                Text(verbatim: ladder.destination)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
                    .frame(maxWidth: 120, alignment: .trailing)
                    .offset(x: proxy.size.width - 120, y: ladder.reserveM.map { $0 > ladder.totalM } == true ? 38 : 26)
            }
        }
        .onAppear {
            guard !reduceMotion, ladder.stationM != nil else { return }
            withAnimation(.easeOut(duration: 1.6).repeatForever(autoreverses: false)) { pulse = true }
        }
        .accessibilityHidden(true)
    }
}

/// The other stations of a free ride.
private struct DeckFuelRows: View {
    let targets: [RefuelTarget]
    let units: MapUnits

    var body: some View {
        VStack(spacing: 6) {
            ForEach(Array(targets.enumerated()), id: \.offset) { _, t in
                HStack(spacing: 10) {
                    Image(systemName: t.ahead ? "arrow.up" : "arrow.uturn.down")
                        .font(.footnote.weight(.bold))
                        .foregroundStyle(Theme.textSecondary)
                        .frame(width: 18)
                    Text(verbatim: t.place.name)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.text)
                        .lineLimit(1)
                    Spacer(minLength: 6)
                    Text(verbatim: DeckFormat.distance(t.inM, units))
                        .font(.subheadline.weight(.bold))
                        .monospacedDigit()
                        .foregroundStyle(Theme.brand)
                }
            }
        }
        .padding(.horizontal, 4)
    }
}

/// «~18 km hasta la reserva» under the card.
private struct DeckRangeChip: View {
    let estimate: FuelEstimate
    let units: MapUnits

    var body: some View {
        Group {
            switch estimate.state {
            case let .ok(km), let .low(km):
                Label {
                    if estimate.refuelAt != .reserve, let soft = estimate.kmToRefuel, soft >= 1 {
                        Text("About \(DeckFormat.distance(soft * 1000, units)) to \(FuelUIText.pointWords(estimate.refuelAt)), \(DeckFormat.distance(km * 1000, units)) to the reserve")
                    } else {
                        Text("About \(DeckFormat.distance(km * 1000, units)) to the reserve")
                    }
                } icon: {
                    Image(systemName: "fuelpump.fill")
                }
                .foregroundStyle(isLow ? Theme.busy : Theme.textSecondary)
            case .reserve:
                Label("On reserve", systemImage: "fuelpump.exclamationmark.fill")
                    .foregroundStyle(Theme.error)
            case .checkRefuel, .unknown:
                EmptyView()
            }
        }
        .font(.footnote.weight(.semibold))
        .lineLimit(1)
    }

    private var isLow: Bool {
        if case .low = estimate.state { return true }
        return false
    }
}

struct DeckRangeHeadline: View {
    let estimate: FuelEstimate
    let units: MapUnits

    var body: some View {
        let aged = estimate.aged != nil
        Group {
            switch estimate.state {
            case let .ok(km), let .low(km):
                Label {
                    FuelUIText.rangeHeadline(km, units: units, aged: aged,
                                             numberFont: .system(size: 40, weight: .bold, design: .rounded))
                } icon: {
                    Image(systemName: "fuelpump.fill")
                }
                .foregroundStyle(aged ? Theme.textSecondary : (isLow ? Theme.busy : Theme.text))
            case .reserve:
                Label("On reserve", systemImage: "fuelpump.exclamationmark.fill")
                    .foregroundStyle(aged ? Theme.textSecondary : Theme.error)
            case .checkRefuel:
                Label("Did you refuel?", systemImage: "fuelpump.fill")
                    .foregroundStyle(Theme.textSecondary)
            case .unknown:
                Label("No range yet", systemImage: "fuelpump")
                    .foregroundStyle(Theme.textSecondary)
            }
        }
        .font(.title3.weight(.bold))
        .lineLimit(1)
        .minimumScaleFactor(0.6)
    }

    private var isLow: Bool {
        if case .low = estimate.state { return true }
        return false
    }
}

// MARK: - The refuel takeovers

struct DeckRefuelPanel: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let refuel: DeckRefuel

    var body: some View {
        let units = model.fuel.units
        VStack(alignment: .leading, spacing: 10) {
            switch refuel {
            case let .ask(place):
                kicker(String(localized: "Stop · \(place)"))
                title(Text("Did you fill up?"))
                detail(Text("I'll work out your range again from this."))
                DeckGradeChoice()
            case let .askAfter(place):
                kicker(String(localized: "You left \(place)"))
                title(Text("Did you refuel there?"))
                detail(Text("Answer once so the range stays right."))
                DeckGradeChoice()
            case .picker(.partial):
                kicker(String(localized: "Partial refuel"))
                title(Text("How full is the tank now?"))
                detail(Text("No need to type litres."))
                DeckTankGauge()
                    .frame(height: 56)
            case .picker(.level):
                kicker(String(localized: "Correct the level"))
                title(Text("How much fuel do you have?"))
                detail(Text("Read the gauge — this corrects the range, it is not a refuel."))
                DeckTankGauge()
                    .frame(height: 56)
            case let .options(list):
                kicker(String(localized: "Fuel"))
                title(Text("Stations to choose from"))
                if list.isEmpty {
                    detail(Text("No station found on the route"))
                } else {
                    VStack(spacing: 8) {
                        ForEach(Array(list.enumerated()), id: \.offset) { i, t in
                            DeckFuelOptionRow(index: i, target: t, units: units)
                        }
                    }
                }
            case let .done(full, km):
                DeckRefuelDone(full: full, kmToReserve: km, units: units)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func kicker(_ s: String) -> some View {
        Text(verbatim: s.uppercased())
            .font(.caption.weight(.heavy))
            .tracking(1.2)
            .foregroundStyle(Theme.brand)
            .lineLimit(1)
    }

    private func title(_ t: Text) -> some View {
        t.font(.system(size: 38, weight: .bold))
            .foregroundStyle(Theme.text)
            .lineLimit(2)
            .minimumScaleFactor(0.6)
    }

    private func detail(_ t: Text) -> some View {
        t.font(.subheadline.weight(.semibold))
            .foregroundStyle(Theme.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// «¿Con qué?» for a rider of extra: what they answer teaches the app which stations have it.
private struct DeckGradeChoice: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let flow = model.refuelFlow
        if model.fuel.current?.profile?.grade == .premium {
            HStack(spacing: 8) {
                ForEach(FuelGrade.allCases, id: \.self) { g in
                    let isOn = flow.grade == g
                    Button { flow.grade = g } label: {
                        FuelUIText.grade(g)
                            .font(.title3.weight(.bold))
                            .foregroundStyle(isOn ? Theme.brand : Theme.textSecondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                            .frame(maxWidth: .infinity, minHeight: 60)
                            .background(Theme.surfaceHigh, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(isOn ? Theme.brand : .clear, lineWidth: 2))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isOn ? .isSelected : [])
                }
            }
            .sensoryFeedback(.selection, trigger: flow.grade)
            .padding(.top, 4)
        }
    }
}

/// ¼ ½ ¾ marks on a tank, the buttons on the right pick one.
private struct DeckTankGauge: View {
    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.surfaceHigh)
                LinearGradient(colors: [Theme.error, Theme.brand, Theme.live], startPoint: .leading, endPoint: .trailing)
                    .opacity(0.25)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                ForEach(1 ..< 4) { i in
                    Rectangle().fill(Theme.text.opacity(0.5)).frame(width: 2, height: proxy.size.height * 0.5)
                        .offset(x: proxy.size.width * CGFloat(i) / 4 - 1)
                }
                HStack {
                    Text(verbatim: "E").font(.caption.weight(.heavy)).foregroundStyle(Theme.error)
                    Spacer()
                    Text(verbatim: "F").font(.caption.weight(.heavy)).foregroundStyle(Theme.live)
                }
                .padding(.horizontal, 10)
            }
        }
        .accessibilityHidden(true)
    }
}

private struct DeckFuelOptionRow: View {
    let index: Int
    let target: RefuelTarget
    let units: MapUnits

    var body: some View {
        HStack(spacing: 12) {
            Text(verbatim: "\(index + 1)")
                .font(.headline.weight(.heavy))
                .foregroundStyle(index == 0 ? Theme.onAccent : Theme.text)
                .frame(width: 30, height: 30)
                .background(index == 0 ? Theme.brand : Theme.surfaceHigh, in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: target.place.name)
                    .font(.headline.weight(.bold))
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
                Group {
                    if target.lastChance {
                        Text("Last before the reserve")
                    } else if !target.onRoute {
                        Text("Off the route")
                    } else if let d = target.detourM {
                        Text("On the route · \(DeckFormat.distance(d, units)) detour")
                    } else {
                        Text("On the route")
                    }
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(target.lastChance ? Theme.error : Theme.textSecondary)
            }
            Spacer(minLength: 6)
            Text(verbatim: DeckFormat.distance(target.inM, units))
                .font(.title3.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(Theme.brand)
        }
        .padding(10)
        .background(Theme.surfaceHigh.opacity(0.6), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

/// 09: a mint check, the range back, and a 5-second ring before the deck returns to what it showed.
private struct DeckRefuelDone: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let full: Bool
    let kmToReserve: Double?
    let units: MapUnits
    @State private var drawn = false
    @State private var countdown: CGFloat = 1

    private static let mint = Color(hex: 0x5CD69B)

    var body: some View {
        HStack(spacing: 20) {
            ZStack {
                Circle().stroke(Self.mint.opacity(0.2), lineWidth: 6)
                Circle().trim(from: 0, to: countdown)
                    .stroke(Self.mint, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Image(systemName: "checkmark")
                    .font(.system(size: 44, weight: .heavy))
                    .foregroundStyle(Self.mint)
                    .scaleEffect(drawn || reduceMotion ? 1 : 0.4)
                    .opacity(drawn || reduceMotion ? 1 : 0)
            }
            .frame(width: 104, height: 104)
            VStack(alignment: .leading, spacing: 6) {
                Text(full ? "Full tank" : "Refuel logged")
                    .font(.system(size: 36, weight: .bold))
                    .foregroundStyle(Theme.text)
                if let km = kmToReserve {
                    Text("About \(DeckFormat.distance(km * 1000, units)) to the reserve")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(Self.mint)
                }
                Text("The range starts again from here.")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.textSecondary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            withAnimation(.spring(duration: 0.45, bounce: 0.4)) { drawn = true }
            withAnimation(.linear(duration: 5)) { countdown = 0 }
        }
        .accessibilityElement(children: .combine)
    }
}
