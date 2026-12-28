// SPDX-License-Identifier: AGPL-3.0-or-later
// Ported from OpenCfMoto (Android) GpxActivity.kt (map hub search / places / GPX import),
// MainActivity.kt (debounced live suggestions, "type on phone")
//
// WAVE-2 SKELETON — owner: logic-data. The PUBLIC SURFACE below is the contract the SwiftUI layer
// codes against: implement the bodies, add private helpers / new files freely, add new public
// members only if needed (report them), never rename or remove existing public members.
//
// Phone-side navigation (Map hub, docs/spec/navigation-dash.md §7–§11, app-features §7.5.7).
// There is ONE `NavigationSession` (core.navigation): the phone screens and the dash both reflect
// its snapshots, so a preview opened on the phone appears on the dash and vice-versa.
//
// Behaviour to implement:
// - `snapshot` mirrors `core.navigation` snapshots (subscribe once; hop to the main actor; keep
//   only the newest). `NavEffect.toast` → `toast` (auto-clear after ~2.5 s); `.placesChanged` →
//   refresh `favorites/markers/history/home/parked`. `.speak` is handled by RideModel, not here.
// - `query` setter: debounce 350 ms, ≥ 2 characters → `core.navigation.searchPlaces` → `results`
//   (`isSearching` while in flight; cancel stale requests). Empty query → clear results.
// - `searchNearby(chip)` → `core.navigation.searchNearby`.
// - `loadGpx(data:fileName:)` → `core.navigation.loadGpx(data:fileName:)`; errors → `lastError`.
// - UI/UX P0 (UX-17): `previewGpx(data:fileName:)` parses an opened / picked GPX file into
//   `pendingGpx` and changes nothing else; `followPendingGpx()` («Seguir este track») loads it,
//   `cancelPendingGpx()` («Cancelar») drops it. A route being navigated is never replaced silently.
// - `typeOnPhoneRequested` is set by RideModel when the dash asks the rider to type on the phone
//   (DashIntent.typeOnPhone / openSearch); the Navigate screen focuses its search field and calls
//   `acknowledgeTypeOnPhone()`.
//
// Implementation notes:
// - Snapshots / effects come from the session's multi-subscriber streams (`snapshots()` /
//   `effects()`), so this model never takes the single handler slots other models may use.
// - Places lists also follow every PlacesStore write (map-data import, phone list actions,
//   dash actions) through a PlacesStore change listener, coalesced and delivered asynchronously
//   on the main actor (never inside the session's state lock).
// - One search at a time: a new query / chip / Go cancels the previous request, and results of a
//   stale request are dropped (generation token). Queries shorter than 2 characters clear the
//   results (Android shows the idle list then).
// - GPX files up to 1 MiB are parsed synchronously (`lastError` is set when `loadGpx` returns);
//   bigger files are parsed and loaded off the main actor.
// - The phone's arrive card runs the session's own arrive actions (`dismissArrival`,
//   `arrivalParkHere`), so Done / Park here / Find parking behave exactly like on the dash.

import Foundation
import Observation
import OpenCfMotoCore

@MainActor
@Observable
public final class NavigationModel {
    @ObservationIgnored let core: AppCore

