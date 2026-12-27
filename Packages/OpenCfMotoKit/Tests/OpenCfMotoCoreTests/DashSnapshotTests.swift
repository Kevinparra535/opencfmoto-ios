// SPDX-License-Identifier: AGPL-3.0-or-later
// Snapshot scenes of the dash UI: every scene is built through `DashUIController`, exported to SVG
// and — when `python3 -c "import cairosvg"` works — converted to PNG in docs/screenshots/dash/.
// Set DASH_SNAPSHOTS=0 to skip writing PNGs. The tests never fail because cairosvg is missing.
import Foundation
import XCTest
@testable import OpenCfMotoCore

final class DashSnapshotTests: XCTestCase {
    static let repoRoot: URL = {
        var u = URL(fileURLWithPath: #filePath)
        for _ in 0 ..< 5 { u.deleteLastPathComponent() }
        return u
    }()
    static let outDir = repoRoot.appendingPathComponent("docs/screenshots/dash", isDirectory: true)

    static let cairoAvailable: Bool = {
        if ProcessInfo.processInfo.environment["DASH_SNAPSHOTS"] == "0" { return false }
        return run(["python3", "-c", "import cairosvg"]) == 0
    }()

    @discardableResult
    static func run(_ args: [String]) -> Int32 {
        #if os(macOS) || os(Linux)
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        p.arguments = args
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return -1 }
        p.waitUntilExit()
        return p.terminationStatus
        #else
        return -1 // no subprocesses on iOS: snapshots are SVG-only there
        #endif
    }

    /// Exports one frame; returns the SVG text. Writes `<name>.png` when cairosvg is available.
    @discardableResult
    func snapshot(_ name: String, _ list: DashDisplayList, file: StaticString = #filePath, line: UInt = #line) -> String {
        let svg = DashSVGExporter().svg(list)
        XCTAssertTrue(svg.hasPrefix("<svg"), file: file, line: line)
        XCTAssertTrue(svg.hasSuffix("</svg>"), file: file, line: line)
        XCTAssertEqual(svg.components(separatedBy: "<g").count - 1, svg.components(separatedBy: "</g>").count - 1,
                       "balanced groups", file: file, line: line)
        guard Self.cairoAvailable else { return svg }
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("opencfmoto-dash-snapshots", isDirectory: true)
        try? FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(at: Self.outDir, withIntermediateDirectories: true)
        let svgURL = tmp.appendingPathComponent("\(name).svg")
        let pngURL = Self.outDir.appendingPathComponent("\(name).png")
        do {
            try svg.write(to: svgURL, atomically: true, encoding: .utf8)
        } catch {
            XCTFail("cannot write \(svgURL.path): \(error)", file: file, line: line)
            return svg
        }
        let status = Self.run(["python3", "-c",
                               "import sys, cairosvg; cairosvg.svg2png(url=sys.argv[1], write_to=sys.argv[2])",
                               svgURL.path, pngURL.path])
        XCTAssertEqual(status, 0, "cairosvg failed for \(name)", file: file, line: line)
        return svg
    }

    private func frame(_ model: DashModel, now: TimeInterval = 100, setup: (DashUIController) -> Void = { _ in }) -> DashDisplayList {
        let ui = DashUIController()
        ui.update(model)
        setup(ui)
        return ui.displayList(now: now)
    }

    private func assertHas(_ list: DashDisplayList, _ ids: [String], file: StaticString = #filePath, line: UInt = #line) {
        let present = Set(list.hitRegions.map(\.id))
        for id in ids { XCTAssertTrue(present.contains(id), "missing hit region \(id)", file: file, line: line) }
    }

    // MARK: Landscape 800×384

    func testLandscapeFreeRide() {
        let list = frame(DashFixtures.freeRide())
        assertHas(list, ["pill", "pill.circuit", "pill.lap", "fab.recenter", "fab.zoomIn", "fab.zoomOut", "fab.compass", "fab.menu"])
        let svg = snapshot("land-free-ride", list)
        XCTAssertTrue(svg.contains(">Search here<"))
        XCTAssertTrue(svg.contains(">Circuit<"))
        XCTAssertTrue(svg.contains(">50<")) // limit sign
        XCTAssertTrue(svg.contains(">42<")) // speed
        XCTAssertTrue(svg.contains(">© OpenStreetMap<")) // the map credit (default OSM tiles, §10.4)
    }

    func testLandscapePreviewWithTwoChips() {
        let list = frame(DashFixtures.preview())
        assertHas(list, ["preview.go", "preview.chip.0", "preview.chip.1", "preview.save", "preview.circuit", "preview.cancel"])
        let svg = snapshot("land-preview", list)
        XCTAssertTrue(svg.contains(">★ Fast · 14:14 · 10.2 km<"))
        XCTAssertTrue(svg.contains(">Câmpina<"))
    }

    func testLandscapeNavigatingTurnLanesLimit() {
        let list = frame(DashFixtures.navigating())
        assertHas(list, ["nav.card", "metrics.card", "speed.chip", "fab.recenter"])
        // P0: no End on the map (D01, it is in the menu behind a confirmation), no ALT (D12)
        XCTAssertFalse(list.hitRegions.contains { $0.id == "metrics.end" })
        let svg = snapshot("land-navigating", list)
        XCTAssertTrue(svg.contains(">350 m<"))
        XCTAssertTrue(svg.contains(">TIME<"))
        XCTAssertFalse(svg.contains(">End<"))
        XCTAssertFalse(svg.contains(">ALT<"))
        XCTAssertTrue(svg.contains(">© OpenStreetMap<")) // above the metrics card
    }

    func testLandscapeOffRoute() {
        snapshot("land-off-route", frame(DashFixtures.navigating(offRoute: true)))
    }

