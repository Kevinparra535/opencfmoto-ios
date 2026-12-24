// SPDX-License-Identifier: AGPL-3.0-or-later
// Short foreground tests, separate from MotoPlay. A service or a notification property is
// evidence about the connection only. Nothing here supplies fuel, speed or ignition.
import Foundation
import Observation

/// Only the selected device is queried. Peripheral handles stay in the app adapter.
@MainActor
public protocol BikeBluetoothTransport: AnyObject {
    func start(_ receive: @escaping @MainActor (BikeBluetoothLab.Event) -> Void)
    func stopScanning()
    func inspect(_ id: UUID)
    func readBatteryLevel()
    func close()
}

@MainActor @Observable
public final class BikeBluetoothLab {
    public enum Condition: String, Sendable, Encodable { case engineOff, idling }
    public enum Phase: Equatable { case idle, preparing, scanning, choosing, connecting, discovering, reading, finished }
    public enum Outcome: String, Sendable, Encodable {
        case denied, unsupported, poweredOff, unavailable, noMatch, advertisementOnly
        case failed, disconnected, timedOut, noServices, partial, complete
    }
    public enum Family: String, Sendable, Encodable { case cfmoto, cfmotoLE }
    public enum Battery: String, Sendable, Encodable {
        case notRequested, unavailable, ambiguous, failed, invalid, received
    }

    /// Name and UUID exist for the picker only. Do not make this type Encodable.
    public struct Device: Identifiable, Equatable {
        public let id: UUID
        public let name: String
        public let family: Family
        public let connectable: Bool

        /// Published pairing names include CFMOTO-XXXX and CFMOTO-LE-XXXXXX. A name
        /// cannot establish identity. Always require manual selection, even for one match.
        public init?(id: UUID, name: String, connectable: Bool) {
            guard name.utf8.count <= 24, name.utf8.allSatisfy({ $0 < 128 }) else { return nil }
            let label = name.uppercased()
            let prefix = label.hasPrefix("CFMOTO-LE-") ? "CFMOTO-LE-" : "CFMOTO-"
            guard label.hasPrefix(prefix) else { return nil }
            let tail = label.dropFirst(prefix.count)
            guard (1...12).contains(tail.count), tail != "LE",
                  tail.allSatisfy({ $0.isLetter || $0.isNumber }) else { return nil }
            self.id = id
            self.name = name
            family = prefix == "CFMOTO-LE-" ? .cfmotoLE : .cfmoto
            self.connectable = connectable
        }
    }

    /// No UUID strings, advertisement bytes, peripheral IDs, names, timestamps or values.
    public struct Profile: Sendable, Encodable, Equatable {
        public enum Kind: String, Encodable, Sendable {
            case battery, deviceInformation, environmentalSensing, generic, other

            public init(service: String) {
                switch service.uppercased() {
                case "180F": self = .battery
                case "180A": self = .deviceInformation
                case "181A": self = .environmentalSensing
                case "1800", "1801": self = .generic
                default: self = .other
                }
            }
        }

        public let kind: Kind
        public let characteristics: Int
        public let readable: Int
        public let canNotify: Int
        public let incomplete: Bool

        public init(kind: Kind, characteristics: Int, readable: Int, canNotify: Int, incomplete: Bool) {
            self.kind = kind
            self.characteristics = characteristics
            self.readable = readable
            self.canNotify = canNotify
            self.incomplete = incomplete
        }
    }

    /// Separate format from the Wi-Fi lab. Raw Bluetooth errors can contain a device name.
    public struct Report: Encodable, Sendable {
        public let format = "roadtrip-ble"
        public let schemaVersion = 1
        public let condition: Condition
        public let outcome: Outcome
        public let family: Family?
        public let profiles: [Profile]
        public let omittedServices: Int
        public let battery: Battery

        public func exportJSON() throws -> Data {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            return try encoder.encode(self)
        }
    }

    /// Bluetooth SIG Battery Service / Battery Level. Never try a vendor-specific value
    /// or a characteristic paired with the wrong service.
    nonisolated public static func permitsBatteryRead(service: String, characteristic: String,
                                                     readable: Bool) -> Bool {
        readable && service.uppercased() == "180F" && characteristic.uppercased() == "2A19"
    }

    public enum Event {
        case started, found(Device), connected, catalog([Profile], omitted: Int)
        case batteryUnavailable, battery(Data?), failure(Outcome)
    }

