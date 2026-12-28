// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation
import XCTest
import OpenCfMotoCore
@testable import OpenCfMotoAppModel

@MainActor
private final class TestRideSensor: RideMotionSensor {
    var callback: (@MainActor (RideMotionFrame?) -> Void)?
    var available = true
    var stops = 0

    func start(_ receive: @escaping @MainActor (RideMotionFrame?) -> Void) -> Bool {
        callback = receive
        return available
    }

    func stop() { stops += 1; callback = nil }

    func emit(_ range: ClosedRange<Int>) {
        for i in range {
            callback?(RideMotionFrame(timeMs: Int64(i) * 100, gravity: .init(0, -1, 0),
                                      acceleration: .zero, rotation: .zero))
        }
    }
}

final class RideSensorModelTests: XCTestCase {
    @MainActor
    func testOneShotCalibrationRecordingAndLateCallbacks() async throws {
        let h = AppTestHarness()
        let motion = h.ride.trips.motion
        let sensor = TestRideSensor()
        motion.makeSensor = { sensor }
        XCTAssertNil(sensor.callback)
        motion.calibrate()
        let old = sensor.callback
        sensor.emit(0...20)
        XCTAssertEqual(motion.phase, .ready)
        XCTAssertEqual(sensor.stops, 1)
        XCTAssertEqual(h.ride.runRideShortcut(start: true), .started)
        XCTAssertTrue(h.location.isUpdating && h.location.isRideActive)
        XCTAssertEqual(motion.phase, .recording)
        old?(nil)
        sensor.emit(21...29)
        h.location.emit(LocationFix(lat: 0, lon: 0, speedMps: 10, timeMs: 2900))
        for i in 1...16 {
            h.location.emit(LocationFix(lat: Double(i) * 0.0001, lon: 0, speedMps: 10, timeMs: 2900 + Int64(i) * 1000))
        }
        XCTAssertEqual(h.ride.runRideShortcut(start: true), .alreadyRecording)
        XCTAssertEqual(h.ride.runRideShortcut(start: false), .stopped)
        XCTAssertFalse(h.location.isUpdating)
        let trip = try XCTUnwrap(h.core.tripStore.list().first)
        XCTAssertNotNil(trip.points.first?.motion)
        XCTAssertNil(trip.points.last?.motion)
        XCTAssertEqual(sensor.stops, 2)
        XCTAssertEqual(motion.phase, .off)
        h.ride.trips.startRecording()
        XCTAssertNil(sensor.callback)
        h.ride.trips.discardRecording()
    }

    @MainActor
    func testPermissionForegroundAndManualOwnership() async {
        let h = AppTestHarness()
        h.ride.scenePhaseChanged(.background)
        XCTAssertEqual(h.ride.runRideShortcut(start: true), .needsForeground)
        h.ride.scenePhaseChanged(.active)
        h.location.permission = .denied
        XCTAssertEqual(h.ride.runRideShortcut(start: true), .needsLocation)
        XCTAssertFalse(h.core.tripRecorder.isRecording)
        h.location.permission = .whenInUse
        h.ride.trips.startRecording()
        XCTAssertEqual(h.ride.runRideShortcut(start: true), .alreadyRecording)
        XCTAssertEqual(h.ride.runRideShortcut(start: false), .noShortcutRide)
        XCTAssertTrue(h.core.tripRecorder.isRecording)
        h.ride.trips.discardRecording()
        XCTAssertEqual(h.ride.runRideShortcut(start: true), .started)
        h.ride.trips.startRecording()
        XCTAssertEqual(h.ride.runRideShortcut(start: false), .noShortcutRide)
        h.ride.trips.discardRecording()
    }

    @MainActor
    func testMovingCalibrationUnavailableAndFailureDoNotStopGPS() async {
        let h = AppTestHarness()
        let motion = h.ride.trips.motion
        let sensor = TestRideSensor()
        XCTAssertEqual(h.ride.runRideShortcut(start: true), .started)
        motion.calibrate()
        XCTAssertEqual(motion.phase, .unavailable)
        motion.makeSensor = { sensor }
        motion.calibrate()
        h.location.emit(LocationFix(lat: 0, lon: 0, speedMps: 8, timeMs: 100))
        XCTAssertEqual(motion.phase, .unstable)
        motion.calibrate()
        sensor.emit(2...22)
        XCTAssertEqual(motion.phase, .recording)
        sensor.callback?(nil)
        XCTAssertEqual(motion.phase, .unavailable)
        XCTAssertTrue(h.core.tripRecorder.isRecording)
        XCTAssertTrue(h.location.isUpdating)
        h.ride.trips.discardRecording()
        XCTAssertEqual(motion.phase, .off)
        sensor.available = false
        motion.calibrate()
        XCTAssertEqual(motion.phase, .unavailable)
    }
}
