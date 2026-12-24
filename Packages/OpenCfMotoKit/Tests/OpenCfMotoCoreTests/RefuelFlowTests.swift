// SPDX-License-Identifier: AGPL-3.0-or-later
// The refuel flow (RefuelFlow, RefuelFlowText): every stage of the design's cycle — calm, the decision, the stop, the
// refuel — on a straight 100 km route with stations beside it, the rider's answers, and what the dash draws.
import Foundation
import XCTest
@testable import OpenCfMotoCore

final class RefuelFlowTests: XCTestCase {
    private static let mPerDegLon = GeoMath.earthRadiusM * .pi / 180

    /// A straight route east along the equator, one vertex per km.
    private let route: RefuelRoute = {
        let pts = (0 ... 100).map { TrackPoint(lat: 0, lon: Double($0) * 1000 / RefuelFlowTests.mPerDegLon) }
        return RefuelRoute(Route(points: pts, distanceM: 100_000, durationSec: 100_000 / 20, label: "Fast"))
    }()

    private func station(_ name: String, km: Double, offM: Double = 100) -> Place {
        Place(name: name, lat: offM / GeoMath.metresPerDegree, lon: km * 1000 / Self.mPerDegLon, category: "fuel")
    }

    private func estimate(_ km: Double) -> FuelEstimate {
        FuelEstimate(state: km <= 0 ? .reserve : (km > RangeEstimator.lowThresholdKm ? .ok(kmToReserve: km) : .low(kmToReserve: km)),
                     kmPerL: 20, kmPerLSource: .seed, fullRangeToReserveKm: 300)
    }

    /// The world the model would see: the plan from the planner (the flow's declined stations left out, as
    /// RefuelPlanModel does), the rider on the route at `atKm`.
    private struct World {
        var stations: [Place] = []
        var kmToReserve: Double = 70
        var atKm: Double = 0
        var now: TimeInterval = 1000
        var speed: Double = 20
        var navStop: Place?
        var navigatingTo = true
        var searching = false
        var searchFailed = false
        var nearby: [Place]?
        /// The rider stands here instead of on the route.
        var at: (lat: Double, lon: Double)?
        var heading: Double? = 90
    }

    private func input(_ w: World, _ flow: RefuelFlow) -> RefuelFlowInput {
        let progress = w.atKm * 1000
        var plan = RefuelPlanner.need(estimate: estimate(w.kmToReserve), route: route, progressM: progress)
        if case let .needed(n) = plan {
            let places = w.stations.filter { !flow.excluded.contains(RefuelFlow.key($0)) }
            plan = w.searching ? .needed(n) : .needed(RefuelPlanner.plan(n, route: route, places: places))
        }
        let p = w.at ?? { let q = RefuelPlanner.point(route, at: progress); return (q.lat, q.lon) }()
        return RefuelFlowInput(now: w.now, estimate: estimate(w.kmToReserve), plan: plan, searching: w.searching,
                               searchFailed: w.searchFailed, retryInSec: w.searchFailed ? 48 : nil, navigatingTo: w.navigatingTo,
                               fix: RefuelFix(lat: p.0, lon: p.1, speedMps: w.speed, headingDeg: w.heading),
                               navStop: w.navStop, nearby: w.nearby, routeSpeedMps: 20)
    }

    private func cue(_ flow: RefuelFlow, _ w: World, turnInM: Double? = nil, language: DashLanguage = .es) -> DashEco.Fuel? {
        RefuelFlowText.dashCue(flow.stage, since: flow.stageSince, now: w.now, turnInM: turnInM, kmToReserve: w.kmToReserve,
                               language: language, imperial: false)
    }

    // MARK: Calm and the decision

    func testCalmWhenTheTankReachesTheDestination() {
        var flow = RefuelFlow()
        let w = World(kmToReserve: 180)
        XCTAssertTrue(flow.update(input(w, flow)).isEmpty)
        guard case let .calm(margin) = flow.stage else { return XCTFail("\(flow.stage)") }
        XCTAssertEqual(margin, 80, accuracy: 0.5)
        XCTAssertNil(cue(flow, w), "01 is silent on the dash")
    }

