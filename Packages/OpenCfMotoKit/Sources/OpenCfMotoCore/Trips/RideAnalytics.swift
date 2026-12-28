// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation

/// An aggregate with no route, dates, location, bike or trip identifiers.
/// A missing count means there were too few usable samples to tell.
public struct RideReport: Sendable, Equatable, Encodable {
    public let source = "roadtrip.phone-gps.v2"
    public let tripCount: Int
    public let distanceMeters: Double
    public let movingTimeMs: Int64
    public let elapsedMs: Int64
    public let averageKmh: Int?
    public let maximumKmh: Int?
    public let rapidAccelerations: Int?
    public let rapidDecelerations: Int?
    public let leftTurns: Int?
    public let rightTurns: Int?
    public let estimatedPeakLeanDegrees: Int?
    public let analyzedTrips: Int
    public let analyzedMotionMs: Int64
    public let motionCoveragePercent: Int?
    public let smoothTimePercent: Double?
    public let rapidChangeMs: Int64
    public let phoneMotionFixes: Int
    public let totalFixes: Int
    public let tripsWithCourse: Int

    public var turns: Int? {
        guard let leftTurns, let rightTurns else { return nil }
        return leftTurns + rightTurns
    }

    /// Explicit allowlist: share summaries only. No trip serialization, disk writes or logging.
    public func exportJSON() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(self)
    }
}

public enum RideAnalytics {
    /// A non-actor-isolated async operation so the UI can cancel long histories on period changes.
    /// Only one filter per leg, no concatenation of tracks or events across recordings.
    public static func analyze(_ trips: [Trip]) async throws -> RideReport {
        var distance = 0.0
        var moving: Int64 = 0
        var elapsed: Int64 = 0
        var maximum: Int?
        var up = 0, down = 0, left = 0, right = 0
        var usable: Int64 = 0, observed: Int64 = 0, abrupt: Int64 = 0
        var goodSpeed = 0, goodCourse = 0
        var peak: Double?
        var phoneFixes = 0, fixes = 0
        for trip in trips {
            try Task.checkCancellation()
            if trip.distanceMeters.isFinite, trip.distanceMeters >= 0,
               (distance + trip.distanceMeters).isFinite {
                distance += trip.distanceMeters
            }
            let duration = trip.end.subtractingReportingOverflow(trip.start)
            if !duration.overflow { elapsed = add(elapsed, duration.partialValue) }
            moving = add(moving, trip.movingTimeMs)
            if (0...100).contains(trip.maxSpeedMs) { maximum = max(maximum ?? 0, trip.maxKmh) }

            var filter = RideDynamics()
            for (index, point) in trip.points.enumerated() {
                if index.isMultiple(of: 512) { try Task.checkCancellation() }
                fixes += 1
                if point.motion != nil { phoneFixes += 1 }
                filter.ingest(point)
            }
            observed = add(observed, max(trip.movingTimeMs, filter.observedMs))
            let credited = min(trip.movingTimeMs, filter.usableMs)
            guard credited > 0 else { continue }
            goodSpeed += 1
            usable = add(usable, credited)
            abrupt = add(abrupt, min(credited, filter.abruptMs))
            up += filter.accelerations
            down += filter.decelerations
            guard filter.turnWindows > 0 else { continue }
            goodCourse += 1
            left += filter.left
            right += filter.right
            if let degrees = filter.peakDegrees { peak = max(peak ?? 0, degrees) }
        }
        try Task.checkCancellation()
        let coverage = observed > 0 ? min(1, Double(usable) / Double(observed)) : nil
        let smooth: Double?
        if usable >= 60_000, (coverage ?? 0) >= 0.8 {
            smooth = 100 * (1 - Double(abrupt) / Double(usable))
        } else {
            smooth = nil
        }
        let average = moving > 0 ? distance / (Double(moving) / 1000) * 3.6 : nil
        return RideReport(
            tripCount: trips.count, distanceMeters: distance, movingTimeMs: moving, elapsedMs: elapsed,
            averageKmh: average.map { Int(AppJavaNumber.d2i($0)) }, maximumKmh: maximum,
            rapidAccelerations: goodSpeed > 0 ? up : nil, rapidDecelerations: goodSpeed > 0 ? down : nil,
            leftTurns: goodCourse > 0 ? left : nil, rightTurns: goodCourse > 0 ? right : nil,
            estimatedPeakLeanDegrees: peak.map { Int($0.rounded()) },
            analyzedTrips: goodSpeed, analyzedMotionMs: usable,
            motionCoveragePercent: coverage.map { Int(($0 * 100).rounded(.down)) },
            smoothTimePercent: smooth, rapidChangeMs: abrupt, phoneMotionFixes: phoneFixes, totalFixes: fixes,
            tripsWithCourse: goodCourse)
    }

    static func add(_ total: Int64, _ value: Int64) -> Int64 {
        let result = total.addingReportingOverflow(max(0, value))
        return result.overflow ? .max : result.partialValue
    }
}
