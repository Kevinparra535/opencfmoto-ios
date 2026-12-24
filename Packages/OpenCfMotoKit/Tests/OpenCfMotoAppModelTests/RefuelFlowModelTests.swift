// SPDX-License-Identifier: AGPL-3.0-or-later
// The refuel flow on the phone (RefuelFlowModel): one-tap answers logged while moving, the free ride's nearest
// stations (one search, the voice line when clear, the deck's jump), «Ir» to one of them, the dash cue, the stations
// declined handed to the plan, and the voice line waiting for a turn cue.
import Foundation
import XCTest
@testable import OpenCfMotoAppModel
@testable import OpenCfMotoCore

@MainActor
final class RefuelFlowModelTests: XCTestCase {
    private func station(_ name: String, north: Double, east: Double = 0) -> Place {
        Place(name: name, lat: FuelFix.baseLat + north / FuelFix.mPerDegLat,
              lon: FuelFix.baseLon + east / (FuelFix.mPerDegLat * cos(FuelFix.baseLat * .pi / 180)), category: "fuel")
    }

    /// Riding north at 20 m/s past the base, on the reserve, with our UI on the dash.
    private func ridingOnReserve(_ env: FuelTestEnv) -> RefuelFlowModel {
        env.setUp450MT()
        XCTAssertEqual(env.fuel.logLevel(.reserve, for: env.bike.id).isLogged, true)
        env.fuel.lastFixProvider = { [weak ride = env.ride] in ride?.lastFix }
        env.emit([FuelFix.at(env.nowMs + 1000, north: 0, speed: 20)])
        let flow = env.model.refuelFlow
        flow.isRiding = { true }
        return flow
    }

    func testOneTapAnswersAreLoggedWhileMovingTypedOnesAreNot() async {
        let env = FuelTestEnv()
        env.setUp450MT()
        env.fuel.lastFixProvider = { [weak ride = env.ride] in ride?.lastFix }
        env.emit([FuelFix.at(env.nowMs + 1000, north: 0, speed: 20)])
        XCTAssertFalse(env.fuel.canLogNow)
        let id = env.bike.id
        XCTAssertEqual(env.fuel.logTap(RefuelInput(kind: .full, litres: 12), for: id), .refusedWhileMoving)
        XCTAssertTrue(env.fuel.logTap(RefuelInput(kind: .partial, levelAfter: .threeQuarters), for: id).isLogged)
        XCTAssertTrue(env.fuel.logTap(RefuelInput(kind: .level, levelAfter: .half), for: id).isLogged)
        XCTAssertEqual(env.fuel.logRefuel(RefuelInput(kind: .full), for: id), .refusedWhileMoving, "only logTap skips the lock")
    }

    func testFreeRideOffersTheNearestStationsAheadAndGoesThere() async {
        let env = FuelTestEnv()
        let flow = ridingOnReserve(env)
        var spoken: [String] = []
        var searches = 0
        var jumps = 0
        flow.speak = { spoken.append($0) }
        flow.onShowFuelTab = { jumps += 1 }
        let ahead = station("Estación Norte", north: 2_000), behind = station("Estación Sur", north: -2_500)
        flow.nearbySearch = { searches += 1; return [behind, ahead] }
        flow.update()
        XCTAssertEqual(flow.stage, .freeRide([]), "searching around the rider")
        let found = await eventually { if case let .freeRide(l) = flow.stage { return !l.isEmpty } else { return false } }
        XCTAssertTrue(found)
        guard case let .freeRide(list) = flow.stage else { return XCTFail("\(flow.stage)") }
        XCTAssertEqual(list.map(\.place.name), ["Estación Norte", "Estación Sur"])
        XCTAssertEqual(searches, 1)
        XCTAssertEqual(spoken.count, 1)
        XCTAssertTrue(spoken[0].contains("Estación Norte"))
        XCTAssertEqual(jumps, 1)
        XCTAssertTrue(flow.badge)
        flow.update()
        flow.update()
        XCTAssertEqual(searches, 1, "one search until the rider moves on")
        XCTAssertEqual(spoken.count, 1)
        // The dash: the card.
        let cue = flow.dashCue(now: env.clock.now(), turnInM: nil)
        XCTAssertEqual(cue?.look, .card)
        XCTAssertEqual(cue?.title, "Estación Norte")
        // «Ir»: the station becomes the destination.
        flow.send(.goOption(0))
        let going = await eventually { env.model.navigation.snapshot.destination?.name == "Estación Norte" }
        XCTAssertTrue(going)
    }

    func testTheDeckTurnsToGasolinaOnceAndTheBadgeClearsThere() async {
        let env = FuelTestEnv()
        let flow = ridingOnReserve(env)
        flow.onShowFuelTab = { [weak deck = env.model.deck] in deck?.revealFuel() }
        flow.nearbySearch = { [self] in [self.station("Estación Norte", north: 1_500)] }
        env.model.deck.select(.music)
        flow.update()
        let shown = await eventually { env.model.deck.view == .fuel }
        XCTAssertTrue(shown)
        XCTAssertTrue(flow.badge)
        env.model.deck.select(.map)
        flow.update()
        XCTAssertEqual(env.model.deck.view, .map, "once per station")
        env.model.deck.select(.fuel)
        XCTAssertFalse(flow.badge)
    }