    func testIdleWithoutATrustedNumber() {
        var flow = RefuelFlow()
        var i = input(World(), flow)
        i.estimate = FuelEstimate(state: .checkRefuel(kmSinceAnchor: 400))
        _ = flow.update(i)
        XCTAssertEqual(flow.stage, .idle)
        i.estimate = nil
        _ = flow.update(i)
        XCTAssertEqual(flow.stage, .idle)
    }

    func testPlannedBeforeTheWindowThenSuggestedThenNear() {
        var flow = RefuelFlow()
        // Reserve at km 90 → window km 30…90; the station at km 52.
        var w = World(stations: [station("Estación Norte", km: 52)], kmToReserve: 90, atKm: 0)
        _ = flow.update(input(w, flow))
        guard case let .planned(t, more) = flow.stage else { return XCTFail("\(flow.stage)") }
        XCTAssertEqual(t.place.name, "Estación Norte")
        XCTAssertEqual(more, 0)
        XCTAssertEqual(t.inM, 52_100, accuracy: 5, "along the route plus the way in")
        XCTAssertEqual(t.etaSec ?? 0, 52_100 / 20, accuracy: 1)
        XCTAssertNil(cue(flow, w), "02 is silent on the dash")

        // In the window, 20 km to go.
        w.atKm = 32; w.kmToReserve = 58
        XCTAssertTrue(flow.update(input(w, flow)).isEmpty)
        guard case .suggested = flow.stage else { return XCTFail("\(flow.stage)") }
        let chip = cue(flow, w)
        XCTAssertEqual(chip?.look, .chip)
        XCTAssertEqual(chip?.tone, .suggest)
        XCTAssertEqual(chip?.filled, false)
        XCTAssertEqual(chip?.title, "Estación Norte")
        XCTAssertEqual(chip?.distance, "20 km")

        // 4 km to go: the card, one voice line and the deck's jump — once.
        w.atKm = 48; w.kmToReserve = 42; w.now += 600
        let fx = flow.update(input(w, flow))
        guard case let .near(near, _) = flow.stage else { return XCTFail("\(flow.stage)") }
        XCTAssertEqual(fx, [.speak(.near(name: "Estación Norte", inM: near.inM)), .showFuelTab])
        XCTAssertEqual(flow.stageSince, w.now)
        let card = cue(flow, w)
        XCTAssertEqual(card?.look, .card)
        XCTAssertEqual(card?.kicker, "CARGA SUGERIDA")
        XCTAssertEqual(card?.meta, "sobre la ruta · desvío 200 m")
        XCTAssertEqual(card?.distance, "4,1 km")
        w.atKm = 48.5; w.now += 1
        XCTAssertTrue(flow.update(input(w, flow)).isEmpty, "the voice line and the jump come once per station")
        // 05: a turn within 300 m folds the card into its chip; it folds by itself after 15 s.
        XCTAssertEqual(cue(flow, w, turnInM: 180)?.look, .chip)
        w.now += 16
        _ = flow.update(input(w, flow))
        XCTAssertEqual(cue(flow, w)?.look, .chip)
    }

