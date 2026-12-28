// SPDX-License-Identifier: AGPL-3.0-or-later
// What Home shows (docs/spec/app-features.md §16): one moment at a time, with one amber action. Pure rules, so the
// whole table is tested on Linux; HomeModel feeds them.

import Foundation
import OpenCfMotoCore

/// The one situation Home is about right now.
public enum HomeMoment: String, Sendable, Equatable, CaseIterable {
    /// No bike paired yet.
    case firstTime
    /// Nothing linked and nowhere to go yet.
    case ready
    /// One of «Mis rutas» leaves today (docs/spec/rutas.md): its trip at a glance, linked or not.
    case today
    /// A place is picked: what the road there is like, before setting off.
    case destination
    /// Joining the bike's Wi-Fi or looking for its dash.
    case joining
    /// It could not get to the dash.
    case failed
    /// The dash was reached and is away now (the bike is off), with no trip.
    case waiting
    /// The map is on the dash, no route.
    case linked
    /// The iPhone's screen is on the dash.
    case mirroring
    /// The map is on the dash, on the way to a place.
    case riding
    /// The bike is off at a stop and the trip waits.
    case paused
    /// Guiding on the phone only: the dash is not linked.
    case guided
    /// The trip just ended.
    case arrived

    /// Everything the moment depends on.
    public struct Input: Sendable, Equatable {
        public var hasBike = true
        public var phase: ConnectionPhase = .idle
        /// This session already reached the dash once.
        public var reachedDash = false
        public var isMirror = false
        public var isNavigating = false
        public var hasPreview = false
        public var isPaused = false
        public var hasSummary = false
        /// A plan of today, not put away.
        public var hasToday = false
        public init() {}
    }

    public static func resolve(_ i: Input) -> HomeMoment {
        if i.hasPreview { return .destination }
        if i.isNavigating {
            if i.isPaused { return .paused }
            if i.phase.isLive { return i.isMirror ? .mirroring : .riding }
            // The first connection of a trip shows its steps; a link that drops on the way does not hide the trip.
            if !i.reachedDash {
                if i.phase.isBusy { return .joining }
                if i.phase == .error { return .failed }
            }
            return .guided
        }
        if i.hasSummary, i.reachedDash || !(i.phase.isBusy || i.phase == .error) { return .arrived }
        if i.phase.isLive { return i.isMirror ? .mirroring : i.hasToday ? .today : .linked }
        if i.phase.isBusy { return i.reachedDash ? .waiting : .joining }
        if i.phase == .error { return .failed }
        guard i.hasBike else { return .firstTime }
        return i.hasToday ? .today : .ready
    }
}

/// The way to the dash, bottom to top.
public enum HomeLinkStep: Int, Sendable, Equatable, CaseIterable {
    case wifi, dash, map
}

public enum HomeStepState: String, Sendable, Equatable {
    case done, now, next, failed
}

public enum HomeLinkSteps {
    /// - Parameters:
    ///   - failedPhase: the phase that ended in `.error` (`ConnectionModel.failedPhase`).
    ///   - dashFound: the dash introduced itself in this session.
    public static func state(_ step: HomeLinkStep, phase: ConnectionPhase, failedPhase: ConnectionPhase?,
                             dashFound: Bool) -> HomeStepState {
        let at: HomeLinkStep
        let failed = phase == .error
        switch failed ? (failedPhase ?? .linking) : phase {
        case .idle, .stopped: return .next
        case .joiningWifi: at = .wifi
        case .linking, .reconnecting, .waitingForBike, .error: at = dashFound ? .map : .dash
        case .streaming, .mirroring:
            if !failed { return .done }
            at = .map
        }
        if step.rawValue < at.rawValue { return .done }
        if step.rawValue > at.rawValue { return .next }
        return failed ? .failed : .now
    }
}

/// A place worth one tap.
public struct HomePlace: Sendable, Equatable, Identifiable {
    public enum Kind: Sendable, Equatable {
        case home, favorite, recent
        /// A nearby search (an index of `PlaceSearch.poiChips`), when there are few saved places.
        case nearby(chip: Int)
    }
    public var kind: Kind
    /// nil for a nearby search.
    public var place: Place?
    /// Straight there, as the crow flies (nil: no position yet).
    public var distanceM: Double?
    /// The fuel left reaches it without the reserve; true while the range is fine or unknown.
    public var isReachable: Bool

    public init(kind: Kind, place: Place? = nil, distanceM: Double? = nil, isReachable: Bool = true) {
        self.kind = kind; self.place = place; self.distanceM = distanceM; self.isReachable = isReachable
    }

    public var id: String {
        if case let .nearby(chip) = kind { return "nearby-\(chip)" }
        return place.map { "\($0.lat),\($0.lon)" } ?? "none"
    }
}

/// The sky over the rider now, and when it changes.
public struct HomeWeather: Sendable, Equatable {
    public enum Outlook: Sendable, Equatable {
        /// Dry (or wet) until that time.
        case dryUntil(TimeInterval), wetUntil(TimeInterval)
        /// No change in the hours ahead.
        case dry, wet
    }
    public var tempC: Double
    /// WMO weather code.
    public var code: Int
    public var outlook: Outlook

