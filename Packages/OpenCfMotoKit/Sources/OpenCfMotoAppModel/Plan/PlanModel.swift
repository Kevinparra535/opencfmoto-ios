// SPDX-License-Identifier: AGPL-3.0-or-later
// One plan of «Mis rutas» opened (docs/spec/rutas.md): the working copy the planner, the detail and Home's «Hoy»
// show, with its road, its hours, the fuel, the best order and the sky on the way.
//
// - The road is asked again only when what decides it changes (`PlannedRoute.RoadKey`), `roadDebounce` after the last
//   change, and kept while the plan is open: undoing or going back to an order costs nothing. While it is on its
//   way, and without internet, the hours come from straight lines (`PlanTimeline.isEstimate`).
// - «Mejor orden»: the table of times proposes an order; its real road is drawn and compared with the rider's, and
//   only then it says what it saves. Without internet it can still propose, without figures.
// - A plan never saved is kept as a draft at every change. A saved one changes only with `save()`.
// - The sky is asked only while a screen that shows it is open (`readsSky`); the other ways to go and what each road is
//   made of, only while «Cómo ir» is (`readsWays`).
// - Several days (PlanModel+Days.swift): a night ends a day. The road is asked for day by day, and the sky is that of
//   one day at a time (`focusDay`).
// - Logs carry counts and states, never names, places, notes or hours.

import Foundation
import Observation
import OpenCfMotoCore

@MainActor
@Observable
public final class PlanModel: Identifiable {
    @ObservationIgnored unowned let plans: PlansModel
    public nonisolated let id: UUID

    // MARK: Observable

    public internal(set) var plan: PlannedRoute
    /// The plan as stored in «Mis rutas» (nil: a draft).
    public private(set) var saved: PlannedRoute?
    /// It came from somebody else and is not in «Mis rutas» yet.
    public internal(set) var received: SharedRoute?
    /// Where it starts today; nil while the phone does not know where the rider is.
    public private(set) var start: Place?
    /// The road drawn; nil until it arrives. Straight lines without internet (`isDirectFallback`).
    public private(set) var road: Route?
    public private(set) var isMeasuring = false
    /// The road could not keep off everything asked: what is left is in `avoidsLeft`.
    public private(set) var avoidsIgnored = false
    /// «Cómo ir»: the quickest road and the one with more curves, and what each thing to keep off means here.
    public private(set) var ways = Ways()
    public private(set) var timeline: PlanTimeline?
    public private(set) var fuel: PlanFuelCheck = .unknown
    /// The fuel was checked with what is in the tank today (false: leaving with it full).
    public private(set) var fuelIsToday = false
    /// «Autonomía» with how the rider goes this time; nil without a bike set up.
    public private(set) var reach: FuelReach?
    /// Where the tank would get to half (the rider's refuel point) with no station in the plan before it.
    public private(set) var fuelAdvice: PlanFuelAdvice?
    public private(set) var order: Order = .none
    public private(set) var undo: Undo?
    /// The day shown and ridden: the next one of a trip of several, unless the rider looks at another.
    public internal(set) var focusDay = 0
    /// «Manejar por día»: looking for where to sleep, and what came of it.
    public internal(set) var nights: Nights = .idle
    /// The vertex of `road` where each day ends.
    public private(set) var dayEnds: [Int] = []
    /// The sky of `focusDay`, at the hours of the plan.
    public private(set) var insights: RouteSkyInsights?
    /// The weather of each day whose forecast is in.
    public private(set) var daySkies: [Int: DaySky] = [:]
    public private(set) var isLoadingSky = false
    public private(set) var skyFailed = false
    /// The day is beyond what the forecast covers.
    public private(set) var isBeyondForecast = false
    /// The named points of the GPX it came from that did not fit.
    public internal(set) var droppedPoints = 0

    public enum Nights: Sendable, Equatable {
        case idle, looking
        /// Nowhere to sleep on the map near where this day should end.
        case nowhere(day: Int)
        /// No internet, or the map did not answer.
        case failed
    }

    public struct DaySky: Sendable, Equatable {
        public var minC: Double
        public var maxC: Double
        public var rain: RouteSkyRain?
    }

    /// Kilometres of a full tank down to the reserve.
    public struct FuelReach: Sendable, Equatable {
        public var km: Double
        public var soloKm: Double
        /// What a passenger takes away, and the luggage.
        public var passengerKm: Double
        public var luggageKm: Double
    }

    public struct Ways: Sendable, Equatable {
        public var quick: PlanWay?
        public var curvy: PlanWay?
        public var notes: [RoadKind: AvoidNote] = [:]
        /// What everything ticked costs together, when it is more than one thing.
        public var extraSec: Double?
        public var isLoading = false

        /// Both ways take the same road.
        public var isOneRoad: Bool {
            guard let quick, let curvy else { return false }
            return abs(quick.durationSec - curvy.durationSec) < 60 && abs(quick.distanceM - curvy.distanceM) < 500
        }
    }

    public enum Order: Sendable, Equatable {
        /// Nothing to put in order.
        case none
        case checking
        /// No other order is worth it.
        case best
        case better(Offer)
        /// It could not be worked out.
        case unknown
    }

    public struct Offer: Sendable, Equatable {
        /// Indices of today's stops in the new order.
        public var stops: [Int]
        /// What the drawn road saves; nil without internet. Metres may be negative: quicker, not shorter.
        public var savedM: Double?
        public var savedSec: Double?
    }

