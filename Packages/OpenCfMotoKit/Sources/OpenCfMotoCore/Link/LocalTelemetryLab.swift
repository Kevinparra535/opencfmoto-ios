// SPDX-License-Identifier: AGPL-3.0-or-later
// Passive inventory of inbound MotoPlay messages. No transport, persistence, general-purpose
// payload logger or path into the dash, speed, ride or fuel models.

import Foundation

public final class LocalTelemetryLab: Sendable {
    public enum Window: Int, CaseIterable, Sendable {
        case quick = 5, shortRide = 30, longRide = 120
        public var seconds: Int { rawValue * 60 }
    }
    /// Optional label chosen by the rider, never inferred from location or speed.
    public enum Condition: String, CaseIterable, Codable, Sendable {
        case unspecified, engineOff, idling, ride
    }
    public enum EndReason: String, Encodable, Sendable { case manual, sessionEnded, timeLimit }
    public enum Role: String, Encodable, Sendable { case setup, keepAlive, projection, control, unknown }

    public static let duration = Window.quick.seconds
    static let groupLimit = 64
    static let jsonLimit = 4096

    /// Hypotheses for a field test, never a claim about what a specific dashboard provides.
    public enum Signal: String, CaseIterable, CodingKey, Codable, Sendable {
        case rpm, gear, speedKmh, fuelLevelPercent, coolantTempC, batteryVoltage