    /// Latest navigation snapshot (mode, destination, route, progress, cue, preview, arrival…).
    public private(set) var snapshot: NavSnapshot
    /// The snapshot changed (the refuel plan follows the route and the progress).
    @ObservationIgnored var onSnapshotChange: (() -> Void)?
    /// Search text (setting it runs the debounced search).
    public var query: String = "" {
        didSet { queryChanged() }
    }
    public private(set) var results: [Place] = []
    public private(set) var isSearching = false
    /// The search is for a plan: near its last place and along its road (the plan's search sheet sets it).
    public var searchArea: SearchArea?
    /// Metres along the plan's road to the results beside it.
    public private(set) var resultsAlongM: [Place: Double] = [:]
    /// POI quick searches (Fuel, Cafe, Food, Parking, …).
    public let poiChips: [PlaceSearch.PoiChip] = PlaceSearch.poiChips
    public private(set) var favorites: [Place] = []
    public private(set) var markers: [Place] = []
    public private(set) var history: [Place] = []
    public private(set) var home: Place?
    public private(set) var parked: Place?
    /// Transient status line (NavEffect.toast), auto-cleared.
    public private(set) var toast: String?
    /// Last user-facing error (search failed, GPX unreadable…).
    public private(set) var lastError: String?
    /// The dash asked to type the search on the phone.
    public private(set) var typeOnPhoneRequested = false
    /// ADDITION (UI/UX P0, UX-17): an opened / picked GPX track waiting for «Seguir este track» or
    /// «Cancelar» (the Map hub shows it as a preview). Nothing changed yet.
    public private(set) var pendingGpx: GpxPreview?
    /// ADDITION (review PH-1): the Map hub shows `pendingGpx`'s card right now (the screen sets it). An opened
    /// track holds back the «Modo bolsillo» offer only while its question is on screen: one left behind (Back
    /// out of the hub, or under the Dash view or pocket mode) must not block the offer for the rest of the ride.
    public var isGpxPreviewOnScreen = false

    // Tunables (tests shorten them).
    /// Live-suggestion debounce (Android 350 ms).
    @ObservationIgnored var searchDebounce: TimeInterval = 0.35
    /// «EDS Vi…»: a kind of place is asked once the rider stops typing. Overpass serves few questions in a row, and the
    /// ones of half a word would use them up.
    @ObservationIgnored var kindDebounce: TimeInterval = 0.9
    /// How long a toast stays (Android ~2.5 s).
    @ObservationIgnored var toastDuration: TimeInterval = 2.5
    /// GPX files above this size are parsed off the main actor.
    @ObservationIgnored var synchronousGpxLimit = 1 << 20
    /// `-demoSeed`: made-up answers (what was typed, or the chip's tag) instead of asking the services.
    @ObservationIgnored var demoAnswer: (@Sendable (String, SearchArea?) -> [Place]?)?

    @ObservationIgnored private let lifetime = LogicData.Lifetime()
    @ObservationIgnored private let placesLatch = LogicData.Latch()
    @ObservationIgnored private var searchTask: Task<Void, Never>?
    @ObservationIgnored private var searchGeneration: UInt64 = 0
    @ObservationIgnored private var toastTask: Task<Void, Never>?
    @ObservationIgnored private var gpxGeneration: UInt64 = 0

    public init(core: AppCore) {
        self.core = core
        snapshot = core.navigation.snapshot
        reloadPlaces()
        subscribe()
    }

    // MARK: Search
    public func searchNow() {
        let q = trimmedQuery
        guard !q.isEmpty else {
            cancelSearch()
            if !results.isEmpty { results = [] }
            showToast(strings.typePlace)
            return
        }
        startSearch(q, debounce: 0) { session, area in try await session.searchPlaces(q, in: area) } completion: { [weak self] found in
            guard let self else { return }
            if found.isEmpty { self.showToast(self.navStrings.phrase(.noResults)) }
        }
    }

    public func searchNearby(_ chip: PlaceSearch.PoiChip) {
        let label = navStrings.poiChipLabel(chip.label)
        startSearch(chip.query, debounce: 0) { session, area in try await session.searchNearby(chip, in: area) } completion: { [weak self] found in
            guard let self else { return }
            self.showToast(found.isEmpty ? self.navStrings.phrase(.noneFoundNearby(label))
                                         : self.navStrings.phrase(.foundNearby(found.count, label)))
        }
    }

    public func clearSearch() {
        cancelSearch()
        if !query.isEmpty { query = "" }   // didSet → queryChanged() clears the results
        if !results.isEmpty { results = [] }
        lastError = nil
    }