    public struct Undo: Sendable, Equatable {
        public enum What: Sendable, Equatable {
            case order(savedM: Double?, savedSec: Double?)
            case removed(name: String)
        }
        public var what: What
        var stops: [PlannedStop]
    }

    // MARK: Private

    struct Drawn { var route: Route; var avoidHonored: Bool; var dayEnds: [Int] = [] }
    @ObservationIgnored private var roads: [PlannedRoute.RoadKey: Drawn] = [:]
    @ObservationIgnored private var shownKey: PlannedRoute.RoadKey?
    @ObservationIgnored private var roadTask: Task<Void, Never>?
    @ObservationIgnored private var roadFailedAt: TimeInterval?
    @ObservationIgnored private var orders: [PlannedRoute.RoadKey: Order] = [:]
    @ObservationIgnored private var orderKey: PlannedRoute.RoadKey?
    @ObservationIgnored private var orderTask: Task<Void, Never>?
    @ObservationIgnored private var elevations: [PlannedRoute.RoadKey: [RouteSkyElevation]] = [:]
    @ObservationIgnored private var weathers: [PlannedRoute.RoadKey: (points: [RouteSkyPoint], days: Int, at: TimeInterval)] = [:]
    @ObservationIgnored private var skyTask: Task<Void, Never>?
    @ObservationIgnored private var skyTaskKey: SkyAsk?
    @ObservationIgnored private var skyFailedAt: TimeInterval?
    @ObservationIgnored private var viewers = 0
    @ObservationIgnored private var tickTask: Task<Void, Never>?
    /// How many screens showing the sky are open.
    @ObservationIgnored private var skyReaders = 0
    @ObservationIgnored private var uses: [PlannedRoute.RoadKey: RouteRoadUse] = [:]
    @ObservationIgnored private var waysReaders = 0
    @ObservationIgnored private var waysTask: Task<Void, Never>?
    @ObservationIgnored private var waysTaskKey: PlannedRoute.RoadKey?
    @ObservationIgnored private var waysFailedAt: TimeInterval?
    @ObservationIgnored private var partyMade: PartyModel?
    @ObservationIgnored var nightsTask: Task<Void, Never>?
    /// Where one could sleep instead, for each night the app looked for.
    @ObservationIgnored var nightChoices: [UUID: [PlanNightPlace]] = [:]

    init(plans: PlansModel, plan: PlannedRoute, saved: PlannedRoute?) {
        self.plans = plans
        id = plan.id
        self.plan = plan
        self.saved = saved
        focusDay = plan.nextDay
        resolveStart()
        rebuild()
        measure()
    }

    var mono: TimeInterval { plans.core.services.clock.now() }
    var wall: TimeInterval { plans.core.services.now().timeIntervalSince1970 }

    // MARK: - What it says

    public var isDraft: Bool { saved == nil }

    /// A saved plan changed and not saved yet.
    public var hasChanges: Bool {
        guard let saved else { return false }
        return Self.content(saved) != Self.content(plan)
    }

    /// What the rider wrote: not the picture, who comes along, the dates of the file or the times ridden.
    static func content(_ p: PlannedRoute) -> PlannedRoute {
        var q = p
        q.outline = nil
        q.createdAt = 0
        q.updatedAt = 0
        q.timesRidden = 0
        q.lastRiddenAt = nil
        q.daysDone = 0
        q.isDraft = false
        q.party = []
        return q
    }

    /// When it leaves: its time, or now when it has none or it is past.
    public var departAt: TimeInterval {
        // A trip under way left on its day; the days still to come are counted from there.
        if plan.isUnderWay, let left = plan.departAt { return left }
        return max(plan.departAt ?? 0, plans.minute(wall))
    }
    /// Its time is still ahead.
    public var hasDepartureAhead: Bool { plan.nextDeparture(calendar: plans.calendar).map { $0 > wall } ?? false }
    /// When the next day leaves (the whole trip, when it is of a single day).
    public var nextDepartAt: TimeInterval { days.indices.contains(plan.nextDay) ? days[plan.nextDay].departAt : departAt }

    /// Where the start is, for the map; the road and the stops come after it.
    public var chain: [GeoPoint] { start.map { plan.chain(from: $0.point) } ?? plan.stops.map(\.place.point) }

    /// The figures come from a drawn road.
    public var isMeasured: Bool { timeline.map { !$0.isEstimate } ?? false }

    /// Highest point of the way. `insights` is what tells a screen that the altitude came: read it first.
    public var highest: RouteSkyElevation? {
        guard insights != nil, let key = skyOf(focusDay)?.key else { return nil }
        return elevations[key]?.max { $0.elevationM < $1.elevationM }
    }

    /// The altitude of the way with its weather, and the first station of the plan. nil: not known yet.
    public var chartProfile: DashEco.Profile? {
        guard let insights, let timeline, let day = focused else { return nil }
        let station = day.stops.first { plan.stops.indices.contains($0) && plan.stops[$0].kind == .fuel }
        // The road's own metres and the sum of its legs differ by a hair: by fractions, the ring falls on the stop.
        let fuelM = station.flatMap { i -> Double? in
            guard timeline.stops.indices.contains(i), day.distanceM > 0 else { return nil }
            return (timeline.stops[i].alongM - day.fromM) / day.distanceM * insights.routeLengthM
        }
        return EcoModel.profile(insights, now: Date(timeIntervalSince1970: day.departAt),
                                arrival: Date(timeIntervalSince1970: day.arriveAt), fuelM: fuelM)
    }

