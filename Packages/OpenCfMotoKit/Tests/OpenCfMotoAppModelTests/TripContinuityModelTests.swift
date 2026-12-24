// SPDX-License-Identifier: AGPL-3.0-or-later
// Trip continuity (§15) in the app model: the trip is saved while navigating and cleared when it ends, the bike
// switched off at a stop pauses the guidance and the link back resumes it, and a relaunch resumes a recent
// trip by itself, offers an older one, and brings a trip saved with the bike off back paused.
import Foundation
import XCTest
@testable import OpenCfMotoAppModel
@testable import OpenCfMotoCore

@MainActor
final class TripContinuityModelTests: XCTestCase {
    private static let mPerDegLat = GeoMath.metresPerDegree
    private static let base = GeoPoint(lat: FuelFix.baseLat, lon: FuelFix.baseLon)

    private static func north(_ m: Double) -> GeoPoint { GeoPoint(lat: base.lat + m / mPerDegLat, lon: base.lon) }

    private static func route(km: Int) -> Route {
        let pts = (0 ... km * 2).map { TrackPoint(lat: base.lat + Double($0) * 500 / mPerDegLat, lon: base.lon) }
        return Route(points: pts, distanceM: Double(km) * 1000, durationSec: Double(km) * 60, label: "Fast")
    }

    private static let dest = Place(name: "Villa de Leyva", lat: north(40_000).lat, lon: base.lon, category: "city")

    private func trip(_ env: FuelTestEnv, ageMinutes: Double = 0, paused: Bool = false) -> ActiveTrip {
        let saved = env.nowMs - Int64(ageMinutes * 60_000)
        return ActiveTrip(target: .place(Self.dest), route: Self.route(km: 40), doneM: 12_000, startedAtMs: saved - 3_600_000,
                          savedAtMs: saved, lastPoint: Self.north(12_000), pausedAtMs: paused ? saved : nil)
    }

    private func fix(_ env: FuelTestEnv, _ m: Double, speed: Double) -> LocationFix {
        let p = Self.north(m)
        return LocationFix(lat: p.lat, lon: p.lon, speedMps: speed, accuracyM: 5, timeMs: env.nowMs)
    }

    /// A second app on the same files and stores (iOS ended the first one).
    private func relaunch(_ env: FuelTestEnv) -> FuelTestEnv {
        let files = env.core.services.files
        return FuelTestEnv(kv: env.kv, secrets: env.secrets, wall: env.wall, seedBike: false) { s in s.files = files }
    }

    func testNavigatingSavesTheTripAndEndingClearsIt() async {
        let env = FuelTestEnv()
        let c = env.model.continuity
        env.core.navigation.resumeTrip(trip(env))
        let saved = await eventually { c.store.load() != nil }
        XCTAssertTrue(saved)
        XCTAssertEqual(c.store.load()?.name, "Villa de Leyva")
        XCTAssertEqual(c.store.load()?.route?.points.count, Self.route(km: 40).points.count)
        env.model.navigation.endNavigation()
        let cleared = await eventually { c.store.load() == nil }
        XCTAssertTrue(cleared)
    }

    func testAStopOnTheWayIsSavedWithTheTrip() async {
        let env = FuelTestEnv()
        let c = env.model.continuity
        let cafe = Place(name: "Café La Curva", lat: Self.north(20_000).lat, lon: Self.base.lon)
        var t = trip(env)
        t.stop = cafe
        env.core.navigation.resumeTrip(t)
        let saved = await eventually { c.store.load()?.stop == cafe }
        XCTAssertTrue(saved)
        XCTAssertEqual(env.core.navigation.snapshot.stop, cafe)
        // Relaunched, the trip comes back with its stop.
        let again = relaunch(env)
        again.model.start()
        let back = await eventually { again.model.navigation.snapshot.stop == cafe }
        XCTAssertTrue(back)
    }

