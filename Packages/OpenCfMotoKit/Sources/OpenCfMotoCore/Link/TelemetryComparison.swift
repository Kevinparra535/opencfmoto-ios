// SPDX-License-Identifier: AGPL-3.0-or-later
// Compare the compact schema shared by build 8 and the current lab. Imported files can never
// become live samples. Ignore names, values, extra keys and any paths supplied by the document.
import Foundation

public struct TelemetryComparison: Sendable {
    public struct Summary: Sendable, Equatable {
        public static let maxFileBytes = 512 * 1024
        public let schemaVersion: Int
        public let condition: LocalTelemetryLab.Condition
        public let elapsedSeconds: Int
        public let frameCount: Int
        public let omittedFrames: Int
        public let framesWithBody: Int?
        fileprivate let groups: [String: Entry]
        public var groupCount: Int { groups.count }

        private struct Input: Decodable {
            let schemaVersion: Int
            let condition: LocalTelemetryLab.Condition?
            let isRecording: Bool
            let elapsedSeconds, frameCount, omittedFrames, unclassifiedFrames: Int
            let framesWithBody: Int?
            let groups: [Entry]
        }

        public enum ImportError: Error { case invalid }

        public init(data: Data) throws {
            guard data.count <= Self.maxFileBytes,
                  let input = try? JSONDecoder().decode(Input.self, from: data),
                  (1...2).contains(input.schemaVersion), !input.isRecording,
                  (0...LocalTelemetryLab.Window.longRide.seconds).contains(input.elapsedSeconds),
                  (0...1_000_000_000).contains(input.frameCount),
                  (0...input.frameCount).contains(input.omittedFrames),
                  (0...input.frameCount).contains(input.unclassifiedFrames),
                  input.groups.count <= LocalTelemetryLab.groupLimit else { throw ImportError.invalid }
            var byID: [String: Entry] = [:]
            var count = input.omittedFrames
            var minimumBodies = 0
            var maximumBodies = input.omittedFrames
            for group in input.groups {
                guard group.valid, group.count <= input.frameCount - count, byID[group.id] == nil else {
                    throw ImportError.invalid
                }
                byID[group.id] = group
                count += group.count
                if group.minBytes > 0 { minimumBodies += group.count }
                if group.maxBytes > 0 { maximumBodies += group.count }
            }
            guard count == input.frameCount else { throw ImportError.invalid }
            if input.schemaVersion == 2 {
                guard let bodies = input.framesWithBody, (minimumBodies...maximumBodies).contains(bodies),
                      input.condition != nil else { throw ImportError.invalid }
                framesWithBody = bodies
            } else {
                // v1 only exported ranges. Don't claim that every message in a mixed group had a body.
                framesWithBody = minimumBodies == maximumBodies ? minimumBodies : nil
            }
            schemaVersion = input.schemaVersion
            condition = input.condition ?? .unspecified
            elapsedSeconds = input.elapsedSeconds
            frameCount = input.frameCount
            omittedFrames = input.omittedFrames
            groups = byID
        }
    }

    public struct Entry: Sendable, Decodable, Equatable, Identifiable {
        private struct Field: Sendable, Decodable, Equatable {
            let signal: LocalTelemetryLab.Signal
        }
        private let channel, command: String
        private let candidates: [Field]
        public let count, minBytes, maxBytes: Int
        public var id: String { channel + "/" + command }
        public var signals: Set<LocalTelemetryLab.Signal> { Set(candidates.map(\.signal)) }

        fileprivate var valid: Bool {
            guard ["PXC", "CAR_CTRL", "CAR_DATA", "MEDIA_10920", "MEDIA_10921"].contains(channel),
                  command.utf8.count <= 10, command.hasPrefix("0x"),
                  let number = UInt32(command.dropFirst(2), radix: 16),
                  PxcCmd.hex(number) == command, count > 0,
                  (0...PxcFrame.maxPayloadSize).contains(minBytes),
                  (minBytes...PxcFrame.maxPayloadSize).contains(maxBytes),
                  count > 1 || minBytes == maxBytes,
                  candidates.count <= LocalTelemetryLab.Signal.allCases.count,
                  signals.count == candidates.count else { return false }
            return !channel.hasPrefix("MEDIA_") || (number <= UInt32(UInt16.max) && maxBytes <= Int(UInt16.max))
        }

        public func perMinute(seconds: Int) -> Double? {
            seconds > 0 ? Double(count) * 60 / Double(seconds) : nil
        }
    }

    public struct Row: Sendable, Identifiable {
        public let id: String
        public let before, after: Entry?
        public var sizesChanged: Bool {
            guard let before, let after else { return false }
            return before.minBytes != after.minBytes || before.maxBytes != after.maxBytes
        }
        public var signalsChanged: Bool {
            (before?.signals ?? []) != (after?.signals ?? [])
        }
    }

    public let rows: [Row]
    public var added: Int { rows.filter { $0.before == nil }.count }
    public var missing: Int { rows.filter { $0.after == nil }.count }
    public var resized: Int { rows.filter(\.sizesChanged).count }
    public var signalChanges: Int { rows.filter(\.signalsChanged).count }

    public init(before: Summary, after: Summary) {
        let ids = Set(before.groups.keys).union(after.groups.keys)
        rows = ids.sorted().map { Row(id: $0, before: before.groups[$0], after: after.groups[$0]) }
    }
}
