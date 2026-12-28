// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation
import XCTest
@testable import OpenCfMotoCore

final class RideTimelineTests: XCTestCase {
    private let start: Int64 = 1_700_001_234_567
    private let degrees = 180 / (Double.pi * 6_371_000)

    private func leg(_ speeds: [Float], step: Int64 = 1000) -> Trip {
        var meters = 0.0
        var points: [TripPoint] = []
        var moving: Int64 = 0
        for (i, speed) in speeds.enumerated() {
            if i > 0 {
                meters += Double(speed + speeds[i - 1]) / 2 * Double(step) / 1000
                if speed >= TripRecorder.minMovingSpeedMs { moving += step }
            }
            points.append(TripPoint(lat: meters * degrees, lon: 25.12345, timeMs: start + Int64(i) * step, speedMs: speed))
        }
        return Trip(id: "private-id", start: start, end: points.last?.timeMs ?? start,
                    distanceMeters: meters, movingTimeMs: moving, maxSpeedMs: speeds.max() ?? 0, points: points)
    }

    func testStoppingIntervalCountsForBrakingButNotForMovingTime() async throws {
        let trip = leg([3, 6, 9, 6, 3, 0, 0, 0])
        let report = try await RideAnalytics.analyze([trip])
        XCTAssertEqual(report.analyzedMotionMs, 4000)
        XCTAssertEqual(report.motionCoveragePercent, 100)
        XCTAssertEqual(report.rapidChangeMs, 4000)
        let trace = try await RideTimeline.build(trip)
        XCTAssertEqual(trace.events.map(\.kind), [.acceleration, .deceleration])
        XCTAssertEqual(trace.events.map(\.elapsedMs), [2000, 4000])
        XCTAssertEqual(trace.events.map(\.sampleIndex), [2, 4])
        XCTAssertEqual(trace.nearest(to: 2.1), 2)
        XCTAssertEqual(trace.nearest(to: 99), 7)
        XCTAssertNil(trace.nearest(to: .nan))
        let fast = leg([8, 8, 8, 8, 8, 2, 0], step: 500)
        let fastReport = try await RideAnalytics.analyze([fast])
        XCTAssertEqual(fastReport.analyzedMotionMs, 2500)
    }

    func testRareChangesRemainVisibleOnLongRideAndThresholdTrialIsIsolated() async throws {
        let trip = leg([6, 9, 12, 12, 14, 16] + Array(repeating: 16, count: 1000))
        let report = try await RideAnalytics.analyze([trip])
        let trace = try await RideTimeline.build(trip)
        XCTAssertEqual(report.rapidAccelerations, 1)
        XCTAssertEqual(report.rapidChangeMs, 2000)
        XCTAssertLessThan(try XCTUnwrap(report.smoothTimePercent), 100)
        XCTAssertEqual(trace.events.count, 1)
        XCTAssertEqual(trace.accelerationsAt2Mps2, 2)
        XCTAssertEqual(trace.samples[2].accelerationMps2, 3)
    }

    func testSignedTurnConfirmationMatchesAggregateAndOriginalPoint() async throws {
        for sign in [1.0, -1.0] {
            var trip = leg(Array(repeating: 20, count: 11))
            for i in trip.points.indices {
                let angle = Double(i) * 0.2
                trip.points[i].lat = 100 * sin(angle) * degrees
                trip.points[i].lon = -sign * 100 * cos(angle) * degrees
            }
            let trace = try await RideTimeline.build(trip)
            let report = try await RideAnalytics.analyze([trip])
            XCTAssertEqual(report.turns, trace.events.count)
            XCTAssertEqual(trace.events.map(\.kind), [sign > 0 ? .right : .left])
            let sample = trace.samples[try XCTUnwrap(trace.events.first?.sampleIndex)]
            XCTAssertEqual(sample.pointIndex, 6)
            XCTAssertEqual(try XCTUnwrap(sample.gpsLeanDegrees), 22 * sign, accuracy: 0.5)
        }
    }

    func testOptInExportAllowlistAndPhoneGaps() async throws {
        var trip = leg([6, 9, 12, 12, 12])
        let motion = try XCTUnwrap(RideMotionReading(rollDegrees: 4, forwardMps2: 1, yawDegreesPerSecond: 2))
        trip.points[1].motion = motion
        trip.points[3].motion = motion
        let trace = try await RideTimeline.build(trip)
        let report = try await RideAnalytics.analyze([trip])
        XCTAssertEqual(report.phoneMotionFixes, 2)
        XCTAssertEqual(report.totalFixes, 5)
        let plot = try await RideChannel.roll.plot(trace.samples)
        XCTAssertEqual(plot.map(\.series), [1, 2])
        let data = try trace.exportJSON()
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(Set(json.keys), ["source", "samples", "events", "phoneMotionFixes", "accelerationsAt2Mps2"])
        let samples = try XCTUnwrap(json["samples"] as? [[String: Any]])
        XCTAssertEqual(samples.first?["elapsedMs"] as? Int, 0)
        XCTAssertEqual(Set(samples[1].keys), ["elapsedMs", "speedKmh", "accelerationMps2", "phoneMotion", "segment"])
        let text = String(decoding: data, as: UTF8.self)
        for forbidden in [trip.id, String(start), "25.12345", "lat", "lon", "pointIndex"] {
            XCTAssertFalse(text.contains(forbidden))
        }
    }

    func testTimelineAndChartBreakOnInvalidFixAndRetainExtrema() async throws {
        var trip = leg(Array(repeating: 10, count: 4000))
        trip.points[10].lat = .nan
        trip.points[101].speedMs = 12
        trip.points[301].timeMs = trip.points[300].timeMs
        trip.points[302].timeMs += 5000
        let trace = try await RideTimeline.build(trip)
        XCTAssertEqual(trace.samples[10].pointIndex, 11)
        XCTAssertNil(trace.samples[10].accelerationMps2)
        let plot = try await RideChannel.speed.plot(trace.samples)
        XCTAssertLessThanOrEqual(plot.count, 960)
        XCTAssertEqual(try XCTUnwrap(plot.map(\.value).max()), 43.2, accuracy: 0.01)
        XCTAssertGreaterThan(Set(plot.map(\.series)).count, 1)
        let empty = try await RideTimeline.build(leg([]))
        XCTAssertNil(empty.nearest(to: 0))
    }
}
