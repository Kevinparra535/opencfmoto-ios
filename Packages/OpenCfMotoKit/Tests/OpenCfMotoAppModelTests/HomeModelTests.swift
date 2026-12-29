// SPDX-License-Identifier: AGPL-3.0-or-later
// Home (docs/spec/app-features.md §16): one moment at a time for every link and trip state; the steps to the dash
// and the one that failed; the places worth a tap; the sky here (asked once, rounded, only while on screen) and on
// the road to a picked place (handed to the trip pack, so setting off asks nothing twice); the fuel's reach and the
// nearest station while the range is low; the summary of the trip that ended; nothing private in the log.
import Foundation
import XCTest
@testable import OpenCfMotoAppModel
@testable import OpenCfMotoCore

final class HomeRulesTests: XCTestCase {
    private func moment(_ change: (inout HomeMoment.Input) -> Void) -> HomeMoment {
        var i = HomeMoment.Input()
        change(&i)
        return HomeMoment.resolve(i)
    }

    func testOneMomentForEveryState() {
        XCTAssertEqual(moment { $0.hasBike = false }, .firstTime)
        XCTAssertEqual(moment { _ in }, .ready)
        XCTAssertEqual(moment { $0.phase = .stopped }, .ready)
        XCTAssertEqual(moment { $0.phase = .joiningWifi }, .joining)
        XCTAssertEqual(moment { $0.phase = .linking }, .joining)
        XCTAssertEqual(moment { $0.phase = .error }, .failed)
        XCTAssertEqual(moment { $0.phase = .streaming; $0.reachedDash = true }, .linked)
        XCTAssertEqual(moment { $0.phase = .mirroring; $0.reachedDash = true; $0.isMirror = true }, .mirroring)
        XCTAssertEqual(moment { $0.phase = .waitingForBike; $0.reachedDash = true }, .waiting)
        XCTAssertEqual(moment { $0.phase = .linking; $0.reachedDash = true }, .waiting, "coming back is not a first connection")
    }

    func testATripIsNeverHiddenByALinkThatDrops() {
        XCTAssertEqual(moment { $0.isNavigating = true; $0.phase = .joiningWifi }, .joining, "«Conectar y salir»")
        XCTAssertEqual(moment { $0.isNavigating = true; $0.phase = .error }, .failed)
        XCTAssertEqual(moment { $0.isNavigating = true; $0.phase = .streaming; $0.reachedDash = true }, .riding)
        XCTAssertEqual(moment { $0.isNavigating = true; $0.phase = .reconnecting; $0.reachedDash = true }, .guided)
        XCTAssertEqual(moment { $0.isNavigating = true; $0.phase = .error; $0.reachedDash = true }, .guided)
        XCTAssertEqual(moment { $0.isNavigating = true; $0.phase = .stopped }, .guided)
        XCTAssertEqual(moment { $0.isNavigating = true; $0.isPaused = true; $0.phase = .waitingForBike; $0.reachedDash = true }, .paused)
    }

    func testAPickedPlaceComesFirstAndAFinishedTripWaitsItsTurn() {
        for phase in ConnectionPhase.allCases {
            XCTAssertEqual(moment { $0.hasPreview = true; $0.phase = phase; $0.hasBike = false }, .destination)
        }
        XCTAssertEqual(moment { $0.hasSummary = true }, .arrived)
        XCTAssertEqual(moment { $0.hasSummary = true; $0.phase = .streaming; $0.reachedDash = true }, .arrived)
        XCTAssertEqual(moment { $0.hasSummary = true; $0.phase = .waitingForBike; $0.reachedDash = true }, .arrived)
        XCTAssertEqual(moment { $0.hasSummary = true; $0.phase = .linking }, .joining, "connecting again")
        XCTAssertEqual(moment { $0.hasSummary = true; $0.isNavigating = true; $0.phase = .streaming }, .riding)
    }