    /// The stretch with rain at the hours of the plan, as vertices of `road`.
    public var rainVertices: ClosedRange<Int>? {
        guard let wet = focusedRain else { return nil }
        let first = dayVertices(focusDay)?.lowerBound ?? 0
        return first + wet.lowerBound ... first + wet.upperBound
    }

    /// The same, as vertices of the road of the day being looked at.
    public var focusedRain: ClosedRange<Int>? {
        guard !isBeyondForecast, let rain = insights?.rain, let sky = skyOf(focusDay) else { return nil }
        return EcoModel.vertices(RefuelRoute(sky.road), from: rain.startM, to: rain.endM)
    }

    /// What the sky of the way says.
    public var skyNotices: [HomeNotice] {
        guard !isBeyondForecast else { return [] }
        return HomeNotice.sky(insights, loading: isLoadingSky, failed: skyFailed)
    }

    /// It can be ridden now: somewhere to go, and a place to come back to when it is a round trip.
    public var canRide: Bool { !isDraft && !hasChanges && isWhole }

    /// The same before it is saved: a route somebody shared is kept on setting off.
    public var isWhole: Bool {
        plan.isRideable && (!plan.roundTrip || start != nil) && plan.days.allSatisfy { $0.count <= PlannedRoute.maxStops }
    }

    // MARK: - Changes

    /// Adds a place: where the road passes it when it is on the way, at the end when not. False: the plan is full, or it
    /// is already the stop before or after.
    @discardableResult
    public func add(_ place: Place, kind: PlanStopKind? = nil) -> Bool {
        let slot = slotOnTheWay(place.point)
        var ok = false
        edit { ok = $0.add(place, kind: kind, at: slot) }
        return ok
    }

    /// Where the searches for this plan look: near its last place and along its road.
    public var searchArea: SearchArea {
        SearchArea(near: plan.stops.last?.place.point ?? start?.point, road: drawnRoad)
    }

    private var drawnRoad: RefuelRoute? {
        guard isMeasured, let road, !road.isDirectFallback else { return nil }
        return RefuelRoute(road)
    }

    /// The first stop the road reaches after passing by `point`. nil: it is not on the way, or it is past them all.
    private func slotOnTheWay(_ point: GeoPoint) -> Int? {
        guard let drawnRoad, let stops = timeline?.stops, stops.count == plan.stops.count,
              let at = SearchArea(road: drawnRoad).alongM(point) else { return nil }
        return stops.firstIndex { $0.alongM > at + SearchArea.samePlaceM }
    }

    public func move(from: Int, to: Int) {
        edit { p in
            var q = p
            q.move(from: from, to: to)
            // A day holds so many stops: moving one into a full day would leave it without a road to ride.
            if q.days.allSatisfy({ $0.count <= PlannedRoute.maxStops }) || p.days.contains(where: { $0.count > PlannedRoute.maxStops }) { p = q }
        }
    }

    public func remove(_ stop: UUID) {
        guard let i = plan.stops.firstIndex(where: { $0.id == stop }) else { return }
        let before = plan.stops
        edit { $0.stops.remove(at: i) }
        undo = Undo(what: .removed(name: before[i].place.name), stops: before)
    }

    public func setKind(_ kind: PlanStopKind, of stop: UUID) {
        change(stop) { s in
            // A time the rider did not touch follows what the stop is for.
            if s.stayMin == s.kind.usualStayMin || kind == .sleep { s.stayMin = kind.usualStayMin }
            s.kind = kind
        }
    }

    public func setStay(_ minutes: Int, of stop: UUID) { change(stop) { $0.stayMin = PlannedStop.clampStay(minutes) } }

    public func setNote(_ note: String, of stop: UUID) {
        change(stop) { $0.note = String(note.prefix(PlannedStop.maxNoteLength)) }
    }

    /// The name of a stop (a point touched on the map has none of its own). Blank: it stays as it was.
    public func rename(_ stop: UUID, _ name: String) {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !n.isEmpty else { return }
        change(stop) { $0.place.name = String(n.prefix(PlannedRoute.maxNameLength)) }
    }

    public func setName(_ name: String) { edit { $0.name = String(name.prefix(PlannedRoute.maxNameLength)) } }
    public func setRoundTrip(_ on: Bool) { edit { $0.roundTrip = on } }
    public func setStart(_ start: PlanStart) { edit { $0.start = start } }
    /// nil: no date, leaving now.
    /// When the trip leaves; one under way, its next day.
    public func setDeparture(_ at: TimeInterval?) {
        let calendar = plans.calendar
        edit { p in
            guard p.isUnderWay, let at else { p.departAt = at; return }
            let day = p.nextDay, hour = calendar.dateComponents([.hour, .minute], from: Date(timeIntervalSince1970: at))
            p.stops[p.days[day].lowerBound - 1].leaveMin = PlannedStop.clampLeave((hour.hour ?? 8) * 60 + (hour.minute ?? 0))
            p.anchor(day: day, now: at, calendar: calendar)
        }
    }

    public var avoids: Set<RoadKind> { plan.options().avoids }

    public func setAvoids(_ kind: RoadKind, _ on: Bool) {
        edit { p in
            switch kind {
            case .motorway: p.avoidHighways = on
            case .toll: p.avoidTolls = on
            case .unpaved: p.avoidUnpaved = on
            case .ferry: p.avoidFerries = on
            }
        }
    }

    /// «Divertida» instead of «Rápida».
    public func setCurvy(_ on: Bool) { edit { $0.curvy = on } }

