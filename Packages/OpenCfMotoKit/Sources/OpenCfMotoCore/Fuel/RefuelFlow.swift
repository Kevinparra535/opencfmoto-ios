// SPDX-License-Identifier: AGPL-3.0-or-later
// The refuel flow (docs/spec/app-features.md §15.12, design «Flujo de tanqueo»): one cycle — calm → decision →
// stop → refuel → calm — told on the dash and on the deck from the same stage. Pure: RefuelFlowModel feeds it the
// estimate, the refuel plan, the rider's fix and the route, and performs the effects it returns.
//
// Stages (the design's numbers):
//   01 calm         the tank reaches the destination with margin (RefuelPlan.notNeeded).
//   B  searching    a refuel is needed and the station search runs.
//   02 planned      needed, the pick is known, the rider is not yet in the refuel window.
//   03 suggested    in the window, the pick more than 5 km away.
//   04 near         5 km or less to the pick, no answer yet (the dash card, one voice line, the deck jumps once).
//   10 next         the rider said «Ahora no» or passed the pick: the next station of the window.
//   11 lastChance   the pick is the last known station before the reserve and nothing else is left: another was
//                   passed or declined, or the rider is on (or within 30 km of) the reserve. No «Ahora no»; voice
//                   when it comes within 5 km, once more at 2 km.
//   12 noStation    no reachable station on the route: the nearest one around the rider, off the route.
//   13 offline      the station search failed (no network, the service busy); retried by RefuelPlanModel.
//   06 stop         the rider accepted a station: it is the route's stop.
//   07 arriving     150 m or less to it.
//   08 atStation    stopped (≤ 1.5 m/s) for 20 s within 60 m of it: «¿Tanqueaste?».
//   S  askAfter     left (300 m) a station after 08 without answering: the deck asks once.
//   09 refueled     a refuel was logged: a short confirmation (6 s), then calm.
//   Advice (`RefuelNeed.advised`: the destination is within reach, the refuel keeps the tank above the rider's half)
//   goes through 02, 03, 04 and 10 with one voice line per tank; it is never urgent, and one «Ahora no» ends it.
//   14 freeRide     no route and under 40 km to the reserve: the nearest stations ahead of the rider.
//   05 «giro cercano manda» is not a stage: the dash card shrinks to its chip within 300 m of a turn (DashEco.Fuel).
//
// iOS cannot observe a held ★ (HandlebarPresets): the design's «mantén ★» is the card's «Ir» on the deck.
// Logs (RefuelFlowModel) carry stage names, counts and distances along the route — never names or positions.

import Foundation

/// A station the flow talks about.
public struct RefuelTarget: Sendable, Equatable {
    public var place: Place
    /// From the rider: along the route plus the way in for a route station, the straight line otherwise.
    public var inM: Double
    /// There and back from the route (route stations only).
    public var detourM: Double?
    /// On the route's corridor (RefuelPlanner) or found around the rider.
    public var onRoute: Bool
    /// No other known station after it before the reserve.
    public var lastChance: Bool
    /// About how long to get there, from the route's average speed (nil when unknown).
    public var etaSec: Double?
    /// Free ride: the station lies ahead of the rider (within 60° of the heading).
    public var ahead: Bool
    /// Why now: to keep the tank above this point (advice); nil = the destination or the reserve asks for it.
    public var keeps: RefuelPoint?

    public init(place: Place, inM: Double, detourM: Double? = nil, onRoute: Bool, lastChance: Bool = false,
                etaSec: Double? = nil, ahead: Bool = true, keeps: RefuelPoint? = nil) {
        self.place = place; self.inM = inM; self.detourM = detourM; self.onRoute = onRoute
        self.lastChance = lastChance; self.etaSec = etaSec; self.ahead = ahead; self.keeps = keeps
    }

    /// One key per position (OSM maps some stations twice; the planner keeps one within 60 m).
    public var key: String { RefuelFlow.key(place) }
}

public enum RefuelStage: Sendable, Equatable {
    case idle
    case calm(marginKm: Double)
    case searching
    case planned(RefuelTarget, more: Int)
    case suggested(RefuelTarget, more: Int)
    case near(RefuelTarget, more: Int)
    case next(RefuelTarget, passed: String?, more: Int)
    case lastChance(RefuelTarget)
    case noStation(RefuelTarget?)
    case offline(retryInSec: Int?)
    case stop(RefuelTarget)
    case arriving(RefuelTarget)
    case atStation(Place)
    case askAfter(Place, next: RefuelTarget?)
    case refueled(full: Bool, kmToReserve: Double?)
    case freeRide([RefuelTarget])

