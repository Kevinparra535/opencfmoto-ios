// SPDX-License-Identifier: AGPL-3.0-or-later
// The trip pack (§15) in the app model: navigation starting packs the map, the speed limits and the stations
// once; the OSMF tile servers refuse the map part only; no network leaves it partial and it retries later; the
// trip ending clears it; a trip resumed after iOS ended the app uses the stored pack without the network.
import Foundation
import XCTest
@testable import OpenCfMotoAppModel
@testable import OpenCfMotoCore

@MainActor
final class TripPackModelTests: XCTestCase {
    nonisolated private static let mPerDegLat = GeoMath.metresPerDegree
    nonisolated private static let base = GeoPoint(lat: FuelFix.baseLat, lon: FuelFix.baseLon)
    nonisolated private static let customTemplate = "https://tiles.example.com/{z}/{x}/{y}.png"

    private static func route(km: Int) -> Route {
        let pts = (0 ... km * 2).map { TrackPoint(lat: base.lat + Double($0) * 500 / mPerDegLat, lon: base.lon) }
        return Route(points: pts, distanceM: Double(km) * 1000, durationSec: Double(km) * 60, label: "Fast")
    }

    private static let dest = Place(name: "Demo town", lat: base.lat + 40_000 / mPerDegLat, lon: base.lon, category: "city")
    nonisolated private static let station = Place(name: "Demo fuel", lat: base.lat + 20_000 / mPerDegLat, lon: base.lon + 0.0003,
                                       category: "fuel")

    private func trip(_ env: FuelTestEnv) -> ActiveTrip {
        ActiveTrip(target: .place(Self.dest), route: Self.route(km: 40), doneM: 0, startedAtMs: env.nowMs,
                   savedAtMs: env.nowMs, lastPoint: Self.base, pausedAtMs: nil)
    }

    private final class Calls: @unchecked Sendable {
        let limits = Locked(0)
        let stations = Locked(0)
        let offline = Locked(false)
        let sky = Locked(0)
    }

    /// Queries answered by fakes: one 90 km/h way along the whole route, one station half way.
    private func fake(_ env: FuelTestEnv, template: String = customTemplate) -> Calls {
        let calls = Calls()
        let pack = env.model.tripPack
        pack.tileTemplate = { template }
        let wayPoints = Self.route(km: 40).points
        pack.speedQuery = { _ in
            calls.limits.withLock { $0 += 1 }
            if calls.offline.current { throw HTTPClientError.noNetwork }
            return [SpeedLimitWay(limit: SpeedLimit(kmh: 90, label: "90"), points: wayPoints)]
        }
        pack.stationQuery = { _ in
            calls.stations.withLock { $0 += 1 }
            if calls.offline.current { throw HTTPClientError.noNetwork }
            return [Self.station]
        }
        pack.elevationQuery = { samples in
            calls.sky.withLock { $0 += 1 }
            if calls.offline.current { throw HTTPClientError.noNetwork }
            return samples.map { RouteSkyElevation(alongM: $0.alongM, elevationM: 2_600 + $0.alongM / 100) }
        }
        let now = env.core.services.now().timeIntervalSince1970
        pack.forecastQuery = { samples in
            calls.sky.withLock { $0 += 1 }
            if calls.offline.current { throw HTTPClientError.noNetwork }
            return samples.map { RouteSkyPoint(alongM: $0.alongM, hours: [RouteSkyHour(time: now - 1800, tempC: 14, precipMm: 0, code: 3)]) }
        }
        return calls
    }

