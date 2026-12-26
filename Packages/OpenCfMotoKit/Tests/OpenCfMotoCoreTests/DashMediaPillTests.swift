// SPDX-License-Identifier: AGPL-3.0-or-later
// The CFDL16's own media pill (iOS addition): the dash draws its AVRCP now-playing pill over our picture, bottom-left
// of the 800 × 384 canvas. The Music sheet's text and buttons, the map credit and the ecosystem's cards keep clear of
// it; every other canvas is left as it was.
import Foundation
import XCTest
@testable import OpenCfMotoCore

final class DashMediaPillTests: XCTestCase {
    private typealias F = DashFixtures
    private let t0 = F.musicNow

    private func context(_ m: DashModel) -> DashLayoutContext { DashLayoutContext(model: m, measurer: ApproximateTextMeasurer()) }

    private func pill(_ m: DashModel = F.freeRide()) throws -> DashRect { try XCTUnwrap(DashLayout.dashMediaPill(context(m))) }

    private func sheetList(_ m: DashModel) -> DashDisplayList {
        let ui = DashUIController()
        ui.update(m)
        _ = ui.perform(.openMusic, now: t0)
        return ui.displayList(now: t0)
    }

    private func region(_ l: DashDisplayList, _ id: String) -> DashRect? { l.hitRegions.last { $0.id == id }?.rect }

    private func textRects(_ l: DashDisplayList) -> [(String, DashRect)] {
        l.commands.compactMap { if case let .text(s, r, _) = $0 { return (s, r) } else { return nil } }
    }