    func testLandscapeMenuOpen() {
        let list = frame(DashFixtures.navigating()) { ui in _ = ui.handle(.key(.home), now: 100) }
        assertHas(list, ["dimmer", "menu.recenter", "menu.park"]) // opens on Recenter; End is further down (P0)
        snapshot("land-menu", list)
    }

    func testLandscapeSearchOpen() {
        let list = frame(DashFixtures.withSearchResults(DashFixtures.freeRide())) { ui in _ = ui.handle(.key(.assistant), now: 100) }
        assertHas(list, ["search.back", "search.chip.0", "search.typeOnPhone", "search.result.0"])
        snapshot("land-search", list)
    }

    func testLandscapeSearchIdle() {
        let list = frame(DashFixtures.freeRide()) { ui in _ = ui.handle(.key(.assistant), now: 100) }
        assertHas(list, ["search.idle.0"])
        snapshot("land-search-idle", list)
    }

    func testLandscapeArriveCard() {
        let list = frame(DashFixtures.arrival())
        assertHas(list, ["arrive.park", "arrive.find", "arrive.done"])
        snapshot("land-arrive", list)
    }

    func testLandscapeNight() {
        var m = DashFixtures.navigating()
        m.isNight = true
        let list = frame(m)
        XCTAssertTrue(list.commands.contains { if case let .tile(_, _, _, _, t) = $0 { return t == .mutedNight }; return false })
        snapshot("land-night", list)
    }

    func testLandscapeFocusRing() {
        let list = frame(DashFixtures.freeRide()) { ui in
            _ = ui.handle(.knob(1), now: 100)
            _ = ui.handle(.knob(1), now: 100)
        }
        snapshot("land-focus-ring", list)
    }

    func testLandscapePinSetupAndLap() {
        var m = DashFixtures.freeRide()
        let pin = Place(name: "Dropped pin", lat: 45.1285, lon: 25.7365, category: "pin", subtitle: "45.12850, 25.73650")
        m.nav.preview = RoutePreview(place: pin, meta: pin.subtitle, pinMode: true)
        m.lapTimer = DashLapTimer(title: "LAP 2  0:31.20", meta: "LAST 0:30.00   BEST 0:30.00")
        let list = frame(m)
        assertHas(list, ["preview.home", "preview.marker", "preview.cancel", "lap.card"])
        snapshot("land-pin-setup-lap", list)
    }

    func testLandscapeToastAndBanner() {
        var m = DashFixtures.navigating()
        m.linkBanner = "Reconnecting…"
        let list = frame(m) { ui in ui.showToast("Parking marked", now: 99) }
        snapshot("land-toast-banner", list)
    }

    // MARK: Fuel MVP: the low-range toast (the existing toast path, under the top chrome, off the speed / limit)

    /// The visible text of an SVG: every `<text>` element's content (tspans removed), joined by spaces.
    private func svgText(_ svg: String) -> String {
        var out: [String] = []
        var rest = svg[...]
        while let open = rest.range(of: "<text "), let close = rest.range(of: "</text>", range: open.upperBound ..< rest.endIndex) {
            let element = rest[open.upperBound ..< close.lowerBound]
            if let gt = element.firstIndex(of: ">") {
                let body = String(element[element.index(after: gt)...])
                    .replacingOccurrences(of: "<tspan[^>]*>", with: "", options: .regularExpression)
                    .replacingOccurrences(of: "</tspan>", with: "")
                out.append(body)
            }
            rest = rest[close.upperBound...]
        }
        return out.joined(separator: " ")
    }

    func testLandscapeFuelLowToastSpanish() {
        var m = DashFixtures.navigating()
        m.language = .es
        let text = DashStrings.fuelToast(.low, range: FuelFormat.range(70, units: .metric), .es)
        XCTAssertEqual(text, "Autonomía baja: ~70 km hasta la reserva")
        let svg = snapshot("land-fuel-low-es", frame(m) { ui in ui.showToast(text, now: 99, duration: 6) })
        XCTAssertTrue(svgText(svg).contains(text), "the whole toast text is drawn: \(svgText(svg))")
    }

    func testLandscapeFuelReserveToast() {
        let text = DashStrings.fuelToast(.reserve, range: FuelFormat.range(0, units: .metric), .en)
        let svg = snapshot("land-fuel-reserve", frame(DashFixtures.freeRide()) { ui in ui.showToast(text, now: 99, duration: 6) })
        XCTAssertTrue(svgText(svg).contains("On reserve: refuel soon"), "the whole toast text is drawn")
    }

    func testClc450FuelLowToastSpanish() {
        var m = DashFixtures.navigating(DashSize(width: 544, height: 512))
        m.language = .es
        let text = DashStrings.fuelToast(.low, range: FuelFormat.range(8, units: .metric), .es)
        let svg = snapshot("clc450-544-fuel-low-es", frame(m) { ui in ui.showToast(text, now: 99, duration: 6) })
        XCTAssertTrue(svgText(svg).contains(text), "the whole (longest) toast text is drawn: \(svgText(svg))")
    }

    func testHoldScreen() {
        // P0 (D17): what the app serves (no message of its own): «Map paused», no map and no stale numbers.
        let ui = DashUIController()
        ui.update(DashFixtures.navigating())
        let list = ui.displayList(forHoldScreen: nil, now: 100)
        XCTAssertTrue(list.hitRegions.isEmpty)
        let svg = snapshot("land-hold", list)
        XCTAssertTrue(svg.contains(">Map paused<"))
        XCTAssertTrue(svg.contains(">Voice keeps guiding<"))
        XCTAssertFalse(list.commands.contains { if case .tile = $0 { return true }; return false }, "no map")
        let texts = list.commands.compactMap { if case let .text(s, _, _) = $0 { return s }; return nil }
        XCTAssertFalse(texts.contains { $0.contains(where: \.isNumber) }, "no numbers: \(texts)")
    }