    public func acknowledgeTypeOnPhone() { typeOnPhoneRequested = false }

    /// The rider closed the error banner: forget `lastError` (a new failure sets it again).
    public func dismissError() {
        if lastError != nil { lastError = nil }
    }

    // MARK: Plan & go (all forward to core.navigation; the dash follows automatically)
    public func preview(_ place: Place) { core.navigation.previewPlace(place) }
    /// While navigating to another place: the trip through `place` (a stop) or to it, for the rider to choose;
    /// otherwise the same as `preview`.
    public func previewStop(_ place: Place) { core.navigation.previewStop(place) }
    /// The refuel flow: the station becomes the trip's refuel stop at once (nil drops it; the rider's stops stay).
    public func setStop(_ place: Place?) { core.navigation.setStop(place) }
    /// Drops one of the trip's stops; the route is asked again through the others.
    public func removeStop(_ place: Place) { core.navigation.removeStop(place) }
    public func selectRoute(_ index: Int) { core.navigation.selectRoute(index) }
    public func go() { core.navigation.go() }
    public func cancelPreview() { core.navigation.cancelPreview() }
    public func navigate(to place: Place) { core.navigation.navigate(to: place) }
    /// Map hub "Free ride" (pushes the "Started free ride" history row like Android).
    public func startFreeRide() { core.navigation.startFreeRide(recordHistory: true) }
    public func startCircuit() { core.navigation.startCircuit() }
    public func endNavigation() { core.navigation.endNavigation() }
    public func goHome() { core.navigation.goHome() }
    public func parkHere() { core.navigation.parkHere() }
    public func setHomeHere() { core.navigation.setHomeHere() }
    public func recalc() { core.navigation.recalc() }

    // MARK: Arrive card (the same card and actions as the dash's, navigation-dash.md §11.8)

    /// "Done": hides the arrive card; with `announce` the status line says "Free ride" (the dash's
    /// Done). "Find parking" passes `announce: false` before running the Parking chip, like the dash.
    public func dismissArrival(announce: Bool = true) { core.navigation.dismissArrival(announce: announce) }
    /// "Park here": parked pin at the rider's fix ("Marked on arrival"), closes the card. Unlike the
    /// free-ride `parkHere()` it never toggles an existing parked pin away.
    public func arrivalParkHere() { core.navigation.arrivalParkHere() }

    /// GPX file picked in Files / opened with the app: followed at once. The app's own entries (a file
    /// opened from another app, the Map hub's file picker) go through `previewGpx` instead.
    public func loadGpx(data: Data, fileName: String) {
        gpxGeneration &+= 1
        let generation = gpxGeneration
        lastError = nil
        pendingGpx = nil
        let session = core.navigation
        if data.count <= synchronousGpxLimit {
            do {
                try session.loadGpx(data: data, fileName: fileName)
            } catch {
                reportGpxFailure(error, fileName: fileName)
            }
            return
        }
        let task = Task.detached(priority: .userInitiated) { [weak self] in
            do {
                let track = try GpxParser.importTrack(data, fileName: fileName)
                let stillWanted = await self?.isCurrentGpx(generation) ?? false
                guard stillWanted, !Task.isCancelled else { return }
                session.loadGpx(track, displayName: track.name)
            } catch {
                await self?.gpxFailed(error, fileName: fileName, generation: generation)
            }
        }
        lifetime.replace("gpx", with: task)
    }

    // MARK: Opened GPX preview (UI/UX P0, UX-17)

