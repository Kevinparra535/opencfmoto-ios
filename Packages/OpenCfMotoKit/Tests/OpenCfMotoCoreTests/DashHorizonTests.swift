// SPDX-License-Identifier: AGPL-3.0-or-later
// Horizonte (DashHorizon.swift): the compact turn card far from the turn and the big one from 300 m (countdown
// bar, «luego …»), the trip line in the left third (the bike's warnings own the bottom centre), no speed gauge,
// the limit sign at the top right with its room kept, the amber route, portrait unchanged; and the cue's next
// maneuver from the route follower.
import XCTest
@testable import OpenCfMotoCore

final class DashHorizonTests: XCTestCase {
    private func horizon(_ distance: Double?, then: HudCue.Then? = nil, es: Bool = true,
                         canvas: DashSize = DashFixtures.land) -> DashModel {
        Self.horizonModel(distance, then: then, es: es, canvas: canvas)
    }

    static func horizonModel(_ distance: Double?, then: HudCue.Then? = nil, es: Bool = true,
                             canvas: DashSize = DashFixtures.land) -> DashModel {
        var m = DashFixtures.navigating(canvas)
        m.look = .horizon
        if es { m.language = .es }
        m.nav.cue = HudCue(dir: .right, distanceText: distance.map { $0 >= 1_000 ? "2,4 km" : "\(Int($0)) m" } ?? "GPS",
                           text: "Av. Calle 26", lanes: "↑ ↑ →", distanceM: distance, then: then)
        m.nav.metrics = HudMetrics(time: "2 h 03", arrive: "14:31", left: "103 km", alt: "412", altUnit: "m", status: "")
        return m
    }

    private func frame(_ model: DashModel, setup: (DashUIController) -> Void = { _ in }) -> DashDisplayList {
        let ui = DashUIController()
        ui.update(model)
        setup(ui)
        return ui.displayList(now: 100)
    }

    private func region(_ list: DashDisplayList, _ id: String) -> DashRect? { list.hitRegions.first { $0.id == id }?.rect }

    private func context(_ m: DashModel) -> DashLayoutContext {
        DashLayoutContext(model: m, measurer: ApproximateTextMeasurer())
    }

    func testFarFromTheTurnTheCardIsOneCompactRow() throws {
        let m = horizon(2_400)
        let l = DashSceneBuilder.horizonNavCard(m, context(m), cue: try XCTUnwrap(m.nav.cue), buttons: true)
        XCTAssertFalse(l.near)
        XCTAssertNil(l.countdownRect)
        XCTAssertNil(l.thenText)
        XCTAssertEqual(l.roadText, "Av. Calle 26")
        XCTAssertEqual(l.roadRect.minX, l.distanceRect.maxX + context(m).dp(12), accuracy: 0.01, "the road beside the distance")
        XCTAssertLessThan(abs(l.roadRect.midY - l.distanceRect.midY), l.distanceRect.height / 2, "one row")
        let classic = DashLayout.navCard(context(m), cue: try XCTUnwrap(m.nav.cue))
        XCTAssertLessThan(l.frame.height, classic.frame.height * 0.7, "compact")
        let list = frame(m)
        let svg = DashSVGExporter().svg(list)
        XCTAssertTrue(svg.contains(">2,4 km<"))
        XCTAssertFalse(svg.contains(">↑ ↑ →<"), "no lanes in the compact card")
    }

