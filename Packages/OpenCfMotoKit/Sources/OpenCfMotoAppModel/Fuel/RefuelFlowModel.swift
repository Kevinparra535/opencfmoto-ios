// SPDX-License-Identifier: AGPL-3.0-or-later
// The refuel flow on the phone (docs/spec/app-features.md §15.10.1): RefuelFlow fed from the navigation, the refuel
// plan, the estimate and the GPS, and its effects carried out here.
//
// - Inputs: the plan is used only while it is for the route being navigated; a preview on screen keeps the flow
//   idle. Without a route the flow offers the nearest stations («paseo libre») only while the dash shows our UI.
// - Effects: «Ir a cargar» puts the station on the route as the stop (NavigationModel.setStop) — while following a
//   GPX track the stop is shown but the track is not rerouted; in a free ride it becomes the destination. Answers
//   are logged with FuelModel.logTap (one tap, allowed while moving). Voice lines wait until nothing else is being
//   spoken and no turn cue is within 500 m (RideModel's rule for fuel lines), 60 s at most. The deck turns to
//   Gasolina once per station.
// - Stations around the rider (free ride, no station on the route): one search, again only after 3 km or 5 min;
//   a failed search waits 60 s.
// - The stations the rider declined or passed are handed to RefuelPlanModel so the plan offers others.
// - Logs: stage codes and counts — never names, positions, litres or prices.

import Foundation
import Observation
import OpenCfMotoCore

@MainActor
@Observable
public final class RefuelFlowModel {
    @ObservationIgnored let core: AppCore
    @ObservationIgnored let fuel: FuelModel
    @ObservationIgnored let plan: RefuelPlanModel
    @ObservationIgnored let navigation: NavigationModel

    // MARK: Observable

    public private(set) var stage: RefuelStage = .idle
    /// Monotonic time (`services.clock`) the stage started.
    public private(set) var stageSince: TimeInterval = 0
    /// The deck's Gasolina tab has something new for the rider (cleared when the tab is shown).
    public private(set) var badge = false
    /// The last answer could not be logged (no bike selected): the deck says so.
    public private(set) var logRefused = false
    /// What went in at this station when it is not the usual (`grade`); forgotten once logged.
    private var chosenGrade: FuelGrade?
    /// «Extra» or «Corriente»: starts as the bike's usual. A station where a rider of extra got corriente is kept as one
    /// without it (StationMemory).
    public var grade: FuelGrade {
        get { chosenGrade ?? fuel.current?.profile?.grade ?? .premium }
        set { chosenGrade = newValue }
    }

    // MARK: Seams (tests, AppModel wiring)

    @ObservationIgnored var fixProvider: () -> LocationFix? = { nil }
    /// Our UI is on the dash (a free ride offers stations only then).
    @ObservationIgnored var isRiding: () -> Bool = { false }
    /// Fuel stations around the rider's last fix.
    @ObservationIgnored var nearbySearch: () async throws -> [Place]
    /// Why a voice line cannot start now (nil: clear).
    @ObservationIgnored var voiceBlocker: () -> String? = { nil }
    @ObservationIgnored var speak: (String) -> Void = { _ in }
    @ObservationIgnored var onShowFuelTab: (() -> Void)?
    @ObservationIgnored var imperial: () -> Bool = { false }
    @ObservationIgnored var nearbyMaxAge: TimeInterval = 300
    @ObservationIgnored var nearbyMoveM: Double = 3_000
    @ObservationIgnored var nearbyRetryAfter: TimeInterval = 60
    @ObservationIgnored var voiceMaxWait: TimeInterval = 60

