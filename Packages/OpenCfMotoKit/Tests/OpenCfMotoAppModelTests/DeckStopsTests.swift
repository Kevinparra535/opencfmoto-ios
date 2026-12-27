// SPDX-License-Identifier: AGPL-3.0-or-later
// The stops of the trip on the deck (docs/spec/deck.md): «En la parada», «Tus paradas», «¿Volvemos…?», the order and the
// cards of the road ahead, over a made-up plan ridden with fixes.

import Foundation
import XCTest
@testable import OpenCfMotoCore
@testable import OpenCfMotoAppModel

@MainActor
final class DeckStopsTests: XCTestCase {
    nonisolated private static let m = GeoMath.metresPerDegree
    nonisolated private static let base = GeoPoint(lat: FuelFix.baseLat, lon: FuelFix.baseLon)

    /// 20 km north, a vertex every 50 m.
    private static func road() -> Route {
        let pts = (0 ... 400).map { TrackPoint(lat: base.lat + Double($0) * 50 / m, lon: base.lon) }
        return Route(points: pts, distanceM: 20_000, durationSec: 1_200, label: "Fast")
    }

    private static func place(_ name: String, km: Double) -> Place {
        Place(name: name, lat: base.lat + km * 1000 / m, lon: base.lon, category: "")
    }

    private var tick: Int64 = 0

