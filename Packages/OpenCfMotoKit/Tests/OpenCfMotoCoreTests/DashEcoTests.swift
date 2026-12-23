// SPDX-License-Identifier: AGPL-3.0-or-later
// The deck ⇄ dash ecosystem on the dash (DashEco): nothing without it; the thread only while the deck is up and its
// spark only for 420 ms; the rain card, its fold into a chip and the wet stretch drawn blue on the route; the song
// card's 4 s; the profile's big numbers; the short animations are the only moving parts; the number formats.
import Foundation
import XCTest
@testable import OpenCfMotoCore

final class DashEcoTests: XCTestCase {
    private typealias F = DashFixtures

    /// The ecosystem's drawing alone: the map keeps its buttons (their hiding is DashDeckQuietMapTests').
    private func list(_ m: DashModel, now: TimeInterval) -> DashDisplayList {
        var o = DashUIController.Options()
        o.deckHidesMapButtonsAfter = nil
        let ui = DashUIController(options: o)
        ui.update(m)
        return ui.displayList(now: now)
    }

    private func texts(_ l: DashDisplayList) -> [String] {
        l.commands.compactMap { if case let .text(s, _, _) = $0 { return s } else { return nil } }
    }

    private func strokes(_ l: DashDisplayList, color: DashColor) -> Int {
        l.commands.filter { if case let .stroke(_, st) = $0 { return st.color == color } else { return false } }.count
    }

    private var es: DashModel {
        var m = F.navigating()
        m.language = .es
        return m
    }

    private func rain(inM: Double = 8_000, since: TimeInterval = 100, cold: Double? = 7) -> DashEco.Rain {
        DashEco.Rain(inM: inM, start: Date(timeIntervalSince1970: 1_793_003_600), durationMin: 40, intensity: .moderate,
                     coldAfterC: cold, routePoints: 3 ... 9, cardSince: since)
    }

    // MARK: Nothing without it

    func testNoEcoChangesNothing() {
        let plain = list(es, now: 100)
        var m = es
        m.eco = nil
        XCTAssertEqual(list(m, now: 100), plain)
        // An eco with nothing to show draws nothing either.
        m.eco = DashEco()
        XCTAssertEqual(list(m, now: 100).commands, plain.commands)
    }

    // MARK: The thread

    func testTheThreadShowsWhileTheDeckIsUpAndSparksOnACommand() {
        let plain = list(es, now: 100)
        var m = es
        m.eco = DashEco(deckLinked: true)
        let linked = list(m, now: 100)
        XCTAssertEqual(linked.commands.count, plain.commands.count + 1, "one faint line")
        m.eco = DashEco(deckLinked: true, pulseAt: 100)
        let spark = list(m, now: 100.2)
        XCTAssertEqual(spark.commands.count, linked.commands.count + 3, "the bright head, its glow and its dot")
        XCTAssertTrue(DashEcoDraw.isAnimating(m.eco!, now: 100.2))
        XCTAssertEqual(list(m, now: 100.5).commands, linked.commands, "420 ms later the thread is still again")
        XCTAssertFalse(DashEcoDraw.isAnimating(m.eco!, now: 100.5))
    }

    // MARK: Rain

    func testRainCardThenChipAndTheWetStretchOnTheRoute() {
        var m = es
        m.eco = DashEco(rain: rain())
        let card = list(m, now: 101)
        XCTAssertTrue(texts(card).contains("LLUVIA ADELANTE"))
        XCTAssertTrue(texts(card).contains("8 km"))
        XCTAssertTrue(texts(card).contains("Lluvia"))
        XCTAssertTrue(texts(card).contains { $0.hasPrefix("08:33 · 40 min · luego 7° en el alto") }, "\(texts(card))")
        XCTAssertGreaterThan(strokes(card, color: DashEcoDraw.routeRain), 0, "the wet stretch is blue on the map")

        let chip = list(m, now: 113)
        XCTAssertFalse(texts(chip).contains("LLUVIA ADELANTE"), "after 12 s the card folds")
        XCTAssertTrue(texts(chip).contains("8 km"), "into a chip with the distance")
        XCTAssertGreaterThan(strokes(chip, color: DashEcoDraw.routeRain), 0)

        m.eco = DashEco(rain: rain(inM: 0))
        XCTAssertTrue(texts(list(m, now: 101)).contains("LLUEVE AQUÍ"))
    }

    func testTheRainCardSlidesInAndStaysStill() {
        var m = es
        m.eco = DashEco(rain: rain())
        XCTAssertTrue(DashEcoDraw.isAnimating(m.eco!, now: 100.1))
        XCTAssertNotEqual(list(m, now: 100.1), list(m, now: 100.2), "sliding")
        XCTAssertFalse(DashEcoDraw.isAnimating(m.eco!, now: 105))
        XCTAssertEqual(list(m, now: 105), list(m, now: 108), "still while shown")
        XCTAssertEqual(list(m, now: 120), list(m, now: 200), "the chip stays still")
    }

