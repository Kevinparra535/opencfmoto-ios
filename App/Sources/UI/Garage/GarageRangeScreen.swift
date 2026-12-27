// SPDX-License-Identifier: AGPL-3.0-or-later
// «Autonomía y gasolina» in the Garage (docs/spec/app-features.md §15.13): how full the tank is and where that comes from,
// when the rider wants to refuel (half a tank unless they say otherwise), with what, and the two ways of making the range
// exact: what the bike's own dash shows, and the level read from an adapter over Bluetooth.

import SwiftUI
import OpenCfMotoCore
import OpenCfMotoAppModel

struct GarageRangeScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let bikeID: String

    var body: some View {
        let state = GarageFuelSection.state(model.fuel, bikeID)
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if let profile = state.profile {
                    GarageTankCard(state: state, profile: profile)
                    HomeCaption(Text("When to refuel")).padding(.horizontal, 2).padding(.top, 12)
                    whenCard(profile, state)
                    HomeCaption(Text("With what")).padding(.horizontal, 2).padding(.top, 12)
                    gradeCard(profile, state)
                    HomeCaption(Text("To make it exact")).padding(.horizontal, 2).padding(.top, 12)
                    exactCard(state)
                } else {
                    Text("Tell us which bike it is to estimate its range.").homeFont(15.5).foregroundStyle(HomeStyle.muted)
                }
            }
            .padding(.horizontal, HomeStyle.side)
            .padding(.top, 14)
            .padding(.bottom, 24)
            .frame(maxWidth: 600)
            .frame(maxWidth: .infinity)
        }
        .safeAreaInset(edge: .top, spacing: 0) { GarageSubHeader(title: Text("Range and fuel")) { dismiss() } }
        .background(Color.black.ignoresSafeArea())
        .overlay(alignment: .top) { HomeThread(mode: model.connection.phase.isLive ? .on : .off) }
        .toolbar(.hidden, for: .navigationBar)
        .planSwipeBack()
        .tint(Theme.brand)
    }

    // MARK: When

    private func whenCard(_ profile: FuelProfile, _ state: FuelBikeState) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            GarageChoice(options: RefuelPoint.allCases, selected: profile.refuelAt, title: FuelUIText.point) {
                model.fuel.setRefuelAt($0, for: bikeID)
            }
            Group {
                switch profile.refuelAt {
                case .half, .quarter:
                    if let leg = state.legKm(state.load) {
                        Text("The app offers you a station every \(FuelUIText.distance(leg, model.fuel.units)) or less. The pump is cooled by the fuel around it: riding on a low tank can wear it out.")
                    }
                case .reserve:
                    Text("The app only tells you when the reserve is near.")
                }
            }
            .homeFont(13.5)
            .foregroundStyle(HomeStyle.muted)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .homeTile(22)
    }

    // MARK: With what

    private func gradeCard(_ profile: FuelProfile, _ state: FuelBikeState) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            GarageChoice(options: FuelGrade.allCases, selected: profile.grade, title: FuelUIText.grade) {
                model.fuel.setGrade($0, for: bikeID)
            }
            Group {
                if let facts = state.entry?.manual {
                    Text("Its manual asks for \(facts.ron) octane (RON).")
                }
                if profile.grade == .premium {
                    Text("The app leaves for last the stations it knows have none, and learns from where you refuel.")
                }
            }
            .homeFont(13.5)
            .foregroundStyle(HomeStyle.muted)
            .fixedSize(horizontal: false, vertical: true)
            if let source = state.entry?.manual?.source, let url = URL(string: source) {
                Link(destination: url) {
                    Label("See the manual", systemImage: "book.closed.fill").homeFont(14, .bold).frame(minHeight: 32)
                }
            }
        }
        .padding(14)
        .homeTile(22)
    }

    // MARK: Exact

    private func exactCard(_ state: FuelBikeState) -> some View {
        VStack(spacing: 0) {
            Button {
                model.fuel.present(.reading(bikeId: bikeID))
            } label: {
                GarageExactRow(symbol: "gauge.with.dots.needle.67percent", title: Text("Type what the bike shows"), detail: readings(state))
            }
            .buttonStyle(HomePressStyle())
            .disabled(!model.fuel.canLogNow)
            if model.obd.isAvailable {
                HomeStyle.line.frame(height: 1).padding(.horizontal, 14)
                NavigationLink {
                    GarageAdapterScreen(bikeID: bikeID)
                } label: {
                    GarageExactRow(symbol: "antenna.radiowaves.left.and.right", title: Text("Read the level over Bluetooth"),
                                   detail: Text("With an adapter on its diagnostic port. Experimental"))
                }
                .buttonStyle(HomePressStyle())
            }
            HomeStyle.line.frame(height: 1).padding(.horizontal, 14)
            Button {
                model.fuel.present(.refuel(bikeId: bikeID, late: false))
            } label: {
                GarageExactRow(symbol: "fuelpump.fill", title: Text("Two full tanks with their liters"), detail: refuels(state))
            }
            .buttonStyle(HomePressStyle())
            .disabled(!model.fuel.canLogNow)
        }
        .homeTile(22)
    }

    private func readings(_ s: FuelBikeState) -> Text {
        let d = s.stats.dash
        guard d.readings > 0 || d.pairs > 0 else { return Text("Its range in km: the app learns how far to trust it") }
        // Real km per km it takes off: 0.9 = it promises a tenth more than it gives.
        let off = Int(((1 / d.ratio - 1) * 100).rounded())
        guard d.pairs > 0 else { return Text("One more in 30 km or so, and the app knows how exact it is") }
        if off >= 3 { return Text("Your bike promises \(off)% more than it gives") }
        if off <= -3 { return Text("Your bike gives \(-off)% more than it promises") }
        return Text("Your bike is right about its range")
    }

    private func refuels(_ s: FuelBikeState) -> Text {
        guard let k = s.stats.learnedKmPerL, s.stats.learnedIntervalCount > 0 else {
            return Text("The most exact way: the app measures your real consumption")
        }
        return Text("Measured: \(FuelUIText.economy(k, model.fuel.units))")
    }
}