    func testCloseToTheTurnTheCardGrowsWithACountdownAndTheNextTurn() throws {
        let then = HudCue.Then(dir: .left, text: "Carrera 5", distanceText: "400 m")
        let m = horizon(180, then: then)
        let c = context(m)
        let l = DashSceneBuilder.horizonNavCard(m, c, cue: try XCTUnwrap(m.nav.cue), buttons: true)
        XCTAssertTrue(l.near)
        XCTAssertEqual(l.countdownFraction, 0.6, accuracy: 1e-9)
        XCTAssertEqual(l.thenLabel, "luego")
        XCTAssertEqual(l.thenText, "Carrera 5 · 400 m")
        XCTAssertEqual(l.thenDir, .left)
        XCTAssertEqual(l.distanceFont.size, c.font(DashLayout.horizonDistanceSp.near, .bold).size)
        let bar = try XCTUnwrap(l.countdownRect)
        XCTAssertTrue(bar.minX >= l.frame.minX && bar.maxX <= l.frame.maxX && bar.minY >= l.frame.minY && bar.maxY <= l.frame.maxY)
        XCTAssertGreaterThan(bar.minY, try XCTUnwrap(l.thenRect).maxY, "the bar under the rows")
        // At the turn the bar is empty; at 300 m it is full; past 300 m the card is compact again.
        XCTAssertEqual(DashLayout.horizonTurnCard(c, cue: HudCue(dir: .right, distanceText: "0 m", text: "x", distanceM: 0),
                                                  road: "x", maxRight: 600, language: .es).countdownFraction, 0)
        XCTAssertEqual(DashLayout.horizonTurnCard(c, cue: HudCue(dir: .right, distanceText: "300 m", text: "x", distanceM: 300),
                                                  road: "x", maxRight: 600, language: .es).countdownFraction, 1)
        XCTAssertFalse(DashLayout.horizonTurnCard(c, cue: HudCue(dir: .right, distanceText: "310 m", text: "x", distanceM: 310),
                                                  road: "x", maxRight: 600, language: .es).near)
        let svg = DashSVGExporter().svg(frame(m))
        XCTAssertTrue(svg.contains(">luego<"))
        XCTAssertTrue(svg.contains(">Carrera 5 · 400 m<"))
        XCTAssertTrue(svg.lowercased().contains("#ffb627"), "the amber arrow and bar")
        XCTAssertEqual(DashLayout.horizonTurnCard(c, cue: try XCTUnwrap(m.nav.cue), road: "x", maxRight: 600,
                                                  language: .en).thenLabel, "then")
    }

    func testTheTripLineStaysInTheLeftThirdAndTheBottomCentreIsFree() throws {
        for (name, canvas) in [("800", DashFixtures.land), ("1280", DashSize(width: 1280, height: 480)),
                               ("720", DashSize(width: 720, height: 360))] {
            let m = horizon(2_400, canvas: canvas)
            let list = frame(m)
            let trip = try XCTUnwrap(region(list, "metrics.card"), name)
            XCTAssertLessThanOrEqual(trip.maxX, canvas.width / 3 + 0.01, name)
            // The bike draws SIDE STAND and other warnings over the bottom centre: nothing of ours there.
            let zone = DashRect(x: canvas.width / 3, y: canvas.height - context(m).dp(64), width: canvas.width / 3,
                                height: context(m).dp(64))
            for r in list.hitRegions where r.id != "map" && r.rect.width > 0 {
                XCTAssertFalse(r.rect.intersects(zone), "\(name): \(r.id) in the bike's warning zone")
            }
        }
        let svg = DashSVGExporter().svg(frame(horizon(2_400)))
        XCTAssertTrue(svg.contains(">14:31<"))
        // 800 px: the left third (267 px) takes it on two lines; 1280 px on one.
        XCTAssertTrue(svg.contains("> llegada<"))
        XCTAssertTrue(svg.contains(">103 km · 2 h 03<"))
        let wide = DashSVGExporter().svg(frame(horizon(2_400, canvas: DashSize(width: 1280, height: 480))))
        XCTAssertTrue(wide.contains("> llegada · 103 km · 2 h 03<"))
        XCTAssertFalse(svg.contains(">TIEMPO<"), "no columns")
    }

    func testOffRouteTheStatusGoesAboveTheTripLine() throws {
        var m = horizon(2_400)
        m.nav.metrics.status = "Ruta · OFF 95 m"
        m.nav.metrics.statusWarning = true
        let l = DashSceneBuilder.metricsLayout(m, context(m))
        XCTAssertEqual(l.runs.first?.text, "Ruta · OFF 95 m")
        XCTAssertEqual(l.runs.first?.tone, .warning)
        XCTAssertLessThan(try XCTUnwrap(l.runs.first).rect.maxY, try XCTUnwrap(l.runs.last).rect.minY + 0.01)
    }