    nonisolated public static let deviceLimit = 8
    nonisolated public static let serviceLimit = 24

    public private(set) var phase: Phase = .idle
    public private(set) var choices: [Device] = []
    public private(set) var report: Report?
    public private(set) var batteryPercent: Int?
    @ObservationIgnored private let transport: any BikeBluetoothTransport
    @ObservationIgnored private var timer: Task<Void, Never>?
    @ObservationIgnored private var session = 0
    @ObservationIgnored private var condition: Condition = .engineOff
    @ObservationIgnored private var readBattery = false
    @ObservationIgnored private var selected: Family?
    @ObservationIgnored private var profiles: [Profile] = []
    @ObservationIgnored private var omitted = 0

    public init(transport: any BikeBluetoothTransport) { self.transport = transport }

    public func start(condition: Condition, readBattery: Bool) {
        guard phase == .idle else { return }
        self.condition = condition
        self.readBattery = readBattery
        session += 1
        let current = session
        transition(.preparing, seconds: 60)
        transport.start { [weak self] event in
            guard let self, self.session == current else { return }
            receive(event)
        }
    }

    /// Stop the radio scan before choosing. Allow a full 15 seconds for a negative result.
    public func choose() {
        guard phase == .scanning, !choices.isEmpty else { return }
        transport.stopScanning()
        transition(.choosing, seconds: 60)
    }

    public func inspect(_ id: UUID) {
        guard phase == .choosing, let device = choices.first(where: { $0.id == id }) else { return }
        selected = device.family
        choices.removeAll()
        guard device.connectable else { finish(.advertisementOnly); return }
        transition(.connecting, seconds: 15)
        transport.inspect(id)
    }

    public func clear() {
        close()
        report = nil
        selected = nil
        profiles = []
        omitted = 0
        batteryPercent = nil
        phase = .idle
    }

    private func receive(_ event: Event) {
        switch event {
        case .started where phase == .preparing:
            transition(.scanning, seconds: 15)
        case let .found(device) where phase == .scanning:
            if let i = choices.firstIndex(where: { $0.id == device.id }) {
                choices[i] = device
            } else if choices.count < Self.deviceLimit {
                choices.append(device)
            }
        case .connected where phase == .connecting:
            transition(.discovering, seconds: 15)
        case let .catalog(items, skipped) where phase == .discovering:
            profiles = Array(items.prefix(Self.serviceLimit))
            omitted = skipped + items.count - profiles.count
            guard !profiles.isEmpty else { finish(.noServices); return }
            guard readBattery else { finish(completion); return }
            let batteries = profiles.filter { $0.kind == .battery }
            guard batteries.count <= 1, omitted == 0 else { finish(completion, .ambiguous); return }
            guard let service = batteries.first, !service.incomplete, service.readable > 0 else {
                finish(completion, .unavailable)
                return
            }
            transition(.reading, seconds: 8)
            transport.readBatteryLevel()
        case .batteryUnavailable where phase == .reading:
            finish(completion, .unavailable)
        case let .battery(data) where phase == .reading:
            guard let data else { finish(completion, .failed); return }
            guard data.count == 1, let value = data.first, value <= 100 else {
                finish(completion, .invalid)
                return
            }
            batteryPercent = Int(value)
            finish(completion, .received)
        case let .failure(reason):
            finish(reason, phase == .reading ? .failed : .notRequested)
        default: break // Out-of-order or duplicate callback.
        }
    }

    private var completion: Outcome {
        omitted > 0 || profiles.contains(where: { $0.incomplete }) ? .partial : .complete
    }

    private func transition(_ next: Phase, seconds: Int) {
        timer?.cancel()
        phase = next
        timer = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(seconds)) } catch { return }
            guard !Task.isCancelled else { return }
            self?.expire()
        }
    }

    func expire() {
        switch phase {
        case .scanning:
            if choices.isEmpty { finish(.noMatch) } else { choose() }
        case .preparing, .choosing, .connecting, .discovering: finish(.timedOut)
        case .reading: finish(.timedOut, .failed)
        case .idle, .finished: break
        }
    }

    private func finish(_ outcome: Outcome, _ battery: Battery = .notRequested) {
        close()
        report = Report(condition: condition, outcome: outcome, family: selected,
                        profiles: profiles, omittedServices: omitted, battery: battery)
        phase = .finished
    }

    private func close() {
        session += 1
        timer?.cancel()
        timer = nil
        choices.removeAll()
        transport.close()
    }
}