    /// What the road has in spite of being asked to keep off it. Empty with `avoidsIgnored`: the router that answered
    /// does not say (Valhalla was down).
    public var avoidsLeft: [(kind: RoadKind, amount: RouteRoadUse.Amount)] {
        guard avoidsIgnored, let key = shownKey, let use = uses[key] ?? road?.roadUse else { return [] }
        let off = avoids
        return RoadKind.allCases.compactMap { k in
            guard off.contains(k), let a = use[k], a != .absent else { return nil }
            return (k, a)
        }
    }

    /// «Cómo vas esta vez»: this plan's, else how the rider almost always goes on the bike.
    public var load: RideLoad { plan.load ?? usualLoad }
    private var usualLoad: RideLoad { plans.bikeFuel?.usualLoad ?? .solo }

    /// The same as almost always is nothing to keep in the plan: it follows the bike.
    public func setLoad(passenger: Bool? = nil, luggage: Bool? = nil) {
        var l = load
        if let passenger { l.passenger = passenger }
        if let luggage { l.luggage = luggage }
        let usual = usualLoad
        edit(keepsUndo: true) { $0.load = l == usual ? nil : l }
    }

    /// «Mejor orden»: the stops in the order offered; `undo` goes back.
    public func applyBetterOrder() {
        guard case let .better(offer) = order, offer.stops.sorted() == Array(plan.stops.indices) else { return }
        let before = plan.stops
        edit { $0.stops = offer.stops.map { before[$0] } }
        undo = Undo(what: .order(savedM: offer.savedM, savedSec: offer.savedSec), stops: before)
        Log.i("PLAN", "best order applied (\(before.count) stop(s))")
    }

    public func undoLast() {
        guard let u = undo else { return }
        // A stay or a note changed since then stays changed.
        let now = plan.stops
        edit { $0.stops = u.stops.map { s in now.first { $0.id == s.id } ?? s } }
        undo = nil
    }

    public func forgetUndo() { if undo != nil { undo = nil } }

    /// «Guardar ruta»: it is in «Mis rutas» now.
    public func save() {
        guard plan.isRideable else { return }
        plan.isDraft = false
        plan.updatedAt = wall
        saved = plan
        plans.write(plan)
        Log.i("PLAN", "plan saved (\(plan.stops.count) stop(s), round trip \(plan.roundTrip))")
    }

    /// Back to the plan as it was saved.
    public func discardChanges() {
        guard let saved else { return }
        undo = nil
        var p = saved
        p.outline = plan.outline ?? saved.outline
        guard p != plan else { return }
        plan = p
        planChanged()
    }

    func change(_ stop: UUID, _ body: (inout PlannedStop) -> Void) {
        guard let i = plan.stops.firstIndex(where: { $0.id == stop }) else { return }
        edit(keepsUndo: true) { body(&$0.stops[i]) }
    }

    func edit(keepsUndo: Bool = false, _ body: (inout PlannedRoute) -> Void) {
        var p = plan
        body(&p)
        guard p != plan else { return }
        p.updatedAt = wall
        if !keepsUndo, undo != nil { undo = nil }
        plan = p
        // A plan never saved is kept as it goes; an empty one is nothing to keep.
        if isDraft, received == nil { p.isEmpty ? plans.forget(p.id) : plans.write(p) }
        planChanged()
    }

    private func planChanged() {
        if focusDay >= plan.days.count { focusDay = plan.nextDay }
        resolveStart()
        measure()
        rebuild()
    }

    /// The store has a newer copy (ridden, deleted): the counters follow; what the rider is changing stays.
    func storeChanged(_ stored: PlannedRoute?) {
        guard let stored, !stored.isDraft else { return }
        let untouched = !hasChanges, done = plan.daysDone
        saved = stored
        defer { if stored.daysDone != done { focusDay = plan.nextDay } }
        if untouched, plan != stored {
            plan = stored
            planChanged()
        } else {
            plan.timesRidden = stored.timesRidden
            plan.lastRiddenAt = stored.lastRiddenAt
            plan.daysDone = stored.daysDone
            plan.party = stored.party
        }
    }

    // MARK: - The group

    /// «Rodada»: who comes along on this plan, and where they all refuel.
    public var party: PartyModel {
        if let partyMade { return partyMade }
        let p = PartyModel(self)
        partyMade = p
        return p
    }

    /// It is written at once and is no change of the plan.
    func setParty(_ cards: [BikeCard]) {
        let next = Array(cards.prefix(PlannedRoute.maxParty))
        guard next != plan.party else { return }
        plan.party = next
        if isDraft {
            if received == nil, !plan.isEmpty { plans.write(plan) }
        } else {
            saved?.party = next
            plans.writeParty(next, for: id)
        }
        partyMade?.refresh()
    }

    // MARK: - The start

    private func resolveStart() {
        let home = plans.navigation.home
        let fromHere = plan.start == .here || (plan.start == .home && home == nil)
        let next = plan.startPlace(here: fromHere && startIsHere && start != nil ? start : plans.herePlace, home: home)
        startIsHere = fromHere
        if next != start { start = next }
        if start == nil { plans.requestPosition() }
    }

    /// `start` is the rider's own position: taken once, so the plan does not move under them.
    @ObservationIgnored private var startIsHere = false

    /// The phone knows where the rider is, or home changed.
    func positionChanged() { refreshStart() }

    /// «Donde estoy», again: from where the rider is now.
    public func startFromHere() {
        startIsHere = false
        if plan.start == .here { refreshStart() } else { setStart(.here) }
    }

