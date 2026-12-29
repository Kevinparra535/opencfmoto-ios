// SPDX-License-Identifier: AGPL-3.0-or-later
// The place's photo and text on the phone (docs/spec/rutas.md §12): one question at a time, what was read opens without
// signal, and home and the parked bike are never asked about.
import Foundation
import XCTest
@testable import OpenCfMotoAppModel
@testable import OpenCfMotoCore

@MainActor
final class PlaceStoriesModelTests: XCTestCase {
    private var kept: [FuelTestEnv] = []
    private let lagoon = Place(name: "Laguna Verde", lat: 4.98, lon: -73.77, category: "water")
    private let lookout = Place(name: "Mirador del Cóndor", lat: 5.10, lon: -73.60, category: "viewpoint")

    private final class Calls: @unchecked Sendable {
        let asked = Locked<[String]>([])
        let pictures = Locked(0)
        let running = Locked(0)
        let atOnce = Locked(0)
        let offline = Locked(false)
        let noPicture = Locked(false)
        let unknown = Locked<Set<String>>([])
        let slow = Locked(false)
    }

    private func env(trips: URL? = nil) -> (FuelTestEnv, PlaceStoriesModel, Calls) {
        let env = FuelTestEnv()
        kept.append(env)
        let calls = Calls(), stories = env.model.stories
        stories.storyQuery = { place, language in
            calls.asked.withLock { $0.append(place.name) }
            let now = calls.running.withLock { $0 += 1; return $0 }
            calls.atOnce.withLock { $0 = max($0, now) }
            defer { calls.running.withLock { $0 -= 1 } }
            try await Task.sleep(nanoseconds: calls.slow.current ? 60_000_000 : 2_000_000)
            if calls.offline.current { throw HTTPClientError.noNetwork }
            return calls.unknown.current.contains(place.name) ? nil : Self.story(place.name, language)
        }
        stories.pictureQuery = { _ in
            calls.pictures.withLock { $0 += 1 }
            if calls.noPicture.current { throw HTTPClientError.noNetwork }
            return Data([0xFF, 0xD8, 0xFF, 1, 2, 3])
        }
        return (env, stories, calls)
    }

    nonisolated private static func story(_ name: String, _ language: NavLanguage) -> PlaceStory {
        let page = URL(string: "https://es.wikipedia.org/wiki/X")!
        return PlaceStory(title: name, text: "Un lugar inventado para la prueba.", language: language, page: page,
                          photo: .init(url: URL(string: "https://thumb.wikimedia.org/x.jpg")!, width: 1280, height: 960, author: "Ana Ruiz",
                                       license: "CC BY-SA 4.0", page: page))
    }

    private func until(line: UInt = #line, _ condition: () -> Bool) async {
        let ok = await eventually(condition)
        XCTAssertTrue(ok, "never", line: line)
    }

    func testItIsReadOnceAndOpensWithoutSignal() async {
        let (env, stories, calls) = env()
        XCTAssertNil(stories.state(of: lagoon))
        stories.open(lagoon)
        XCTAssertEqual(stories.state(of: lagoon), .loading)
        stories.open(lagoon)
        await until { if case .ready(_, true)? = stories.state(of: lagoon) { return true } else { return false } }
        XCTAssertEqual(stories.story(of: lagoon)?.text, "Un lugar inventado para la prueba.")
        let picture = await stories.picture(of: lagoon)
        XCTAssertEqual(picture?.count, 6)
        XCTAssertEqual(calls.asked.current.count, 1)

        // The app opened again, without signal: it is there at once.
        calls.offline.set(true)
        let again = PlaceStoriesModel(core: env.core)
        again.storyQuery = { _, _ in throw HTTPClientError.noNetwork }
        again.open(lagoon)
        guard case .ready(_, true)? = again.state(of: lagoon) else { return XCTFail("\(String(describing: again.state(of: lagoon)))") }
    }

    func testWithoutSignalItSaysSoAndAsksAgainLater() async {
        let (env, stories, calls) = env()
        calls.offline.set(true)
        stories.open(lagoon)
        await until { stories.state(of: lagoon) == .failed }
        stories.open(lagoon)
        await settle()
        XCTAssertEqual(calls.asked.current.count, 1, "not at once")
        calls.offline.set(false)
        env.clock.jump(61)
        stories.open(lagoon)
        await until { stories.story(of: lagoon) != nil }
    }

    func testAPlaceNobodyWroteAboutIsNotAskedTwice() async {
        let (_, stories, calls) = env()
        calls.unknown.set(["Mirador del Cóndor"])
        stories.open(lookout)
        await until { stories.state(of: lookout) == .nothing }
        stories.open(lookout)
        await settle()
        XCTAssertEqual(calls.asked.current.count, 1)
        XCTAssertEqual(calls.pictures.current, 0)
    }