    /// Parses a GPX file opened from another app or picked in the Map hub and holds it as `pendingGpx`
    /// for «Seguir este track» / «Cancelar»; nothing else changes. An unreadable or empty file sets
    /// `lastError` (and leaves an earlier preview as it was). Files over `synchronousGpxLimit` are
    /// parsed off the main actor; a newer file wins.
    public func previewGpx(data: Data, fileName: String) {
        gpxGeneration &+= 1
        let generation = gpxGeneration
        lastError = nil
        if data.count <= synchronousGpxLimit {
            do {
                let track = try GpxParser.importTrack(data, fileName: fileName)
                offerGpx(track, fileName: fileName, generation: generation)
            } catch {
                reportGpxFailure(error, fileName: fileName)
            }
            return
        }
        let task = Task.detached(priority: .userInitiated) { [weak self] in
            do {
                let track = try GpxParser.importTrack(data, fileName: fileName)
                await self?.gpxParsedForPreview(track, fileName: fileName, generation: generation)
            } catch {
                await self?.gpxFailed(error, fileName: fileName, generation: generation)
            }
        }
        lifetime.replace("gpx", with: task)
    }

    /// «Seguir este track»: the previewed track becomes the route (the dash follows it); a route or
    /// track being followed is replaced now, at the rider's word.
    public func followPendingGpx() {
        guard let preview = pendingGpx else { return }
        pendingGpx = nil
        gpxGeneration &+= 1 // a file still being parsed must not replace the track just chosen
        lifetime.replace("gpx", with: nil)
        Log.i("NAV", "[GPX] following the previewed track (\(preview.track.points.count) pts, \(preview.track.waypoints.count) wpt)")
        core.navigation.loadGpx(preview.track, displayName: preview.name)
    }

    /// «Cancelar»: the previewed track is dropped; nothing changed.
    public func cancelPendingGpx() {
        guard pendingGpx != nil else { return }
        pendingGpx = nil
        Log.i("NAV", "[GPX] previewed track dismissed \u{2014} nothing changed")
    }

    /// The preview card's second line: "12.4 km · 3 waypoints" in the rider's units.
    public func summary(of preview: GpxPreview) -> String {
        var parts: [String] = []
        if preview.lengthMeters > 0 {
            parts.append(navStrings.distance(preview.lengthMeters, core.currentSettings.map.units))
        }
        let waypoints = preview.track.waypoints.count
        if waypoints > 0 || parts.isEmpty { parts.append(strings.gpxWaypoints(waypoints)) }
        return parts.joined(separator: " \u{00B7} ")
    }

    /// What «Seguir este track» would replace right now ("Replaces the route to Home"), nil in free
    /// ride: the preview never hides that a route is being followed.
    public var pendingGpxReplaces: String? {
        guard pendingGpx != nil else { return nil }
        switch snapshot.mode {
        case .freeRide: return nil
        case let .navTo(place): return strings.gpxReplacesRoute(place.name)
        case let .gpx(name): return strings.gpxReplacesTrack(name)
        }
    }

    // MARK: Places
    public func saveFavorite(_ place: Place) {
        core.places.addFavorite(place)
        reloadPlaces()
        showToast(navStrings.phrase(.savedToFavorites(place.name)))
    }

    /// Only the star goes: its pin and its line of «recent» stay.
    public func removeFavorite(_ place: Place) {
        core.places.removeFavorite(place)
        reloadPlaces()
    }

    public func isFavorite(_ place: Place) -> Bool { favorites.contains { PlacesStore.same($0, place) } }

    public func addMarker(_ place: Place) {
        core.places.addMarker(place)
        reloadPlaces()
        showToast(navStrings.phrase(.markerAdded))
    }

    public func delete(_ place: Place) {
        core.places.deletePlace(place)
        reloadPlaces()
    }

    public func setHome(_ place: Place) {
        let str = navStrings
        core.places.setHome(place, defaultName: str.homeName, subtitle: str.homeName)
        reloadPlaces()
        showToast(str.phrase(.homeSet))
    }