    private func refreshStart() {
        let before = start
        resolveStart()
        if start != before { measure(); rebuild() }
    }

    // MARK: - The road

    private func measure() {
        guard let start, plan.isRideable else {
            roadTask?.cancel()
            roadTask = nil
            shownKey = nil
            if road != nil { road = nil; dayEnds = [] }
            if isMeasuring { isMeasuring = false }
            if avoidsIgnored { avoidsIgnored = false }
            checkOrder()
            return
        }
        let key = plan.roadKey(from: start.point)
        if let d = roads[key] {
            roadTask?.cancel()
            roadTask = nil
            show(d, key)
            return
        }
        guard key != shownKey else { return } // on its way, or failed: `tick` asks again
        shownKey = key
        if road != nil { road = nil; dayEnds = [] }
        if avoidsIgnored { avoidsIgnored = false }
        roadFailedAt = nil
        checkOrder()
        requestRoad(key)
        readWays()
    }

    private func requestRoad(_ key: PlannedRoute.RoadKey) {
        roadTask?.cancel()
        if !isMeasuring { isMeasuring = true }
        let options = plan.options()
        let debounce = plans.roadDebounce
        roadTask = Task { [weak self] in
            if debounce > 0 { try? await Task.sleep(nanoseconds: UInt64(debounce * 1_000_000_000)) }
            guard !Task.isCancelled, let d = await self?.drive(key, options) else { return }
            guard !Task.isCancelled, let self, self.shownKey == key else { return }
            self.roadTask = nil
            Log.i("PLAN", "road for \(key.chain.count) point(s), \(key.nights.count) night(s): \(d.route.isDirectFallback ? "none (straight lines)" : "ok")")
            if d.route.isDirectFallback { self.roadFailedAt = self.mono }
            self.show(d, key)
        }
    }

    /// The road through the points of `key`, kept: day by day (the router takes few places at once), what is known not
    /// asked again. Straight lines when a part of it does not come.
    func drive(_ key: PlannedRoute.RoadKey, _ options: RouteOptions) async -> Drawn {
        if let known = roads[key] { return known }
        let query = plans.roadQuery, pieces = key.pieces
        var parts: [Drawn] = []
        for piece in pieces {
            if let known = roads[piece] { parts.append(known); continue }
            guard !Task.isCancelled else { break }
            let (route, honored) = await query(piece.chain, options)
            let d = Drawn(route: route, avoidHonored: honored)
            guard !route.isDirectFallback else {
                if pieces.count == 1 { return d }
                break
            }
            keep(d, piece)
            parts.append(d)
        }
        guard pieces.count > 1 else { return parts.first ?? Drawn(route: straight(key.chain), avoidHonored: true) }
        guard parts.count == pieces.count, let all = Route.joined(parts.map(\.route)) else {
            return Drawn(route: straight(key.chain), avoidHonored: true)
        }
        // The last piece of each day.
        var last = -1
        let ends = key.days.map { d -> Int in
            last += d.pieces.count
            return all.ends[last]
        }
        let d = Drawn(route: all.route, avoidHonored: parts.allSatisfy(\.avoidHonored), dayEnds: ends)
        keep(d, key)
        return d
    }

    private func straight(_ chain: [GeoPoint]) -> Route {
        let legs = zip(chain, chain.dropFirst()).map { PlanTimeline.estimate($0, $1) }
        return Route(points: chain.map { TrackPoint(lat: $0.lat, lon: $0.lon) }, distanceM: legs.reduce(0) { $0 + $1.distanceM },
                     durationSec: legs.reduce(0) { $0 + $1.durationSec }, label: "Direct")
    }

    private func keep(_ d: Drawn, _ key: PlannedRoute.RoadKey) {
        if roads.count >= 80 {
            let mine = Set(shownKey?.pieces ?? [])
            if let old = roads.keys.first(where: { $0 != shownKey && !mine.contains($0) }) { roads[old] = nil }
        }
        roads[key] = d
    }

    private func show(_ d: Drawn, _ key: PlannedRoute.RoadKey) {
        shownKey = key
        if isMeasuring { isMeasuring = false }
        if road != d.route {
            road = d.route
            dayEnds = d.dayEnds
            orderKey = nil // the order was compared with another road, or with none
        }
        let wants = plan.options().wantsAvoids
        if avoidsIgnored != (wants && !d.avoidHonored && !d.route.isDirectFallback) { avoidsIgnored.toggle() }
        if !d.route.isDirectFallback { noteOutline(PlanOutline(d.route)) }
        rebuild()
        checkOrder()
        loadSky()
        loadWays()
    }

    private func noteOutline(_ o: PlanOutline) {
        guard plan.outline != o else { return }
        plan.outline = o
        // The picture of the plan in the list is that of the plan stored, not of a change under way.
        if saved != nil, !hasChanges { saved?.outline = o; plans.writeOutline(o, for: id) }
        if isDraft, received == nil, !plan.isEmpty { plans.write(plan) }
    }

    // MARK: - The hours and the fuel