// MARK: - Parts

/// The title of a page under the Garage.
struct GarageSubHeader: View {
    let title: Text
    let back: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            HomeHeaderButton(action: back) { Image(systemName: "chevron.left").accessibilityLabel(Text("Back")) }
            GaragePageTitle(text: title)
        }
        .frame(minHeight: 48)
        .padding(.horizontal, HomeStyle.side)
        .padding(.top, 8)
        .padding(.bottom, 10)
        .frame(maxWidth: 600)
        .frame(maxWidth: .infinity)
        .background(Color.black.ignoresSafeArea(edges: .top))
    }
}

/// The tank drawn: how full it is, where the rider refuels, where the reserve begins, and what it all comes from.
private struct GarageTankCard: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let state: FuelBikeState
    let profile: FuelProfile

    var body: some View {
        let e = state.estimate, units = model.fuel.units
        VStack(alignment: .leading, spacing: 14) {
            PlanFigures {
                if profile.refuelAt != .reserve {
                    figure(Text("To \(FuelUIText.pointWords(profile.refuelAt))"), e.kmToRefuel, units, tint: Theme.brand)
                }
                figure(Text("To the reserve"), e.kmToReserve, units, tint: Theme.text)
            }
            bar(e.tankFraction)
            VStack(alignment: .leading, spacing: 5) {
                if e.tankFraction != nil { origin("drop.fill", level(e)) }
                if let k = e.kmPerL { origin("speedometer", Text("Counting on \(FuelUIText.economy(k, units)): ") + consumption(e)) }
                if let aged = e.aged { FuelUIText.agedReason(aged).homeFont(13.5).foregroundStyle(Theme.brand) }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .homeTile(22)
    }

    private func figure(_ label: Text, _ km: Double?, _ units: MapUnits, tint: Color) -> some View {
        let d = km.map { FuelFormat.range($0, units: units) }
        return HomeMetric(label: label, value: d.map { "\($0.isUnderStep ? $0.step : $0.value)" } ?? "—", unit: d?.unit ?? "",
                          prefix: d.map { $0.isUnderStep ? "<" : "~" } ?? "", tint: d == nil ? HomeStyle.dim : tint, size: 38) { EmptyView() }
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func bar(_ level: Double?) -> some View {
        let reserve = Double(profile.reservePct) / 100, point = profile.refuelAt.fraction(reservePct: profile.reservePct)
        return GeometryReader { proxy in
            let w = proxy.size.width
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.07))
                Rectangle().fill(HomeStyle.coral.opacity(0.35)).frame(width: w * reserve)
                if let level {
                    Rectangle().fill(level <= reserve ? HomeStyle.coral : level < point ? Theme.brand : HomeStyle.mint)
                        .frame(width: w * min(max(level, 0), 1))
                }
                if profile.refuelAt != .reserve {
                    Rectangle().fill(Color.black).frame(width: 7).offset(x: w * point - 3.5)
                    Rectangle().fill(Theme.text).frame(width: 3).offset(x: w * point - 1.5)
                }
            }
            .clipShape(Capsule())
        }
        .frame(height: 22)
        .animation(reduceMotion ? nil : .snappy(duration: 0.4), value: level)
        .animation(reduceMotion ? nil : .snappy(duration: 0.4), value: profile.refuelAt)
        .accessibilityElement()
        .accessibilityLabel(Text("Tank"))
        .accessibilityValue(level.map { Text(verbatim: "\(Int(($0 * 100).rounded())) %") } ?? Text("no estimate yet"))
    }

    private func origin(_ symbol: String, _ text: Text) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: symbol).font(.system(size: 11, weight: .bold)).frame(width: 16).accessibilityHidden(true)
            text.homeFont(13.5)
        }
        .foregroundStyle(HomeStyle.muted)
    }

    private func level(_ e: FuelEstimate) -> Text {
        let p = e.tankFraction.map { "\(Int(($0 * 100).rounded())) %" } ?? ""
        switch e.levelSource {
        case .refuel: return Text("Tank at \(p), counted from your last refuel")
        case .gauge: return Text("Tank at \(p), counted from the level you set")
        case .dashRange: return Text("Tank at \(p), counted from what the bike showed")
        case .bikeLink: return e.bikePercent != nil ? Text("Tank at \(p): the bike says so") : Text("Tank at \(p), counted from the last level the bike gave")
        }
    }

    private func consumption(_ e: FuelEstimate) -> Text {
        switch e.kmPerLSource {
        case .learned, .learnedCapped: return Text("measured with your refuels")
        case .dash: return Text("from what your bike shows")
        case .seed, nil: return Text("still estimated")
        }
    }
}