    func testBikeOffAtAStopPausesAndTheLinkBackResumes() async {
        let env = FuelTestEnv()
        let c = env.model.continuity
        env.core.navigation.resumeTrip(trip(env))
        _ = await eventually { env.model.navigation.snapshot.mode.isNavigating }
        c.linkChanged(.live)
        c.ingest(fix(env, 12_000, speed: 14))
        c.ingest(fix(env, 12_100, speed: 0))
        c.linkChanged(.down)
        XCTAssertNil(c.pausedSince, "not before the bike-off delay")
        env.clock.jump(16)
        c.ingest(fix(env, 12_100, speed: 0))
        XCTAssertNotNil(c.pausedSince)
        let paused = await eventually { env.model.navigation.snapshot.guidancePaused }
        XCTAssertTrue(paused)
        XCTAssertNotNil(c.store.load()?.pausedAtMs, "saved at once: iOS may end the app during the stop")

        env.clock.jump(45 * 60)
        c.linkChanged(.live)
        XCTAssertNil(c.pausedSince)
        let resumed = await eventually { !env.model.navigation.snapshot.guidancePaused }
        XCTAssertTrue(resumed)
        XCTAssertNil(c.store.load()?.pausedAtMs)
    }

    func testStoppingTheSessionOnPurposeIsNotAStop() async {
        let env = FuelTestEnv()
        let c = env.model.continuity
        env.core.navigation.resumeTrip(trip(env))
        _ = await eventually { env.model.navigation.snapshot.mode.isNavigating }
        c.linkChanged(.live)
        c.linkChanged(.noSession)
        env.clock.jump(60)
        c.ingest(fix(env, 12_000, speed: 0))
        XCTAssertNil(c.pausedSince)
    }

    func testRelaunchResumesARecentTripByItself() async {
        let env = FuelTestEnv()
        env.model.continuity.store.save(trip(env, ageMinutes: 40))
        let next = relaunch(env)
        next.model.start()
        let resumed = await eventually { next.model.navigation.snapshot.destination == Self.dest }
        XCTAssertTrue(resumed)
        XCTAssertNil(next.model.continuity.offer)
        XCTAssertFalse(next.model.navigation.snapshot.guidancePaused)
        XCTAssertEqual(next.model.navigation.snapshot.route?.points.count, Self.route(km: 40).points.count, "no new route asked")
    }

    func testRelaunchOffersAnOlderTripAndBothAnswersWork() async {
        let env = FuelTestEnv()
        env.model.continuity.store.save(trip(env, ageMinutes: 9 * 60))
        let next = relaunch(env)
        next.model.start()
        let c = next.model.continuity
        XCTAssertEqual(c.offer?.name, "Villa de Leyva")
        XCTAssertNotNil(c.offer?.remaining)
        XCTAssertFalse(next.model.navigation.snapshot.mode.isNavigating)
        c.acceptOffer()
        XCTAssertNil(c.offer)
        let resumed = await eventually { next.model.navigation.snapshot.destination == Self.dest }
        XCTAssertTrue(resumed)

        let other = FuelTestEnv()
        other.model.continuity.store.save(trip(other, ageMinutes: 9 * 60))
        let again = relaunch(other)
        again.model.start()
        again.model.continuity.declineOffer()
        XCTAssertNil(again.model.continuity.offer)
        XCTAssertNil(again.model.continuity.store.load())
        XCTAssertFalse(again.model.navigation.snapshot.mode.isNavigating)
    }

    func testATripSavedWithTheBikeOffComesBackPausedAndSilent() async {
        let env = FuelTestEnv()
        env.model.continuity.store.save(trip(env, ageMinutes: 20, paused: true))
        let next = relaunch(env)
        next.model.start()
        let paused = await eventually { next.model.navigation.snapshot.guidancePaused }
        XCTAssertTrue(paused)
        XCTAssertNotNil(next.model.continuity.pausedSince)
        XCTAssertFalse(next.h.speech.spoken.contains { $0.contains("Villa de Leyva") }, "nothing said in the restaurant")
        next.model.continuity.linkChanged(.live)
        let resumed = await eventually { !next.model.navigation.snapshot.guidancePaused }
        XCTAssertTrue(resumed)
    }

    func testAStaleTripIsDropped() async {
        let env = FuelTestEnv()
        env.model.continuity.store.save(trip(env, ageMinutes: 30 * 60))
        let next = relaunch(env)
        next.model.start()
        XCTAssertNil(next.model.continuity.offer)
        XCTAssertNil(next.model.continuity.store.load())
        XCTAssertFalse(next.model.navigation.snapshot.mode.isNavigating)
    }
}
