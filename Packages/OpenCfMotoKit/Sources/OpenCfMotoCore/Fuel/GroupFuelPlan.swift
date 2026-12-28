// SPDX-License-Identifier: AGPL-3.0-or-later
// Where a group refuels together (docs/spec/rutas.md, «Rodada»). The bike with the shortest range decides: everybody
// leaves with a full tank and fills it at every stop, so where that one gets, all of them do.
//
// 1. The stations the rider put in the plan are refuels: the group keeps them. The ones this app added before may change
//    with the group; they stay while they do as well as any other choice (the road moves a little once they are in it).
// 2. Between two of them (or the start and the end) only what is missing is added: the fewest stops with the deciding bike
//    arriving at each with a margin, and among those the ones that leave it the most at the tightest point (then the
//    shortest way off the road). The margin is 30 % of its range and 60 km at most; where no station allows it, half of
//    that, and at last only the reserve.
// 3. Where not even that is enough there is a stretch without a station longer than its range: it is said with its length
//    and nothing is proposed.
//
// Distances along the road in the router's metres (`RefuelRoute`); going off it to a station counts there and back.

import Foundation

public struct GroupRefuel: Sendable, Equatable {
    public var place: Place
    /// From the start of the trip.
    public var alongM: Double
    /// Since the last full tank, the way in and out of the stations included.
    public var legKm: Double
    /// What is left to the deciding bike on arriving, before its reserve.
    public var leftKm: Double
    /// The plan already stops here (that stop), else it is one to add.
    public var planned: UUID?

    public init(place: Place, alongM: Double, legKm: Double, leftKm: Double, planned: UUID? = nil) {
        self.place = place; self.alongM = alongM; self.legKm = legKm; self.leftKm = leftKm; self.planned = planned
    }
}

public struct GroupFuelGap: Sendable, Equatable {
    /// From the last station (or the start) to the next one (or the end).
    public var fromM: Double
    public var toM: Double
    /// With the way in and out of the stations at its ends.
    public var km: Double
    public init(fromM: Double, toM: Double, km: Double) { self.fromM = fromM; self.toM = toM; self.km = km }
}

public struct GroupFuelPlan: Sendable, Equatable {
    /// In riding order: the plan's own and the ones to add.
    public var refuels: [GroupRefuel]
    /// From the last full tank to the end, and what is left to the deciding bike there.
    public var lastLegKm: Double
    public var lastLeftKm: Double

    public init(refuels: [GroupRefuel], lastLegKm: Double, lastLeftKm: Double) {
        self.refuels = refuels; self.lastLegKm = lastLegKm; self.lastLeftKm = lastLeftKm
    }

    /// The least anybody has left at any point, before the reserve.
    public var leastLeftKm: Double { refuels.map(\.leftKm).reduce(lastLeftKm, min) }
    public var missing: [GroupRefuel] { refuels.filter { $0.planned == nil } }

    public enum Result: Sendable, Equatable {
        case plan(GroupFuelPlan)
        case gap(GroupFuelGap)
    }

    static let marginShare = 0.3
    static let maxMarginKm = 60.0
    /// A station this close to one of the plan's is that one.
    static let sameStationM = 1_000.0

    public static func marginKm(_ rangeKm: Double) -> Double { min(maxMarginKm, rangeKm * marginShare) }

    /// What the app added stays unless another choice leaves this much more.
    static let steadyKm = 5.0

    /// A stop of the plan that is a station.
    public struct Planned: Sendable, Equatable {
        public var id: UUID
        public var station: RouteStation
        /// This app added it for the group: it may go.
        public var isOurs: Bool
        public init(id: UUID, station: RouteStation, isOurs: Bool = false) { self.id = id; self.station = station; self.isOurs = isOurs }
    }

    /// The stations already in the plan do, margin included: no need to look for more.
    public static func isEnough(planned: [Planned], lengthM: Double, rangeKm: Double) -> Bool {
        guard rangeKm.isFinite, rangeKm > 0 else { return false }
        let marks = [0] + planned.filter { !$0.isOurs }.map(\.station.alongM).sorted() + [lengthM]
        return zip(marks, marks.dropFirst()).allSatisfy { $1 - $0 <= (rangeKm - marginKm(rangeKm)) * 1000 }
    }

