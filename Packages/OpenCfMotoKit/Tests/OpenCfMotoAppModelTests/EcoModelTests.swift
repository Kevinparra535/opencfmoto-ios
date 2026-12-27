// SPDX-License-Identifier: AGPL-3.0-or-later
// The deck ⇄ dash ecosystem in the app model (EcoModel, DeckModel): the dash gets nothing new until the deck is up
// or the road ahead has something to say; each deck command sparks the thread; the stored sky gives the rain ahead
// (on the dash with its wet stretch) and the profile asked from «Ruta»; a deck skip shows the song card; the bike
// off at a stop turns the deck into the pause screen and «Retomar ruta» resumes the guidance; lyrics come from the
// song, only while stopped; the dash's frame for the deck's map; no place, song or weather in the log.
import Foundation
import XCTest
@testable import OpenCfMotoAppModel
@testable import OpenCfMotoCore

@MainActor
final class EcoModelTests: XCTestCase {
    nonisolated private static let mPerDegLat = GeoMath.metresPerDegree
    nonisolated private static let base = GeoPoint(lat: FuelFix.baseLat, lon: FuelFix.baseLon)

    private static func route(km: Int) -> Route {
        let pts = (0 ... km * 2).map { TrackPoint(lat: base.lat + Double($0) * 500 / mPerDegLat, lon: base.lon) }
        return Route(points: pts, distanceM: Double(km) * 1000, durationSec: Double(km) * 60, label: "Fast")
    }

    private static let dest = Place(name: "Pueblo Demo", lat: base.lat + 40_000 / mPerDegLat, lon: base.lon, category: "city")

    private func trip(_ env: FuelTestEnv) -> ActiveTrip {
        ActiveTrip(target: .place(Self.dest), route: Self.route(km: 40), doneM: 0, startedAtMs: env.nowMs,
                   savedAtMs: env.nowMs, lastPoint: Self.base, pausedAtMs: nil)
    }

    /// The trip pack answered by fakes: a climb to the middle; rain at 10 and 20 km, 6 °C at 30 km.
    private func fakeSky(_ env: FuelTestEnv) {
        let pack = env.model.tripPack
        pack.tileTemplate = { "https://tiles.example.com/{z}/{x}/{y}.png" }
        pack.speedQuery = { _ in [] }
        pack.stationQuery = { _ in [] }
        pack.elevationQuery = { samples in
            samples.map { RouteSkyElevation(alongM: $0.alongM, elevationM: 2_600 + 400 * sin($0.alongM / 40_000 * .pi)) }
        }
        let now = env.core.services.now().timeIntervalSince1970
        pack.forecastQuery = { samples in
            samples.map { s in
                let km = Int((s.alongM / 1000).rounded())
                let wet = km == 10 || km == 20
                let temp: Double = km == 30 ? 6 : 14
                return RouteSkyPoint(alongM: s.alongM, hours: [RouteSkyHour(time: now + 1800, tempC: temp, precipMm: wet ? 3 : 0,
                                                                              code: wet ? 63 : 3)])
            }
        }
    }

    /// A fix on the straight road, `m` metres after its start.
    private func ride(_ env: FuelTestEnv, at m: Double, later: Int64 = 1) {
        env.emit([LocationFix(lat: Self.base.lat + m / Self.mPerDegLat, lon: Self.base.lon, speedMps: 15, accuracyM: 5,
                              timeMs: env.nowMs + later * 1_000)])
    }

    private func startTrip(_ env: FuelTestEnv) async -> Bool {
        fakeSky(env)
        env.core.navigation.resumeTrip(trip(env))
        return await eventually { env.model.deck.eco.insights?.hasWeather == true }
    }

    // MARK: The demo sky (-demoSeed)

    func testTheDemoSkyShowsEveryPartOfTheProfile() async {
        let env = FuelTestEnv()
        let pack = env.model.tripPack
        pack.tileTemplate = { "https://tiles.example.com/{z}/{x}/{y}.png" }
        pack.speedQuery = { _ in [] }
        pack.stationQuery = { _ in [] }
        env.model.useDemoSky()
        env.core.navigation.resumeTrip(trip(env))
        let ready = await eventually { env.model.deck.eco.insights?.hasWeather == true }
        XCTAssertTrue(ready)
        guard let profile = env.model.deck.eco.chartProfile else { return XCTFail("no profile") }
        XCTAssertNotNil(profile.rain, "rain ahead")
        XCTAssertEqual(profile.cold?.tempC ?? 99, 7, accuracy: 1, "coldest at the top")
        XCTAssertEqual(profile.warm?.tempC ?? 0, 24, accuracy: 1, "warmest at the end")
        XCTAssertNotNil(profile.climbsToM, "the road climbs")
        let samples = (0 ... 10).map { RouteSkySample(alongM: Double($0) * 4_000, lat: 0, lon: 0) }
        let e = DemoSky.elevation(samples).map(\.elevationM)
        XCTAssertGreaterThan(e[4], e[0] + 400)
        XCTAssertLessThan(e[10], e[4])
    }