    private func env() -> FuelTestEnv {
        let http = PreviewHTTPClient()
        let north = (0 ... 20).map { "[\(Self.base.lon),\(Self.base.lat + Double($0) * 1000 / Self.m)]" }.joined(separator: ",")
        http.respond(toPrefix: OsrmRouter.baseURL, with: HTTPResponse(
            status: 200, headers: ["content-type": "application/json"],
            body: Data(#"{"code":"Ok","routes":[{"distance":20000,"duration":1200,"geometry":{"type":"LineString","coordinates":[\#(north)]},"legs":[{"steps":[]}]}]}"#.utf8)))
        return FuelTestEnv { $0.http = http }
    }

    /// The plan: a café at 4 km (30 min), a viewpoint at 9 km (20 min), a lake at 14 km (1 h).
    private func start(_ env: FuelTestEnv, sky: Bool = true) async {
        let pack = env.model.tripPack
        pack.tileTemplate = { "https://tiles.example.com/{z}/{x}/{y}.png" }
        pack.speedQuery = { _ in [] }
        pack.stationQuery = { _ in [] }
        pack.elevationQuery = { $0.map { RouteSkyElevation(alongM: $0.alongM, elevationM: 1_000 + 480 * min(1, max(0, ($0.alongM - 4_500) / 4_000))) } }
        let now = env.core.services.now().timeIntervalSince1970
        pack.forecastQuery = { samples in
            samples.map { RouteSkyPoint(alongM: $0.alongM, hours: [RouteSkyHour(time: now + 600, tempC: 18, precipMm: 0, code: 1)]) }
        }
        let cafe = Self.place("Café La Curva", km: 4), view = Self.place("Mirador del Alto", km: 9), lake = Self.place("Laguna Verde", km: 14)
        env.core.navigation.startPlan(name: "Demo", stops: [cafe, view, lake], to: Self.place("Pueblo Demo", km: 20), route: Self.road(), planned: [
            PlannedStop(place: cafe, kind: .food, stayMin: 30, note: "Pide las arepas"),
            PlannedStop(place: view, kind: .photo, stayMin: 20), PlannedStop(place: lake, kind: .rest, stayMin: 60),
        ])
        let ready = await eventually { env.model.navigation.snapshot.trip.ahead.count == 3 && env.model.deck.eco.insights?.hasWeather == true }
        XCTAssertTrue(ready)
    }

    private func ride(_ env: FuelTestEnv, km: Double, after sec: Double = 5, speed: Double = 15) async {
        env.clock.jump(sec)
        env.advance(sec)
        tick += 1
        let lat = Self.base.lat + km * 1000 / Self.m
        env.emit([LocationFix(lat: lat, lon: Self.base.lon, speedMps: speed, accuracyM: 5, timeMs: env.nowMs + tick)])
        _ = await eventually {
            abs((env.ride.lastFix?.lat ?? 0) - lat) < 1e-7 && abs((env.model.navigation.snapshot.progress?.doneM ?? -1) - km * 1000) < 30
        }
        env.model.deck.eco.tick()
    }

    private func actions(_ page: DeckPage) -> [DeckAction] { page.tiles.filter(\.isEnabled).map(\.action) }

    /// Rides to the café and stops there.
    private func arrive(_ env: FuelTestEnv) async {
        for km in [1.0, 2, 3, 3.9] { await ride(env, km: km, after: 30) }
        await ride(env, km: 4, speed: 0)
        await ride(env, km: 4, after: 2, speed: 0)
        await ride(env, km: 4, after: 12, speed: 0)
        let there = await eventually { env.model.navigation.snapshot.trip.stay != nil }
        XCTAssertTrue(there)
    }

    func testAtTheStopTheDeckSaysTheTimeLeftAndWhatComesNext() async {
        let env = env()
        await start(env)
        env.ride.enterDeck()
        let deck = env.model.deck
        await arrive(env)
        guard case let .atStop(info, tiles) = deck.page else { return XCTFail("\(deck.page)") }
        XCTAssertEqual(tiles.map(\.action), [.stayMore, .leaveStop, .stops])
        XCTAssertEqual(info.name, "Café La Curva")
        XCTAssertEqual(info.note, "Pide las arepas")
        XCTAssertEqual([info.number, info.count], [1, 3])
        XCTAssertEqual(info.stay.minutes, 30)
        XCTAssertEqual(info.next?.name, "Mirador del Alto")
        XCTAssertEqual(info.next?.legM ?? 0, 5_000, accuracy: 120)
        XCTAssertEqual(info.next?.legSec ?? 0, 330, accuracy: 60)
        XCTAssertEqual(info.next?.leg.isDry, true)
        XCTAssertEqual(info.next?.leg.heightM ?? 0, 480, accuracy: 40)
        // Ten more minutes: everything after it moves too.
        let before = env.model.navigation.snapshot.schedule(now: env.core.services.now())?.arriveAt
        deck.perform(.stayMore)
        let more = await eventually { env.model.navigation.snapshot.trip.stay?.minutes == 40 }
        XCTAssertTrue(more)
        let after = env.model.navigation.snapshot.schedule(now: env.core.services.now())?.arriveAt
        XCTAssertEqual(after?.timeIntervalSince(before ?? .distantPast) ?? 0, 600, accuracy: 2)
        XCTAssertEqual(deck.nextStop?.leaveAt?.timeIntervalSince(deck.nextStop?.arriveAt ?? .distantPast) ?? 0, 1_200, accuracy: 1)
        // Going on: the page leaves by itself.
        deck.perform(.leaveStop)
        let gone = await eventually { if case .main = deck.page { return true } else { return false } }
        XCTAssertTrue(gone)
    }

    func testAnotherTabHidesTheStopAndRutaBringsItBack() async {
        let env = env()
        await start(env)
        env.ride.enterDeck()
        let deck = env.model.deck
        await arrive(env)
        deck.select(.music)
        guard case .main(.music, _) = deck.page else { return XCTFail("\(deck.page)") }
        deck.select(.route)
        guard case .atStop = deck.page else { return XCTFail("\(deck.page)") }
        deck.perform(.stops)
        guard case let .stops(list, _) = deck.page else { return XCTFail("\(deck.page)") }
        XCTAssertEqual(list.rows.map(\.state), [.here, .ahead, .ahead])
        XCTAssertEqual(list.rows.map(\.name), ["Café La Curva", "Mirador del Alto", "Laguna Verde"])
        XCTAssertEqual(list.rows.map(\.stayMin), [30, 20, 60])
        XCTAssertEqual(list.rows[2].inM ?? 0, 10_000, accuracy: 150)
        deck.perform(.closeStops)
        guard case .atStop = deck.page else { return XCTFail("\(deck.page)") }
    }

    func testTheBikeOffAtTheStopKeepsTheStopOnTheDeck() async {
        let env = env()
        await start(env)
        env.ride.enterDeck()
        let deck = env.model.deck
        await arrive(env)
        let continuity = env.model.continuity
        continuity.tracker.offDelay = 0
        continuity.linkChanged(.live)
        continuity.linkChanged(.down)
        let off = await eventually { continuity.pausedSince != nil }
        XCTAssertTrue(off)
        guard case .atStop = deck.page else { return XCTFail("\(deck.page)") }
        deck.perform(.leaveStop)
        XCTAssertNil(continuity.pausedSince, "«Seguir ahora» resumes the trip too")
        let left = await eventually { env.model.navigation.snapshot.trip.stay == nil }
        XCTAssertTrue(left)
    }

    func testTheOrderIsLockedWhileRiding() async {
        let env = env()
        await start(env)
        let deck = env.model.deck
        env.ride.enterDeck()
        await ride(env, km: 1)
        deck.select(.route)
        XCTAssertTrue(actions(deck.page).contains(.stops))
        deck.perform(.stops)
        guard case let .stops(list, tiles) = deck.page else { return XCTFail("\(deck.page)") }
        XCTAssertTrue(list.isLocked)
        XCTAssertFalse(list.canReorder)
        XCTAssertFalse(tiles.first { $0.action == .bestOrder }?.isEnabled ?? true)
        XCTAssertTrue(tiles.first { $0.action == .skipNextStop }?.isEnabled ?? false)
        deck.moveStop(from: 0, to: 1)
        XCTAssertEqual(env.model.navigation.snapshot.trip.ahead.map(\.place.name), ["Café La Curva", "Mirador del Alto", "Laguna Verde"])
    }

    func testStoppedTheRiderMovesTheStopsAndFindsTheBestOrder() async {
        let env = env()
        await start(env)
        let deck = env.model.deck
        env.ride.enterDeck()
        await ride(env, km: 1)
        await ride(env, km: 1.01, speed: 0)
        await ride(env, km: 1.01, after: 20, speed: 0)
        await ride(env, km: 1.01, after: 20, speed: 0)
        XCTAssertTrue(deck.eco.isStopped)
        deck.perform(.stops)
        if case .stops = deck.page {} else { deck.select(.route); deck.perform(.stops) }
        func names() -> [String] { env.model.navigation.snapshot.trip.ahead.map(\.place.name) }
        deck.moveStop(from: 2, to: 0)
        let moved = await eventually { names() == ["Laguna Verde", "Café La Curva", "Mirador del Alto"] }
        XCTAssertTrue(moved, "\(names())")
        XCTAssertEqual(env.model.navigation.snapshot.trip.ahead.map(\.stayMin), [60, 30, 20], "each keeps its own words")
        // A straight road: the nearest first.
        deck.tableQuery = { points in
            var m = TravelMatrix.straightLines(points)
            m.isEstimate = false
            return m
        }
        deck.perform(.bestOrder)
        let best = await eventually { names() == ["Café La Curva", "Mirador del Alto", "Laguna Verde"] }
        XCTAssertTrue(best, "\(names())")
        guard case let .applied(saved) = deck.stopOrder else { return XCTFail("\(deck.stopOrder)") }
        XCTAssertGreaterThan(saved, 120)
        // Again: it is already the best one.
        let ready = await eventually { env.model.navigation.snapshot.progress != nil && deck.page.tiles.contains { $0.action == .bestOrder && $0.isEnabled } }
        XCTAssertTrue(ready)
        deck.perform(.bestOrder)
        let same = await eventually { deck.stopOrder == .best }
        XCTAssertTrue(same)
        deck.perform(.skipNextStop)
        let skipped = await eventually { names() == ["Mirador del Alto", "Laguna Verde"] }
        XCTAssertTrue(skipped)
        guard case let .stops(list, _) = deck.page else { return XCTFail("\(deck.page)") }
        XCTAssertEqual(list.rows.first?.state, .skipped)
    }

    func testRidingPastAStopAsksToGoBack() async {
        let capture = LogCapture()
        let env = env()
        await start(env)
        let deck = env.model.deck
        env.ride.enterDeck()
        for km in [1.0, 2, 3, 3.9, 4.0, 4.1, 4.3] { await ride(env, km: km, after: 10) }
        let asked = await eventually { env.model.navigation.snapshot.trip.offersReturn }
        XCTAssertTrue(asked)
        guard case let .missedStop(missed, tiles) = deck.page else { return XCTFail("\(deck.page)") }
        XCTAssertEqual(missed.name, "Café La Curva")
        XCTAssertEqual(missed.behindM ?? 0, 300, accuracy: 20)
        XCTAssertEqual(tiles.map(\.action), [.returnToStop, .forgetStop])
        deck.select(.fuel)
        guard case .main(.fuel, _) = deck.page else { return XCTFail("the other tabs stay useful") }
        deck.select(.map)
        deck.perform(.forgetStop)
        let gone = await eventually { if case .main = deck.page { return true } else { return false } }
        XCTAssertTrue(gone)
        capture.stop()
        for line in capture.all.map(\.message) {
            XCTAssertFalse(line.contains("La Curva") || line.contains("Mirador") || line.contains("Laguna") || line.contains("arepas"), line)
        }
    }

    func testTheCardsAndTheChartOfTheRoadAhead() async {
        let env = env()
        await start(env)
        let eco = env.model.deck.eco
        await ride(env, km: 1)
        let climb = await eventually { !eco.roadAhead.road.slopes.isEmpty }
        XCTAssertTrue(climb)
        let cards = eco.roadCards
        XCTAssertEqual(cards.count, 3)
        guard case let .slope(isClimb, inM, height, _, _)? = cards.first else { return XCTFail("\(cards)") }
        XCTAssertTrue(isClimb)
        XCTAssertEqual(inM, 3_500, accuracy: 700)
        XCTAssertEqual(height, 480, accuracy: 30)
        XCTAssertEqual(Array(cards.dropFirst()), [.rain, .cold])
        let profile = eco.chartProfile
        XCTAssertEqual(profile?.stops.map(\.number), [1, 2, 3])
        XCTAssertEqual(profile?.stops.first?.fraction ?? 0, 0.2, accuracy: 0.01)
        XCTAssertNotNil(profile?.stops.first?.time)
        // The end of the trip counts the 110 minutes standing still.
        XCTAssertEqual(profile?.arrival?.timeIntervalSince(env.core.services.now()) ?? 0, 20 * 60 + 110 * 60, accuracy: 120)
        XCTAssertEqual(env.model.deck.nextStop?.endAt?.timeIntervalSince(profile?.arrival ?? .distantPast) ?? 9, 0, accuracy: 1)
    }

    // MARK: The demo's ride (the pictures of the CI)

    func testTheDemoRideGetsToEachPicture() async {
        for stage in DemoRideStage.allCases {
            let env = env()
            let model = env.model
            env.ride.enterDeck()
            env.ride.startLocationPreview()
            model.navigation.setHome(DemoPlaces.home())
            var at: GeoPoint?
            let feed = Task { @MainActor in
                while !Task.isCancelled {
                    if let p = at {
                        env.clock.jump(1)
                        env.advance(1)
                        env.emit([LocationFix(lat: p.lat, lon: p.lon, speedMps: 0, accuracyM: 5, timeMs: env.nowMs)])
                    }
                    try? await Task.sleep(for: .milliseconds(20))
                }
            }
            await model.rideDemoPlan(stage) { at = $0 }
            feed.cancel()
            let page = model.deck.page
            switch (stage, page) {
            case (.ahead, .main(.route, _)):
                XCTAssertTrue(model.deck.panelOnly)
                XCTAssertEqual(model.deck.nextStop?.name, "Mirador del Alto")
                XCTAssertEqual(model.deck.nextStop?.inM ?? 0, 36_000, accuracy: 3_000)
                XCTAssertTrue(model.deck.nextStop?.endIsHome ?? false)
                let cards = model.deck.eco.roadCards
                XCTAssertEqual(cards.count, 3)
                guard case let .slope(true, up, height, _, grade)? = cards.first, case let .slope(false, _, drop, _, _) = cards[1],
                      case let .curves(_, count, _, on) = cards.last! else { return XCTFail("\(cards)") }
                XCTAssertEqual(up, 4_000, accuracy: 1_500)
                XCTAssertEqual(height, 640, accuracy: 60)
                XCTAssertEqual(grade, 7, accuracy: 1)
                XCTAssertEqual(drop, 1_100, accuracy: 100)
                XCTAssertGreaterThanOrEqual(count, 4)
                XCTAssertEqual(on, false)
                XCTAssertEqual(model.deck.eco.chartProfile?.stops.map(\.number), [3, 4])
                XCTAssertGreaterThanOrEqual(model.deck.eco.chartProfile?.curves.count ?? 0, 1)
            case let (.stops, .stops(list, _)):
                XCTAssertEqual(list.rows.map(\.state), [.done, .here, .ahead, .ahead])
                XCTAssertTrue(list.canReorder)
            case let (.stay, .atStop(info, _)):
                XCTAssertEqual(info.next?.name, "Estación Norte")
                XCTAssertEqual(info.next?.refuels, true)
                XCTAssertFalse(info.note.isEmpty)
            case let (.missed, .missedStop(missed, _)):
                XCTAssertEqual(missed.name, "Café La Curva")
            default:
                XCTFail("\(stage): \(page)")
            }
        }
    }
}
