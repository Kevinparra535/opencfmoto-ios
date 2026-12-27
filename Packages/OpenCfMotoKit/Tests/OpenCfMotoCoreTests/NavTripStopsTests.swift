// SPDX-License-Identifier: AGPL-3.0-or-later
// The stops of the trip while it is ridden (docs/spec/navigation-dash.md §16): the stay, its hours, riding past a stop and
// going back, another order, skipping, all of it kept when iOS ends the app, and without internet. Made-up places.

import XCTest
@testable import OpenCfMotoCore

final class NavTripStopsTests: XCTestCase {
    private static let home = NavPlanTests.home
    private static let cafe = PlannedStop(place: NavMultiStopTests.cafe, kind: .food, stayMin: 30, note: "Pide las arepas")
    private static let lagoon = PlannedStop(place: NavMultiStopTests.lagoon, kind: .photo, stayMin: 20)
    private static let dest = NavMultiStopTests.dest

    private func start(_ stops: [PlannedStop], to place: Place = dest,
                       http: NavFakeHTTPClient = NavFakeHTTPClient(NavMultiStopTests.handler)) async -> NavSessionEnv {
        let env = NavSessionEnv(http: http, language: .es)
        env.session.updateLocation(env.fix(NavMultiStopTests.rider.0, NavMultiStopTests.rider.1, speed: 0))
        env.session.startPlan(name: "Domingo de páramo", stops: stops.map(\.place), to: place, planned: stops)
        await env.session.waitUntilIdle()
        return env
    }

    private func ride(_ env: NavSessionEnv, _ places: [Place]) {
        for (a, b) in zip(places, places.dropFirst()) { env.ride((a.lat, a.lon), (b.lat, b.lon), stepM: 25) }
    }

    private func stand(_ env: NavSessionEnv, at p: Place, seconds: Int) {
        for _ in 0 ... seconds { env.session.updateLocation(env.fix(p.lat, p.lon, speed: 0)); env.clock.advance(1) }
    }

    private func arrive(_ env: NavSessionEnv) -> String { env.session.snapshot.metrics.arrive }

    // MARK: Ahead

    func testTheSnapshotSaysWhatThePlanSaysAboutEachStop() async throws {
        let env = await start([Self.cafe, Self.lagoon])
        let trip = env.session.snapshot.trip
        XCTAssertEqual(trip.ahead.map(\.stop), [Self.cafe, Self.lagoon])
        XCTAssertEqual(trip.ahead.map(\.stayMin), [30, 20])
        XCTAssertEqual(try XCTUnwrap(trip.ahead[0].alongM), 1_115, accuracy: 60)
        XCTAssertEqual(trip.count, 2)
        // A place added on the way has the kind its category says and no time.
        env.session.setStop(NavMultiStopTests.station)
        await env.session.waitUntilIdle()
        let more = env.session.snapshot.trip.ahead
        XCTAssertEqual(more.map(\.place.name), ["Café La Curva", "Estación Norte", "Laguna Verde"])
        XCTAssertEqual(more.map(\.stop.kind), [.food, .fuel, .photo])
        XCTAssertEqual(more.map(\.stayMin), [30, nil, 20])
        XCTAssertEqual(more.map(\.isRefuel), [false, true, false])
    }

    func testTheArrivalCountsTheStays() async throws {
        let env = await start([Self.cafe, Self.lagoon])
        let s = env.session.snapshot
        let now = env.session.wallClock()
        let riding = try XCTUnwrap(s.progress?.etaSec)
        XCTAssertEqual(try XCTUnwrap(s.tripSecLeft(now: now)), riding + 50 * 60)
        XCTAssertEqual(s.metrics.arrive, NavFormat.formatArrival(riding + 3_000, now: now, timeZone: env.session.timeZone))
        let plan = try XCTUnwrap(s.schedule(now: now))
        XCTAssertEqual(plan.arriveAt.timeIntervalSince(now), Double(riding) + 3_000, accuracy: 1)
        let cafe = plan.stops[0], lagoon = plan.stops[1]
        XCTAssertEqual(try XCTUnwrap(cafe.leaveAt).timeIntervalSince(try XCTUnwrap(cafe.arriveAt)), 1_800, accuracy: 0.01)
        XCTAssertGreaterThan(try XCTUnwrap(lagoon.arriveAt), try XCTUnwrap(cafe.leaveAt))
        XCTAssertEqual(try XCTUnwrap(lagoon.legM), 2_225, accuracy: 120, "from the café, not from here")
        XCTAssertEqual(plan.lastLegM + (cafe.legM ?? 0) + (lagoon.legM ?? 0), plan.remainM, accuracy: 0.01)
    }

    // MARK: At a stop

