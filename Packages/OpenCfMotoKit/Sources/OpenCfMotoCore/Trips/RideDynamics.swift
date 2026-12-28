// SPDX-License-Identifier: AGPL-3.0-or-later
// A streaming filter for saved phone fixes. Never treated as a brake switch, an IMU or bike data.
import Foundation

struct RideDynamics {
    private(set) var accelerations = 0
    private(set) var decelerations = 0
    private(set) var left = 0
    private(set) var right = 0
    private(set) var peakDegrees: Double?
    private(set) var turnWindows = 0
    private(set) var usableMs: Int64 = 0
    private(set) var abruptMs: Int64 = 0
    private(set) var observedMs: Int64 = 0

    private(set) var accelerationMps2: Double?
    private(set) var courseLeanDegrees: Double?
    private(set) var newEvents: [RideEventKind] = []
    private var pendingMovingMs: Int64 = 0
    private let accelerationThreshold: Double
    private let turnThreshold: Double

    init(accelerationThreshold: Double = 2.5, turnThreshold: Double = 12) {
        self.accelerationThreshold = accelerationThreshold
        self.turnThreshold = turnThreshold
    }

    private var previous: TripPoint?
    private var lastTime: Int64?
    private var firstInterval: Int64?
    private var hasPair = false
    private var speedEvent = SpeedEvent()
    private var turn = Turn()
    private var chordStart: TripPoint?
    private var previousChord: Chord?

    // Downsample fast callbacks using fix time. Never differentiate through an invalid sample,
    // a stationary stretch, a repeated/reversed timestamp or a break in the trace.
    mutating func ingest(_ point: TripPoint) {
        accelerationMps2 = nil
        courseLeanDegrees = nil
        newEvents.removeAll(keepingCapacity: true)
        guard (-90...90).contains(point.lat), (-180...180).contains(point.lon),
              (0...100).contains(point.speedMs) else {
            breakSequence()
            return
        }
        if let lastTime, point.timeMs <= lastTime {
            breakSequence()
            return
        }
        // Credit exactly the raw intervals that TripRecorder credits, even for fast fixes.
        // Keep the final slowing interval for detecting a stop, but exclude its stationary time.
        if let lastTime, point.speedMs >= TripRecorder.minMovingSpeedMs {
            let dt = point.timeMs.subtractingReportingOverflow(lastTime)
            if !dt.overflow, TripRecorder.segmentWindowMs.contains(dt.partialValue) {
                pendingMovingMs += dt.partialValue
            }
        }
        lastTime = point.timeMs
        guard let start = previous else {
            previous = point
            return
        }
        let (ms, overflow) = point.timeMs.subtractingReportingOverflow(start.timeMs)
        guard !overflow, ms > 0 else {
            breakSequence()
            return
        }
        guard ms >= 750 else { return }
        previous = point
        let movingMs = pendingMovingMs
        pendingMovingMs = 0

        guard max(start.speedMs, point.speedMs) >= TripRecorder.minMovingSpeedMs else {
            endRun()
            return
        }
        // A gap between moving fixes counts against coverage even when the recorder omitted
        // it from moving time. Ignore time parked with no updates.
        if ms <= 5000 || min(start.speedMs, point.speedMs) >= TripRecorder.minMovingSpeedMs {
            observedMs = RideAnalytics.add(observedMs, ms > 5000 ? ms : movingMs)
        }
        let seconds = Double(ms) / 1000
        let acceleration = Double(point.speedMs - start.speedMs) / seconds
        let meanSpeed = Double(point.speedMs + start.speedMs) / 2
        let step = Vector(from: start, to: point)
        let expected = meanSpeed * seconds
        guard ms <= 2500, abs(acceleration) <= 12,
              abs(step.length - expected) <= max(6, 0.5 * expected) else {
            endRun()
            return
        }
        // One interval alone cannot confirm a sustained event. Credit both once the second arrives.
        accelerationMps2 = acceleration
        if let firstInterval {
            if !hasPair { usableMs += firstInterval }
            hasPair = true
            usableMs += movingMs
        } else {
            firstInterval = movingMs
        }
        let event = speedEvent.update(acceleration: acceleration, ms: ms, movingMs: movingMs,
                                      accelerationThreshold: accelerationThreshold)
        if event.newDirection > 0 {
            accelerations += 1
            newEvents.append(.acceleration)
        }
        if event.newDirection < 0 {
            decelerations += 1
            newEvents.append(.deceleration)
        }
        abruptMs += event.duration

        guard min(start.speedMs, point.speedMs) >= 5 else {
            endTurn()
            return
        }
        if chordStart == nil { chordStart = start }
        guard let origin = chordStart else { return }
        let duration = (Double(point.timeMs) - Double(origin.timeMs)) / 1000
        guard duration >= 1.6 else { return }
        chordStart = point
        let vector = Vector(from: origin, to: point)
        guard vector.length >= 10, duration <= 4.1 else {
            previousChord = nil
            turn = Turn()
            return
        }
        let chord = Chord(heading: vector.heading, duration: duration, speed: vector.length / duration)
        defer { previousChord = chord }
        guard let before = previousChord else { return }
        let angle = chord.heading - before.heading
        let change = atan2(sin(angle), cos(angle))
        let yawRate = change / ((before.duration + chord.duration) / 2)
        let lateral = yawRate * (before.speed + chord.speed) / 2
        let lean = atan(lateral / 9.80665) * 180 / Double.pi
        // Reject reversals and exceptional GPS jumps instead of reporting a spurious maximum.
        guard abs(change) < .pi / 2, abs(lean) <= 50 else {
            turn = Turn()
            return
        }
        courseLeanDegrees = lean
        turn.add(lean: lean, change: change, threshold: turnThreshold)
        if turn.windows >= 2 { turnWindows += 1 }
        if turn.justConfirmed {
            if lean > 0 { right += 1 } else { left += 1 }
            newEvents.append(lean > 0 ? .right : .left)
        }
        if let sustained = turn.sustained { peakDegrees = max(peakDegrees ?? 0, sustained) }
    }