    // MARK: P0 (D01, D06): the confirm card, End in the menu, the night search surfaces

    /// From the map while navigating: HOME, the knob to «End route…» (scrolled clear of the speed gauge).
    private func focusMenuEnd(_ ui: DashUIController) {
        _ = ui.handle(.key(.home), now: 100)
        let order = ui.state.focusOrder
        let at = ui.state.focusedId.flatMap { order.firstIndex(of: $0) } ?? 0
        _ = ui.handle(.knob((order.firstIndex(of: DashFocusEngine.menuEndId) ?? at) - at), now: 100)
        XCTAssertEqual(ui.state.focusedId, DashFocusEngine.menuEndId)
    }

    func testLandscapeMenuEndFocused() {
        snapshot("land-menu-end", frame(DashFixtures.navigating()) { ui in self.focusMenuEnd(ui) })
    }

    func testLandscapeConfirmEnd() {
        let list = frame(DashFixtures.navigating()) { ui in
            self.focusMenuEnd(ui)
            XCTAssertEqual(ui.handle(.key(.enter), now: 100), [])
            XCTAssertEqual(ui.state.focusedId, DashFocusEngine.confirmKeepId)
        }
        assertHas(list, [DashFocusEngine.confirmKeepId, DashFocusEngine.confirmActId, "speed.chip", "nav.card"])
        let svg = snapshot("land-confirm-end", list)
        XCTAssertTrue(svg.contains(">End the route?<"))
        XCTAssertTrue(svg.contains(">Keep going<"))
    }

    func testPortraitConfirmEndSpanish() {
        var m = DashFixtures.navigating(DashFixtures.port)
        m.language = .es
        let svg = snapshot("port-confirm-end-es", frame(m) { ui in
            self.focusMenuEnd(ui)
            _ = ui.handle(.key(.enter), now: 100)
        })
        XCTAssertTrue(svg.contains(">¿Terminar la ruta?<"))
        XCTAssertTrue(svg.contains(">Seguir<"))
        XCTAssertTrue(svg.contains(">Terminar<"))
    }

    func testLandscapeConfirmChange() {
        var m = DashFixtures.navigating()
        m.nav.preview = DashFixtures.preview().nav.preview
        let list = frame(m) { ui in XCTAssertEqual(ui.handle(.key(.enter), now: 100), []) }
        let svg = snapshot("land-confirm-change", list)
        XCTAssertTrue(svg.contains(">Change route?<"))
    }

    func testLandscapeNightFreeRide() {
        var m = DashFixtures.freeRide()
        m.isNight = true
        let list = frame(m)
        // the dark search pill (D06): no white surface after dark
        XCTAssertFalse(list.commands.contains { if case let .fill(_, c, _) = $0 { return c == DashPalette.searchDay.pillFill }; return false })
        snapshot("land-night-free-ride", list)
    }

    func testLandscapeNightSearch() {
        var m = DashFixtures.withSearchResults(DashFixtures.freeRide())
        m.isNight = true
        let list = frame(m) { ui in _ = ui.handle(.key(.assistant), now: 100) }
        XCTAssertTrue(list.commands.contains { if case let .fill(_, c, _) = $0 { return c == DashPalette.searchNight.sheetBackground }; return false })
        XCTAssertFalse(list.commands.contains { if case let .fill(_, c, _) = $0 { return c == DashPalette.searchDay.sheetBackground }; return false })
        snapshot("land-night-search", list)
    }

    // MARK: Portrait 800×944

    func testPortraitFreeRide() { snapshot("port-free-ride", frame(DashFixtures.freeRide(DashFixtures.port))) }
    func testPortraitPreview() { snapshot("port-preview", frame(DashFixtures.preview(DashFixtures.port))) }
    func testPortraitNavigating() { snapshot("port-navigating", frame(DashFixtures.navigating(DashFixtures.port))) }
    func testPortraitOffRoute() { snapshot("port-off-route", frame(DashFixtures.navigating(DashFixtures.port, offRoute: true))) }
    func testPortraitMenu() {
        snapshot("port-menu", frame(DashFixtures.navigating(DashFixtures.port)) { ui in _ = ui.handle(.key(.home), now: 100) })
    }
    func testPortraitSearch() {
        snapshot("port-search", frame(DashFixtures.withSearchResults(DashFixtures.freeRide(DashFixtures.port))) { ui in
            _ = ui.handle(.key(.assistant), now: 100)
        })
    }
    func testPortraitArrive() { snapshot("port-arrive", frame(DashFixtures.arrival(DashFixtures.port))) }
    func testPortraitNight() {
        var m = DashFixtures.navigating(DashFixtures.port)
        m.isNight = true
        snapshot("port-night", frame(m))
    }
    func testPortraitFocusRing() {
        snapshot("port-focus-ring", frame(DashFixtures.preview(DashFixtures.port)) { ui in _ = ui.handle(.knob(1), now: 100) })
    }

    // MARK: Other canvases

    func testWide1280Navigating() { snapshot("wide-1280-navigating", frame(DashFixtures.navigating(DashFixtures.wide))) }
    func testWide1280Preview() { snapshot("wide-1280-preview", frame(DashFixtures.preview(DashFixtures.wide))) }
    func testNarrow720Navigating() {
        var m = DashFixtures.navigating(DashSize(width: 720, height: 704))
        m.margins = ScreenMargins(customised: false, top: 22)
        snapshot("nkadv-720-navigating", frame(m))
    }
    func testSpanishNavigating() {
        var m = DashFixtures.navigating()
        m.language = .es
        let svg = snapshot("land-navigating-es", frame(m))
        XCTAssertTrue(svg.contains(">TIEMPO<"))
        XCTAssertTrue(svg.contains(">RESTANTE<"))
        XCTAssertFalse(svg.contains(">Fin<"), "P0 (D01): no End on the map")
        XCTAssertFalse(svg.contains(">ALT<"), "P0 (D12): no ALT")
    }

