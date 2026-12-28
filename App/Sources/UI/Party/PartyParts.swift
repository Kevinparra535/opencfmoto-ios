// SPDX-License-Identifier: AGPL-3.0-or-later
// What «Rodada» and «Sumar una moto» share: the words of a card, its row, and how a bike goes this time.

import SwiftUI
import OpenCfMotoCore
import OpenCfMotoAppModel

/// The tabs of «Sumar una moto».
enum PartyAddTab: CaseIterable { case scan, byHand, mine }

enum PartyText {
    static func km(_ km: Double, _ units: MapUnits) -> String { FuelUIText.distance(km, units) }

    /// «La 450CL-C» in a sentence of its own.
    static func name(_ bike: PartyModel.Bike) -> Text {
        switch (bike.isMine, bike.name.isEmpty) {
        case (true, true): return Text("Your bike")
        case (true, false): return Text("Your \(bike.name)")
        case (false, true): return Text("A bike")
        case (false, false): return Text(verbatim: bike.name)
        }
    }

    static func name(_ card: BikeCard) -> Text { card.name.isEmpty ? Text("A bike") : Text(verbatim: card.name) }

    /// «Rinde 370 km · sin pasajero ni maletas».
    static func goes(_ rangeKm: Int, _ load: RideLoad, _ units: MapUnits) -> Text {
        Text("Goes \(km(Double(rangeKm), units))") + Text(verbatim: " \u{00B7} ") + riding(load)
    }

    /// How a bike goes, said of anybody's: never «you».
    static func riding(_ load: RideLoad) -> Text {
        load.passenger || load.luggage ? FuelUIText.riding(load) : Text("no passenger, no luggage")
    }

    static func bikes(_ n: Int) -> Text { n == 1 ? Text("1 bike") : Text("\(n) bikes") }
}

/// A card as it is seen before it joins, or among the ones of before.
struct PartyCardRow: View {
    @Environment(AppModel.self) private var model
    let card: BikeCard
    var isOn = false
    /// The mint tick of a card just read.
    var isFound = false

    var body: some View {
        HStack(spacing: 13) {
            MainBrandMark(height: 17)
                .foregroundStyle(isOn || isFound ? Theme.brand : HomeStyle.soft)
                .frame(width: 44, height: 44)
                .background((isOn || isFound ? Theme.brand : HomeStyle.soft).opacity(0.17), in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                PartyText.name(card).homeFont(17, .bold).foregroundStyle(Theme.text)
                PartyText.goes(card.rangeKm, card.load, model.fuel.units).homeFont(13.5).foregroundStyle(HomeStyle.muted)
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            if isOn || isFound {
                Image(systemName: "checkmark").font(.system(size: 17, weight: .heavy)).foregroundStyle(isFound ? HomeStyle.mint : Theme.brand)
                    .accessibilityHidden(true)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(minHeight: 66)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// «Pasajero» and «Maletas», each on its own.
struct PartyLoadChips: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let load: RideLoad
    let change: (RideLoad) -> Void

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
        layout {
            chip("person.2.fill", Text("Passenger"), isOn: load.passenger) { change(RideLoad(passenger: !load.passenger, luggage: load.luggage)) }
            chip("suitcase.fill", Text("Luggage"), isOn: load.luggage) { change(RideLoad(passenger: load.passenger, luggage: !load.luggage)) }
        }
        .sensoryFeedback(.selection, trigger: load)
    }

    private func chip(_ symbol: String, _ title: Text, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 9) {
                Image(systemName: symbol).font(.system(size: 14, weight: .bold)).accessibilityHidden(true)
                title.homeFont(15, .bold, limit: 1.4).lineLimit(1).minimumScaleFactor(0.7)
            }
            .foregroundStyle(isOn ? Theme.brand : HomeStyle.soft)
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: 48)
            .homeTile(16, fill: isOn ? Color(hex: 0x17130A) : HomeStyle.tile, line: isOn ? Theme.brand : HomeStyle.line, lineWidth: isOn ? 1.5 : 1)
            .contentShape(Rectangle())
        }
        .buttonStyle(HomePressStyle())
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// The road from end to end, a pump where the group refuels and how far apart they are.
struct PartyLine: View {
    @Environment(AppModel.self) private var model
    let legsKm: [Double]
    private let ring: CGFloat = 32, inset: CGFloat = 20

    var body: some View {
        GeometryReader { proxy in
            let w = max(1, proxy.size.width - 2 * inset)
            let marks = self.marks(over: w)
            ZStack(alignment: .topLeading) {
                Capsule().fill(Theme.brand).frame(width: w, height: 5).offset(x: inset, y: (ring - 5) / 2)
                ForEach([0, marks.count - 1], id: \.self) { i in
                    Circle().fill(Color(hex: 0xF4F1EA)).frame(width: 11, height: 11)
                        .padding(4).background(.black, in: Circle())
                        .position(x: marks[i], y: ring / 2)
                }
                ForEach(1 ..< max(1, marks.count - 1), id: \.self) { i in
                    // Many of them, or close together: smaller, so they do not hide one another.
                    let small = min(marks[i] - marks[i - 1], marks[i + 1] - marks[i]) < ring + 4
                    Circle().fill(Color(hex: 0x17130A)).strokeBorder(Theme.brand, lineWidth: 2)
                        .overlay {
                            if !small { Image(systemName: "fuelpump.fill").font(.system(size: 13, weight: .bold)).foregroundStyle(Theme.brand) }
                        }
                        .frame(width: small ? 16 : ring, height: small ? 16 : ring)
                        .position(x: marks[i], y: ring / 2)
                }
                ForEach(legsKm.indices, id: \.self) { i in
                    let room = marks[i + 1] - marks[i]
                    if room >= 46 {
                        Text(verbatim: PartyText.km(legsKm[i], model.fuel.units))
                            .homeFont(13, .bold, limit: 1.2)
                            .monospacedDigit()
                            .foregroundStyle(HomeStyle.soft)
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                            .frame(width: room - 4)
                            .position(x: (marks[i] + marks[i + 1]) / 2, y: ring + 13)
                    }
                }
            }
        }
        .frame(height: ring + 26)
        .accessibilityHidden(true) // the list under it says the same
    }

    private func marks(over width: CGFloat) -> [CGFloat] {
        let total = max(legsKm.reduce(0, +), 1)
        var along = 0.0, out: [CGFloat] = [inset]
        for km in legsKm {
            along += km
            out.append(inset + width * CGFloat(along / total))
        }
        return out
    }
}