    func testWithoutThePhotoTheTextIsThere() async {
        let (env, stories, calls) = env()
        calls.noPicture.set(true)
        stories.open(lagoon)
        await until { if case .ready(_, false)? = stories.state(of: lagoon) { return true } else { return false } }
        let picture = await stories.picture(of: lagoon)
        XCTAssertNil(picture)
        // Later the photo comes, with the text on screen all along.
        calls.noPicture.set(false)
        env.clock.jump(61)
        stories.open(lagoon)
        XCTAssertNotNil(stories.story(of: lagoon))
        await until { if case .ready(_, true)? = stories.state(of: lagoon) { return true } else { return false } }
    }

    func testHomeAndTheParkedBikeAreNeverAskedAbout() async {
        let (env, stories, calls) = env()
        env.core.places.setHome(Place(name: "Casa", lat: lagoon.lat + 0.001, lon: lagoon.lon))
        env.core.places.setParked(Place(name: "Moto", lat: lookout.lat, lon: lookout.lon + 0.001))
        stories.open(lagoon)
        stories.open(lookout)
        stories.open(Place(name: "Estación Norte", lat: 4.9, lon: -73.9, category: "fuel"))
        stories.keep([lagoon, lookout])
        await settle()
        XCTAssertEqual(stories.state(of: lagoon), .nothing)
        XCTAssertEqual(stories.state(of: lookout), .nothing)
        XCTAssertTrue(calls.asked.current.isEmpty, "\(calls.asked.current)")
    }

    func testTheStopsOfASavedRouteAreReadForTheRoad() async throws {
        let (env, stories, calls) = env()
        let plans = env.model.plans
        plans.roadDebounce = 0
        plans.roadQuery = { chain, _ in (DemoPlans.road(chain), true) }
        let m = plans.new()
        m.add(lagoon)
        m.add(Place(name: "Estación Norte", lat: 5.0, lon: -73.7, category: "fuel"), kind: .fuel)
        m.add(lookout)
        await settle()
        XCTAssertTrue(calls.asked.current.isEmpty, "nothing until it is saved")
        m.save()
        await until { stories.story(of: lookout) != nil && stories.story(of: lagoon) != nil }
        XCTAssertEqual(Set(calls.asked.current), ["Laguna Verde", "Mirador del Cóndor"])
        XCTAssertEqual(calls.atOnce.current, 1, "one at a time")
        m.change(m.plan.stops[0].id) { $0.note = "Desayuno" }
        m.save()
        await settle()
        XCTAssertEqual(calls.asked.current.count, 2, "they are on the phone")
    }

    func testTheOneOnScreenGoesFirstAndAFailureStopsTheRest() async {
        let (_, stories, calls) = env()
        calls.slow.set(true)
        let more = (0 ..< 4).map { Place(name: "Lugar \($0)", lat: 4.5 + Double($0) / 10, lon: -74.2, category: "viewpoint") }
        stories.keep(more)
        await until { calls.asked.current.count == 1 }
        stories.open(lagoon)
        await until { stories.story(of: lagoon) != nil }
        XCTAssertEqual(Array(calls.asked.current.prefix(2)), ["Lugar 0", "Laguna Verde"])
        calls.offline.set(true)
        let before = calls.asked.current.count
        stories.open(lookout)
        await until { stories.state(of: lookout) == .failed }
        await settle(0.2)
        XCTAssertLessThanOrEqual(calls.asked.current.count, before + 2, "nobody answers: the rest wait")
    }

    func testTheDemoTellsItsOwnStories() async {
        let (_, stories, calls) = env()
        let place = Place(name: "Mirador del Alto", lat: 5.33, lon: -73.6, category: "viewpoint")
        stories.open(place)
        XCTAssertEqual(stories.state(of: place), .nothing, "there are hundreds by that name")
        stories.useDemo([(place, Self.story(place.name, stories.shownLanguage), Data([1, 2]))])
        stories.open(place)
        XCTAssertNotNil(stories.story(of: place))
        XCTAssertTrue(calls.asked.current.isEmpty)
    }

    func testTheStarComesAndGoes() async {
        let (env, _, _) = env()
        let nav = env.model.navigation
        XCTAssertFalse(nav.isFavorite(lagoon))
        nav.saveFavorite(lagoon)
        XCTAssertTrue(nav.isFavorite(lagoon))
        nav.removeFavorite(lagoon)
        XCTAssertFalse(nav.isFavorite(lagoon))
    }
}
