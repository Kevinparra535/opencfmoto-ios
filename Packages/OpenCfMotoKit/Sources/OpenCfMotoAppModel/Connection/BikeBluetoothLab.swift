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
    func readSample(_ path: BikeBluetoothLab.Path)
    func listen(_ path: BikeBluetoothLab.Path)
    func close()
}

@MainActor @Observable
public final class BikeBluetoothLab {
    public enum Condition: String, Sendable, Codable { case engineOff, idling }
    public enum Phase: Equatable { case idle, preparing, scanning, choosing, connecting, discovering, reading, observing, finished }
    public enum Outcome: String, Sendable, Codable {
        case denied, unsupported, poweredOff, unavailable, noMatch, advertisementOnly
        case failed, disconnected, timedOut, noServices, partial, complete
    }
    public enum Family: String, Sendable, Codable { case cfmoto, cfmotoLE }
    public enum Battery: String, Sendable, Codable {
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
    public struct Profile: Sendable, Codable, Equatable {
        public enum Kind: String, Codable, Sendable {
            case battery, deviceInformation, environmentalSensing, cycling, navigation, generic, shortCode, longCode, other

            public init(service: String) {
                switch service.uppercased() {
                case "180F": self = .battery
                case "180A": self = .deviceInformation
                case "181A": self = .environmentalSensing
                case "1816": self = .cycling
                case "1819": self = .navigation
                case "1800", "1801": self = .generic
                default: self = UUID(uuidString: service) == nil ? .shortCode : .longCode
                }
            }
        }

        public let kind: Kind
        public let characteristics: Int
        public let readable: Int
        public let canNotify: Int
        public let incomplete: Bool
        public let tag: UInt32?
        public internal(set) var channels: [Channel]?

        public init(kind: Kind, characteristics: Int, readable: Int, canNotify: Int, incomplete: Bool,
                    tag: UInt32? = nil, channels: [Channel]? = nil) {
            self.kind = kind
            self.characteristics = characteristics
            self.readable = readable
            self.canNotify = canNotify
            self.incomplete = incomplete
            self.tag = tag
            self.channels = channels
        }
    }

    /// Never retain NSError, its userInfo, arbitrary domains or localized descriptions.
    /// Only the two public Bluetooth domains carry numeric codes across this boundary.
    public struct Diagnostic: Codable, Sendable, Equatable {
        public enum Operation: String, Codable, Sendable {
            case connect, services, characteristics, battery, subscribe, read, update, disconnect
        }
        public enum Kind: String, Codable, Sendable {
            case bluetooth = "CBErrorDomain", attribute = "CBATTErrorDomain"
            case other, noCode, interrupted, noResponse, invalidValue, unavailable
        }
        public let operation: Operation
        public let kind: Kind
        public let code: Int?

        public init(_ operation: Operation, error: Error?) {
            self.operation = operation
            guard let error else { kind = .noCode; code = nil; return }
            let ns = error as NSError
            switch ns.domain {
            case Kind.bluetooth.rawValue: kind = .bluetooth
            case Kind.attribute.rawValue: kind = .attribute
            default: kind = .other; code = nil; return
            }
            code = ns.code
        }

        init(_ operation: Operation, local kind: Kind) {
            self.operation = operation
            self.kind = kind
            code = nil
        }

        var hasValidCode: Bool {
            (kind == .bluetooth || kind == .attribute) == (code != nil)
        }
    }

    /// Separate format from the Wi-Fi lab. Raw Bluetooth errors can contain a device name.
    public struct Report: Codable, Sendable {
        public let format: String
        public let schemaVersion: Int
        public let condition: Condition
        public let outcome: Outcome
        public let family: Family?
        public let profiles: [Profile]
        public let omittedServices: Int
        public let battery: Battery
        public let window: Window?
        public let diagnostics: [Diagnostic]?

        public var interrupted: Bool {
            window != nil && [.disconnected, .unavailable, .poweredOff, .failed, .denied].contains(outcome)
        }