        func accepts(_ value: Double) -> Bool {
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

    /// Exactly one outcome per retained frame. A skipped message is not a negative sensor test.
    public struct Coverage: Sendable, Encodable, Equatable {
        public fileprivate(set) var empty = 0
        public fileprivate(set) var excluded = 0
        public fileprivate(set) var oversized = 0
        public fileprivate(set) var binary = 0
        public fileprivate(set) var otherText = 0
        public fileprivate(set) var inspectedJSON = 0

        fileprivate mutating func add(_ outcome: Inspection.Outcome) {
            switch outcome {
            case .empty: empty += 1
            case .excluded: excluded += 1
            case .oversized: oversized += 1
            case .binary: binary += 1
            case .otherText: otherText += 1
            case .json: inspectedJSON += 1
            }
        }
    }

    /// One bin per active minute, up to 120. No event buffer on the video hot path.
    public struct Minute: Sendable, Encodable, Equatable, Identifiable {
        public let startSecond: Int
        public var id: Int { startSecond }
        public fileprivate(set) var frames = 0
        public fileprivate(set) var withBody = 0
        public fileprivate(set) var setup = 0
        public fileprivate(set) var projection = 0
        public fileprivate(set) var inspectedJSON = 0
        public fileprivate(set) var withCandidates = 0
    }

    public struct Group: Sendable, Encodable, Equatable, Identifiable {
        public let channel: String
        public let command: String
        public let name: String?
        public let role: Role
        public let firstSecond: Int
        public fileprivate(set) var lastSecond: Int
        public fileprivate(set) var coverage = Coverage()
        public fileprivate(set) var count: Int
        public fileprivate(set) var minBytes: Int
        public fileprivate(set) var maxBytes: Int
        public fileprivate(set) var candidates: [Candidate]
        /// Schema v3: the field names seen in this message (no values), at most `fieldLimit`.
        public fileprivate(set) var fields: [Field] = []
        /// Field names past `fieldLimit`, counted.
        public fileprivate(set) var omittedFields = 0
        public var id: String { channel + "/" + command }
    }

    public struct Snapshot: Sendable, Equatable, Encodable {
        public let schemaVersion = 3
        public fileprivate(set) var limitSeconds = LocalTelemetryLab.duration
        public fileprivate(set) var condition: Condition = .unspecified
        public fileprivate(set) var endReason: EndReason?
        public fileprivate(set) var minutes: [Minute] = []
        public fileprivate(set) var coverage = Coverage()
        public fileprivate(set) var framesWithBody = 0
        public fileprivate(set) var framesWithCandidates = 0
        public var sawSetup: Bool { minutes.contains { $0.setup > 0 } }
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

    private struct State {
        var start: TimeInterval = 0
        var report = Snapshot()

        mutating func advance(to time: TimeInterval) {
            guard report.isRecording else { return }
            let elapsed = max(0, min(time - start, TimeInterval(report.limitSeconds)))
            report.elapsedSeconds = Int(elapsed)
            if report.elapsedSeconds >= report.limitSeconds {
                report.isRecording = false
                report.endReason = .timeLimit
            }
        }
    }

    private let state = Locked(State())
    private let clock: MonotonicClock

    public init(clock: MonotonicClock = SystemMonotonicClock()) { self.clock = clock }

    public func start(window: Window = .quick, condition: Condition = .unspecified) {
        state.withLock {
            $0 = State(start: clock.now())
            $0.report.limitSeconds = window.seconds
            $0.report.condition = condition
            $0.report.isRecording = true
        }
    }

    public func stop(sessionEnded: Bool = false) {
        state.withLock {
            $0.advance(to: clock.now())
            guard $0.report.isRecording else { return }
            $0.report.isRecording = false
            $0.report.endReason = sessionEnded ? .sessionEnded : .manual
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
        let role: Role
        let policy: Inspection.Policy
        switch frame.cmd {
        case PxcCmd.channelCarCtrl, PxcCmd.channelCarData, PxcCmd.checkSn, PxcCmd.checkSnResultAck, PxcCmd.querySpeed:
            // QUERY_SPEED refers to Wi-Fi, not wheel speed.
            (role, policy) = (.setup, .skip)
        case PxcCmd.clientInfo:
            (role, policy) = (.setup, .vehicleOnly)
        case PxcCmd.heartbeat, PxcCmd.heartbeatAck:
            (role, policy) = (.keepAlive, .skip)
        case PxcCmd.rvInfo, PxcCmd.periodicNotify:
            (role, policy) = (.control, .fields)
        default:
            (role, policy) = name == "?" ? (.unknown, .fields) : (.control, .skip)
        }
        record(channel: channel?.rawValue ?? "PXC", command: frame.cmd, name: name,
               role: role, body: frame.payload, policy: policy)
    }

    func receive(_ message: MediaMessage, port: UInt16) {
        let name = MediaCmd.name(of: message.cmdType)
        let role: Role
        let policy: Inspection.Policy
        switch message.cmdType {
        case MediaCmd.reqConfigCapture, MediaCmd.reqGetVersion, MediaCmd.reqDataStart, MediaCmd.reqStartH264:
            (role, policy) = (.setup, .skip)
        case MediaCmd.reqConfigCaptureExtend:
            (role, policy) = (.setup, .vehicleOnly)
        case MediaCmd.reqHeartbeat, MediaCmd.rlyHeartbeat:
            (role, policy) = (.keepAlive, .skip)
        default:
            (role, policy) = name == "?" ? (.unknown, .vehicleOnly) : (.projection, .skip)
        }
        record(channel: "MEDIA_\(port)", command: UInt32(UInt16(bitPattern: message.cmdType)),
               name: name, role: role, body: message.body, policy: policy)
    }

    private func record(channel: String, command: UInt32, name: String,
                        role: Role, body: Data, policy: Inspection.Policy) {
        state.withLock { s in
            s.advance(to: clock.now())
            guard s.report.isRecording else { return }
            let second = s.report.elapsedSeconds
            let minute = second / 60 * 60
            if s.report.minutes.last?.startSecond != minute {
                s.report.minutes.append(Minute(startSecond: minute))
            }
            let bin = s.report.minutes.count - 1
            s.report.minutes[bin].frames += 1
            if role == .setup { s.report.minutes[bin].setup += 1 }
            if role == .projection { s.report.minutes[bin].projection += 1 }
            if !body.isEmpty {
                s.report.minutes[bin].withBody += 1
                s.report.framesWithBody += 1
            }
            s.report.frameCount += 1
            if role == .unknown { s.report.unclassifiedFrames += 1 }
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
                                             role: role, firstSecond: second, lastSecond: second,
                                             count: 0, minBytes: body.count, maxBytes: body.count, candidates: []))
            }
            let inspection = Inspection.inspect(body, policy: policy)
            s.report.coverage.add(inspection.outcome)
            if inspection.outcome == .json { s.report.minutes[bin].inspectedJSON += 1 }
            if !inspection.values.isEmpty {
                s.report.framesWithCandidates += 1
                s.report.minutes[bin].withCandidates += 1
            }
            var group = s.report.groups[index]
            group.coverage.add(inspection.outcome)
            group.count += 1
            group.lastSecond = second
            group.minBytes = min(group.minBytes, body.count)
            group.maxBytes = max(group.maxBytes, body.count)
            for (signal, value) in inspection.values {
                if let i = group.candidates.firstIndex(where: { $0.signal == signal }) {
                    group.candidates[i].occurrences += 1
                    group.candidates[i].lastSecond = second
                    group.candidates[i].lastValue = value
                } else {
                    group.candidates.append(Candidate(signal: signal, occurrences: 1,
                                                      lastSecond: second, lastValue: value))
                }
            }
            LocalTelemetryLab.merge(inspection.leaves, into: &group.fields, omitted: &group.omittedFields, second: second)
            s.report.groups[index] = group
        }
    }
}
