// SPDX-License-Identifier: AGPL-3.0-or-later
// Trip continuity (docs/spec/navigation-dash.md §15 «Trip continuity»): riders always switch the bike off at a stop (fuel, food,
// a viewpoint). The trip must survive that — and iOS ending the app while the phone sits locked in a pocket.
//
// - Saves the active trip (`ActiveTripStore`) while navigating: at once when the route changes or the guidance
//   pauses or resumes, then at most every `saveInterval`, and when the app goes to the background. Cleared when
//   the trip ends (arrival, End, free ride).
// - Bike off (`TripPauseTracker`: the dash link down inside a session while the bike is stopped) pauses the
//   guidance: no voice, no reroute, no arrival while the rider walks around. Link back (or riding away without
//   it) resumes it with «Seguimos a …».
// - At launch a saved trip resumes by itself when it is recent and the rider is where it stopped
//   (`TripResumePolicy`); older or elsewhere, `offer` asks («¿Seguir a Villa de Leyva?»). A trip saved while
//   the bike was off resumes paused: silent until the bike is back.
// - Nothing here asks a server: the saved route is followed as it is (off it, the usual reroute applies).
// - Logs: events and ages only, never positions or names.

import Foundation
import Observation
import OpenCfMotoCore

/// The dash link as trip continuity sees it.
public enum DashLinkState: Sendable, Equatable {
    case live
    /// Down inside a running session (ignition cycle, Wi-Fi drop).
    case down
    case noSession
}

@MainActor
@Observable
public final class TripContinuityModel {
    @ObservationIgnored let core: AppCore
    @ObservationIgnored let navigation: NavigationModel

    /// A saved trip the rider may go on with («¿Seguir a …?» on the phone and the deck).
    public struct Offer: Sendable, Equatable {
        public var name: String
        /// Distance left, formatted («103 km»); nil when unknown.
        public var remaining: String?
    }

    // MARK: Observable

    /// Asking whether to go on with a saved trip (nil = nothing to ask).
    public private(set) var offer: Offer?
    /// The bike is off at a stop and the guidance waits (wall clock of the pause).
    public private(set) var pausedSince: Date?
    /// When guidance last resumed after a pause (the model's monotonic clock): the dash draws the route ahead again.
    public private(set) var resumedAt: TimeInterval?

    // MARK: Seams (tests)

    @ObservationIgnored var store: ActiveTripStore
    @ObservationIgnored var policy: TripResumePolicy = .standard
    @ObservationIgnored var tracker = TripPauseTracker()
    @ObservationIgnored var saveInterval: TimeInterval = 30
    @ObservationIgnored var tickInterval: TimeInterval = 5
    /// The rider's last fix (RideModel).
    @ObservationIgnored var lastFixProvider: () -> LocationFix? = { nil }

    /// The rider let the offered trip go.
    @ObservationIgnored var onDeclined: (() -> Void)?

    // MARK: Private

    @ObservationIgnored private var pending: ActiveTrip?
    @ObservationIgnored private var started = false
    @ObservationIgnored private var wasNavigating = false
    @ObservationIgnored private var startedAtMs: Int64?
    @ObservationIgnored private var lastSaveAt: TimeInterval?
    @ObservationIgnored private var lastRouteKey: String?
    @ObservationIgnored private var tickTask: Task<Void, Never>?
    @ObservationIgnored private var linkState: DashLinkState = .noSession
    /// The refuel stop accepted in the fuel flow, kept with the trip.
    @ObservationIgnored public var refuelStop: Place? {
        didSet { if refuelStop != oldValue { save(force: true) } }
    }

    init(core: AppCore, navigation: NavigationModel) {
        self.core = core
        self.navigation = navigation
        store = ActiveTripStore(directory: Self.directory(core.services.files.tripsDirectory))
    }

    /// `<support>/active-trip/`, next to the trips folder.
    nonisolated static func directory(_ trips: URL) -> URL {
        trips.deletingLastPathComponent().appendingPathComponent("active-trip", isDirectory: true)
    }