        /// Interrupted observations can be inspected, but cannot supply a reference sample.
        public var inspectable: Bool {
            (outcome == .complete || interrupted) && omittedServices == 0 &&
                !profiles.isEmpty && profiles.allSatisfy { !$0.incomplete }
        }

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
        case diagnostic(Diagnostic)
        case subscription(Path, Bool, issue: Diagnostic? = nil), sample(Path, Data?, issue: Diagnostic? = nil)
    }

    nonisolated public static let deviceLimit = 8
    nonisolated public static let serviceLimit = 24

    public private(set) var phase: Phase = .idle
    public private(set) var choices: [Device] = []
    public private(set) var report: Report?
    public private(set) var batteryPercent: Int?
    public private(set) var elapsed = 0
    public private(set) var samples = 0
    public private(set) var changes = 0
    public private(set) var reference: Report?
    public private(set) var canKeepReference = false
    // Never Codable. At most one last value per channel, only while this lab stays open.
    @ObservationIgnored private var selectedID: UUID?
    @ObservationIgnored private var referenceID: UUID?
    @ObservationIgnored private var lastValues: [UInt64: Data] = [:]
    @ObservationIgnored private var referenceValues: [UInt64: Data] = [:]
    @ObservationIgnored private var activity: BikeBluetoothActivity?
    @ObservationIgnored private var windowStart: ContinuousClock.Instant?
    @ObservationIgnored private var observeActivity = false
    @ObservationIgnored private var batteryResult: Battery = .notRequested
    @ObservationIgnored private let transport: any BikeBluetoothTransport
    @ObservationIgnored private var timer: Task<Void, Never>?
    @ObservationIgnored private var session = 0
    @ObservationIgnored private var condition: Condition = .engineOff
    @ObservationIgnored private var readBattery = false
    @ObservationIgnored private var selected: Family?
    @ObservationIgnored private var profiles: [Profile] = []
    @ObservationIgnored private var diagnostics: [Diagnostic] = []
    @ObservationIgnored private var omitted = 0

    public init(transport: any BikeBluetoothTransport) { self.transport = transport }

    public func start(condition: Condition, readBattery: Bool, observeActivity: Bool = false) {
        guard phase == .idle else { return }
        self.condition = condition
        self.readBattery = readBattery
        self.observeActivity = observeActivity
        batteryResult = .notRequested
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
        selectedID = id
        choices.removeAll()
        guard device.connectable else { finish(.advertisementOnly); return }
        transition(.connecting, seconds: 15)
        transport.inspect(id)
    }

    public func clear() {
        forgetSamples()
        resetTest()
    }

    public func keepReference() {
        guard phase == .finished, canKeepReference, let report, let selectedID else { return }
        reference = report
        referenceID = selectedID
        referenceValues = lastValues
        resetTest()
    }

    /// Keep the counters only. Never pair an interrupted test with a fresh reading.
    public func keepPartialSummary() {
        guard phase == .finished, let report, report.interrupted, report.inspectable else { return }
        forgetSamples()
        reference = report
        resetTest()
    }

    public func forgetSamples() {
        reference = nil
        referenceID = nil
        referenceValues.removeAll()
        lastValues.removeAll()
        canKeepReference = false
        selectedID = nil
    }

    private func resetTest() {
        close()
        report = nil
        selected = nil
        selectedID = nil
        lastValues.removeAll()
        canKeepReference = false
        profiles = []
        diagnostics = []
        omitted = 0
        batteryPercent = nil
        elapsed = 0
        samples = 0
        changes = 0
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
            guard readBattery else { afterBattery(.notRequested); return }
            let batteries = profiles.filter { $0.kind == .battery }
            guard batteries.count <= 1, omitted == 0 else { afterBattery(.ambiguous); return }
            guard let service = batteries.first, !service.incomplete, service.readable > 0 else {
                afterBattery(.unavailable)
                return
            }
            transition(.reading, seconds: 8)
            transport.readBatteryLevel()
        case .batteryUnavailable where phase == .reading:
            afterBattery(.unavailable)
        case let .battery(data) where phase == .reading:
            guard let data else { afterBattery(.failed); return }
            guard data.count == 1, let value = data.first, value <= 100 else {
                afterBattery(.invalid)
                return
            }
            batteryPercent = Int(value)
            afterBattery(.received)
        case let .diagnostic(issue):
            // Keep the first failure of each setup operation and always leave room for disconnect.
            if !diagnostics.contains(where: { $0.operation == issue.operation }) {
                diagnostics.append(issue)
            }
        case let .subscription(path, enabled, issue) where phase == .observing:
            guard inWindow else { expire(); return }
            activity?.subscribed(path, success: enabled, issue: issue)
        case let .sample(path, value, issue) where phase == .observing:
            guard inWindow else { expire(); return }
            activity?.receive(path, data: value, issue: issue)
        case let .failure(reason):
            finish(reason, phase == .reading ? .failed : batteryResult)
        default: break // Out-of-order or duplicate callback.
        }
    }

