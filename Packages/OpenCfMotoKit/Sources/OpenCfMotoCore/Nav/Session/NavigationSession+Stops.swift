// SPDX-License-Identifier: AGPL-3.0-or-later
// The stops of the trip while it is ridden (TripStops): what the plan says about each, reaching one, the stay, riding
// past one and going back, another order, skipping the next. Logs: counts only, never places.

import Foundation

extension NavigationSession {
    /// Beyond this the rider has left the stop.
    static let stopLeftM = 150.0
    /// Still for this long at a stop: the rider stopped there (a moment at a light is not).
    static let stopStandSec: TimeInterval = 10
    static let stopStandSpeedMps = 5 / 3.6
    /// Ridden past: the way back is offered for this many metres.
    static let stopReturnM = 3_000.0

    /// At the last stop done.
    struct StopHere: Equatable {
        /// Where the rider reached it (the bike may stand some way from the place itself).
        var point: GeoPoint
        var stillSince: TimeInterval?
        var stood = false
    }

    // MARK: Snapshot

    func tripStopsLocked() -> TripStops {
        guard isNavTo else { return TripStops() }
        let known = plannedLocked(s.stops)
        let ahead = s.stops.indices.map { i -> StopAhead in
            let place = s.stops[i]
            let refuel = s.fuelStop?.isSameLocation(as: place) ?? false
            let along = s.stopsAlongM.indices.contains(i) ? s.stopsAlongM[i] : nil
            if let p = known[i] { return StopAhead(stop: p, hasStay: true, alongM: along, isRefuel: refuel) }
            return StopAhead(stop: Self.unplanned(place, refuel: refuel), hasStay: false, alongM: along, isRefuel: refuel)
        }
        return TripStops(ahead: ahead, done: s.stopsDone, stay: s.stopStay, offersReturn: s.returnOfferedAtM != nil)
    }

    /// What the plan says about each of `stops` (nil: added on the way). A place visited twice has its own words each time.
    func plannedLocked(_ stops: [Place]) -> [PlannedStop?] {
        var left = s.plannedStops
        return stops.map { place in
            left.firstIndex { $0.place.isSameLocation(as: place) }.map { left.remove(at: $0) }
        }
    }