    func testTheStepsToTheDash() {
        func all(_ phase: ConnectionPhase, failed: ConnectionPhase? = nil, found: Bool = false) -> [HomeStepState] {
            HomeLinkStep.allCases.map { HomeLinkSteps.state($0, phase: phase, failedPhase: failed, dashFound: found) }
        }
        XCTAssertEqual(all(.joiningWifi), [.now, .next, .next])
        XCTAssertEqual(all(.linking), [.done, .now, .next])
        XCTAssertEqual(all(.linking, found: true), [.done, .done, .now])
        XCTAssertEqual(all(.streaming), [.done, .done, .done])
        XCTAssertEqual(all(.error, failed: .joiningWifi), [.failed, .next, .next])
        XCTAssertEqual(all(.error, failed: .linking), [.done, .failed, .next])
        XCTAssertEqual(all(.error, failed: .streaming), [.done, .done, .failed])
        XCTAssertEqual(all(.error), [.done, .failed, .next])
        XCTAssertEqual(all(.idle), [.next, .next, .next])
    }

    func testThePlaceItselfAtTheHourOfArriving() {
        let h0: TimeInterval = 1_800_000_000 - 1_800_000_000.truncatingRemainder(dividingBy: 3600)
        func point(_ m: Double, _ t: Double, wetAt: Int) -> RouteSkyPoint {
            RouteSkyPoint(alongM: m, hours: (0 ..< 6).map { RouteSkyHour(time: h0 + Double($0) * 3600, tempC: t - Double($0), precipMm: $0 >= wetAt ? 1 : 0, code: $0 >= wetAt ? 61 : 3) })
        }
        let sky = RouteSky(elevation: [.init(alongM: 90_000, elevationM: 3_120), .init(alongM: 0, elevationM: 2_600)],
                           weather: [point(90_000, 12, wetAt: 4), point(0, 25, wetAt: 0)])
        let there = HomeArrival.read(sky, at: h0 + 2 * 3600 + 600)
        XCTAssertEqual(there.elevationM, 3_120)
        XCTAssertEqual(there.weather?.tempC, 10, "at the hour of arriving, not now")
        XCTAssertEqual(there.weather?.outlook, .dryUntil(h0 + 4 * 3600))
        XCTAssertNil(HomeArrival.read(sky, at: h0 + 9 * 3600).weather, "farther than the forecast")
    }

    func testTheSkyHereSaysWhenItChanges() {
        let h0: TimeInterval = 1_800_000_000 - 1_800_000_000.truncatingRemainder(dividingBy: 3600)
        func hours(_ wet: [Bool]) -> [RouteSkyHour] {
            wet.enumerated().map { RouteSkyHour(time: h0 + Double($0.offset) * 3600, tempC: 14, precipMm: $0.element ? 1 : 0, code: $0.element ? 61 : 3) }
        }
        let now = h0 + 1800
        XCTAssertEqual(HomeWeather.read(hours([false, false, false, true]), now: now)?.outlook, .dryUntil(h0 + 3 * 3600))
        XCTAssertEqual(HomeWeather.read(hours([true, true, false]), now: now)?.outlook, .wetUntil(h0 + 2 * 3600))
        XCTAssertEqual(HomeWeather.read(hours([false, false]), now: now)?.outlook, .dry)
        XCTAssertEqual(HomeWeather.read(hours([true]), now: now)?.outlook, .wet)
        XCTAssertNil(HomeWeather.read(hours([false]), now: h0 + 3601), "an old forecast says nothing")
        XCTAssertNil(HomeWeather.read(hours([false]), now: h0 - 1))
        XCTAssertNil(HomeWeather.read([], now: now))
        // Rain farther than 12 hours away is not today's problem.
        XCTAssertEqual(HomeWeather.read(hours(Array(repeating: false, count: 13) + [true]), now: now)?.outlook, .dry)
    }

    func testTheFuelLineOfTheChecklist() {
        XCTAssertNil(HomeNotice.fuel(.unknown, searching: false))
        XCTAssertEqual(HomeNotice.fuel(.notNeeded(marginKm: 172), searching: false), .fuelOK(marginKm: 172))
        var need = RefuelNeed(window: RefuelWindow(startM: 0, endM: 40_000), reserveAtM: 40_000, routeLengthM: 128_000,
                              progressM: 5_000, onReserve: false, trusted: true)
        XCTAssertEqual(HomeNotice.fuel(.needed(need), searching: true), .fuelStop(inM: nil, searching: true))
        need.reserveAtM = 130_000
        XCTAssertEqual(HomeNotice.fuel(.needed(need), searching: false), .fuelTight)
        let place = Place(name: "Estación Norte", lat: 4.7, lon: -74, category: "fuel")
        need.options = [RefuelOption(station: RouteStation(place: place, alongM: 25_000, offRouteM: 100), inWindow: true, lastChance: false)]
        XCTAssertEqual(HomeNotice.fuel(.needed(need), searching: false), .fuelStop(inM: 20_000, searching: false))
    }