    func testNotNowOffersTheNextStationAndPassingOneSaysSo() {
        var flow = RefuelFlow()
        // Reserve beyond the end → window km 40…100; three stations in it.
        let three = [station("Estación Norte", km: 50), station("Estación La Curva", km: 65), station("Estación del Alto", km: 85)]
        var w = World(stations: three, kmToReserve: 80, atKm: 42)
        _ = flow.update(input(w, flow))
        XCTAssertEqual(flow.stage.offer?.place.name, "Estación Norte")
        XCTAssertTrue(flow.stage.canDecline)
        _ = flow.handle(.notNow, input: input(w, flow))
        guard case let .next(t, passed, _) = flow.stage else { return XCTFail("\(flow.stage)") }
        XCTAssertEqual(t.place.name, "Estación La Curva")
        XCTAssertNil(passed, "declined, not passed")
        XCTAssertTrue(flow.excluded.contains(RefuelFlow.key(station("Estación Norte", km: 50))))
        XCTAssertEqual(cue(flow, w)?.prefix, "Siguiente")

        // Passing the pick without an answer: the next one says which one was passed.
        var flow2 = RefuelFlow()
        w = World(stations: three, kmToReserve: 80, atKm: 42)
        _ = flow2.update(input(w, flow2))
        w.atKm = 51; w.kmToReserve = 71
        _ = flow2.update(input(w, flow2))
        guard case let .next(t2, passed2, _) = flow2.stage else { return XCTFail("\(flow2.stage)") }
        XCTAssertEqual(t2.place.name, "Estación La Curva")
        XCTAssertEqual(passed2, "Estación Norte")
        // Declining Estación La Curva leaves Estación del Alto, the last one: urgent now (10 → 11).
        _ = flow2.handle(.notNow, input: input(w, flow2))
        guard case let .lastChance(last) = flow2.stage else { return XCTFail("\(flow2.stage)") }
        XCTAssertEqual(last.place.name, "Estación del Alto")
    }

    func testALoneStationFarFromTheReserveIsAnOrdinarySuggestion() {
        var flow = RefuelFlow()
        let w = World(stations: [station("Estación Norte", km: 70)], kmToReserve: 70, atKm: 45)
        _ = flow.update(input(w, flow))
        guard case let .suggested(t, _) = flow.stage else { return XCTFail("\(flow.stage)") }
        XCTAssertTrue(t.lastChance)
        XCTAssertFalse(flow.stage.isUrgent)
    }

    func testTheLastChanceIsUrgentAndCannotBeDeclined() {
        var flow = RefuelFlow()
        var w = World(stations: [station("Estación La Curva", km: 20, offM: 200)], kmToReserve: 25, atKm: 12)
        let fx = flow.update(input(w, flow))
        guard case let .lastChance(t) = flow.stage else { return XCTFail("\(flow.stage)") }
        XCTAssertTrue(t.lastChance)
        XCTAssertTrue(flow.stage.isUrgent)
        XCTAssertFalse(flow.stage.canDecline)
        XCTAssertEqual(fx, [.showFuelTab], "8 km away: the tab lights, no voice yet")
        XCTAssertEqual(cue(flow, w)?.look, .chip, "beyond 5 km the urgent chip")
        XCTAssertEqual(cue(flow, w)?.tone, .urgent)
        _ = flow.handle(.notNow, input: input(w, flow))
        XCTAssertTrue(flow.excluded.isEmpty, "no «Ahora no» at the last chance")
        w.atKm = 16; w.kmToReserve = 21
        guard case let .speak(.lastChance(name, inM))? = flow.update(input(w, flow)).first else { return XCTFail("the 5 km line") }
        XCTAssertEqual(name, "Estación La Curva")
        XCTAssertEqual(inM, 4_200, accuracy: 1)
        XCTAssertEqual(cue(flow, w)?.look, .card)
        XCTAssertEqual(cue(flow, w)?.kicker, "ÚLTIMA ANTES DE LA RESERVA")
        w.atKm = 18.5; w.kmToReserve = 18.5
        if case let .speak(.lastChance(_, m))? = flow.update(input(w, flow)).first {
            XCTAssertEqual(m, 1_700, accuracy: 1, "once more at 2 km")
        } else { XCTFail("the 2 km repeat") }
        w.atKm = 18.7
        XCTAssertTrue(flow.update(input(w, flow)).isEmpty)
    }

