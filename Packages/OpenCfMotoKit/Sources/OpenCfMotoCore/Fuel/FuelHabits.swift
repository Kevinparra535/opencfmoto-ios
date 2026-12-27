// SPDX-License-Identifier: AGPL-3.0-or-later
// How the rider looks after the tank: when to refuel and with what.
//
// - `RefuelPoint`: the share of the tank the rider does not want to go below. Half by default: the usual advice for
//   a fuel-injected bike (the pump sits in the petrol and is cooled by it; the owner's manual of the 450MT warns that
//   running short of fuel can damage it). It is a habit, not a limit: the range is still counted to the reserve, and
//   what is planned before this point is advice («carga antes de medio tanque»), what is planned before the reserve
//   is a need.
// - `FuelGrade`: «extra» (premium) or «corriente» (regular). Stations known to have no premium are left for last.

import Foundation

public enum RefuelPoint: String, Sendable, Codable, CaseIterable {
    case half, quarter
    /// Only what the range counts to: no advice before it.
    case reserve

    /// The share of the tank to refuel at, never under the reserve.
    public func fraction(reservePct: Int) -> Double {
        let r = Double(reservePct) / 100
        switch self {
        case .half: return max(0.5, r)
        case .quarter: return max(0.25, r)
        case .reserve: return r
        }
    }
}

public enum FuelGrade: String, Sendable, Codable, CaseIterable { case premium, regular }

/// What the maker's manual says about the fuel, for the catalogue rows where it was found.
public struct FuelManualFacts: Sendable, Equatable, Hashable {
    /// Recommended (or minimum) octane, RON.
    public var ron: Int
    /// Litres left when the low-fuel light comes on.
    public var reserveL: Double?
    /// https://… of the manual.
    public var source: String

    public init(ron: Int, reserveL: Double? = nil, source: String) {
        self.ron = ron
        self.reserveL = reserveL
        self.source = source
    }

    /// The grade to ask for. 95 RON is «extra» / premium wherever two grades are sold; 91–92 is regular in most of
    /// Latin America, except where regular is lower than that (Colombia: about 89 RON), so it stays with premium.
    public var grade: FuelGrade { ron >= 91 ? .premium : .regular }
}

/// Whether a station has premium petrol, from OpenStreetMap's `fuel:octane_*` tags: yes with one of 95 RON or more,
/// no when only lower ones are listed, nil when nothing is (most stations).
public enum StationGrade {
    public static let premiumRon = 95

    public static func hasPremium(octanes: [Int: Bool]) -> Bool? {
        if octanes.contains(where: { $0.key >= premiumRon && $0.value }) { return true }
        // «No 95» alone says nothing of 97 or 98.
        return octanes.contains { $0.key < premiumRon && $0.value } ? false : nil
    }
}

/// What the rider found at the stations they refuelled at (`fuel_stations_v1`): «había extra» or not. Positions of
/// stations, so it stays on the phone: never logged, never exported.
public struct StationMemory: Sendable, Equatable, Codable {
    public struct Note: Sendable, Equatable, Codable {
        public var premium: Bool
        public var atMs: Int64
        public init(premium: Bool, atMs: Int64) { self.premium = premium; self.atMs = atMs }
    }

    public static let maxNotes = 300
    /// Same station within this (OSM maps a few of them twice).
    public static let sameM = 80.0
    public private(set) var notes: [String: Note]

    public init(notes: [String: Note] = [:]) { self.notes = notes }

    public mutating func note(_ place: Place, premium: Bool, atMs: Int64) {
        if let old = key(near: place) { notes[old] = nil }
        notes[Self.key(place)] = Note(premium: premium, atMs: atMs)
        while notes.count > Self.maxNotes, let oldest = notes.min(by: { $0.value.atMs < $1.value.atMs })?.key { notes[oldest] = nil }
    }

    /// What the rider found wins over the map's tags.
    public func hasPremium(_ place: Place) -> Bool? {
        key(near: place).flatMap { notes[$0]?.premium } ?? place.hasPremium
    }

    /// The places with what is known of their petrol.
    public func annotate(_ places: [Place]) -> [Place] {
        guard !notes.isEmpty else { return places }
        return places.map { p in
            var p = p
            p.hasPremium = hasPremium(p)
            return p
        }
    }

    static func key(_ p: Place) -> String { String(format: "%.5f,%.5f", p.lat, p.lon) }

    private func key(near p: Place) -> String? {
        if notes[Self.key(p)] != nil { return Self.key(p) }
        return notes.keys.first { k in
            let c = k.split(separator: ",").compactMap { Double($0) }
            return c.count == 2 && GeoMath.approxMetres(c[0], c[1], p.lat, p.lon) < Self.sameM
        }
    }
}
