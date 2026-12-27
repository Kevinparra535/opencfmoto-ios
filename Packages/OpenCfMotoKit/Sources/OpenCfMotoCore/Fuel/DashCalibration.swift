// SPDX-License-Identifier: AGPL-3.0-or-later
// Learning from the bike's own figures. The dash of a CFMOTO shows a range in km (and, on its second information
// screen, an average consumption); the link does not send them, so the rider types them in: «la moto marca 210 km».
//
// What a reading teaches, in order of trust:
// 1. The level now. The bike's range is a level the bike measured: it becomes the estimate's anchor.
//    It is read as kilometres to EMPTY (nothing says a dash keeps the reserve apart), so the reserve is taken off:
//    if the bike already did it, the estimate errs on the short side.
// 2. How optimistic the bike is (`ratio`): between two readings of the same tank the shown range drops by ΔR while
//    Δd km were ridden. Δd ÷ ΔR under 1 = the bike promises more than it gives. Σ Δd ÷ Σ ΔR over the last 5 pairs,
//    each of at least 30 km, held within 0.6…1.25.
// 3. The consumption (`kmPerL`), while there are no full-to-full refuels to learn it from: the average the dash
//    shows × ratio, or (shown range × ratio + km since the tank was full) ÷ tank. The mean of the last 5, held
//    within 0.7…1.15 × the starting figure: a dash is no pump.
// Everything is kept as if ridden alone (LoadProfile.swift).

import Foundation

public struct DashCalibration: Sendable, Equatable {
    public static let lastN = 5
    public static let minPairKm = 30.0
    public static let minDropKm = 10.0
    public static let ratioRange = 0.6 ... 1.25
    /// Around the seed.
    public static let kmPerLBand = 0.7 ... 1.15

    /// Real km per km the bike takes off its range; 1 until there is a pair.
    public var ratio: Double
    /// How many pairs of readings it comes from.
    public var pairs: Int
    /// km/L riding alone; nil when no reading allows it.
    public var kmPerL: Double?
    /// How many readings `kmPerL` comes from.
    public var readings: Int

    public init(ratio: Double = 1, pairs: Int = 0, kmPerL: Double? = nil, readings: Int = 0) {
        self.ratio = ratio
        self.pairs = pairs
        self.kmPerL = kmPerL
        self.readings = readings
    }

    public static let none = DashCalibration()

    public static func compute(log: [RefuelEntry], seedKmPerL: Double, tankL: Double) -> DashCalibration {
        guard log.contains(where: { $0.shownRangeKm != nil }) else { return .none }
        var drops: [(km: Double, shown: Double)] = []
        // The last reading of the tank being walked, and whether km went unseen since.
        var from: RefuelEntry?
        for e in log {
            if e.isUnseen || e.kind.isRefuel { from = nil }
            guard let r = e.shownRangeKm else { continue }
            if let a = from, let ra = a.shownRangeKm {
                let km = e.odometerKm - a.odometerKm, drop = ra - r
                // Too close together: keep the older one, so that short hops add up.
                guard km >= minPairKm else { continue }
                if drop >= minDropKm { drops.append((km, drop)) }
            }
            from = e
        }
        let used = drops.suffix(lastN)
        let shown = used.reduce(0) { $0 + $1.shown }
        let ratio = used.isEmpty || shown <= 0 ? 1
            : min(max(used.reduce(0) { $0 + $1.km } / shown, ratioRange.lowerBound), ratioRange.upperBound)
        // The consumption.
        var samples: [Double] = []
        /// Solo km at the last full tank, while everything since is known (a partial or a gap ends it).
        var full: Double?
        for e in log {
            if e.isUnseen || e.kind == .partial { full = nil }
            if e.kind == .full { full = e.soloKm }
            let f = e.loadFactor ?? 1
            if let avg = e.shownKmPerL, avg > 0 {
                samples.append(avg * ratio / f)
            } else if let r = e.shownRangeKm, r > 0, let full, tankL > 0 {
                samples.append((r * ratio / f + max(0, e.soloKm - full)) / tankL)
            }
        }
        let last = samples.suffix(lastN).filter(\.isFinite)
        var kmPerL: Double?
        if !last.isEmpty, seedKmPerL.isFinite, seedKmPerL > 0 {
            let mean = last.reduce(0, +) / Double(last.count)
            kmPerL = min(max(mean, kmPerLBand.lowerBound * seedKmPerL), kmPerLBand.upperBound * seedKmPerL)
        }
        return DashCalibration(ratio: ratio, pairs: used.count, kmPerL: kmPerL, readings: kmPerL == nil ? 0 : last.count)
    }
}
