// SPDX-License-Identifier: AGPL-3.0-or-later
// The deck ⇄ dash ecosystem on the dash (DashEco): nothing without it; the thread only while the deck is up and its
// spark only for 580 ms (260 across, 320 landing); the turn card's beat from 300 m and the sweep when taken; the route
// drawn again on resume; the song card in the cover's colour; the rain card, its fold into a chip and the wet stretch drawn blue on the route; the song
// card's 4 s; the profile (DashPerfil) over a quiet map, its rise and its 20-fps loops; the short animations are the only moving parts; the number formats.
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
        // «El toque viaja»: 260 ms across, then a 320-ms landing at the end of the line.
        let land = list(m, now: 100.4)
        XCTAssertEqual(land.commands.count, linked.commands.count + 2, "the landing's bloom and its dot")
        XCTAssertTrue(DashEcoDraw.isAnimating(m.eco!, now: 100.55))
        XCTAssertEqual(list(m, now: 100.6).commands, linked.commands, "580 ms later the thread is still again")
        XCTAssertFalse(DashEcoDraw.isAnimating(m.eco!, now: 100.6))
        XCTAssertEqual(DashEco.pulseDuration, 0.58, accuracy: 1e-9)
    }

    // MARK: «Giro cerca»

    func testTheTurnCardBeatsFasterAsTheTurnComes() {
        XCTAssertEqual(DashEco.turnBeatPeriod(300), 1.0)
        XCTAssertEqual(DashEco.turnBeatPeriod(120), 0.6)
        XCTAssertEqual(DashEco.turnBeatPeriod(40), 0.35)
        // Up over half the period, down over the other half.
        XCTAssertEqual(DashEco.turnBeat(inM: 120, at: 100.2), 0, accuracy: 1e-6) // 100.2 / 0.6 = 167
        XCTAssertEqual(DashEco.turnBeat(inM: 120, at: 100.35), 0.5, accuracy: 1e-6)
        XCTAssertEqual(DashEco.turnBeat(inM: 120, at: 100.5), 1, accuracy: 1e-6)

        var m = es
        m.eco = DashEco(deckLinked: true)
        let linked = list(m, now: 100.5)
        m.eco = DashEco(deckLinked: true, turnInM: 120)
        let beat = list(m, now: 100.5)
        XCTAssertEqual(strokes(linked, color: DashEcoDraw.amber), 0)
        XCTAssertEqual(strokes(beat, color: DashEcoDraw.amber), 2,
                       "at the top of the beat: the 2-dp amber ring round the turn card, and the thread at full amber")
        XCTAssertEqual(beat.commands.count, linked.commands.count + 2, "the ring and its glow")
        XCTAssertTrue(DashEcoDraw.isAnimating(m.eco!, now: 100.2))
        XCTAssertEqual(list(m, now: 100.2).commands.count, linked.commands.count, "at the bottom of the beat: no ring")
        // Without the deck the dash does not beat.
        m.eco = DashEco(turnInM: 120)
        XCTAssertFalse(DashEcoDraw.isAnimating(m.eco!, now: 100.5))
    }

    func testTakingTheTurnSweepsTheCardOnce() {
        var m = es
        m.eco = DashEco(deckLinked: true)
        let linked = list(m, now: 100.2)
        m.eco = DashEco(deckLinked: true, turnPassedAt: 100)
        let sweep = list(m, now: 100.2)
        XCTAssertEqual(sweep.commands.count, linked.commands.count + 8, "save, clip to the card, the band's 5 layers, restore")
        XCTAssertTrue(DashEcoDraw.isAnimating(m.eco!, now: 100.2))
        XCTAssertEqual(list(m, now: 100.5).commands.count, linked.commands.count, "then silence")
        XCTAssertFalse(DashEcoDraw.isAnimating(m.eco!, now: 100.5))
    }

    // MARK: «Apagas y enciendes»

    func testTheRouteAheadDrawsItselfAgainWhenTheTripResumes() {
        let remain = DashPalette.routeRemain(night: false)
        func aheadLength(_ l: DashDisplayList) -> Double {
            let paths = l.commands.compactMap { cmd -> DashPath? in
                if case let .stroke(p, st) = cmd, st.color == remain { return p } else { return nil }
            }
            var total = 0.0
            for path in paths {
                var last: DashPoint?
                for e in path.elements {
                    switch e {
                    case let .move(p): last = p
                    case let .line(p): if let a = last { total += hypot(p.x - a.x, p.y - a.y) }; last = p
                    default: break
                    }
                }
            }
            return total
        }
        var m = es
        let full = aheadLength(list(m, now: 100))
        XCTAssertGreaterThan(full, 0)
        m.eco = DashEco(resumedAt: 100)
        let start = aheadLength(list(m, now: 100.05))
        let half = aheadLength(list(m, now: 100.45))
        XCTAssertLessThan(start, full * 0.5, "it starts at the rider")
        XCTAssertGreaterThan(half, start)
        XCTAssertEqual(aheadLength(list(m, now: 101)), full, accuracy: 0.01, "after 900 ms all of it")
        XCTAssertTrue(DashEcoDraw.isAnimating(m.eco!, now: 100.8))
        XCTAssertFalse(DashEcoDraw.isAnimating(m.eco!, now: 100.95))
    }

    /// The controller rebuilds the scene for each of the 18 redraw steps, and not again after them.
    func testTheRedrawStepsAt20FramesASecond() {
        var o = DashUIController.Options()
        o.deckHidesMapButtonsAfter = nil
        let ui = DashUIController(options: o)
        var m = es
        m.eco = DashEco(resumedAt: 100)
        ui.update(m)
        let a = ui.displayList(now: 100.11)
        XCTAssertEqual(ui.displayList(now: 100.14).commands, a.commands, "the same step")
        XCTAssertNotEqual(ui.displayList(now: 100.16).commands, a.commands, "the next step")
        let done = ui.displayList(now: 100.95)
        XCTAssertEqual(ui.displayList(now: 102).commands, done.commands)
    }

    // MARK: «Canción nueva»

    func testTheSongCardTakesTheCoversColour() {
        var m = es
        m.music = DashNowPlaying(title: "Ruta del Sol", artist: "Los Pistones", album: "", artworkId: nil, state: .paused,
                                 duration: 200, position: 10, positionAt: 100, rate: 0)
        m.eco = DashEco(songCardAt: 100)
        let plain = list(m, now: 101)
        m.eco = DashEco(songCardAt: 100, songTint: 0x2FB5C9)
        let tinted = list(m, now: 101)
        XCTAssertEqual(tinted.commands.count, plain.commands.count)
        XCTAssertNotEqual(tinted.commands, plain.commands)
        // The card's edge in the cover's colour, lightened (no amber edge any more).
        let edge = DashEcoFormat.lighten(DashColor(rgb: 0x2FB5C9), 0.2).argb & 0xFF_FFFF
        let edges = tinted.commands.filter { if case let .stroke(_, st) = $0 { return st.color.argb & 0xFF_FFFF == edge } else { return false } }
        XCTAssertEqual(edges.count, 1)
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

    // MARK: The profile (DashPerfil)

    private var profile: DashEco.Profile {
        let points = (0 ... 20).map {
            DashEco.ProfilePoint(fraction: Double($0) / 20, elevationM: 2_600 + Double($0 % 7) * 60, tempC: 18 - Double($0) / 2,
                                 wet: (8 ... 10).contains($0))
        }
        return DashEco.Profile(altitudeM: 2_640, tempNowC: 14, coldC: 7, coldInMin: 36, points: points, doneFraction: 0.3,
                               rain: 0.4 ... 0.5, cold: DashEco.Mark(fraction: 0.7, tempC: 7),
                               warm: DashEco.Mark(fraction: 0.95, tempC: 24), codeNow: 3)
    }

    /// The deck's own rules: the map's buttons hide after 8 s without a press (and from the start).
    private func deckList(_ m: DashModel, at times: [TimeInterval], setup: (DashUIController) -> Void = { _ in })
        -> [DashDisplayList] {
        let ui = DashUIController()
        ui.update(m)
        setup(ui)
        return times.map { ui.displayList(now: $0) }
    }

    private func isFullBlack(_ cmd: DashDrawCommand, _ canvas: DashSize) -> Bool {
        if case let .fill(path, color, _) = cmd { return color == .black && path == DashPath.rect(DashRect(x: 0, y: 0,
                                                                                                         width: canvas.width,
                                                                                                         height: canvas.height)) }
        return false
    }

    func testTheProfileCoversTheMapWithTheBigNumbers() {
        var m = es
        m.eco = DashEco(deckLinked: true, profile: profile)
        let shown = deckList(m, at: [100, 101])[1]
        XCTAssertTrue(shown.commands.contains { isFullBlack($0, m.canvas) }, "the whole picture")
        let t = texts(shown)
        for s in ["ALTITUD", "2.640", "m", "AHORA", "14°", "FRÍO ADELANTE", "7°", "36 min", "350", "Strada Republicii", "50"] {
            XCTAssertTrue(t.contains(s), "missing \(s) in \(t)")
        }
        XCTAssertTrue(t.contains("24°"), "the warm pill")
        // The numbers are 64 dp on the 800 × 384 dash, the turn distance 34.
        let sizes = shown.commands.compactMap { cmd -> (String, Double)? in
            if case let .text(s, _, st) = cmd { return (s, st.font.size) } else { return nil }
        }
        XCTAssertTrue(sizes.contains { $0 == ("2.640", 64) })
        XCTAssertTrue(sizes.contains { $0 == ("350", 34) })
        // Imperial, English.
        m.preferences.units = .imperial
        m.language = .en
        let us = texts(deckList(m, at: [100, 101])[1])
        XCTAssertTrue(us.contains("8,661"), "\(us)")
        XCTAssertTrue(us.contains("ft"))
        XCTAssertTrue(us.contains("57°"))
        XCTAssertTrue(us.contains("COLD AHEAD"))
    }

    /// The deck's «Ruta» frames the map and says so; with the profile over it those words are about nothing.
    func testAWordAboutTheMapsCameraDoesNotCoverTheProfile() {
        let word = "Vista de la ruta · norte arriba"
        var m = es
        m.mapButtons = false
        m.eco = DashEco(deckLinked: true)
        let ui = DashUIController()
        ui.update(m)
        _ = ui.perform(.routeOverview, now: 100)
        XCTAssertTrue(texts(ui.displayList(now: 100.1)).contains(word), "over the map it shows")
        m.eco = DashEco(deckLinked: true, profile: profile)
        ui.update(m)
        let shown = texts(ui.displayList(now: 100.5))
        XCTAssertTrue(shown.contains("ALTITUD"))
        XCTAssertFalse(shown.contains(word))
        ui.showToast("Batería baja", now: 101)
        XCTAssertTrue(texts(ui.displayList(now: 101.1)).contains("Batería baja"), "any other notice still shows")
    }

    /// The warmest or coldest point at the arrival: its pill says it, its ring would sit on the flag's foot.
    func testATemperatureAtTheArrivalPutsNoRingOnTheFlag() {
        func rings(warmAt f: Double) -> Int {
            var p = profile
            p.fuel = nil
            p.warm = DashEco.Mark(fraction: f, tempC: 24)
            var m = es
            m.mediaPill = false
            m.eco = DashEco(deckLinked: true, profile: p)
            let list = deckList(m, at: [100, 101])[1]
            XCTAssertTrue(texts(list).contains("24°"), "the pill stays, \(f)")
            return list.commands.filter { if case let .stroke(_, s) = $0 { return s.width == 3 && s.color != DashEcoDraw.text } else { return false } }.count
        }
        XCTAssertEqual(rings(warmAt: 0.8) - rings(warmAt: 1), 1)
    }

    func testTheProfileNeedsTheDeckAndAQuietMap() {
        var m = es
        m.eco = DashEco(deckLinked: false, profile: profile)
        XCTAssertFalse(texts(deckList(m, at: [101])[0]).contains("ALTITUD"), "no deck: the map")
        m.eco = DashEco(deckLinked: true, profile: profile)
        // A handlebar press brings the map and its buttons back for 8 s; then the profile rises in again.
        let ui = DashUIController()
        ui.update(m)
        XCTAssertTrue(texts(ui.displayList(now: 100)).contains("ALTITUD"))
        XCTAssertTrue(ui.isAnimating(now: 100.5), "the pulse, the drops, the thread")
        _ = ui.handle(.key(.right), now: 101)
        let map = ui.displayList(now: 102)
        XCTAssertFalse(texts(map).contains("ALTITUD"))
        XCTAssertTrue(map.hitRegions.contains { $0.id == "fab.recenter" })
        XCTAssertFalse(ui.isAnimating(now: 105))
        let back = ui.displayList(now: 109.1)
        XCTAssertTrue(texts(back).contains("ALTITUD"))
        func valueAlpha(_ l: DashDisplayList) -> Double? {
            l.commands.lazy.compactMap { if case let .text("2.640", _, st) = $0 { return st.color.alpha } else { return nil } }.first
        }
        XCTAssertEqual(valueAlpha(back) ?? 1, 0, accuracy: 0.01, "it rises in from transparent")
        XCTAssertLessThan(valueAlpha(ui.displayList(now: 109.3)) ?? 1, 0.99)
        XCTAssertEqual(valueAlpha(ui.displayList(now: 109.7)) ?? 0, 1, accuracy: 0.001)
        // The map's buttons off: a press still brings the map back for 8 s, without buttons.
        var bare = m
        bare.mapButtons = false
        let ui2 = DashUIController()
        ui2.update(bare)
        XCTAssertTrue(texts(ui2.displayList(now: 100)).contains("ALTITUD"))
        XCTAssertEqual(ui2.handle(.key(.enter), now: 101), [], "the press acts on nothing")
        let bareMap = ui2.displayList(now: 102)
        XCTAssertFalse(texts(bareMap).contains("ALTITUD"))
        XCTAssertFalse(bareMap.hitRegions.contains { $0.id == "fab.recenter" })
        XCTAssertTrue(texts(ui2.displayList(now: 109.1)).contains("ALTITUD"))
        // With the map back, ★ opens the menu (nothing else to select there).
        _ = ui2.handle(.key(.enter), now: 110)
        XCTAssertEqual(ui2.state.sheet, .none)
        _ = ui2.handle(.key(.enter), now: 111)
        XCTAssertEqual(ui2.state.sheet, .menu)
        // A preview or the arrival card shows instead.
        var preview = m
        preview.nav.preview = DashFixtures.preview().nav.preview
        XCTAssertFalse(texts(deckList(preview, at: [101])[0]).contains("ALTITUD"))
    }

    func testTheProfileLoopsStepAt20FramesASecond() {
        var m = es
        m.eco = DashEco(deckLinked: true, profile: profile)
        let l = deckList(m, at: [100, 101.0, 101.04, 101.06])
        XCTAssertEqual(l[1], l[2], "same 1/20 s step: the same picture")
        XCTAssertNotEqual(l[2], l[3], "the next step moves")
    }

    func testTheProfileThreadBreathesInTwoHalves() {
        var m = es
        m.eco = DashEco(deckLinked: true, profile: profile)
        let ambers: (DashDisplayList) -> [Double] = { l in
            l.commands.compactMap { cmd -> Double? in
                if case let .fill(_, color, _) = cmd, color.argb & 0xFF_FFFF == 0xFFB627 { return color.alpha }
                return nil
            }
        }
        let l = deckList(m, at: [100, 102, 104])
        XCTAssertEqual(ambers(l[1]).count, 28, "two halves of 14 steps")
        XCTAssertGreaterThan(ambers(l[1]).max() ?? 0, (ambers(l[2]).max() ?? 0) + 0.3, "2 s: full breath; 4 s: back to 25 %")
        XCTAssertEqual(strokes(l[1], color: DashColor(rgb: 0xFFB627, alpha: 0.45)), 0, "no still line under the halves")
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

    // MARK: What the road brings (DashRoadCard)

    private func road(_ card: DashEco.Road.Card, inM: Double = 350, since: TimeInterval = 90) -> DashEco.Road {
        DashEco.Road(card: card, inM: inM, at: 100, speedMps: 20, since: since)
    }

    private var twoCurves: DashEco.Road.Card {
        .curves(.init(count: 2, toTheRight: false, shape: [DashPoint(0, 0), DashPoint(0, -50), DashPoint(-40, -80)], announcedM: 400))
    }

    func testTheRoadTextsInBothLanguages() {
        XCTAssertEqual(DashRoadText.curve(toTheRight: false, count: 2, .es), "A la izquierda, y una más")
        XCTAssertEqual(DashRoadText.curve(toTheRight: true, count: 5, .es), "A la derecha, y 4 más")
        XCTAssertEqual(DashRoadText.curve(toTheRight: true, count: 1, .en), "To the right")
        XCTAssertEqual(DashRoadText.curve(toTheRight: false, count: 3, .en), "To the left, 2 more")
        XCTAssertEqual(DashRoadText.countdown(347, imperial: false, .es).value, "350")
        XCTAssertEqual(DashRoadText.countdown(1_240, imperial: false, .es).unit, "km")
        XCTAssertEqual(DashRoadText.countdown(100, imperial: true, .en).value, "350")
        XCTAssertEqual(DashRoadText.countdown(100, imperial: true, .en).unit, "ft")
        XCTAssertEqual(DashRoadText.height(1_104, imperial: false, .es).value, "1.100")
        XCTAssertEqual(DashRoadText.duration(30), "30 min")
        XCTAssertEqual(DashRoadText.duration(60), "1 h")
        XCTAssertEqual(DashRoadText.duration(90), "1 h 30")
    }

    func testTheCurveCountsDownBetweenTwoFixes() {
        let r = road(twoCurves)
        XCTAssertEqual(r.metresLeft(at: 100), 350)
        XCTAssertEqual(r.metresLeft(at: 101), 330)
        XCTAssertEqual(r.metresLeft(at: 110), 310, "never more than two seconds ahead of the GPS")
        XCTAssertTrue(r.isAnimating(at: 101))
        XCTAssertFalse(r.isAnimating(at: 103), "no fix, no movement")
    }

    func testARoadCardTakesTheCornerAndTheFuelCardTalksOverIt() {
        let canvas = DashSize(width: 800, height: 384)
        var m = DashModel(canvas: canvas)
        m.language = .es
        let c = DashLayoutContext(model: m, measurer: ApproximateTextMeasurer())
        func texts(_ e: DashEco) -> [String] {
            DashEcoDraw.commands(e, model: m, c: c, avoid: [], fabs: [], topY: 70, now: 100, profileSince: nil, navCard: nil).compactMap {
                if case let .text(s, _, _) = $0 { return s } else { return nil }
            }
        }
        var e = DashEco(deckLinked: true, rain: DashEco.Rain(inM: 8_000, start: Date(timeIntervalSince1970: 1_793_003_600), durationMin: 40, intensity: .moderate, cardSince: 95), road: road(twoCurves))
        XCTAssertTrue(e.roadTakesTheCorner)
        XCTAssertTrue(texts(e).contains("CURVA CERRADA"))
        XCTAssertFalse(texts(e).contains { $0.lowercased().contains("lluvia") }, "one at a time")
        e.fuel = RefuelFlowText.dashCue(.near(RefuelTarget(place: Place(name: "Estación La Curva", lat: 0, lon: 0), inM: 3_200, onRoute: true), more: 0),
                                        since: 99, now: 100, turnInM: nil, kmToReserve: 42, language: .es, imperial: false)
        XCTAssertFalse(e.roadTakesTheCorner)
        XCTAssertFalse(texts(e).contains("CURVA CERRADA"))
        // The rain waits for its turn: no card, no chip.
        XCTAssertTrue(texts(DashEco(deckLinked: true, rain: DashEco.Rain(inM: 8_000, start: Date(timeIntervalSince1970: 1_793_003_600), durationMin: 40, intensity: .moderate, cardSince: nil))).isEmpty)
    }

    func testTheStopCardLeavesOutWhatItDoesNotKnow() {
        var m = DashModel(canvas: DashSize(width: 800, height: 384))
        m.language = .es
        let c = DashLayoutContext(model: m, measurer: ApproximateTextMeasurer())
        func texts(_ s: DashEco.Road.Stop) -> [String] {
            DashEcoDraw.road(road(.stop(s), inM: 600), model: m, c: c, right: 790, avoid: [], topY: 70, now: 100).compactMap {
                if case let .text(s, _, _) = $0 { return s } else { return nil }
            }
        }
        let at = Date(timeIntervalSince1970: 1_793_003_600), place = GeoPoint(lat: 0, lon: 0)
        let all = texts(.init(place: place, name: "Mirador", kind: .photo, arriveAt: at, stayMin: 20, nextM: 42_000))
        XCTAssertTrue(all.contains("te quedas") && all.contains("sales") && all.contains("la siguiente"), "\(all)")
        let pass = texts(.init(place: place, name: "Mirador", kind: .photo, arriveAt: at, stayMin: 0, nextM: 42_000, nextIsEnd: true))
        XCTAssertFalse(pass.contains("te quedas") || pass.contains("sales"), "\(pass)")
        XCTAssertTrue(pass.contains("llegas") && pass.contains("hasta el final"), "\(pass)")
        XCTAssertEqual(texts(.init(place: place, name: "Mirador", kind: .photo)), ["TU PARADA", "Mirador"])
    }
}