    /// The design's number, for logs and tests ("01" … "14", "B", "S").
    public var code: String {
        switch self {
        case .idle: return "--"
        case .calm: return "01"
        case .searching: return "B"
        case .planned: return "02"
        case .suggested: return "03"
        case .near: return "04"
        case .stop: return "06"
        case .arriving: return "07"
        case .atStation: return "08"
        case .refueled: return "09"
        case .next: return "10"
        case .lastChance: return "11"
        case .noStation: return "12"
        case .offline: return "13"
        case .freeRide: return "14"
        case .askAfter: return "S"
        }
    }

    /// The station a «Ir a cargar» takes.
    public var offer: RefuelTarget? {
        switch self {
        case let .planned(t, _), let .suggested(t, _), let .near(t, _), let .next(t, _, _), let .lastChance(t): return t
        case let .noStation(t): return t
        case let .freeRide(ts): return ts.first
        case let .askAfter(_, next): return next
        default: return nil
        }
    }

    /// The accepted station, while on the way to it or at it.
    public var accepted: Place? {
        switch self {
        case let .stop(t), let .arriving(t): return t.place
        case let .atStation(p): return p
        default: return nil
        }
    }

    /// «Ahora no» is offered (never at the last chance or with no station on the route).
    public var canDecline: Bool {
        switch self {
        case .planned, .suggested, .near, .next: return true
        default: return false
        }
    }

    /// The dash and the deck speak with urgency (coral).
    public var isUrgent: Bool {
        switch self {
        case .lastChance, .noStation: return true
        default: return false
        }
    }
}

/// What the rider (deck, dash) does.
public enum RefuelEvent: Sendable, Equatable {
    /// «Ir a cargar» / «Agregar parada» / «Ir a la más cercana»: the offered station.
    case go
    /// An option of the list («Ver opciones»), or a free-ride row.
    case goOption(Int)
    /// «Ahora no».
    case notNow
    /// «Quitar parada».
    case removeStop
    /// «Tanque lleno» (nil) / a partial refuel to this level.
    case refueled(TankLevel?)
    /// «Todavía no» at the station.
    case notYet
    /// «Tengo gasolina»: the rider reads the gauge (a level correction, not a refuel).
    case haveFuel(TankLevel)
    /// «¿Tanqueaste en …?» after leaving: no.
    case didNotRefuel
    /// «Reintentar» (offline).
    case retry
}

/// What the model does for the flow.
public enum RefuelEffect: Sendable, Equatable {
    /// Add the station as the route's stop (navigating to a destination).
    case addStop(Place)
    /// Drop the route's stop (it is the accepted station).
    case removeStop
    /// Navigate to the station (free ride: it becomes the destination).
    case navigate(Place)
    /// Log a refuel: full (nil) or partial to a level.
    case logRefuel(TankLevel?)
    case logLevel(TankLevel)
    case speak(RefuelVoice)
    /// The deck shows «Gasolina» (once per station).
    case showFuelTab
    /// Search stations around the rider (free ride, no station on the route).
    case searchNearby
    case retrySearch
}

/// The flow's voice lines (RefuelFlowText.voice).
public enum RefuelVoice: Sendable, Equatable {
    case near(name: String, inM: Double)
    /// The same station as advice: it keeps the tank above `point`.
    case advice(name: String, inM: Double, point: RefuelPoint)
    case lastChance(name: String, inM: Double)
    case noStation(name: String?, inM: Double?)
    case freeRide(name: String, inM: Double)
}

public struct RefuelFix: Sendable, Equatable {
    public var lat: Double
    public var lon: Double
    public var speedMps: Double?
    public var headingDeg: Double?
    public init(lat: Double, lon: Double, speedMps: Double? = nil, headingDeg: Double? = nil) {
        self.lat = lat; self.lon = lon; self.speedMps = speedMps; self.headingDeg = headingDeg
    }
}

public struct RefuelFlowInput: Sendable, Equatable {
    public var now: TimeInterval
    public var estimate: FuelEstimate?
    public var plan: RefuelPlan
    public var searching: Bool
    public var searchFailed: Bool
    public var retryInSec: Int?
    /// Navigating to a destination (a stop can be added); false in free ride and while following a GPX track.
    public var navigatingTo: Bool
    public var fix: RefuelFix?
    /// The navigation's stops now (riding order).
    public var navStops: [Place]
    /// The first of them (kept for callers with one stop).
    public var navStop: Place? {
        get { navStops.first }
        set { navStops = newValue.map { [$0] } ?? [] }
    }
    /// Stations found around the rider (nil: not searched yet).
    public var nearby: [Place]?
    public var nearbySearching: Bool
    /// The route's average speed (router duration / distance), for the «≈ 18 min».
    public var routeSpeedMps: Double?