    func testTheSkyLinesOfTheChecklist() {
        XCTAssertEqual(HomeNotice.sky(nil, loading: true, failed: false), [.loadingSky])
        XCTAssertEqual(HomeNotice.sky(nil, loading: false, failed: true), [.noSky])
        XCTAssertEqual(HomeNotice.sky(nil, loading: false, failed: false), [])
    }
}

@MainActor
final class HomeModelTests: XCTestCase {
    nonisolated private static let mPerDegLat = GeoMath.metresPerDegree
    nonisolated private static let base = GeoPoint(lat: FuelFix.baseLat, lon: FuelFix.baseLon)

    private static func place(_ name: String, north m: Double, category: String = "city") -> Place {
        Place(name: name, lat: base.lat + m / mPerDegLat, lon: base.lon, category: category)
    }

    private static func route(km: Int) -> Route {
        let pts = (0 ... km * 2).map { TrackPoint(lat: base.lat + Double($0) * 500 / mPerDegLat, lon: base.lon) }
        return Route(points: pts, distanceM: Double(km) * 1000, durationSec: Double(km) * 60, label: "Fast")
    }

    private func fix(_ env: FuelTestEnv, north m: Double = 0, speed: Double = 0, altitude: Double? = nil, accuracy: Double = 5) -> LocationFix {
        LocationFix(lat: Self.base.lat + m / Self.mPerDegLat, lon: Self.base.lon, speedMps: speed, accuracyM: accuracy,
                    altitudeM: altitude, timeMs: env.nowMs)
    }

    /// Requests answered here; how many, and for which points.
    private final class Calls: @unchecked Sendable {
        let here = Locked<[RouteSkySample]>([])
        let elevation = Locked(0)
        let forecast = Locked(0)
        let stations = Locked(0)
        let offline = Locked(false)
    }

    private func fake(_ env: FuelTestEnv) -> Calls {
        let calls = Calls()
        let hour0 = (env.wall.current.timeIntervalSince1970 / 3600).rounded(.down) * 3600
        let home = env.model.home
        home.previewDebounce = 0
        home.forecastQuery = { samples in
            calls.here.withLock { $0 += samples }
            if calls.offline.current { throw HTTPClientError.noNetwork }
            return samples.map { s in
                RouteSkyPoint(alongM: s.alongM, hours: (0 ..< 6).map { RouteSkyHour(time: hour0 + Double($0) * 3600, tempC: 14, precipMm: $0 == 4 ? 2 : 0, code: $0 == 4 ? 61 : 3) })
            }
        }
        home.stationQuery = {
            calls.stations.withLock { $0 += 1 }
            if calls.offline.current { throw HTTPClientError.noNetwork }
            return await [Self.place("Estación del Alto", north: 9_000, category: "fuel"), Self.place("Estación Norte", north: 4_000, category: "fuel")]
        }
        let pack = env.model.tripPack
        pack.tileTemplate = { "https://tiles.example.com/{z}/{x}/{y}.png" }
        pack.speedQuery = { _ in [] }
        pack.stationQuery = { _ in [] }
        pack.elevationQuery = { samples in
            calls.elevation.withLock { $0 += 1 }
            if calls.offline.current { throw HTTPClientError.noNetwork }
            return samples.map { RouteSkyElevation(alongM: $0.alongM, elevationM: 2_600 + $0.alongM) }
        }
        pack.forecastQuery = { samples in
            calls.forecast.withLock { $0 += 1 }
            if calls.offline.current { throw HTTPClientError.noNetwork }
            return samples.map { RouteSkyPoint(alongM: $0.alongM, hours: [RouteSkyHour(time: hour0, tempC: 6, precipMm: 3, code: 63)]) }
        }
        return calls
    }

