// SPDX-License-Identifier: AGPL-3.0-or-later
// «Rodada» (docs/spec/rutas.md): the bikes that go together on a plan and where they refuel, decided by the one with the
// shortest range (GroupFuelPlan). The cards are kept with the plan and change nothing else of it; the stations go into
// the plan only when the rider says so, and then they are stops like any other.
//
// - The stations along the road are asked only while the page is open, somebody else is in the group and the ones of the
//   plan are not enough. They are kept while the road goes by the same places: adding the refuels asks nothing again.
// - Logs carry counts and kilometres of road searched, never models, ranges, places or hours.

import Foundation
import Observation
import OpenCfMotoCore

@MainActor
@Observable
public final class PartyModel {
    @ObservationIgnored private weak var plan: PlanModel?

    /// One of the group, the rider's own first.
    public struct Bike: Sendable, Equatable, Identifiable {
        public var id: UUID
        /// Empty: the model is not known.
        public var name: String
        /// nil: the rider has not set up theirs.
        public var rangeKm: Int?
        public var load: RideLoad
        public var isMine: Bool
    }

    public enum State: Sendable, Equatable {
        /// Nobody else yet.
        case alone
        /// The road is on its way.
        case measuring
        /// No internet: without the road nothing can be said.
        case noRoad
        case searching
        /// The map did not say which stations there are.
        case failed
        case gap(GroupFuelGap)
        case plan(GroupFuelPlan)
    }

    /// A refuel of the group with its hour.
    public struct Refuel: Sendable, Equatable, Identifiable {
        public var id: Int
        public var name: String
        public var alongM: Double
        public var at: TimeInterval
        /// The day of the trip it falls on.
        public var day: Int
        public var leftKm: Double
        /// It is not in the plan yet.
        public var isNew: Bool
    }

    public private(set) var bikes: [Bike] = []
    public private(set) var state: State = .alone
    /// Stations that did not fit in their day when the refuels were added.
    public private(set) var leftOut = 0

    // MARK: Private

    /// What the stations found belong to: the places the road goes by, without the ones this app added.
    private struct SearchKey: Equatable {
        var chain: [GeoPoint]
        var avoids: Set<RoadKind>
        var curvy: Bool
    }

    private struct Search {
        var key: SearchKey
        var places: [Place] = []
        var todo: [ClosedRange<Double>]
        var failed = false
    }

    /// The stations placed on the road drawn, once.
    private struct Placed {
        var route: RefuelRoute
        var count: Int
        var stations: [RouteStation]
    }

    @ObservationIgnored private static let myID = UUID()
    @ObservationIgnored private var search: Search?
    @ObservationIgnored private var searchTask: Task<Void, Never>?
    @ObservationIgnored private var placed: Placed?
    @ObservationIgnored private var readers = 0

    init(_ plan: PlanModel) {
        self.plan = plan
        refresh()
    }

    // MARK: - What it says

    /// The one with the shortest range. nil: nobody's is known.
    public var lead: Bike? { bikes.filter { $0.rangeKm != nil }.min { $0.rangeKm! < $1.rangeKm! } }
    public var isEmpty: Bool { plan?.plan.party.isEmpty ?? true }
    public var isFull: Bool { (plan?.plan.party.count ?? 0) >= PlannedRoute.maxParty }
    /// The rider's own is not set up: it does not count.
    public var missesMine: Bool { bikes.first.map { $0.isMine && $0.rangeKm == nil } ?? false }

    /// The rider's own card, going the way this plan says. nil: their bike is not set up.
    public var mine: BikeCard? {
        guard let plan, let bike = plan.plans.bikeFuel, let km = bike.fullRangeKm(plan.load) else { return nil }
        let measured = bike.soloKmPerL.map { $0.source != .seed } ?? false
        return BikeCard(id: Self.myID, name: bike.entry?.model ?? "", rangeKm: km, load: plan.load, isMeasured: measured)
    }

    /// The refuels of the plan worked out, with their hours counting the time each new one takes.
    public var refuels: [Refuel] {
        guard case let .plan(g) = state, let plan, let t = plan.timeline else { return [] }
        var late = 0.0, day = 0
        return g.refuels.enumerated().map { i, r in
            // A night absorbs what the day before took.
            let on = t.days.lastIndex { $0.fromM <= r.alongM } ?? 0
            if on != day { (day, late) = (on, 0) }
            let at = (r.planned.flatMap { id in t.stops.first { $0.id == id }?.arriveAt } ?? t.clock(at: r.alongM)) + late
            if r.planned == nil { late += Double(PlanStopKind.fuel.usualStayMin) * 60 }
            return Refuel(id: i, name: name(r.place), alongM: r.alongM, at: at, day: on, leftKm: r.leftKm, isNew: r.planned == nil)
        }
    }

    /// It works out, with less in the tank at some point than anybody would choose.
    public var isTight: Bool {
        guard case let .plan(g) = state, let km = lead?.rangeKm else { return false }
        return g.leastLeftKm < GroupFuelPlan.marginKm(Double(km)) - 0.5
    }

