// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation
import XCTest
@testable import OpenCfMotoCore

final class RideAnalyticsTests: XCTestCase {
    private let base: Int64 = 1_700_000_000_000
    private let degrees = 180 / (Double.pi * 6_371_000)

    private func leg(_ points: [TripPoint], start: Int64? = nil, moving: Int64? = nil,
                     meters: Double = 1000) -> Trip {
        let ms = moving ?? (Int64(max(0, points.count - 1)) * 1000)
        let time = start ?? base
        return Trip(id: String(time), start: time, end: time + ms + 5000,
                    distanceMeters: meters, movingTimeMs: ms, maxSpeedMs: points.map(\.speedMs).max() ?? 0,
                    points: points)
    }

    private func straight(_ speeds: [Float], step: Int64 = 1000) -> [TripPoint] {
        var meters = 0.0
        return speeds.enumerated().map { i, speed in
            if i > 0 { meters += Double(speed + speeds[i - 1]) / 2 * Double(step) / 1000 }
            return TripPoint(lat: meters * degrees, lon: 0, timeMs: base + Int64(i) * step, speedMs: speed)
        }
    }

    /// Circle of radius 100 m at 20 m/s. Lateral acceleration = 4 m/s² or ~22° equivalent.
    private func arc(direction: Double, phase: Double = 0) -> [TripPoint] {
        (0...10).map { i in
            let theta = phase + Double(i) * 0.2
            return TripPoint(lat: 100 * sin(theta) * degrees, lon: -direction * 100 * cos(theta) * degrees,
                             timeMs: base + Int64(i) * 1000, speedMs: 20)
        }
    }

    func testSustainedEventsUseHysteresisAndOnlyCountOnce() async throws {
        let points = straight([5, 8, 11, 13, 16, 19, 19, 15, 11, 9, 6, 6, 9, 12])
        let report = try await RideAnalytics.analyze([leg(points)])
        XCTAssertEqual(report.rapidAccelerations, 2)
        XCTAssertEqual(report.rapidDecelerations, 1)
        XCTAssertEqual(report.turns, 0)
        XCTAssertNil(report.estimatedPeakLeanDegrees)
        XCTAssertNil(report.smoothTimePercent)
        XCTAssertEqual(report.motionCoveragePercent, 100)
    }

    func testLeftRightCurvesAndHeadingWrapAreNotDoubleCounted() async throws {
        let right = leg(arc(direction: 1, phase: .pi - 1))
        let left = leg(arc(direction: -1, phase: -1), start: base + 80_000)
        let report = try await RideAnalytics.analyze([left, right])
        XCTAssertEqual(report.leftTurns, 1)
        XCTAssertEqual(report.rightTurns, 1)
        XCTAssertEqual(report.turns, 2)
        XCTAssertEqual(report.estimatedPeakLeanDegrees, 22)
        XCTAssertEqual(report.tripsWithCourse, 2)
    }

    func testBriefLateralDriftNeedsCorroborationButSustainedBendsRemain() async throws {
        // A straight road with 6 m of lateral GPS drift produces two apparent ~17° changes.
        var points = straight(Array(repeating: 20, count: 9))
        let drift: [Double] = [6, 0, -6, -6, -6, 0, 6, 6, 6]
        for i in points.indices { points[i].lon += drift[i] * degrees }
        let report = try await RideAnalytics.analyze([leg(points)])
        XCTAssertEqual(report.turns, 0)
        XCTAssertNil(report.estimatedPeakLeanDegrees)

        // Radius 150 m at the same speed gives ~15° over successive chords.
        let bend = points.indices.map { i -> TripPoint in
            let theta = Double(i) * 20 / 150
            return TripPoint(lat: 150 * sin(theta) * degrees, lon: -150 * cos(theta) * degrees,
                             timeMs: points[i].timeMs, speedMs: 20)
        }
        let confirmed = try await RideAnalytics.analyze([leg(bend)])
        XCTAssertEqual(confirmed.rightTurns, 1)
        XCTAssertEqual(confirmed.estimatedPeakLeanDegrees, 15)
        let shortStrong = try await RideAnalytics.analyze([leg(Array(arc(direction: -1).prefix(7)))])
        XCTAssertEqual(shortStrong.leftTurns, 1)
    }

