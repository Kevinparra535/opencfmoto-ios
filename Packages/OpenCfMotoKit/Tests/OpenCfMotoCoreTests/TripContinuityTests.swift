// SPDX-License-Identifier: AGPL-3.0-or-later
// Trip continuity (§15): the saved trip, its store, the resume decision at launch, the bike-off tracker and
// the navigation session's pause / resume / resume-from-saved-trip.

import XCTest
@testable import OpenCfMotoCore

final class TripContinuityTests: XCTestCase {
    static let mPerDegLat = GeoMath.metresPerDegree
    static let base = GeoPoint(lat: 44.40, lon: 26.10)

    /// A straight route north from `base`, one vertex every 500 m, `km` long.
    static func route(km: Int) -> Route {
        let pts = (0 ... km * 2).map { TrackPoint(lat: base.lat + Double($0) * 500 / mPerDegLat, lon: base.lon) }
        return Route(points: pts, distanceM: Double(km) * 1000, durationSec: Double(km) * 60, label: "Fast")
    }

    static func north(_ m: Double, east: Double = 0) -> GeoPoint {
        GeoPoint(lat: base.lat + m / mPerDegLat, lon: base.lon + east / (mPerDegLat * cos(base.lat * .pi / 180)))
    }

    static let dest = Place(name: "Destino", lat: north(20_000).lat, lon: base.lon, category: "city")
    static let t0: Int64 = 1_800_000_000_000

    static func trip(doneM: Double = 5_000, savedAt: Int64 = t0, last: GeoPoint? = north(5_000), paused: Int64? = nil) -> ActiveTrip {
        ActiveTrip(target: .place(dest), route: route(km: 20), doneM: doneM, startedAtMs: t0 - 3_600_000, savedAtMs: savedAt,
                   lastPoint: last, pausedAtMs: paused)
    }

    // MARK: Policy

    func testRecentTripWhereTheRiderStoppedResumesByItself() {
        let p = TripResumePolicy.standard
        XCTAssertEqual(p.decide(Self.trip(), nowMs: Self.t0 + 45 * 60_000, position: Self.north(5_050, east: 80)), .resume)
        XCTAssertEqual(p.decide(Self.trip(), nowMs: Self.t0 + 45 * 60_000, position: nil), .resume, "no fix yet")
        // Beside the route further ahead (walked to a café 2 km on) still counts.
        XCTAssertEqual(p.decide(Self.trip(last: nil), nowMs: Self.t0 + 60_000, position: Self.north(9_000, east: 1_500)), .resume)
    }

    func testOlderOrElsewhereAsks() {
        let p = TripResumePolicy.standard
        XCTAssertEqual(p.decide(Self.trip(), nowMs: Self.t0 + 7 * 3_600_000, position: Self.north(5_000)), .ask, "the next morning")
        XCTAssertEqual(p.decide(Self.trip(), nowMs: Self.t0 + 60_000, position: Self.north(5_000, east: 9_000)), .ask, "somewhere else")
    }

    func testStaleArrivedAndEmptyTripsAreDropped() {
        let p = TripResumePolicy.standard
        XCTAssertEqual(p.decide(Self.trip(), nowMs: Self.t0 + 25 * 3_600_000, position: nil), .discard(.stale))
        XCTAssertEqual(p.decide(Self.trip(doneM: 19_850), nowMs: Self.t0 + 60_000, position: nil), .discard(.arrived))
        XCTAssertEqual(p.decide(Self.trip(), nowMs: Self.t0 + 60_000, position: Self.north(19_900)), .discard(.arrived))
        let empty = ActiveTrip(target: .track(GpxTrack(name: "x", points: [])), route: nil, startedAtMs: Self.t0, savedAtMs: Self.t0)
        XCTAssertEqual(p.decide(empty, nowMs: Self.t0, position: nil), .discard(.empty))
    }

    func testRemainingDistance() {
        XCTAssertEqual(Self.trip(doneM: 5_000).remainingM ?? 0, 15_000, accuracy: 30)
        let noRoute = ActiveTrip(target: .place(Self.dest), route: nil, startedAtMs: Self.t0, savedAtMs: Self.t0,
                                 lastPoint: Self.north(10_000))
        XCTAssertEqual(noRoute.remainingM ?? 0, 10_000, accuracy: 30)
    }