    // MARK: Places

    func testUpToThreePlacesWithTheirDistance() async {
        let env = FuelTestEnv()
        _ = fake(env)
        let home = env.model.home
        XCTAssertEqual(home.places.map(\.kind), [.nearby(chip: DeckModel.nearbyChips[0]), .nearby(chip: DeckModel.nearbyChips[1]),
                                                 .nearby(chip: DeckModel.nearbyChips[2])], "nothing saved: searches nearby")
        env.model.navigation.saveFavorite(Self.place("Café La Curva", north: 38_000))
        env.model.navigation.saveFavorite(Self.place("Mirador del Alto", north: 64_000))
        env.model.navigation.setHome(Self.place("Casa", north: 1_000))
        XCTAssertEqual(home.places.count, 3)
        XCTAssertEqual(home.places.first?.kind, .home, "no position yet: home may be far")
        XCTAssertNil(home.places.first?.distanceM)
        env.h.location.emit(fix(env))
        XCTAssertNotNil(home.here)
        XCTAssertFalse(home.places.contains { $0.kind == .home }, "at home already")
        let cafe = home.places.first { $0.place?.name == "Café La Curva" }
        XCTAssertEqual(cafe?.distanceM ?? 0, 38_000, accuracy: 200)
        XCTAssertEqual(cafe?.isReachable, true)
        XCTAssertEqual(home.places.filter { if case .nearby = $0.kind { return true }; return false }.count, 1)
        env.h.location.emit(fix(env, north: 20_000))
        XCTAssertEqual(home.places.first?.kind, .home, "19 km away: home comes first")
    }

    // MARK: The sky here

    func testTheSkyHereIsAskedOnceRoundedAndOnlyOnScreen() async {
        let env = FuelTestEnv()
        let calls = fake(env)
        let home = env.model.home
        env.h.location.emit(fix(env, north: 333))
        await settle()
        XCTAssertEqual(calls.here.current.count, 0, "Home is not on screen")
        home.setVisible(true)
        let ok = await eventually { home.weather != nil }
        XCTAssertTrue(ok)
        XCTAssertEqual(home.weather?.tempC, 14)
        guard case .dryUntil? = home.weather?.outlook else { return XCTFail("\(String(describing: home.weather))") }
        let asked = calls.here.current
        XCTAssertEqual(asked.count, 1)
        XCTAssertEqual(asked.first?.lat ?? 0, 4.6, accuracy: 1e-9, "two decimals: about 1 km")
        XCTAssertEqual(asked.first?.lon ?? 0, -74.08, accuracy: 1e-9)
        // Moving a little, or looking again: nothing is asked.
        env.h.location.emit(fix(env, north: 2_000))
        home.setVisible(false)
        home.setVisible(true)
        await settle()
        XCTAssertEqual(calls.here.current.count, 1)
        // Farther away: asked again.
        env.h.location.emit(fix(env, north: 9_000))
        let again = await eventually { calls.here.current.count == 2 }
        XCTAssertTrue(again)
        home.setVisible(false)
    }

    func testWithoutSignalTheSkyWaitsAndSaysNothing() async {
        let env = FuelTestEnv()
        let calls = fake(env)
        calls.offline.set(true)
        let home = env.model.home
        env.h.location.emit(fix(env))
        home.setVisible(true)
        let asked = await eventually { calls.here.current.count == 1 }
        XCTAssertTrue(asked)
        await settle()
        XCTAssertNil(home.weather)
        env.h.location.emit(fix(env, north: 200))
        await settle()
        XCTAssertEqual(calls.here.current.count, 1, "not on every fix")
        calls.offline.set(false)
        env.clock.jump(home.retryAfter + 1)
        env.h.location.emit(fix(env, north: 400))
        let ok = await eventually { home.weather != nil }
        XCTAssertTrue(ok)
        home.setVisible(false)
    }

    // MARK: Position

