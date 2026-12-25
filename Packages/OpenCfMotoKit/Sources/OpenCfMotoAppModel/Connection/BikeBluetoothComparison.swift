// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation

/// Imports cannot select a peripheral or request a read. A complete catalog can carry
/// an interrupted observation. Such windows are for diagnostics only.
public struct BikeBluetoothComparison: Sendable {
    public typealias Lab = BikeBluetoothLab
    public static let maxFileBytes = 256 * 1024
    public enum ImportError: Error { case invalidSummary }

    public static func read(_ data: Data) throws -> Lab.Report {
        guard data.count <= maxFileBytes,
              let report = try? JSONDecoder().decode(Lab.Report.self, from: data),
              report.format == "roadtrip-ble", (1...3).contains(report.schemaVersion),
              report.inspectable, report.family != nil,
              (1...Lab.serviceLimit).contains(report.profiles.count) else { throw ImportError.invalidSummary }
        let legacy = report.schemaVersion == 1
        if let diagnostics = report.diagnostics {
            guard report.schemaVersion == 3, diagnostics.count <= 5,
                  Set(diagnostics.map(\.operation)).count == diagnostics.count,
                  diagnostics.allSatisfy({ issue in
                      guard issue.hasValidCode, ![.noResponse, .interrupted, .invalidValue, .unavailable].contains(issue.kind)
                      else { return false }
                      switch issue.operation {
                      case .disconnect: return report.outcome == .disconnected
                      case .battery, .characteristics: return true
                      default: return false
                      }
                  }) else { throw ImportError.invalidSummary }
        }
        var observed = 0, eligible = 0
        for profile in report.profiles {
            guard !profile.incomplete, (0...65535).contains(profile.characteristics),
                  (0...profile.characteristics).contains(profile.readable),
                  (0...profile.characteristics).contains(profile.canNotify) else { throw ImportError.invalidSummary }
            if legacy {
                guard report.window == nil, profile.channels == nil, profile.tag == nil,
                      legacyKind(profile.kind) == profile.kind else { throw ImportError.invalidSummary }
                continue
            }
            guard let channels = profile.channels, profile.tag != nil,
                  channels.count <= Lab.channelLimit, profile.characteristics == channels.count,
                  channels.filter(\.readable).count == profile.readable,
                  channels.filter(\.canNotify).count == profile.canNotify else { throw ImportError.invalidSummary }
            for entry in channels {
                if entry.eligible { eligible += 1 }
                if let stats = entry.activity {
                    guard entry.eligible, valid(stats, for: entry, report: report),
                          stats.differsFromReference == nil || report.window?.referenceCondition != nil
                    else { throw ImportError.invalidSummary }
                    observed += 1
                }
            }
        }
        if let window = report.window {
            guard observed == min(eligible, Lab.observationLimit), window.skipped == eligible - observed
            else { throw ImportError.invalidSummary }
            if report.interrupted {
                guard observed > 0, window.referenceCondition == nil,
                      (0...Lab.observationSeconds).contains(window.seconds) else { throw ImportError.invalidSummary }
            } else if window.seconds != (observed == 0 ? 0 : Lab.observationSeconds) {
                throw ImportError.invalidSummary
            }
        } else if observed != 0 {
            throw ImportError.invalidSummary
        }
        return report
    }

    private static func valid(_ a: Lab.Activity, for channel: Lab.Channel, report: Lab.Report) -> Bool {
        guard (0...4).contains(a.reads), (0...Lab.sampleLimit).contains(a.updates),
              (0...3).contains(a.errors), a.samples <= Lab.sampleLimit,
              a.capped == (a.samples == Lab.sampleLimit),
              (0...max(0, a.samples - 1)).contains(a.changes),
              a.reads == 0 || channel.readable, !channel.canNotify || a.reads <= 1,
              a.subscription != .pending, channel.canNotify || a.subscription == .none,
              a.subscription != .failed || a.errors > 0,
              a.updates == 0 || a.subscription == .confirmed || a.subscription == .failed,
              a.differsFromReference == nil || (a.errors == 0 && a.issue == nil && !a.capped && a.samples > 0)
        else { return false }
        if report.schemaVersion == 3 {
            // v3 never reads a notifying channel. A missing callback is distinct from rejection.
            guard !channel.canNotify || (a.reads == 0 && a.subscription != .none) else { return false }
            if let issue = a.issue {
                guard issue.hasValidCode else { return false }
                let unanswered = issue.kind == .interrupted || issue.kind == .noResponse
                if unanswered {
                    guard a.errors == 0, report.interrupted == (issue.kind == .interrupted) else { return false }
                } else if a.errors == 0 { return false }
                switch issue.operation {
                case .subscribe:
                    guard a.subscription == (unanswered ? .unconfirmed : .failed) else { return false }
                case .read:
                    guard channel.readable, !channel.canNotify else { return false }
                case .update:
                    guard !unanswered, a.subscription == .confirmed else { return false }
                default: return false
                }
            } else if a.errors > 0 || a.subscription == .unconfirmed { return false }
        } else if a.issue != nil || a.subscription == .unconfirmed { return false }
        if a.samples == 0 { return a.minBytes == nil && a.maxBytes == nil }
        guard let low = a.minBytes, let high = a.maxBytes else { return false }
        return low > 0 && low <= high && high <= Lab.byteLimit
    }

