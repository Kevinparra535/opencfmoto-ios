// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation
import XCTest
@testable import OpenCfMotoCore

final class RideMotionTests: XCTestCase {
    private func stationary(_ g: SIMD3<Double>, acceleration: SIMD3<Double> = .zero,
                            rotation: SIMD3<Double> = .zero) -> [RideMotionFrame] {
        (0...20).map { i in
            RideMotionFrame(timeMs: Int64(i) * 100, gravity: g, acceleration: acceleration, rotation: rotation)
        }
    }

    func testMountRotationAndUnits() throws {
        for down: SIMD3<Double> in [.init(0, -1, 0), .init(1, 0, 0), .init(-1, 0, 0)] {
            let mount = try XCTUnwrap(RideMount(stationary: stationary(down)))
            let right = SIMD3<Double>(-down.y, down.x, 0)
            for sign in [-1.0, 1.0] {
                let gravity = down * cos(Double.pi / 6) + right * (0.5 * sign)
                let sample = RideMotionFrame(timeMs: 3000, gravity: gravity, acceleration: .init(0, 0, -0.25),
                                             rotation: gravity * (Double.pi / 4 * sign))
                let reading = try XCTUnwrap(mount.reading(sample))
                XCTAssertEqual(reading.rollDegrees, 30 * sign, accuracy: 1e-6)
                XCTAssertEqual(reading.forwardMps2, 2.45166, accuracy: 0.0001)
                XCTAssertEqual(reading.yawDegreesPerSecond, 45 * sign, accuracy: 1e-6)
            }
        }
    }

    func testPitchedPhoneAndCalibrationRejections() throws {
        let gravity = SIMD3<Double>(0, -0.8, -0.6)
        let mount = try XCTUnwrap(RideMount(stationary: stationary(gravity)))
        let frame = RideMotionFrame(timeMs: 1, gravity: gravity, acceleration: .init(0, 0.06, -0.08), rotation: .zero)
        let reading = try XCTUnwrap(mount.reading(frame))
        XCTAssertEqual(reading.rollDegrees, 0, accuracy: 1e-6)
        XCTAssertEqual(reading.forwardMps2, 0.980665, accuracy: 1e-6)
        XCTAssertNil(RideMount(stationary: stationary(.init(0, 0, -1))))
        XCTAssertNil(RideMount(stationary: Array(stationary(gravity).prefix(17))))
        XCTAssertNil(RideMount(stationary: stationary(gravity, acceleration: .init(0.2, 0, 0))))
        XCTAssertNil(RideMount(stationary: stationary(gravity, rotation: .init(0.3, 0, 0))))
        XCTAssertNil(RideMount(stationary: stationary(.init(.nan, -1, 0))))
        XCTAssertNil(RideMount(stationary: stationary(gravity).filter { $0.timeMs < 650 || $0.timeMs > 1200 }))
        XCTAssertNil(mount.reading(RideMotionFrame(timeMs: 2, gravity: -gravity, acceleration: .zero, rotation: .zero)))
    }

    func testNoStaleFutureSparseOrDuplicateReadings() throws {
        var buffer = RideMotionBuffer()
        for i in 0...5 {
            let reading = try XCTUnwrap(RideMotionReading(rollDegrees: Double(i), forwardMps2: 0, yawDegreesPerSecond: 0))
            buffer.append(reading, at: Int64(i) * 100)
            buffer.append(reading, at: Int64(i) * 100)
        }
        XCTAssertNil(buffer.atFix(-1))
        XCTAssertNil(buffer.atFix(150))
        XCTAssertEqual(buffer.atFix(250)?.rollDegrees, 1)
        XCTAssertEqual(buffer.atFix(500)?.rollDegrees, 2.5)
        XCTAssertNil(buffer.atFix(800))
        XCTAssertNil(RideMotionReading(rollDegrees: 0, forwardMps2: .nan, yawDegreesPerSecond: 0))
    }

    func testMotionStoredAndDeletedWithTripWhileGPXAndOldFilesAreUnchanged() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = TripStore(directory: directory)
        let points = (0...2).map { i in TripPoint(lat: 10, lon: 10, timeMs: 1000 + Int64(i) * 1000, speedMs: 10) }
        var trip = Trip(id: "1000", start: 1000, end: 3000, distanceMeters: 20, movingTimeMs: 2000,
                        maxSpeedMs: 10, points: points)
        let old = try XCTUnwrap(TripStore.encode(trip))
        XCTAssertFalse(old.contains("phoneMotionV1"))
        XCTAssertEqual(TripStore.decode(old), trip)
        let xml = TripGpx.toXML(trip)
        trip.points[1].motion = try XCTUnwrap(RideMotionReading(rollDegrees: -10, forwardMps2: 1.5, yawDegreesPerSecond: -2))
        try store.save(trip)
        XCTAssertEqual(store.trip(id: trip.id), trip)
        XCTAssertEqual(TripGpx.toXML(trip), xml)
        let malformed = String(old.dropLast()) + ",\"phoneMotionV1\":[[42,1,2,3],[1,999,0,0],[2]]}"
        XCTAssertEqual(TripStore.decode(malformed)?.points, points)
        store.delete(id: trip.id)
        XCTAssertNil(store.trip(id: trip.id))
    }
}