    func testGPSRunsOnlyUntilTheFirstGoodFix() async {
        let env = FuelTestEnv()
        _ = fake(env)
        let home = env.model.home
        XCTAssertFalse(env.h.location.isUpdating)
        home.setVisible(true)
        XCTAssertTrue(env.h.location.isUpdating)
        env.h.location.emit(fix(env, accuracy: 900))
        XCTAssertTrue(env.h.location.isUpdating, "too coarse")
        XCTAssertNil(home.here)
        env.h.location.emit(fix(env))
        XCTAssertFalse(env.h.location.isUpdating)
        home.setVisible(false)
        home.setVisible(true)
        XCTAssertFalse(env.h.location.isUpdating, "the position is fresh")
        home.setVisible(false)
        env.clock.jump(home.fixMaxAge + 1)
        home.setVisible(true)
        XCTAssertTrue(env.h.location.isUpdating)
        home.setVisible(false)
        XCTAssertFalse(env.h.location.isUpdating, "Home left the screen")
    }

    func testHomeNeverAsksForThePermission() async {
        let env = FuelTestEnv()
        _ = fake(env)
        env.h.location.permission = .notDetermined
        env.model.home.setVisible(true)
        XCTAssertFalse(env.h.location.isUpdating)
        XCTAssertEqual(env.h.location.permission, .notDetermined)
        env.model.home.setVisible(false)
    }

    // MARK: Fuel

    func testLowFuelShowsItsReachAndTheNearestStation() async {
        let env = FuelTestEnv()
        let calls = fake(env)
        env.setUp450MT()
        let home = env.model.home
        env.h.location.emit(fix(env))
        home.setVisible(true)
        XCTAssertFalse(home.isFuelLow)
        XCTAssertNil(home.fuelReach)
        await settle()
        XCTAssertEqual(calls.stations.current, 0)
        // Ride until the range is low (the counter runs in a session).
        env.startCountable()
        let full = env.fuel.current?.estimate.kmToReserve ?? 0
        let ridden = env.rideKm(full - 40, everyMs: 5000)
        env.endSession()
        XCTAssertTrue(home.isFuelLow, "\(String(describing: env.fuel.current?.estimate.state))")
        let last = ridden.last!.point
        guard let reach = home.fuelReach else { return XCTFail("no reach") }
        let km = env.fuel.current?.estimate.kmToReserve ?? 0
        XCTAssertEqual(reach.radiusM, km * 1000 / 1.3, accuracy: 1)
        XCTAssertLessThan(GeoMath.haversineM(reach.center, last), 300)
        env.model.navigation.saveFavorite(Place(name: "Laguna Verde", lat: last.lat + 60_000 / Self.mPerDegLat, lon: last.lon, category: "city"))
        env.model.navigation.saveFavorite(Place(name: "Café La Curva", lat: last.lat + 10_000 / Self.mPerDegLat, lon: last.lon, category: "city"))
        XCTAssertEqual(home.places.first { $0.place?.name == "Laguna Verde" }?.isReachable, false)
        XCTAssertEqual(home.places.first { $0.place?.name == "Café La Curva" }?.isReachable, true)
        let found = await eventually { home.station != nil }
        XCTAssertTrue(found)
        XCTAssertEqual(home.station?.place?.name, "Estación del Alto", "the nearest from here")
        let asked = calls.stations.current
        XCTAssertLessThanOrEqual(asked, Int(full / 3) + 2)
        // Refuelled: neither.
        env.advance(60)
        _ = env.fuel.logRefuel(RefuelInput(kind: .full), for: env.bike.id)
        XCTAssertFalse(home.isFuelLow)
        XCTAssertNil(home.station)
        XCTAssertNil(home.fuelReach)
        home.setVisible(false)
    }

    // MARK: The road to a picked place

    private func pickedEnv() -> FuelTestEnv {
        FuelTestEnv { s in
            let http = PreviewHTTPClient()
            http.respond(toPrefix: OsrmRouter.baseURL,
                         with: HTTPResponse(status: 200, headers: ["content-type": "application/json"], body: Data(FuelModelTests.osrm333m.utf8)))
            s.http = http
        }
    }