    mutating func breakSequence() {
        previous = nil
        lastTime = nil
        endRun()
    }

    private mutating func endRun() {
        firstInterval = nil
        pendingMovingMs = 0
        hasPair = false
        speedEvent = SpeedEvent()
        endTurn()
    }

    private mutating func endTurn() {
        chordStart = nil
        previousChord = nil
        turn = Turn()
    }

    private struct SpeedEvent {
        var direction = 0
        var duration: Int64 = 0
        var movingDuration: Int64 = 0
        var intervals = 0
        var active = false

        mutating func update(acceleration: Double, ms: Int64, movingMs: Int64,
                             accelerationThreshold: Double) -> (newDirection: Int, duration: Int64) {
            let sign = acceleration > 0 ? 1 : -1
            let threshold = sign > 0 ? accelerationThreshold : 3.0
            if direction != sign { self = SpeedEvent() }
            // A lower exit threshold keeps a sustained manoeuvre from becoming several events.
            guard abs(acceleration) >= (active ? threshold / 2 : threshold) else {
                self = SpeedEvent()
                return (0, 0)
            }
            if active { return (0, movingMs) }
            direction = sign
            intervals += 1
            duration += ms
            movingDuration += movingMs
            guard intervals >= 2, duration >= 1500 else { return (0, 0) }
            active = true
            return (sign, movingDuration)
        }
    }

    // Local tangent plane for short chords. Longitude wraps at the antimeridian.
    private struct Vector {
        let north: Double
        let east: Double
        var length: Double { hypot(north, east) }
        var heading: Double { atan2(east, north) }

        init(from a: TripPoint, to b: TripPoint) {
            let scale = 6_371_000 * Double.pi / 180
            let delta = b.lon - a.lon
            let longitude = delta > 180 ? delta - 360 : (delta < -180 ? delta + 360 : delta)
            north = (b.lat - a.lat) * scale
            east = longitude * scale * cos((a.lat + b.lat) * .pi / 360)
        }
    }

    private struct Chord {
        let heading: Double
        let duration: Double
        let speed: Double
    }

    private struct Turn {
        var windows = 0
        private var last = 0.0
        private var radians = 0.0
        private var changes = 0
        private var peakPair = 0.0
        private var active = false
        private(set) var justConfirmed = false
        private(set) var sustained: Double?

        private mutating func clearCandidate() {
            active = false
            changes = 0
            last = 0
            radians = 0
            peakPair = 0
        }

        mutating func add(lean: Double, change: Double, threshold: Double) {
            windows += 1
            sustained = nil
            justConfirmed = false
            if lean * last <= 0 { clearCandidate() }
            guard abs(lean) >= (changes >= 2 ? 7 : threshold) else {
                clearCandidate()
                return
            }
            changes += 1
            radians += abs(change)
            // A sideways GPS drift and recovery can look like a short, shallow bend.
            // Require another change in the same direction unless the pair is pronounced.
            peakPair = max(peakPair, min(abs(lean), abs(last)))
            if radians >= .pi / 9, changes >= 3 || peakPair >= 18 {
                justConfirmed = !active
                active = true
                sustained = peakPair
            }
            last = lean
        }
    }
}
