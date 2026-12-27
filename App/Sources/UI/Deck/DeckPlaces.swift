// SPDX-License-Identifier: AGPL-3.0-or-later
// «Lugares» (docs/spec/deck.md): change where the ride goes without leaving the deck. Left, the trip now — where
// it goes, what is left, the road's shape — with Recalculate and End route. Right, the places: home, the
// favourites, «Cerca de ti» (fuel, food, coffee: one tap searches around the rider) and the recent ones. A place
// opens the dash's route preview, as the bike's own menu does: nothing changes until Go.

import SwiftUI
import UIKit
import OpenCfMotoAppModel
import OpenCfMotoCore

struct DeckPlacesView: View {
    let places: DeckPlaces
    let listWidth: CGFloat

    var body: some View {
        HStack(spacing: 12) {
            DeckPlacesTrip(trip: places.trip)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            DeckPlacesList(places: places)
                .frame(width: listWidth)
        }
    }
}

@MainActor
private func deckAct(_ model: AppModel, _ action: DeckAction) {
    DeckHaptics.tap()
    model.deck.perform(action)
}

// MARK: - The trip now

private struct DeckPlacesTrip: View {
    @Environment(AppModel.self) private var model
    let trip: DeckPlaces.Trip?

    var body: some View {
        let units = model.fuel.units
        VStack(alignment: .leading, spacing: 0) {
            if let trip {
                Text("On the way to")
                    .modifier(DeckSectionLabel())
                HStack(spacing: 14) {
                    Image(systemName: "flag.fill")
                        .font(.system(size: 28, weight: .bold))
                        .foregroundStyle(Theme.brand)
                        .accessibilityHidden(true)
                    Text(verbatim: trip.destination)
                        .font(.system(size: 36, weight: .bold))
                        .foregroundStyle(Theme.text)
                        .lineLimit(1)
                        .minimumScaleFactor(0.55)
                }
                .padding(.top, 8)
                HStack(spacing: 8) {
                    DeckTripStat(label: Text("To go"), value: trip.remainingM.map { HomeText.distance($0, units) } ?? "—")
                    DeckTripStat(label: Text("Time"), value: trip.etaSec.map { DeckFormat.duration($0) } ?? "—")
                    DeckTripStat(label: Text("Arrive"), value: NavFormat.formatArrival(trip.etaSec), tint: Theme.brand)
                }
                .padding(.top, 16)
                if trip.stops.isEmpty {
                    DeckPlacesShape()
                        .frame(maxHeight: .infinity)
                        .padding(.vertical, 12)
                } else {
                    DeckPlacesStops(stops: trip.stops)
                        .frame(maxHeight: .infinity, alignment: .top)
                        .padding(.vertical, 12)
                }
                HStack(spacing: 10) {
                    DeckTripButton(title: Text("Recalculate"), caution: false) { deckAct(model, .recalc) }
                    DeckTripButton(title: Text("End route"), caution: true) { deckAct(model, .endRoute) }
                }
                .frame(height: 66)
            } else {
                Text("Where to?")
                    .modifier(DeckSectionLabel())
                Spacer(minLength: 0)
                Image(systemName: "mappin.and.ellipse")
                    .font(.system(size: 44, weight: .semibold))
                    .foregroundStyle(Theme.brand)
                    .accessibilityHidden(true)
                Text("Pick a place on the right.")
                    .font(.system(size: 26, weight: .bold))
                    .foregroundStyle(Theme.text)
                    .padding(.top, 14)
                Spacer(minLength: 0)
                Text("The dash previews the route before anything changes.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.textSecondary)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    }
}

/// The stops on the way, in riding order: the next one amber, each with its own «Quitar». A removed stop only asks
/// the route again; adding it back is a tap in the list on the right.
private struct DeckPlacesStops: View {
    @Environment(AppModel.self) private var model
    let stops: [Place]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Stops on the way")
                .modifier(DeckSectionLabel())
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 8) {
                    ForEach(Array(stops.enumerated()), id: \.offset) { i, stop in
                        HStack(spacing: 12) {
                            Text(verbatim: "\(i + 1)")
                                .font(.system(size: 17, weight: .heavy, design: .rounded))
                                .foregroundStyle(i == 0 ? Color.black : Theme.text)
                                .frame(width: 32, height: 32)
                                .background(i == 0 ? Theme.brand : Theme.surface, in: Circle())
                                .accessibilityHidden(true)
                            Text(verbatim: stop.name)
                                .font(.system(size: 21, weight: .semibold))
                                .foregroundStyle(Theme.text)
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                            Spacer(minLength: 6)
                            Button {
                                deckAct(model, .removeStop(i))
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 18, weight: .bold))
                                    .foregroundStyle(Theme.textSecondary)
                                    .frame(width: 52, height: 52)
                                    .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(Text("Remove stop \(stop.name)"))
                        }
                        .padding(.leading, 10)
                        .padding(.vertical, 4)
                        .padding(.trailing, 4)
                        .background(Theme.surfaceHigh, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    }
                }
            }
        }
    }
}

