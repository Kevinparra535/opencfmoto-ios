// SPDX-License-Identifier: AGPL-3.0-or-later
// The stops of the trip on the deck (docs/spec/deck.md, «Lo que viene», «Tus paradas», «En la parada»): what the deck's
// pages show, read from the engine's TripStops, its hours and the road's sky. No request but the travel times of
// «Mejor orden». Places and notes never reach the log.

import Foundation
import OpenCfMotoCore

/// The cards under the road ahead: what the road does next, then the weather.
public enum DeckRoadCard: Sendable, Equatable {
    /// `inM` 0: on it; the height and the length are what is left of it.
    case slope(isClimb: Bool, inM: Double, heightM: Double, lengthM: Double, gradePct: Double)
    /// `on`: they are on a climb (true) or on a descent (false).
    case curves(inM: Double, count: Int, lengthM: Double, on: Bool?)
    case rain, cold, warm, high
}

/// The next stop, for the header of the road ahead.
public struct DeckNextStop: Sendable, Equatable {
    public let name: String
    public let inM: Double?
    public let arriveAt: Date?
    public let stayMin: Int?
    public let leaveAt: Date?
    /// The end of the trip: its hour, how far it is, and whether it is home.
    public let endAt: Date?
    public let endM: Double?
    public let endIsHome: Bool
}

/// «Tus paradas».
public struct DeckTripStops: Sendable, Equatable {
    public struct Row: Sendable, Equatable, Identifiable {
        public enum State: Sendable, Equatable { case done, passed, skipped, here, ahead }
        public let id: String
        public let state: State
        public let name: String
        public let kind: PlanStopKind
        /// When the rider got there, or will.
        public let at: Date?
        public let stayMin: Int?
        /// Metres from here (ahead).
        public let inM: Double?
        /// Its place among the stops ahead.
        public let index: Int?
    }

    /// What the fuel says about the rest of the trip.
    public enum Fuel: Sendable, Equatable {
        case spare(m: Double, isFull: Bool)
        case refuelAt(String)
        case needed
    }

    public enum Order: Sendable, Equatable {
        case idle, checking, best, applied(savedSec: Double), unknown
    }

    public let rows: [Row]
    /// Stopped, and at least two stops to move.
    public let canReorder: Bool
    /// The bike moves: the order is locked.
    public let isLocked: Bool
    public let order: Order
    public let destination: String
    public let endIsHome: Bool
    public let endAt: Date?
    public let remainM: Double?
    public let fuel: Fuel?
}

/// «En la parada».
public struct DeckStay: Sendable, Equatable {
    /// What waits on the leg to the next stop.
    public struct Leg: Sendable, Equatable {
        /// nil: no forecast.
        public var isDry: Bool?
        public var rainAt: Date?
        /// Metres up (+) or down (−) from here, when it is worth saying (≥ 100 m).
        public var heightM: Double?
        public init(isDry: Bool? = nil, rainAt: Date? = nil, heightM: Double? = nil) {
            self.isDry = isDry; self.rainAt = rainAt; self.heightM = heightM
        }
    }

    public struct Next: Sendable, Equatable {
        public let name: String
        public let kind: PlanStopKind?
        public let isEnd: Bool
        public let legM: Double?
        public let legSec: Double?
        public let leg: Leg
        public let refuels: Bool
    }

    public let name: String
    public let kind: PlanStopKind
    public let note: String
    public let number: Int
    public let count: Int
    public let stay: StopStay
    public let next: Next?
}

/// «¿Volvemos a …?»: the stop just ridden past.
public struct DeckMissedStop: Sendable, Equatable {
    public let name: String
    public let kind: PlanStopKind
    /// In a straight line.
    public let behindM: Double?
}

// MARK: - Reading them

extension DeckModel {
    func isHome(_ place: Place?) -> Bool {
        guard let place, let home = navigation.home else { return false }
        return GeoMath.haversineM(place.point, home.point) <= 150
    }

    /// The next stop and the end of the trip (nil: a trip without stops ahead).
    public var nextStop: DeckNextStop? {
        let snap = navigation.snapshot
        guard snap.mode.isNavigating, let next = snap.trip.ahead.first else { return nil }
        let hours = snap.schedule(now: eco.core.services.now())
        let first = hours?.stops.first
        return DeckNextStop(name: next.place.name, inM: first?.inM, arriveAt: first?.arriveAt, stayMin: next.stayMin,
                            leaveAt: first?.leaveAt, endAt: hours?.arriveAt, endM: hours?.remainM, endIsHome: isHome(snap.destination))
    }

