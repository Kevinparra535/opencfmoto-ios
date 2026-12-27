// SPDX-License-Identifier: AGPL-3.0-or-later
// «Cómo vas»: a passenger and luggage take range away.
//
// - The figures are Road Trip's own rule: a 65 kg passenger 8 % (each kilo its share), luggage 7 %, multiplied
//   (both: 14 %). An estimate, said as one («24 km menos»), corrected with the rider's own refuels.
// - The consumption the app learns is always the one of riding ALONE. The km ridden loaded count for more
//   (`FuelOdometerState.extraKm`: km ÷ factor), so a tank ridden half with a passenger teaches the same as one
//   ridden alone, and the range follows at once when the load changes in the middle of a tank.
// - The rider's own weight only moves the starting figure: once there are refuels they were made with it.
//
// Weights are personal: kept on the phone, never logged, never exported with the settings.

import Foundation

/// Who and what is on the bike besides the rider.
public struct RideLoad: Sendable, Equatable, Hashable, Codable {
    public var passenger: Bool
    public var luggage: Bool

    public init(passenger: Bool = false, luggage: Bool = false) {
        self.passenger = passenger
        self.luggage = luggage
    }

    public static let solo = RideLoad()
    /// Solo, with a passenger, with luggage, with both: the four rows of the Garage.
    public static let all = [solo, RideLoad(passenger: true), RideLoad(luggage: true), RideLoad(passenger: true, luggage: true)]

    private enum Key: String, CodingKey { case passenger, luggage }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Key.self)
        self.init(passenger: try c.decodeIfPresent(Bool.self, forKey: .passenger) ?? false,
                  luggage: try c.decodeIfPresent(Bool.self, forKey: .luggage) ?? false)
    }
}

/// The rider with their gear, and the passenger they usually take.
public struct RiderWeights: Sendable, Equatable, Codable {
    public static let riderRange = 40 ... 180
    public static let passengerRange = 15 ... 160
    public static let usual = RiderWeights()

    public private(set) var riderKg: Int
    public private(set) var passengerKg: Int

    public init(riderKg: Int = 78, passengerKg: Int = 65) {
        self.riderKg = min(max(riderKg, Self.riderRange.lowerBound), Self.riderRange.upperBound)
        self.passengerKg = min(max(passengerKg, Self.passengerRange.lowerBound), Self.passengerRange.upperBound)
    }

    private enum Key: String, CodingKey { case riderKg, passengerKg }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Key.self)
        self.init(riderKg: try c.decodeIfPresent(Int.self, forKey: .riderKg) ?? 78,
                  passengerKg: try c.decodeIfPresent(Int.self, forKey: .passengerKg) ?? 65)
    }
}

public enum LoadRule {
    /// Range lost per kilo carried: 8 % for a 65 kg passenger.
    public static let perKg = 0.08 / 65
    /// Two side cases or a top bag.
    public static let luggageFactor = 0.93
    public static let factorRange = 0.55 ... 1.1

    /// What is left of the range with this load (1 = riding alone).
    public static func factor(_ load: RideLoad, weights: RiderWeights = .usual) -> Double {
        var f = 1.0
        if load.passenger { f *= 1 - perKg * Double(weights.passengerKg) }
        if load.luggage { f *= luggageFactor }
        return clamp(f)
    }

    /// What the rider's own weight does to a starting figure (the catalogue's, measured with a ~78 kg rider).
    public static func seedFactor(_ weights: RiderWeights) -> Double {
        clamp(1 - perKg * Double(weights.riderKg - RiderWeights.usual.riderKg))
    }

    /// The kilometres riding alone would have to add for the same fuel.
    public static func extraKm(_ km: Double, factor: Double) -> Double {
        guard km.isFinite, km > 0, factor.isFinite, factor > 0 else { return 0 }
        return km * (1 / clamp(factor) - 1)
    }

    private static func clamp(_ f: Double) -> Double { min(max(f, factorRange.lowerBound), factorRange.upperBound) }
}