    func testAntimeridianDoesNotCreateAGapOrCorner() async throws {
        let points = (0...16).map { i -> TripPoint in
            let lon = 179.999 + Double(i) * 20 * degrees
            return TripPoint(lat: 0, lon: lon > 180 ? lon - 360 : lon,
                             timeMs: base + Int64(i) * 1000, speedMs: 20)
        }
        let report = try await RideAnalytics.analyze([leg(points)])
        XCTAssertEqual(report.motionCoveragePercent, 100)
        XCTAssertEqual(report.turns, 0)
    }

    func testNoInferredEventsAtRestOrLowSpeed() async throws {
        let stopped = try await RideAnalytics.analyze([leg(straight([0, 0.3, 0, 0.7]), moving: 0)])
        XCTAssertNil(stopped.motionCoveragePercent)
        XCTAssertNil(stopped.averageKmh)
        XCTAssertNil(stopped.rapidAccelerations)
        let slow = try await RideAnalytics.analyze([leg(straight([3, 3, 3, 3, 3, 3, 3, 3]))])
        XCTAssertEqual(slow.rapidAccelerations, 0)
        XCTAssertNil(slow.turns)
        XCTAssertNil(slow.estimatedPeakLeanDegrees)
    }

    func testSpikeInvalidCoordinateTeleportOrBadClockCannotConfirmEvent() async throws {
        let single = try await RideAnalytics.analyze([leg(straight([10, 10, 17, 10, 10]))])
        XCTAssertEqual(single.rapidAccelerations, 0)
        XCTAssertEqual(single.rapidDecelerations, 0)
        let original = straight([10, 13, 16, 19])
        for edit in 0...7 {
            var points = original
            switch edit {
            case 0: points[2].lat = .nan
            case 1: points[2].lon = 91
            case 2: points[2].timeMs = points[1].timeMs
            case 3: points[2].timeMs = base - 100
            case 4: points[2].speedMs = .infinity
            case 5: points[2].speedMs = -1
            case 6: points[2].lat = 91
            default:
                points[1].timeMs = .min
                points[2].timeMs = .max
            }
            let report = try await RideAnalytics.analyze([leg(points)])
            XCTAssertNil(report.rapidAccelerations, "case \(edit)")
            XCTAssertNil(report.turns)
        }
    }

    func testMovingGapAndLegBoundariesBreakEvents() async throws {
        var points = straight([8, 8, 8, 11, 11, 14, 14, 14])
        for i in 4..<points.count { points[i].timeMs += 30_000 }
        let gap = try await RideAnalytics.analyze([leg(points, moving: 6000)])
        XCTAssertEqual(gap.rapidAccelerations, 0)
        XCTAssertEqual(gap.analyzedMotionMs, 6000)
        XCTAssertEqual(gap.motionCoveragePercent, 16)
        let split = try await RideAnalytics.analyze([leg(straight([8, 11])), leg(straight([11, 14]))])
        XCTAssertNil(split.rapidAccelerations)
        XCTAssertEqual(split.analyzedTrips, 0)
    }

    func testRapidSamplesAndSmoothTimeAreBasedOnFixTime() async throws {
        let speeds: [Float] = [5, 6.5, 8, 9.5, 11] + Array(repeating: 11, count: 116)
        let good = leg(straight(speeds, step: 500), moving: 60_000)
        let report = try await RideAnalytics.analyze([good])
        XCTAssertEqual(report.rapidAccelerations, 1)
        XCTAssertEqual(report.analyzedMotionMs, 60_000)
        XCTAssertEqual(try XCTUnwrap(report.smoothTimePercent), 96.66667, accuracy: 0.0001)
        let partial = try await RideAnalytics.analyze([good, leg([], moving: 30_000)])
        XCTAssertEqual(partial.tripCount, 2)
        XCTAssertEqual(partial.analyzedTrips, 1)
        XCTAssertEqual(partial.motionCoveragePercent, 66)
        XCTAssertNil(partial.smoothTimePercent)
    }