    func testRefueledFromTheDeckLogsAFullTankWhileMoving() async {
        let env = FuelTestEnv()
        let flow = ridingOnReserve(env)
        flow.nearbySearch = { [] }
        let before = env.fuel.state(for: env.bike.id).log.count
        flow.send(.refueled(nil))
        XCTAssertEqual(env.fuel.state(for: env.bike.id).log.count, before + 1)
        XCTAssertEqual(env.fuel.state(for: env.bike.id).log.last?.kind, .full)
        XCTAssertFalse(flow.logRefused)
        guard case .refueled(full: true, _) = flow.stage else { return XCTFail("\(flow.stage)") }
        // «Tengo gasolina ½»: a level reading, not a refuel.
        flow.send(.haveFuel(.half))
        XCTAssertEqual(env.fuel.state(for: env.bike.id).log.last?.kind, .level)
    }

    func testNoBikeSelectedSaysTheAnswerWasNotLogged() async {
        let env = FuelTestEnv(seedBike: false)
        let flow = env.model.refuelFlow
        flow.send(.refueled(nil))
        XCTAssertTrue(flow.logRefused)
    }

    func testTheVoiceLineWaitsForATurnCueAndIsDroppedAfterAMinute() async {
        let env = FuelTestEnv()
        let flow = ridingOnReserve(env)
        var spoken: [String] = []
        var busy: String? = "turn cue near"
        flow.speak = { spoken.append($0) }
        flow.voiceBlocker = { busy }
        flow.nearbySearch = { [self] in [self.station("Estación Norte", north: 1_500)] }
        flow.update()
        let found = await eventually { if case let .freeRide(l) = flow.stage { return !l.isEmpty } else { return false } }
        XCTAssertTrue(found)
        XCTAssertTrue(spoken.isEmpty)
        busy = nil
        flow.update()
        XCTAssertEqual(spoken.count, 1)

        // A second env: blocked for more than a minute → dropped.
        let env2 = FuelTestEnv()
        let flow2 = ridingOnReserve(env2)
        var spoken2: [String] = []
        flow2.speak = { spoken2.append($0) }
        flow2.voiceBlocker = { "voice busy" }
        flow2.nearbySearch = { [self] in [self.station("Estación Norte", north: 1_500)] }
        flow2.update()
        _ = await eventually { if case let .freeRide(l) = flow2.stage { return !l.isEmpty } else { return false } }
        env2.clock.jump(61)
        flow2.voiceBlocker = { nil }
        flow2.update()
        XCTAssertTrue(spoken2.isEmpty)
    }

    func testAFreeRideWithoutTheDashOffersNothing() async {
        let env = FuelTestEnv()
        let flow = ridingOnReserve(env)
        flow.isRiding = { false }
        var searches = 0
        flow.nearbySearch = { searches += 1; return [] }
        flow.update()
        XCTAssertEqual(flow.stage, .idle)
        XCTAssertEqual(searches, 0)
    }

    func testTheEcoCarriesTheFuelCue() async {
        let env = FuelTestEnv()
        let flow = ridingOnReserve(env)
        flow.nearbySearch = { [self] in [self.station("Estación Norte", north: 1_500)] }
        flow.update()
        _ = await eventually { if case let .freeRide(l) = flow.stage { return !l.isEmpty } else { return false } }
        XCTAssertEqual(env.model.deck.eco.dashEco()?.fuel?.title, "Estación Norte")
    }

    func testTheDeckAnswersTheFlow() async {
        let env = FuelTestEnv()
        let flow = ridingOnReserve(env)
        let deck = env.model.deck
        flow.nearbySearch = { [self] in [self.station("Estación Norte", north: 1_500), self.station("Estación Este", north: 0, east: 2_500)] }
        flow.update()
        _ = await eventually { if case let .freeRide(l) = flow.stage { return l.count == 2 } else { return false } }
        deck.select(.fuel)
        guard case let .main(.fuel, tiles) = deck.page else { return XCTFail("\(deck.page)") }
        XCTAssertEqual(tiles.first?.action, .refuelGo)
        XCTAssertEqual(tiles.first?.style, .primary)
        XCTAssertTrue(tiles.contains { $0.action == .refuelFull })
        // «Opciones»: the list takes the deck, «Ir» on the second.
        deck.perform(.refuelOptions)
        guard case let .refuel(.options(list), optionTiles) = deck.page else { return XCTFail("\(deck.page)") }
        XCTAssertEqual(list.count, 2)
        XCTAssertEqual(optionTiles.map(\.title), ["Estación Norte", "Estación Este", nil])
        deck.perform(.refuelBack)
        guard case .main(.fuel, _) = deck.page else { return XCTFail("\(deck.page)") }
        // «Parcial» → ½: a partial refuel with the level, then the confirmation.
        deck.perform(.refuelFull) // the main view's «Tanque lleno»
        guard case .refuel(.done(full: true, _), _) = deck.page else { return XCTFail("\(deck.page)") }
        XCTAssertEqual(env.fuel.state(for: env.bike.id).log.last?.kind, .full)
    }