    // MARK: Store

    func testStoreRoundTripCorruptFileAndClear() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("trip-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = ActiveTripStore(directory: dir)
        XCTAssertNil(store.load())
        var t = Self.trip(paused: Self.t0)
        t.refuelStop = Place(name: "Estación", lat: 44.45, lon: 26.1, category: "fuel")
        XCTAssertTrue(store.save(t))
        XCTAssertEqual(store.load(), t)
        try Data("{not json".utf8).write(to: store.fileURL)
        XCTAssertNil(store.load())
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.fileURL.path), "an unreadable file is removed")
        store.save(t)
        store.clear()
        XCTAssertNil(store.load())
    }

    // MARK: Bike off / on

    func testLinkDownWhileStoppedPausesAfterTheDelayAndLinkUpResumes() {
        var t = TripPauseTracker()
        XCTAssertNil(t.fix(speedMps: 0, now: 100))
        XCTAssertNil(t.link(up: false, now: 100))
        XCTAssertNil(t.tick(now: 110))
        XCTAssertNil(t.link(up: false, now: 112), "a repeat does not restart the delay")
        XCTAssertEqual(t.tick(now: 115), .pause)
        XCTAssertTrue(t.isPaused)
        XCTAssertNil(t.tick(now: 400))
        XCTAssertNil(t.fix(speedMps: 1, now: 401), "walking around")
        XCTAssertEqual(t.link(up: true, now: 3_000), .resume)
        XCTAssertFalse(t.isPaused)
    }

    func testAWifiBlipWhileRidingNeverPauses() {
        var t = TripPauseTracker()
        XCTAssertNil(t.fix(speedMps: 20, now: 100))
        XCTAssertNil(t.link(up: false, now: 100))
        for s in 101 ... 140 { XCTAssertNil(t.fix(speedMps: 20, now: TimeInterval(s))) }
        XCTAssertNil(t.link(up: true, now: 141))
        XCTAssertFalse(t.isPaused)
    }

    func testNoFixForAWhileCountsAsStopped() {
        var t = TripPauseTracker()
        XCTAssertNil(t.fix(speedMps: 20, now: 100))
        XCTAssertNil(t.link(up: false, now: 101))
        XCTAssertNil(t.tick(now: 116), "the 20 m/s fix is still fresh")
        XCTAssertEqual(t.tick(now: 125), .pause, "no fix for 25 s: indoors, stopped")
    }

    func testRidingAwayWithoutTheLinkResumesAndALaterStopDoesNotPauseAgain() {
        var t = TripPauseTracker()
        _ = t.fix(speedMps: 0, now: 0)
        _ = t.link(up: false, now: 0)
        XCTAssertEqual(t.tick(now: 20), .pause)
        XCTAssertNil(t.fix(speedMps: 6, now: 30))
        XCTAssertNil(t.fix(speedMps: 6, now: 35))
        XCTAssertEqual(t.fix(speedMps: 6, now: 40), .resume, "10 s above 15 km/h")
        // A red light with the link still down: no new pause.
        for s in 41 ... 120 { XCTAssertNil(t.fix(speedMps: 0, now: TimeInterval(s))) }
        // The link comes back, then drops again at the next stop: that one pauses.
        XCTAssertNil(t.link(up: true, now: 200))
        XCTAssertNil(t.link(up: false, now: 300))
        XCTAssertEqual(t.tick(now: 316), .pause)
    }

    func testAssumePausedThenLinkUpResumes() {
        var t = TripPauseTracker()
        t.assumePaused(now: 0)
        XCTAssertTrue(t.isPaused)
        XCTAssertNil(t.link(up: false, now: 1))
        XCTAssertEqual(t.link(up: true, now: 600), .resume)
    }

    // MARK: Navigation session

    private func routingRequests(_ http: NavFakeHTTPClient) -> Int {
        http.requests.filter { let u = $0.url.absoluteString; return u.contains("osrm") || u.contains("valhalla") || u.contains("openrouteservice") }.count
    }

    private func at(_ env: NavSessionEnv, _ p: GeoPoint, speed: Double) -> LocationFix {
        env.fix(p.lat, p.lon, speed: speed, course: 0, acc: 5)
    }

    func testPausedGuidanceStaysQuietWhileWalkingAndResumesWithAnAnnouncement() async {
        let http = NavFakeHTTPClient { _ in throw NavFakeNetworkError("offline") }
        let env = NavSessionEnv(http: http)
        let s = env.session
        s.resumeTrip(Self.trip())
        for m in stride(from: 4_000.0, through: 5_000, by: 50) {
            s.updateLocation(at(env, Self.north(m), speed: 12))
            env.clock.advance(4)
        }
        await s.waitUntilIdle()
        XCTAssertTrue(s.snapshot.mode.isNavigating)
        XCTAssertEqual(routingRequests(http), 0, "the saved route is followed as it is")
        XCTAssertTrue(env.rec.spoken.contains("Resuming to Destino"))
        env.rec.clear()

        s.pauseGuidance()
        XCTAssertTrue(s.snapshot.guidancePaused)
        // Walking 400 m off the route for two minutes: no voice, no reroute.
        for k in 0 ..< 120 {
            s.updateLocation(at(env, Self.north(5_000, east: 400 + Double(k)), speed: 1.2))
            env.clock.advance(1)
        }
        await s.waitUntilIdle()
        XCTAssertEqual(env.rec.spoken, [])
        XCTAssertEqual(routingRequests(http), 0)
        XCTAssertEqual(s.snapshot.puck?.lat ?? 0, Self.north(5_000).lat, accuracy: 1e-6, "the puck follows the rider")

        s.resumeGuidance()
        XCTAssertFalse(s.snapshot.guidancePaused)
        XCTAssertEqual(env.rec.spoken.first, "Resuming to Destino")
        // Still 500 m off: the usual 8 s rule reroutes.
        for _ in 0 ..< 12 {
            s.updateLocation(at(env, Self.north(5_000, east: 520), speed: 1))
            env.clock.advance(1)
        }
        await s.waitUntilIdle()
        XCTAssertGreaterThan(routingRequests(http), 0, "one reroute (the router may try several services)")
    }

    func testASavedTripResumedWhileTheBikeIsOffIsSilentUntilTheBikeIsBack() async {
        let http = NavFakeHTTPClient { _ in throw NavFakeNetworkError("offline") }
        let env = NavSessionEnv(http: http)
        let s = env.session
        s.updateLocation(at(env, Self.north(5_000, east: 30), speed: 0))
        s.resumeTrip(Self.trip(paused: Self.t0), paused: true)
        await s.waitUntilIdle()
        XCTAssertTrue(s.snapshot.guidancePaused)
        XCTAssertEqual(s.snapshot.destination, Self.dest)
        XCTAssertEqual(s.snapshot.route?.points.count, Self.route(km: 20).points.count)
        XCTAssertEqual(env.rec.spoken, [])
        XCTAssertEqual(routingRequests(http), 0)
        s.resumeGuidance()
        XCTAssertEqual(env.rec.spoken, ["Resuming to Destino"])
        XCTAssertEqual(s.places.history().first?.name, nil, "a resumed trip is not a new history entry")
    }

    func testEndingThePausedTripClearsThePause() {
        let env = NavSessionEnv(http: NavFakeHTTPClient { _ in throw NavFakeNetworkError("offline") })
        let s = env.session
        s.resumeTrip(Self.trip())
        s.pauseGuidance()
        s.endNavigation()
        XCTAssertFalse(s.snapshot.guidancePaused)
        XCTAssertEqual(s.snapshot.mode, .freeRide)
        s.pauseGuidance()
        XCTAssertFalse(s.snapshot.guidancePaused, "nothing to pause in free ride")
    }

    func testResumingAGpxTrack() async {
        let env = NavSessionEnv(http: NavFakeHTTPClient { _ in throw NavFakeNetworkError("offline") })
        let s = env.session
        let track = GpxTrack(name: "Ruta del café", points: Self.route(km: 5).points)
        s.resumeTrip(ActiveTrip(target: .track(track), route: nil, startedAtMs: Self.t0, savedAtMs: Self.t0))
        await s.waitUntilIdle()
        XCTAssertEqual(s.snapshot.mode, .gpx(name: "Ruta del café"))
        XCTAssertTrue(env.rec.spoken.contains("Resuming to Ruta del café"))
    }
}
