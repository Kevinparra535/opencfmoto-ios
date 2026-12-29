// SPDX-License-Identifier: AGPL-3.0-or-later
// «Mis rutas» (docs/spec/rutas.md): the rider's plans in order, today's one for Home, the plans opened (PlanModel),
// a GPX brought as a plan, and riding one of them.
//
// - Riding: the navigation takes the stops, the end and the avoids of the plan, and the road already drawn when the
//   rider is where it starts, so nothing is asked twice. The trip counts as done only when it arrives where the plan
//   ends; giving up, or going somewhere else on the way, leaves the plan as it was.
// - Plans hold places and notes: logs carry counts only, and the settings export does not include them.

import Foundation
import Observation
import OpenCfMotoCore

@MainActor
@Observable
public final class PlansModel {
    @ObservationIgnored let core: AppCore
    @ObservationIgnored let navigation: NavigationModel
    @ObservationIgnored let fuel: FuelModel
    @ObservationIgnored let tripPack: TripPackModel
    @ObservationIgnored let connection: ConnectionModel

    // MARK: Observable

    /// «Por hacer», in order (`PlannedRouteList.sorted`).
    public private(set) var routes: [PlannedRoute] = []
    /// Today's plan for Home, opened; nil: none, or put away for today.
    public private(set) var today: PlanModel?
    /// The plan being ridden.
    public private(set) var ridingID: UUID?
    /// The last plan deleted, while it can come back.
    public private(set) var deleted: PlannedRoute?
    /// What went wrong bringing a file.
    public internal(set) var importError: String?
    /// A route somebody shared, waiting for its page to open.
    public internal(set) var arrived: UUID?
    /// The card of a bike somebody showed or sent, waiting for whoever adds it («Rodada»).
    public internal(set) var arrivedCard: BikeCard?

    // MARK: Seams (tests)

    @ObservationIgnored let store: PlannedRouteStore
    @ObservationIgnored var roadQuery: @Sendable ([GeoPoint], RouteOptions) async -> (Route, Bool)
    /// What a road is made of, stretch by stretch.
    @ObservationIgnored var useQuery: @Sendable (Route) async throws -> RouteRoadUse
    @ObservationIgnored var tableQuery: @Sendable ([GeoPoint]) async throws -> TravelMatrix
    @ObservationIgnored var elevationQuery: @Sendable ([RouteSkySample]) async throws -> [RouteSkyElevation]
    @ObservationIgnored var forecastQuery: @Sendable ([RouteSkySample], Int) async throws -> [RouteSkyPoint]
    /// Towns and lodgings along a stretch of road.
    @ObservationIgnored var nightsQuery: @Sendable ([TrackPoint]) async throws -> (towns: [Place], lodgings: [Place])
    /// Fuel stations along a stretch of road.
    @ObservationIgnored var stationQuery: @Sendable ([TrackPoint]) async throws -> [Place]
    @ObservationIgnored var roadDebounce: TimeInterval = 0.6
    @ObservationIgnored var retryAfter: TimeInterval = 60
    @ObservationIgnored var weatherMaxAge: TimeInterval = 1800
    @ObservationIgnored var tickInterval: TimeInterval = 30
    @ObservationIgnored var calendar: Calendar = .current
    /// Where the rider is (HomeModel).
    @ObservationIgnored var hereProvider: () -> GeoPoint? = { nil }
    /// The last GPS fix (RideModel).
    @ObservationIgnored var lastFixProvider: () -> LocationFix? = { nil }
    /// Turns the GPS on until one good fix (HomeModel).
    @ObservationIgnored var requestPosition: () -> Void = {}
    /// A route is in «Mis rutas»: its stops (PlaceStoriesModel reads about them, for the road).
    @ObservationIgnored var onSaved: ([Place]) -> Void = { _ in }

    // MARK: Private

    /// The plans opened, shared by the planner, the detail and Home.
    @ObservationIgnored private var opened: [UUID: PlanModel] = [:]
    /// Those the planner or the detail opened (Home opens today's by itself).
    @ObservationIgnored private var held: Set<UUID> = []
    /// The plan's trip was seen running in this session.
    @ObservationIgnored private var sawTrip = false
    /// How the rider goes on the plan being ridden (nil: as usual, or none).
    @ObservationIgnored private var ridingLoad: RideLoad?

    static let dismissedKey = "ios.plans.today_dismissed"
    /// Rider within this distance of where the drawn road starts: it is the road to ride.
    static let sameStartM = 300.0