    func testNoSpeedGaugeAndTheLimitSignAtTheTopRightWithItsRoomKept() throws {
        let m = horizon(180, then: HudCue.Then(dir: .left, text: "Carrera 5 muy larga con nombre extenso", distanceText: "400 m"))
        let c = context(m)
        let list = frame(m)
        let svg = DashSVGExporter().svg(list)
        XCTAssertFalse(svg.contains(">km/h<"), "the bike shows the speed")
        XCTAssertTrue(svg.contains(">50<"))
        let sign = try XCTUnwrap(region(list, "speed.chip"))
        XCTAssertEqual(sign.minY, c.safe.minY + c.dp(DashDimens.edge), accuracy: 0.01)
        XCTAssertEqual(sign.maxX, c.safe.maxX - c.dp(DashDimens.fabLane), accuracy: 0.01, "left of the buttons")
        let card = try XCTUnwrap(region(list, "nav.card"))
        XCTAssertLessThanOrEqual(card.maxX, sign.minX - c.dp(DashDimens.limitGap) + 0.01)
        // Without a known limit the card keeps the same room (it never jumps).
        var noLimit = m
        noLimit.nav.speedLimit = nil
        XCTAssertEqual(region(frame(noLimit), "nav.card"), card)
        // With the deck up (no buttons) the sign moves to the right edge.
        let deck = DashLayout.horizonLimitSign(c, hasLimit: true, rightX: DashLayout.horizonRightX(c, buttons: false))
        XCTAssertEqual(deck.frame.maxX, c.safe.maxX - c.dp(DashDimens.edge), accuracy: 0.01)
    }

    func testTheRouteIsAmberAndPortraitStaysClassic() {
        let svg = DashSVGExporter().svg(frame(horizon(2_400))).lowercased()
        XCTAssertTrue(svg.contains("#ffb627"))
        var portrait = horizon(2_400, canvas: DashSize(width: 480, height: 800))
        XCTAssertFalse(portrait.horizon)
        portrait.look = .classic
        XCTAssertFalse(portrait.horizon)
        XCTAssertFalse(DashFixtures.navigating().horizon, "classic unless the app picks Horizonte")
    }

    // MARK: The next maneuver

    func testTheFollowerGivesTheManeuverAfterTheTurnCountedFromIt() throws {
        let pts = (0 ... 20).map { TrackPoint(lat: Double($0) * 0.001, lon: 0) }
        let steps = [RouteStep(maneuverType: "depart", maneuverLat: 0, maneuverLon: 0),
                     RouteStep(maneuverType: "turn", modifier: "right", roadName: "Calle 26", maneuverLat: 0.005, maneuverLon: 0),
                     RouteStep(maneuverType: "turn", modifier: "left", roadName: "Carrera 5", maneuverLat: 0.008, maneuverLon: 0),
                     RouteStep(maneuverType: "arrive", maneuverLat: 0.020, maneuverLon: 0)]
        let follower = RouteFollower(track: GpxTrack(name: "t", points: pts), steps: steps)
        let turn = try XCTUnwrap(follower.upcomingTurn(fromIndex: 2, riderAlongM: GeoMath.haversineM(0, 0, 0.002, 0)))
        XCTAssertEqual(turn.roadName, "Calle 26")
        let next = try XCTUnwrap(follower.turnAfter(turn))
        XCTAssertEqual(next.roadName, "Carrera 5")
        XCTAssertEqual(next.dir, .left)
        XCTAssertEqual(next.distanceFromRiderM, GeoMath.haversineM(0.005, 0, 0.008, 0), accuracy: 2)
        XCTAssertNil(follower.turnAfter(next), "the last maneuver before the arrival")
        XCTAssertNil(RouteFollower(track: GpxTrack(name: "t", points: pts)).turnAfter(turn), "a GPX track has no steps")
    }
}

extension DashSnapshotTests {
    func testHorizonSnapshots() {
        func list(_ m: DashModel) -> DashDisplayList {
            let ui = DashUIController()
            ui.update(m)
            return ui.displayList(now: 100)
        }
        snapshot("land-horizon-far", list(DashHorizonTests.horizonModel(2_400)))
        snapshot("land-horizon-near", list(DashHorizonTests.horizonModel(180, then: HudCue.Then(dir: .left, text: "Carrera 5",
                                                                                                  distanceText: "400 m"))))
        var off = DashHorizonTests.horizonModel(95)
        off.nav.metrics.status = "Ruta · OFF 95 m"
        off.nav.metrics.statusWarning = true
        snapshot("land-horizon-offroute", list(off))
        // The app's default: the map's buttons off (DashNoMapButtonsTests).
        var bare = DashHorizonTests.horizonModel(180, then: HudCue.Then(dir: .left, text: "Carrera 5", distanceText: "400 m"))
        bare.mapButtons = false
        snapshot("land-horizon-nobuttons", list(bare))
        var bareFree = DashFixtures.withMusic(DashFixtures.freeRide())
        bareFree.look = .horizon
        bareFree.mapButtons = false
        snapshot("land-horizon-nobuttons-free", list(bareFree))
    }
}