    @ObservationIgnored let language: DashLanguage
    @ObservationIgnored private var flow = RefuelFlow()
    @ObservationIgnored private var nearby: [Place]?
    @ObservationIgnored private var nearbyAt: (lat: Double, lon: Double, t: TimeInterval)?
    @ObservationIgnored private var nearbyTask: Task<Void, Never>?
    @ObservationIgnored private var nearbyFailedAt: TimeInterval?
    @ObservationIgnored private var pendingVoice: (text: String, since: TimeInterval)?
    @ObservationIgnored private var updating = false
    @ObservationIgnored private var again = false

    init(core: AppCore, fuel: FuelModel, plan: RefuelPlanModel, navigation: NavigationModel) {
        self.core = core
        self.fuel = fuel
        self.plan = plan
        self.navigation = navigation
        language = DashLanguage(rawValue: core.language.rawValue) ?? .en
        let session = core.navigation
        let chip = PlaceSearch.poiChips.first { $0.query == "amenity=fuel" } ?? PlaceSearch.PoiChip(label: "Fuel", query: "amenity=fuel")
        nearbySearch = { try await session.searchNearby(chip) }
    }

    private var now: TimeInterval { core.services.clock.now() }

    // MARK: Actions

    /// Recompute (AppModel calls it on every navigation snapshot, plan change, fuel change and GPS fix).
    public func update() {
        guard !updating else { again = true; return }
        updating = true
        defer { updating = false }
        var rounds = 0
        repeat {
            again = false
            rounds += 1
            refreshNearby()
            let fx = flow.update(input())
            publish()
            apply(fx)
        } while again && rounds < 3
        retryVoice()
    }

    /// The rider's answer on the deck (or a handlebar shortcut).
    public func send(_ event: RefuelEvent) {
        let station = Self.station(flow.stage)
        let fx = flow.handle(event, input: input())
        if case .refueled = event, let station, fuel.current?.profile?.grade == .premium {
            fuel.noteStation(station, premium: grade == .premium)
        }
        Log.i("FUEL", "refuel flow answer \(Self.name(event)) at \(flow.stage.code)")
        publish()
        apply(fx)
        update()
    }

    /// The deck showed the Gasolina tab.
    public func clearBadge() {
        if badge { badge = false }
    }

    /// «Ver opciones»: the stations to choose from, best first.
    public var options: [RefuelTarget] {
        _ = stage
        return flow.options(input())
    }

    /// What the dash draws for the current stage (EcoModel, every frame).
    func dashCue(now: TimeInterval, turnInM: Double?) -> DashEco.Fuel? {
        RefuelFlowText.dashCue(stage, since: stageSince, now: now, turnInM: turnInM,
                               kmToReserve: fuel.current?.estimate.kmToReserve, language: language, imperial: imperial())
    }

    // MARK: Inputs

    private func input() -> RefuelFlowInput {
        let snap = navigation.snapshot
        let fix = fixProvider()
        let navigating = snap.mode.isNavigating && snap.route != nil
        let previewing = snap.preview != nil && !snap.mode.isNavigating
        var estimate = fuel.current?.estimate
        // A preview on screen, or a free ride with the dash elsewhere: nothing to offer.
        if previewing || (!navigating && !isRiding()) { estimate = nil }
        let speed = snap.route.flatMap { r in r.durationSec > 0 ? r.distanceM / r.durationSec : nil }
        return RefuelFlowInput(now: now, estimate: estimate, plan: navigating && plan.isActiveRoute ? plan.plan : .unknown,
                               searching: plan.isSearching, searchFailed: plan.searchFailed, retryInSec: plan.retryInSec,
                               navigatingTo: navigating,
                               fix: fix.map { RefuelFix(lat: $0.lat, lon: $0.lon, speedMps: $0.speedMps, headingDeg: $0.courseDeg) },
                               navStops: snap.stops, nearby: nearby, nearbySearching: nearbyTask != nil, routeSpeedMps: speed)
    }

    private func publish() {
        let s = flow.stage
        if s != stage {
            if s.code != stage.code { Log.i("FUEL", "refuel flow \(stage.code) → \(s.code)") }
            stage = s
        }
        if flow.stageSince != stageSince { stageSince = flow.stageSince }
        if plan.excluded != flow.excluded { plan.excluded = flow.excluded }
    }