    func rebuild() {
        let resumes = plan.isUnderWay ? (day: plan.nextDay, at: plans.minute(wall)) : nil
        let next = start.flatMap {
            PlanTimeline.build(plan, from: $0.point, route: road, departAt: departAt, calendar: plans.calendar, resumes: resumes)
        }
        if next != timeline { timeline = next }
        let bike = plans.bikeFuel, load = self.load, estimate = bike?.estimate
        let full = bike?.fullRangeKm(load)
        // What is in the tank says something only about a trip of today.
        let today = plans.calendar.isDate(Date(timeIntervalSince1970: nextDepartAt), inSameDayAs: Date(timeIntervalSince1970: wall))
        let ahead = plan.days[plan.nextDay].lowerBound
        let leaving = today ? estimate.flatMap { e in
            // The tank as it is, ridden the way this plan says.
            e.isTrustworthy ? e.kmToReserve.map { $0 * LoadRule.factor(load, weights: bike?.weights ?? .usual) / e.loadFactor } : nil
        } : nil
        let check = next.map { PlanFuelCheck.check(plan, timeline: $0, fullRangeKm: full, leavingKm: leaving, from: ahead) }
        let shown = bike.flatMap { b in
            full.map { FuelReach(km: $0, soloKm: b.fullRangeKm(.solo) ?? $0, passengerKm: b.lossKm(RideLoad(passenger: true)) ?? 0,
                                 luggageKm: b.lossKm(RideLoad(luggage: true)) ?? 0) }
        }
        if shown != reach { reach = shown }
        if check != fuel { fuel = check ?? .unknown }
        let advice = next.flatMap { t in
            bike.flatMap { b in
                b.profile.flatMap {
                    PlanFuelAdvice.check(plan, timeline: t, point: $0.refuelAt, fullRangeKm: full, legKm: b.legKm(load), leavingKm: leaving,
                                         from: ahead)
                }
            }
        }
        if advice != fuelAdvice { fuelAdvice = advice }
        if fuelIsToday != (leaving != nil) { fuelIsToday.toggle() }
        partyMade?.refresh()
        readSky()
    }

    // MARK: - The best order

    /// Stops that may change place: one way, the last one is where the trip ends.
    /// Several days are in the order the rider gave them.
    private var movable: Int { plan.days.count > 1 ? 0 : plan.roundTrip ? plan.stops.count : plan.stops.count - 1 }

    private func checkOrder() {
        guard let start, movable >= 2 else {
            orderTask?.cancel()
            orderTask = nil
            orderKey = nil
            if order != .none { order = .none }
            return
        }
        let key = plan.roadKey(from: start.point)
        if let known = orders[key] {
            orderTask?.cancel()
            orderTask = nil
            orderKey = key
            if order != known { order = known }
            return
        }
        guard let road else {
            // Its own road first: there is nothing to compare with yet.
            orderTask?.cancel()
            orderTask = nil
            orderKey = nil
            if order != .checking { order = .checking }
            return
        }
        guard orderKey != key else { return }
        orderKey = key
        if order != .checking { order = .checking }
        orderTask?.cancel()
        let table = plans.tableQuery, roadQuery = plans.roadQuery
        let current = plan, startPoint = start.point, known = roads
        orderTask = Task { [weak self] in
            // The chain comes back to the start on a round trip: once is enough for the table.
            let points = [startPoint] + current.stops.map(\.place.point)
            var matrix = TravelMatrix.straightLines(points)
            if !road.isDirectFallback, let real = try? await table(points) { matrix = real }
            guard !Task.isCancelled else { return }
            let best = StopOrder.best(matrix, roundTrip: current.roundTrip)
            var result: Order
            var drawn: (PlannedRoute.RoadKey, Drawn)?
            if best == Array(current.stops.indices) {
                result = matrix.isEstimate ? .unknown : .best
            } else if road.isDirectFallback {
                result = .better(Offer(stops: best))
            } else {
                var other = current
                other.stops = best.map { current.stops[$0] }
                let otherKey = other.roadKey(from: startPoint)
                if known[otherKey] == nil {
                    let (route, honored) = await roadQuery(otherKey.chain, other.options())
                    guard !Task.isCancelled else { return }
                    if !route.isDirectFallback { drawn = (otherKey, Drawn(route: route, avoidHonored: honored)) }
                }
                if let route = (known[otherKey] ?? drawn?.1)?.route {
                    let saved = road.durationSec - route.durationSec
                    result = saved >= StopOrder.worthSec
                        ? .better(Offer(stops: best, savedM: road.distanceM - route.distanceM, savedSec: saved)) : .best
                } else {
                    result = .unknown
                }
            }
            guard let self, self.orderKey == key else { return }
            self.orderTask = nil
            if let drawn {
                self.keep(drawn.1, drawn.0)
                // The order it offers is the best one: nothing to ask again once applied.
                if case .better = result { self.orders[drawn.0] = .best }
            }
            if result != .unknown, !road.isDirectFallback { self.orders[key] = result }
            self.order = result
            Log.i("PLAN", "order of \(current.stops.count) stop(s): \(Self.word(result))\(matrix.isEstimate ? " (straight lines)" : "")")
        }
    }

    private static func word(_ o: Order) -> String {
        switch o {
        case .none: return "nothing to order"
        case .checking: return "checking"
        case .best: return "already the best"
        case .better: return "a better one"
        case .unknown: return "unknown"
        }
    }

    // MARK: - The sky

    /// A screen that shows the sky of the plan opened (true) or closed.
    public func readsSky(_ on: Bool) {
        skyReaders = max(0, skyReaders + (on ? 1 : -1))
        if on { loadSky() }
    }

    /// The road and the hours of one day.
    func skyOf(_ day: Int) -> (key: PlannedRoute.RoadKey, road: Route, day: PlanTimeline.Day)? {
        guard let key = shownKey, let road, !road.isDirectFallback, days.indices.contains(day) else { return nil }
        if days.count == 1 { return (key, road, days[0]) }
        let own = key.days
        guard own.indices.contains(day), let r = roads[own[day]]?.route else { return nil }
        return (own[day], r, days[day])
    }

