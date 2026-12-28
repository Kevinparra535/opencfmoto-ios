// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation

/// Processed device motion. Axes stay in the device frame even if iOS rotates its interface.
/// Raw samples are transient. Gravity and user acceleration in g, rotation in rad/s.
public struct RideMotionFrame: Sendable {
    public let timeMs: Int64
    public let gravity: SIMD3<Double>
    public let acceleration: SIMD3<Double>
    public let rotation: SIMD3<Double>

    public init(timeMs: Int64, gravity: SIMD3<Double>, acceleration: SIMD3<Double>, rotation: SIMD3<Double>) {
        self.timeMs = timeMs
        self.gravity = gravity
        self.acceleration = acceleration
        self.rotation = rotation
    }
}

private typealias Axis = SIMD3<Double>

private func dot(_ a: Axis, _ b: Axis) -> Double {
    a.x * b.x + a.y * b.y + a.z * b.z
}

/// Optional, phone-derived channels at one GPS fix. Positive roll and yaw point right.
public struct RideMotionReading: Codable, Sendable, Equatable {
    public let rollDegrees: Double
    public let forwardMps2: Double
    public let yawDegreesPerSecond: Double

    public init?(rollDegrees: Double, forwardMps2: Double, yawDegreesPerSecond: Double) {
        guard abs(rollDegrees) <= 75, abs(forwardMps2) <= 25, abs(yawDegreesPerSecond) <= 180 else { return nil }
        self.rollDegrees = rollDegrees
        self.forwardMps2 = forwardMps2
        self.yawDegreesPerSecond = yawDegreesPerSecond
    }
}

public struct RideMount: Sendable {
    private let down: Axis
    private let forward: Axis
    private let right: Axis

    /// Bike upright, screen facing the rider. A flat phone gives no usable forward axis.
    public init?(stationary frames: [RideMotionFrame]) {
        guard frames.count >= 15, let first = frames.first, let last = frames.last,
              Double(last.timeMs) - Double(first.timeMs) >= 1800 else { return nil }
        var sum = Axis.zero
        var previous: Int64?
        for frame in frames {
            if let previous {
                let dt = Double(frame.timeMs) - Double(previous)
                guard dt > 0, dt <= 350 else { return nil }
            }
            previous = frame.timeMs
            guard (0.95...1.05).contains(dot(frame.gravity, frame.gravity)),
                  dot(frame.gravity, first.gravity) > 0.997,
                  dot(frame.acceleration, frame.acceleration) < 0.0064,
                  dot(frame.rotation, frame.rotation) < 0.01 else { return nil }
            sum += frame.gravity
        }
        let d = sum / sqrt(dot(sum, sum))
        let front = Axis(0, 0, -1) + d * d.z
        let length = sqrt(dot(front, front))
        guard length >= 0.45 else { return nil }
        down = d
        forward = front / length
        right = Axis(-d.y, d.x, 0) / length
    }

    public func reading(_ frame: RideMotionFrame) -> RideMotionReading? {
        let g = frame.gravity
        guard (0.95...1.05).contains(dot(g, g)), dot(g, down) > 0, abs(dot(g, forward)) <= 0.5 else { return nil }
        return RideMotionReading(
            rollDegrees: atan2(dot(g, right), dot(g, down)) * 180 / .pi,
            forwardMps2: dot(frame.acceleration, forward) * 9.80665,
            yawDegreesPerSecond: dot(frame.rotation, g) * 180 / .pi)
    }
}

/// A bounded buffer supports delayed batches of GPS fixes. Do not carry the last value through a gap.
public struct RideMotionBuffer: Sendable {
    private var samples: [(Int64, RideMotionReading)] = []
    public init() {}

    public mutating func append(_ sample: RideMotionReading, at ms: Int64) {
        if let last = samples.last, ms <= last.0 { return }
        samples.append((ms, sample))
        if samples.count > 120 { samples.removeFirst(samples.count - 120) }
    }

    public func atFix(_ ms: Int64) -> RideMotionReading? {
        var count = 0
        var sum = Axis.zero
        var last = Double(ms)
        for (time, value) in samples.reversed() where time <= ms {
            guard Double(ms) - Double(time) <= 600, last - Double(time) <= 250 else { break }
            sum += Axis(value.rollDegrees, value.forwardMps2, value.yawDegreesPerSecond)
            last = Double(time)
            count += 1
        }
        guard count >= 3 else { return nil }
        let mean = sum / Double(count)
        return RideMotionReading(rollDegrees: (mean.x * 10).rounded() / 10,
                                 forwardMps2: (mean.y * 100).rounded() / 100,
                                 yawDegreesPerSecond: (mean.z * 10).rounded() / 10)
    }
}
