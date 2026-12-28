// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation
import Observation
import OpenCfMotoCore

@MainActor
public protocol RideMotionSensor: AnyObject {
    /// A nil sample signals a terminal error. No GPS changes are needed on failure.
    func start(_ receive: @escaping @MainActor (RideMotionFrame?) -> Void) -> Bool
    func stop()
}

@MainActor @Observable
public final class RideSensorModel {
    public enum Phase: Equatable { case off, calibrating, ready, recording, unstable, unavailable }
    public private(set) var phase: Phase = .off
    @ObservationIgnored public var makeSensor: (() -> any RideMotionSensor)?
    @ObservationIgnored private var sensor: (any RideMotionSensor)?
    @ObservationIgnored private var recording = false
    @ObservationIgnored private var mount: RideMount?
    @ObservationIgnored private var frames: [RideMotionFrame] = []
    @ObservationIgnored private var buffer = RideMotionBuffer()
    @ObservationIgnored private var generation = UUID()
    @ObservationIgnored private var timer: Task<Void, Never>?

    public init() {}

    /// Opt-in lasts at most one recording, including any automatic idle splits.
    public func calibrate() {
        clear()
        phase = .calibrating
        scheduleTimeout(seconds: 10, result: .unstable)
        begin()
    }

    public func disable() { clear() }

    func recordingChanged(_ active: Bool) {
        guard active != recording else { return }
        recording = active
        if !active {
            clear()
        } else if phase == .ready {
            timer?.cancel()
            phase = .recording
            begin()
        }
    }

    func reading(at fix: LocationFix) -> RideMotionReading? {
        if phase == .calibrating, let speed = fix.speedMps, speed >= Double(TripRecorder.minMovingSpeedMs) {
            clear(.unstable)
        }
        guard phase == .recording else { return nil }
        return buffer.atFix(fix.timeMs)
    }

    private func scheduleTimeout(seconds: UInt64, result: Phase) {
        let token = generation
        timer = Task { [weak self] in
            try? await Task.sleep(nanoseconds: seconds * 1_000_000_000)
            guard !Task.isCancelled, let self, self.generation == token else { return }
            self.clear(result)
        }
    }

    private func begin() {
        guard let device = makeSensor?() else { clear(.unavailable); return }
        sensor = device
        let token = generation
        let started = device.start { [weak self] frame in
            guard let self, token == self.generation else { return }
            guard let frame else { self.clear(.unavailable); return }
            self.receive(frame)
        }
        if !started { clear(.unavailable) }
    }

    private func receive(_ frame: RideMotionFrame) {
        if phase == .calibrating {
            frames.append(frame)
            if frames.count > 22 { frames.removeFirst() }
            guard let reference = RideMount(stationary: frames) else { return }
            frames.removeAll()
            timer?.cancel()
            mount = reference
            if recording {
                phase = .recording
            } else {
                // Stop the sensor while armed. Never reuse the reference hours later.
                generation = UUID()
                sensor?.stop()
                sensor = nil
                phase = .ready
                scheduleTimeout(seconds: 600, result: .off)
            }
        } else if phase == .recording, let reading = mount?.reading(frame) {
            buffer.append(reading, at: frame.timeMs)
        }
    }

    private func clear(_ result: Phase = .off) {
        generation = UUID()
        timer?.cancel()
        timer = nil
        sensor?.stop()
        sensor = nil
        frames.removeAll()
        buffer = RideMotionBuffer()
        mount = nil
        phase = result
    }
}
