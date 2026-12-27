// SPDX-License-Identifier: AGPL-3.0-or-later
// Fuel MVP: the range ESTIMATE. The dash link carries no fuel data known so far, so the range is the bike's fuel
// profile and the km the app measured since the last refuel the rider logged (a live `BikeFuelReading`, once a
// dash is known to send one, replaces steps 2–4 with fuel = percent × T) — always shown with «~»,
// rounded down, counted to the reserve (never to empty), and with the standing hint that the bike's own
// fuel gauge has the final word.
//
// Maths (T = tank L, k = effective km/L, r = reserve %/100, odo = the app's km counter):
// 1. no profile → unknown(noProfile); no anchor entry (full, partial with a level, level, a reading) → unknown(noRefuel);
// 2. A = the newest anchor: fuel = T (full), level × T (the reserve level: r × T) or what the bike's own range
//    says (DashCalibration.swift: shown ÷ its average, else shown × ratio ÷ k; ≤ T); prev = A.odometerKm;
// 3. each partial after A: no litres → unknown(partialWithoutAmount); else
//    fuel = min(T, max(0, fuel − (E.odometerKm − prev) / k) + E.litres), prev = E.odometerKm;
// 4. kmSinceLast = max(0, odo − prev); kmToEmpty = fuel × k − kmSinceLast;
//    kmToReserve = (fuel − r × T) × k − kmSinceLast; nominalFull = T × k;
//    `kmToRefuel` is the same with the rider's refuel point (half a tank by default) instead of r;
// 5. first match: kmToEmpty < −10 % of nominalFull → checkRefuel (for a full anchor exactly "km since the
//    last full > full nominal range × 1.1"; never auto-reset); kmToReserve ≤ 0 → reserve; ≤ 80 km → low;
//    else ok;
// 6. aged: the newest entry is > 30 days old → old(days); an open blind spell ≥ 2 min or a closed noGps mark
//    after A → noGps; a gap mark after A → gap.
// Comparisons are plain IEEE on the raw values (no epsilon).
//
// With a passenger or luggage (LoadProfile.swift): k is the km/L of riding alone, the km of steps 3 and 4 are
// solo-equivalent (`soloKm`), and every range is multiplied by the factor of the load the bike goes with NOW.

import Foundation

/// A fuel level the bike reported itself (dash telemetry, `BikeTelemetry`). Live for `RangeEstimator.bikeFreshMs`.
public struct BikeFuelReading: Sendable, Equatable {
    /// 0…100 % of the tank.
    public var percent: Double
    public var atMs: Int64

    public init(percent: Double, atMs: Int64) {
        self.percent = percent
        self.atMs = atMs
    }
}

/// The last level the bike reported, once it stopped reporting: the estimate goes on from there with the km ridden
/// since, until a newer refuel or level is logged.
public struct BikeLevelAnchor: Sendable, Equatable, Codable {
    public var percent: Double
    public var atMs: Int64
    /// The app's counter at that moment.
    public var odometerKm: Double
    public var extraKm: Double

    public init(percent: Double, atMs: Int64, odometerKm: Double, extraKm: Double) {
        self.percent = percent
        self.atMs = atMs
        self.odometerKm = odometerKm
        self.extraKm = extraKm
    }

    var isValid: Bool { percent.isFinite && (0 ... 100).contains(percent) && odometerKm.isFinite && extraKm.isFinite }
}

public enum FuelUnknownReason: String, Sendable, Equatable { case noProfile, noRefuel, partialWithoutAmount }

public enum FuelAgedReason: Sendable, Equatable {
    /// The newest entry is more than 30 days old.
    case old(days: Int)
    /// The app could not measure: approximate / denied location, or no usable fix.
    case noGps
    /// The bike moved while the app did not see it.
    case gap
}

public enum FuelKmPerLSource: Sendable, Equatable {
    case seed, learned(intervals: Int), learnedCapped
    /// From what the bike's dash shows (no full-to-full refuels yet).
    case dash(readings: Int)
}

/// What the level comes from («de dónde sale»).
public enum FuelLevelSource: Sendable, Equatable { case refuel, gauge, dashRange, bikeLink }

public enum FuelRangeState: Sendable, Equatable {
    case unknown(FuelUnknownReason)
    /// > lowThresholdKm to the reserve.
    case ok(kmToReserve: Double)
    /// 0 < km ≤ lowThresholdKm.
    case low(kmToReserve: Double)
    /// ≤ 0 km to the reserve (but not past the check cap).
    case reserve
    /// Far past the tank's nominal range: «¿Cargaste gasolina? Toca para actualizar».
    case checkRefuel(kmSinceAnchor: Double)
}

