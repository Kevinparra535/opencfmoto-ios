// SPDX-License-Identifier: AGPL-3.0-or-later
// The trip pack (navigation-dash.md §15 «Trip pack») on the phone's route card: a ring that fills while the map,
// the speed limits and the stations along the route are stored, then a check when the ride can go on with no
// coverage. Small and quiet: one line, no buttons; Reduce Motion drops the animations.

import SwiftUI
import OpenCfMotoAppModel

struct TripPackStatus: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let pack = model.tripPack
        if pack.status != .idle {
            HStack(alignment: .center, spacing: 10) {
                ring(pack)
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 6) {
                        Text(title(pack))
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(pack.status == .partial ? Theme.busy : Theme.text)
                            .contentTransition(.opacity)
                        if pack.status == .preparing {
                            Text(verbatim: "\(Int((pack.fraction * 100).rounded())) %")
                                .font(.footnote.weight(.semibold))
                                .monospacedDigit()
                                .foregroundStyle(Theme.brand)
                                .contentTransition(.numericText())
                        }
                    }
                    if let detail = detail(pack) {
                        Text(detail)
                            .font(.caption)
                            .foregroundStyle(Theme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 0)
            }
            .animation(reduceMotion ? nil : .spring(duration: 0.45, bounce: 0.25), value: pack.status)
            .accessibilityElement(children: .combine)
            .transition(.opacity.combined(with: .move(edge: .top)))
        }
    }

    @ViewBuilder
    private func ring(_ pack: TripPackModel) -> some View {
        let done = pack.status == .ready
        ZStack {
            Circle()
                .stroke(Theme.textSecondary.opacity(0.25), lineWidth: 3)
            Circle()
                .trim(from: 0, to: done ? 1 : max(0.04, pack.fraction))
                .stroke(done ? Theme.live : (pack.status == .partial ? Theme.busy : Theme.brand),
                        style: StrokeStyle(lineWidth: 3, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(reduceMotion ? nil : .easeOut(duration: 0.6), value: pack.fraction)
            if done {
                Image(systemName: "checkmark")
                    .font(.system(size: 10, weight: .heavy))
                    .foregroundStyle(Theme.live)
                    .transition(.scale(scale: 0.3).combined(with: .opacity))
            } else if pack.status == .partial {
                Image(systemName: "wifi.slash")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(Theme.busy)
            }
        }
        .frame(width: 22, height: 22)
        .accessibilityHidden(true)
    }

    private func title(_ pack: TripPackModel) -> LocalizedStringKey {
        switch pack.status {
        case .idle, .preparing:
            return "Saving the trip for offline use…"
        case .ready:
            return "Ready to ride with no signal"
        case .partial:
            return "Part of the trip is saved · retrying"
        }
    }

    private func detail(_ pack: TripPackModel) -> LocalizedStringKey? {
        if pack.mapRefused {
            return "Speed limits and stations saved. The map isn't: its source doesn't allow downloading ahead. Choose Stadia Maps in Settings › Dash map tiles to keep it."
        }
        switch pack.status {
        case .preparing: return "Map, speed limits and fuel stations along the route"
        case .partial: return "Without coverage, the map shows what was saved"
        default: return nil
        }
    }
}