    static func unplanned(_ place: Place, refuel: Bool) -> PlannedStop {
        let kind = refuel ? .fuel : PlannedStop.kind(forCategory: place.category) ?? .other
        return PlannedStop(id: UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)), place: place, kind: kind, stayMin: 0)
    }

    // MARK: Reaching one

    /// The next stop is done: off the list, its words kept with it.
    func finishNextStopLocked(_ outcome: StopDone.Outcome) -> StopDone? {
        guard let place = s.stops.first else { return nil }
        let refuel = s.fuelStop?.isSameLocation(as: place) ?? false
        var done = StopDone(stop: Self.unplanned(place, refuel: refuel), outcome: outcome, atMs: wallMs, hasStay: false)
        if let k = s.plannedStops.firstIndex(where: { $0.place.isSameLocation(as: place) }) {
            done.stop = s.plannedStops.remove(at: k)
            done.hasStay = true
        }
        s.stops.removeFirst()
        if !s.stopsAlongM.isEmpty { s.stopsAlongM.removeFirst() }
        if refuel { s.fuelStop = nil }
        leaveStopLocked()
        s.returnOfferedAtM = nil
        s.stopsDone.append(done)
        s.pinsRevision = nil
        s.dirty = true
        // The refuel flow asks its own questions, and a place the plan only rides through is not missed.
        if outcome == .passed, !refuel, !(done.hasStay && done.stop.stayMin == 0) { s.returnOfferedAtM = s.rideStats.movingDistM }
        return done
    }

    /// Reached: the stay begins once the rider really stops (`noteStopLocked`).
    func reachNextStopLocked(at point: GeoPoint) {
        guard finishNextStopLocked(.visited) != nil else { return }
        s.stopHere = StopHere(point: point)
    }

    /// Each fix while riding: standing at the stop just reached, leaving it, or riding on past one.
    func noteStopLocked(_ fix: LocationFix) {
        if let at = s.returnOfferedAtM, s.rideStats.movingDistM - at >= Self.stopReturnM {
            s.returnOfferedAtM = nil
            if let k = s.stopsDone.indices.last { s.stopsDone[k].outcome = .skipped }
            s.dirty = true
        }
        guard var here = s.stopHere else { return }
        if GeoMath.haversineM(fix.point, here.point) > Self.stopLeftM {
            let passed = !here.stood
            leaveStopLocked()
            if passed, let last = s.stopsDone.indices.last {
                s.stopsDone[last].outcome = .passed
                let d = s.stopsDone[last]
                if d.stop.kind != .fuel, !(d.hasStay && d.stop.stayMin == 0) { s.returnOfferedAtM = s.rideStats.movingDistM }
            }
            s.dirty = true
            return
        }
        let now = clock.now()
        if (fix.speedMps ?? 0) <= Self.stopStandSpeedMps {
            let since = here.stillSince ?? now
            here.stillSince = since
            s.stopHere = here
            if now - since >= Self.stopStandSec { standAtStopLocked() }
        } else {
            here.stillSince = nil
            s.stopHere = here
        }
    }

    /// The rider stopped at the stop: the stay counts from when they got there.
    func standAtStopLocked() {
        guard var here = s.stopHere, !here.stood, let last = s.stopsDone.last else { return }
        here.stood = true
        s.stopHere = here
        s.stopStay = StopStay(sinceMs: last.atMs, plannedMin: last.hasStay ? last.stop.stayMin : nil)
        Log.i("NAV", "[GPX] at a stop")
        s.dirty = true
    }

    func leaveStopLocked() {
        if s.stopStay != nil, let last = s.stopsDone.indices.last { s.stopsDone[last].leftMs = wallMs }
        s.stopHere = nil
        s.stopStay = nil
    }

    /// The bike is off. A place to park is seldom right at the place: near enough to the next stop, this is it.
    func bikeOffAtStopLocked() {
        guard isNavTo else { return }
        if s.stopHere == nil, let fix = s.lastFix, let next = s.stops.first {
            let near = GeoMath.haversineM(fix.lat, fix.lon, next.lat, next.lon) <= Self.stopLeftM
            var beside = false
            if let p = s.progress, let along = s.stopsAlongM.first ?? nil, p.offTrackM <= Self.stopLeftM {
                beside = abs(along - p.doneM) <= Self.stopLeftM
            }
            if near || beside { reachNextStopLocked(at: fix.point) }
        }
        standAtStopLocked()
    }

    // MARK: The rider's changes

    /// «10 min más».
    public func extendStay(minutes: Int) {
        mutate {
            guard var stay = s.stopStay else { return }
            // Longer than planned already: from now, not from the hour gone by.
            if let left = stay.leftSec(now: wallClock()), left < 0 { stay.extraMin += Int((-left / 60).rounded(.up)) }
            if stay.minutes == nil { stay.extraMin = max(0, Int(wallClock().timeIntervalSince1970 - Double(stay.sinceMs) / 1000) / 60) }
            stay.extraMin = min(stay.extraMin + max(0, minutes), PlannedStop.maxStayMin)
            s.stopStay = stay
            refreshHoursLocked()
        }
    }

    /// «Seguir ahora»: the stay is over, wherever the bike is.
    public func endStay() {
        mutate {
            guard s.stopHere != nil else { return }
            leaveStopLocked()
            refreshHoursLocked()
        }
    }

    /// «Saltar la siguiente»: the road is asked again without it.
    public func skipNextStop() {
        mutate {
            guard isNavTo, finishNextStopLocked(.skipped) != nil else { return }
            Log.i("NAV", "[GPX] next stop skipped (\(s.stops.count) left)")
            replaceStopsLocked(s.stops, offline: .keepRoad)
        }
    }

    /// Another order for the stops ahead: `order` holds each index once. Without internet the road to ride does not
    /// exist, so the order the rider had comes back.
    public func reorderStops(_ order: [Int]) {
        mutate {
            guard isNavTo, order.sorted() == Array(s.stops.indices), order != Array(s.stops.indices) else { return }
            let known = plannedLocked(s.stops)
            let before = s.stops
            s.plannedStops = order.compactMap { known[$0] }
            Log.i("NAV", "[GPX] stops in another order (\(s.stops.count))")
            replaceStopsLocked(order.map { before[$0] }, offline: .goBack(stops: before, planned: known.compactMap { $0 }))
        }
    }

    /// «Volvamos»: the stop ridden past is the next one again.
    public func returnToMissedStop() {
        mutate {
            guard isNavTo, s.returnOfferedAtM != nil, let missed = s.stopsDone.last else { return }
            let before = s.stops, planned = s.plannedStops
            s.returnOfferedAtM = nil
            s.stopsDone.removeLast()
            if missed.hasStay { s.plannedStops.insert(missed.stop, at: 0) }
            Log.i("NAV", "[GPX] back to the stop ridden past")
            replaceStopsLocked([missed.stop.place] + before, offline: .goBack(stops: before, planned: planned))
        }
    }

    /// «Seguir»: not going back.
    public func forgetMissedStop() {
        mutate {
            guard s.returnOfferedAtM != nil else { return }
            s.returnOfferedAtM = nil
            if let k = s.stopsDone.indices.last { s.stopsDone[k].outcome = .skipped }
            s.dirty = true
        }
    }

    /// The arrival with another stay, without waiting for the next fix.
    func refreshHoursLocked() {
        if let eta = s.progress?.etaSec { s.metrics.arrive = arrivalLocked(eta, now: wallClock()) }
        s.dirty = true
    }

    /// The hour the trip ends: the riding left, the stays ahead and what is left of this one.
    func arrivalLocked(_ etaSec: Int?, now: Date) -> String {
        let stay = isNavTo ? Int(tripStopsLocked().staySec(now: now).rounded()) : 0
        return NavFormat.formatArrival(etaSec.map { $0 + stay }, now: now, timeZone: timeZone)
    }
}