    init(core: AppCore, navigation: NavigationModel, fuel: FuelModel, tripPack: TripPackModel, connection: ConnectionModel) {
        self.core = core
        self.navigation = navigation
        self.fuel = fuel
        self.tripPack = tripPack
        self.connection = connection
        store = PlannedRouteStore(directory: Self.directory(core.services.files.tripsDirectory))
        let router = core.navigation.router
        roadQuery = { chain, options in
            guard let a = chain.first, let b = chain.last, chain.count >= 2 else { return (Route(points: [], distanceM: 0, durationSec: 0), true) }
            let r = await router.planRoute(from: a, to: b, vias: Array(chain.dropFirst().dropLast()), options: options)
            return (r.route, r.avoidHonored)
        }
        useQuery = { try await router.roadUse(of: $0) }
        let table = OsrmTable(http: core.http)
        tableQuery = { try await table.matrix($0) }
        let sky = RouteSkyClient(http: core.http)
        elevationQuery = { try await sky.elevation($0) }
        forecastQuery = { try await sky.forecast($0, days: $1) }
        let map = OverpassClient(http: core.http)
        nightsQuery = { try await map.nights(line: $0) }
        stationQuery = { try await map.fuelAlong(polyline: $0) }
        ridingID = store.ridingNow?.id
        routes = sorted()
        ridingLoad = ridingID.flatMap { store.route($0)?.load }
        fuel.planLoadProvider = { [weak self] in self?.ridingLoad }
        if ridingLoad != nil { fuel.planLoadChanged() }
    }

    /// `<support>/plans/`, next to the trips folder.
    nonisolated static func directory(_ trips: URL) -> URL {
        trips.deletingLastPathComponent().appendingPathComponent("plans", isDirectory: true)
    }

    var now: Date { core.services.now() }
    var words: PlanWords { PlanWords(core.language) }

    // MARK: - The list

    private func sorted() -> [PlannedRoute] { PlannedRouteList.sorted(store.all(), now: now, calendar: calendar) }

    /// The store changed, or the day did.
    public func refresh() {
        let next = sorted()
        if next != routes { routes = next }
        for m in opened.values { m.storeChanged(store.route(m.id)) }
        if ridingID != store.ridingNow?.id { ridingID = store.ridingNow?.id }
        let load = ridingID.flatMap { store.route($0)?.load }
        if load != ridingLoad {
            ridingLoad = load
            fuel.planLoadChanged()
        }
        refreshToday()
    }

    /// Home is on screen: what gets old, again (every 30 s).
    func tick() {
        refresh()
        today?.tick()
    }

    /// `date` is today, tomorrow or later: a past date is no date.
    public func upcoming(_ p: PlannedRoute) -> Date? {
        guard let d = p.nextDeparture(calendar: calendar), d >= calendar.startOfDay(for: now).timeIntervalSince1970 else { return nil }
        return Date(timeIntervalSince1970: d)
    }

    public func duplicate(_ id: UUID) {
        guard let p = store.route(id) else { return }
        write(p.duplicate(name: words.copy(of: p.title ?? words.untitled), now: now.timeIntervalSince1970))
        Log.i("PLAN", "plan duplicated")
    }

    public func delete(_ id: UUID) {
        guard let p = store.route(id) else { return }
        deleted = p
        close(id)
        store.delete(id)
        refresh()
        Log.i("PLAN", "plan deleted (\(routes.count) left)")
    }

    public func undoDelete() {
        guard let p = deleted else { return }
        deleted = nil
        write(p)
    }

    public func forgetDeleted() { if deleted != nil { deleted = nil } }

    // MARK: - Plans opened

    /// The plan, ready to look at or to change. The same object while it is open anywhere.
    public func open(_ id: UUID) -> PlanModel? {
        guard let m = model(id) else { return nil }
        held.insert(id)
        return m
    }

    private func model(_ id: UUID) -> PlanModel? {
        if let m = opened[id] { return m }
        guard let p = store.route(id) else { return nil }
        let m = PlanModel(plans: self, plan: p, saved: p.isDraft ? nil : p)
        opened[id] = m
        return m
    }

    /// A new plan, empty or from an idea. Nothing is stored until it has a place or a name.
    public func new(_ idea: PlanIdea? = nil) -> PlanModel {
        let p = idea?.plan(now: now, calendar: calendar) ?? PlannedRoute(start: navigation.home == nil ? .here : .home, createdAt: now.timeIntervalSince1970)
        return openNew(p)
    }

    /// Its screens closed. A saved plan with changes nobody saved goes back to what was stored.
    public func close(_ id: UUID) {
        guard let m = opened[id] else { return }
        held.remove(id)
        if m === today { m.discardChanges() } else { drop(m) }
    }