    func tripStops(_ snap: NavSnapshot) -> DeckTripStops {
        let now = eco.core.services.now()
        let trip = snap.trip, hours = snap.schedule(now: now)
        var rows: [DeckTripStops.Row] = []
        for (i, d) in trip.done.enumerated() {
            let here = trip.stay != nil && i == trip.done.count - 1
            let state: DeckTripStops.Row.State = here ? .here : d.outcome == .visited ? .done : d.outcome == .passed ? .passed : .skipped
            // How long the rider was there, or what the plan says while they are.
            let stayed = d.leftMs.map { max(1, Int((Double($0 - d.atMs) / 60_000).rounded())) }
            rows.append(.init(id: "done-\(i)", state: state, name: d.stop.place.name, kind: d.stop.kind,
                              at: Date(timeIntervalSince1970: Double(d.atMs) / 1000),
                              stayMin: here ? trip.stay?.minutes : d.outcome == .visited ? stayed : nil, inM: nil, index: nil))
        }
        var seen: [String: Int] = [:]
        for (i, s) in trip.ahead.enumerated() {
            let key = "\(s.place.lat),\(s.place.lon)"
            let n = seen[key, default: 0]
            seen[key] = n + 1
            let h = hours.flatMap { $0.stops.indices.contains(i) ? $0.stops[i] : nil }
            rows.append(.init(id: "\(key)#\(n)", state: .ahead, name: s.place.name, kind: s.stop.kind, at: h?.arriveAt, stayMin: s.stayMin,
                              inM: h?.inM, index: i))
        }
        let remain = snap.progress?.remainM
        return DeckTripStops(rows: rows, canReorder: eco.isStopped && trip.ahead.count > 1, isLocked: !eco.isStopped, order: stopOrder,
                             destination: snap.destination?.name ?? "", endIsHome: isHome(snap.destination),
                             endAt: hours?.arriveAt, remainM: remain, fuel: fuelLeft(trip))
    }

    private func fuelLeft(_ trip: TripStops) -> DeckTripStops.Fuel? {
        if case let .notNeeded(marginKm) = eco.refuel.plan, eco.refuel.isActiveRoute {
            let e = eco.refuel.fuel.current?.estimate
            let full = e.flatMap { e in e.kmToReserve.flatMap { left in e.fullRangeToReserveKm.map { left >= $0 * 0.95 } } } ?? false
            return .spare(m: marginKm * 1000, isFull: full)
        }
        if let station = trip.ahead.first(where: { $0.stop.kind == .fuel || $0.isRefuel }) { return .refuelAt(station.place.name) }
        return eco.refuel.plan.need == nil ? nil : .needed
    }

    func stayInfo(_ snap: NavSnapshot) -> DeckStay? {
        let trip = snap.trip
        guard let stay = trip.stay, let here = trip.here else { return nil }
        let hours = snap.schedule(now: eco.core.services.now())
        var next: DeckStay.Next?
        if let s = trip.ahead.first {
            let h = hours?.stops.first
            next = .init(name: s.place.name, kind: s.stop.kind, isEnd: false, legM: h?.legM, legSec: h?.legSec, leg: eco.leg(h?.inM),
                         refuels: s.stop.kind == .fuel || s.isRefuel)
        } else if let end = snap.destination {
            next = .init(name: end.name, kind: nil, isEnd: true, legM: hours?.remainM, legSec: snap.progress?.etaSec.map(Double.init),
                         leg: eco.leg(hours?.remainM), refuels: false)
        }
        return DeckStay(name: here.stop.place.name, kind: here.stop.kind, note: here.stop.note, number: trip.done.count, count: trip.count,
                        stay: stay, next: next)
    }

    func missedStop(_ snap: NavSnapshot) -> DeckMissedStop? {
        guard let missed = snap.trip.missed else { return nil }
        let here = ride.lastFix.map { GeoPoint(lat: $0.lat, lon: $0.lon) } ?? snap.puck
        return DeckMissedStop(name: missed.stop.place.name, kind: missed.stop.kind,
                              behindM: here.map { GeoMath.haversineM($0, missed.stop.place.point) })
    }

    // MARK: The order

    /// The rider drags a stop to another place (positions among the stops ahead). Only while stopped.
    public func moveStop(from: Int, to: Int) {
        let n = navigation.snapshot.trip.ahead.count
        guard stopsOpen, eco.isStopped, from != to, (0 ..< n).contains(from), (0 ..< n).contains(to) else { return }
        var order = Array(0 ..< n)
        order.insert(order.remove(at: from), at: to)
        forgetStopOrder()
        eco.noteDeckCommand()
        eco.core.navigation.reorderStops(order)
    }

    func forgetStopOrder() {
        orderTask?.cancel()
        orderTask = nil
        if stopOrder != .idle { stopOrder = .idle }
    }

