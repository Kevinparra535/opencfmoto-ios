// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation

public enum RideEventKind: String, Encodable, Sendable, CaseIterable {
    case acceleration, deceleration, left, right
}

public struct RideEvent: Encodable, Sendable {
    public let kind: RideEventKind
    /// Index in samples at confirmation. Not the start, apex or a brake switch reading.
    public let sampleIndex: Int
    public let elapsedMs: Int64
}

public struct RideSample: Encodable, Sendable {
    /// For the map only. Never encode trip points, absolute dates or location.
    public let pointIndex: Int
    public let elapsedMs: Int64
    public let speedKmh: Double
    public let accelerationMps2: Double?
    public let gpsLeanDegrees: Double?
    public let phoneMotion: RideMotionReading?
    public let segment: Int
    private enum CodingKeys: String, CodingKey {
        case elapsedMs, speedKmh, accelerationMps2, gpsLeanDegrees, phoneMotion, segment
    }
}

/// An opt-in export distinct from the period summary. Every time is relative to the first valid fix.
public struct RideTimeline: Encodable, Sendable {
    public let source = "roadtrip.phone-trace.v1"
    public let samples: [RideSample]
    public let events: [RideEvent]
    public let phoneMotionFixes: Int
    // Counterfactuals for comparing paired rides. They never feed the summary, chart or markers.
    public let accelerationsAt2Mps2: Int?
    public let turnsAt15Degrees: Int?

    public static func build(_ trip: Trip) async throws -> RideTimeline {
        var filter = RideDynamics()
        var alternative = RideDynamics(accelerationThreshold: 2, turnThreshold: 15)
        var samples: [RideSample] = []
        var events: [RideEvent] = []
        var start: Int64?
        var segment = 0, phoneFixes = 0
        samples.reserveCapacity(trip.points.count)
        for (index, point) in trip.points.enumerated() {
            if index.isMultiple(of: 512) { try Task.checkCancellation() }
            guard (-90...90).contains(point.lat), (-180...180).contains(point.lon),
                  (0...100).contains(point.speedMs) else {
                filter.ingest(point)
                alternative.ingest(point)
                segment += 1
                continue
            }
            let diff = point.timeMs.subtractingReportingOverflow(start ?? point.timeMs)
            let ms = diff.partialValue
            guard !diff.overflow, ms >= 0, ms > (samples.last?.elapsedMs ?? -1) else {
                filter.breakSequence()
                alternative.breakSequence()
                segment += 1
                continue
            }
            if start == nil { start = point.timeMs }
            if let last = samples.last, ms - last.elapsedMs > 2500 { segment += 1 }
            filter.ingest(point)
            alternative.ingest(point)
            if point.motion != nil { phoneFixes += 1 }
            for kind in filter.newEvents {
                events.append(RideEvent(kind: kind, sampleIndex: samples.count, elapsedMs: ms))
            }
            samples.append(RideSample(pointIndex: index, elapsedMs: ms,
                                      speedKmh: Double(point.speedMs) * 3.6,
                                      accelerationMps2: filter.accelerationMps2,
                                      gpsLeanDegrees: filter.courseLeanDegrees,
                                      phoneMotion: point.motion, segment: segment))
        }
        try Task.checkCancellation()
        let valid = alternative.usableMs > 0 && trip.movingTimeMs > 0
        return RideTimeline(samples: samples, events: valid ? events : [], phoneMotionFixes: phoneFixes,
                            accelerationsAt2Mps2: valid ? alternative.accelerations : nil,
                            turnsAt15Degrees: valid && alternative.turnWindows > 0 ? alternative.left + alternative.right : nil)
    }

    public func exportJSON() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(self)
    }

    /// Resolve a chart selection using the original samples, even when only extrema are plotted.
    public func nearest(to seconds: Double) -> Int? {
        guard !samples.isEmpty, seconds.isFinite else { return nil }
        let ms = seconds * 1000
        var lo = 0, hi = samples.count
        while lo < hi {
            let mid = (lo + hi) / 2
            if Double(samples[mid].elapsedMs) < ms { lo = mid + 1 } else { hi = mid }
        }
        if lo == samples.count { return lo - 1 }
        if lo > 0, ms - Double(samples[lo - 1].elapsedMs) < Double(samples[lo].elapsedMs) - ms { return lo - 1 }
        return lo
    }
}

public enum RideChannel: Sendable, CaseIterable {
    case speed, acceleration, lean, roll, forward, yaw

    public var needsMount: Bool {
        switch self {
        case .roll, .forward, .yaw: return true
        default: return false
        }
    }

    public func value(_ sample: RideSample) -> Double? {
        switch self {
        case .speed: return sample.speedKmh
        case .acceleration: return sample.accelerationMps2
        case .lean: return sample.gpsLeanDegrees
        case .roll: return sample.phoneMotion?.rollDegrees
        case .forward: return sample.phoneMotion?.forwardMps2
        case .yaw: return sample.phoneMotion?.yawDegreesPerSecond
        }
    }

    public struct PlotPoint: Identifiable, Sendable {
        public let id: Int
        public let seconds: Double
        public let value: Double
        public let series: Int
    }

    /// Preserve local minima and maxima with a bounded cost for Swift Charts. A separate
    /// series keeps the renderer from interpolating over missing GPS or sensor data.
    public func plot(_ samples: [RideSample]) async throws -> [PlotPoint] {
        var result: [PlotPoint] = []
        let size = max(1, (samples.count + 239) / 240)
        var previous: RideSample?
        var series = 0
        for first in stride(from: 0, to: samples.count, by: size) {
            try Task.checkCancellation()
            var low: PlotPoint?, high: PlotPoint?, start: PlotPoint?, end: PlotPoint?
            for i in first..<min(first + size, samples.count) {
                let sample = samples[i]
                guard let y = value(sample), y.isFinite else {
                    if needsMount { previous = nil }
                    continue
                }
                if let previous, previous.segment == sample.segment,
                   sample.elapsedMs - previous.elapsedMs <= (self == .lean ? 4200 : 2500) {
                    // Same continuous series.
                } else { series += 1 }
                previous = sample
                let p = PlotPoint(id: i, seconds: Double(sample.elapsedMs) / 1000, value: y, series: series)
                if start == nil { start = p }
                end = p
                if y < (low?.value ?? .infinity) { low = p }
                if y > (high?.value ?? -.infinity) { high = p }
            }
            for p in [start, low, high, end].compactMap({ $0 }).sorted(by: { $0.id < $1.id }) {
                if result.last?.id != p.id { result.append(p) }
            }
        }
        return result
    }
}