    /// There is something to put in the plan, or to take out of it.
    public var hasNews: Bool {
        guard case let .plan(g) = state else { return false }
        return !g.missing.isEmpty || !dropped(g).isEmpty
    }

    private func name(_ p: Place) -> String {
        p.name.isEmpty || p.name == "Fuel" ? plan?.plans.words.station ?? p.name : p.name
    }

    /// What this app added before and the group no longer needs.
    private func dropped(_ g: GroupFuelPlan) -> Set<UUID> {
        let kept = Set(g.refuels.compactMap(\.planned))
        return Set((plan?.plan.stops ?? []).filter { Self.isOurs($0) && !kept.contains($0.id) }.map(\.id))
    }

    private static func isOurs(_ s: PlannedStop) -> Bool { s.kind == .fuel && s.isSuggested == true }

    // MARK: - Changes

    /// False: the group is full.
    @discardableResult
    public func add(_ card: BikeCard) -> Bool {
        guard let plan, !isFull else { return false }
        var c = card
        c.id = UUID()
        plan.setParty(plan.plan.party + [c])
        plan.plans.remember(card)
        Log.i("PLAN", "group: \(plan.plan.party.count + 1) bike(s)")
        return true
    }

    /// One just like it is in the group already.
    public func has(_ card: BikeCard) -> Bool { plan?.plan.party.contains { $0.isLike(card) } ?? false }

    public func remove(_ id: UUID) {
        guard let plan else { return }
        plan.setParty(plan.plan.party.filter { $0.id != id })
    }

    /// «Usar estas cargas»: the stations go into the plan, each where the road passes it, and the ones of before that are
    /// no longer needed go out. A plan already saved is saved again.
    public func use() {
        guard case let .plan(g) = state, let plan, let t = plan.timeline, hasNews else { return }
        let gone = dropped(g), wasSaved = !plan.isDraft && !plan.hasChanges
        var out = 0
        plan.edit { p in
            p.stops.removeAll { gone.contains($0.id) }
            for r in g.missing.reversed() {
                // The first stop still there that the road reaches after it.
                let after = Set(t.stops.filter { $0.alongM > r.alongM }.map(\.id))
                let at = p.stops.firstIndex { after.contains($0.id) } ?? p.stops.count
                var place = r.place
                place.name = name(place)
                if p.add(place, kind: .fuel, at: at) { p.stops[at].isSuggested = true } else { out += 1 }
            }
        }
        leftOut = out
        if wasSaved { plan.save() }
        Log.i("PLAN", "group: \(g.missing.count - out) refuel(s) added, \(gone.count) taken out, \(out) did not fit")
    }

    // MARK: - Its page

    public func opened() {
        readers += 1
        search?.failed = false
        refresh()
    }

    public func closed() {
        readers = max(0, readers - 1)
        guard readers == 0 else { return }
        searchTask?.cancel()
        searchTask = nil
        leftOut = 0
    }

    public func retry() {
        search?.failed = false
        plan?.positionChanged()
        refresh()
    }

    // MARK: - Working it out

    /// The plan, its road, its bike or the group changed.
    public func refresh() {
        guard let plan else { return }
        let own = mine
        let next = [Bike(id: Self.myID, name: own?.name ?? "", rangeKm: own?.rangeKm, load: plan.load, isMine: true)]
            + plan.plan.party.map { Bike(id: $0.id, name: $0.name, rangeKm: $0.rangeKm, load: $0.load, isMine: false) }
        if bikes != next { bikes = next }
        let s = work(plan)
        if state != s { state = s }
    }

    private func work(_ plan: PlanModel) -> State {
        guard !plan.plan.party.isEmpty, let range = lead?.rangeKm else { return .alone }
        guard let road = plan.road, let t = plan.timeline else { return plan.isMeasuring ? .measuring : .noRoad }
        guard !road.isDirectFallback, !t.isEstimate else { return plan.isMeasuring ? .measuring : .noRoad }
        let planned = zip(plan.plan.stops, t.stops).filter { $0.0.kind == .fuel }
            .map { GroupFuelPlan.Planned(id: $0.id, station: RouteStation(place: $0.place, alongM: $1.alongM, offRouteM: 0), isOurs: Self.isOurs($0)) }
        func make(_ stations: [RouteStation]) -> State {
            switch GroupFuelPlan.make(rangeKm: Double(range), lengthM: t.distanceM, planned: planned, stations: stations) {
            case let .plan(p)?: return .plan(p)
            case let .gap(g)?: return .gap(g)
            case nil: return .noRoad
            }
        }
        if GroupFuelPlan.isEnough(planned: planned, lengthM: t.distanceM, rangeKm: Double(range)) { return make([]) }
        let route = RefuelRoute(road)
        let marks = Self.marks(road, route, plan.plan, t)
        func stations(on route: RefuelRoute) -> [RouteStation] {
            found(on: route).map { RouteStation(place: $0.place, alongM: Self.along($0.alongM, marks), offRouteM: $0.offRouteM) }
        }
        lookFor(plan, route)
        guard let s = search else { return .searching }
        guard s.todo.isEmpty else {
            guard s.failed else { return .searching }
            // With what is known it may already work out; that it does not reach cannot be said yet.
            if case let .plan(p) = make(stations(on: route)) { return .plan(p) }
            return .failed
        }
        return make(stations(on: route))
    }