public struct FuelEstimate: Sendable, Equatable {
    public var state: FuelRangeState
    /// Only set when the state is ok / low / reserve / checkRefuel.
    public var aged: FuelAgedReason?
    /// Effective km/L with the load the bike goes with now.
    public var kmPerL: Double?
    public var kmPerLSource: FuelKmPerLSource?
    /// What the load leaves of the range (`LoadRule.factor`); 1 = alone.
    public var loadFactor = 1.0
    /// tank × (1 − r) × kmPerL.
    public var fullRangeToReserveKm: Double?
    public var kmSinceLastEntry: Double?
    public var kmSinceAnchor: Double?
    /// The newest entry.
    public var lastRefuelAtMs: Int64?
    public var anchorAtMs: Int64?
    /// The level came from the bike itself (percent of the tank); nil = estimated from the refuel log.
    public var bikePercent: Double?
    /// The rider's habit (`FuelProfile.refuelAt`) and the kilometres until the tank stands there; 0 = already under
    /// it. nil when the state has no kilometres.
    public var refuelAt: RefuelPoint = .reserve
    public var kmToRefuel: Double?
    /// Kilometres of a full tank down to that point: the next leg after a refuel.
    public var fullRangeToRefuelKm: Double?
    /// How full the tank is, 0…1.
    public var tankFraction: Double?
    public var levelSource: FuelLevelSource = .refuel

    public init(state: FuelRangeState, aged: FuelAgedReason? = nil, kmPerL: Double? = nil,
                kmPerLSource: FuelKmPerLSource? = nil, fullRangeToReserveKm: Double? = nil, kmSinceLastEntry: Double? = nil,
                kmSinceAnchor: Double? = nil, lastRefuelAtMs: Int64? = nil, anchorAtMs: Int64? = nil,
                bikePercent: Double? = nil) {
        self.bikePercent = bikePercent
        self.state = state
        self.aged = aged
        self.kmPerL = kmPerL
        self.kmPerLSource = kmPerLSource
        self.fullRangeToReserveKm = fullRangeToReserveKm
        self.kmSinceLastEntry = kmSinceLastEntry
        self.kmSinceAnchor = kmSinceAnchor
        self.lastRefuelAtMs = lastRefuelAtMs
        self.anchorAtMs = anchorAtMs
    }

    /// ok / low / reserve, and not aged: the only estimates that may alert or say «Llegas».
    public var isTrustworthy: Bool {
        guard aged == nil else { return false }
        switch state {
        case .ok, .low, .reserve: return true
        case .unknown, .checkRefuel: return false
        }
    }

    /// km to the reserve, ≥ 0 (0 for reserve / checkRefuel); nil when unknown.
    public var kmToReserve: Double? {
        switch state {
        case .unknown: return nil
        case let .ok(km), let .low(km): return max(0, km)
        case .reserve, .checkRefuel: return 0
        }
    }

    /// Under the rider's refuel point, with the reserve still ahead.
    public var isBelowRefuelPoint: Bool {
        guard refuelAt != .reserve, let km = kmToRefuel, km <= 0 else { return false }
        switch state {
        case .ok, .low: return true
        default: return false
        }
    }

    public static func unknown(_ r: FuelUnknownReason) -> FuelEstimate { FuelEstimate(state: .unknown(r)) }
}

public enum RangeEstimator {
    /// «Autonomía baja» at or below this many km to the reserve.
    public static let lowThresholdKm = 80.0
    public static let checkRefuelFactor = 1.1
    public static let agedAfterDays = 30
    public static let msPerDay: Int64 = 86_400_000
    /// A bike reading older than this is not live any more (the link dropped, or the dash stopped sending).
    public static let bikeFreshMs: Int64 = 120_000

    /// A live bike reading: within `bikeFreshMs`, not from the future (5 s of clock slack), 0…100 %.
    public static func isLive(_ bike: BikeFuelReading?, nowMs: Int64) -> Bool {
        guard let bike, bike.percent.isFinite, (0...100).contains(bike.percent) else { return false }
        return nowMs - bike.atMs <= bikeFreshMs && bike.atMs - nowMs <= 5_000
    }