    public init(now: TimeInterval, estimate: FuelEstimate?, plan: RefuelPlan = .unknown, searching: Bool = false,
                searchFailed: Bool = false, retryInSec: Int? = nil, navigatingTo: Bool = false, fix: RefuelFix? = nil,
                navStop: Place? = nil, navStops: [Place] = [], nearby: [Place]? = nil, nearbySearching: Bool = false,
                routeSpeedMps: Double? = nil) {
        self.now = now; self.estimate = estimate; self.plan = plan; self.searching = searching
        self.searchFailed = searchFailed; self.retryInSec = retryInSec; self.navigatingTo = navigatingTo; self.fix = fix
        self.navStops = navStops + (navStop.map { [$0] } ?? []); self.nearby = nearby; self.nearbySearching = nearbySearching
        self.routeSpeedMps = routeSpeedMps
    }

    /// `place` is one of the navigation's stops.
    func hasStop(_ place: Place) -> Bool { navStops.contains { $0.isSameLocation(as: place) } }
}

public struct RefuelFlowPolicy: Sendable, Equatable {
    /// «Cerca»: the card, the voice line and the deck's jump.
    public var nearM: Double = 5_000
    public var arrivingM: Double = 150
    /// At the station: this close, this slow, this long.
    public var atStationM: Double = 60
    public var stoppedMps: Double = 1.5
    public var stoppedSec: TimeInterval = 20
    /// Left the station (or passed it).
    public var leftM: Double = 300
    /// A stop the navigation dropped this close was passed; farther, the rider removed it elsewhere.
    public var passedM: Double = 400
    public var refueledSec: TimeInterval = 6
    /// Free ride: the stations ahead are offered under this many km to the reserve.
    public var freeRideKm: Double = 40
    /// Offline: the dash shows a grey chip only this close to the reserve.
    public var offlineDashKm: Double = 30
    /// The last chance repeats its voice line once this close.
    public var lastChanceVoiceM: Double = 2_000
    /// The last known station is urgent by itself this close to the reserve.
    public var lastChanceKm: Double = 30
    /// «¿Tanqueaste en …?» stays this long after leaving.
    public var askAfterSec: TimeInterval = 15 * 60
    public var freeRideOptions: Int = 3

    public init() {}
    public static let standard = RefuelFlowPolicy()
}

public struct RefuelFlow: Sendable, Equatable {
    public var policy: RefuelFlowPolicy
    public private(set) var stage: RefuelStage = .idle
    /// Stations the rider declined or passed: RefuelPlanModel leaves them out of the plan.
    public private(set) var excluded: Set<String> = []
    /// When the current stage started (its animation, the card's fold).
    public private(set) var stageSince: TimeInterval = 0

    // The accepted station.
    private var accepted: Place?
    private var acceptedOnNav = false
    private var minDistM = Double.infinity
    private var stoppedSince: TimeInterval?
    private var latched = false
    private var everLatched = false
    private var notYet = false
    // «¿Tanqueaste en …?» after leaving.
    private var askPlace: Place?
    private var askSince: TimeInterval = 0
    // 09.
    private var refueledAt: TimeInterval?
    private var refueledFull = true
    // The pick last shown (passed detection) and the station last passed or declined.
    private var lastPick: (key: String, name: String, alongM: Double)?
    private var lastPassed: String?
    private var spoken: Set<String> = []
    /// «Ahora no» to an advised refuel: nothing more is said while it is only advice.
    private var adviceDeclined = false

    public init(policy: RefuelFlowPolicy = .standard) { self.policy = policy }

    public static func == (a: RefuelFlow, b: RefuelFlow) -> Bool {
        a.stage == b.stage && a.excluded == b.excluded && a.stageSince == b.stageSince && a.accepted == b.accepted
            && a.latched == b.latched && a.askPlace == b.askPlace && a.refueledAt == b.refueledAt && a.adviceDeclined == b.adviceDeclined
    }

    public static func key(_ p: Place) -> String { String(format: "%.4f,%.4f", p.lat, p.lon) }

    // MARK: Update