    func testWeightedSummaryPreservesSavedStatsAndUnknownValues() async throws {
        let a = leg(straight([10, 10, 10]), moving: 100_000, meters: 1000)
        let b = leg(straight([20, 20, 20]), moving: 300_000, meters: 6000)
        let report = try await RideAnalytics.analyze([a, b])
        XCTAssertEqual(report.averageKmh, 63)
        XCTAssertEqual(report.maximumKmh, 72)
        XCTAssertEqual(report.distanceMeters, 7000)
        XCTAssertEqual(report.elapsedMs, 410_000)
        XCTAssertEqual(report.movingTimeMs, 400_000)
        let empty = try await RideAnalytics.analyze([])
        XCTAssertNil(empty.averageKmh)
        XCTAssertNil(empty.maximumKmh)
        XCTAssertNil(empty.turns)
        XCTAssertNil(empty.rapidDecelerations)
    }

    func testSummarySharingHasNoTrackOrIdentifiers() async throws {
        var trip = leg(arc(direction: 1))
        trip.id = "private-ride"
        let report = try await RideAnalytics.analyze([trip])
        let json = try report.exportJSON()
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: json) as? [String: Any])
        XCTAssertEqual(object["source"] as? String, "roadtrip.phone-gps.v2")
        XCTAssertEqual(object["rightTurns"] as? Int, 1)
        XCTAssertTrue(Set(object.keys).isSubset(of: [
            "source", "tripCount", "distanceMeters", "movingTimeMs", "elapsedMs", "averageKmh",
            "maximumKmh", "rapidAccelerations", "rapidDecelerations", "leftTurns", "rightTurns",
            "estimatedPeakLeanDegrees", "analyzedTrips", "analyzedMotionMs", "motionCoveragePercent",
            "smoothTimePercent", "tripsWithCourse", "rapidChangeMs", "phoneMotionFixes", "totalFixes"
        ]))
        let text = String(decoding: json, as: UTF8.self)
        XCTAssertFalse(text.contains(trip.id))
        XCTAssertFalse(text.contains(String(base)))
    }

    func testLocalPeriodsAreHalfOpenAndSkipEmptyPeriods() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "America/Bogota"))
        calendar.firstWeekday = 2
        let anchor = try XCTUnwrap(calendar.date(from: DateComponents(year: 2024, month: 1, day: 1)))
        let ms = Int64(anchor.timeIntervalSince1970 * 1000)
        let hour: Int64 = 3_600_000
        let values = [ms - 1, ms, ms + 4 * hour, ms + 24 * hour, ms + 24 * 7 * hour,
                      ms + 24 * 60 * hour, ms + 24 * 366 * hour]
        let rides = values.map { leg([], start: $0, moving: 6000) }
        for (period, count) in [(RidePeriod.day, 2), (.week, 3), (.month, 4), (.year, 5)] {
            let group = try XCTUnwrap(period.history(rides, containing: anchor, calendar: calendar))
            XCTAssertEqual(group.trips.count, count)
            XCTAssertEqual(group.bins.reduce(0) { $0 + $1.distanceKm }, Double(count))
            XCTAssertEqual(group.previous, TripFormat.date(ms - 1))
            XCTAssertEqual(group.next, TripFormat.date(values[count + 1]))
        }
    }

    func testDaylightSavingKeepsBothRepeatedHours() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "America/New_York"))
        for (month, day, hours) in [(3, 10, 23), (11, 3, 25)] {
            let start = try XCTUnwrap(calendar.date(from: DateComponents(year: 2024, month: month, day: day)))
            let trips = (0..<hours).map { index in
                leg([], start: Int64(start.addingTimeInterval(Double(index) * 3600).timeIntervalSince1970 * 1000))
            }
            let dayHistory = try XCTUnwrap(RidePeriod.day.history(trips, containing: start, calendar: calendar))
            XCTAssertEqual(dayHistory.bins.count, hours)
            XCTAssertTrue(dayHistory.bins.allSatisfy { $0.distanceKm == 1 })
        }
    }

    func testCancellationDoesNotDeliverStaleReport() async {
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await RideAnalytics.analyze([])
        }
        do {
            _ = try await task.value
            XCTFail("Cancelled analysis returned a report")
        } catch {
            XCTAssertTrue(error is CancellationError)
        }
    }
}