    private func drop(_ m: PlanModel) {
        m.close()
        opened[m.id] = nil
    }

    func openNew(_ p: PlannedRoute) -> PlanModel {
        let m = PlanModel(plans: self, plan: p, saved: nil)
        opened[p.id] = m
        held.insert(p.id)
        return m
    }

    // MARK: Written by PlanModel

    func write(_ p: PlannedRoute) {
        if !store.save(p) { Log.w("PLAN", "could not store the plans") }
        refresh()
        if !p.isDraft { onSaved(p.stops.filter { $0.kind != .fuel }.map(\.place)) }
    }

    func writeOutline(_ o: PlanOutline, for id: UUID) {
        store.setOutline(o, for: id)
        refresh()
    }

    func writeParty(_ party: [BikeCard], for id: UUID) {
        store.setParty(party, for: id)
        refresh()
    }

    func forget(_ id: UUID) {
        guard store.route(id) != nil else { return }
        store.delete(id)
        refresh()
    }

    // MARK: Read by PlanModel

    var herePlace: Place? { hereProvider().map { Place(name: words.startingPoint, lat: $0.lat, lon: $0.lon) } }
    var bikeFuel: FuelBikeState? { fuel.current }
    /// The hours move by whole minutes.
    func minute(_ t: TimeInterval) -> TimeInterval { (t / 60).rounded(.down) * 60 }

    // MARK: Inputs (AppModel)

    /// A fix, or home changed.
    func positionChanged() {
        for m in opened.values { m.positionChanged() }
    }

    // MARK: - A GPX as a plan

    /// A GPX file as a new plan to change («Traer una ruta»); nil with `importError` when it has nothing to ride.
    public func bring(_ data: Data, fileName: String) -> PlanModel? {
        importError = nil
        if receive(file: data, fileName: fileName) { return nil } // its own page opens (`arrived`)
        guard let track = try? GpxParser.importTrack(data, fileName: fileName) else {
            importError = words.unreadableGpx
            Log.w("PLAN", "GPX for a plan: unreadable")
            return nil
        }
        return bring(track)
    }

    public func bring(_ track: GpxTrack) -> PlanModel? {
        let t = words
        let names = PlanImport.Names(start: t.startingPoint, end: t.end, point: { t.point($0) })
        guard let (plan, dropped) = PlanImport.plan(track, names: names, now: now.timeIntervalSince1970) else {
            importError = t.unreadableGpx
            return nil
        }
        let m = openNew(plan)
        m.droppedPoints = dropped
        write(plan) // a draft from the first moment: closing the app does not lose it
        Log.i("PLAN", "GPX brought as a plan (\(plan.stops.count) stop(s), \(dropped) left out)")
        return m
    }

    /// The file could not even be opened.
    public func bringFailed() { importError = words.unreadableGpx }
    public func dismissImportError() { if importError != nil { importError = nil } }

    /// Name of a point touched on the map.
    public var pointOnMap: String { words.pointOnMap }

    // MARK: - Today

    private func refreshToday() {
        let candidate = ridingID == nil ? PlannedRouteList.today(routes, now: now, calendar: calendar) : nil
        let next = candidate.flatMap { isDismissed($0) ? nil : $0 }
        guard next?.id != today?.id else { return }
        let old = today
        today = next.flatMap { model($0.id) }
        if let old, opened[old.id] === old, !held.contains(old.id) { drop(old) }
    }

    /// ✕ on Home: not today. It stays in «Mis rutas» with its date.
    public func dismissToday() {
        guard let p = today?.plan else { return }
        core.services.keyValueStore.set(dismissal(p), forKey: Self.dismissedKey)
        Log.i("PLAN", "today's plan put away")
        refreshToday()
    }

    private func isDismissed(_ p: PlannedRoute) -> Bool {
        core.services.keyValueStore.string(forKey: Self.dismissedKey) == dismissal(p)
    }

    /// Another date or hour is another trip: it shows again.
    private func dismissal(_ p: PlannedRoute) -> String { "\(p.id.uuidString)|\(Int(p.departAt ?? 0))" + (p.isUnderWay ? "|\(p.daysDone)" : "") }

    // MARK: - Riding a plan

    /// Another trip is on its way: riding a plan replaces it.
    public var replacesTrip: Bool { navigation.snapshot.mode.isNavigating && navigation.snapshot.arrival == nil }