private struct DeckSectionLabel: ViewModifier {
    func body(content: Content) -> some View {
        content
            .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
            .tracking(1.8)
            .textCase(.uppercase)
            .foregroundStyle(Theme.textSecondary)
            .lineLimit(1)
    }
}

private struct DeckTripStat: View {
    let label: Text
    let value: String
    var tint: Color = Theme.text

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            label
                .font(.system(size: 11.5, weight: .semibold))
                .textCase(.uppercase)
                .foregroundStyle(Theme.textSecondary)
            // Three of them in a third of the deck: «183 km» and «5 h 10» whole before big.
            Text(verbatim: value)
                .font(.system(size: 25, weight: .bold))
                .tracking(-0.5)
                .monospacedDigit()
                .foregroundStyle(tint)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.45)
        .padding(.horizontal, 9)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(hex: 0x11151A), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

private struct DeckTripButton: View {
    let title: Text
    let caution: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            title
                .font(.system(size: 19, weight: .bold))
                .foregroundStyle(caution ? Theme.error : Theme.text)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .padding(.horizontal, 10)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(caution ? Theme.error.opacity(0.16) : Color(hex: 0x11151A),
                            in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
        .buttonStyle(DeckPlacesPressStyle())
    }
}

/// The road's shape: the altitude line in amber, the rider on it, and where it tops out.
private struct DeckPlacesShape: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let eco = model.deck.eco
        let units = model.fuel.units
        if let profile = eco.chartProfile {
            VStack(alignment: .leading, spacing: 8) {
                Canvas { ctx, size in
                    let points = profile.points
                    guard points.count >= 2 else { return }
                    let lo = points.map(\.elevationM).min() ?? 0
                    let hi = max((points.map(\.elevationM).max() ?? 1), lo + 60)
                    let w = Double(size.width), h = Double(size.height)
                    func pt(_ p: DashEco.ProfilePoint) -> CGPoint {
                        let k: Double = (p.elevationM - lo) / (hi - lo)
                        return CGPoint(x: w * p.fraction, y: 6 + (h - 12) * (1 - k))
                    }
                    var line = Path()
                    line.move(to: pt(points[0]))
                    for p in points.dropFirst() { line.addLine(to: pt(p)) }
                    var area = line
                    area.addLine(to: CGPoint(x: size.width, y: size.height))
                    area.addLine(to: CGPoint(x: 0, y: size.height))
                    area.closeSubpath()
                    ctx.fill(area, with: .color(Theme.brand.opacity(0.14)))
                    ctx.stroke(line, with: .color(Theme.brand), style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                    let done = profile.doneFraction
                    let after = points.first { $0.fraction >= done } ?? points[points.count - 1]
                    let before = points.last { $0.fraction <= done } ?? points[0]
                    let k = after.fraction > before.fraction ? (done - before.fraction) / (after.fraction - before.fraction) : 0
                    let e = before.elevationM + (after.elevationM - before.elevationM) * k
                    let c = pt(DashEco.ProfilePoint(fraction: done, elevationM: e, tempC: nil, wet: false))
                    ctx.fill(Path(ellipseIn: CGRect(x: c.x - 7, y: c.y - 7, width: 14, height: 14)), with: .color(Theme.text))
                }
                .accessibilityHidden(true)
                if let caption = caption(units) {
                    Text(verbatim: caption)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
            }
        } else {
            Color.clear
        }
    }

    /// «Punto más alto 2.940 m a 21 km · 9 °C».
    private func caption(_ units: MapUnits) -> String? {
        guard let high = model.deck.eco.insights?.highest, let e = high.elevationM else { return nil }
        let v = DashEcoFormat.altitude(e, imperial: units == .imperial, language: DeckFormat.language)
        let alt = "\(v.value) \(v.unit)"
        let ahead = DeckFormat.distance(high.inM, units)
        var text = String(localized: "Highest point \(alt) in \(ahead)")
        if let t = high.tempC { text += " · " + DeckFormat.temperature(t, units) }
        return text
    }
}

// MARK: - The places

private struct DeckPlacesList: View {
    @Environment(AppModel.self) private var model
    let places: DeckPlaces

