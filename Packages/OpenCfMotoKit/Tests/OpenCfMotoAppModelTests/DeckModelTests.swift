// SPDX-License-Identifier: AGPL-3.0-or-later
// The landscape companion deck (docs/spec/deck.md): a cover like pocket mode (never both, screen kept awake),
// opened by itself when the dash goes live with the phone in landscape; the selector drives what the dash
// shows (map / held route overview / Music sheet) and follows it back; each view's buttons; the preview,
// confirm and arrival answers; buttons not on the deck do nothing; no place names in the log.
import Foundation
import XCTest
@testable import OpenCfMotoAppModel
@testable import OpenCfMotoCore

final class DeckModelTests: XCTestCase {
    private let rider = LocationFix(lat: 4.6584, lon: -74.0930, speedMps: 0, timeMs: 1_790_000_000_000)
    private let cafe = Place(name: "Café", lat: 4.70, lon: -74.04)
    private let mirador = Place(name: "Mirador", lat: 4.72, lon: -73.97)

    @MainActor
    private func harness() -> AppTestHarness {
        let h = AppTestHarness()
        h.ride.tuning.pocketCountdown = 30
        return h
    }

    @MainActor
    private func actions(_ page: DeckPage) -> [DeckAction] { page.tiles.map(\.action) }

    @MainActor
    private func navigate(_ h: AppTestHarness, to place: Place) async {
        h.location.emit(rider)
        h.model.navigation.navigate(to: place)
        _ = await eventually { h.model.navigation.snapshot.mode.isNavigating }
    }

    // MARK: Cover

    @MainActor
    func testTheDeckIsACoverLikePocketModeNeverBoth() async {
        let h = harness()
        XCTAssertFalse(h.ride.isDeckActive)
        XCTAssertFalse(h.system.isIdleTimerDisabled)
        h.ride.enterDeck()
        XCTAssertTrue(h.ride.isDeckActive)
        XCTAssertTrue(h.system.isIdleTimerDisabled, "the deck keeps the screen awake")
        h.ride.enterRideMode()
        XCTAssertTrue(h.ride.isRideModeActive)
        XCTAssertFalse(h.ride.isDeckActive, "pocket mode replaces the deck")
        h.ride.enterDeck()
        XCTAssertTrue(h.ride.isDeckActive)
        XCTAssertFalse(h.ride.isRideModeActive, "the deck replaces pocket mode")
        h.ride.exitDeck()
        XCTAssertFalse(h.ride.isDeckActive)
        XCTAssertFalse(h.system.isIdleTimerDisabled)
    }

    @MainActor
    func testTheDashGoingLiveInLandscapeOpensTheDeckWithoutACountdown() async {
        let h = harness()
        h.ride.isInterfaceLandscape = { true }
        h.ride.projectionChanged(active: true)
        XCTAssertTrue(h.ride.isDeckActive)
        XCTAssertNil(h.ride.pocketCountdown)
        XCTAssertFalse(h.ride.isRideModeActive)
        // A Go with the deck up offers nothing: the deck is already the riding screen.
        h.location.emit(rider)
        h.model.navigation.navigate(to: cafe)
        _ = await eventually { h.model.navigation.snapshot.mode.isNavigating }
        await settle(0.1)
        XCTAssertNil(h.ride.pocketCountdown)
        XCTAssertTrue(h.ride.isDeckActive)
    }

    @MainActor
    func testAGoInLandscapeWithoutTheDeckOffersNothing() async {
        let h = harness()
        h.ride.projectionChanged(active: true)
        XCTAssertEqual(h.ride.pocketCountdown?.trigger, .connected, "portrait: the pocket-mode offer as before")
        h.ride.cancelPocketCountdown()
        h.ride.isInterfaceLandscape = { true }
        await navigate(h, to: cafe)
        await settle(0.1)
        XCTAssertNil(h.ride.pocketCountdown, "a phone in landscape is watched, not pocketed")
        XCTAssertFalse(h.ride.isDeckActive, "only the dash going live opens the deck by itself")
    }

    @MainActor
    func testNoPocketOfferWhileTheDeckIsUp() async {
        let h = harness()
        h.ride.enterDeck()
        h.ride.projectionChanged(active: true)
        XCTAssertNil(h.ride.pocketCountdown)
        XCTAssertTrue(h.ride.isDeckActive)
    }

    // MARK: «Mapa»