    private var nowMs: Int64 { Int64((core.services.now().timeIntervalSince1970 * 1000).rounded()) }
    private var mono: TimeInterval { core.services.clock.now() }

    // MARK: Launch

    /// Once at launch: resume a saved trip by itself, offer it, or drop it.
    func start() {
        guard !started else { return }
        started = true
        guard let trip = store.load() else { return }
        if navigation.snapshot.mode.isNavigating {
            // Something already navigates (an opened GPX, a test): the saved trip is the past.
            store.clear()
            return
        }
        let decision = policy.decide(trip, nowMs: nowMs, position: lastFixProvider()?.point)
        let ageMin = max(0, Int((nowMs - trip.savedAtMs) / 60_000))
        switch decision {
        case .resume:
            Log.i("TRIP", "saved trip (\(ageMin) min old) resumes\(trip.pausedAtMs != nil ? " paused" : "")")
            resume(trip)
        case .ask:
            Log.i("TRIP", "saved trip (\(ageMin) min old) offered")
            pending = trip
            let sep: Character = core.language == .es ? "," : "."
            offer = Offer(name: trip.name, remaining: trip.remainingM.map {
                NavFormat.formatDistance($0, units: core.currentSettings.map.units, decimalSeparator: sep)
            })
        case let .discard(reason):
            Log.i("TRIP", "saved trip dropped (\(reason.rawValue), \(ageMin) min old)")
            store.clear()
        }
    }

    /// «Seguir»: go on with the offered trip.
    public func acceptOffer() {
        guard let trip = pending else { return }
        pending = nil
        offer = nil
        Log.i("TRIP", "offered trip accepted")
        resume(trip)
    }

    /// «Terminar»: forget the offered trip.
    public func declineOffer() {
        guard pending != nil else { return }
        pending = nil
        offer = nil
        store.clear()
        Log.i("TRIP", "offered trip declined")
        onDeclined?()
    }

    private func resume(_ trip: ActiveTrip) {
        startedAtMs = trip.startedAtMs
        refuelStop = trip.refuelStop
        // The bike was off when the trip was saved, and is not back yet: resume silent and paused.
        let paused = trip.pausedAtMs != nil && linkState != .live
        core.navigation.resumeTrip(trip, paused: paused)
        if paused {
            tracker.assumePaused(now: mono)
            pausedSince = trip.pausedAtMs.map { Date(timeIntervalSince1970: Double($0) / 1000) }
            startTicking()
        }
        wasNavigating = true
        lastRouteKey = nil
    }

    /// «Retomar ruta» (the deck's pause screen): go on now, before the dash link or the speed says so.
    public func resumeNow() {
        guard pausedSince != nil else { return }
        Log.i("TRIP", "resumed by hand")
        apply(tracker.resumeByHand() ?? .resume, announce: true)
        stopTicking()
    }

    /// The launch screen `-uiScreen homepaused`: the running trip, twelve minutes into a stop.
    public func showPauseForScreenshot() {
        guard navigation.snapshot.mode.isNavigating, pausedSince == nil else { return }
        core.navigation.pauseGuidance()
        pausedSince = core.services.now().addingTimeInterval(-12 * 60)
    }

    // MARK: Inputs

    /// Every navigation snapshot (AppModel chains it after the refuel plan).
    func snapshotChanged() {
        let snap = navigation.snapshot
        let navigating = snap.mode.isNavigating
        if navigating {
            if !wasNavigating {
                wasNavigating = true
                startedAtMs = startedAtMs ?? nowMs
                if pending != nil { pending = nil; offer = nil } // a new trip replaces the offered one
            }
            let key = snap.route.map(RefuelPlanModel.key) ?? "none"
            save(force: key != lastRouteKey)
            lastRouteKey = key
        } else if wasNavigating {
            // Arrival, End or free ride: the trip is over.
            wasNavigating = false
            startedAtMs = nil
            lastRouteKey = nil
            refuelStop = nil
            tracker.reset()
            stopTicking()
            if pausedSince != nil { pausedSince = nil }
            store.clear()
            Log.i("TRIP", "trip ended — saved trip cleared")
        }
    }