    /// «Mejor orden»: the stops ahead in the order that rides least, from here, the end of the trip fixed. A station the
    /// refuel flow asked for stays where it is: the tank decides that one.
    func findBestOrder() {
        let snap = navigation.snapshot
        let ahead = snap.trip.ahead
        guard orderTask == nil, eco.isStopped, ahead.count > 1, let end = snap.destination,
              let here = ride.lastFix.map({ GeoPoint(lat: $0.lat, lon: $0.lon) }) ?? snap.puck else { return }
        let fixed = (ahead.lastIndex { $0.isRefuel } ?? -1) + 1
        let free = Array(fixed ..< ahead.count)
        guard free.count > 1 else { stopOrder = .best; return }
        let start = fixed > 0 ? ahead[fixed - 1].place.point : here
        let points = [start] + free.map { ahead[$0].place.point } + [end.point]
        let places = ahead.map(\.place)
        stopOrder = .checking
        orderTask = Task { [weak self, tableQuery] in
            var matrix = TravelMatrix.straightLines(points)
            if let real = try? await tableQuery?(points) { matrix = real }
            guard !Task.isCancelled, let self else { return }
            self.orderTask = nil
            // The trip changed meanwhile: this answer is about another one.
            guard self.navigation.snapshot.trip.ahead.map(\.place) == places, self.eco.isStopped else { self.stopOrder = .idle; return }
            let best = StopOrder.best(matrix, roundTrip: false).dropLast().map { $0 }
            if best == Array(0 ..< free.count) {
                self.stopOrder = matrix.isEstimate ? .unknown : .best
            } else {
                func total(_ order: [Int]) -> Double {
                    let chain = [0] + order.map { $0 + 1 } + [points.count - 1]
                    return zip(chain, chain.dropFirst()).reduce(0) { $0 + matrix.seconds[$1.0][$1.1] }
                }
                self.stopOrder = .applied(savedSec: matrix.isEstimate ? 0 : max(0, total(Array(0 ..< free.count)) - total(best)))
                self.eco.core.navigation.reorderStops(Array(0 ..< fixed) + best.map { free[$0] })
            }
            Log.i("DECK", "best order of \(places.count) stop(s): \(best == Array(0 ..< free.count) ? "the same" : "changed")")
        }
    }
}

extension EcoModel {
    /// The cards under the road ahead, at most three: the climb, the curves and the descent by distance, then the rain, the
    /// coldest and the warmest point.
    public var roadCards: [DeckRoadCard] {
        let road = roadAhead.road, done = roadAhead.doneM
        var found: [(Double, DeckRoadCard)] = []
        for slope in [road.nextClimb(from: done), road.nextDescent(from: done)].compactMap({ $0 }) {
            let inM = max(0, slope.startM - done)
            let left = inM > 0 ? 1 : max(0, min(1, (slope.endM - done) / max(slope.lengthM, 1)))
            found.append((inM, .slope(isClimb: slope.isClimb, inM: inM, heightM: slope.heightM * left, lengthM: slope.lengthM * left,
                                      gradePct: slope.gradePct)))
        }
        if let c = road.nextCurves(from: done) {
            let on = road.slopes.first { $0.startM <= c.startM && $0.endM >= c.startM }?.isClimb
            found.append((c.startM - done, .curves(inM: c.startM - done, count: c.count, lengthM: c.endM - c.startM, on: on)))
        }
        var cards = found.sorted { $0.0 < $1.0 }.map(\.1)
        if let i = insights {
            cards += i.hasWeather ? [.rain, .cold, .warm] : i.highest == nil ? [.rain] : [.rain, .high]
        }
        return Array(cards.prefix(3))
    }

    /// What waits between here and `inM` polyline metres ahead.
    func leg(_ inM: Double?) -> DeckStay.Leg {
        guard let inM, let i = insights, let route = navigation.snapshot.route else { return DeckStay.Leg() }
        let end = i.doneM + inM * refuelRoute(route).scale
        var out = DeckStay.Leg()
        if i.hasWeather {
            let wet = i.rain.flatMap { $0.startM < end ? $0 : nil }
            out.isDry = wet == nil && !i.rainingNow
            out.rainAt = wet.map { Date(timeIntervalSince1970: $0.startTime) }
        }
        let heights = i.profile.filter { $0.alongM >= i.doneM && $0.alongM <= end }.map(\.elevationM)
        if let here = i.altitudeM ?? heights.first, let hi = heights.max(), let lo = heights.min() {
            let up = hi - here, down = here - lo
            if max(up, down) >= 100 { out.heightM = up >= down ? up : -down }
        }
        return out
    }
}