    func testNoStationOnTheRouteLooksAroundTheRider() {
        var flow = RefuelFlow()
        var w = World(stations: [], kmToReserve: 30, atKm: 10)
        XCTAssertEqual(flow.update(input(w, flow)), [.searchNearby])
        XCTAssertEqual(flow.stage, .noStation(nil))
        XCTAssertEqual(cue(flow, w)?.title, "Buscando la más cercana…")
        w.nearby = [station("Lejana", km: 15, offM: 3000), station("Cercana", km: 11, offM: 1500)]
        let fx = flow.update(input(w, flow))
        guard case let .noStation(t?) = flow.stage else { return XCTFail("\(flow.stage)") }
        XCTAssertEqual(t.place.name, "Cercana")
        XCTAssertFalse(t.onRoute)
        XCTAssertEqual(fx.first, .speak(.noStation(name: "Cercana", inM: t.inM)))
        XCTAssertEqual(cue(flow, w)?.meta, "la más cercana · fuera de ruta")
        // «Ir a la más cercana» adds it as the stop.
        XCTAssertEqual(flow.handle(.go, input: input(w, flow)).first, .addStop(t.place))
    }

    func testSearchingAndOffline() {
        var flow = RefuelFlow()
        var w = World(stations: [station("Estación Norte", km: 40)], kmToReserve: 60, atKm: 5, searching: true)
        _ = flow.update(input(w, flow))
        XCTAssertEqual(flow.stage, .searching)
        w.searching = false; w.searchFailed = true; w.stations = []
        _ = flow.update(input(w, flow))
        XCTAssertEqual(flow.stage, .offline(retryInSec: 48))
        XCTAssertNil(cue(flow, w), "far from the reserve the dash stays quiet")
        w.kmToReserve = 25
        _ = flow.update(input(w, flow))
        XCTAssertEqual(cue(flow, w)?.title, "Sin datos de gasolineras")
        XCTAssertEqual(cue(flow, w)?.tone, .muted)
        XCTAssertEqual(flow.handle(.retry, input: input(w, flow)).first, .retrySearch)
    }

    // MARK: The stop

    func testAcceptArriveStopAtTheStationAndRefuel() {
        var flow = RefuelFlow()
        let terpel = station("Estación Norte", km: 50, offM: 30)
        var w = World(stations: [terpel], kmToReserve: 60, atKm: 47)
        _ = flow.update(input(w, flow))
        XCTAssertEqual(flow.handle(.go, input: input(w, flow)).first, .addStop(terpel))
        w.navStop = terpel
        _ = flow.update(input(w, flow))
        guard case let .stop(t) = flow.stage else { return XCTFail("\(flow.stage)") }
        XCTAssertEqual(t.place, terpel)
        let chip = cue(flow, w)
        XCTAssertEqual(chip?.filled, true)
        XCTAssertEqual(chip?.prefix, "Parada")
        XCTAssertEqual(chip?.tone, .stop)

        // 120 m: arriving.
        w.atKm = 49.9; w.kmToReserve = 57
        _ = flow.update(input(w, flow))
        guard case .arriving = flow.stage else { return XCTFail("\(flow.stage)") }
        XCTAssertEqual(cue(flow, w)?.kicker, "LLEGANDO")

        // At the pump: the navigation drops the reached stop; stopped 20 s → «¿Tanqueaste?».
        w.at = (terpel.lat, terpel.lon); w.navStop = nil; w.speed = 0
        _ = flow.update(input(w, flow))
        guard case .arriving = flow.stage else { return XCTFail("reached, not stopped long enough: \(flow.stage)") }
        w.now += 21
        _ = flow.update(input(w, flow))
        XCTAssertEqual(flow.stage, .atStation(terpel))
        XCTAssertEqual(cue(flow, w)?.title, "¿Tanqueaste?")

        let fx = flow.handle(.refueled(nil), input: input(w, flow))
        XCTAssertEqual(fx.first, .logRefuel(nil), "the stop was already dropped by the navigation: no removeStop")
        guard case .refueled(full: true, _) = flow.stage else { return XCTFail("\(flow.stage)") }
        XCTAssertEqual(cue(flow, w)?.look, .toast)
        XCTAssertEqual(cue(flow, w)?.tone, .ok)
        XCTAssertEqual(cue(flow, w)?.title, "Tanque lleno")
        XCTAssertEqual(cue(flow, w)?.meta, "~50 km hasta la reserva")
        w.now += 7; w.kmToReserve = 300
        _ = flow.update(input(w, flow))
        guard case .calm = flow.stage else { return XCTFail("back to calm: \(flow.stage)") }
    }

