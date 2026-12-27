// SPDX-License-Identifier: AGPL-3.0-or-later
// Fuel step 1: the refuel plan for the route on screen (docs/spec/app-features.md §15.10).
//
// - The route: the active one while navigating (from the rider's progress along it), else the preview's
//   selected route (from its start). No route → `.unknown`.
// - The need comes from `RefuelPlanner.need` with FuelModel's current estimate; it is recomputed on every
//   navigation snapshot and fuel change (cheap), the stations only when the stretch to search changes.
// - Stations: one Overpass corridor search over the window (`RefuelPlanner.primarySearch`); when the window
//   has none, one more over the stretch before it (`fallbackSearch`). Results are kept per route and reused
//   while the window stays inside what was searched; a failed search waits `retryAfter` before trying again.
// - Only a needed plan searches. Logs carry distances along the route and counts, never names or positions.

import Foundation
import Observation
import OpenCfMotoCore

@MainActor
@Observable
public final class RefuelPlanModel {
    @ObservationIgnored let core: AppCore
    @ObservationIgnored let fuel: FuelModel
    @ObservationIgnored let navigation: NavigationModel

    // MARK: Observable

    public private(set) var plan: RefuelPlan = .unknown
    /// A station search is running.
    public private(set) var isSearching = false
    /// The last search for this route failed (no network, Overpass busy): the plan has no stations yet.
    public private(set) var searchFailed = false
    /// The plan is for the active route (true) or for a preview (false).
    public private(set) var isActiveRoute = false

    // MARK: Seams (tests)

    /// What the plan is computed from.
    struct Inputs {
        var route: Route
        /// The rider is navigating it (else it is a preview).
        var active: Bool
        /// `RouteProgress.doneM` (polyline metres) when active.
        var doneM: Double
        var estimate: FuelEstimate
        var reserveRangeKm: Double?
        var grade: FuelGrade = .regular
    }

    /// nil → no route or no estimate: no plan.
    @ObservationIgnored var inputs: () -> Inputs? = { nil }

    /// Fuel stations along a polyline.
    @ObservationIgnored var search: @Sendable ([TrackPoint]) async throws -> [Place]
    @ObservationIgnored var policy: RefuelPolicy = .standard
    @ObservationIgnored var retryAfter: TimeInterval = 60
    /// The plan changed (the refuel flow follows it).
    @ObservationIgnored var onPlanChange: (() -> Void)?
    /// Stations the refuel flow's rider declined or passed (RefuelFlow.key): left out of the options.
    @ObservationIgnored var excluded: Set<String> = [] {
        didSet { if excluded != oldValue { refresh() } }
    }

    // MARK: Private

    private struct RouteState {
        var key: String
        var route: RefuelRoute
        /// The stations found so far, placed on the route once (ranking runs on every refresh).
        var stations: [RouteStation] = []
        var searched: [ClosedRange<Double>] = []
        var failedAt: TimeInterval?
    }

    @ObservationIgnored private var state: RouteState?
    @ObservationIgnored private var searchTask: Task<Void, Never>?
    @ObservationIgnored private var lastLogged = ""

    init(core: AppCore, fuel: FuelModel, navigation: NavigationModel) {
        self.core = core
        self.fuel = fuel
        self.navigation = navigation
        let client = OverpassClient(http: core.http)
        search = { polyline in try await client.fuelAlong(polyline: polyline) }
        inputs = { [weak self] in self?.currentInputs() }
    }

    private func currentInputs() -> Inputs? {
        let snap = navigation.snapshot
        let active = snap.route
        guard let route = active ?? snap.preview?.selectedRoute, let estimate = fuel.current?.estimate else { return nil }
        return Inputs(route: route, active: active != nil, doneM: snap.progress?.doneM ?? 0, estimate: estimate,
                      reserveRangeKm: reserveRangeKm(estimate), grade: fuel.current?.profile?.grade ?? .premium)
    }