    // MARK: Apple Music (iOS addition) — artwork is the exporter's placeholder (gradient + id)

    private let musicNow = DashFixtures.musicNow

    private func music(_ m: DashModel, _ song: DashNowPlaying = DashFixtures.song()) -> DashModel { DashFixtures.withMusic(m, song) }

    /// The Music sheet open (as after ★ on the tile: focus ring on ⏯ unless `handlebarFocus` is off).
    private func sheet(_ model: DashModel, then: (DashUIController) -> Void = { _ in }) -> DashDisplayList {
        frame(model, now: musicNow) { ui in
            _ = ui.perform(.openMusic, now: self.musicNow)
            then(ui)
        }
    }

    private func touchDash(_ m: DashModel) -> DashModel {
        var t = m
        t.handlebarFocus = false
        return t
    }

    func testLandscapeMusicTile() {
        let list = frame(music(DashFixtures.freeRide()), now: musicNow)
        assertHas(list, ["music.tile", "clock", "fab.menu"])
        let svg = snapshot("land-music-tile", list)
        XCTAssertEqual(svg.components(separatedBy: "<linearGradient").count - 1, 1, "the artwork placeholder")
        XCTAssertFalse(svg.contains(">Ruta del Sol (Remastered 2012)<"), "no text on the tile")
    }

    func testLandscapeMusicTileNavigating() {
        snapshot("land-music-tile-nav", frame(music(DashFixtures.navigating()), now: musicNow))
    }

    func testLandscapeMusicPaused() {
        // focus on the tile (one ◀ from the first item): ring around the dimmed cover + ❚❚ badge
        let list = frame(music(DashFixtures.navigating(), DashFixtures.song(.paused)), now: musicNow) { ui in
            _ = ui.handle(.knob(-1), now: self.musicNow)
        }
        snapshot("land-music-paused", list)
    }

    /// Fix F3: the ring on the tile has no fill and runs OUTSIDE the cover (the artwork stays clean).
    private func focusedTile(_ model: DashModel, _ state: DashNowPlaying.State) -> DashDisplayList {
        let list = frame(music(model, DashFixtures.song(state)), now: musicNow) { ui in
            _ = ui.handle(.knob(-1), now: self.musicNow)
            XCTAssertEqual(ui.state.focusedId, "music.tile")
        }
        let tile = try! XCTUnwrap(list.hitRegions.last { $0.id == "music.tile" }).rect
        // a wash = a fill in the ring's colours over at least half the cover (its own white glyphs are smaller)
        XCTAssertFalse(list.commands.contains {
            if case let .fill(p, c, _) = $0, c == DashPalette.focusStroke || c == DashPalette.focusEdge, let b = p.controlPointBounds {
                let w = min(b.maxX, tile.maxX) - max(b.minX, tile.minX), h = min(b.maxY, tile.maxY) - max(b.minY, tile.minY)
                return w > 0 && h > 0 && w * h >= 0.5 * tile.width * tile.height
            }
            return false
        }, "no wash over the cover")
        return list
    }

    func testLandscapeMusicTileFocus() {
        snapshot("land-music-tile-focus", focusedTile(DashFixtures.navigating(), .playing))
    }

    func testLandscapeMarginsMusicTileFocus() {
        // the tightest landscape case: 1 px from the safe area's right edge, 3 px under the Menu FAB,
        // the clock gives way
        var m = DashFixtures.navigating()
        m.margins = ScreenMargins(top: 22, bottom: 10, left: 12, right: 14)
        snapshot("land-margins-music-tile-focus", focusedTile(m, .playing))
    }

    func testPortraitMusicPausedFocus() {
        // portrait: the ring ends 3 px under the clock chip
        snapshot("port-music-paused-focus", focusedTile(DashFixtures.navigating(DashFixtures.port), .paused))
    }

    func testLandscapeMusicSheet() {
        let list = sheet(touchDash(music(DashFixtures.freeRide())))
        assertHas(list, ["music.sheet", "music.previous", "music.playPause", "music.next", "music.close"])
        let svg = snapshot("land-music-sheet", list)
        for s in ["Ruta del Sol (Remastered 2012)", "Los Pistones", "Ruta Sessions", "2:13", "-3:51"] {
            XCTAssertTrue(svg.contains(">\(s)<"), s)
        }
        XCTAssertFalse(svg.contains("OpenStreetMap"), "no map under the opaque sheet, so no map credit")
    }

    func testLandscapeMusicSheetNavigating() {
        let list = sheet(touchDash(music(DashFixtures.navigating())))
        assertHas(list, ["nav.card", "music.playPause"])
        let svg = snapshot("land-music-sheet-nav", list)
        XCTAssertTrue(svg.contains(">350 m<"))
    }

    func testLandscapeMusicSheetFocus() {
        snapshot("land-music-sheet-focus", sheet(music(DashFixtures.navigating())))
    }

    func testLandscapeMusicSheetSpanish() {
        var m = music(DashFixtures.navigating(), DashFixtures.song(title: ""))
        m.language = .es
        let svg = snapshot("land-music-sheet-es", sheet(m))
        XCTAssertTrue(svg.contains(">Canción desconocida<"))
    }

    func testLandscapeMusicSheetWithoutArtwork() {
        let svg = snapshot("land-music-sheet-noart", sheet(touchDash(music(DashFixtures.freeRide(), DashFixtures.song(artworkId: nil)))))
        XCTAssertFalse(svg.contains("<linearGradient"), "placeholder drawn by the scene only")
    }