    func testTheStayCountsFromArrivingAndEndsWhenRidingOff() async throws {
        let env = await start([Self.cafe, Self.lagoon])
        ride(env, [Place(name: "", lat: 44.43, lon: 26.1), Self.cafe.place])
        XCTAssertNil(env.session.snapshot.trip.stay, "reached, but still rolling")
        XCTAssertEqual(env.session.snapshot.trip.done.map(\.stop), [Self.cafe])
        let at = try XCTUnwrap(env.session.snapshot.trip.done.first?.atMs)
        stand(env, at: Self.cafe.place, seconds: 12)
        let trip = env.session.snapshot.trip
        let stay = try XCTUnwrap(trip.stay)
        XCTAssertEqual(stay.sinceMs, at)
        XCTAssertEqual(stay.minutes, 30)
        XCTAssertEqual(trip.here?.stop.note, "Pide las arepas")
        let now = Date(timeIntervalSince1970: Double(at) / 1000 + 12 * 60)
        XCTAssertEqual(try XCTUnwrap(stay.leftSec(now: now)), 18 * 60, accuracy: 0.01)
        XCTAssertEqual(try XCTUnwrap(stay.fractionLeft(now: now)), 0.6, accuracy: 0.001)
        XCTAssertEqual(trip.staySec(now: now), 38 * 60, accuracy: 0.01, "18 min here and 20 at the lagoon")

        env.session.extendStay(minutes: 10)
        XCTAssertEqual(env.session.snapshot.trip.stay?.minutes, 40)

        ride(env, [Self.cafe.place, Self.lagoon.place].map { $0 })
        let left = env.session.snapshot.trip
        XCTAssertNil(left.stay)
        XCTAssertFalse(left.offersReturn, "it was not ridden past")
        XCTAssertEqual(left.done.first?.outcome, .visited)
        XCTAssertNotNil(left.done.first?.leftMs)
        XCTAssertEqual(left.done.count, 2)
    }

    func testStayingLongerKeepsCountingAndTenMoreStartFromNow() {
        var stay = StopStay(sinceMs: 0, plannedMin: 30)
        XCTAssertEqual(stay.leftSec(now: Date(timeIntervalSince1970: 42 * 60)), -12 * 60)
        XCTAssertEqual(stay.fractionLeft(now: Date(timeIntervalSince1970: 42 * 60)), 0)
        stay.plannedMin = nil
        XCTAssertNil(stay.leaveAt, "nobody said how long")
    }

    func testTheBikeOffBesideAStopIsTheStop() async throws {
        let env = await start([Self.cafe, Self.lagoon])
        // Parked 90 m before the door.
        ride(env, [Place(name: "", lat: 44.43, lon: 26.1), Place(name: "", lat: 44.4392, lon: 26.1009)])
        XCTAssertEqual(env.session.snapshot.trip.done.count, 0)
        env.session.pauseGuidance()
        let trip = env.session.snapshot.trip
        XCTAssertEqual(trip.here?.stop, Self.cafe)
        XCTAssertEqual(trip.ahead.map(\.stop), [Self.lagoon])
        env.clock.advance(1_800)
        env.session.resumeGuidance()
        XCTAssertNotNil(env.session.snapshot.trip.stay, "still there until riding off")
        env.session.endStay()
        XCTAssertNil(env.session.snapshot.trip.stay)
        XCTAssertNil(env.session.snapshot.trip.missed)
    }

    func testTheBikeOffFarFromAStopIsNotTheStop() async {
        let env = await start([Self.lagoon])
        ride(env, [Place(name: "", lat: 44.43, lon: 26.1), Place(name: "", lat: 44.435, lon: 26.1)])
        env.session.pauseGuidance()
        XCTAssertNil(env.session.snapshot.trip.stay)
        XCTAssertEqual(env.session.snapshot.trip.ahead.count, 1)
    }

    // MARK: Ridden past

    func testRidingPastOffersToGoBackForThreeKilometres() async throws {
        let env = await start([Self.cafe], to: Place(name: "Alto del Cóndor", lat: 44.55, lon: 26.1))
        let end = Place(name: "", lat: 44.55, lon: 26.1)
        ride(env, [Place(name: "", lat: 44.43, lon: 26.1), Self.cafe.place, Place(name: "", lat: 44.45, lon: 26.1009)])
        XCTAssertEqual(env.session.snapshot.trip.missed?.stop, Self.cafe)
        XCTAssertEqual(env.session.snapshot.trip.done.first?.outcome, .passed)
        env.session.returnToMissedStop()
        await env.session.waitUntilIdle()
        XCTAssertEqual(env.session.snapshot.trip.ahead.map(\.stop), [Self.cafe], "the next stop again, with its words")
        XCTAssertEqual(env.session.snapshot.trip.done, [])

        // Again, and this time the rider rides on.
        ride(env, [Place(name: "", lat: 44.45, lon: 26.1009), Self.cafe.place, Place(name: "", lat: 44.45, lon: 26.1009)])
        XCTAssertNotNil(env.session.snapshot.trip.missed)
        ride(env, [Place(name: "", lat: 44.45, lon: 26.1009), Place(name: "", lat: 44.49, lon: 26.1)])
        XCTAssertNil(env.session.snapshot.trip.missed)
        XCTAssertEqual(env.session.snapshot.trip.done.last?.outcome, .skipped)
        _ = end
    }