    @MainActor
    func testTheMapViewHasZoomCompassVoiceHomeAndRecord() async {
        let h = harness()
        let deck = h.model.deck
        guard case let .main(view, tiles) = deck.page else { return XCTFail("\(deck.page)") }
        XCTAssertEqual(view, .map)
        XCTAssertEqual(tiles.map(\.action), [.zoomOut, .zoomIn, .compass, .voice, .home, .record])
        XCTAssertTrue(tiles.allSatisfy { $0.columns == 1 && $0.rows == 1 })
        XCTAssertEqual(tiles.first { $0.action == .voice }?.isOn, true)
        XCTAssertEqual(tiles.first { $0.action == .home }?.isEnabled, false, "no home saved yet")
        XCTAssertEqual(tiles.first { $0.action == .record }?.isOn, false)
        let headingUp = h.ride.dashUIState.camera.headingUp
        XCTAssertEqual(tiles.first { $0.action == .compass }?.isOn, headingUp)

        deck.perform(.compass)
        XCTAssertEqual(h.ride.dashUIState.camera.headingUp, !headingUp)
        XCTAssertEqual(deck.page.tiles.first { $0.action == .compass }?.isOn, !headingUp, "the button follows the dash")
        deck.perform(.voice)
        XCTAssertFalse(h.model.settings.current.map.voiceOn)
        XCTAssertEqual(deck.page.tiles.first { $0.action == .voice }?.isOn, false)
        deck.perform(.voice)
        XCTAssertTrue(h.model.settings.current.map.voiceOn)
        let zoom = h.ride.dashUIState.camera.zoom
        deck.perform(.zoomIn)
        XCTAssertGreaterThan(h.ride.dashUIState.camera.zoom, zoom)
    }

    @MainActor
    func testHomeOpensAPreviewOnTheDashAndTheDeckAnswersIt() async {
        let h = harness()
        h.location.emit(rider)
        h.model.navigation.setHome(cafe)
        let deck = h.model.deck
        XCTAssertEqual(deck.page.tiles.first { $0.action == .home }?.isEnabled, true)
        deck.perform(.home)
        let previewing = await eventually { h.model.navigation.snapshot.preview != nil }
        XCTAssertTrue(previewing)
        guard case let .preview(_, _, tiles) = deck.page else { return XCTFail("\(deck.page)") }
        XCTAssertEqual(tiles.map(\.action), [.go, .cancelPreview, .otherRoute])
        XCTAssertEqual(tiles.first?.columns, 2)
        XCTAssertEqual(tiles.first?.rows, 2)
        XCTAssertEqual(tiles.first?.style, .primary)
        _ = await eventually { deck.page.tiles.first?.isEnabled == true } // the route arrived
        deck.perform(.cancelPreview)
        let cancelled = await eventually { h.model.navigation.snapshot.preview == nil }
        XCTAssertTrue(cancelled)
        guard case .main = deck.page else { return XCTFail("\(deck.page)") }
    }

    // MARK: «Ruta»

    @MainActor
    func testRouteWithoutARouteListsHomeAndFavouritesAndLeavesTheDashOnTheMap() async {
        let h = harness()
        let nav = h.model.navigation
        nav.setHome(cafe)
        for i in 0 ..< 7 { nav.saveFavorite(Place(name: "Fav \(i)", lat: 4.6 + Double(i) / 100, lon: -74.0)) }
        let deck = h.model.deck
        deck.select(.route)
        XCTAssertTrue(h.ride.dashUIState.camera.follow, "no route: the dash keeps following")
        guard case let .main(view, tiles) = deck.page else { return XCTFail("\(deck.page)") }
        XCTAssertEqual(view, .route)
        XCTAssertEqual(tiles.count, 1 + DeckModel.destinationSlots, "home + five favourites: one 3 × 2 grid")
        XCTAssertEqual(tiles.first?.action, .home)
        XCTAssertEqual(tiles.dropFirst().map(\.title), nav.favorites.prefix(5).map { Optional($0.name) })

        h.location.emit(rider)
        deck.perform(.favorite(1))
        let previewing = await eventually { nav.snapshot.preview?.place.name == nav.favorites[1].name }
        XCTAssertTrue(previewing, "a favourite opens a preview, never a route by itself")
        XCTAssertFalse(nav.snapshot.mode.isNavigating)
        _ = await eventually { deck.page.tiles.first { $0.action == .go }?.isEnabled == true }
        deck.perform(.go)
        let going = await eventually { nav.snapshot.mode.isNavigating }
        XCTAssertTrue(going)
    }