    public struct Row: Identifiable, Sendable {
        public let id: String
        public let before: Lab.Channel?
        public let after: Lab.Channel?
        public let ambiguous: Bool
        fileprivate let comparableWindow: Bool

        public var propertiesChanged: Bool {
            guard let before, let after, !ambiguous else { return false }
            return before.readable != after.readable || before.notify != after.notify ||
                before.indicate != after.indicate || before.kind != after.kind
        }

        /// A silent confirmed subscription is distinct from a missing or failed observation.
        public var activityChanged: Bool? {
            guard comparableWindow, !ambiguous, !propertiesChanged, let a = before?.activity, let b = after?.activity,
                  a.issue == nil, b.issue == nil,
                  a.errors == 0, b.errors == 0, !a.capped, !b.capped else { return nil }
            return a.reads != b.reads || a.updates != b.updates || a.changes != b.changes ||
                a.minBytes != b.minBytes || a.maxBytes != b.maxBytes
        }
    }

    public let countsMatch: Bool
    public let legacy: Bool
    public let differentFamily: Bool
    public let interrupted: Bool
    public let rows: [Row]

    public init(before: Lab.Report, after: Lab.Report) {
        legacy = before.schemaVersion == 1 || after.schemaVersion == 1
        differentFamily = before.family != after.family
        interrupted = before.interrupted || after.interrupted
        countsMatch = Self.inventory(before, legacy: legacy) == Self.inventory(after, legacy: legacy)
        guard !legacy, !differentFamily else { rows = []; return }
        let a = Self.index(before), b = Self.index(after)
        let bothComplete = before.outcome == .complete && after.outcome == .complete
        rows = Set(a.keys).union(b.keys).sorted().map { key in
            let left = a[key] ?? [], right = b[key] ?? []
            let ambiguous = left.count > 1 || right.count > 1
            // Build 13 included a baseline read for dual-mode channels. Build 14 subscribes directly.
            let changedStrategy = before.schemaVersion != after.schemaVersion &&
                left.first?.readable == true && left.first?.canNotify == true
            return Row(id: key, before: ambiguous ? nil : left.first, after: ambiguous ? nil : right.first,
                       ambiguous: ambiguous, comparableWindow: bothComplete && !changedStrategy)
        }
    }

    private static func legacyKind(_ kind: Lab.Profile.Kind) -> Lab.Profile.Kind {
        switch kind {
        case .cycling, .navigation, .shortCode, .longCode: return .other
        default: return kind
        }
    }

    /// A sorted multiset, preserving even identical entries in the two build 12 examples.
    private static func inventory(_ report: Lab.Report, legacy: Bool) -> [String] {
        report.profiles.map { profile in
            let kind = legacy ? legacyKind(profile.kind) : profile.kind
            return "\(kind.rawValue)/\(profile.characteristics)/\(profile.readable)/\(profile.canNotify)"
        }.sorted()
    }

    private static func index(_ report: Lab.Report) -> [String: [Lab.Channel]] {
        var result: [String: [Lab.Channel]] = [:]
        let groups = Dictionary(grouping: report.profiles.compactMap(\.tag), by: { $0 })
        for service in report.profiles {
            guard let tag = service.tag else { continue }
            for item in service.channels ?? [] {
                let key = String(format: "%08X / %08X", tag, item.tag)
                result[key, default: []].append(item)
                if groups[tag]?.count != 1 { result[key, default: []].append(item) }
            }
        }
        return result
    }
}