    /// Days of forecast to ask for, today included, so that it reaches the end of `day`.
    private func forecastDays(_ day: PlanTimeline.Day) -> Int {
        let length = 86_400.0
        // Forecast days are counted from today's midnight in GMT.
        return Int(((day.arriveAt - (wall / length).rounded(.down) * length) / length).rounded(.up))
    }

    func loadSky() {
        guard skyReaders > 0, let key = shownKey, let shown = skyOf(focusDay) else { return }
        let beyond = forecastDays(shown.day) > RouteSkyClient.maxForecastDays
        if isBeyondForecast != beyond { isBeyondForecast = beyond }
        // The altitude of the day shown; the weather of every day still ahead, that one first.
        let order = [focusDay] + days.indices.filter { $0 != focusDay && $0 >= plan.nextDay }
        var wanted: [(key: PlannedRoute.RoadKey, road: Route, days: Int, elevation: Bool, weather: Bool)] = []
        for i in order {
            guard let s = skyOf(i) else { continue }
            let needed = forecastDays(s.day)
            let fresh = weathers[s.key].map { $0.days >= needed && wall - $0.at < plans.weatherMaxAge } ?? false
            let weather = needed <= RouteSkyClient.maxForecastDays && !fresh, elevation = i == focusDay && elevations[s.key] == nil
            if weather || elevation { wanted.append((s.key, s.road, needed, elevation, weather)) }
        }
        guard !wanted.isEmpty else { readSky(); return }
        let asks = SkyAsk(key: key, day: shown.key)
        if skyTask != nil, skyTaskKey == asks { return }
        if let failed = skyFailedAt, mono - failed < plans.retryAfter, skyTaskKey == asks { return }
        skyTask?.cancel()
        skyTaskKey = asks
        isLoadingSky = wanted.contains { $0.key == shown.key && $0.weather }
        if skyFailed { skyFailed = false }
        let elevationQuery = plans.elevationQuery, forecastQuery = plans.forecastQuery
        skyTask = Task { [weak self] in
            var failed = false, points = (0, 0)
            for w in wanted {
                let sampled = RefuelRoute(w.road)
                async let e: [RouteSkyElevation]? = w.elevation ? try? elevationQuery(RouteSkyPlanner.elevationSamples(sampled)) : nil
                async let f: [RouteSkyPoint]? = w.weather ? try? forecastQuery(RouteSkyPlanner.weatherSamples(sampled), max(2, w.days)) : nil
                let (elevation, weather) = (await e, await f)
                guard !Task.isCancelled, let self, self.skyTaskKey == asks else { return }
                if let elevation, !elevation.isEmpty { self.elevations[w.key] = elevation; points.0 += elevation.count }
                if let weather, weather.contains(where: { !$0.hours.isEmpty }) {
                    self.weathers[w.key] = (weather, max(2, w.days), self.wall)
                    points.1 += weather.count
                }
                if (w.weather && self.weathers[w.key] == nil) || (w.elevation && self.elevations[w.key] == nil) { failed = true }
                if w.key == shown.key {
                    self.isLoadingSky = false
                    self.skyFailed = w.weather && self.weathers[w.key] == nil
                }
                self.readSky()
            }
            guard let self, self.skyTaskKey == asks else { return }
            self.skyTask = nil
            self.skyFailedAt = failed ? self.mono : nil
            Log.i("PLAN", "sky of the plan: \(points.0) altitude point(s), \(points.1) forecast point(s), \(wanted.count) day(s)")
        }
    }

    private struct SkyAsk: Equatable { var key: PlannedRoute.RoadKey; var day: PlannedRoute.RoadKey }

    private func read(_ s: (key: PlannedRoute.RoadKey, road: Route, day: PlanTimeline.Day), beyond: Bool) -> RouteSkyInsights? {
        guard elevations[s.key] != nil || weathers[s.key] != nil else { return nil }
        let sky = RouteSky(elevation: elevations[s.key] ?? [], weather: beyond ? [] : weathers[s.key]?.points ?? [],
                           fetchedAt: weathers[s.key]?.at ?? wall)
        // The stays count: rain at a hour is met where the rider is by then, not where they would be without stopping.
        return RouteSkyReader.read(sky, lengthM: RefuelRoute(s.road).lengthM, durationSec: s.day.arriveAt - s.day.departAt,
                                   doneM: 0, now: s.day.departAt, remainSec: nil, gpsAltitudeM: nil)
    }

    private func readSky() {
        let next = skyOf(focusDay).flatMap { read($0, beyond: isBeyondForecast) }
        if next != insights { insights = next }
        var skies: [Int: DaySky] = [:]
        if days.count > 1 {
            for i in days.indices {
                guard let s = skyOf(i), forecastDays(s.day) <= RouteSkyClient.maxForecastDays, let sky = read(s, beyond: false), sky.hasWeather else { continue }
                let temps = [sky.tempNowC, sky.coldest?.tempC, sky.warmest?.tempC].compactMap { $0 }
                if let low = temps.min(), let high = temps.max() { skies[i] = DaySky(minC: low, maxC: high, rain: sky.rain) }
            }
        }
        if skies != daySkies { daySkies = skies }
    }