    func testAPlaceThePlanOnlyRidesThroughIsNotMissed() async {
        var through = Self.cafe
        through.stayMin = 0
        let env = await start([through])
        ride(env, [Place(name: "", lat: 44.43, lon: 26.1), Self.cafe.place, Place(name: "", lat: 44.45, lon: 26.1009)])
        XCTAssertEqual(env.session.snapshot.trip.done.count, 1)
        XCTAssertNil(env.session.snapshot.trip.missed)
    }

    // MARK: The rider's changes

    func testAnotherOrderAndSkippingAskTheRoadAgain() async throws {
        let http = NavFakeHTTPClient(NavMultiStopTests.handler)
        let env = await start([Self.cafe, Self.lagoon], http: http)
        env.session.reorderStops([1, 0])
        await env.session.waitUntilIdle()
        XCTAssertEqual(env.session.snapshot.trip.ahead.map(\.stop), [Self.lagoon, Self.cafe])
        XCTAssertEqual(NavMultiStopTests.pointCounts(http), [4, 4])
        env.session.reorderStops([0, 0])
        XCTAssertEqual(env.session.snapshot.trip.ahead.map(\.stop), [Self.lagoon, Self.cafe], "not an order")
        env.session.skipNextStop()
        await env.session.waitUntilIdle()
        let trip = env.session.snapshot.trip
        XCTAssertEqual(trip.ahead.map(\.stop), [Self.cafe])
        XCTAssertEqual(trip.done.map(\.outcome), [.skipped])
        XCTAssertNil(trip.missed)
        XCTAssertEqual(NavMultiStopTests.pointCounts(http), [4, 4, 3])
    }

    func testWithoutInternetTheRoadStaysAndAnImpossibleOrderIsUndone() async throws {
        let online = Locked(true)
        let http = NavFakeHTTPClient { r in
            guard online.current else { throw NavFakeNetworkError("offline") }
            return try NavMultiStopTests.handler(r)
        }
        let env = await start([Self.cafe, Self.lagoon], http: http)
        let road = env.session.snapshot.route
        XCTAssertEqual(road?.isDirectFallback, false)
        online.withLock { $0 = false }
        env.session.reorderStops([1, 0])
        await env.session.waitUntilIdle()
        XCTAssertEqual(env.session.snapshot.route, road)
        XCTAssertEqual(env.session.snapshot.trip.ahead.map(\.stop), [Self.cafe, Self.lagoon])
        XCTAssertNotNil(env.session.snapshot.trip.ahead[0].alongM)
        env.session.skipNextStop()
        await env.session.waitUntilIdle()
        XCTAssertEqual(env.session.snapshot.route, road, "it goes by the lagoon all the same")
        XCTAssertEqual(env.session.snapshot.trip.ahead.map(\.stop), [Self.lagoon])
        XCTAssertNotNil(env.session.snapshot.trip.ahead[0].alongM)
    }

    // MARK: Saved

    func testTheStayComesBackWithTheSavedTrip() async throws {
        let env = await start([Self.cafe, Self.lagoon])
        ride(env, [Place(name: "", lat: 44.43, lon: 26.1), Self.cafe.place])
        env.session.pauseGuidance()
        env.session.extendStay(minutes: 10)
        let snap = env.session.snapshot
        let trip = ActiveTrip(target: .place(Self.dest), route: snap.route, doneM: snap.progress?.doneM ?? 0, startedAtMs: 1, savedAtMs: 2,
                              lastPoint: snap.puck, pausedAtMs: 3, stops: snap.stops, planned: snap.trip.ahead.map(\.stop),
                              stopsDone: snap.trip.done, stay: snap.trip.stay)
        let back = try JSONDecoder().decode(ActiveTrip.self, from: JSONEncoder().encode(trip))
        let other = NavSessionEnv(http: NavFakeHTTPClient(NavMultiStopTests.handler), language: .es)
        other.session.resumeTrip(back, paused: true)
        XCTAssertEqual(other.session.snapshot.trip.stay, snap.trip.stay)
        XCTAssertEqual(other.session.snapshot.trip.done, snap.trip.done)
        XCTAssertEqual(other.session.snapshot.trip.ahead.map(\.stop), [Self.lagoon])
        // Another trip has none of it.
        other.session.navigate(to: Self.home)
        XCTAssertEqual(other.session.snapshot.trip, TripStops())
    }
}
