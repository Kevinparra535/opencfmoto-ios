// SPDX-License-Identifier: AGPL-3.0-or-later
// Ported from OpenCfMoto (Android) GpxActivity.kt (hub search + rows), GpxDashUi.kt (search sheet,
// idle list, POI chips)
//
// Search results / idle suggestions of the Map hub (docs/spec/navigation-dash.md §7.3–§7.6, §14):
// POI chips ("near me" via Overpass), live results of the debounced query (NavigationModel),
// and when the query is empty the idle list: home, parked, favorites, markers, history (history
// without free-ride "mode" rows, parking rows and (0,0)). Row tap = route preview; the row menu /
// swipe actions offer Preview · Navigate · ★ Save · ＋ Marker · Set as home · Delete.

import SwiftUI
import OpenCfMotoCore
import OpenCfMotoAppModel

@MainActor
struct NavigateSearchPanel: View {
    @Environment(AppModel.self) private var model
    /// A POI chip search is showing (results without a typed query).
    let showingNearby: Bool
    /// A row was chosen (preview / navigate): the screen closes the panel.
    let onChosen: () -> Void
    let onChip: (PlaceSearch.PoiChip) -> Void
    /// Hands the place over instead of previewing the way to it (a stop of a plan): the rows then have no menu.
    var onPick: ((Place) -> Void)?
    /// Smaller while the keyboard is up.
    var maxHeight: CGFloat = 400

    var body: some View {
        let navigation = model.navigation
        let query = navigation.query.trimmingCharacters(in: .whitespacesAndNewlines)
        VStack(spacing: 0) {
            NavigatePoiChips(chips: navigation.poiChips, onTap: onChip)
                .padding(.horizontal, 12)
                .padding(.top, 10)
                .padding(.bottom, 4)
            list(query: query)
        }
        .frame(maxHeight: maxHeight)
        .background(Theme.surface.opacity(0.98), in: RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous)
            .strokeBorder(Theme.outline, lineWidth: 1))
    }

    private func list(query: String) -> some View {
        let navigation = model.navigation
        return List {
            if let error = navigation.lastError, !error.isEmpty, !navigation.isSearching {
                Section {
                    Label {
                        Text(verbatim: error)
                            .font(.subheadline)
                            .foregroundStyle(Theme.text)
                    } icon: {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(Theme.error)
                    }
                    .listRowBackground(Color.clear)
                }
            }

            if !query.isEmpty || showingNearby {
                resultSection(query: query)
            } else {
                idleSections
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .scrollDismissesKeyboard(.immediately)
        .environment(\.defaultMinListRowHeight, 44)
    }

    @ViewBuilder
    private func resultSection(query: String) -> some View {
        let navigation = model.navigation
        if navigation.results.isEmpty {
            Section {
                if navigation.isSearching {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("Searching…")
                            .foregroundStyle(Theme.textSecondary)
                    }
                    .listRowBackground(Color.clear)
                } else if showingNearby || query.count >= 2 {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("No results")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(Theme.text)
                        if !showingNearby {
                            Text("Try the name of the town, or paste a Google Maps link or coordinates.")
                                .font(.subheadline)
                                .foregroundStyle(Theme.textSecondary)
                                .multilineTextAlignment(.leading)
                        }
                    }
                    .padding(.vertical, 4)
                    .listRowBackground(Color.clear)
                } else {
                    Text("Type a place name")
                        .foregroundStyle(Theme.textSecondary)
                        .listRowBackground(Color.clear)
                }
            }
        } else {
            Section {
                ForEach(navigation.results, id: \.self) { place in
                    NavigatePlaceRow(place: place, onPick: onPick, onChosen: onChosen)
                }
            } header: {
                Group {
                    if isAlongRoad {
                        Text("Along your route")
                    } else if navigation.results.count == 1 {
                        Text("1 place")
                    } else {
                        Text("\(String(navigation.results.count)) places")
                    }
                }
                .foregroundStyle(Theme.textSecondary)
            }
        }
    }

    /// Every result is beside the plan's road.
    private var isAlongRoad: Bool {
        let navigation = model.navigation
        return navigation.searchArea?.road != nil && navigation.results.allSatisfy { navigation.resultsAlongM[$0] != nil }
    }

    @ViewBuilder
    private var idleSections: some View {
        let navigation = model.navigation
        let saved = [navigation.home, navigation.parked].compactMap { $0 }
        let history = navigation.history.filter {
            $0.category != "mode" && $0.category != "parking" && !($0.lat == 0 && $0.lon == 0)
        }
        if saved.isEmpty && navigation.favorites.isEmpty && navigation.markers.isEmpty && history.isEmpty {
            Section {
                Text("Search for a place or tap a category")
                    .foregroundStyle(Theme.textSecondary)
                    .listRowBackground(Color.clear)
            }
        }
        if !saved.isEmpty {
            Section("Home & parking") {
                ForEach(saved, id: \.self) { place in
                    NavigatePlaceRow(place: place, onPick: onPick, onChosen: onChosen)
                }
            }
        }
        if !navigation.favorites.isEmpty {
            Section("Favorites") {
                ForEach(navigation.favorites, id: \.self) { place in
                    NavigatePlaceRow(place: place, onPick: onPick, onChosen: onChosen)
                }
            }
        }
        if !navigation.markers.isEmpty {
            Section("Markers") {
                ForEach(navigation.markers, id: \.self) { place in
                    NavigatePlaceRow(place: place, onPick: onPick, onChosen: onChosen)
                }
            }
        }
        if !history.isEmpty {
            Section("History") {
                ForEach(history, id: \.self) { place in
                    NavigatePlaceRow(place: place, onPick: onPick, onChosen: onChosen)
                }
            }
        }
    }
}