    func testNavigatingPacksTheMapTheLimitsAndTheStations() async {
        let env = FuelTestEnv()
        let calls = fake(env)
        let pack = env.model.tripPack
        env.core.navigation.resumeTrip(trip(env))
        let ready = await eventually { pack.status == .ready }
        XCTAssertTrue(ready, "\(pack.status)")
        XCTAssertEqual(env.h.projection.packRequests.count, 1)
        let tiles = env.h.projection.packRequests.first ?? []
        XCTAssertGreaterThan(tiles.count, 100)
        XCTAssertEqual(Set(tiles.map(\.z)), [12, 14, 15, 16, 17])
        XCTAssertEqual(pack.mapFraction, 1)
        XCTAssertFalse(pack.mapRefused)
        XCTAssertEqual(pack.limitsTotal, 2, "40 km: two 25 km stretches")
        XCTAssertEqual(pack.limitsDone, 2)
        XCTAssertEqual(pack.stationsTotal, 1)
        XCTAssertEqual(pack.stationsDone, 1)
        XCTAssertEqual(pack.fraction, 1, accuracy: 1e-9)
        XCTAssertEqual(calls.limits.current, 2)
        XCTAssertEqual(calls.stations.current, 1)
        let cells = env.core.navigation.speedLimits.packedCells
        XCTAssertGreaterThan(cells.count, 100, "the cells along 40 km")
        XCTAssertTrue(cells.values.allSatisfy { $0.kmh == 90 })
        let saved = pack.store.load()
        XCTAssertEqual(saved?.stations, [Self.station])
        XCTAssertEqual(saved?.speedCells.count, cells.count)
        XCTAssertEqual(saved?.limitRanges.count, 2)
        XCTAssertEqual(calls.sky.current, 2, "one altitude and one weather request")
        XCTAssertEqual(pack.sky?.elevation.count, 81, "40 km at 500 m")
        XCTAssertEqual(pack.sky?.weather.count, 5, "40 km at 10 km")
        XCTAssertEqual(saved?.sky, pack.sky)

        // Another snapshot of the same route packs nothing again.
        pack.snapshotChanged()
        XCTAssertEqual(env.h.projection.packRequests.count, 1)
        XCTAssertEqual(calls.limits.current, 2)
    }

    func testTheOSMFServersRefuseTheMapOnly() async {
        let env = FuelTestEnv()
        let calls = fake(env, template: BikeSettings().tileURLTemplate)
        let pack = env.model.tripPack
        env.core.navigation.resumeTrip(trip(env))
        let ready = await eventually { pack.status == .ready }
        XCTAssertTrue(ready, "\(pack.status)")
        XCTAssertTrue(pack.mapRefused)
        XCTAssertNil(pack.mapFraction)
        XCTAssertTrue(env.h.projection.packRequests.isEmpty, "not one tile asked for")
        XCTAssertEqual(calls.limits.current, 2)
        XCTAssertEqual(calls.stations.current, 1)
        XCTAssertEqual(pack.fraction, 1, accuracy: 1e-9, "the refused map does not count")
    }

    // MARK: Stadia Maps (navigation-dash.md §10.5)

    static let stadia = MapTileSource.stadiaPresets[0].template

    /// With a key, Stadia packs the map — held to its 2,500-tile limit — and the app's key reaches the tile cache.
    func testStadiaWithAKeyPacksTheMapUpToItsTileLimit() async {
        let env = FuelTestEnv { $0.builtInTileAPIKey = "built-in" }
        XCTAssertEqual(env.h.projection.tileAPIKey, "built-in", "pushed at start")
        _ = fake(env, template: Self.stadia)
        let pack = env.model.tripPack
        var wide = TripPackPolicy.standard
        wide.maxTiles = 100_000
        pack.tilePolicy = wide
        env.core.navigation.resumeTrip(trip(env))
        let asked = await eventually { !env.h.projection.packRequests.isEmpty }
        XCTAssertTrue(asked)
        XCTAssertFalse(pack.mapRefused)
        let planned = TripPackPlanner.tiles(route: Self.route(km: 40).points, policy: wide,
                                            maxZoom: MapProjection.defaultMaxTileZoom).tiles.count
        let sent = env.h.projection.packRequests.first?.count ?? 0
        XCTAssertEqual(sent, min(planned, MapTileSource.stadiaPackMaxTiles))
        XCTAssertLessThanOrEqual(sent, 2_500)
    }

    /// Stadia without any key would get 401 on every tile: the map is refused, the rest is still packed.
    func testStadiaWithoutAKeyRefusesTheMapOnly() async {
        let env = FuelTestEnv()
        _ = fake(env, template: Self.stadia)
        let pack = env.model.tripPack
        env.core.navigation.resumeTrip(trip(env))
        let ready = await eventually { pack.status == .ready }
        XCTAssertTrue(ready, "\(pack.status)")
        XCTAssertTrue(pack.mapRefused)
        XCTAssertTrue(env.h.projection.packRequests.isEmpty)
    }