    /// Riding alone: the learned km/L when it exists and is preferred (capped at seed × 1.15 while only one
    /// interval exists), else what the bike's dash taught, else the seed. `seedFactor`: what the rider's weight does to the seed.
    public static func effectiveKmPerL(profile: FuelProfile, stats: FuelStats,
                                       seedFactor: Double = 1) -> (Double, FuelKmPerLSource) {
        let seed = profile.seedKmPerL * seedFactor
        guard profile.preferLearned, let learned = stats.learnedKmPerL, stats.learnedIntervalCount >= 1 else {
            if profile.preferLearned, let k = stats.dash.kmPerL { return (k, .dash(readings: stats.dash.readings)) }
            return (seed, .seed)
        }
        if stats.learnedIntervalCount == 1 {
            let cap = seed * FuelStats.singleIntervalCapFactor
            return learned > cap ? (cap, .learnedCapped) : (learned, .learned(intervals: 1))
        }
        return (learned, .learned(intervals: stats.learnedIntervalCount))
    }

    public static func estimate(profile: FuelProfile?, log: [RefuelEntry], odometer: FuelOdometerState,
                                stats: FuelStats, nowMs: Int64, bike: BikeFuelReading? = nil,
                                bikeAnchor: BikeLevelAnchor? = nil, loadFactor: Double = 1,
                                seedFactor: Double = 1) -> FuelEstimate {
        guard let profile else { return .unknown(.noProfile) }
        if let bike, isLive(bike, nowMs: nowMs) {
            return fromBike(bike, profile: profile, log: log, odometer: odometer, stats: stats, load: loadFactor,
                            seedFactor: seedFactor)
        }
        let ai = log.lastIndex(where: \.isAnchor)
        // The bike's own last level, when nothing newer fixes the level.
        let own = bikeAnchor.flatMap { b in b.isValid && b.atMs > (ai.map { log[$0].atMs } ?? .min) ? b : nil }
        guard ai != nil || own != nil else { return .unknown(.noRefuel) }
        let anchorAtMs = own?.atMs ?? log[ai!].atMs
        let t = profile.tankL
        let (k, source) = effectiveKmPerL(profile: profile, stats: stats, seedFactor: seedFactor)
        let f = loadFactor
        guard t.isFinite, t > 0, k.isFinite, k > 0, f.isFinite, f > 0 else { return .unknown(.noProfile) }
        let r = Double(profile.reservePct) / 100
        let anchorKm = own?.odometerKm ?? log[ai!].odometerKm
        var fuel = own.map { $0.percent / 100 * t }
            ?? anchorLitres(log[ai!], tankL: t, kmPerL: k, ratio: stats.dash.ratio, reservePct: profile.reservePct)
        var prev = own.map { $0.odometerKm + max(0, $0.extraKm) } ?? log[ai!].soloKm
        var last = anchorKm
        let after = own.map { b in log.filter { $0.atMs > b.atMs } } ?? Array(log[(ai! + 1)...])
        for e in after {
            guard let litres = e.litres else {
                var u = FuelEstimate.unknown(.partialWithoutAmount)
                u.lastRefuelAtMs = log.last?.atMs
                u.anchorAtMs = anchorAtMs
                return u
            }
            fuel = min(t, max(0, fuel - (e.soloKm - prev) / k) + litres)
            prev = e.soloKm
            last = e.odometerKm
        }
        let odo = odometer.totalKm
        let kmSinceLast = max(0, odo - last)
        let usedKm = max(0, odometer.soloKm - prev)
        let kmSinceAnchor = max(0, odo - anchorKm)
        let kmToEmpty = (fuel * k - usedKm) * f
        let kmToReserve = ((fuel - r * t) * k - usedKm) * f
        let a = profile.refuelAt.fraction(reservePct: profile.reservePct)
        let nominalFull = t * k * f
        let state: FuelRangeState
        if kmToEmpty < -(checkRefuelFactor - 1) * nominalFull {
            state = .checkRefuel(kmSinceAnchor: kmSinceAnchor)
        } else if kmToReserve <= 0 {
            state = .reserve
        } else if kmToReserve <= lowThresholdKm {
            state = .low(kmToReserve: kmToReserve)
        } else {
            state = .ok(kmToReserve: kmToReserve)
        }
        let newestMs = max(anchorAtMs, log.last?.atMs ?? .min)
        var e = FuelEstimate(state: state, aged: aged(newestMs: newestMs, anchorMs: anchorAtMs, odometer: odometer, nowMs: nowMs),
                             kmPerL: k * f, kmPerLSource: source, fullRangeToReserveKm: t * (1 - r) * k * f,
                             kmSinceLastEntry: kmSinceLast, kmSinceAnchor: kmSinceAnchor, lastRefuelAtMs: log.last?.atMs,
                             anchorAtMs: anchorAtMs)
        e.loadFactor = f
        e.refuelAt = profile.refuelAt
        e.kmToRefuel = max(0, ((fuel - a * t) * k - usedKm) * f)
        e.fullRangeToRefuelKm = t * (1 - a) * k * f
        e.tankFraction = min(1, max(0, (fuel - usedKm / k) / t))
        switch own != nil ? nil : log[ai!].kind {
        case .full: e.levelSource = .refuel
        case .partial, .level: e.levelSource = .gauge
        case .reading: e.levelSource = .dashRange
        case nil: e.levelSource = .bikeLink
        }
        return e
    }