    // MARK: Nothing new by default

    func testTheDashGetsNothingNewWithoutTheDeckOrTheRoadAhead() async {
        let env = FuelTestEnv()
        let eco = env.model.deck.eco
        XCTAssertNil(eco.dashEco())
        env.ride.enterDeck()
        XCTAssertEqual(eco.dashEco()?.deckLinked, true)
        env.ride.exitDeck()
        XCTAssertNil(eco.dashEco())
    }

    func testEveryDeckCommandSparksTheThread() async {
        let env = FuelTestEnv()
        let deck = env.model.deck
        env.ride.enterDeck()
        XCTAssertEqual(deck.eco.pulse, 0)
        deck.perform(.zoomIn)
        XCTAssertEqual(deck.eco.pulse, 1)
        XCTAssertNotNil(deck.eco.dashEco()?.pulseAt)
        deck.select(.music)
        XCTAssertEqual(deck.eco.pulse, 2)
        // The dash model carries it.
        env.ride.flushModel()
        XCTAssertEqual(env.ride.lastModel?.eco?.deckLinked, true)
        XCTAssertNotNil(env.ride.lastModel?.eco?.pulseAt)
    }

    // MARK: The road ahead

    func testTheStoredSkyGivesTheRainAheadOnTheDash() async {
        let env = FuelTestEnv()
        let ok = await startTrip(env)
        XCTAssertTrue(ok)
        let eco = env.model.deck.eco
        let i = try? XCTUnwrap(eco.insights)
        XCTAssertEqual(i?.rain?.startM ?? 0, 5_000, accuracy: 1, "half a sample before the first wet one")
        XCTAssertEqual(i?.rain?.endM ?? 0, 25_000, accuracy: 1)
        XCTAssertEqual(i?.rain?.intensity, .moderate)
        XCTAssertEqual(i?.coldAhead?.tempC, 6)
        let dash = eco.dashEco()?.rain
        XCTAssertEqual(dash?.inM ?? 0, 5_000, accuracy: 1)
        XCTAssertEqual(dash?.durationMin, 20, "20 km at the route's 1 km/min")
        XCTAssertEqual(dash?.coldAfterC, 6, "the cold comes after the rain")
        // The wet vertices (5…25 km at 500 m), one of margin each side.
        XCTAssertTrue((9 ... 10).contains(dash?.routePoints?.lowerBound ?? -1), "\(String(describing: dash?.routePoints))")
        XCTAssertTrue((50 ... 51).contains(dash?.routePoints?.upperBound ?? -1), "\(String(describing: dash?.routePoints))")
        XCTAssertEqual(eco.rainVertices, dash?.routePoints, "the deck's map marks the same stretch")
        XCTAssertNil(dash?.cardSince, "no position yet: only the map's stretch")
        ride(env, at: 100)
        let shown = await eventually { eco.dashEco()?.rain?.cardSince != nil }
        XCTAssertTrue(shown, "its turn")
        // The card keeps its time while the same rain stays ahead.
        let since = eco.dashEco()?.rain?.cardSince
        ride(env, at: 160, later: 5)
        eco.snapshotChanged()
        XCTAssertEqual(eco.dashEco()?.rain?.cardSince, since)
    }

    func testRainFurtherThanThirtyKilometresWaitsOffTheDash() async {
        let env = FuelTestEnv()
        env.model.deck.eco.rainDashRangeM = 3_000
        let ok = await startTrip(env)
        XCTAssertTrue(ok)
        XCTAssertNotNil(env.model.deck.eco.insights?.rain, "the deck shows it")
        XCTAssertNil(env.model.deck.eco.dashEco()?.rain, "the dash waits")
    }