    func testAPickedPlaceShowsItsRoadAndSettingOffAsksNothingTwice() async {
        let env = pickedEnv()
        let calls = fake(env)
        let home = env.model.home
        env.h.location.emit(fix(env))
        home.setVisible(true)
        XCTAssertEqual(home.moment, .ready)
        home.pick(Self.place("Mirador del Alto", north: 333))
        let picked = await eventually { home.moment == .destination && home.previewInsights?.hasWeather == true }
        XCTAssertTrue(picked, "\(home.moment)")
        XCTAssertEqual(home.previewInsights?.doneM, 0)
        XCTAssertNotNil(home.previewArrival?.weather)
        XCTAssertNotNil(home.previewArrival?.elevationM)
        XCTAssertTrue(home.checklist.contains { $0.id == "rain" }, "\(home.checklist)")
        XCTAssertFalse(home.isLoadingPreviewSky)
        XCTAssertEqual(home.routeOptions.filter(\.isSelected).count, 1)
        XCTAssertEqual(calls.elevation.current, 1)
        XCTAssertEqual(calls.forecast.current, 1)
        env.model.navigation.go()
        let going = await eventually { env.model.tripPack.status == .ready }
        XCTAssertTrue(going, "\(env.model.tripPack.status)")
        XCTAssertEqual(calls.elevation.current, 1, "the trip pack took what Home had")
        XCTAssertEqual(calls.forecast.current, 1)
        XCTAssertNil(home.previewInsights)
        XCTAssertNil(home.previewArrival)
        XCTAssertEqual(home.moment, .guided, "no dash: the phone guides")
        home.setVisible(false)
    }

    func testWithoutSignalThePickedRoadSaysSoAndTriesAgain() async {
        let env = pickedEnv()
        let calls = fake(env)
        calls.offline.set(true)
        let home = env.model.home
        env.h.location.emit(fix(env))
        home.setVisible(true)
        home.pick(Self.place("Mirador del Alto", north: 333))
        let failed = await eventually { home.previewSkyFailed }
        XCTAssertTrue(failed)
        XCTAssertTrue(home.checklist.contains(.noSky))
        XCTAssertNil(home.previewInsights)
        env.model.navigation.cancelPreview()
        let back = await eventually { home.moment == .ready }
        XCTAssertTrue(back)
        XCTAssertFalse(home.previewSkyFailed)
        home.setVisible(false)
    }

    // MARK: The trip that ended

    private func startTrip(_ env: FuelTestEnv) async {
        env.core.navigation.resumeTrip(ActiveTrip(target: .place(Self.place("Mirador del Alto", north: 40_000)), route: Self.route(km: 40),
                                                  doneM: 0, startedAtMs: env.nowMs, savedAtMs: env.nowMs, lastPoint: Self.base, pausedAtMs: nil))
        _ = await eventually { env.model.navigation.snapshot.mode.isNavigating }
    }

    func testArrivingLeavesASummaryUntilClosed() async {
        let env = FuelTestEnv()
        _ = fake(env)
        let home = env.model.home
        let lines = await FuelTestEnv.captureLog {
            await self.startTrip(env)
            XCTAssertEqual(home.moment, .guided)
            for m in stride(from: 0.0, through: 39_900, by: 300) {
                env.h.location.emit(self.fix(env, north: m, speed: 20, altitude: 2_600 + (m < 20_000 ? m : 40_000 - m) / 40))
            }
            env.clock.jump(2 * 3600)
            env.h.location.emit(self.fix(env, north: 39_995, speed: 3))
            let arrived = await eventually { home.summary != nil }
            XCTAssertTrue(arrived)
        }
        XCTAssertEqual(home.moment, .arrived)
        XCTAssertEqual(home.summary?.place.name, "Mirador del Alto")
        XCTAssertEqual(home.summary?.distanceM ?? 0, 40_000, accuracy: 400)
        XCTAssertEqual(home.summary?.highestM ?? 0, 3_100, accuracy: 10)
        XCTAssertEqual(home.summary?.movingSec ?? 0, 7_200, accuracy: 30)
        XCTAssertEqual(home.summary?.stops, 0)
        XCTAssertGreaterThan(home.summary?.track.count ?? 0, 50)
        XCTAssertFalse(lines.contains { $0.hasPrefix("HOME") && ($0.contains("Mirador") || $0.contains("4.")) }, "\(lines)")
        home.closeSummary()
        XCTAssertNil(home.summary)
        let closed = await eventually { env.model.navigation.snapshot.arrival == nil }
        XCTAssertTrue(closed, "the dash's card goes too")
        XCTAssertEqual(home.moment, .ready)
    }