    /// «Conectar y salir»: the trip of the plan starts, and the dash with it. Of several days, the one looked at (Home:
    /// the next one). False: it cannot be ridden yet.
    @discardableResult
    public func ride(_ m: PlanModel) -> Bool {
        let p = m.plan
        let here = lastFixProvider()?.point ?? hereProvider()
        // One way, the start says nothing the navigation needs: it leaves from where the rider is.
        let day = m.focusDay
        guard m.canRide, let first = m.start ?? p.stops.first?.place, let trip = p.trip(day: day, from: first) else { return false }
        var road: Route?
        if let r = m.skyOf(day)?.road, !r.isDirectFallback, let begins = r.points.first?.point {
            // Somewhere else than where the plan starts: the way to its first stop has to be asked.
            if here.map({ GeoMath.haversineM($0, begins) <= Self.sameStartM }) ?? true { road = r }
        }
        if let road, let sky = m.freshSky(day: day) { tripPack.seedSky(sky, key: RefuelPlanModel.key(road)) }
        sawTrip = false
        let several = p.days.count > 1
        store.startRiding(p.id, at: now.timeIntervalSince1970, end: trip.destination.point, day: several ? day : nil, calendar: calendar)
        Log.i("PLAN", "riding a plan\(several ? ", day \(day + 1) of \(p.days.count)" : ""): \(trip.stops.count) stop(s) on the way, road \(road == nil ? "to ask" : "drawn")")
        core.navigation.startPlan(name: p.title ?? "", stops: trip.stops, to: trip.destination, route: road, options: p.options(),
                                  planned: trip.planned)
        refresh()
        // Without a bike paired the phone guides alone.
        if !connection.isSessionActive, core.garage.selected != nil { connection.connect() }
        return true
    }

    /// A trip under way is all ahead again.
    func restart(_ id: UUID) {
        guard var p = store.route(id) else { return }
        p.daysDone = 0
        p.departAt = nil
        write(p)
        Log.i("PLAN", "a trip of several days starts over")
    }

    /// At launch, once the saved trip was looked at: a plan whose trip is gone is not being ridden.
    func start(tripMayGoOn: Bool) {
        if store.ridingNow != nil, !tripMayGoOn { store.endRiding(arrived: false, at: now.timeIntervalSince1970) }
        refresh()
    }

    /// «Terminar» on the trip offered at launch.
    func tripDeclined() {
        if store.ridingNow != nil { endRiding(arrived: false) }
    }

    /// Every navigation snapshot.
    func snapshotChanged() {
        guard let riding = store.ridingNow else { return }
        let snap = navigation.snapshot
        if case let .navTo(place) = snap.mode {
            let same = riding.end.map { GeoMath.haversineM($0, place.point) < 100 } ?? true
            if !same {
                // Going somewhere else now. (Right after `startPlan` a snapshot may still be the old trip's.)
                if sawTrip || now.timeIntervalSince1970 - riding.startedAt > 10 { endRiding(arrived: false) }
                return
            }
            sawTrip = true
            if snap.arrival != nil { endRiding(arrived: true) }
        } else if snap.arrival != nil, sawTrip {
            endRiding(arrived: true)
        } else if sawTrip {
            endRiding(arrived: false)
        }
    }

    private func endRiding(arrived: Bool) {
        sawTrip = false
        store.endRiding(arrived: arrived, at: now.timeIntervalSince1970)
        Log.i("PLAN", arrived ? "plan done" : "the trip of the plan ended before its end")
        refresh()
    }
}

/// Words the plans store or say (the rest is the app's own strings).
struct PlanWords: Sendable {
    let es: Bool
    init(_ language: NavLanguage) { es = language == .es }

    var startingPoint: String { es ? "Punto de salida" : "Starting point" }
    var end: String { es ? "Llegada" : "End" }
    func point(_ k: Int) -> String { es ? "Punto \(k)" : "Point \(k)" }
    var pointOnMap: String { es ? "Punto en el mapa" : "Point on the map" }
    var station: String { es ? "Gasolinera" : "Fuel station" }
    var unreadableCard: String { es ? "No pude leer la ficha de esa moto. Pide el código otra vez" : "That bike's card cannot be read. Ask for its code again" }
    var untitled: String { es ? "Ruta sin nombre" : "Unnamed route" }
    func copy(of name: String) -> String { es ? "\(name) (copia)" : "\(name) (copy)" }
    var unreadableRoute: String { es ? "No pude leer esta ruta. Pide que la manden otra vez" : "This route cannot be read. Ask for it again" }
    var noRouteThere: String { es ? "Lo que copiaste no es el enlace de una ruta" : "What you copied is not the link of a route" }
    var unreadableGpx: String { es ? "Ese archivo no trae una ruta que se pueda usar" : "That file has no route to use" }
}