/// One place in the result / suggestion list.
@MainActor
struct NavigatePlaceRow: View {
    @Environment(AppModel.self) private var model
    let place: Place
    var onPick: ((Place) -> Void)?
    let onChosen: () -> Void

    var body: some View {
        let navigation = model.navigation
        let isSaved = NavigatePlaceStatus.isSaved(place, in: navigation)
        HStack(spacing: 8) {
            Button {
                // Navigating elsewhere: as a stop or the new destination.
                if let onPick { onPick(place) } else { navigation.previewStop(place) }
                onChosen()
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: NavigateIcons.place(place.category))
                        .font(.body)
                        .foregroundStyle(Theme.brand)
                        .frame(width: 28)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: place.name)
                            .font(.body.weight(.semibold))
                            .foregroundStyle(Theme.text)
                            .multilineTextAlignment(.leading)
                            .lineLimit(2)
                        if !place.subtitle.isEmpty {
                            Text(verbatim: place.subtitle)
                                .font(.caption)
                                .foregroundStyle(Theme.textSecondary)
                                .multilineTextAlignment(.leading)
                                .lineLimit(2)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    if let km = alongText {
                        Label {
                            Text(verbatim: km)
                        } icon: {
                            Image(systemName: "road.lanes")
                        }
                        .labelStyle(.titleAndIcon)
                        .font(.caption.weight(.semibold).monospacedDigit())
                        .foregroundStyle(Theme.brand)
                        .accessibilityLabel(Text("On your route at \(km)"))
                    } else if let distance = distanceText {
                        Text(verbatim: distance)
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(Theme.textSecondary)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .accessibilityHint(onPick == nil ? Text("Shows the route preview") : Text("Adds it to the route"))

            if onPick == nil { actions(isSaved: isSaved) }
        }
        .listRowBackground(Color.clear)
        .swipeActions(edge: .leading, allowsFullSwipe: true) {
            if onPick == nil {
                Button {
                    navigation.navigate(to: place)
                    onChosen()
                } label: {
                    Label("Navigate", systemImage: "location.fill")
                }
                .tint(Theme.brand)
            }
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            if onPick == nil {
                if isSaved {
                    Button(role: .destructive) {
                        navigation.delete(place)
                    } label: {
                        Label("Delete", systemImage: "trash")
                    }
                }
                Button {
                    navigation.saveFavorite(place)
                } label: {
                    Label("★ Save", systemImage: "star.fill")
                }
                .tint(Theme.busy)
            }
        }
    }

    private func actions(isSaved: Bool) -> some View {
        let navigation = model.navigation
        return Menu {
            Button {
                navigation.previewStop(place) // navigating elsewhere: as a stop or the new destination
                onChosen()
            } label: {
                Label("Preview", systemImage: "point.topleft.down.to.point.bottomright.curvepath")
            }
            Button {
                navigation.navigate(to: place)
                onChosen()
            } label: {
                Label("Navigate", systemImage: "location.fill")
            }
            Button("★ Save") { navigation.saveFavorite(place) }
            Button("＋ Marker") { navigation.addMarker(place) }
            Button {
                navigation.setHome(place)
            } label: {
                Label("Set as home", systemImage: "house")
            }
            if isSaved {
                Button(role: .destructive) {
                    navigation.delete(place)
                } label: {
                    Label("Delete", systemImage: "trash")
                }
            }
        } label: {
            Image(systemName: "ellipsis.circle")
                .font(.title3)
                .foregroundStyle(Theme.textSecondary)
                .frame(minWidth: 44, minHeight: 44)
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(Text("Place actions"))
    }

    /// Where a plan's road passes it, from the start.
    private var alongText: String? {
        guard onPick != nil, let m = model.navigation.resultsAlongM[place] else { return nil }
        return NavigateGeometry.distanceText(m, units: model.settings.current.map.units)
    }

    /// Straight-line distance from the rider, except for POI results whose subtitle already has it.
    private var distanceText: String? {
        let navigation = model.navigation
        if navigation.poiChips.contains(where: { $0.label == place.category }) { return nil }
        let origin = navigation.snapshot.puck ?? model.ride.lastFix?.point
        guard let meters = NavigateGeometry.distance(from: origin, to: place) else { return nil }
        return NavigateGeometry.distanceText(meters, units: model.settings.current.map.units)
    }
}

/// "Near me" category chips (Fuel, Cafe, Food, Parking, Hotel, ATM, Hospital, Viewpoint).
struct NavigatePoiChips: View {
    let chips: [PlaceSearch.PoiChip]
    let onTap: (PlaceSearch.PoiChip) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(chips, id: \.self) { chip in
                    Button {
                        onTap(chip)
                    } label: {
                        Label {
                            Text(LocalizedStringKey(chip.label))
                        } icon: {
                            Image(systemName: NavigateIcons.chip(chip))
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.text)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(Theme.surfaceHigh, in: Capsule())
                        .overlay(Capsule().strokeBorder(Theme.outline, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint(Text("Finds places of this kind near you"))
                }
            }
            .padding(.horizontal, 2)
            .padding(.vertical, 2)
        }
    }
}
