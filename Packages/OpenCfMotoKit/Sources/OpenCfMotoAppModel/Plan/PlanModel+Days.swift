// SPDX-License-Identifier: AGPL-3.0-or-later
// A plan of several days (docs/spec/rutas.md): its days, the one being looked at, and «Manejar por día», which looks for
// towns on the way and puts the nights. The rider can move any of them; what they choose stays when the days are
// shared out again.

import Foundation
import OpenCfMotoCore

extension PlanModel {
    /// From one night to the next; one for a plan of a single day.
    public var days: [PlanTimeline.Day] { timeline?.days ?? [] }

    /// The day being looked at.
    public var focused: PlanTimeline.Day? { days.indices.contains(focusDay) ? days[focusDay] : nil }

    /// The vertices of `road` of one day. nil: a single day, or no road yet.
    public func dayVertices(_ day: Int) -> ClosedRange<Int>? {
        guard dayEnds.count > 1, dayEnds.indices.contains(day) else { return nil }
        return (day == 0 ? 0 : dayEnds[day - 1]) ... dayEnds[day]
    }

    /// Where day `day` ends: the night, or where the trip does.
    public func end(ofDay day: Int) -> PlannedStop? {
        guard days.indices.contains(day), let last = days[day].stops.last, plan.stops.indices.contains(last) else { return nil }
        return day == days.count - 1 && plan.roundTrip ? nil : plan.stops[last]
    }

    /// The road of the day being looked at, and where it starts. nil: not drawn yet.
    public var focusedRoad: (route: Route, start: Place)? {
        guard let start, let s = skyOf(focusDay) else { return nil }
        return (s.road, plan.start(ofDay: focusDay, from: start))
    }

    /// The stops of the day being looked at, with their place in the plan.
    public var focusedStops: [(index: Int, stop: PlannedStop)] {
        let d = plan.days
        return (d.indices.contains(focusDay) ? d[focusDay] : 0 ..< plan.stops.count).map { ($0, plan.stops[$0]) }
    }

    /// Looks at one day.
    public func focus(day: Int) {
        guard day != focusDay, plan.days.indices.contains(day) else { return }
        focusDay = day
        rebuild()
        loadSky()
    }

    /// More riding in that day than the rider asked for (once they, or the app, shared out the days).
    public func isTooLong(_ day: PlanTimeline.Day) -> Bool { PlanNights.isTooLong(day.ridingSec, hours: plan.hoursADay * 1.05) }

    /// It is too much for a day and nobody shared it out yet.
    public var asksForDays: Bool {
        days.count == 1 && timeline?.isEstimate == false && plan.dayHours == nil && PlanNights.isTooLong(days[0].ridingSec, hours: plan.hoursADay)
    }

    /// Several days, or enough riding to be.
    public var maySplit: Bool { days.count > 1 || plan.dayHours != nil || PlanNights.isTooLong(days.first?.ridingSec ?? 0, hours: 2) }

    // MARK: Nights

    /// «Manejar por día»: a new figure shares out the days again.
    public func setDayHours(_ hours: Double) {
        let h = PlannedRoute.clampDayHours(hours)
        guard h != plan.dayHours else { return }
        edit { $0.dayHours = h }
        splitDays(after: plans.roadDebounce)
    }