    func testStopsDoNotCountAsRidingAndEndingLeavesNothing() async {
        let env = FuelTestEnv()
        _ = fake(env)
        let home = env.model.home
        let c = env.model.continuity
        await startTrip(env)
        c.linkChanged(.live)
        env.h.location.emit(fix(env, north: 1_000, speed: 14))
        env.h.location.emit(fix(env, north: 1_100, speed: 0))
        c.linkChanged(.down)
        env.clock.jump(16)
        env.h.location.emit(fix(env, north: 1_100, speed: 0))
        XCTAssertNotNil(c.pausedSince)
        let paused = await eventually { env.model.navigation.snapshot.guidancePaused }
        XCTAssertTrue(paused)
        XCTAssertEqual(home.moment, .paused)
        env.model.navigation.endNavigation()
        let ended = await eventually { !env.model.navigation.snapshot.mode.isNavigating }
        XCTAssertTrue(ended)
        XCTAssertNil(home.summary, "ended by hand: no arrival")
        XCTAssertEqual(home.moment, .ready)
    }

    // MARK: The link

    func testTheFailedStepIsRemembered() async {
        let env = FuelTestEnv { s in s.wifi = PreviewWifi(supportsAutomaticJoin: true) }
        _ = fake(env)
        let h = env.h
        h.connection.tuning.linkTimings = AppTestHarness.fastTimings
        h.connection.connect()
        XCTAssertEqual(env.model.home.moment, .joining)
        let failed = await eventually { h.connection.phase == .error }
        XCTAssertTrue(failed)
        XCTAssertEqual(env.model.home.moment, .failed)
        XCTAssertNotNil(h.connection.failedPhase)
        XCTAssertTrue(HomeLinkStep.allCases.contains { env.model.home.step($0) == .failed })
        h.connection.stop()
        XCTAssertNil(h.connection.failedPhase)
        XCTAssertEqual(env.model.home.moment, .ready)
    }

    /// The launch screens (`-uiScreen home…`) show each moment without a bike around.
    func testThePretendedLinkShowsEachMoment() async {
        for (phase, reached, moment) in [(ConnectionPhase.linking, false, HomeMoment.joining), (.error, false, .failed),
                                         (.waitingForBike, true, .waiting), (.streaming, false, .linked), (.mirroring, false, .mirroring)] {
            let env = FuelTestEnv()
            env.h.connection.showForScreenshot(phase, reachedDash: reached)
            XCTAssertEqual(env.model.home.moment, moment)
        }
        let env = FuelTestEnv()
        env.h.connection.showForScreenshot(.error)
        XCTAssertEqual(HomeLinkStep.allCases.map { env.model.home.step($0) }, [.done, .failed, .next])
        env.h.connection.stop()
        XCTAssertEqual(env.model.home.moment, .ready, "a pretended link stops like a real one")
    }

    func testThePretendedStopAndSummary() async {
        let env = FuelTestEnv()
        _ = fake(env)
        env.model.continuity.showPauseForScreenshot()
        XCTAssertNil(env.model.continuity.pausedSince, "nothing to pause")
        await startTrip(env)
        env.model.continuity.showPauseForScreenshot()
        XCTAssertEqual(env.model.home.moment, .paused)
        XCTAssertEqual(env.model.continuity.pausedSince.map { env.wall.current.timeIntervalSince($0) } ?? 0, 720, accuracy: 1)
        env.model.navigation.endNavigation()
        let ended = await eventually { !env.model.navigation.snapshot.mode.isNavigating }
        XCTAssertTrue(ended)
        env.model.home.showSummaryForScreenshot(Self.place("Mirador del Alto", north: 40_000), distanceM: 40_000, movingSec: 3_600, track: [])
        XCTAssertEqual(env.model.home.moment, .arrived)
    }

    func testWithoutABikeItIsTheFirstTime() async {
        let env = FuelTestEnv(seedBike: false)
        XCTAssertEqual(env.model.home.moment, .firstTime)
    }
}