    /// The dash link changed (ConnectionModel).
    func linkChanged(_ state: DashLinkState) {
        let previous = linkState
        linkState = state
        guard wasNavigating else { return }
        switch state {
        case .live:
            apply(tracker.link(up: true, now: mono), announce: true)
            stopTicking()
        case .down:
            apply(tracker.link(up: false, now: mono), announce: true)
            startTicking()
        case .noSession:
            // The rider stopped the session on purpose: not a stop. Go on quietly if paused.
            apply(tracker.link(up: true, now: mono), announce: previous != .down)
            stopTicking()
        }
    }

    /// Every GPS fix (RideModel).
    func ingest(_ fix: LocationFix) {
        guard wasNavigating else { return }
        apply(tracker.fix(speedMps: fix.speedMps, now: mono), announce: true)
    }

    func scenePhaseChanged(_ phase: AppScenePhase) {
        if phase == .background { save(force: true) }
    }

    private func apply(_ event: TripPauseTracker.Event?, announce: Bool) {
        guard let event else { return }
        switch event {
        case .pause:
            pausedSince = core.services.now()
            core.navigation.pauseGuidance()
            Log.i("TRIP", "bike off at a stop — guidance paused")
        case .resume:
            let minutes = pausedSince.map { max(0, Int(core.services.now().timeIntervalSince($0) / 60)) } ?? 0
            pausedSince = nil
            resumedAt = mono
            core.navigation.resumeGuidance(announce: announce)
            Log.i("TRIP", "bike back after \(minutes) min — guidance resumed")
        }
        save(force: true)
    }

    // MARK: Tick (a stop with no new fix still pauses)

    private func startTicking() {
        guard tickTask == nil else { return }
        let interval = tickInterval
        tickTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: UInt64(interval * 1_000_000_000))
                guard !Task.isCancelled, let self else { return }
                self.apply(self.tracker.tick(now: self.mono), announce: true)
            }
        }
    }

    private func stopTicking() {
        tickTask?.cancel()
        tickTask = nil
    }

    // MARK: Save

    private func save(force: Bool) {
        let snap = navigation.snapshot
        guard wasNavigating, snap.mode.isNavigating, let trip = currentTrip(snap) else { return }
        let now = mono
        if !force, let last = lastSaveAt, now - last < saveInterval { return }
        lastSaveAt = now
        if !store.save(trip) { Log.w("TRIP", "could not save the active trip") }
    }

    private func currentTrip(_ snap: NavSnapshot) -> ActiveTrip? {
        let target: ActiveTrip.Target
        var route = snap.route
        switch snap.mode {
        case .freeRide:
            return nil
        case let .navTo(place):
            target = .place(place)
        case let .gpx(name):
            guard let r = snap.route, r.points.count >= 2 else { return nil }
            target = .track(GpxTrack(name: name, points: r.points))
            route = nil
        }
        let pausedMs = pausedSince.map { Int64(($0.timeIntervalSince1970 * 1000).rounded()) }
        return ActiveTrip(target: target, route: route, doneM: snap.progress?.doneM ?? 0, startedAtMs: startedAtMs ?? nowMs,
                          savedAtMs: nowMs, lastPoint: snap.puck ?? lastFixProvider()?.point, refuelStop: refuelStop,
                          pausedAtMs: pausedMs, stops: snap.stops.isEmpty ? nil : snap.stops, options: snap.tripOptions,
                          planned: snap.trip.ahead.contains(where: \.hasStay) ? snap.trip.ahead.filter(\.hasStay).map(\.stop) : nil,
                          stopsDone: snap.trip.done.isEmpty ? nil : snap.trip.done, stay: snap.trip.stay)
    }
}
