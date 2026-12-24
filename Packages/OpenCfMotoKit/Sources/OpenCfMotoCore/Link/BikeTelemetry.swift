// SPDX-License-Identifier: AGPL-3.0-or-later
// Live readings from the dash, ONLY from fields a capture confirmed. A field is named exactly as the
// telemetry lab lists it (schema v3, `TelemetryFields.swift`), so turning a capture into a reading is one entry
// in `BikeSignalMap.confirmed`. Field notes so far (upstream `docs/RE-VEHICLE-TELEMETRY.md`): a 450NK without a
// T-Box sends no vehicle data at all; the CFDL16 / MotoPlay dashes are not proven either way. Until a capture
// confirms a field the map is empty and nothing reaches the fuel estimate.
import Foundation

public enum BikeSignal: String, Sendable, Codable, CaseIterable {
    /// The tank level, 0…100 %.
    case fuelPercent
    /// The ignition / ACC state: 0 off, anything else on.
    case ignition
}

public struct BikeSignalMap: Sendable, Equatable {
    public struct Entry: Sendable, Equatable {
        public let command: UInt32
        /// The lab's path, e.g. "data.oilLevel" or "vehicle.bars.[].n" (the first array item).
        public let path: String
        public let signal: BikeSignal
        /// reading = value × scale + offset (e.g. 6 bars → scale 100/6).
        public let scale: Double
        public let offset: Double

        public init(command: UInt32, path: String, signal: BikeSignal, scale: Double = 1, offset: Double = 0) {
            self.command = command
            self.path = path
            self.signal = signal
            self.scale = scale
            self.offset = offset
        }
    }

    public let entries: [Entry]
    private let commands: Set<UInt32>

    public init(entries: [Entry]) {
        self.entries = entries
        commands = Set(entries.map(\.command))
    }

    /// Fields confirmed by a capture on a real dash. Empty: none confirmed yet.
    public static let confirmed = BikeSignalMap(entries: [])

    public var isEmpty: Bool { entries.isEmpty }

    /// Cheap check before any decoding: does this command carry a confirmed field?
    public func covers(_ command: UInt32) -> Bool { commands.contains(command) }

    /// The confirmed readings in one inbound frame. A fuel level outside 0…100 % is dropped, not clamped.
    public func readings(command: UInt32, payload: Data) -> [(BikeSignal, Double)] {
        guard covers(command), !payload.isEmpty, payload.count <= LocalTelemetryLab.jsonLimit else { return [] }
        let decoder = JSONDecoder()
        decoder.userInfo[LocalTelemetryLab.Shapes.scopeKey] = false
        guard let leaves = (try? decoder.decode(LocalTelemetryLab.Shapes.self, from: payload))?.leaves else { return [] }
        return entries.compactMap { entry in
            guard entry.command == command,
                  let leaf = leaves.first(where: { $0.path == entry.path && $0.kind != .string }) else { return nil }
            let value = leaf.value * entry.scale + entry.offset
            switch entry.signal {
            case .fuelPercent:
                guard value.isFinite, (0...100).contains(value) else { return nil }
                return (.fuelPercent, value)
            case .ignition:
                return (.ignition, value != 0 ? 1 : 0)
            }
        }
    }
}