    /// The rider's own key (Keychain) wins over the built-in one, and clearing it falls back; neither is in the
    /// settings export.
    func testTheRidersKeyWinsAndStaysOutOfTheExport() async {
        let env = FuelTestEnv { $0.builtInTileAPIKey = "built-in" }
        let settings = env.model.settings
        XCTAssertFalse(settings.hasOwnTileAPIKey)
        XCTAssertTrue(settings.hasBuiltInTileAPIKey)
        settings.setTileAPIKey("  mine ")
        XCTAssertEqual(env.h.projection.tileAPIKey, "mine")
        XCTAssertEqual(env.secrets.secret(forKey: AppCore.tileAPIKeySecret), "mine")
        XCTAssertTrue(settings.hasOwnTileAPIKey)
        let exported = SettingsBackup.exportJSON(from: env.core.settings, bikeId: env.core.garage.selected?.id,
                                                 profileName: "test", appVersion: "1")
        XCTAssertFalse(exported.contains("mine"))
        settings.setTileAPIKey("")
        XCTAssertEqual(env.h.projection.tileAPIKey, "built-in")
        XCTAssertNil(env.secrets.secret(forKey: AppCore.tileAPIKeySecret))
        XCTAssertFalse(settings.hasOwnTileAPIKey)
        settings.setTileURLTemplate(Self.stadia)
        XCTAssertTrue(settings.tilesWorkOffline)
        settings.setTileURLTemplate(BikeSettings().tileURLTemplate)
        XCTAssertFalse(settings.tilesWorkOffline, "OpenStreetMap: no offline map")
    }

    func testNoNetworkLeavesItPartialAndItRetriesLater() async {
        let env = FuelTestEnv()
        let calls = fake(env)
        calls.offline.withLock { $0 = true }
        let pack = env.model.tripPack
        env.core.navigation.resumeTrip(trip(env))
        let partial = await eventually { pack.status == .partial }
        XCTAssertTrue(partial, "\(pack.status)")
        XCTAssertEqual(calls.limits.current, 1, "offline: the other stretch is not tried")
        XCTAssertEqual(calls.stations.current, 1)
        XCTAssertEqual(pack.limitsDone, 0)

        calls.offline.withLock { $0 = false }
        pack.snapshotChanged()
        XCTAssertEqual(pack.status, .partial, "not before the retry delay")
        XCTAssertEqual(calls.limits.current, 1)
        env.clock.jump(61)
        pack.snapshotChanged()
        let ready = await eventually { pack.status == .ready }
        XCTAssertTrue(ready, "\(pack.status)")
        XCTAssertEqual(pack.limitsDone, 2)
        XCTAssertEqual(pack.stationsDone, 1)
        XCTAssertNotNil(pack.sky)
    }

    func testEndingTheTripClearsThePack() async {
        let env = FuelTestEnv()
        _ = fake(env)
        let pack = env.model.tripPack
        env.core.navigation.resumeTrip(trip(env))
        _ = await eventually { pack.status == .ready }
        XCTAssertNotNil(pack.store.load())
        env.model.navigation.endNavigation()
        let idle = await eventually { pack.status == .idle }
        XCTAssertTrue(idle)
        XCTAssertNil(pack.store.load())
        XCTAssertNil(pack.sky)
        XCTAssertTrue(env.core.navigation.speedLimits.packedCells.isEmpty)
        XCTAssertGreaterThanOrEqual(env.h.projection.packCancels, 1)
    }

    /// iOS ended the app at a stop with no coverage: the resumed trip gets its limits and stations from the file.
    func testAResumedTripUsesTheStoredPackWithoutTheNetwork() async {
        let env = FuelTestEnv()
        _ = fake(env)
        env.core.navigation.resumeTrip(trip(env))
        _ = await eventually { env.model.tripPack.status == .ready }
        let stored = env.core.navigation.speedLimits.packedCells

        let files = env.core.services.files
        let env2 = FuelTestEnv(kv: env.kv, secrets: env.secrets, wall: env.wall, seedBike: false) { s in s.files = files }
        let calls2 = fake(env2)
        calls2.offline.withLock { $0 = true }
        let pack2 = env2.model.tripPack
        env2.core.navigation.resumeTrip(trip(env2))
        let ready = await eventually { pack2.status == .ready }
        XCTAssertTrue(ready, "\(pack2.status)")
        XCTAssertEqual(calls2.limits.current, 0, "nothing asked for again")
        XCTAssertEqual(calls2.stations.current, 0)
        XCTAssertEqual(calls2.sky.current, 0)
        XCTAssertEqual(pack2.sky, env.model.tripPack.sky)
        XCTAssertEqual(env2.core.navigation.speedLimits.packedCells, stored)
        XCTAssertEqual(pack2.limitsDone, 2)
        XCTAssertEqual(pack2.stationsDone, 1)
    }