    /// Where the road drawn passes each stop, and where the plan says that stop is: a station falls between the same two.
    private static func marks(_ road: Route, _ route: RefuelRoute, _ plan: PlannedRoute, _ t: PlanTimeline) -> [(Double, Double)] {
        let whole = [(0, 0), (route.lengthM, t.distanceM)]
        let own = plan.roundTrip ? t.stops : t.stops.dropLast()
        let drawn = NavigationSession.stopsAlongM(road, stops: plan.stops.prefix(own.count).map(\.place.point))
        guard drawn.count == own.count, drawn.allSatisfy({ $0 != nil }) else { return whole }
        let marks = [whole[0]] + zip(drawn, own).map { ($0! * route.scale, $1.alongM) } + [whole[1]]
        return zip(marks, marks.dropFirst()).allSatisfy({ $0.0 <= $1.0 && $0.1 <= $1.1 }) ? marks : whole
    }

    private static func along(_ m: Double, _ marks: [(Double, Double)]) -> Double {
        for (a, b) in zip(marks, marks.dropFirst()) where m <= b.0 && b.0 > a.0 { return a.1 + (b.1 - a.1) * max(0, m - a.0) / (b.0 - a.0) }
        return marks.last?.1 ?? m
    }

    private func found(on route: RefuelRoute) -> [RouteStation] {
        let places = search?.places ?? []
        if let p = placed, p.count == places.count, p.route == route { return p.stations }
        let found = RefuelPlanner.passes(places, on: route)
        placed = Placed(route: route, count: places.count, stations: found)
        return found
    }

    private func lookFor(_ plan: PlanModel, _ route: RefuelRoute) {
        let from = plan.start.map { [$0.point] } ?? []
        let key = SearchKey(chain: from + plan.plan.stops.filter { !Self.isOurs($0) }.map(\.place.point), avoids: plan.avoids, curvy: plan.plan.curvy)
        if search?.key != key {
            searchTask?.cancel()
            searchTask = nil
            placed = nil
            search = Search(key: key, todo: TripPackPlanner.stationRanges(lengthM: route.lengthM))
        }
        guard readers > 0, searchTask == nil, let s = search, !s.failed, !s.todo.isEmpty else { return }
        let asked = s.todo.map { ($0, RefuelPlanner.queryPolyline(route, range: $0)) }
        let query = plan.plans.stationQuery
        Log.i("PLAN", "group: looking for stations along \(Int(route.lengthM / 1000)) km (\(asked.count) request(s))")
        searchTask = Task { [weak self] in
            for (range, line) in asked {
                let found = try? await query(line)
                guard !Task.isCancelled, let self, self.search?.key == key else { return }
                guard let found else {
                    self.search?.failed = true
                    Log.w("PLAN", "group: the station search failed")
                    break
                }
                let known = Set((self.search?.places ?? []).map(\.point))
                self.search?.places += found.filter { !known.contains($0.point) }
                self.search?.todo.removeAll { $0 == range }
            }
            self?.searchTask = nil
            self?.refresh()
        }
    }
}

// MARK: - Cards

extension PlansModel {
    static let recentKey = "ios.party.recent"
    static let maxRecent = 8

    /// The bikes that came along before, the last one first: adding them again needs no code.
    public var recentCards: [BikeCard] {
        guard let text = core.services.keyValueStore.string(forKey: Self.recentKey),
              let cards = try? JSONDecoder().decode([BikeCard].self, from: Data(text.utf8)) else { return [] }
        return cards
    }

    /// What to say of a card that is damaged, cut short or of a newer app.
    public var unreadableCard: String { words.unreadableCard }

    func remember(_ card: BikeCard) {
        // The same model with another range is the same bike, learned better.
        let rest = recentCards.filter { !($0.name == card.name && $0.load == card.load) }
        guard let data = try? JSONEncoder().encode(Array(([card] + rest).prefix(Self.maxRecent))) else { return }
        core.services.keyValueStore.set(String(decoding: data, as: UTF8.self), forKey: Self.recentKey)
    }

    /// The text of a code or a link with a card in it. False: it is something else; a damaged one says so in
    /// `importError`.
    @discardableResult
    public func receiveCard(_ text: String) -> Bool {
        guard BikeCard.payload(in: text) != nil else { return false }
        guard let card = BikeCard(link: text) else {
            importError = words.unreadableCard
            Log.w("PLAN", "a bike card could not be read")
            return true
        }
        importError = nil
        arrivedCard = card
        Log.i("PLAN", "a bike card received")
        return true
    }

    /// Whoever shows it has it. `keeping`: nobody could add it now, so it waits among the recent ones.
    public func cardTaken(keeping: Bool = false) {
        guard let card = arrivedCard else { return }
        if keeping { remember(card) }
        arrivedCard = nil
    }
}