    /// Recompute from the current snapshot and estimate (AppModel calls it on every change of either).
    public func refresh() {
        guard let input = inputs() else { return clear() }
        if isActiveRoute != input.active { isActiveRoute = input.active }
        let key = Self.key(input.route)
        if state?.key != key {
            searchTask?.cancel()
            searchTask = nil
            isSearching = false
            searchFailed = false
            state = RouteState(key: key, route: RefuelRoute(input.route))
        }
        guard let s = state else { return }
        let progress = input.active ? s.route.routeMetres(fromPolylineM: input.doneM) : 0
        let need = RefuelPlanner.need(estimate: input.estimate, route: s.route, progressM: progress,
                                      reserveRangeKm: input.reserveRangeKm, policy: policy)
        guard case let .needed(n) = need else {
            publish(need)
            return
        }
        var planned = n
        let kept = excluded.isEmpty ? s.stations : s.stations.filter { !excluded.contains(RefuelFlow.key($0.place)) }
        planned.options = RefuelPlanner.rank(kept.map(annotated), for: n, grade: input.grade,
                                             knownToM: Self.knownTo(from: n.window.startM, s.searched), policy: policy)
        publish(.needed(planned))
        startSearchIfNeeded(planned)
    }

    /// Seconds until a failed search is tried again (nil: none failed).
    public var retryInSec: Int? {
        guard searchFailed, let failed = state?.failedAt else { return nil }
        return max(0, Int((retryAfter - (core.services.clock.now() - failed)).rounded(.up)))
    }

    /// «Reintentar»: search again now.
    public func retryNow() {
        state?.failedAt = nil
        refresh()
    }

    private func clear() {
        searchTask?.cancel()
        searchTask = nil
        state = nil
        if isSearching { isSearching = false }
        if searchFailed { searchFailed = false }
        if isActiveRoute { isActiveRoute = false }
        publish(.unknown)
    }

    private func publish(_ p: RefuelPlan) {
        if plan != p {
            plan = p
            onPlanChange?()
        }
        let line = Self.logLine(p)
        if line != lastLogged {
            lastLogged = line
            Log.i("FUEL", line)
        }
    }

    /// The reserve's own range: tank × reserve % × km/L.
    private func reserveRangeKm(_ estimate: FuelEstimate) -> Double? {
        guard let p = fuel.current?.profile, let k = estimate.kmPerL, k > 0 else { return nil }
        let r = p.tankL * Double(p.reservePct) / 100 * k
        return r.isFinite && r > 0 ? r : nil
    }

    // MARK: Search

    private func startSearchIfNeeded(_ need: RefuelNeed) {
        guard searchTask == nil, let s = state else { return }
        if let failed = s.failedAt, core.services.clock.now() - failed < retryAfter { return }
        let range: ClosedRange<Double>
        let primary = RefuelPlanner.primarySearch(need)
        if !Self.covered(primary, by: s.searched) {
            range = primary
        } else if need.pick?.isLastKnown ?? true || need.early,
                  let later = RefuelPlanner.laterSearches(need, policy: policy).first(where: { !Self.covered($0, by: s.searched) }) {
            // Up to the reserve, until a station after the pick is known.
            range = later
        } else if need.options.allSatisfy({ $0.station.alongM < need.window.startM }),
                  let before = RefuelPlanner.fallbackSearch(need, policy: policy), !Self.covered(before, by: s.searched) {
            range = before
        } else {
            return
        }
        let polyline = RefuelPlanner.queryPolyline(s.route, range: range, policy: policy)
        guard polyline.count >= 1 else { return }
        let key = s.key
        let search = self.search
        isSearching = true
        Log.i("FUEL", "plan search km \(Self.km(range.lowerBound))–\(Self.km(range.upperBound)) points=\(polyline.count)")
        searchTask = Task { [weak self] in
            let result: Result<[Place], Error>
            do { result = .success(try await search(polyline)) } catch { result = .failure(error) }
            guard !Task.isCancelled else { return }
            self?.finishSearch(key: key, range: range, result: result)
        }
    }

