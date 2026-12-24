// SPDX-License-Identifier: AGPL-3.0-or-later
// A place picked in «Lugares» while navigating somewhere else (docs/spec/deck.md, «Lugares»): on the way as a
// stop, or instead of the destination. The two options, with their arrival times, are rows: tapping one shows
// that trip on the dash. Nothing changes until «Añadir parada» or «Cambiar destino» (which the dash asks first).

import SwiftUI
import OpenCfMotoAppModel
import OpenCfMotoCore

struct DeckStopPanel: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let choice: DeckStopChoice

    var body: some View {
        let units = model.fuel.units
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 14) {
                Image(systemName: "mappin.circle.fill")
                    .font(.system(size: 30, weight: .bold))
                    .foregroundStyle(Theme.brand)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: choice.place)
                        .font(.system(size: 34, weight: .heavy))
                        .foregroundStyle(Theme.text)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                    Group {
                        if let m = choice.toPlaceM, let sec = choice.toPlaceSec {
                            Text("\(DeckFormat.distance(m, units)) · \(DeckFormat.duration(Int(sec))) from here")
                        } else {
                            Text("Getting the routes…")
                        }
                    }
                    .font(.title3.weight(.medium))
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                }
            }
            .padding(.bottom, 22)
            VStack(spacing: 12) {
                option(0, symbol: "mappin.and.ellipse", title: Text("As a stop")) {
                    Text("then on to \(choice.destination)")
                    if let arrive = choice.viaArrival {
                        HStack(spacing: 0) {
                            Text("arrive ") + Text(verbatim: arrive).foregroundStyle(Theme.text).bold()
                            if let extra = choice.viaExtraSec, extra >= 60 {
                                Text(verbatim: " · +\(DeckFormat.duration(Int(extra)))")
                            }
                        }
                    }
                }
                option(1, symbol: "arrow.left.arrow.right", title: Text("As the destination")) {
                    HStack(spacing: 0) {
                        Text("drops \(choice.destination)")
                        if let arrive = choice.directArrival {
                            Text(verbatim: " · ") + Text("arrive ") + Text(verbatim: arrive).foregroundStyle(Theme.text).bold()
                        }
                    }
                }
            }
            Spacer(minLength: 12)
            Text("The dash previews the new route before anything changes.")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .animation(reduceMotion ? nil : .snappy(duration: 0.25), value: choice.selected)
    }

    /// One way to take the place: selected = the trip the dash shows (an amber outline).
    private func option<Lines: View>(_ index: Int, symbol: String, title: Text,
                                     @ViewBuilder lines: () -> Lines) -> some View {
        let selected = choice.selected == index
        return Button {
            DeckHaptics.select()
            model.deck.perform(.stopOption(index))
        } label: {
            HStack(spacing: 16) {
                Image(systemName: symbol)
                    .font(.system(size: 28, weight: .bold))
                    .foregroundStyle(index == 0 ? Theme.brand : Theme.text)
                    .frame(width: 40)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    title
                        .font(.title3.weight(.bold))
                        .foregroundStyle(Theme.text)
                    lines()
                        .font(.body.weight(.medium))
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.background.opacity(0.6), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(Theme.brand.opacity(selected ? 0.55 : 0), lineWidth: 2.5)
            }
            .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(choice.loading)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
