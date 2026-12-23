// SPDX-License-Identifier: AGPL-3.0-or-later
// Passive inventory of inbound MotoPlay messages. No transport, persistence, general-purpose
// payload logger or path into the dash, speed, ride or fuel models.

import Foundation

public final class LocalTelemetryLab: Sendable {
    public static let duration = 300
    static let groupLimit = 64
    static let jsonLimit = 4096

    /// Hypotheses for a field test, never a claim about what a specific dashboard provides.
    public enum Signal: String, CaseIterable, CodingKey, Encodable, Sendable {
        case rpm, gear, speedKmh, fuelLevelPercent, coolantTempC, batteryVoltage

        fileprivate func accepts(_ value: Double) -> Bool {
            guard value.isFinite else { return false }
            switch self {
            case .rpm: return (0...20000).contains(value) && value.rounded() == value
            case .gear: return (0...8).contains(value) && value.rounded() == value
            case .speedKmh: return (0...400).contains(value)
            case .fuelLevelPercent: return (0...100).contains(value)
            case .coolantTempC: return (-50...180).contains(value)
            case .batteryVoltage: return (0...32).contains(value)
            }
        }
    }

    public struct Candidate: Sendable, Encodable, Equatable {
        public let signal: Signal
        public fileprivate(set) var occurrences: Int
        public fileprivate(set) var lastSecond: Int
        /// Phone only. An export carries evidence of a field, never its actual value.
        public fileprivate(set) var lastValue: Double

        private enum CodingKeys: String, CodingKey { case signal, occurrences, lastSecond }
    }

    public struct Group: Sendable, Encodable, Equatable, Identifiable {
        public let channel: String
        public let command: String
        public let name: String?
        public fileprivate(set) var count: Int
        public fileprivate(set) var minBytes: Int
        public fileprivate(set) var maxBytes: Int
        public fileprivate(set) var candidates: [Candidate]
        public var id: String { channel + "/" + command }
    }

    public struct Snapshot: Sendable, Equatable, Encodable {
        public let schemaVersion = 1
        public fileprivate(set) var isRecording = false
        public fileprivate(set) var elapsedSeconds = 0
        public fileprivate(set) var frameCount = 0
        public fileprivate(set) var unclassifiedFrames = 0
        public fileprivate(set) var omittedFrames = 0
        public fileprivate(set) var groups: [Group] = []

        public func exportJSON() throws -> Data {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            return try encoder.encode(self)
        }
    }

    private struct Fields: Decodable {
        var values: [(Signal, Double)] = []

        init(from decoder: Decoder) throws {
            let object = try decoder.container(keyedBy: Signal.self)
            for key in Signal.allCases {
                // Strict numbers only. Booleans, strings, nested objects and arbitrary keys stay out.
                if let value = try? object.decode(Double.self, forKey: key), key.accepts(value) {
                    values.append((key, value))
                }
            }
        }
    }

    private struct State {
        var start: TimeInterval = 0
        var report = Snapshot()

        mutating func advance(to time: TimeInterval) {
            guard report.isRecording else { return }
            let elapsed = max(0, min(time - start, TimeInterval(LocalTelemetryLab.duration)))
            report.elapsedSeconds = Int(elapsed)
            if report.elapsedSeconds >= LocalTelemetryLab.duration { report.isRecording = false }
        }
    }

    private let state = Locked(State())
    private let clock: MonotonicClock

    public init(clock: MonotonicClock = SystemMonotonicClock()) { self.clock = clock }

    public func start() {
        state.withLock {
            $0 = State(start: clock.now())
            $0.report.isRecording = true
        }
    }

    public func stop() {
        state.withLock {
            $0.advance(to: clock.now())
            $0.report.isRecording = false
        }
    }

    public func clear() { state.set(State()) }

    public func snapshot() -> Snapshot {
        state.withLock {
            $0.advance(to: clock.now())
            return $0.report
        }
    }

    // Disabled fast path before looking at a frame. The check under the write lock below is final.
    var isRecording: Bool { state.withLock { $0.report.isRecording } }

    func receive(_ frame: PxcFrame, channel: PxcChannel?) {
        let name: String
        switch frame.cmd {
        case PxcCmd.naviFeatureNotify: name = "NAVI_FEATURE_NOTIFY"
        case PxcCmd.periodicNotify: name = "PERIODIC_NOTIFY"
        case PxcCmd.notify10430: name = "NOTIFY_10430"
        case PxcCmd.bluetoothNotify: name = "BLUETOOTH_NOTIFY"
        case PxcCmd.voiceGrammarNotify: name = "VOICE_GRAMMAR_NOTIFY"
        default: name = PxcCmd.name(of: frame.cmd)
        }
        // In particular, QUERY_SPEED is about Wi-Fi. Never parse identity, setup, logs or auth.
        let eligible = name == "?" || frame.cmd == PxcCmd.rvInfo || frame.cmd == PxcCmd.periodicNotify
        record(channel: channel?.rawValue ?? "PXC", command: frame.cmd, name: name,
               bytes: frame.payload.count, json: eligible ? frame.payload : nil)
    }

    func receive(_ message: MediaMessage, port: UInt16) {
        record(channel: "MEDIA_\(port)", command: UInt32(UInt16(bitPattern: message.cmdType)),
               name: MediaCmd.name(of: message.cmdType), bytes: message.body.count, json: nil)
    }

    private func record(channel: String, command: UInt32, name: String, bytes: Int, json: Data?) {
        state.withLock { s in
            s.advance(to: clock.now())
            guard s.report.isRecording else { return }
            s.report.frameCount += 1
            if name == "?" { s.report.unclassifiedFrames += 1 }
            let code = PxcCmd.hex(command)
            let index: Int
            if let existing = s.report.groups.firstIndex(where: { $0.channel == channel && $0.command == code }) {
                index = existing
            } else {
                guard s.report.groups.count < Self.groupLimit else {
                    s.report.omittedFrames += 1
                    return
                }
                index = s.report.groups.count
                s.report.groups.append(Group(channel: channel, command: code, name: name == "?" ? nil : name,
                                             count: 0, minBytes: bytes, maxBytes: bytes, candidates: []))
            }
            var group = s.report.groups[index]
            group.count += 1
            group.minBytes = min(group.minBytes, bytes)
            group.maxBytes = max(group.maxBytes, bytes)
            if let json, !json.isEmpty, bytes <= Self.jsonLimit,
               let fields = try? JSONDecoder().decode(Fields.self, from: json) {
                for (signal, value) in fields.values {
                    if let i = group.candidates.firstIndex(where: { $0.signal == signal }) {
                        group.candidates[i].occurrences += 1
                        group.candidates[i].lastSecond = s.report.elapsedSeconds
                        group.candidates[i].lastValue = value
                    } else {
                        group.candidates.append(Candidate(signal: signal, occurrences: 1,
                                                         lastSecond: s.report.elapsedSeconds, lastValue: value))
                    }
                }
            }
            s.report.groups[index] = group
        }
    }
}