    /// The sky fetched, for the trip pack when it leaves now.
    func freshSky(day: Int) -> RouteSky? {
        guard let key = skyOf(day)?.key, let w = weathers[key], wall - w.at < 3600 else { return nil }
        return RouteSky(elevation: elevations[key] ?? [], weather: w.points, fetchedAt: w.at)
    }

    // MARK: - «Cómo ir»

    /// «Cómo ir» opened or closed.
    public func readsWays(_ on: Bool) {
        waysReaders = max(0, waysReaders + (on ? 1 : -1))
        if on { loadWays() }
    }

    /// The same places going the other way, and going this way without keeping off anything.
    private func wayKeys(_ key: PlannedRoute.RoadKey) -> (other: PlannedRoute.RoadKey, free: PlannedRoute.RoadKey) {
        var other = key, free = key
        other.curvy.toggle()
        free.avoids = []
        return (other, free)
    }

    private func loadWays() {
        guard waysReaders > 0 else { return }
        guard let key = shownKey, let road, !road.isDirectFallback else { readWays(); return }
        let (other, free) = wayKeys(key)
        // A road of another router says neither what it is made of nor a time to compare: the drawn one is asked again.
        let missingRoads = [key, other, free].filter { roads[$0]?.route.roadUse == nil }
        let missingUses = Set([key, free]).filter { uses[$0] == nil }
        if waysTaskKey != key {
            waysTask?.cancel()
            waysTask = nil
            waysFailedAt = nil
        }
        let waits = waysFailedAt.map { mono - $0 < plans.retryAfter } ?? false
        if !(missingRoads.isEmpty && missingUses.isEmpty), waysTask == nil, !waits {
            waysTaskKey = key
            waysTask = Task { [weak self] in await self?.fetchWays(key, roads: missingRoads, uses: Array(missingUses)) }
        }
        readWays()
    }

    private func fetchWays(_ key: PlannedRoute.RoadKey, roads wanted: [PlannedRoute.RoadKey], uses wantedUses: [PlannedRoute.RoadKey]) async {
        let useQuery = plans.useQuery
        let plan = plan
        var failed = false
        // The road shown first; without anything to keep off, it is also the free one.
        for k in wanted where roads[k]?.route.roadUse == nil {
            var options = plan.options()
            options.avoids = k.avoids
            options.curvy = k.curvy
            // A road of another router is known, but does not say what it has.
            for piece in Set(k.pieces + [k]) where roads[piece]?.route.roadUse == nil { roads[piece] = nil }
            let d = await drive(k, options)
            guard !Task.isCancelled, waysTaskKey == key else { return }
            guard !d.route.isDirectFallback, d.route.roadUse != nil else { failed = true; continue }
            if k == shownKey { show(d, k) } else { readWays() }
        }
        for k in wantedUses {
            guard let route = roads[k]?.route, route.roadUse != nil else { failed = true; continue }
            let use = try? await useQuery(route)
            guard !Task.isCancelled, waysTaskKey == key else { return }
            if let use { uses[k] = use } else { failed = true }
            readWays()
        }
        waysTask = nil
        waysFailedAt = failed ? mono : nil
        Log.i("PLAN", "ways to go: \(wanted.count) road(s), \(wantedUses.count) made of what\(failed ? ", something missing" : "")")
        readWays()
    }

    private func readWays() {
        guard waysReaders > 0 else { return }
        guard let key = shownKey else {
            if ways != Ways() { ways = Ways() }
            return
        }
        func way(_ k: PlannedRoute.RoadKey) -> PlanWay? {
            guard let r = roads[k]?.route, r.roadUse != nil else { return nil }
            return PlanWay(distanceM: r.distanceM, durationSec: r.durationSec, use: uses[k] ?? r.roadUse)
        }
        let (other, free) = wayKeys(key)
        var next = Ways(isLoading: waysTask != nil || roadTask != nil)
        let chosen = way(key)
        next.quick = key.curvy ? way(other) : chosen
        next.curvy = key.curvy ? chosen : way(other)
        if let chosen {
            next.notes = PlanWays.notes(avoids: key.avoids, chosen: chosen, free: way(free))
            next.extraSec = PlanWays.extraSec(avoids: key.avoids, chosen: chosen, free: way(free))
        }
        if next != ways { ways = next }
    }

    // MARK: - On screen

    /// A screen of this plan opened or closed: while one is open the clock moves the hours, and what failed is
    /// asked again.
    public func setVisible(_ on: Bool) {
        viewers = max(0, viewers + (on ? 1 : -1))
        guard on, tickTask == nil else {
            if viewers == 0 {
                tickTask?.cancel()
                tickTask = nil
                // Home rides the next day, whatever day was looked at here.
                if focusDay != plan.nextDay { focus(day: plan.nextDay) }
            }
            return
        }
        tick()
        let interval = plans.tickInterval
        tickTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: UInt64(interval * 1_000_000_000))
                guard !Task.isCancelled, let self else { return }
                self.tick()
            }
        }
    }

    func tick() {
        if start == nil { refreshStart() }
        if let failed = roadFailedAt, let key = shownKey, roadTask == nil, mono - failed >= plans.retryAfter {
            roadFailedAt = nil
            requestRoad(key)
        }
        rebuild()
        loadSky()
        loadWays()
    }

    /// Closed for good.
    func close() {
        for t in [roadTask, orderTask, skyTask, waysTask, tickTask, nightsTask] { t?.cancel() }
        nightsTask = nil
        waysTask = nil
        roadTask = nil
        orderTask = nil
        skyTask = nil
        tickTask = nil
        isMeasuring = false
    }
}
