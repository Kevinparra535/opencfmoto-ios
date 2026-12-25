// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation

extension BikeBluetoothLab {
    /// Array offsets are valid only on the selected connection. Never send an imported
    /// summary (or a type tag) back to the radio as a request.
    public struct Path: Hashable, Sendable {
        public let service: Int
        public let entry: Int

        public init(service: Int, entry: Int) {
            self.service = service
            self.entry = entry
        }
    }

    public struct Channel: Codable, Sendable, Equatable {
        public enum Kind: String, Codable, Sendable {
            case batteryLevel, temperature, pressure, humidity, cyclingMeasurement, locationAndSpeed
            case shortCode, longCode, other

            // https://www.bluetooth.com/specifications/assigned-numbers/
            // A service/characteristic pair identifies the type, not a vehicle measurement.
            public init(service: String, characteristic: String) {
                let s = service.uppercased(), c = characteristic.uppercased()
                switch (s, c) {
                case ("180F", "2A19"): self = .batteryLevel
                case ("181A", "2A6E"): self = .temperature
                case ("181A", "2A6D"): self = .pressure
                case ("181A", "2A6F"): self = .humidity
                case ("1816", "2A5B"): self = .cyclingMeasurement
                case ("1819", "2A67"): self = .locationAndSpeed
                default:
                    // Limit unknown types to a private-length UUID or the common Fxxx
                    // range at BOTH levels. Never opt standard identity/location types in.
                    if Self.unclassified(s), Self.unclassified(c) {
                        self = c.count == 4 ? .shortCode : .longCode
                    } else {
                        self = .other
                    }
                }
            }

            private static func unclassified(_ value: String) -> Bool {
                if value.count == 4 { return value.first == "F" && value.allSatisfy(\.isHexDigit) }
                return UUID(uuidString: value) != nil && !value.hasSuffix("-0000-1000-8000-00805F9B34FB")
            }

            public var eligible: Bool {
                switch self {
                case .temperature, .pressure, .humidity, .cyclingMeasurement, .shortCode, .longCode: return true
                case .locationAndSpeed, .batteryLevel, .other: return false
                }
            }
        }

        /// Local aliases of GATT *types*, independent of the peripheral and its data.
        public let tag: UInt32
        public let kind: Kind
        public let readable: Bool
        public let notify: Bool
        public let indicate: Bool
        public internal(set) var activity: Activity?
        public var canNotify: Bool { notify || indicate }
        public var eligible: Bool { kind.eligible && (readable || canNotify) }

        public init(tag: UInt32, service: String, characteristic: String,
                    readable: Bool, notify: Bool, indicate: Bool) {
            self.tag = tag
            self.kind = Kind(service: service, characteristic: characteristic)
            self.readable = readable
            self.notify = notify
            self.indicate = indicate
        }
    }

    public struct Activity: Codable, Sendable, Equatable {
        public enum Subscription: String, Codable, Sendable {
            case none, pending, confirmed, failed, unconfirmed
        }
        public internal(set) var subscription = Subscription.none
        public internal(set) var reads = 0
        public internal(set) var updates = 0
        public internal(set) var changes = 0
        public internal(set) var errors = 0
        public internal(set) var issue: Diagnostic?
        public internal(set) var minBytes: Int?
        public internal(set) var maxBytes: Int?
        public internal(set) var capped = false
        /// Last sample of this live test vs the preceding in-memory reference only.
        public internal(set) var differsFromReference: Bool?
        public var samples: Int { reads + updates }
    }

    public struct Window: Codable, Sendable, Equatable {
        public let seconds: Int
        public let skipped: Int
        public let referenceCondition: Condition?
    }

    nonisolated public static let channelLimit = 16   // Per service, catalog only
    nonisolated public static let observationLimit = 8
    nonisolated public static let observationSeconds = 20
    nonisolated public static let sampleLimit = 256
    nonisolated public static let byteLimit = 512
}

/// Short, bounded sampling. Only the previous sample of each active channel lives here.
/// The adapter owns the BLE objects. The report contains just the resulting counters.
struct BikeBluetoothActivity {
    typealias Lab = BikeBluetoothLab
    typealias Path = Lab.Path
    enum Request: Equatable {
        case read(Path), subscribe(Path)
    }

    private(set) var profiles: [Lab.Profile]
    private(set) var skipped = 0
    private var paths: [Path] = []
    private var awaitingRead = Set<Path>()
    private var previous: [Path: Data] = [:]

    init(profiles: [Lab.Profile]) {
        self.profiles = profiles
        for (i, profile) in profiles.enumerated() where !profile.incomplete {
            for (j, channel) in (profile.channels ?? []).enumerated() where channel.eligible {
                guard paths.count < Lab.observationLimit else { skipped += 1; continue }
                paths.append(Path(service: i, entry: j))
                self.profiles[i].channels?[j].activity = Lab.Activity()
            }
        }
    }