    func testRefuelBeforeArrivingDropsTheStop() {
        var flow = RefuelFlow()
        let terpel = station("Estación Norte", km: 50)
        var w = World(stations: [terpel], kmToReserve: 60, atKm: 40)
        _ = flow.update(input(w, flow))
        _ = flow.handle(.go, input: input(w, flow))
        w.navStop = terpel
        _ = flow.update(input(w, flow))
        XCTAssertEqual(flow.handle(.refueled(.threeQuarters), input: input(w, flow)).prefix(2), [.removeStop, .logRefuel(.threeQuarters)])
        guard case .refueled(full: false, _) = flow.stage else { return XCTFail("\(flow.stage)") }
        XCTAssertEqual(cue(flow, w)?.title, "Carga registrada")
    }

    func testRemoveStopSuggestsAgain() {
        var flow = RefuelFlow()
        let terpel = station("Estación Norte", km: 50)
        var w = World(stations: [terpel], kmToReserve: 60, atKm: 40)
        _ = flow.update(input(w, flow))
        _ = flow.handle(.go, input: input(w, flow))
        w.navStop = terpel
        _ = flow.update(input(w, flow))
        XCTAssertEqual(flow.handle(.removeStop, input: input(w, flow)).first, .removeStop)
        w.navStop = nil
        _ = flow.update(input(w, flow))
        XCTAssertEqual(flow.stage.offer?.place, terpel, "06 → 03: suggested again, not declined")
        XCTAssertTrue(flow.excluded.isEmpty)
    }

    func testAStopRemovedOnTheDashFarAwayIsNotDeclined() {
        var flow = RefuelFlow()
        let terpel = station("Estación Norte", km: 50)
        var w = World(stations: [terpel], kmToReserve: 60, atKm: 40)
        _ = flow.update(input(w, flow))
        _ = flow.handle(.go, input: input(w, flow))
        w.navStop = terpel
        _ = flow.update(input(w, flow))
        w.navStop = nil
        _ = flow.update(input(w, flow))
        XCTAssertNil(flow.stage.accepted)
        XCTAssertTrue(flow.excluded.isEmpty)
    }

    func testPassingTheAcceptedStationOffersTheNext() {
        var flow = RefuelFlow()
        let terpel = station("Estación Norte", km: 50, offM: 20), texaco = station("Estación La Curva", km: 70)
        var w = World(stations: [terpel, texaco, station("Estación del Alto", km: 85)], kmToReserve: 75, atKm: 46)
        _ = flow.update(input(w, flow))
        _ = flow.handle(.go, input: input(w, flow))
        w.navStop = terpel
        _ = flow.update(input(w, flow))
        // Rides past within 60 m and away without stopping.
        w.atKm = 50; w.kmToReserve = 71
        _ = flow.update(input(w, flow))
        guard case .arriving = flow.stage else { return XCTFail("\(flow.stage)") }
        w.atKm = 50.5; w.kmToReserve = 70.5; w.navStop = nil
        _ = flow.update(input(w, flow))
        guard case let .next(t, passed, _) = flow.stage else { return XCTFail("07 → 10: \(flow.stage)") }
        XCTAssertEqual(t.place, texaco)
        XCTAssertEqual(passed, "Estación Norte")
    }