/// Two or three large choices side by side.
private struct GarageChoice<Value: Hashable>: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let options: [Value]
    let selected: Value
    let title: (Value) -> Text
    let pick: (Value) -> Void

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 4)) : AnyLayout(HStackLayout(spacing: 4))
        layout {
            ForEach(options, id: \.self) { o in
                let isOn = o == selected
                Button { pick(o) } label: {
                    title(o)
                        .homeFont(15, .bold, limit: 1.4)
                        .foregroundStyle(isOn ? Color.black : HomeStyle.soft)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .padding(.horizontal, 6)
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .background(isOn ? Theme.brand : Color.clear, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .contentShape(Rectangle())
                }
                .buttonStyle(HomePressStyle())
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
        .padding(4)
        .homeTile(18, fill: HomeStyle.field)
        .sensoryFeedback(.selection, trigger: selected)
    }
}

private struct GarageExactRow: View {
    let symbol: String
    let title: Text
    let detail: Text

    var body: some View {
        HStack(spacing: 12) {
            PlanDisc(symbol: symbol)
            VStack(alignment: .leading, spacing: 2) {
                title.homeFont(16, .bold).foregroundStyle(Theme.text)
                detail.homeFont(13.5).foregroundStyle(HomeStyle.muted)
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: "chevron.right").font(.system(size: 14, weight: .bold)).foregroundStyle(HomeStyle.soft).accessibilityHidden(true)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(minHeight: 64)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}