    func testTheProfileGoesOnTheDashFromRuta() async {
        let env = FuelTestEnv()
        let ok = await startTrip(env)
        XCTAssertTrue(ok)
        let deck = env.model.deck
        deck.select(.route)
        guard case let .main(view, tiles) = deck.page else { return XCTFail("\(deck.page)") }
        XCTAssertEqual(view, .route)
        let tile = tiles.first { $0.action == .dashProfile }
        XCTAssertEqual(tile?.isEnabled, true)
        XCTAssertEqual(tile?.isOn, false)
        deck.perform(.dashProfile)
        XCTAssertTrue(deck.eco.showsProfileOnDash)
        let profile = deck.eco.dashEco()?.profile
        XCTAssertEqual(profile?.points.count, 81, "40 km at 500 m")
        XCTAssertEqual(profile?.points.last?.fraction ?? 0, 1, accuracy: 1e-9)
        XCTAssertEqual(profile?.coldC, 6)
        XCTAssertEqual(deck.page.tiles.first { $0.action == .dashProfile }?.isOn, true)
        guard case let .main(still, _) = deck.page else { return XCTFail("\(deck.page)") }
        XCTAssertEqual(still, .route, "the profile keeps «Ruta» on")
        // Another view puts the map back.
        deck.select(.map)
        XCTAssertFalse(deck.eco.showsProfileOnDash)
        XCTAssertNil(deck.eco.dashEco()?.profile)
    }

    func testNoProfileWithoutAStoredSky() async {
        let env = FuelTestEnv()
        let pack = env.model.tripPack
        pack.speedQuery = { _ in [] }
        pack.stationQuery = { _ in [] }
        pack.elevationQuery = { _ in throw HTTPClientError.noNetwork }
        pack.forecastQuery = { _ in throw HTTPClientError.noNetwork }
        env.core.navigation.resumeTrip(trip(env))
        _ = await eventually { env.model.navigation.snapshot.mode.isNavigating }
        let deck = env.model.deck
        deck.select(.route)
        XCTAssertEqual(deck.page.tiles.first { $0.action == .dashProfile }?.isEnabled, false)
        deck.eco.toggleProfileOnDash()
        XCTAssertFalse(deck.eco.showsProfileOnDash)
    }

    // MARK: The pause

    func testTheBikeOffTurnsTheDeckIntoThePauseScreenAndRetomarResumes() async {
        let env = FuelTestEnv()
        let ok = await startTrip(env)
        XCTAssertTrue(ok)
        let continuity = env.model.continuity
        continuity.tracker.offDelay = 0
        continuity.linkChanged(.live)
        continuity.linkChanged(.down)
        let paused = await eventually { continuity.pausedSince != nil }
        XCTAssertTrue(paused)
        let deck = env.model.deck
        guard case let .paused(info, tiles) = deck.page else { return XCTFail("\(deck.page)") }
        XCTAssertEqual(tiles.map(\.action), [.resumeTrip, .endRoute])
        XCTAssertEqual(tiles.first?.style, .primary)
        XCTAssertNotNil(info.rain, "what waits ahead")
        XCTAssertEqual(info.cold?.tempC, 6)
        XCTAssertTrue(env.core.navigation.snapshot.guidancePaused)
        deck.perform(.resumeTrip)
        XCTAssertNil(continuity.pausedSince)
        let resumed = await eventually { !env.core.navigation.snapshot.guidancePaused }
        XCTAssertTrue(resumed)
        guard case .main = deck.page else { return XCTFail("\(deck.page)") }
        // The link is still down: no new pause until it comes back and drops again.
        continuity.linkChanged(.down)
        await settle(0.05)
        XCTAssertNil(continuity.pausedSince)
    }

    // MARK: «Movimiento»

    func testResumingAfterTheBikeWasOffRedrawsTheRouteOnTheDash() async {
        let env = FuelTestEnv()
        let ok = await startTrip(env)
        XCTAssertTrue(ok)
        let continuity = env.model.continuity
        XCTAssertNil(env.model.deck.eco.dashEco()?.resumedAt)
        continuity.tracker.offDelay = 0
        continuity.linkChanged(.live)
        continuity.linkChanged(.down)
        let paused = await eventually { continuity.pausedSince != nil }
        XCTAssertTrue(paused)
        XCTAssertNil(continuity.resumedAt)
        continuity.resumeNow()
        guard let at = continuity.resumedAt else { return XCTFail("no resume time") }
        XCTAssertEqual(env.model.deck.eco.dashEco()?.resumedAt, at, "the dash draws the route ahead again")
        env.clock.jump(DashEco.redrawDuration + 1.1)
        XCTAssertNil(env.model.deck.eco.dashEco()?.resumedAt, "only for a moment")
    }