    /// Recomputes the stage from `input`; returns what the model must do (voice lines, the deck's jump, searches).
    public mutating func update(_ input: RefuelFlowInput) -> [RefuelEffect] {
        var fx: [RefuelEffect] = []
        let next = compute(input, &fx)
        if next.code != stage.code { stageSince = input.now }
        stage = next
        return fx
    }

    private mutating func compute(_ i: RefuelFlowInput, _ fx: inout [RefuelEffect]) -> RefuelStage {
        if let at = refueledAt {
            if i.now - at < policy.refueledSec {
                return .refueled(full: refueledFull, kmToReserve: i.estimate?.kmToReserve)
            }
            refueledAt = nil
        }
        if let a = accepted, let s = acceptedStage(a, i, &fx) { return s }
        if let p = askPlace {
            if i.now - askSince > policy.askAfterSec {
                askPlace = nil
            } else {
                var sub: [RefuelEffect] = []
                let underneath = planStage(i, &sub)
                return .askAfter(p, next: underneath.offer)
            }
        }
        return planStage(i, &fx)
    }

    /// 06 · 07 · 08 — nil when the stop is gone (passed: the next station; removed elsewhere: back to the plan).
    private mutating func acceptedStage(_ a: Place, _ i: RefuelFlowInput, _ fx: inout [RefuelEffect]) -> RefuelStage? {
        if i.hasStop(a) { acceptedOnNav = true }
        let d = i.fix.map { GeoMath.haversineM($0.lat, $0.lon, a.lat, a.lon) }
        if let d { minDistM = min(minDistM, d) }
        let reached = minDistM <= policy.atStationM
        // The navigation dropped the stop before the rider got there: passed close by, or removed elsewhere.
        if acceptedOnNav, !i.hasStop(a), !reached, !everLatched {
            let passed = minDistM <= policy.passedM
            dropAccepted()
            if passed { pass(a) }
            return nil
        }
        // Stopped at it?
        if let d, let fix = i.fix, d <= policy.atStationM, (fix.speedMps ?? 0) <= policy.stoppedMps {
            if stoppedSince == nil { stoppedSince = i.now }
            if !notYet, let since = stoppedSince, i.now - since >= policy.stoppedSec {
                latched = true
                everLatched = true
            }
        } else if let fix = i.fix, (fix.speedMps ?? 0) > policy.stoppedMps || (d ?? 0) > policy.atStationM {
            stoppedSince = nil
        }
        // Left it.
        if let d, d > policy.leftM, reached || everLatched {
            let asked = everLatched
            dropAccepted()
            pass(a)
            if asked {
                askPlace = a
                askSince = i.now
            }
            return nil
        }
        if latched { return .atStation(a) }
        let t = target(for: a, i)
        if reached || (d ?? .infinity) <= policy.arrivingM { return .arriving(t) }
        return .stop(t)
    }

    private mutating func dropAccepted() {
        accepted = nil
        acceptedOnNav = false
        minDistM = .infinity
        stoppedSince = nil
        latched = false
        everLatched = false
        notYet = false
    }

    /// The station is behind the rider: out of the plan, «pasaste …» on the next one.
    private mutating func pass(_ p: Place) {
        excluded.insert(Self.key(p))
        lastPassed = p.name
        lastPick = nil
    }

    /// The accepted station with its distance: along the route when the plan places it, else the straight line.
    private func target(for a: Place, _ i: RefuelFlowInput) -> RefuelTarget {
        if let n = i.plan.need, let o = n.options.first(where: { $0.station.place.isSameLocation(as: a) }) {
            return routeTarget(o, n, i)
        }
        let d = i.fix.map { GeoMath.haversineM($0.lat, $0.lon, a.lat, a.lon) } ?? 0
        return RefuelTarget(place: a, inM: d, onRoute: false, etaSec: eta(d, i))
    }

    private func routeTarget(_ o: RefuelOption, _ n: RefuelNeed, _ i: RefuelFlowInput) -> RefuelTarget {
        let inM = max(0, o.station.alongM - n.progressM) + o.station.offRouteM
        return RefuelTarget(place: o.station.place, inM: inM, detourM: o.station.detourM, onRoute: true,
                            lastChance: o.lastChance, etaSec: eta(inM, i), keeps: n.advised ? n.point : nil)
    }

    private func eta(_ m: Double, _ i: RefuelFlowInput) -> Double? {
        guard let v = i.routeSpeedMps, v > 0.5, v.isFinite else { return nil }
        return m / v
    }