    func testEveryCanvasKeepsTheCardInside() {
        for size in [DashSize(width: 800, height: 384), DashSize(width: 1280, height: 480), DashSize(width: 544, height: 512),
                     DashSize(width: 480, height: 800)] {
            var m = F.navigating(size)
            m.eco = DashEco(deckLinked: true, rain: rain())
            let l = list(m, now: 105)
            for cmd in l.commands {
                if case let .text(s, r, _) = cmd, ["LLUVIA ADELANTE", "RAIN AHEAD"].contains(s) {
                    XCTAssertGreaterThanOrEqual(r.minX, 0, "\(size)")
                    XCTAssertLessThanOrEqual(r.maxX, size.width, "\(size)")
                    XCTAssertLessThanOrEqual(r.maxY, size.height, "\(size)")
                }
            }
        }
    }

    // MARK: The song card

    func testTheSongCardShowsForFourSeconds() {
        var m = es
        m.music = DashNowPlaying(title: "Ruta del Sol", artist: "Los Pistones", album: "", artworkId: nil, state: .paused,
                                 duration: 200, position: 10, positionAt: 100, rate: 0)
        let plain = list(m, now: 101)
        m.eco = DashEco(songCardAt: 100)
        let shown = list(m, now: 101)
        XCTAssertTrue(texts(shown).contains("DESDE EL DECK"))
        XCTAssertTrue(texts(shown).contains("Ruta del Sol"))
        XCTAssertTrue(DashEcoDraw.isAnimating(m.eco!, now: 101))
        XCTAssertEqual(list(m, now: 104.5).commands, plain.commands, "gone after 4 s")
    }

    // MARK: The profile

    func testTheProfileShowsBigNumbersOverTheStrip() {
        var m = es
        let points = (0 ... 20).map {
            DashEco.ProfilePoint(fraction: Double($0) / 20, elevationM: 2_600 + Double($0 % 7) * 60, tempC: 18 - Double($0) / 2,
                                 wet: (8 ... 10).contains($0))
        }
        m.eco = DashEco(profile: DashEco.Profile(altitudeM: 2_640, tempNowC: 14, coldC: 7, coldInMin: 36, points: points,
                                                 doneFraction: 0.3))
        let l = list(m, now: 100)
        let t = texts(l)
        XCTAssertTrue(t.contains("ALTITUD"))
        XCTAssertTrue(t.contains("2.640"))
        XCTAssertTrue(t.contains("14°"))
        XCTAssertTrue(t.contains("FRÍO EN 36 MIN"))
        XCTAssertTrue(t.contains("7°"))
        m.preferences.units = .imperial
        m.language = .en
        let us = texts(list(m, now: 100))
        XCTAssertTrue(us.contains("8,661"), "\(us)")
        XCTAssertTrue(us.contains("57°"))
    }

    // MARK: Formats

    func testFormats() {
        XCTAssertEqual(DashEcoFormat.distance(400, imperial: false, language: .es), "0,4 km")
        XCTAssertEqual(DashEcoFormat.distance(8_000, imperial: false, language: .es), "8 km")
        XCTAssertEqual(DashEcoFormat.distance(12_345, imperial: false, language: .en), "12 km")
        XCTAssertEqual(DashEcoFormat.distance(1_234_000, imperial: false, language: .es), "1.234 km")
        XCTAssertEqual(DashEcoFormat.distance(8_047, imperial: true, language: .en), "5 mi")
        XCTAssertEqual(DashEcoFormat.altitude(3_120, imperial: false, language: .es).value, "3.120")
        XCTAssertEqual(DashEcoFormat.altitude(980, imperial: false, language: .en).value, "980")
        XCTAssertEqual(DashEcoFormat.temperature(-2.4, imperial: false), "-2°")
        XCTAssertEqual(DashEcoFormat.temperature(20, imperial: true), "68°")
        XCTAssertEqual(DashEcoFormat.clock(Date(timeIntervalSince1970: 3_600 * 13 + 60 * 5), timeZone: TimeZone(identifier: "UTC")!),
                       "13:05")
        // Cold blue → warm orange.
        let cold = DashEcoFormat.temperatureColor(2), mild = DashEcoFormat.temperatureColor(14), hot = DashEcoFormat.temperatureColor(30)
        XCTAssertGreaterThan(cold.blue, cold.red)
        XCTAssertGreaterThan(hot.red, hot.blue)
        XCTAssertNotEqual(mild, cold)
    }
}