    /// - Parameters:
    ///   - rangeKm: a full tank of the deciding bike down to its reserve.
    ///   - lengthM: the whole trip.
    ///   - planned: the stops of the plan that are stations.
    ///   - stations: the ones known along the road.
    /// - Returns: nil when there is nothing to work with.
    public static func make(rangeKm: Double, lengthM: Double, planned: [Planned], stations: [RouteStation],
                            policy: RefuelPolicy = .standard) -> Result? {
        guard rangeKm.isFinite, rangeKm > 0, lengthM.isFinite, lengthM > 0 else { return nil }
        let range = rangeKm * 1000
        let inPlan = planned.filter { $0.station.alongM.isFinite }.sorted { $0.station.alongM < $1.station.alongM }
        let own = inPlan.filter { !$0.isOurs }, ours = inPlan.filter(\.isOurs)
        func node(_ p: Planned) -> Node { Node(m: min(max(p.station.alongM, 0), lengthM), off: p.station.offRouteM, place: p.station.place, planned: p.id) }
        let known = stations.filter { s in
            s.offRouteM <= policy.corridorM && s.alongM > 0 && s.alongM < lengthM
                && !inPlan.contains { abs($0.station.alongM - s.alongM) < sameStationM }
        }.map { Node(m: $0.alongM, off: $0.offRouteM, place: $0.place) }
        let choices = (known + ours.map(node)).sorted { $0.m < $1.m }
        // The start, the rider's own stations and the end.
        let ends = [Node(m: 0)] + own.map(node) + [Node(m: lengthM)]
        var chain = [ends[0]], gaps: [GroupFuelGap] = []
        for (a, b) in zip(ends, ends.dropFirst()) {
            let all = [a] + choices.filter { $0.m > a.m && $0.m < b.m } + [b]
            let margin = marginKm(rangeKm) * 1000
            if let way = [margin, margin / 2, 0].lazy.compactMap({ hops(all, reach: range - $0, range: range) }).first {
                chain += way.dropFirst()
            } else {
                gaps += zip(all, all.dropFirst()).filter { $0.leg(to: $1) > range }
                    .map { GroupFuelGap(fromM: $0.m, toM: $1.m, km: $0.leg(to: $1) / 1000) }
            }
        }
        // The longest one is what decides on another road, or on how much fuel to take along.
        if let worst = gaps.max(by: { $0.km < $1.km }) { return .gap(worst) }
        let best = GroupFuelPlan(chain, range: range)
        if !ours.isEmpty {
            let now = GroupFuelPlan([ends[0]] + inPlan.map(node) + [Node(m: lengthM)], range: range)
            if now.refuels.count <= best.refuels.count, now.leastLeftKm >= min(best.leastLeftKm, marginKm(rangeKm)) - steadyKm { return .plan(now) }
        }
        return .plan(best)
    }

    private init(_ chain: [Node], range: Double) {
        let legs = zip(chain, chain.dropFirst()).map { $0.leg(to: $1) }
        refuels = zip(chain.dropFirst().dropLast(), legs).compactMap { n, leg in
            n.place.map { GroupRefuel(place: $0, alongM: n.m, legKm: leg / 1000, leftKm: (range - leg) / 1000, planned: n.planned) }
        }
        lastLegKm = (legs.last ?? 0) / 1000
        lastLeftKm = (range - (legs.last ?? 0)) / 1000
    }

    private struct Node {
        var m: Double
        /// From the road to it.
        var off = 0.0
        var place: Place?
        var planned: UUID?

        func leg(to b: Node) -> Double { b.m - m + off + b.off }
    }

    /// From the first to the last with no hop longer than `reach`: the fewest stops, then the most left at the tightest,
    /// then the shortest way off the road. nil: it cannot be done.
    private static func hops(_ n: [Node], reach: Double, range: Double) -> [Node]? {
        struct Best { var stops: Int; var least: Double; var off: Double; var from: Int }
        var best = [Best?](repeating: nil, count: n.count)
        best[0] = Best(stops: 0, least: .infinity, off: 0, from: 0)
        for j in 1 ..< n.count {
            for i in stride(from: j - 1, through: 0, by: -1) {
                guard n[j].m - n[i].m <= reach else { break }
                let leg = n[i].leg(to: n[j])
                guard let b = best[i], leg <= reach else { continue }
                let next = Best(stops: b.stops + 1, least: min(b.least, range - leg), off: b.off + n[j].off, from: i)
                if let now = best[j], (now.stops, -now.least, now.off) <= (next.stops, -next.least, next.off) { continue }
                best[j] = next
            }
        }
        guard best[n.count - 1] != nil else { return nil }
        var at = n.count - 1, way = [n[at]]
        while at > 0, let b = best[at] { at = b.from; way.append(n[at]) }
        return way.reversed()
    }
}