    func testLandscapeMusicSheetRadio() {
        let radio = DashFixtures.song(title: "Radio Ruta 101.5", artist: "En directo", album: "", artworkId: "music.art.h0f3a9c1d22b7e406",
                                      duration: 0)
        let svg = snapshot("land-music-sheet-radio", sheet(touchDash(music(DashFixtures.navigating(), radio))))
        XCTAssertFalse(svg.contains(">-"), "no remaining time")
        XCTAssertFalse(svg.contains(">2:13<"))
    }

    func testLandscapeMusicMenu() {
        // "Music" right after the menu's default item, Recenter (P0, D01), focused
        let list = frame(music(DashFixtures.navigating()), now: musicNow) { ui in
            _ = ui.handle(.key(.home), now: self.musicNow)
            _ = ui.handle(.knob(1), now: self.musicNow)
            XCTAssertEqual(ui.state.focusedId, "menu.music")
        }
        assertHas(list, ["menu.music"])
        let svg = snapshot("land-music-menu", list)
        XCTAssertTrue(svg.contains(">Music<"))
    }

    func testPortraitMusicTileNavigating() {
        snapshot("port-music-tile-nav", frame(music(DashFixtures.navigating(DashFixtures.port)), now: musicNow))
    }

    func testPortraitMusicSheetNavigating() {
        snapshot("port-music-sheet-nav", sheet(touchDash(music(DashFixtures.navigating(DashFixtures.port)))))
    }

    func testWide1280MusicSheet() {
        snapshot("wide-1280-music-sheet", sheet(touchDash(music(DashFixtures.freeRide(DashFixtures.wide)))))
    }

    func testWide1280MusicTileNavigating() {
        snapshot("wide-1280-music-tile-nav", frame(music(DashFixtures.navigating(DashFixtures.wide)), now: musicNow))
    }

    func testNarrow720MusicSheetNavigating() {
        var m = music(DashFixtures.navigating(DashSize(width: 720, height: 704)))
        m.margins = ScreenMargins(customised: false, top: 22)
        snapshot("nkadv-720-music-sheet-nav", sheet(touchDash(m)))
    }

    func testClc450MusicSheet() {
        snapshot("clc450-544-music-sheet", sheet(touchDash(music(DashFixtures.freeRide(DashSize(width: 544, height: 512))))))
    }

    func testMorini1024MusicSheet() {
        snapshot("morini-1024-music-sheet", sheet(touchDash(music(DashFixtures.freeRide(DashSize(width: 1024, height: 464))))))
    }

    // MARK: The deck ⇄ dash ecosystem (DashEco)

    // MARK: A dash without buttons while the deck is up (docs/spec/deck.md «A dash without buttons»)

    func testDeckQuietMap() {
        var free = music(DashFixtures.freeRide())
        free.eco = DashEco(deckLinked: true)
        let quiet = frame(free, now: musicNow)
        XCTAssertFalse(quiet.hitRegions.contains { ["pill", "fab.menu", "music.tile"].contains($0.id) })
        assertHas(quiet, ["clock", "speed.chip"])
        snapshot("land-deck-quiet", quiet)
        var nav = music(DashFixtures.navigating())
        nav.eco = DashEco(deckLinked: true)
        snapshot("land-deck-quiet-nav", frame(nav, now: musicNow))
        // One handlebar press brings them back for 8 s, on the usual item (Recenter while navigating).
        let peek = frame(nav, now: musicNow) { ui in _ = ui.handle(.key(.right), now: self.musicNow) }
        assertHas(peek, ["fab.recenter", "fab.menu", "music.tile"])
        snapshot("land-deck-peek-nav", peek)
    }

    func testAStopOnTheWayIsAnAmberRing() {
        func amberRings(_ list: DashDisplayList) -> Int {
            list.commands.filter { if case let .fill(_, color, _) = $0 { color == DashEcoDraw.amber } else { false } }.count
        }
        var m = DashFixtures.navigating()
        XCTAssertEqual(amberRings(frame(m)), 0)
        let ahead = m.nav.route!.points[12]
        m.nav.stop = Place(name: "Café La Curva", lat: ahead.lat, lon: ahead.lon)
        let list = frame(m)
        XCTAssertEqual(amberRings(list), 1)
        snapshot("stop-on-the-way", list)
        // Previewed as a stop: the ring at the place, the pin at the destination kept; as the destination: no ring.
        var pv = DashFixtures.navigating()
        pv.nav.preview = RoutePreview(place: m.nav.stop!, routes: [m.nav.route!, m.nav.route!], selectedIndex: 0,
                                      stop: StopChoice(destination: DashFixtures.campina))
        XCTAssertEqual(amberRings(frame(pv)), 1)
        pv.nav.preview?.selectedIndex = 1
        XCTAssertEqual(amberRings(frame(pv)), 0)
    }