    private static func bounds(_ p: DashPath) -> DashRect? {
        var pts: [DashPoint] = []
        for e in p.elements {
            switch e {
            case let .move(a), let .line(a): pts.append(a)
            case let .quad(a, b): pts += [a, b]
            case let .cubic(a, b, c): pts += [a, b, c]
            case .close: break
            }
        }
        guard let x0 = pts.map(\.x).min(), let x1 = pts.map(\.x).max(), let y0 = pts.map(\.y).min(),
              let y1 = pts.map(\.y).max() else { return nil }
        return DashRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0)
    }

    // MARK: Where it is

    func testOnlyOnTheCFDL16Canvas() throws {
        XCTAssertEqual(try pill(), DashRect(x: 0, y: 244, width: 304, height: 54))
        var margins = F.freeRide()
        margins.margins = ScreenMargins(top: 22, bottom: 10, left: 12, right: 14)
        XCTAssertEqual(try pill(margins), DashRect(x: 0, y: 244, width: 304, height: 54), "the dash draws it on the canvas, not the safe area")
        for canvas in [F.wide, F.port, DashSize(width: 544, height: 512), DashSize(width: 384, height: 800)] {
            XCTAssertNil(DashLayout.dashMediaPill(context(F.freeRide(canvas))), "\(canvas)")
        }
    }

    // MARK: The Music sheet

    func testNoTextOrButtonOfTheSheetGoesUnderIt() throws {
        let p = try pill()
        let songs = [
            F.song(), F.song(.paused), F.song(title: F.longSongTitle), F.song(title: ""), F.song(artist: ""),
            F.song(album: ""), F.song(artist: "", album: ""), F.song(artworkId: nil), F.song(duration: 0),
            F.song(title: F.longSongTitle, artist: "", album: "", artworkId: nil, duration: 0),
        ]
        var lap = F.navigating()
        lap.lapTimer = DashLapTimer(title: "LAP 2  0:31.20", meta: "LAST 0:30.00   BEST 0:30.00")
        var longCue = F.navigating()
        longCue.nav.cue = F.longNavCue
        var margins = F.navigating()
        margins.margins = ScreenMargins(top: 22, bottom: 10, left: 12, right: 14)
        for (name, base) in [("free", F.freeRide()), ("nav", F.navigating()), ("lap", lap), ("longCue", longCue),
                             ("margins", margins)] {
            for (i, song) in songs.enumerated() {
                for language in [DashLanguage.en, .es] {
                    var m = F.withMusic(base, song)
                    m.language = language
                    let l = sheetList(m)
                    let tag = "\(name) song \(i) \(language)"
                    for id in ["music.previous", "music.playPause", "music.next", "music.close"] {
                        let r = try XCTUnwrap(region(l, id), "\(tag) \(id)")
                        XCTAssertFalse(r.intersects(p), "\(tag) \(id) \(r)")
                    }
                    for (s, r) in textRects(l) where r.intersects(p) {
                        XCTFail("\(tag): \"\(s)\" under the dash's pill at \(r)")
                    }
                    for case let .image(id, r, _) in l.commands where r.intersects(p) {
                        XCTFail("\(tag): image \(id) under the dash's pill at \(r)")
                    }
                    // the bar too (the layout the scene draws, with the same nav card and speed chip)
                    let sheet = DashLayout.musicSheet(context(m), music: try XCTUnwrap(m.music), language: language,
                                                      reserved: region(l, "nav.card"), avoid: region(l, "speed.chip"),
                                                      pill: p)
                    for r in [sheet.titleRect, sheet.artistRect, sheet.albumRect, sheet.progressRect, sheet.elapsedRect,
                              sheet.remainingRect].compactMap({ $0 }) {
                        XCTAssertFalse(r.intersects(p), "\(tag) \(r)")
                    }
                    XCTAssertEqual(region(l, "music.previous"), sheet.previousRect, "\(tag): the scene draws this layout")
                }
            }
        }
    }

    func testTheSheetKeepsItsShapeAndMovesAboveIt() throws {
        let p = try pill()
        // free ride: the whole block, unchanged, centred in the room above the pill (it was under it, ⏮ at y 222.8)
        let m = F.withMusic(F.freeRide())
        let l = sheetList(m)
        let before = DashLayout.musicSheet(context(m), music: try XCTUnwrap(m.music), language: .en, reserved: nil,
                                           avoid: region(l, "speed.chip"))
        XCTAssertTrue(try XCTUnwrap(region(l, "music.playPause")).intersects(p) == false)
        XCTAssertTrue(before.playPauseRect.intersects(p), "without the pill ⏯ sat under it")
        XCTAssertEqual(try XCTUnwrap(region(l, "music.playPause")).width, before.playPauseRect.width, "the 80-dp ⏯ stays")
        XCTAssertEqual(try XCTUnwrap(region(l, "music.playPause")).maxY, p.minY - 11.2, accuracy: 0.5)
        XCTAssertTrue(textRects(l).contains { $0.0 == "Ruta Sessions" }, "nothing is dropped")
        // navigating: the text above it, the buttons below it; the album and the times give way
        let nav = F.withMusic(F.navigating())
        let ln = sheetList(nav)
        let title = try XCTUnwrap(textRects(ln).first { $0.0 == "Ruta del Sol (Remastered 2012)" }?.1)
        let play = try XCTUnwrap(region(ln, "music.playPause"))
        XCTAssertLessThanOrEqual(title.maxY, p.minY)
        XCTAssertGreaterThanOrEqual(play.minY, p.maxY)
        XCTAssertTrue(textRects(ln).contains { $0.0 == "Los Pistones" }, "the artist stays")
        XCTAssertGreaterThanOrEqual(try XCTUnwrap(region(ln, "music.previous")).minX, try XCTUnwrap(region(ln, "nav.card")).minX)
    }

    func testOtherCanvasesAreLeftAsTheyWere() throws {
        for canvas in [F.wide, F.port, DashSize(width: 544, height: 512)] {
            for base in [F.freeRide(canvas), F.navigating(canvas)] {
                let m = F.withMusic(base)
                let l = sheetList(m)
                let plain = DashLayout.musicSheet(context(m), music: try XCTUnwrap(m.music), language: .en,
                                                  reserved: region(l, "nav.card"), avoid: region(l, "speed.chip"))
                XCTAssertEqual(region(l, "music.previous"), plain.previousRect, "\(canvas)")
                XCTAssertEqual(region(l, "music.playPause"), plain.playPauseRect, "\(canvas)")
            }
        }
    }

    // MARK: The map

    func testTheMapCreditRisesAboveIt() throws {
        let p = try pill()
        for m in [F.freeRide(), F.navigating(), F.preview(), F.arrival()] {
            let ui = DashUIController()
            ui.update(m)
            let l = ui.displayList(now: 100)
            guard let credit = textRects(l).first(where: { $0.0 == MapTileSource.openStreetMapCredit })?.1 else { continue }
            XCTAssertFalse(credit.intersects(p), "\(credit)")
        }
    }

    func testTheEcoCardsStayClearOfItAndTheRainCardDoesNotRiseForIt() throws {
        let p = try pill()
        let c = context(F.navigating())
        let rain = DashEco.Rain(inM: 8_000, start: Date(timeIntervalSince1970: 1_793_003_600), durationMin: 40,
                                intensity: .moderate, coldAfterC: 7, routePoints: 3 ... 9, cardSince: 0)
        func card(right: Double, now: TimeInterval) -> DashRect? {
            let chip = DashRect(x: 560, y: 292, width: 152, height: 84) // the speed chip
            let cmds = DashEcoDraw.rain(rain, model: F.navigating(), c: c, right: right, avoid: [chip], now: now)
            for case let .fill(path, color, _) in cmds where (color.argb >> 24) > 128 && (color.argb & 0xFFFFFF) == (DashEcoDraw.cardFill.argb & 0xFFFFFF) {
                return Self.bounds(path)
            }
            return nil
        }
        // on the right (the usual place): the card keeps its place above the speed chip, lower than the pill's top;
        // neither the pill nor a credit on the left lifts it
        let right = try XCTUnwrap(card(right: 718, now: 2))
        XCTAssertEqual(right.maxY, 284, accuracy: 1e-9)
        XCTAssertFalse(right.intersects(p))
        XCTAssertEqual(DashEcoDraw.cardBottom(418, 718, avoid: [DashRect(x: 8, y: 220, width: 102, height: 18)], c: c),
                       c.safe.maxY - 8, accuracy: 1e-9, "a credit on the left does not lift a card on the right")
        // a narrow map (a lane far to the left): the card would reach under the pill, so it rises above it
        let narrow = try XCTUnwrap(card(right: 420, now: 2))
        XCTAssertFalse(narrow.intersects(p))
        XCTAssertEqual(narrow.maxY, p.minY - 8, accuracy: 1e-9)
        // the chip after the card folds
        let chip = try XCTUnwrap(card(right: 300, now: DashEco.rainCardDuration + 1))
        XCTAssertFalse(chip.intersects(p))
        // the profile (DashPerfil, full width under the numbers): the rider and the pills stay right of the pill, from the
        // first metre; the road ahead keeps one scale to the end
        let points = (0 ... 20).map { DashEco.ProfilePoint(fraction: Double($0) / 20, elevationM: 2_600 + Double($0 % 5) * 80,
                                                           tempC: 14 - Double($0) / 3, wet: false) }
        for done in [0.0, 0.05, 0.2, 0.39, 0.7] {
            let profile = DashEco.Profile(altitudeM: 2_640, tempNowC: 14, coldC: 7, coldInMin: 36, points: points, doneFraction: done,
                                          cold: DashEco.Mark(fraction: 0.9, tempC: 7))
            let chart = DashRect(x: 0, y: 226, width: 800, height: 120)
            let l = try XCTUnwrap(RouteProfileChart.layout(profile, in: chart, unit: 1, style: .dash, showTimes: false, imperial: false,
                                                           riderMinX: p.maxX + 18, you: "", clock: { _ in "" },
                                                           temperature: { "\(Int($0))°" }, altitude: { "\(Int($0))" },
                                                           textWidth: { t, _ in Double(t.count) * 10 }))
            XCTAssertGreaterThanOrEqual(l.rider.x, p.maxX + 18 - 1e-9, "done \(done)")
            XCTAssertFalse(l.pills.contains { $0.rect.intersects(p) }, "done \(done)")
            XCTAssertEqual(l.curve.last?.x ?? 0, 776, accuracy: 1e-9)
            XCTAssertGreaterThanOrEqual(l.curve.first?.x ?? 0, 24 - 1e-9)
        }
    }

    /// Nothing has played: the dash draws no pill, so the profile's road starts at the left edge. Once something has,
    /// the rider keeps clear of its place.
    func testTheProfileTakesTheWholeWidthWhileNothingHasPlayed() throws {
        let points = (0 ... 20).map { DashEco.ProfilePoint(fraction: Double($0) / 20, elevationM: 1_300 + Double($0) * 40, tempC: 20, wet: false) }
        func riderX(pill: Bool) throws -> Double {
            var m = F.navigating()
            m.mediaPill = pill
            m.eco = DashEco(deckLinked: true, profile: DashEco.Profile(altitudeM: 1_300, tempNowC: 20, coldC: nil, coldInMin: nil,
                                                                       points: points, doneFraction: 0))
            let ui = DashUIController()
            ui.update(m)
            // the rider's dot is the last white circle on the chart
            let circles = ui.displayList(now: 100).commands.compactMap { cmd -> DashRect? in
                guard case let .fill(path, color, _) = cmd, color == DashEcoDraw.text, let b = Self.bounds(path) else { return nil }
                return b.minY > 226 && abs(b.width - b.height) < 0.5 ? b : nil
            }
            return try XCTUnwrap(circles.last).midX
        }
        XCTAssertEqual(try riderX(pill: false), 24, accuracy: 0.5)
        XCTAssertEqual(try riderX(pill: true), try pill().maxX + 18, accuracy: 0.5)
        XCTAssertTrue(F.navigating().mediaPill, "unknown: its place stays free")
    }
}
