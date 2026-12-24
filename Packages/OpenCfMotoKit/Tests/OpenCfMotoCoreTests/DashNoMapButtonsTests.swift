// SPDX-License-Identifier: AGPL-3.0-or-later
// The map's buttons off (`DashModel.mapButtons = false`, the app's default): the dash only shows. No search pill,
// no FAB column, no now-playing tile, with or without the deck, and no press or touch brings them back; HOME / the
// assistant key still open the menu / search, the cards keep their buttons, and a press still brings the map back
// over the deck's profile for a while.
import Foundation
import XCTest
@testable import OpenCfMotoCore

final class DashNoMapButtonsTests: XCTestCase {
    private typealias F = DashFixtures
    private static let mapButtons = ["pill", "pill.circuit", "pill.lap", "fab.recenter", "fab.zoomIn", "fab.zoomOut",
                                     "fab.compass", "fab.menu", DashFocusEngine.musicTileId]

    private func off(_ m0: DashModel, deck: Bool = false) -> DashModel {
        var m = m0
        m.mapButtons = false
        if deck { m.eco = DashEco(deckLinked: true) }
        return m
    }

    private func controller(_ model: DashModel, now: TimeInterval = 1_000) -> DashUIController {
        let ui = DashUIController()
        ui.update(model)
        _ = ui.tick(now: now)
        return ui
    }

    private func texts(_ list: DashDisplayList) -> [String] {
        list.commands.compactMap { if case let .text(s, _, _) = $0 { return s }; return nil }
    }

    private func shownButtons(_ ui: DashUIController, now: TimeInterval) -> Set<String> {
        Set(ui.displayList(now: now).hitRegions.map(\.id)).intersection(Self.mapButtons)
    }

    func testTheMapShowsNoButtonsWithOrWithoutTheDeck() {
        for base in [F.withMusic(F.freeRide()), F.withMusic(F.navigating())] {
            for deck in [false, true] {
                let ui = controller(off(base, deck: deck))
                let list = ui.displayList(now: 1_000)
                XCTAssertEqual(shownButtons(ui, now: 1_000), [], "deck \(deck)")
                for word in ["Search here", "Circuit", "Lap"] { XCTAssertFalse(texts(list).contains(word), word) }
                XCTAssertEqual(ui.state.focusOrder, [])
                XCTAssertNil(ui.state.focusedId)
                // What informs stays.
                XCTAssertTrue(list.hitRegions.contains { $0.id == "clock" })
            }
        }
    }

    func testNoPressOrTouchBringsThemBack() {
        let inputs: [DashInput] = [.key(.enter), .key(.left), .key(.right), .key(.up), .key(.down), .knob(1), .knob(-1)]
        for deck in [false, true] {
            let ui = controller(off(F.withMusic(F.navigating()), deck: deck))
            var t = 1_001.0
            for input in inputs {
                XCTAssertEqual(ui.handle(input, now: t), [], "\(input): presses nothing")
                XCTAssertEqual(ui.state.sheet, .none)
                XCTAssertEqual(shownButtons(ui, now: t), [], "\(input)")
                t += 0.5
            }
            // Where the menu button would be: a tap opens nothing and shows nothing.
            let plain = controller(F.withMusic(F.navigating())).displayList(now: 1_000)
            guard let menu = plain.hitRegions.last(where: { $0.id == "fab.menu" }) else { return XCTFail("no fab.menu") }
            let p = menu.rect.center
            let down = ui.handle(.touch(DashTouch(action: .down, x: Int(p.x), y: Int(p.y), time: t)), now: t)
            let up = ui.handle(.touch(DashTouch(action: .up, x: Int(p.x), y: Int(p.y), time: t + 0.05)), now: t + 0.05)
            XCTAssertFalse((down + up).contains(.openMenu))
            XCTAssertEqual(ui.state.sheet, .none)
            XCTAssertEqual(shownButtons(ui, now: t + 0.1), [])
        }
    }

    func testHomeAndTheAssistantKeyStillOpenTheMenuAndSearch() {
        let menu = controller(off(F.navigating()))
        _ = menu.handle(.key(.home), now: 1_001)
        XCTAssertEqual(menu.state.sheet, .menu)
        _ = menu.handle(.key(.back), now: 1_002)
        XCTAssertEqual(menu.state.sheet, .none)
        XCTAssertEqual(shownButtons(menu, now: 1_002), [], "back on the map: still no buttons")
        let search = controller(off(F.freeRide()))
        _ = search.handle(.key(.assistant), now: 1_001)
        XCTAssertEqual(search.state.sheet, .search)
    }

    func testCardsKeepTheirButtons() {
        let preview = controller(off(F.preview()))
        XCTAssertTrue(preview.state.focusOrder.contains(DashFocusEngine.goId))
        XCTAssertFalse(preview.handle(.key(.enter), now: 1_001).isEmpty, "★ acts on the card")
        XCTAssertTrue(controller(off(F.arrival())).state.focusOrder.contains("arrive.done"))
    }

    func testHorizonteSignGoesToTheEdge() throws {
        var m = off(F.navigating())
        m.look = .horizon
        m.nav.speedLimit = SpeedLimit(kmh: 50, label: "50")
        let c = DashLayoutContext(model: m, measurer: ApproximateTextMeasurer())
        let sign = try XCTUnwrap(controller(m).displayList(now: 1_000).hitRegions.last(where: { $0.id == "speed.chip" }))
        XCTAssertGreaterThan(sign.rect.maxX, c.safe.maxX - c.dp(DashDimens.fabLane), "no FAB lane to keep clear of")
    }

    func testTheButtonsOnKeepTodaysBehaviour() {
        var m = F.withMusic(F.freeRide())
        m.mapButtons = true
        XCTAssertFalse(shownButtons(controller(m), now: 1_000).isEmpty)
        XCTAssertEqual(DashModel().mapButtons, true, "Core default: as before")
        XCTAssertFalse(DashMapButtons.stored(nil), "the app's default: off")
        XCTAssertTrue(DashMapButtons.stored(true))
    }
}