    func testSeveralStopsAreRingsTheNextOneLargest() {
        func rings(_ list: DashDisplayList) -> [Double] {
            list.commands.compactMap { cmd -> Double? in
                guard case let .fill(path, color, _) = cmd, color == DashEcoDraw.amber else { return nil }
                let xs = path.elements.compactMap { e -> Double? in
                    switch e {
                    case let .move(p), let .line(p): return p.x
                    case let .cubic(_, _, p), let .quad(_, p): return p.x
                    case .close: return nil
                    }
                }
                return ((xs.max() ?? 0) - (xs.min() ?? 0)).rounded()
            }
        }
        var m = DashFixtures.navigating()
        let pts = m.nav.route!.points
        m.nav.stops = [9, 14, 19].map { Place(name: "Parada \($0)", lat: pts[$0].lat, lon: pts[$0].lon) }
        let list = frame(m)
        let widths = rings(list)
        XCTAssertEqual(widths.count, 3)
        XCTAssertEqual(widths.last, widths.max(), "the next stop is drawn last, on top, and largest")
        XCTAssertEqual(Set(widths.dropLast()).count, 1, "the later ones share the small size")
        snapshot("stops-on-the-way", list)
        // The preview plans the whole order: the picked place large, the others small.
        var pv = DashFixtures.navigating()
        let near = [8, 12, 16].map { Place(name: "Parada \($0)", lat: pts[$0].lat, lon: pts[$0].lon) }
        pv.nav.stops = [near[0], near[2]]
        pv.nav.preview = RoutePreview(place: near[1], routes: [m.nav.route!, m.nav.route!], selectedIndex: 0,
                                      stop: StopChoice(destination: DashFixtures.campina, stops: near))
        let pw = rings(frame(pv))
        XCTAssertEqual(pw.count, 3)
        XCTAssertEqual(pw.filter { $0 == pw.max() }.count, 1, "only the picked place is large")
    }

    private func eco(_ e: DashEco, _ canvas: DashSize = DashFixtures.land) -> DashModel {
        var m = DashFixtures.navigating(canvas)
        m.language = .es
        m.eco = e
        return m
    }

    private static let ecoRain = DashEco.Rain(inM: 8_000, start: Date(timeIntervalSince1970: 1_793_003_600), durationMin: 40,
                                              intensity: .moderate, coldAfterC: 7, routePoints: 3 ... 9, cardSince: 90)

    func testEcoRainCard() {
        snapshot("eco-rain-card", frame(eco(DashEco(deckLinked: true, rain: Self.ecoRain)), now: 95))
        snapshot("eco-rain-card-1280", frame(eco(DashEco(deckLinked: true, rain: Self.ecoRain), DashSize(width: 1280, height: 480)),
                                             now: 95))
    }

    // MARK: What the road brings (DashRoadCard)

    /// The rider going up a road that turns back on itself twice: straight ahead, a hairpin to the left, one to the right.
    private static let bends: [GeoPoint] = {
        let o = DashFixtures.rider
        let k = 1 / GeoMath.metresPerDegree, kx = k / cos(o.lat * .pi / 180)
        let path: [(Double, Double)] = [(0, -120), (0, 0), (4, 60), (10, 120), (30, 170), (70, 200), (110, 225), (128, 262), (112, 300), (70, 312),
                                        (20, 306), (-30, 318), (-60, 352), (-66, 400), (-60, 520), (-50, 700)]
        return path.map { GeoPoint(lat: o.lat + $0.1 * k, lon: o.lon + $0.0 * kx) }
    }()

    private func roadModel(_ card: DashEco.Road.Card, inM: Double, _ canvas: DashSize = DashFixtures.land, language: DashLanguage = .es,
                           leavingAt: TimeInterval? = nil) -> DashModel {
        var m = eco(DashEco(deckLinked: true, road: DashEco.Road(card: card, inM: inM, at: 100, speedMps: 16, since: 95, leavingAt: leavingAt)), canvas)
        m.language = language
        m.look = .horizon
        m.isNight = true
        m.nav.puck = Self.bends[1]
        m.nav.puckBearingDeg = 0
        m.fix = DashFixtures.fix(Self.bends[1], kmh: 58, course: 0)
        m.compassHeadingDeg = 0
        m.nav.metrics = HudMetrics(time: "3 h 12", arrive: "15:07", left: "246 km", alt: "412", altUnit: "m", status: "")
        m.nav.route?.points = Self.bends.map { TrackPoint(lat: $0.lat, lon: $0.lon) }
        m.nav.progress?.nearestIndex = 1
        m.nav.cue = HudCue(dir: .right, distanceText: "4,2 km", text: "Vía al Páramo", distanceM: 4_200)
        return m
    }

    private static let bendShape: [DashPoint] = [(0, 0), (4, -60), (10, -120), (30, -170), (70, -200), (110, -225), (128, -262), (112, -300),
                                                 (70, -312), (20, -306), (-30, -318), (-60, -352)].map { DashPoint($0.0, $0.1) }

    func testRoadCards() {
        let curve = DashEco.Road.Card.curves(.init(count: 2, toTheRight: false, shape: Self.bendShape, announcedM: 400, routePoints: 3 ... 12))
        snapshot("road-curve", frame(roadModel(curve, inM: 350), now: 100))
        snapshot("road-curve-en-1280", frame(roadModel(curve, inM: 150, DashSize(width: 1280, height: 480), language: .en), now: 100))
        let up = (0 ... 36).map { i -> Double in let x = min(1, Double(i) / 29); return 1_900 + 640 * (0.8 * x + 0.2 * x * x) }
        let climb = DashEco.Road.Card.slope(.init(isClimb: true, heightM: 640, lengthM: 9_000, gradePct: 7.1, endTempC: 7, profile: up))
        snapshot("road-climb", frame(roadModel(climb, inM: 0), now: 100))
        let descent = DashEco.Road.Card.slope(.init(isClimb: false, heightM: 1_100, lengthM: 14_000, gradePct: 7.9, profile: up.map { 4_440 - $0 }))
        snapshot("road-descent", frame(roadModel(descent, inM: 0), now: 100))
        snapshot("road-descent-en", frame(roadModel(descent, inM: 0, language: .en), now: 95.9))
        let stop = DashEco.Road.Card.stop(.init(place: Self.bends[6], name: "Café La Curva", kind: .food,
                                                arriveAt: Date(timeIntervalSince1970: 1_793_003_600), stayMin: 30, nextM: 42_000, routeIndex: 6))
        var m = roadModel(stop, inM: 600)
        m.nav.stops = [Place(name: "Café La Curva", lat: Self.bends[6].lat, lon: Self.bends[6].lon)]
        snapshot("road-stop", frame(m, now: 100))
        snapshot("road-leaving", frame(roadModel(climb, inM: 0, leavingAt: 99.9), now: 100))
    }