    var hasChannels: Bool { !paths.isEmpty }
    var samples: Int { paths.reduce(0) { $0 + (channel($1).activity?.samples ?? 0) } }
    var changes: Int { paths.reduce(0) { $0 + (channel($1).activity?.changes ?? 0) } }

    // Only use after validating membership in the plan. Profiles never change shape.
    private func channel(_ path: Path) -> Lab.Channel { profiles[path.service].channels![path.entry] }

    private mutating func set(_ activity: Lab.Activity, at path: Path) {
        profiles[path.service].channels?[path.entry].activity = activity
    }

    /// Subscribe immediately, even for entries that also advertise read support.
    /// CoreBluetooth shares one callback for reads and updates. Keep those paths disjoint.
    mutating func poll() -> [Request] {
        var subscriptions: [Request] = [], reads: [Request] = []
        for path in paths {
            let entry = channel(path)
            guard var stats = entry.activity, stats.errors == 0, stats.subscription == .none,
                  !awaitingRead.contains(path) else { continue }
            if entry.canNotify {
                stats.subscription = .pending
                set(stats, at: path)
                subscriptions.append(.subscribe(path))
            } else if entry.readable && stats.reads < 4 {
                awaitingRead.insert(path)
                reads.append(.read(path))
            }
        }
        return subscriptions + reads
    }

    mutating func subscribed(_ path: Path, success: Bool, issue: Lab.Diagnostic? = nil) {
        guard paths.contains(path), var stats = channel(path).activity,
              stats.subscription == .pending || (stats.subscription == .confirmed && !success) else { return }
        stats.subscription = success ? .confirmed : .failed
        if !success {
            stats.errors += 1
            stats.issue = issue ?? .init(.subscribe, local: .unavailable)
        }
        set(stats, at: path)
    }

    mutating func receive(_ path: Path, data: Data?, issue: Lab.Diagnostic? = nil) {
        guard paths.contains(path) else { return }
        let entry = channel(path)
        guard var stats = entry.activity, !stats.capped else { return }
        let isRead = awaitingRead.remove(path) != nil
        guard isRead || stats.subscription == .confirmed else { return }
        defer { set(stats, at: path) }
        guard issue == nil, let data, (1...Lab.byteLimit).contains(data.count) else {
            // A malformed notification does not invalidate later valid updates.
            if stats.issue == nil {
                stats.errors += 1
                stats.issue = issue ?? .init(isRead ? .read : .update, local: .invalidValue)
            }
            return
        }
        if isRead { stats.reads += 1 } else { stats.updates += 1 }
        if let last = previous[path], last != data { stats.changes += 1 }
        previous[path] = data
        stats.minBytes = min(stats.minBytes ?? data.count, data.count)
        stats.maxBytes = max(stats.maxBytes ?? data.count, data.count)
        stats.capped = stats.samples >= Lab.sampleLimit
    }

    /// Drop ambiguous service or characteristic types. Two instances of a service can
    /// expose identical properties in either order. Neither offset identifies a type.
    private var uniqueSamples: [UInt64: Path] {
        let groups = Dictionary(grouping: profiles.compactMap(\.tag), by: { $0 })
        var result: [UInt64: Path] = [:]
        for path in paths {
            let service = profiles[path.service], item = channel(path)
            guard let tag = service.tag, groups[tag]?.count == 1,
                  service.channels?.filter({ $0.tag == item.tag }).count == 1,
                  let stats = item.activity, stats.errors == 0, stats.issue == nil, !stats.capped,
                  previous[path] != nil else { continue }
            result[(UInt64(tag) << 32) | UInt64(item.tag)] = path
        }
        return result
    }

    mutating func finish(reference: [UInt64: Data] = [:], interrupted: Bool = false) -> [UInt64: Data] {
        let unanswered: Lab.Diagnostic.Kind = interrupted ? .interrupted : .noResponse
        for path in paths {
            guard var stats = channel(path).activity else { continue }
            // The lack of a callback is not an error reported by CoreBluetooth.
            if awaitingRead.contains(path) { stats.issue = .init(.read, local: unanswered) }
            if stats.subscription == .pending {
                stats.subscription = .unconfirmed
                stats.issue = .init(.subscribe, local: unanswered)
            }
            set(stats, at: path)
        }
        awaitingRead.removeAll()
        defer { previous.removeAll() }
        guard !interrupted else { return [:] }
        var last: [UInt64: Data] = [:]
        for (key, path) in uniqueSamples {
            guard let data = previous[path] else { continue }
            last[key] = data
            if let other = reference[key] {
                profiles[path.service].channels?[path.entry].activity?.differsFromReference = data != other
            }
        }
        return last
    }
}
