// SPDX-License-Identifier: AGPL-3.0-or-later
// A dash without buttons while the deck is up (docs/spec/deck.md «A dash without buttons»): the search pill with
// Circuit / Lap, the FAB column and the now-playing tile live on the phone, so the map hides them; the first handlebar
// press only brings them back (nothing blind is pressed), they go again 8 s after the last press, a touch shows them
// when it ends, HOME / the assistant key still open the menu / search, and the cards keep their buttons.
import Foundation
import XCTest
@testable import OpenCfMotoCore

final class DashDeckQuietMapTests: XCTestCase {
    private typealias F = DashFixtures
    private static let mapButtons = ["pill", "pill.circuit", "pill.lap", "fab.recenter", "fab.zoomIn", "fab.zoomOut",
                                     "fab.compass", "fab.menu", DashFocusEngine.musicTileId]

    private func deck(_ m0: DashModel) -> DashModel {
        var m = m0
        m.eco = DashEco(deckLinked: true)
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

    private func ids(_ list: DashDisplayList) -> Set<String> { Set(list.hitRegions.map(\.id)) }

    private func shownButtons(_ ui: DashUIController, now: TimeInterval) -> Set<String> {
        ids(ui.displayList(now: now)).intersection(Self.mapButtons)
    }

    // MARK: Without the deck nothing changes

    func testWithoutTheDeckTheMapKeepsItsButtons() {
        for m in [F.withMusic(F.freeRide()), F.withMusic(F.navigating())] {
            let ui = controller(m)
            XCTAssertFalse(shownButtons(ui, now: 1_000).isEmpty)
            XCTAssertTrue(ui.state.focusOrder.contains("fab.menu"))
            // The deck closed again: the same as never having had it.
            var closed = m
            closed.eco = DashEco(deckLinked: false)
            XCTAssertEqual(controller(closed).displayList(now: 1_000), ui.displayList(now: 1_000))
        }
    }

    // MARK: The deck is up

    func testWithTheDeckUpTheMapShowsNoButtons() {
        for m in [F.withMusic(F.freeRide()), F.withMusic(F.navigating())] {
            let plain = controller(m).displayList(now: 1_000)
            let ui = controller(deck(m))
            let quiet = ui.displayList(now: 1_000)
            XCTAssertEqual(ids(quiet).intersection(Self.mapButtons), [], "no pill, FAB or tile")
            XCTAssertEqual(ui.state.focusOrder, [])
            XCTAssertNil(ui.state.focusedId)
            if !m.navigating { XCTAssertTrue(texts(plain).contains("Search here"), "the pill is there without the deck") }
            for word in ["Search here", "Circuit", "Lap"] where texts(plain).contains(word) {
                XCTAssertFalse(texts(quiet).contains(word), word)
            }
            // What informs stays: the clock, the speed chip, the navigation card while navigating.
            XCTAssertTrue(ids(quiet).contains("clock") || !ids(plain).contains("clock"))
            XCTAssertTrue(ids(quiet).contains("speed.chip") || !ids(plain).contains("speed.chip"))
            XCTAssertLessThan(quiet.commands.count, plain.commands.count)
        }
    }

    func testAPressOnlyShowsTheButtonsAndTheyGoAgainEightSecondsAfterTheLast() {
        let ui = controller(deck(F.withMusic(F.navigating())))
        XCTAssertEqual(ui.handle(.key(.enter), now: 1_001), [], "★ on a map without buttons presses nothing")
        XCTAssertEqual(ui.state.sheet, .none)
        XCTAssertEqual(shownButtons(ui, now: 1_001), Set(Self.mapButtons).subtracting(["pill", "pill.circuit", "pill.lap"]))
        XCTAssertEqual(ui.state.focusedId, "fab.recenter", "the usual item while navigating")
        // Now the presses act on what the rider sees.
        XCTAssertEqual(ui.handle(.key(.right), now: 1_003), [])
        XCTAssertEqual(ui.state.focusedId, "fab.zoomIn")
        XCTAssertFalse(shownButtons(ui, now: 1_010.9).isEmpty, "8 s from the last press")
        XCTAssertEqual(shownButtons(ui, now: 1_011.1), [])
        XCTAssertEqual(ui.state.focusOrder, [])
        // Next time they come back on the usual item, not where the knob was.
        XCTAssertEqual(ui.handle(.knob(1), now: 1_020), [])
        XCTAssertEqual(ui.state.focusedId, "fab.recenter")
    }

    func testEveryFocusKeyAndTheKnobOnlyShowThem() {
        let inputs: [DashInput] = [.key(.enter), .key(.left), .key(.right), .key(.up), .key(.down), .knob(1), .knob(-1)]
        for input in inputs {
            let ui = controller(deck(F.freeRide()))
            XCTAssertEqual(ui.handle(input, now: 1_001), [], "\(input)")
            XCTAssertEqual(ui.state.sheet, .none, "\(input)")
            XCTAssertEqual(ui.state.focusedId, "pill", "\(input): the first item, not moved")
            XCTAssertTrue(shownButtons(ui, now: 1_001).contains("fab.menu"), "\(input)")
        }
    }

    func testHomeAndTheAssistantKeyStillOpenTheMenuAndSearch() {
        let menu = controller(deck(F.navigating()))
        _ = menu.handle(.key(.home), now: 1_001)
        XCTAssertEqual(menu.state.sheet, .menu)
        let search = controller(deck(F.freeRide()))
        _ = search.handle(.key(.assistant), now: 1_001)
        XCTAssertEqual(search.state.sheet, .search)
        // BACK out of the menu: the buttons are there for the next press.
        _ = menu.handle(.key(.back), now: 1_002)
        XCTAssertEqual(menu.state.sheet, .none)
        XCTAssertTrue(shownButtons(menu, now: 1_002).contains("fab.menu"))
    }

    func testCardsKeepTheirButtons() {
        let preview = controller(deck(F.preview()))
        XCTAssertTrue(preview.state.focusOrder.contains(DashFocusEngine.goId))
        XCTAssertFalse(shownButtons(preview, now: 1_000).contains("pill"), "the pill goes, the card stays")
        XCTAssertFalse(preview.handle(.key(.enter), now: 1_001).isEmpty, "★ acts on the card at once")
        let arrival = controller(deck(F.arrival()))
        XCTAssertTrue(arrival.state.focusOrder.contains("arrive.done"))
    }

    func testATouchHitsThePictureTheRiderSawAndShowsTheButtonsWhenItEnds() {
        // Where the menu button is on the normal map…
        let plain = controller(F.freeRide()).displayList(now: 1_000)
        guard let menu = plain.hitRegions.last(where: { $0.id == "fab.menu" }) else { return XCTFail("no fab.menu") }
        let ui = controller(deck(F.freeRide()))
        let p = menu.rect.center
        let down = ui.handle(.touch(DashTouch(action: .down, x: Int(p.x), y: Int(p.y), time: 1_001)), now: 1_001)
        XCTAssertEqual(shownButtons(ui, now: 1_001), [], "still hidden while the finger is down")
        let up = ui.handle(.touch(DashTouch(action: .up, x: Int(p.x), y: Int(p.y), time: 1_001.05)), now: 1_001.05)
        XCTAssertFalse((down + up).contains(.openMenu), "a blind tap opens nothing")
        XCTAssertEqual(ui.state.sheet, .none)
        XCTAssertTrue(shownButtons(ui, now: 1_001.1).contains("fab.menu"), "they come back when it ends")
    }

    func testTheOptionOffKeepsTheButtons() {
        var o = DashUIController.Options()
        o.deckHidesMapButtonsAfter = nil
        let ui = DashUIController(options: o)
        ui.update(deck(F.freeRide()))
        XCTAssertTrue(ids(ui.displayList(now: 1_000)).contains("fab.menu"))
    }
}