    /// 01 · B · 02 · 03 · 04 · 10 · 11 · 12 · 13 · 14 (no station accepted).
    private mutating func planStage(_ i: RefuelFlowInput, _ fx: inout [RefuelEffect]) -> RefuelStage {
        guard let e = i.estimate, let km = e.kmToReserve else { return reset(.idle) }
        switch e.state {
        case .ok, .low, .reserve: break
        case .unknown, .checkRefuel: return reset(.idle)
        }
        let onReserve: Bool
        if case .reserve = e.state { onReserve = true } else { onReserve = false }
        guard i.navigatingTo else {
            guard onReserve || km < policy.freeRideKm else { return reset(.idle) }
            return freeRide(i, &fx)
        }
        switch i.plan {
        case .unknown:
            return reset(.idle)
        case let .notNeeded(margin):
            lastPick = nil
            lastPassed = nil
            adviceDeclined = false
            return .calm(marginKm: margin)
        case let .needed(n):
            if n.advised, adviceDeclined {
                lastPick = nil
                return .calm(marginKm: n.marginKm)
            }
            let opts = n.options.filter { !excluded.contains(Self.key($0.station.place)) }
            // The previous pick fell behind the rider without an answer: passed.
            if let last = lastPick, !opts.contains(where: { Self.key($0.station.place) == last.key }),
               n.progressM > last.alongM + 40 {
                excluded.insert(last.key)
                lastPassed = last.name
                lastPick = nil
            }
            guard let pick = opts.first else {
                if i.searching { return .searching }
                // Advice with nothing to offer is no news.
                if n.advised { return .calm(marginKm: n.marginKm) }
                if i.searchFailed { return .offline(retryInSec: i.retryInSec) }
                return noStation(i, &fx)
            }
            lastPick = (Self.key(pick.station.place), pick.station.place.name, pick.station.alongM)
            let t = routeTarget(pick, n, i)
            let more = opts.count - 1
            let inWindow = n.progressM >= n.window.startM - 1
            // The last known station before the reserve is urgent once nothing else is left to offer: the rider
            // passed or declined one, is on the reserve, or is close to it. A lone station far from the reserve is an
            // ordinary suggestion first (11 comes after 10 in the design).
            let urgent = pick.lastChance && !n.advised && (!excluded.isEmpty || onReserve || km <= policy.lastChanceKm)
            if urgent, inWindow {
                if once("last1|\(t.key)") { fx.append(.showFuelTab) }
                if t.inM <= policy.lastChanceVoiceM, once("last2|\(t.key)") {
                    fx.append(.speak(.lastChance(name: t.place.name, inM: t.inM)))
                } else if t.inM <= policy.nearM, once("last|\(t.key)") {
                    fx.append(.speak(.lastChance(name: t.place.name, inM: t.inM)))
                }
                return .lastChance(t)
            }
            if !inWindow { return .planned(t, more: more) }
            if t.inM <= policy.nearM {
                if n.advised {
                    if once("advice") {
                        fx.append(.speak(.advice(name: t.place.name, inM: t.inM, point: n.point)))
                        fx.append(.showFuelTab)
                    }
                } else if once("near|\(t.key)") {
                    fx.append(.speak(.near(name: t.place.name, inM: t.inM)))
                    fx.append(.showFuelTab)
                }
                return .near(t, more: more)
            }
            if lastPassed != nil || !excluded.isEmpty { return .next(t, passed: lastPassed, more: more) }
            return .suggested(t, more: more)
        }
    }

    private mutating func reset(_ s: RefuelStage) -> RefuelStage {
        lastPick = nil
        return s
    }

    /// 12: no reachable station on the route — the nearest one around the rider.
    private mutating func noStation(_ i: RefuelFlowInput, _ fx: inout [RefuelEffect]) -> RefuelStage {
        let around = aroundRider(i)
        // The model throttles the search (RefuelFlowModel.nearbyRetry).
        if i.nearby == nil, !i.nearbySearching { fx.append(.searchNearby) }
        let nearest = around.first
        let k = nearest?.key ?? "-"
        if (nearest != nil || (i.nearby != nil && !i.nearbySearching)), once("none|\(k)") {
            fx.append(.speak(.noStation(name: nearest?.place.name, inM: nearest?.inM)))
            fx.append(.showFuelTab)
        }
        return .noStation(nearest)
    }