    // MARK: The refuel flow on the dash (RefuelFlowText.dashCue)

    private static func fuelCue(_ stage: RefuelStage, since: TimeInterval = 99, now: TimeInterval = 100, turnInM: Double? = nil,
                                kmToReserve: Double? = 42) -> DashEco.Fuel? {
        RefuelFlowText.dashCue(stage, since: since, now: now, turnInM: turnInM, kmToReserve: kmToReserve, language: .es,
                               imperial: false)
    }

    private static let fuelTarget = RefuelTarget(place: Place(name: "Estación La Curva", lat: 0, lon: 0), inM: 3_200,
                                                 detourM: 200, onRoute: true, etaSec: 190)

    func testEcoFuelCues() {
        let t = Self.fuelTarget
        var last = t
        last.lastChance = true
        var far = t
        far.inM = 18_000
        let cases: [(String, DashEco.Fuel?)] = [
            ("eco-fuel-chip", Self.fuelCue(.suggested(far, more: 1))),
            ("eco-fuel-card", Self.fuelCue(.near(t, more: 1))),
            ("eco-fuel-stop", Self.fuelCue(.stop(far))),
            ("eco-fuel-arriving", Self.fuelCue(.arriving(RefuelTarget(place: t.place, inM: 120, onRoute: true)))),
            ("eco-fuel-ask", Self.fuelCue(.atStation(t.place))),
            ("eco-fuel-urgent", Self.fuelCue(.lastChance(last), kmToReserve: 9)),
            ("eco-fuel-toast", Self.fuelCue(.refueled(full: true, kmToReserve: 268), kmToReserve: 268)),
            ("eco-fuel-next", Self.fuelCue(.next(far, passed: "Estación Norte", more: 0))),
        ]
        for (name, cue) in cases {
            XCTAssertNotNil(cue, name)
            snapshot(name, frame(eco(DashEco(deckLinked: true, fuel: cue)), now: 100))
        }
        // Rain and fuel at once: the fuel cue takes the right lane, the rain chip sits left of it.
        let both = DashEco(deckLinked: true, rain: Self.ecoRain, fuel: Self.fuelCue(.suggested(far, more: 0)))
        snapshot("eco-fuel-rain", frame(eco(both), now: 110))
        // A turn within 300 m: the card shows as its chip.
        XCTAssertEqual(Self.fuelCue(.near(t, more: 0), turnInM: 200)?.look, .chip)
    }

    /// The station on the map: a pump marker where it is, or on the map's edge pointing to it when it is off screen.
    func testEcoFuelStationMarker() {
        let road = DashFixtures.road()
        var ahead = Self.fuelTarget
        ahead.place = Place(name: "Estación La Curva", lat: road[14].lat, lon: road[14].lon)
        var far = ahead
        far.place = Place(name: "Estación del Alto", lat: road[6].lat + 0.06, lon: road[6].lon + 0.03)
        far.inM = 9_000
        func count(_ cue: DashEco.Fuel?, preview: Bool = false) -> Int {
            var m = eco(DashEco(deckLinked: true, fuel: cue))
            if preview { m.nav.preview = DashFixtures.preview().nav.preview }
            return frame(m).commands.count
        }
        let cueAhead = Self.fuelCue(.suggested(ahead, more: 0)), cueFar = Self.fuelCue(.stop(far))
        XCTAssertEqual(cueAhead?.station, ahead.place.point)
        XCTAssertEqual(cueFar?.station, far.place.point)
        var none = cueAhead
        none?.station = nil
        let base = count(none)
        XCTAssertGreaterThan(count(cueAhead), base, "a marker on the map")
        XCTAssertGreaterThan(count(cueFar), count(cueAhead), "the edge marker adds its notch")
        var nowhere = cueAhead
        nowhere?.station = GeoPoint(lat: 0, lon: 0)
        XCTAssertEqual(count(nowhere), base, "no marker at 0,0")
        XCTAssertEqual(count(cueAhead, preview: true), count(none, preview: true), "no marker over a preview")
        snapshot("eco-fuel-marker", frame(eco(DashEco(deckLinked: true, fuel: cueAhead))))
        snapshot("eco-fuel-edge", frame(eco(DashEco(deckLinked: true, fuel: cueFar))))
    }

    func testEcoFuelEdgePlacement() {
        let area = DashRect(x: 0, y: 0, width: 800, height: 384)
        XCTAssertNil(DashEcoDraw.edgePlacement(target: DashPoint(x: 400, y: 200), area: area, inset: 26), "on screen")
        let (up, upAngle) = try! XCTUnwrap(DashEcoDraw.edgePlacement(target: DashPoint(x: 400, y: -900), area: area, inset: 26))
        XCTAssertEqual(up.x, 400, accuracy: 0.001)
        XCTAssertEqual(up.y, 26, accuracy: 0.001)
        XCTAssertEqual(upAngle, -.pi / 2, accuracy: 0.001)
        let (right, _) = try! XCTUnwrap(DashEcoDraw.edgePlacement(target: DashPoint(x: 5_000, y: 192), area: area, inset: 26))
        XCTAssertEqual(right.x, 774, accuracy: 0.001)
        XCTAssertEqual(right.y, 192, accuracy: 0.001)
        let (corner, _) = try! XCTUnwrap(DashEcoDraw.edgePlacement(target: DashPoint(x: 2_000, y: 2_000), area: area, inset: 26))
        XCTAssertEqual(corner.y, 358, accuracy: 0.001, "the bottom edge of the inset box comes first")
        XCTAssertEqual(corner.x, 400 + 1_600 * 166 / 1_808, accuracy: 0.001)
        XCTAssertNil(DashEcoDraw.edgePlacement(target: DashPoint(x: .nan, y: 5), area: area, inset: 26))
    }