    func testLeavingWithoutAnsweringAsksOnce() {
        var flow = RefuelFlow()
        let terpel = station("Estación Norte", km: 50, offM: 20), texaco = station("Estación La Curva", km: 70)
        var w = World(stations: [terpel, texaco, station("Estación del Alto", km: 85)], kmToReserve: 75, atKm: 46)
        _ = flow.update(input(w, flow))
        _ = flow.handle(.go, input: input(w, flow))
        w.navStop = terpel
        _ = flow.update(input(w, flow))
        w.at = (terpel.lat, terpel.lon); w.speed = 0; w.navStop = nil
        _ = flow.update(input(w, flow))
        w.now += 25
        _ = flow.update(input(w, flow))
        XCTAssertEqual(flow.stage, .atStation(terpel))
        // «Todavía no»: no question again at this pump…
        _ = flow.handle(.notYet, input: input(w, flow))
        w.now += 60
        _ = flow.update(input(w, flow))
        guard case .arriving = flow.stage else { return XCTFail("\(flow.stage)") }
        // …and leaving asks once.
        w.at = nil; w.atKm = 51; w.kmToReserve = 70; w.speed = 20; w.now += 60
        _ = flow.update(input(w, flow))
        guard case let .askAfter(p, next) = flow.stage else { return XCTFail("\(flow.stage)") }
        XCTAssertEqual(p, terpel)
        XCTAssertEqual(next?.place, texaco)
        XCTAssertEqual(cue(flow, w)?.prefix, "Siguiente", "the dash shows the next station meanwhile")
        _ = flow.handle(.didNotRefuel, input: input(w, flow))
        guard case .next = flow.stage else { return XCTFail("\(flow.stage)") }
    }

    func testAskingAfterLeavingExpires() {
        var flow = RefuelFlow()
        let terpel = station("Estación Norte", km: 50, offM: 20)
        var w = World(stations: [terpel], kmToReserve: 75, atKm: 46)
        _ = flow.update(input(w, flow))
        _ = flow.handle(.go, input: input(w, flow))
        w.at = (terpel.lat, terpel.lon); w.speed = 0
        _ = flow.update(input(w, flow))
        w.now += 25
        _ = flow.update(input(w, flow))
        w.at = nil; w.atKm = 52; w.speed = 20
        _ = flow.update(input(w, flow))
        guard case .askAfter = flow.stage else { return XCTFail("\(flow.stage)") }
        w.now += 16 * 60
        _ = flow.update(input(w, flow))
        if case .askAfter = flow.stage { XCTFail("asked for 15 minutes at most") }
    }

    // MARK: Free ride

    func testFreeRideOffersTheStationsAheadFirst() {
        var flow = RefuelFlow()
        let ahead = station("Adelante", km: 4, offM: 300), behind = station("Atrás", km: -3, offM: 0)
        var w = World(kmToReserve: 30, atKm: 0, navigatingTo: false)
        XCTAssertEqual(flow.update(input(w, flow)), [.searchNearby])
        XCTAssertEqual(flow.stage, .freeRide([]))
        w.nearby = [behind, ahead]
        let fx = flow.update(input(w, flow))
        guard case let .freeRide(list) = flow.stage else { return XCTFail("\(flow.stage)") }
        XCTAssertEqual(list.map(\.place.name), ["Adelante", "Atrás"], "behind counts double")
        XCTAssertTrue(list[0].ahead)
        XCTAssertFalse(list[1].ahead)
        XCTAssertEqual(fx.first, .speak(.freeRide(name: "Adelante", inM: list[0].inM)))
        XCTAssertEqual(cue(flow, w)?.kicker, "MÁS CERCANA ADELANTE")
        XCTAssertEqual(flow.handle(.goOption(1), input: input(w, flow)).first, .navigate(behind), "free ride: the destination")
        // Plenty of fuel: nothing.
        var calm = RefuelFlow()
        w.kmToReserve = 120
        XCTAssertTrue(calm.update(input(w, calm)).isEmpty)
        XCTAssertEqual(calm.stage, .idle)
    }

    // MARK: Texts

