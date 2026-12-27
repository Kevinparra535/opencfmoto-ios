// SPDX-License-Identifier: AGPL-3.0-or-later
// «Cómo ir» of a plan (docs/spec/rutas.md): the two ways to go and what each thing to keep off means on this trip.

import Foundation

/// What the page says about one thing to keep off.
public enum AvoidNote: Sendable, Equatable {
    /// «No hay en esta ruta»: ticked or not, nothing changes.
    case absent
    /// Not ticked: the road has some (nil: how much is not known).
    case has(metres: Double?)
    /// Ticked: what it takes away.
    case takesOff(metres: Double?)
    /// Ticked, and the only one that changes the road: what it costs.
    case costs(seconds: Double)
    /// Ticked, and the road has some all the same: there is no other way.
    case left(metres: Double?)
}

/// One road and what it is made of.
public struct PlanWay: Sendable, Equatable {
    public var distanceM: Double
    public var durationSec: Double
    public var use: RouteRoadUse?
    public init(distanceM: Double, durationSec: Double, use: RouteRoadUse?) {
        self.distanceM = distanceM; self.durationSec = durationSec; self.use = use
    }
}

public enum PlanWays {
    /// Below this, more or less time is the same time.
    static let sameSec = 60.0
    /// The yard of a petrol station is not an unpaved road.
    static let trifleM = 100.0
    /// A ramp is not a motorway the road could have kept off.
    static let rampM = 1_000.0

    /// What each kind means. `chosen`: the road drawn, keeping off `avoids`; `free`: the same way to go keeping off
    /// nothing (with `avoids` empty, the same road). A kind the router says nothing about is left out.
    public static func notes(avoids: Set<RoadKind>, chosen: PlanWay, free: PlanWay?) -> [RoadKind: AvoidNote] {
        var out: [RoadKind: AvoidNote] = [:]
        // The kinds ticked that the free road has, and so change something.
        let counting = avoids.filter { isThere(free?.use?[$0]) }
        for kind in RoadKind.allCases {
            let now = chosen.use?[kind]
            if !avoids.contains(kind) {
                if let now { out[kind] = isThere(now) ? .has(metres: metres(now)) : .absent }
                continue
            }
            if isThere(now), kind != .motorway || (metres(now) ?? .infinity) >= rampM {
                out[kind] = .left(metres: metres(now))
                continue
            }
            guard now != nil, let free, let before = free.use?[kind] else { continue }
            guard isThere(before) else { out[kind] = .absent; continue }
            let extra = chosen.durationSec - free.durationSec
            out[kind] = counting == [kind] && extra >= sameSec ? .costs(seconds: extra) : .takesOff(metres: metres(before))
        }
        return out
    }

    /// What everything ticked costs together: only when more than one thing changes the road.
    public static func extraSec(avoids: Set<RoadKind>, chosen: PlanWay, free: PlanWay?) -> Double? {
        guard let free, avoids.filter({ isThere(free.use?[$0]) }).count > 1 else { return nil }
        let extra = chosen.durationSec - free.durationSec
        return extra >= sameSec ? extra : nil
    }

    private static func isThere(_ a: RouteRoadUse.Amount?) -> Bool {
        switch a {
        case nil, .absent?: return false
        case .present?: return true
        case let .metres(m)?: return m >= trifleM
        }
    }

    private static func metres(_ a: RouteRoadUse.Amount?) -> Double? {
        if case let .metres(m)? = a { return m }
        return nil
    }
}