    /// Places gone to lately that are not home or a favourite already — destinations only (no «Free ride» or GPX
    /// track rows), newest first (the deck's «Lugares», Home).
    public var recentDestinations: [Place] {
        let saved = [home].compactMap { $0 } + favorites
        var out: [Place] = []
        for p in history where p.category != "mode" && p.category != "gpx" && !(p.lat == 0 && p.lon == 0) {
            if saved.contains(where: { $0.isSameLocation(as: p) }) || out.contains(where: { $0.isSameLocation(as: p) }) { continue }
            out.append(p)
        }
        return out
    }

    // MARK: Model-to-model (internal)

    /// RideModel forwards dash intents that need the phone keyboard.
    func requestTypeOnPhone() {
        typeOnPhoneRequested = true
        // Android: highlight the field, vibrate 40 ms and toast the hint (MainActivity.kt:591-612).
        // The 40 ms buzz (and the voice prompt) belong to RideModel, which knows whether the request
        // came from the dash (buzz) or from the phone's own dash preview (no buzz).
        showToast(strings.bikeSearchOpen)
    }

    private func queryChanged() {
        let q = trimmedQuery
        guard q.count >= 2 else {
            // Empty / 1 character: no request; Android shows the idle list (recent & favorites).
            cancelSearch()
            if !results.isEmpty { results = [] }
            if q.isEmpty { lastError = nil }
            return
        }
        startSearch(q, debounce: PlaceQuery(q).isKind ? max(searchDebounce, kindDebounce) : searchDebounce) { session, area in try await session.searchPlaces(q, in: area) } completion: { _ in }
    }

    // MARK: Private — search

    private var trimmedQuery: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func cancelSearch() {
        searchTask?.cancel()
        searchTask = nil
        searchGeneration &+= 1
        if isSearching { isSearching = false }
    }

    /// Runs one search after `debounce` seconds, replacing any pending / running one.
    private func startSearch(_ asked: String, debounce: TimeInterval,
                             _ request: @escaping @Sendable (NavigationSession, SearchArea?) async throws -> [Place],
                             completion: @escaping @MainActor @Sendable ([Place]) -> Void) {
        cancelSearch()
        let generation = searchGeneration
        let session = core.navigation, area = searchArea, strings = strings, demo = demoAnswer
        // An immediate search (a tap) is searching from the tap: a list waiting on it never reads «nothing found».
        if debounce <= 0 {
            isSearching = true
            lastError = nil
        }
        searchTask = Task { [weak self] in
            if debounce > 0 {
                try? await Task.sleep(nanoseconds: UInt64(debounce * 1_000_000_000))
            }
            guard !Task.isCancelled, let self, self.searchGeneration == generation else { return }
            self.isSearching = true
            self.lastError = nil
            do {
                let answer = { @Sendable (s: NavigationSession, a: SearchArea?) in
                    if let made = demo?(asked, a) { return made }
                    return try await request(s, a)
                }
                let (found, along) = try await Self.placed(answer, session, area, strings)
                guard !Task.isCancelled, self.searchGeneration == generation else { return }
                if self.resultsAlongM != along { self.resultsAlongM = along }
                self.results = found
                self.isSearching = false
                completion(found)
            } catch {
                guard !Task.isCancelled, self.searchGeneration == generation, !(error is CancellationError) else { return }
                self.isSearching = false
                let message = self.strings.serviceError(error, fallback: self.strings.searchFailed)
                self.lastError = message
                Log.w("NAV", "[search] failed: \(NavServiceError.message(for: error, fallback: "error"))")
            }
        }
    }

    /// The answer with where each place falls on the plan's road (off the main actor: a day's road is long). A place
    /// nobody has named in OpenStreetMap gets the word for what it is.
    private nonisolated static func placed(_ request: @Sendable (NavigationSession, SearchArea?) async throws -> [Place],
                                           _ session: NavigationSession, _ area: SearchArea?,
                                           _ strings: LogicData.Strings) async throws -> ([Place], [Place: Double]) {
        let words = Dictionary(uniqueKeysWithValues: PlaceKind.allCases.map { ($0.unnamed, strings.unnamed($0)) })
        let found = try await request(session, area).map { p -> Place in
            guard let word = words[p.name] else { return p }
            var q = p
            q.name = word
            return q
        }
        guard let area, area.road != nil else { return (found, [:]) }
        return (found, Dictionary(found.compactMap { p in area.alongM(p.point).map { (p, $0) } }, uniquingKeysWith: { a, _ in a }))
    }

