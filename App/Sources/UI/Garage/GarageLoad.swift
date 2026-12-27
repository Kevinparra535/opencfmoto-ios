// SPDX-License-Identifier: AGPL-3.0-or-later
// «Cómo vas» in the Garage (design «GarajeCarga»): what the rider and the passenger weigh, and how far a full tank goes
// alone, with a passenger, with luggage and with both. The row chosen is how the rider goes almost always; a plan can
// say otherwise («Cómo ir»). The weights stay on this phone (LoadProfile.swift).

import SwiftUI
import OpenCfMotoCore
import OpenCfMotoAppModel

/// − 78 kg + for the rider with their gear and for the passenger.
struct GarageWeightsCard: View {
    @Environment(AppModel.self) private var model
    let weights: RiderWeights

    var body: some View {
        VStack(spacing: 0) {
            row("person.fill", Text("You"), Text("With your gear"), kg: weights.riderKg, in: RiderWeights.riderRange) {
                RiderWeights(riderKg: $0, passengerKg: weights.passengerKg)
            }
            HomeStyle.line.frame(height: 1).padding(.horizontal, 14)
            row("person.2.fill", Text("Passenger"), Text("When you take one"), kg: weights.passengerKg, in: RiderWeights.passengerRange) {
                RiderWeights(riderKg: weights.riderKg, passengerKg: $0)
            }
        }
        .homeTile(22)
        .sensoryFeedback(.selection, trigger: weights)
    }

    private func row(_ symbol: String, _ title: Text, _ detail: Text, kg: Int, in range: ClosedRange<Int>,
                     changed: @escaping (Int) -> RiderWeights) -> some View {
        let shown = Text(verbatim: FuelUIText.weight(kg, model.fuel.units))
        func set(_ v: Int) { if range.contains(v) { model.fuel.setWeights(changed(v)) } }
        return HStack(spacing: 12) {
            PlanDisc(symbol: symbol)
            VStack(alignment: .leading, spacing: 2) {
                title.homeFont(16, .bold, limit: 1.4).foregroundStyle(Theme.text)
                detail.homeFont(13.5, limit: 1.4).foregroundStyle(HomeStyle.muted)
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            step("minus") { set(kg - 1) }.disabled(kg <= range.lowerBound)
            shown.homeFont(16.5, .heavy, limit: 1.25).monospacedDigit().foregroundStyle(Theme.text)
                .lineLimit(1).minimumScaleFactor(0.7).frame(width: 66)
            step("plus") { set(kg + 1) }.disabled(kg >= range.upperBound)
        }
        .padding(.leading, 14)
        .padding(.trailing, 10)
        .padding(.vertical, 8)
        .frame(minHeight: 66)
        // One control for VoiceOver: up and down change it.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title + Text(verbatim: ", ") + detail)
        .accessibilityValue(shown)
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: set(kg + 1)
            case .decrement: set(kg - 1)
            @unknown default: break
            }
        }
    }

    private func step(_ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .heavy))
                .foregroundStyle(Theme.text)
                .frame(width: 44, height: 44)
                .background(HomeStyle.tileHigh, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(HomePressStyle())
        .buttonRepeatBehavior(.enabled) // held down, it keeps counting
    }
}

/// The four ways of going, each with its share of the tank.
struct GarageLoadCard: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let state: FuelBikeState

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(RideLoad.all, id: \.self) { load in row(load) }
            Text("Touch the way you almost always ride: the range counts on it.")
                .homeFont(13)
                .foregroundStyle(HomeStyle.muted)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 4)
                .padding(.bottom, 8)
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .homeTile(22)
        .animation(reduceMotion ? nil : .snappy(duration: 0.35), value: state.weights)
        .animation(reduceMotion ? nil : .snappy(duration: 0.35), value: state.usualLoad)
        .sensoryFeedback(.selection, trigger: state.usualLoad)
    }

    private func row(_ load: RideLoad) -> some View {
        let isOn = load == state.usualLoad
        let km = state.fullRangeKm(load) ?? 0, solo = max(state.fullRangeKm(.solo) ?? 0, 1)
        let name = FuelUIText.loadName(load).homeFont(15, isOn ? .bold : .semibold, limit: 1.5)
            .foregroundStyle(isOn ? Theme.text : HomeStyle.soft)
        let figure = Text(verbatim: FuelUIText.distance(km, model.fuel.units)).homeFont(15.5, .heavy, limit: 1.5)
            .monospacedDigit().contentTransition(.numericText()).foregroundStyle(isOn ? Theme.brand : Theme.text)
        return Button {
            model.fuel.setUsualLoad(load, for: state.bikeId)
        } label: {
            Group {
                if typeSize >= .xxLarge {
                    VStack(spacing: 6) {
                        HStack { name; Spacer(minLength: 8); figure }
                        bar(km / solo, isOn)
                    }
                    .padding(.vertical, 6)
                } else {
                    HStack(spacing: 12) {
                        name.lineLimit(1).minimumScaleFactor(0.8).frame(width: 130, alignment: .leading)
                        bar(km / solo, isOn)
                        figure.lineLimit(1).frame(width: 64, alignment: .trailing)
                    }
                }
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(HomePressStyle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private func bar(_ share: Double, _ isOn: Bool) -> some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.06))
                Capsule().fill(isOn ? Theme.brand : Color(hex: 0x5A626E))
                    .frame(width: max(10, proxy.size.width * min(max(share, 0), 1)))
            }
        }
        .frame(height: 10)
        .accessibilityHidden(true)
    }
}