    /// Cuts the way into days of at most `hoursADay` and puts a night at the end of each, in a town by the road. The nights
    /// the rider chose stay; those the app had put are looked for again.
    public func splitDays(after wait: TimeInterval = 0) {
        nightsTask?.cancel()
        guard let start, plan.isRideable else { return }
        if nights != .looking { nights = .looking }
        var base = plan
        base.stops.removeAll { $0.kind == .sleep && $0.isSuggested == true }
        let key = base.roadKey(from: start.point), options = base.options(), hours = base.hoursADay, find = plans.nightsQuery
        nightsTask = Task { [weak self] in
            if wait > 0 { try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000)) }
            guard !Task.isCancelled, let drawn = await self?.drive(key, options), !Task.isCancelled, let self else { return }
            guard !drawn.route.isDirectFallback,
                  let t = PlanTimeline.build(base, from: start.point, route: drawn.route, departAt: self.departAt, calendar: self.plans.calendar)
            else { return self.splitEnded(.failed) }
            let road = RefuelRoute(drawn.route)
            var found: [(index: Int, stop: PlannedStop)] = [], choices: [UUID: [PlanNightPlace]] = [:], own: Set<UUID> = []
            var outcome = Nights.idle
            for day in t.days.indices {
                var from = t.days[day].fromM
                while t.days.count + found.count + own.count < PlannedRoute.maxDays,
                      let spot = PlanNights.spot(base, timeline: t, day: day, fromM: from, hours: hours) {
                    guard let places = try? await find(PlanNights.queryLine(road, window: spot.windowM.scaled(by: road.lengthM / max(t.distanceM, 1)))) else {
                        guard !Task.isCancelled else { return }
                        return self.splitEnded(.failed)
                    }
                    guard !Task.isCancelled else { return }
                    let ranked = PlanNights.ranked(places, plan: base, timeline: t, road: road, spot: spot, fromM: from)
                    guard let best = ranked.first else { outcome = .nowhere(day: day + found.count + own.count); break }
                    if let stop = best.stop {
                        own.insert(stop)
                        choices[stop] = Array(ranked.prefix(12))
                    } else {
                        // Before the first stop the road reaches after the town.
                        let at = t.stops.indices.first { t.days[day].stops.contains($0) && t.stops[$0].alongM > best.alongM } ?? t.days[day].stops.upperBound
                        let night = PlannedStop(place: best.place, kind: .sleep, isSuggested: true)
                        found.append((at, night))
                        choices[night.id] = Array(ranked.prefix(12))
                    }
                    from = best.alongM
                }
            }
            // The rider changed the plan meanwhile: what was looked for is of another one.
            var now = self.plan
            now.stops.removeAll { $0.kind == .sleep && $0.isSuggested == true }
            guard Self.content(now) == Self.content(base) else { return self.splitEnded(.idle) }
            self.nightChoices = choices
            self.edit { p in
                p.stops = base.stops.map { s in
                    guard own.contains(s.id) else { return s }
                    var night = s
                    night.kind = .sleep
                    return night
                }
                for (k, f) in found.enumerated() { p.stops.insert(f.stop, at: f.index + k) }
                p.dayHours = hours
            }
            Log.i("PLAN", "shared out in \(self.plan.days.count) day(s) of up to \(hours) h")
            self.splitEnded(outcome)
        }
    }

    private func splitEnded(_ next: Nights) {
        nightsTask = nil
        if nights != next { nights = next }
        if next == .failed { Log.i("PLAN", "nights: nothing came") }
    }

    /// Other places to sleep near this night, best first; empty: none known.
    public func choices(for night: UUID) async -> [PlanNightPlace] {
        if let known = nightChoices[night] { return byTheDay(known, night) }
        guard let i = plan.stops.firstIndex(where: { $0.id == night }), let road, !road.isDirectFallback, let t = timeline,
              t.stops.indices.contains(i) else { return [] }
        let day = plan.day(ofStop: i), at = t.stops[i].alongM, sampled = RefuelRoute(road)
        guard t.days.indices.contains(day) else { return [] }
        let reach = max(20_000, t.days[day].distanceM * 0.25)
        let window = max(t.days[day].fromM, at - reach) ... min(t.distanceM, at + reach)
        guard let places = try? await plans.nightsQuery(PlanNights.queryLine(sampled, window: window.scaled(by: sampled.lengthM / max(t.distanceM, 1)))) else { return [] }
        let spot = PlanNightSpot(index: i, targetM: at, windowM: window)
        let ranked = PlanNights.ranked(places, plan: plan, timeline: t, road: sampled, spot: spot, fromM: t.days[day].fromM).filter { $0.stop == nil }
        nightChoices[night] = Array(ranked.prefix(12))
        return byTheDay(nightChoices[night] ?? [], night)
    }

    /// Where the rider sleeps now says the same as the card of its day, and the other places are told from it.
    private func byTheDay(_ list: [PlanNightPlace], _ night: UUID) -> [PlanNightPlace] {
        guard let i = plan.stops.firstIndex(where: { $0.id == night }), let t = timeline, t.days.indices.contains(plan.day(ofStop: i)),
              let now = list.first(where: { $0.place.isSameLocation(as: plan.stops[i].place) }) else { return list }
        let off = t.days[plan.day(ofStop: i)].ridingSec - now.ridingSec
        return list.map { p in
            var p = p
            p.ridingSec = max(0, p.ridingSec + off)
            return p
        }
    }

    /// «Cambiar»: the rider's own night, which stays.
    public func sleep(at place: Place, instead night: UUID) {
        change(night) { s in
            s.place = place
            s.isSuggested = nil
        }
    }

    /// A night of the rider's own where the way passes by `place`.
    @discardableResult
    public func addNight(at place: Place) -> Bool { add(place, kind: .sleep) }

    /// «No dormir ahí»: a night put for sleeping goes; a town of the way stays as a stop.
    public func dropNight(_ night: UUID) {
        guard let s = plan.stops.first(where: { $0.id == night }) else { return }
        if s.isSuggested == true || PlannedStop.kind(forCategory: s.place.category) == .sleep { remove(night) } else { setKind(.rest, of: night) }
    }

    public func setLeave(_ minutes: Int, of night: UUID) {
        change(night) { $0.leaveMin = PlannedStop.clampLeave(minutes) }
    }

    /// «Volver a empezar»: the trip is all ahead again.
    public func restart() {
        guard plan.daysDone > 0 else { return }
        plans.restart(id)
    }
}

extension ClosedRange where Bound == Double {
    func scaled(by k: Double) -> ClosedRange<Double> { lowerBound * k ... upperBound * k }
}