    private func finishSearch(key: String, range: ClosedRange<Double>, result: Result<[Place], Error>) {
        searchTask = nil
        isSearching = false
        guard state?.key == key else { return }
        switch result {
        case let .success(places):
            if let route = state?.route {
                state?.stations += RefuelPlanner.project(places, on: route, range: range)
            }
            state?.searched.append(range)
            state?.failedAt = nil
            searchFailed = false
            Log.i("FUEL", "plan search found \(places.count)")
        case let .failure(error):
            state?.failedAt = core.services.clock.now()
            searchFailed = true
            Log.w("FUEL", "plan search failed: \(type(of: error))")
        }
        refresh()
        onPlanChange?()
    }

    /// The trip pack's stations (TripPackModel): placed on `route` and counted as searched, so the plan needs no
    /// search there. A station already known (same position) is not added twice.
    func seed(route: Route, places: [Place], searched: [ClosedRange<Double>]) {
        let key = Self.key(route)
        if state?.key != key {
            searchTask?.cancel()
            searchTask = nil
            isSearching = false
            searchFailed = false
            state = RouteState(key: key, route: RefuelRoute(route))
        }
        guard var s = state else { return }
        let known = Set(s.stations.map { "\($0.place.lat),\($0.place.lon)" })
        let fresh = RefuelPlanner.project(places, on: s.route).filter { !known.contains("\($0.place.lat),\($0.place.lon)") }
        s.stations += fresh
        s.searched += searched
        s.failedAt = nil
        state = s
        searchFailed = false
        refresh()
    }

    /// `range` lies inside what was searched (5 km of slack: the window creeps as the estimate learns).
    static func covered(_ range: ClosedRange<Double>, by searched: [ClosedRange<Double>]) -> Bool {
        knownTo(from: range.lowerBound, searched).map { $0 >= range.upperBound - 5_000 } ?? false
    }

    /// How far the road is searched without a hole from `m` on; nil when it is not searched there.
    static func knownTo(from m: Double, _ searched: [ClosedRange<Double>]) -> Double? {
        guard var end = searched.filter({ $0.lowerBound <= m + 5_000 && $0.upperBound >= m }).map(\.upperBound).max() else { return nil }
        while let next = searched.filter({ $0.lowerBound <= end + 1 && $0.upperBound > end + 1 }).map(\.upperBound).max() { end = next }
        return end
    }

    /// The station with what the rider found there (`StationMemory`).
    private func annotated(_ s: RouteStation) -> RouteStation {
        var s = s
        s.place.hasPremium = fuel.stations.hasPremium(s.place)
        return s
    }

    static func key(_ route: Route) -> String {
        let f = route.points.first, l = route.points.last
        return "\(route.points.count)|\(f?.lat ?? 0),\(f?.lon ?? 0)|\(l?.lat ?? 0),\(l?.lon ?? 0)|\(Int(route.distanceM))"
    }

    static func km(_ m: Double) -> Int { Int((m / 1000).rounded()) }

    static func logLine(_ p: RefuelPlan) -> String {
        switch p {
        case .unknown: return "plan none"
        case let .notNeeded(margin): return "plan not needed margin=\(Int(margin.rounded(.down))) km"
        case let .needed(n):
            var s = "plan needed window km \(km(n.window.startM))–\(km(n.window.endM))"
            if n.onReserve { s += " reserve" }
            if n.advised { s += " advised \(n.point.rawValue)" } else if n.tight { s += " tight" }
            if !n.trusted { s += " aged" }
            if let pick = n.pick {
                s += " pick km \(km(pick.station.alongM)) detour=\(Int(pick.station.detourM.rounded())) m"
                if n.early { s += " early" }
                if n.late { s += " late" }
                s += " options=\(n.options.count)"
            } else {
                s += " no station"
            }
            return s
        }
    }
}