    /// 14: no route, the range is low — the stations ahead first.
    private mutating func freeRide(_ i: RefuelFlowInput, _ fx: inout [RefuelEffect]) -> RefuelStage {
        lastPick = nil
        if i.nearby == nil, !i.nearbySearching { fx.append(.searchNearby) }
        let list = Array(aroundRider(i).prefix(policy.freeRideOptions))
        if let first = list.first, once("free|\(first.key)") {
            fx.append(.speak(.freeRide(name: first.place.name, inM: first.inM)))
            fx.append(.showFuelTab)
        }
        return .freeRide(list)
    }

    /// Stations around the rider, easiest first: ahead by distance, then those behind at twice their distance.
    func aroundRider(_ i: RefuelFlowInput) -> [RefuelTarget] {
        guard let fix = i.fix, let places = i.nearby else { return [] }
        var out: [(RefuelTarget, Double)] = []
        for p in places where !excluded.contains(Self.key(p)) && GeoMath.isValidCoordinate(lat: p.lat, lon: p.lon) {
            let d = GeoMath.haversineM(fix.lat, fix.lon, p.lat, p.lon)
            var ahead = true
            if let h = fix.headingDeg, (fix.speedMps ?? 0) > 2, d > 80 {
                let b = GeoMath.bearingDeg(fix.lat, fix.lon, p.lat, p.lon)
                let diff = abs(((b - h).truncatingRemainder(dividingBy: 360) + 540).truncatingRemainder(dividingBy: 360) - 180)
                ahead = diff <= 60
            }
            // The road is longer than the straight line: about 1.3 ×, and a turn back costs more.
            let road = d * 1.3
            let eta = i.fix?.speedMps.flatMap { $0 > 3 ? road / $0 : nil } ?? road / 11
            out.append((RefuelTarget(place: p, inM: road, onRoute: false, etaSec: eta, ahead: ahead), ahead ? road : road * 2))
        }
        return out.sorted { $0.1 < $1.1 }.map(\.0)
    }

    private mutating func once(_ k: String) -> Bool { spoken.insert(k).inserted }

    // MARK: Events

    /// The rider's answer; `input` is the latest one (the stage is recomputed with it).
    public mutating func handle(_ event: RefuelEvent, input i: RefuelFlowInput) -> [RefuelEffect] {
        var fx: [RefuelEffect] = []
        switch event {
        case .go:
            if let t = stage.offer { accept(t.place, i, &fx) }
        case let .goOption(index):
            let list = options(i)
            if list.indices.contains(index) { accept(list[index].place, i, &fx) }
        case .notNow:
            if stage.canDecline, let t = stage.offer {
                if t.keeps != nil { adviceDeclined = true } else { excluded.insert(t.key) }
                lastPassed = nil
                lastPick = nil
            }
        case .removeStop:
            if let a = accepted {
                if acceptedOnNav, i.hasStop(a) { fx.append(.removeStop) }
                dropAccepted()
            }
        case let .refueled(level):
            if let a = accepted, i.hasStop(a) { fx.append(.removeStop) }
            fx.append(.logRefuel(level))
            refuel(full: level == nil, i)
        case .notYet:
            if latched {
                latched = false
                notYet = true
            }
        case let .haveFuel(level):
            fx.append(.logLevel(level))
        case .didNotRefuel:
            askPlace = nil
        case .retry:
            fx.append(.retrySearch)
        }
        fx += update(i)
        return fx
    }

    /// «Ver opciones»: the stations of the window (route) or around the rider (free ride, no station on the route).
    public func options(_ i: RefuelFlowInput) -> [RefuelTarget] {
        switch stage {
        case .freeRide, .noStation:
            return Array(aroundRider(i).prefix(policy.freeRideOptions))
        default:
            guard let n = i.plan.need else { return [] }
            return n.options.filter { !excluded.contains(Self.key($0.station.place)) }.map { routeTarget($0, n, i) }
        }
    }

    private mutating func accept(_ p: Place, _ i: RefuelFlowInput, _ fx: inout [RefuelEffect]) {
        dropAccepted()
        askPlace = nil
        accepted = p
        if let fix = i.fix { minDistM = GeoMath.haversineM(fix.lat, fix.lon, p.lat, p.lon) }
        fx.append(i.navigatingTo ? .addStop(p) : .navigate(p))
    }

    private mutating func refuel(full: Bool, _ i: RefuelFlowInput) {
        dropAccepted()
        askPlace = nil
        refueledAt = i.now
        refueledFull = full
        excluded.removeAll()
        lastPassed = nil
        lastPick = nil
        adviceDeclined = false
        spoken.removeAll()
    }
}