    @MainActor
    func testRouteWhileNavigatingHoldsTheOverviewUntilARecenter() async {
        let h = harness()
        await navigate(h, to: cafe)
        let deck = h.model.deck
        deck.select(.route)
        XCTAssertFalse(h.ride.dashUIState.camera.follow)
        XCTAssertNil(h.ride.dashUIState.camera.autoRecenterAt, "held")
        guard case let .main(view, tiles) = deck.page else { return XCTFail("\(deck.page)") }
        XCTAssertEqual(view, .route)
        XCTAssertEqual(Array(tiles.map(\.action).prefix(4)), [.recalc, .voice, .endRoute, .home])
        XCTAssertEqual(tiles.first { $0.action == .endRoute }?.style, .caution)
        // A recenter from the handlebar ends the overview: the selector shows «Mapa» again.
        h.ride.performDashIntent(.recenter)
        guard case let .main(after, _) = deck.page else { return XCTFail("\(deck.page)") }
        XCTAssertEqual(after, .map)
        deck.select(.route)
        deck.select(.map)
        XCTAssertTrue(h.ride.dashUIState.camera.follow, "«Mapa» recenters the dash")
    }

    @MainActor
    func testEndRouteAsksOnTheDashAndTheDeckAnswersTheCard() async {
        let h = harness()
        await navigate(h, to: cafe)
        let deck = h.model.deck
        deck.select(.route)
        deck.perform(.endRoute)
        XCTAssertEqual(h.ride.dashUIState.sheet, .confirm)
        guard case let .confirm(kind, tiles) = deck.page else { return XCTFail("\(deck.page)") }
        XCTAssertEqual(kind, .endRoute)
        XCTAssertEqual(tiles.map(\.action), [.confirmNo, .confirmYes])
        XCTAssertEqual(tiles.first?.style, .primary, "the safe answer is the big one")
        deck.perform(.confirmNo)
        XCTAssertEqual(h.ride.dashUIState.sheet, .none)
        XCTAssertTrue(h.model.navigation.snapshot.mode.isNavigating, "keeping the route changes nothing")
        deck.perform(.endRoute)
        deck.perform(.confirmYes)
        let ended = await eventually { !h.model.navigation.snapshot.mode.isNavigating }
        XCTAssertTrue(ended)
    }

    @MainActor
    func testAnotherDestinationWhileNavigatingAsksBeforeReplacingTheRoute() async {
        let h = harness()
        h.model.navigation.saveFavorite(mirador)
        await navigate(h, to: cafe)
        let deck = h.model.deck
        deck.select(.route)
        deck.perform(.favorite(0))
        _ = await eventually { deck.page.tiles.first { $0.action == .go }?.isEnabled == true }
        deck.perform(.go)
        guard case let .confirm(kind, _) = deck.page else { return XCTFail("\(deck.page)") }
        XCTAssertEqual(kind, .changeRoute)
        deck.perform(.confirmYes)
        let replaced = await eventually { h.model.navigation.snapshot.mode == .navTo(self.mirador) }
        XCTAssertTrue(replaced)
    }

    // MARK: «Música»

    @MainActor
    func testMusicViewShowsTransportButtonsAndFollowsTheDashSheet() async {
        let h = harness()
        let deck = h.model.deck
        deck.select(.music)
        guard case let .main(view, tiles) = deck.page else { return XCTFail("\(deck.page)") }
        XCTAssertEqual(view, .music, "no music on the dash: the transport buttons stay")
        // Play / Pause across the top; Previous and Next under it, half a row each
        XCTAssertEqual(tiles.map(\.action), [.musicPlayPause, .musicPrevious, .musicNext])
        XCTAssertEqual(DeckGridLayout.place(tiles).map { [$0.halfColumn, $0.row, $0.tile.halfColumns, $0.tile.rows] },
                       [[0, 0, 6, 1], [0, 1, 3, 1], [3, 1, 3, 1]])
        let usable = h.model.music.isEnabled && h.model.music.authorization == .authorized
        XCTAssertTrue(tiles.allSatisfy { $0.isEnabled == usable })
        deck.select(.map)
        guard case let .main(back, _) = deck.page else { return XCTFail("\(deck.page)") }
        XCTAssertEqual(back, .map)
    }

    // MARK: Guards

    @MainActor
    func testAButtonThatIsNotOnTheDeckDoesNothing() async {
        let h = harness()
        await navigate(h, to: cafe)
        let deck = h.model.deck
        // «Mapa» has no End route button: a stale tap from an old page must not end the route.
        deck.perform(.endRoute)
        XCTAssertNotEqual(h.ride.dashUIState.sheet, .confirm)
        deck.perform(.confirmYes)
        await settle(0.1)
        XCTAssertTrue(h.model.navigation.snapshot.mode.isNavigating)
    }

    @MainActor
    func testTheLogNeverNamesAPlace() async {
        XCTAssertEqual(DeckModel.logName(.favorite(0)), "favorite 1")
        XCTAssertEqual(DeckModel.logName(.musicNext), "musicNext")
    }
}