    public init(tempC: Double, code: Int, outlook: Outlook) {
        self.tempC = tempC; self.code = code; self.outlook = outlook
    }

    /// Hours looked ahead for a change.
    static let horizonHours = 12

    /// From one point's hourly forecast (nil: no hour covers `now`).
    public static func read(_ hours: [RouteSkyHour], now: TimeInterval) -> HomeWeather? {
        let sorted = hours.sorted { $0.time < $1.time }
        guard let i = sorted.lastIndex(where: { $0.time <= now }), now - sorted[i].time < 3600 else { return nil }
        let here = sorted[i]
        let wet = RouteSkyReader.isWet(here)
        let change = sorted[(i + 1)...].prefix(horizonHours).first { RouteSkyReader.isWet($0) != wet }
        let outlook: Outlook
        if let change { outlook = wet ? .wetUntil(change.time) : .dryUntil(change.time) } else { outlook = wet ? .wet : .dry }
        return HomeWeather(tempC: here.tempC, code: here.code, outlook: outlook)
    }
}

/// The picked place itself: how high it is and the sky there when the rider arrives.
public struct HomeArrival: Sendable, Equatable {
    public var elevationM: Double?
    public var weather: HomeWeather?

    /// - Parameter at: when the rider gets there.
    static func read(_ sky: RouteSky, at: TimeInterval) -> HomeArrival {
        HomeArrival(elevationM: sky.elevation.max { $0.alongM < $1.alongM }?.elevationM,
                    weather: sky.weather.max { $0.alongM < $1.alongM }.flatMap { HomeWeather.read($0.hours, now: at) })
    }
}

/// How far the fuel reaches without the reserve: a circle around the rider, on purpose approximate (roads bend, so
/// the range is divided by a usual road-to-straight-line ratio).
public struct HomeFuelReach: Sendable, Equatable {
    public var center: GeoPoint
    public var radiusM: Double

    static let roadFactor = 1.3

    public init(center: GeoPoint, radiusM: Double) { self.center = center; self.radiusM = radiusM }

    public func reaches(_ p: GeoPoint) -> Bool { GeoMath.haversineM(center, p) <= radiusM }
}

/// One line of what to know before setting off, or ahead on the way.
public enum HomeNotice: Sendable, Equatable, Identifiable {
    /// Altitude and weather of the road are on their way.
    case loadingSky
    /// They could not be fetched.
    case noSky
    case rain(RouteSkyRain)
    case cold(RouteSkySpot)
    /// No rain and no cold worth a word: the temperatures to expect.
    case clear(minC: Double, maxC: Double)
    /// Enough fuel, with this much to spare at the end.
    case fuelOK(marginKm: Double)
    /// It arrives, close to the reserve.
    case fuelTight
    /// A stop to refuel, this far along (nil: no station found or searched yet).
    case fuelStop(inM: Double?, searching: Bool)

    public var id: String {
        switch self {
        case .loadingSky, .noSky, .clear: return "sky"
        case .rain: return "rain"
        case .cold: return "cold"
        case .fuelOK, .fuelTight, .fuelStop: return "fuel"
        }
    }

    /// What the sky of the road says, most pressing first (nil insights: nothing yet).
    static func sky(_ i: RouteSkyInsights?, loading: Bool, failed: Bool) -> [HomeNotice] {
        guard let i, i.hasWeather else { return loading ? [.loadingSky] : failed ? [.noSky] : [] }
        var out: [HomeNotice] = []
        if let rain = i.rain { out.append(.rain(rain)) }
        if let cold = i.coldAhead { out.append(.cold(cold)) }
        if out.isEmpty, let lo = i.coldest?.tempC ?? i.tempNowC, let hi = i.warmest?.tempC ?? i.tempNowC {
            out.append(.clear(minC: min(lo, hi), maxC: max(lo, hi)))
        }
        return out
    }

    static func fuel(_ plan: RefuelPlan, searching: Bool) -> HomeNotice? {
        switch plan {
        case .unknown: return nil
        case let .notNeeded(margin): return .fuelOK(marginKm: margin)
        case let .needed(need):
            if need.tight, need.pick == nil { return .fuelTight }
            return .fuelStop(inM: need.pick.map { max(0, $0.station.alongM - need.progressM) }, searching: searching)
        }
    }
}

/// One way to the picked place.
public struct HomeRouteOption: Sendable, Equatable, Identifiable {
    public enum Kind: Sendable, Equatable {
        /// A route the rider can choose («Rápida», «Divertida»…), already in the rider's language.
        case route(String)
        /// Riding somewhere else: through the place, or to it instead.
        case asStop, asDestination
    }
    public var id: Int
    public var kind: Kind
    public var durationSec: Double
    public var distanceM: Double
    public var isSelected: Bool
}

/// The trip that just ended.
public struct HomeTripSummary: Sendable, Equatable {
    public var place: Place
    public var arrivedAt: Date
    public var distanceM: Double
    /// Riding time: the stops with the bike off do not count.
    public var movingSec: TimeInterval
    public var stops: Int
    public var highestM: Double?
    public var coldestC: Double?
    /// The trip log was recording it.
    public var isRecorded: Bool
    /// The road ridden, thinned out, for the map.
    public var track: [GeoPoint]
}