    func testVoiceLines() {
        XCTAssertEqual(RefuelFlowText.voice(.near(name: "Estación Norte", inM: 3_200), language: .es, imperial: false),
                       "Gasolinera en 3 kilómetros: Estación Norte. Toca Ir a cargar si quieres parar.")
        XCTAssertEqual(RefuelFlowText.voice(.near(name: " ", inM: 800), language: .en, imperial: false),
                       "Fuel station in 800 meters, on the route. Tap Go to refuel to stop there.")
        XCTAssertEqual(RefuelFlowText.voice(.lastChance(name: "Estación La Curva", inM: 2_000), language: .es, imperial: false),
                       "Última gasolinera antes de la reserva, en 2 kilómetros: Estación La Curva.")
        XCTAssertEqual(RefuelFlowText.voice(.noStation(name: nil, inM: nil), language: .es, imperial: false),
                       "No hay gasolineras en la ruta antes de la reserva.")
        XCTAssertEqual(RefuelFlowText.voice(.freeRide(name: "Estación del Alto", inM: 1_000), language: .en, imperial: true),
                       "Low range. Nearest fuel station in 0.5 miles: Estación del Alto.")
        XCTAssertEqual(RefuelFlowText.voiceDistance(1_000, imperial: false, language: .es), "1 kilómetro")
        XCTAssertEqual(RefuelFlowText.shortDistance(1_800, imperial: false, language: .es), "1,8 km")
        XCTAssertEqual(RefuelFlowText.rangeLine(357, .en, imperial: false), "~350 km to reserve")
        for w in RefuelFlowText.Word.allCases {
            XCTAssertFalse(RefuelFlowText.text(w, .es).isEmpty)
            XCTAssertFalse(RefuelFlowText.text(w, .en).isEmpty)
        }
    }

    func testStageCodesFollowTheDesign() {
        let t = RefuelTarget(place: station("A", km: 1), inM: 1, onRoute: true)
        let codes: [RefuelStage] = [.calm(marginKm: 1), .searching, .planned(t, more: 0), .suggested(t, more: 0), .near(t, more: 0),
                                    .stop(t), .arriving(t), .atStation(t.place), .refueled(full: true, kmToReserve: nil),
                                    .next(t, passed: nil, more: 0), .lastChance(t), .noStation(nil), .offline(retryInSec: nil),
                                    .freeRide([]), .askAfter(t.place, next: nil)]
        XCTAssertEqual(codes.map(\.code), ["01", "B", "02", "03", "04", "06", "07", "08", "09", "10", "11", "12", "13", "14", "S"])
    }

    /// The dash marks the station the cue is about; none at the pump, after it, or when nothing is offered.
    func testTheCueCarriesTheStationForTheMap() {
        let p = Place(name: "Estación Norte", lat: 4.6, lon: -74.1)
        let t = RefuelTarget(place: p, inM: 3_000, onRoute: true)
        let marked: [RefuelStage] = [.suggested(t, more: 0), .near(t, more: 0), .lastChance(t), .stop(t), .arriving(t),
                                     .noStation(t), .askAfter(Place(name: "Estación del Alto", lat: 4.5, lon: -74.1), next: t), .freeRide([t])]
        for stage in marked {
            XCTAssertEqual(RefuelFlowText.markerPlace(stage), p, "\(stage)")
        }
        let unmarked: [RefuelStage] = [.idle, .calm(marginKm: 80), .atStation(p), .refueled(full: true, kmToReserve: 200), .noStation(nil)]
        for stage in unmarked {
            XCTAssertNil(RefuelFlowText.markerPlace(stage), "\(stage)")
        }
        let cue = RefuelFlowText.dashCue(.stop(t), since: 0, now: 1, turnInM: nil, kmToReserve: 40, language: .es, imperial: false)
        XCTAssertEqual(cue?.station, p.point)
        let ask = RefuelFlowText.dashCue(.atStation(p), since: 0, now: 1, turnInM: nil, kmToReserve: 40, language: .es,
                                         imperial: false)
        XCTAssertNil(ask?.station)
    }
}