    private var completion: Outcome {
        omitted > 0 || profiles.contains(where: { $0.incomplete }) ? .partial : .complete
    }

    private var inWindow: Bool {
        guard let windowStart else { return false }
        return windowStart.duration(to: .now) < .seconds(Self.observationSeconds)
    }

    private func afterBattery(_ result: Battery) {
        batteryResult = result
        guard observeActivity else { finish(completion, result); return }
        let plan = BikeBluetoothActivity(profiles: profiles)
        activity = plan
        guard plan.hasChannels else { finish(completion, result); return }
        timer?.cancel()
        let start = ContinuousClock.now, current = session
        windowStart = start
        phase = .observing
        timer = Task { [weak self] in
            for second in 1...Self.observationSeconds {
                do { try await Task.sleep(until: start.advanced(by: .seconds(second)), clock: .continuous) }
                catch { return }
                guard let self, !Task.isCancelled, self.session == current, self.phase == .observing else { return }
                guard self.inWindow else { self.expire(); return }
                self.elapsed = second
                self.samples = self.activity?.samples ?? 0
                self.changes = self.activity?.changes ?? 0
                // Never catch up by sending a burst after a main-thread stall.
                if second % 5 == 0, start.duration(to: .now) < .seconds(second + 1) { self.poll() }
            }
            self?.expire()
        }
        poll()
    }

    private func poll() {
        let requests = activity?.poll() ?? []
        for item in requests { request(item) }
    }

    private func request(_ item: BikeBluetoothActivity.Request) {
        guard phase == .observing, inWindow else { return }
        switch item {
        case let .read(path): transport.readSample(path)
        case let .subscribe(path): transport.listen(path)
        }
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
        case .observing:
            elapsed = Self.observationSeconds
            finish(completion, batteryResult)
        case .idle, .finished: break
        }
    }

    private func finish(_ outcome: Outcome, _ battery: Battery = .notRequested) {
        let interrupted = phase == .observing && outcome != .complete && outcome != .partial
        if interrupted, let windowStart {
            elapsed = min(Self.observationSeconds, Int(windowStart.duration(to: .now).components.seconds))
        }
        let fullWindow = outcome == .complete && elapsed == Self.observationSeconds
        let paired = fullWindow && referenceID != nil && selectedID == referenceID
        let last = activity?.finish(reference: paired ? referenceValues : [:], interrupted: interrupted) ?? [:]
        referenceValues.removeAll()
        referenceID = nil
        if fullWindow && !last.isEmpty {
            lastValues = last
            canKeepReference = true
        } else {
            selectedID = nil
        }
        let window = activity.map {
            Window(seconds: elapsed, skipped: $0.skipped, referenceCondition: paired ? reference?.condition : nil)
        }
        if let activity {
            profiles = activity.profiles
            samples = activity.samples
            changes = activity.changes
        }
        close()
        report = Report(format: "roadtrip-ble", schemaVersion: 3, condition: condition, outcome: outcome,
                        family: selected, profiles: profiles, omittedServices: omitted, battery: battery,
                        window: window, diagnostics: diagnostics.isEmpty ? nil : diagnostics)
        phase = .finished
    }

    private func close() {
        session += 1
        timer?.cancel()
        timer = nil
        activity = nil
        windowStart = nil
        choices.removeAll()
        transport.close()
    }
}