    // MARK: Private — snapshots, effects, places

    private var strings: LogicData.Strings { LogicData.Strings(core.language) }
    private var navStrings: NavStrings {
        NavStrings(language: core.language, decimalSeparator: core.language.conventionalDecimalSeparator)
    }

    private func subscribe() {
        let snapshots = core.navigation.snapshots()
        lifetime.add(Task { [weak self] in
            for await snap in snapshots {
                guard let self else { return }
                self.apply(snap)
            }
        })
        let effects = core.navigation.effects()
        lifetime.add(Task { [weak self] in
            for await effect in effects {
                guard let self else { return }
                self.handle(effect)
            }
        })
        let latch = placesLatch
        let listener = core.places.addChangeListener { [weak self] _ in
            // Called on the writer's thread, possibly while the session holds its state lock: never
            // re-enter synchronously (an observer reacting to the lists could call the session) —
            // always hop asynchronously. This model's own place actions reload immediately anyway.
            guard latch.arm() else { return }
            let model = self
            Task { @MainActor in
                latch.disarm()
                model?.reloadPlaces()
            }
        }
        let places = core.places
        lifetime.onDeinit { places.removeChangeListener(listener) }
    }

    private func apply(_ snap: NavSnapshot) {
        // Deliveries are ordered; never step back to an older revision (the initial read may be newer).
        guard snap.revision >= snapshot.revision, snap != snapshot else { return }
        snapshot = snap
        onSnapshotChange?()
    }

    private func handle(_ effect: NavEffect) {
        switch effect {
        case let .toast(text): showToast(text)
        case .placesChanged: reloadPlaces()
        case .speak: break   // RideModel speaks
        }
    }

    private func showToast(_ text: String) {
        toast = text
        toastTask?.cancel()
        let duration = toastDuration
        toastTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(max(0, duration) * 1_000_000_000))
            guard !Task.isCancelled, let self else { return }
            self.toast = nil
        }
    }

    private func reloadPlaces() {
        let p = core.places
        let fav = p.favorites(), mark = p.markers(), hist = p.history(), h = p.home(), park = p.parked()
        if fav != favorites { favorites = fav }
        if mark != markers { markers = mark }
        if hist != history { history = hist }
        if h != home { home = h }
        if park != parked { parked = park }
    }

    // MARK: Private — GPX

    private func isCurrentGpx(_ generation: UInt64) -> Bool { generation == gpxGeneration }

    private func gpxParsedForPreview(_ track: GpxTrack, fileName: String, generation: UInt64) {
        guard generation == gpxGeneration else { return }
        offerGpx(track, fileName: fileName, generation: generation)
    }

    private func offerGpx(_ track: GpxTrack, fileName: String, generation: UInt64) {
        pendingGpx = GpxPreview(id: generation, fileName: fileName, track: track)
        Log.i("NAV", "[GPX] \(fileName): \(track.points.count) pts, \(track.waypoints.count) wpt \u{2014} shown as a preview, nothing replaced yet")
    }

    private func gpxFailed(_ error: Error, fileName: String, generation: UInt64) {
        guard generation == gpxGeneration else { return }
        reportGpxFailure(error, fileName: fileName)
    }

    private func reportGpxFailure(_ error: Error, fileName: String) {
        if error is GpxParser.ImportError {
            lastError = strings.gpxEmpty
        } else {
            lastError = strings.gpxUnreadable(LogicData.detail(of: error))
        }
        Log.w("NAV", "[GPX] import failed for \(fileName): \(LogicData.detail(of: error))")
    }
}
