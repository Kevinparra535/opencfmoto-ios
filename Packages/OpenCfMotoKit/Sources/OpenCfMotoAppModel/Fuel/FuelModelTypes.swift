// SPDX-License-Identifier: AGPL-3.0-or-later
// Fuel MVP: the value types FuelModel publishes to the SwiftUI layer.

import Foundation
import OpenCfMotoCore

/// Everything the phone shows about one bike's fuel.
public struct FuelBikeState: Sendable, Equatable {
    public var bikeId: String
    public var profile: FuelProfile?
    /// The catalog row of `profile.catalogId` (nil: manual, or no longer listed).
    public var entry: FuelCatalogEntry?
    /// Oldest first.
    public var log: [RefuelEntry]
    public var stats: FuelStats
    public var estimate: FuelEstimate
    /// The app's km counter for this bike.
    public var odometerKm: Double
    public var isSetupDeferred: Bool
    /// How the rider almost always goes on this bike.
    public var usualLoad: RideLoad
    /// How they go now: the plan being ridden may say otherwise.
    public var load: RideLoad
    public var weights: RiderWeights

    public init(bikeId: String, profile: FuelProfile?, entry: FuelCatalogEntry?, log: [RefuelEntry], stats: FuelStats,
                estimate: FuelEstimate, odometerKm: Double, isSetupDeferred: Bool, usualLoad: RideLoad = .solo,
                load: RideLoad = .solo, weights: RiderWeights = .usual) {
        self.bikeId = bikeId
        self.profile = profile
        self.entry = entry
        self.log = log
        self.stats = stats
        self.estimate = estimate
        self.odometerKm = odometerKm
        self.isSetupDeferred = isSetupDeferred
        self.usualLoad = usualLoad
        self.load = load
        self.weights = weights
    }

    /// Kilometres of a full tank down to the reserve going with `load`; it needs no refuel logged.
    public func fullRangeKm(_ load: RideLoad) -> Double? {
        profile.flatMap {
            RangeEstimator.fullRangeKm(profile: $0, stats: stats, loadFactor: LoadRule.factor(load, weights: weights),
                                       seedFactor: LoadRule.seedFactor(weights))
        }
    }

    /// Kilometres of a full tank down to the rider's refuel point (half a tank by default): how far each leg goes.
    public func legKm(_ load: RideLoad) -> Double? {
        guard let p = profile, let full = fullRangeKm(load) else { return nil }
        let r = Double(p.reservePct) / 100
        return full * (1 - p.refuelAt.fraction(reservePct: p.reservePct)) / (1 - r)
    }

    /// What the load takes from a full tank, in km (0 = alone).
    public func lossKm(_ load: RideLoad) -> Double? {
        fullRangeKm(.solo).flatMap { solo in fullRangeKm(load).map { solo - $0 } }
    }

    /// The consumption the ranges start from, riding alone, and where it comes from.
    public var soloKmPerL: (value: Double, source: FuelKmPerLSource)? {
        profile.map {
            let (k, source) = RangeEstimator.effectiveKmPerL(profile: $0, stats: stats, seedFactor: LoadRule.seedFactor(weights))
            return (k, source)
        }
    }

    /// A profile or at least one refuel: the bike counts km («Combustible» set up).
    public var isSetUp: Bool { profile != nil || !log.isEmpty }
}

/// «¿Cuál es tu moto?» on Home (a non-modal card, never a sheet by itself).
public struct FuelSetupPrompt: Sendable, Equatable {
    public var bikeId: String
    public var bikeName: String
    public init(bikeId: String, bikeName: String) {
        self.bikeId = bikeId
        self.bikeName = bikeName
    }
}

/// The fuel sheet RootView presents (only after a rider tap: `FuelModel.present`).
public enum FuelSheet: Sendable, Equatable, Identifiable {
    case picker(bikeId: String, fromPrompt: Bool)
    case editProfile(bikeId: String)
    /// `late` = opened from «¿Cargaste gasolina?»: the «Cargaste hace rato» field starts expanded.
    case refuel(bikeId: String, late: Bool)
    /// «Corregir nivel».
    case level(bikeId: String)
    /// «Lo que marca la moto»: its range and its average.
    case reading(bikeId: String)

    public var id: String {
        switch self {
        case let .picker(b, prompt): return "picker-\(b)-\(prompt)"
        case let .editProfile(b): return "edit-\(b)"
        case let .refuel(b, late): return "refuel-\(b)-\(late)"
        case let .level(b): return "level-\(b)"
        case let .reading(b): return "reading-\(b)"
        }
    }

    public var bikeId: String {
        switch self {
        case let .picker(b, _), let .editProfile(b), let .refuel(b, _), let .level(b), let .reading(b): return b
        }
    }
}

/// «Carga registrada · Deshacer».
public struct FuelUndoOffer: Sendable, Equatable {
    public var bikeId: String
    public var entryId: String
    public init(bikeId: String, entryId: String) {
        self.bikeId = bikeId
        self.entryId = entryId
    }
}

public enum FuelLogOutcome: Sendable, Equatable {
    case logged(RefuelEntry), refusedWhileMoving, invalid(RefuelInput.Field), noSuchBike
}

public enum FuelSaveOutcome: Sendable, Equatable { case saved, refusedWhileMoving, incomplete, noSuchBike }

/// Another bike of the garage whose profile can be copied (a replaced dash is a new Garage bike).
public struct FuelCopySource: Sendable, Equatable, Identifiable {
    public var bikeId: String
    public var bikeName: String
    public var profile: FuelProfile
    public var id: String { bikeId }
    public init(bikeId: String, bikeName: String, profile: FuelProfile) {
        self.bikeId = bikeId
        self.bikeName = bikeName
        self.profile = profile
    }
}

/// The dash's low-range alert (RideModel turns it into the toast and the voice line).
public struct FuelDashAlert: Sendable, Equatable {
    public var level: FuelAlertLevel
    public var kmToReserve: Double
    /// The rider's refuel point, for `advised`.
    public var point: RefuelPoint
    public init(level: FuelAlertLevel, kmToReserve: Double, point: RefuelPoint = .half) {
        self.level = level
        self.kmToReserve = kmToReserve
        self.point = point
    }
}