    func testTheTurnCardBeatsFrom300MetresAndSweepsWhenTaken() async {
        let env = FuelTestEnv()
        let m = Self.mPerDegLat, mLon = m * cos(Self.base.lat * .pi / 180)
        // 1 km north, then 1 km east.
        let north = (0 ... 20).map { TrackPoint(lat: Self.base.lat + Double($0) * 50 / m, lon: Self.base.lon) }
        let east = (1 ... 20).map { TrackPoint(lat: Self.base.lat + 1000 / m, lon: Self.base.lon + Double($0) * 50 / mLon) }
        let route = Route(points: north + east, distanceM: 2000, durationSec: 120, label: "Fast")
        let dest = Place(name: "Pueblo Demo", lat: east.last!.lat, lon: east.last!.lon, category: "city")
        env.core.navigation.resumeTrip(ActiveTrip(target: .place(dest), route: route, doneM: 0, startedAtMs: env.nowMs,
                                                  savedAtMs: env.nowMs, lastPoint: Self.base, pausedAtMs: nil))
        env.ride.enterDeck()
        let eco = env.model.deck.eco
        func fix(north n: Double, east e: Double = 0, dt: Int64) -> LocationFix {
            LocationFix(lat: Self.base.lat + n / m, lon: Self.base.lon + e / mLon, speedMps: 10, accuracyM: 5,
                        timeMs: env.nowMs + dt)
        }
        env.emit([fix(north: 100, dt: 1000), fix(north: 200, dt: 2000)])
        _ = await eventually { env.core.navigation.snapshot.progress != nil }
        XCTAssertNil(eco.turnNearM, "800 m to the turn: quiet")
        XCTAssertNil(eco.dashEco()?.turnInM)
        env.emit([fix(north: 500, dt: 3000), fix(north: 800, dt: 4000)])
        let near = await eventually { eco.turnNearM != nil }
        XCTAssertTrue(near)
        XCTAssertEqual(eco.turnNearM ?? 0, 200, accuracy: 30)
        XCTAssertNotNil(eco.turnBeat())
        XCTAssertEqual(eco.dashEco()?.turnInM ?? 0, 200, accuracy: 30, "the dash beats with the deck")
        env.emit([fix(north: 960, dt: 5000)])
        _ = await eventually { (eco.turnNearM ?? 999) < 80 }
        XCTAssertNil(eco.dashEco()?.turnPassedAt)
        env.emit([fix(north: 1000, east: 60, dt: 6000), fix(north: 1000, east: 160, dt: 7000)])
        let passed = await eventually { eco.dashEco()?.turnPassedAt != nil }
        XCTAssertTrue(passed, "taking the turn sweeps the card")
        // Without the deck: no beat (the sweep still shows once).
        env.ride.exitDeck()
        XCTAssertNil(eco.dashEco()?.turnInM)
    }

    func testTheSongCardTakesTheCoversColourOnlyForThatSong() async {
        var port: PreviewMusic?
        let env = FuelTestEnv { s in
            let music = PreviewMusic(clock: s.clock, queue: [MusicTrack(id: "demo1", title: "Demo", duration: 200),
                                                             MusicTrack(id: "demo2", title: "Otra", duration: 180)],
                                     playing: true, position: 0)
            port = music
            s.music = music
        }
        guard let port else { return XCTFail("no port") }
        let eco = env.model.deck.eco
        env.ride.enterDeck()
        eco.setCoverTint(0x2FB5C9, trackID: "demo1")
        XCTAssertNil(eco.coverTint, "no song yet: nothing to colour")
        await env.model.music.setEnabled(true)
        env.model.music.setDashActive(true)
        port.simulate(index: 0, playing: true, position: 0)
        let playing = await eventually { env.model.music.snapshot.track?.id == "demo1" }
        XCTAssertTrue(playing)
        eco.setCoverTint(0x2FB5C9, trackID: "demo2")
        XCTAssertNil(eco.coverTint, "another song's colour is ignored")
        eco.setCoverTint(0x2FB5C9, trackID: "demo1")
        XCTAssertEqual(eco.coverTint, 0x2FB5C9)
        XCTAssertEqual(eco.dashEco()?.songTint, 0x2FB5C9)
        // The next song keeps the old colour off the dash until its own is measured.
        port.simulate(index: 1, playing: true, position: 0)
        let next = await eventually { env.model.music.snapshot.track?.id == "demo2" }
        XCTAssertTrue(next)
        XCTAssertNil(eco.dashEco()?.songTint)
    }

    // MARK: Lyrics