    /// A different route drops the stored pack of the old one.
    func testANewRouteReplacesTheStoredPack() async {
        let env = FuelTestEnv()
        _ = fake(env)
        let pack = env.model.tripPack
        env.core.navigation.resumeTrip(trip(env))
        _ = await eventually { pack.status == .ready }
        let oldKey = pack.store.load()?.key
        var other = trip(env)
        other.route = Self.route(km: 30)
        env.core.navigation.resumeTrip(other)
        let replaced = await eventually { pack.store.load().map { $0.key != oldKey } ?? false && pack.status == .ready }
        XCTAssertTrue(replaced)
        XCTAssertEqual(pack.limitsTotal, 2, "30 km: 25 + 5")
    }

    func testTheStoreRejectsAnotherFormat() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = TripPackStore(directory: dir)
        var f = TripPackFile(key: "k")
        f.speedCells = ["4.600,-74.080": SpeedLimit(kmh: 60, label: "60")]
        f.limitRanges = [0 ... 25_000]
        store.save(f)
        XCTAssertEqual(store.load(), f)
        // A build-8 file (no sky) still loads.
        let old = #"{"format":"opencfmoto.trippack","version":1,"key":"k","speedCells":{},"limitRanges":[],"stations":[],"stationRanges":[]}"#
        try Data(old.utf8).write(to: store.url)
        XCTAssertNil(try XCTUnwrap(store.load()).sky)
        f.sky = RouteSky(elevation: [RouteSkyElevation(alongM: 0, elevationM: 1), RouteSkyElevation(alongM: 1, elevationM: 2)])
        store.save(f)
        XCTAssertEqual(store.load()?.sky, f.sky)
        f.version = 2
        store.save(f)
        XCTAssertNil(store.load())
        store.clear()
        XCTAssertNil(store.load())
        try? FileManager.default.removeItem(at: dir)
    }

    // MARK: The finer altitude

    /// 120 km: a point every 1.2 km first, then the ones between them (the climbs need them), once and stored.
    func testALongRouteGetsItsFinerAltitudeOnceAndKeepsIt() async {
        let env = FuelTestEnv()
        let calls = fake(env)
        let pack = env.model.tripPack
        pack.finePause = 0
        let end = Place(name: "Far town", lat: Self.base.lat + 120_000 / Self.mPerDegLat, lon: Self.base.lon, category: "city")
        env.core.navigation.resumeTrip(ActiveTrip(target: .place(end), route: Self.route(km: 120), doneM: 0, startedAtMs: env.nowMs,
                                                  savedAtMs: env.nowMs, lastPoint: Self.base, pausedAtMs: nil))
        let coarse = await eventually { pack.sky?.hasElevation == true && pack.sky?.hasWeather == true }
        XCTAssertTrue(coarse)
        let fine = await eventually { env.clock.jump(5); pack.snapshotChanged(); return pack.sky?.isFine == true }
        XCTAssertTrue(fine)
        XCTAssertEqual(pack.sky?.elevation.count, 99 * 4 + 1)
        XCTAssertEqual(pack.store.load()?.sky?.isFine, true)
        XCTAssertTrue(pack.sky?.hasWeather ?? false, "the forecast stays")
        let asked = calls.sky.current
        for _ in 0 ..< 5 { env.clock.jump(60); pack.snapshotChanged() }
        await settle(0.05)
        XCTAssertEqual(calls.sky.current, asked, "nothing is asked twice")
    }

    func testWithoutSignalTheFinerAltitudeWaitsAndTheRestIsReady() async {
        let env = FuelTestEnv()
        _ = fake(env)
        let pack = env.model.tripPack
        pack.finePause = 0
        let down = Locked(true)
        pack.elevationQuery = { samples in
            // The first request gets through; the finer ones find no signal at first.
            if samples.first?.alongM != 0, down.current { throw HTTPClientError.noNetwork }
            return samples.map { RouteSkyElevation(alongM: $0.alongM, elevationM: 1_000) }
        }
        let end = Place(name: "Far town", lat: Self.base.lat + 120_000 / Self.mPerDegLat, lon: Self.base.lon, category: "city")
        env.core.navigation.resumeTrip(ActiveTrip(target: .place(end), route: Self.route(km: 120), doneM: 0, startedAtMs: env.nowMs,
                                                  savedAtMs: env.nowMs, lastPoint: Self.base, pausedAtMs: nil))
        let ready = await eventually { env.clock.jump(1); pack.snapshotChanged(); return pack.status == .ready }
        XCTAssertTrue(ready, "\(pack.status)")
        XCTAssertEqual(pack.sky?.isFine, false)
        down.withLock { $0 = false }
        let fine = await eventually { env.clock.jump(60); pack.snapshotChanged(); return pack.sky?.isFine == true }
        XCTAssertTrue(fine)
    }
}