    func testThePickerLogsAPartialOrALevel() async {
        let env = FuelTestEnv()
        let flow = ridingOnReserve(env)
        flow.nearbySearch = { [] }
        let deck = env.model.deck
        deck.select(.fuel)
        deck.perform(.refuelHaveFuel)
        guard case .refuel(.picker(.level), let tiles) = deck.page else { return XCTFail("\(deck.page)") }
        XCTAssertTrue(tiles.contains { $0.action == .refuelLevel(.reserve) })
        deck.perform(.refuelLevel(.half))
        XCTAssertEqual(env.fuel.state(for: env.bike.id).log.last?.kind, .level)
        XCTAssertEqual(env.fuel.state(for: env.bike.id).log.last?.levelAfter, .half)
        // A level is not a refuel: no confirmation.
        if case .refuel(.done, _) = deck.page { XCTFail("a level reading is not a refuel") }
    }

    func testDeclinedStationsAreLeftOutOfThePlan() async {
        let env = FuelTestEnv()
        let m = env.model.refuel
        m.onPlanChange = nil // the flow owns `excluded` in the app; here the plan model alone
        let mPerDegLon = GeoMath.earthRadiusM * .pi / 180
        let pts = (0 ... 300).map { TrackPoint(lat: 0, lon: Double($0) * 1000 / mPerDegLon) }
        let route = Route(points: pts, distanceM: 300_000, durationSec: 0, label: "Fast")
        let est = FuelEstimate(state: .ok(kmToReserve: 200), kmPerL: 20, kmPerLSource: .seed, fullRangeToReserveKm: 300)
        m.inputs = { RefuelPlanModel.Inputs(route: route, active: true, doneM: 0, estimate: est, reserveRangeKm: nil) }
        let a = Place(name: "A", lat: 0.0009, lon: 170_000 / mPerDegLon, category: "fuel")
        let b = Place(name: "B", lat: 0.0009, lon: 190_000 / mPerDegLon, category: "fuel")
        m.search = { _ in [a, b] }
        m.refresh()
        _ = await eventually { m.plan.need?.pick != nil }
        XCTAssertEqual(m.plan.need?.options.map(\.station.place.name), ["A", "B"])
        m.excluded = [RefuelFlow.key(a)]
        XCTAssertEqual(m.plan.need?.options.map(\.station.place.name), ["B"])
    }
}

private extension FuelLogOutcome {
    var isLogged: Bool { if case .logged = self { return true } else { return false } }
}

@MainActor
final class BikeFuelReadingModelTests: XCTestCase {
    func testABikeLevelDrivesTheEstimateUntilTheLinkEnds() async {
        let env = FuelTestEnv()
        env.setUp450MT()
        let id = env.bike.id
        XCTAssertNil(env.fuel.state(for: id).estimate.bikePercent)
        env.model.connection.onBikeSignal?(.fuelPercent, 20)
        let e = env.fuel.state(for: id).estimate
        XCTAssertEqual(e.bikePercent, 20)
        XCTAssertEqual(e.kmToReserve ?? 0, 0.08 * 17.5 * 20.5, accuracy: 1e-6)
        XCTAssertEqual(env.fuel.current?.estimate.bikePercent, 20)
        // An ignition flag is not a level; a reading out of range is ignored.
        env.model.connection.onBikeSignal?(.ignition, 1)
        env.fuel.noteBikeFuel(percent: 120)
        XCTAssertEqual(env.fuel.state(for: id).estimate.bikePercent, 20)
        // Too old: back to the log.
        env.wall.set(env.wall.current.addingTimeInterval(121))
        XCTAssertNil(env.fuel.state(for: id).estimate.bikePercent)
        env.model.connection.onBikeSignal?(.fuelPercent, 55)
        XCTAssertEqual(env.fuel.state(for: id).estimate.bikePercent, 55)
        env.model.connection.onDashLinkChange?(.down)
        XCTAssertNil(env.fuel.bikeFuel)
        XCTAssertNil(env.fuel.state(for: id).estimate.bikePercent)
    }

    func testTheLevelNeverReachesTheLogAsText() async {
        let env = FuelTestEnv()
        env.setUp450MT()
        let lines = await FuelTestEnv.captureLog {
            env.fuel.noteBikeFuel(percent: 47.3)
            env.fuel.noteBikeFuel(percent: 46.9)
            env.fuel.noteBikeFuel(percent: 38)
        }
        let bike = lines.filter { $0.contains("bike level") }
        XCTAssertEqual(bike.count, 2)
        XCTAssertFalse(lines.joined().contains("47.3"))
        XCTAssertFalse(lines.joined().contains("46.9"))
    }
}