    // MARK: Effects

    private func apply(_ effects: [RefuelEffect]) {
        for e in effects {
            switch e {
            case let .addStop(p):
                navigation.setStop(p)
            case .removeStop:
                navigation.setStop(nil)
            case let .navigate(p):
                navigation.navigate(to: p)
            case let .logRefuel(level):
                log(level.map { RefuelInput(kind: .partial, levelAfter: $0, grade: grade) } ?? RefuelInput(kind: .full, grade: grade))
                chosenGrade = nil
            case let .logLevel(level):
                log(RefuelInput(kind: .level, levelAfter: level))
            case let .speak(v):
                pendingVoice = (RefuelFlowText.voice(v, language: language, imperial: imperial()), now)
                retryVoice()
            case .showFuelTab:
                badge = true
                onShowFuelTab?()
            case .searchNearby:
                startNearby()
            case .retrySearch:
                plan.retryNow()
            }
        }
    }

    private func log(_ input: RefuelInput) {
        guard let bike = fuel.currentBikeId else {
            logRefused = true
            Log.w("FUEL", "refuel flow answer not logged: no bike")
            return
        }
        let outcome = fuel.logTap(input, for: bike)
        if case .logged = outcome {
            logRefused = false
        } else {
            logRefused = true
            Log.w("FUEL", "refuel flow answer not logged")
        }
    }

    private func retryVoice() {
        guard let p = pendingVoice else { return }
        if now - p.since > voiceMaxWait {
            pendingVoice = nil
            Log.i("FUEL", "refuel voice line dropped after \(Int(voiceMaxWait)) s")
            return
        }
        guard voiceBlocker() == nil else { return }
        pendingVoice = nil
        speak(p.text)
    }

    // MARK: Stations around the rider

    /// Forgets the last search once the rider moved on or it grew old (the flow then asks again).
    private func refreshNearby() {
        guard let at = nearbyAt else { return }
        let fix = fixProvider()
        let moved = fix.map { GeoMath.haversineM($0.lat, $0.lon, at.lat, at.lon) } ?? 0
        if moved > nearbyMoveM || now - at.t > nearbyMaxAge {
            nearby = nil
            nearbyAt = nil
        }
    }

    private func startNearby() {
        guard nearbyTask == nil, let fix = fixProvider() else { return }
        if let failed = nearbyFailedAt, now - failed < nearbyRetryAfter { return }
        let search = nearbySearch
        nearbyTask = Task { [weak self] in
            let result: [Place]?
            do { result = try await search() } catch { result = nil }
            guard let self, !Task.isCancelled else { return }
            self.nearbyTask = nil
            if let result {
                self.nearby = result
                self.nearbyAt = (fix.lat, fix.lon, self.now)
                self.nearbyFailedAt = nil
                Log.i("FUEL", "refuel flow: \(result.count) stations around the rider")
            } else {
                self.nearbyFailedAt = self.now
                Log.w("FUEL", "refuel flow: station search around the rider failed")
            }
            self.update()
        }
    }

    /// Where the rider is refuelling: the station they stopped at, or the one they just left.
    private static func station(_ s: RefuelStage) -> Place? {
        if case let .askAfter(p, _) = s { return p }
        return s.accepted
    }

    private static func name(_ e: RefuelEvent) -> String {
        switch e {
        case .go: return "go"
        case let .goOption(i): return "option \(i + 1)"
        case .notNow: return "not now"
        case .removeStop: return "remove stop"
        case let .refueled(l): return l == nil ? "refueled full" : "refueled partial"
        case .notYet: return "not yet"
        case .haveFuel: return "have fuel"
        case .didNotRefuel: return "did not refuel"
        case .retry: return "retry"
        }
    }
}