    func testTheLyricsFollowTheSongOnlyWhileStopped() async {
        var port: PreviewMusic?
        let env = FuelTestEnv { s in
            let music = PreviewMusic(clock: s.clock, queue: [MusicTrack(id: "demo1", title: "Demo", duration: 200)],
                                     playing: true, position: 0)
            music.lyricsByTrack = ["demo1": "[00:00.50]Primera\n[00:10.00]Segunda\n[00:20.00]Tercera"]
            port = music
            s.music = music
        }
        guard let port else { return XCTFail("no port") }
        await env.model.music.setEnabled(true)
        env.model.music.setDashActive(true)
        port.simulate(index: 0, playing: true, position: 0)
        let eco = env.model.deck.eco
        eco.tick()
        let loaded = await eventually { eco.lyrics != nil }
        XCTAssertTrue(loaded)
        XCTAssertEqual(eco.lyrics?.lines.count, 3)
        XCTAssertNil(eco.currentLyricsLine(), "before the first line")
        // The song plays on the monotonic clock.
        env.clock.jump(1)
        XCTAssertEqual(eco.currentLyricsLine(), 0)
        env.clock.jump(11)
        XCTAssertEqual(eco.songPosition() ?? 0, 12, accuracy: 0.5)
        XCTAssertEqual(eco.currentLyricsLine(), 1)
        // Paused: the position holds.
        port.simulate(playing: false, position: 21)
        env.clock.jump(30)
        XCTAssertEqual(eco.currentLyricsLine(), 2)
        // Riding: the deck hides them (kept for the next stop); another song drops them.
        env.h.location.emit(LocationFix(lat: Self.base.lat, lon: Self.base.lon, speedMps: 10, timeMs: env.nowMs))
        _ = await eventually { env.ride.lastFix?.speedMps == 10 }
        eco.tick()
        XCTAssertFalse(eco.isStopped)
        port.queue.append(MusicTrack(id: "demo2", title: "Otra", duration: 100))
        port.simulate(index: 1, playing: true)
        _ = await eventually { env.model.music.snapshot.track?.id == "demo2" }
        eco.tick()
        XCTAssertNil(eco.lyrics)
    }

    // MARK: Helpers

    func testRouteVerticesBetweenTwoDistances() async {
        let r = RefuelRoute(Self.route(km: 10))
        XCTAssertEqual(EcoModel.vertices(r, from: 2_100, to: 3_900), 4 ... 8, "vertices 5…7 inside, one more each side")
        XCTAssertEqual(EcoModel.vertices(r, from: 0, to: 10_000), 0 ... 20)
        XCTAssertNil(EcoModel.vertices(r, from: 4_000, to: 4_000))
    }

    func testTheDashFrameFollowsTheZoom() async {
        let env = FuelTestEnv()
        env.h.location.emit(LocationFix(lat: Self.base.lat, lon: Self.base.lon, speedMps: 0, timeMs: env.nowMs))
        _ = await eventually { env.model.deck.eco.dashViewport != nil }
        guard let before = env.model.deck.eco.dashViewport else { return XCTFail("no camera") }
        XCTAssertGreaterThan(before.widthM, before.heightM, "a landscape dash")
        env.ride.performDashIntent(.zoomOut)
        guard let after = env.model.deck.eco.dashViewport else { return XCTFail("no camera") }
        XCTAssertEqual(after.widthM / before.widthM, 2, accuracy: 0.05, "one zoom step out doubles the span")
        XCTAssertEqual(DeckDashViewport.metresPerPixel(latitude: 0, zoom: 0, tileSize: 256), 156_543.03392, accuracy: 1e-3)
    }

    func testTheLogNamesNoPlaceSongOrWeather() async {
        let capture = LogCapture()
        let env = FuelTestEnv()
        let ok = await startTrip(env)
        XCTAssertTrue(ok)
        env.ride.enterDeck()
        env.model.deck.select(.route)
        env.model.deck.perform(.dashProfile)
        ride(env, at: 100)
        _ = await eventually { env.model.deck.eco.dashEco()?.rain?.cardSince != nil }
        capture.stop()
        let lines = capture.all.filter { ["DECK", "PACK"].contains($0.tag) }.map(\.message)
        XCTAssertTrue(lines.contains("dash profile on"), "\(lines)")
        XCTAssertTrue(lines.contains("rain ahead on the dash"), "\(lines)")
        for line in lines {
            XCTAssertFalse(line.contains("Pueblo Demo"), line)
            XCTAssertFalse(line.contains("°"), line)
            XCTAssertFalse(line.contains(String(format: "%.3f", Self.base.lat)), line)
        }
    }
}