    func testEcoRainChip() {
        snapshot("eco-rain-chip", frame(eco(DashEco(deckLinked: true, rain: Self.ecoRain)), now: 110))
    }

    func testEcoThreadSpark() {
        snapshot("eco-thread-spark", frame(eco(DashEco(deckLinked: true, pulseAt: 99.8)), now: 100))
    }

    func testEcoMotion() {
        // «Giro cerca» at the top of a beat (120 m: 0.6 s, the top at half of it), the sweep half way, the redraw half way.
        snapshot("eco-turn-near", frame(eco(DashEco(deckLinked: true, turnInM: 120)), now: 100.5))
        snapshot("eco-turn-sweep", frame(eco(DashEco(deckLinked: true, turnPassedAt: 99.8)), now: 100))
        snapshot("eco-redraw", frame(eco(DashEco(deckLinked: true, resumedAt: 99.8)), now: 100))
        var m = music(eco(DashEco(deckLinked: true, songCardAt: 99.5, songTint: 0x2FB5C9)))
        m.language = .es
        snapshot("eco-song-card-tint", frame(m, now: 100))
    }

    func testEcoSongCard() {
        var m = music(eco(DashEco(deckLinked: true, songCardAt: 99.5)))
        m.language = .es
        snapshot("eco-song-card", frame(m, now: 100))
    }

    func testEcoProfile() {
        // DashPerfil's story: on the climb, rain ahead, the coldest at the top, warm on the way down.
        let points = (0 ... 60).map { i -> DashEco.ProfilePoint in
            let x = Double(i) / 60
            let elevation = 2_620 + 520 * exp(-pow((x - 0.55) / 0.2, 2)) + 40 * sin(x * 19)
            let temp = x < 0.55 ? 14 - 7 * x / 0.55 : 7 + 19 * min(1, (x - 0.55) / 0.3)
            return DashEco.ProfilePoint(fraction: x, elevationM: elevation, tempC: temp, wet: (0.47 ... 0.55).contains(x))
        }
        func p(done: Double) -> DashEco.Profile {
            DashEco.Profile(altitudeM: 2_640, tempNowC: 14, coldC: 7, coldInMin: 36, points: points, doneFraction: done,
                            rain: 0.47 ... 0.55, cold: DashEco.Mark(fraction: 0.555, tempC: 7),
                            warm: DashEco.Mark(fraction: 0.83, tempC: 26), codeNow: 3)
        }
        // Shown since 99: the numbers have risen in by 100.
        let risen: (DashUIController) -> Void = { _ = $0.displayList(now: 99) }
        snapshot("eco-profile", frame(eco(DashEco(deckLinked: true, profile: p(done: 0.39))), setup: risen))
        snapshot("eco-profile-start", frame(eco(DashEco(deckLinked: true, profile: p(done: 0.02))), setup: risen))
        snapshot("eco-profile-rising", frame(eco(DashEco(deckLinked: true, profile: p(done: 0.39))), now: 99.2, setup: { _ = $0.displayList(now: 99) }))
        // The field photo's trip (build 11): no limit sign, the arrival in place of the cold, the refuel pick beside the
        // warmest point, the coldest point right at the flag. Nothing plays: the road takes the whole width.
        let hills = (0 ... 60).map { i -> DashEco.ProfilePoint in
            let x = Double(i) / 60
            let elevation = 1_350 + 420 * exp(-pow((x - 0.4) / 0.05, 2)) - 220 * exp(-pow((x - 0.66) / 0.14, 2)) + 520 * max(0, x - 0.78) / 0.22
            return DashEco.ProfilePoint(fraction: x, elevationM: elevation, tempC: x < 0.62 ? 19 + 16 * x / 0.62 : 35 - 16 * (x - 0.62) / 0.38,
                                        wet: (0.36 ... 0.39).contains(x))
        }
        var trip = DashEco.Profile(altitudeM: 1_353, tempNowC: 19, coldC: nil, coldInMin: nil, points: hills, doneFraction: 0.01, rain: 0.36 ... 0.39,
                                   cold: DashEco.Mark(fraction: 0.97, tempC: 19), warm: DashEco.Mark(fraction: 0.62, tempC: 35),
                                   fuel: DashEco.Mark(fraction: 0.645), arrival: Date(timeIntervalSince1970: 60 * (16 * 60 + 48)), codeNow: 0)
        for (name, pill) in [("eco-profile-trip", false), ("eco-profile-trip-music", true)] {
            var m = eco(DashEco(deckLinked: true, profile: trip))
            m.language = DashLanguage.en
            m.nav.speedLimit = nil
            m.mediaPill = pill
            snapshot(name, frame(m, setup: risen))
        }
        trip.coldC = 9; trip.coldInMin = 65
        snapshot("eco-profile-trip-cold", frame(eco(DashEco(deckLinked: true, profile: trip)), setup: risen))
        snapshot("eco-profile-1280", frame(eco(DashEco(deckLinked: true, profile: p(done: 0.39)), DashSize(width: 1280, height: 480)),
                                           setup: risen))
    }

    /// The Stadia Maps credit (navigation-dash.md §10.5) on the CFDL16 dash while navigating, and on the narrow canvas.
    func testStadiaCreditSnapshots() {
        var m = DashFixtures.navigating()
        m.mapAttribution = MapTileSource.stadiaCredit
        snapshot("credit-stadia-nav", frame(m))
        var narrow = DashFixtures.navigating(DashSize(width: 544, height: 512))
        narrow.mapAttribution = MapTileSource.stadiaCredit
        snapshot("credit-stadia-narrow", frame(narrow))
    }
}