    /// Litres in the tank at an anchor entry.
    static func anchorLitres(_ e: RefuelEntry, tankL t: Double, kmPerL k: Double, ratio: Double, reservePct: Int) -> Double {
        switch e.kind {
        case .full: return t
        case .partial, .level: return (e.levelAfter?.fraction(reservePct: reservePct) ?? 1) * t
        case .reading:
            guard let shown = e.shownRangeKm, shown.isFinite else { return 0 }
            // With the average the bike divided by, its range is litres again; without it, it is kilometres.
            if let avg = e.shownKmPerL, avg > 0 { return min(t, shown / avg) }
            return min(t, shown * ratio / ((e.loadFactor ?? 1) * k))
        }
    }

    /// Kilometres of a full tank down to the reserve; nil without a usable profile. It needs no refuel logged.
    public static func fullRangeKm(profile: FuelProfile, stats: FuelStats, loadFactor: Double = 1,
                                   seedFactor: Double = 1) -> Double? {
        let k = effectiveKmPerL(profile: profile, stats: stats, seedFactor: seedFactor).0
        let km = profile.tankL * (1 - Double(profile.reservePct) / 100) * k * loadFactor
        return km.isFinite && km > 0 ? km : nil
    }

    /// The bike's own level replaces the log's arithmetic: fuel = percent × T, nothing ridden since. Never aged
    /// and never «¿Cargaste?» (the bike knows); the km/L is still the profile's or the learned one.
    private static func fromBike(_ bike: BikeFuelReading, profile: FuelProfile, log: [RefuelEntry],
                                 odometer: FuelOdometerState, stats: FuelStats, load f: Double,
                                 seedFactor: Double) -> FuelEstimate {
        let t = profile.tankL
        let (k, source) = effectiveKmPerL(profile: profile, stats: stats, seedFactor: seedFactor)
        guard t.isFinite, t > 0, k.isFinite, k > 0, f.isFinite, f > 0 else { return .unknown(.noProfile) }
        let r = Double(profile.reservePct) / 100
        let kmToReserve = (bike.percent / 100 - r) * t * k * f
        let state: FuelRangeState = kmToReserve <= 0 ? .reserve
            : kmToReserve <= lowThresholdKm ? .low(kmToReserve: kmToReserve) : .ok(kmToReserve: kmToReserve)
        let anchor = log.last(where: \.isAnchor)
        var e = FuelEstimate(state: state, kmPerL: k * f, kmPerLSource: source, fullRangeToReserveKm: t * (1 - r) * k * f,
                             kmSinceLastEntry: log.last.map { max(0, odometer.totalKm - $0.odometerKm) },
                             kmSinceAnchor: anchor.map { max(0, odometer.totalKm - $0.odometerKm) },
                             lastRefuelAtMs: log.last?.atMs, anchorAtMs: anchor?.atMs, bikePercent: bike.percent)
        e.loadFactor = f
        let a = profile.refuelAt.fraction(reservePct: profile.reservePct)
        e.refuelAt = profile.refuelAt
        e.kmToRefuel = max(0, (bike.percent / 100 - a) * t * k * f)
        e.fullRangeToRefuelKm = t * (1 - a) * k * f
        e.tankFraction = bike.percent / 100
        e.levelSource = .bikeLink
        return e
    }

    private static func aged(newestMs: Int64, anchorMs: Int64, odometer: FuelOdometerState,
                             nowMs: Int64) -> FuelAgedReason? {
        let age = nowMs - newestMs
        if age > Int64(agedAfterDays) * msPerDay { return .old(days: Int(age / msPerDay)) }
        if let open = odometer.openBlindSinceMs, nowMs - open >= FuelOdometer.blindAfterMs { return .noGps }
        if let mark = odometer.lastNoGpsAtMs, mark > anchorMs { return .noGps }
        if let mark = odometer.lastGapAtMs, mark > anchorMs { return .gap }
        return nil
    }
}