    var body: some View {
        let units = model.fuel.units
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                if case .nearby = places.list {
                    DeckPill(symbol: "chevron.backward", title: Text("Back")) { deckAct(model, .placesBack) }
                }
                title
                    .font(.system(size: 28, weight: .bold))
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Spacer(minLength: 4)
                DeckPill(symbol: "xmark", title: Text("Close")) { deckAct(model, .closePlaces) }
            }
            .frame(height: 48)
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 10) {
                    switch places.list {
                    case .saved:
                        ForEach(places.rows) { row in DeckPlaceRow(row: row, units: units) }
                        if !places.nearbyChips.isEmpty {
                            Text("Near you").modifier(DeckSectionLabel()).padding(.top, 6).padding(.leading, 6)
                            HStack(spacing: 10) {
                                ForEach(Array(places.nearbyChips.indices), id: \.self) { i in
                                    DeckNearbyChip(index: i) { deckAct(model, .nearby(i)) }
                                }
                            }
                        }
                        if !places.recents.isEmpty {
                            Text("Recent").modifier(DeckSectionLabel()).padding(.top, 6).padding(.leading, 6)
                            ForEach(places.recents) { row in DeckPlaceRow(row: row, units: units) }
                        }
                    case let .nearby(_, searching):
                        if places.rows.isEmpty {
                            HStack(spacing: 12) {
                                if searching {
                                    ProgressView().tint(Theme.brand)
                                    Text("Searching…")
                                } else {
                                    Image(systemName: "mappin.slash")
                                    Text(verbatim: model.navigation.lastError ?? String(localized: "Nothing found nearby"))
                                }
                            }
                            .font(.headline)
                            .foregroundStyle(Theme.textSecondary)
                            .frame(maxWidth: .infinity, minHeight: 120)
                        } else {
                            ForEach(places.rows) { row in DeckPlaceRow(row: row, units: units) }
                        }
                    }
                }
            }
            .scrollIndicators(.hidden)
        }
    }

    private var title: Text {
        if case let .nearby(chip, _) = places.list,
           let i = places.nearbyChips.firstIndex(of: chip) ?? DeckModel.nearbyChips.firstIndex(of: chip) {
            return Text(verbatim: DeckLabels.nearbyTitle(i))
        }
        return Text("Places")
    }
}

private struct DeckPlaceRow: View {
    @Environment(AppModel.self) private var model
    let row: DeckPlaces.Row
    let units: MapUnits

    var body: some View {
        Button {
            deckAct(model, row.action)
        } label: {
            HStack(spacing: 16) {
                Image(systemName: symbol)
                    .font(.system(size: 24, weight: .bold))
                    .foregroundStyle(row.kind == .recent ? Theme.textSecondary : Theme.brand)
                    .frame(width: 34)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: name)
                        .font(.system(size: 21, weight: .bold))
                        .foregroundStyle(Theme.text)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    if let m = row.distanceM {
                        Text("\(DeckFormat.distance(m, units)) away")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(Theme.textSecondary)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.right")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(Theme.textSecondary)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 18)
            .frame(maxWidth: .infinity, minHeight: 68, alignment: .leading)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
        .buttonStyle(DeckPlacesPressStyle())
    }

    private var symbol: String {
        switch row.kind {
        case .home: return "house.fill"
        case .favorite: return "star.fill"
        case .recent: return "clock"
        case .result: return "mappin.circle.fill"
        }
    }

    private var name: String {
        if row.kind == .home, row.place.name.isEmpty { return String(localized: "Home") }
        return row.place.name
    }
}

private struct DeckNearbyChip: View {
    let index: Int
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: DeckLabels.nearbySymbol(index))
                    .font(.system(size: 24, weight: .bold))
                    .foregroundStyle(Theme.brand)
                    .accessibilityHidden(true)
                Text(verbatim: DeckLabels.nearbyTitle(index))
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity, minHeight: 72)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
        .buttonStyle(DeckPlacesPressStyle())
    }
}

private struct DeckPill: View {
    let symbol: String
    let title: Text
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: symbol).font(.system(size: 16, weight: .bold))
                title.font(.system(size: 18, weight: .bold)).lineLimit(1)
            }
            .foregroundStyle(Theme.text)
            .padding(.horizontal, 18)
            .frame(minHeight: 48)
            .background(Theme.surfaceHigh, in: Capsule())
        }
        .buttonStyle(DeckPlacesPressStyle())
    }
}

private struct DeckPlacesPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .brightness(configuration.isPressed ? -0.1 : 0)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
    }
}
