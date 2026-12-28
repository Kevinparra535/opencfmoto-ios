// SPDX-License-Identifier: AGPL-3.0-or-later
// «Rodada» (docs/spec/rutas.md): the shortest range decides where the group refuels, the stations are asked only when they
// are needed, and the group is kept with the plan without being a change of it.
import Foundation
import XCTest
@testable import OpenCfMotoAppModel
@testable import OpenCfMotoCore

@MainActor
final class PartyModelTests: XCTestCase {
    private var kept: FuelTestEnv?
    private let asked = Locked(0)
    private let fails = Locked(false)
    private let found = Locked<[Place]>(DemoPlans.stations())

    private func env(bike: Bool = true) -> FuelTestEnv {
        let env = FuelTestEnv(), plans = env.model.plans, asked = asked, fails = fails, found = found
        kept = env
        asked.withLock { $0 = 0 }
        plans.roadDebounce = 0
        plans.roadQuery = { chain, _ in (DemoPlans.road(chain), true) }
        plans.tableQuery = { DemoPlans.table($0) }
        plans.elevationQuery = { _ in throw HTTPClientError.noNetwork }
        plans.forecastQuery = { _, _ in throw HTTPClientError.noNetwork }
        plans.stationQuery = { _ in
            asked.withLock { $0 += 1 }
            if fails.current { throw HTTPClientError.noNetwork }
            return found.current
        }
        plans.hereProvider = { DemoPlaces.home(language: .es).point }
        env.model.navigation.setHome(DemoPlaces.home(language: .es))
        if bike { env.setUp450MT() }
        return env
    }

    private func until(line: UInt = #line, _ condition: () -> Bool) async {
        let ok = await eventually(condition)
        XCTAssertTrue(ok, "never", line: line)
    }

    /// The Sunday of the design, saved and open.
    private func sunday(_ env: FuelTestEnv, party: [BikeCard] = DemoPlans.party) async throws -> PlanModel {
        var p = DemoPlans.sunday(departAt: nil, now: env.wall.current.timeIntervalSince1970, language: .es)
        p.party = party
        env.model.plans.write(p)
        let m = try XCTUnwrap(env.model.plans.open(p.id))
        await until { m.isMeasured }
        return m
    }

    private func isPlan(_ s: PartyModel.State) -> Bool { if case .plan = s { return true } else { return false } }

    func testTheSundayOfTheDesign() async throws {
        let env = env(), m = try await sunday(env), party = m.party
        XCTAssertEqual(asked.current, 0, "nobody looks at it yet")
        party.opened()
        XCTAssertEqual(party.state, .searching)
        await until { self.isPlan(party.state) }
        XCTAssertEqual(asked.current, 3, "340 km in stretches of 158")
        XCTAssertEqual(party.bikes.map(\.name), ["450MT", "450CL-C", "Dominar 400", "Himalayan 411"])
        XCTAssertTrue(party.bikes[0].isMine)
        XCTAssertEqual(party.lead?.name, "450CL-C")
        let r = party.refuels
        XCTAssertEqual(r.map(\.name), ["Estación Norte", "Estación del Alto"])
        XCTAssertEqual(r.map(\.isNew), [false, true])
        XCTAssertEqual(r.map { ($0.alongM / 1000).rounded() }, [80, 206])
        XCTAssertEqual(r.map { $0.leftKm.rounded() }, [120, 74])
        let t = try XCTUnwrap(m.timeline)
        XCTAssertEqual(r[0].at, t.stops[1].arriveAt)
        XCTAssertEqual(r[1].at, t.stops[2].leaveAt + 68.2 * 60, accuracy: 60)
        XCTAssertTrue(party.hasNews)
    }

    func testUsingTheRefuelsPutsThemInTheirPlaceAndAsksNothingAgain() async throws {
        let env = env(), m = try await sunday(env), party = m.party
        party.opened()
        await until { self.isPlan(party.state) }
        let before = asked.current
        party.use()
        XCTAssertEqual(m.plan.stops.map(\.place.name), ["Café La Curva", "Estación Norte", "Mirador del Alto", "Estación del Alto", "Laguna Verde"])
        XCTAssertEqual(m.plan.stops[3].kind, .fuel)
        XCTAssertFalse(m.hasChanges, "a saved plan is saved with them")
        XCTAssertEqual(env.model.plans.store.route(m.id)?.stops.count, 5)
        await until { m.isMeasured && self.isPlan(party.state) }
        XCTAssertFalse(party.hasNews)
        XCTAssertEqual(party.refuels.count, 2)
        XCTAssertEqual(asked.current, before, "the road goes by the same places")
        XCTAssertEqual(party.leftOut, 0)
        // The next one still needs it: from the station of the plan there are 260 km to the end.
        party.remove(try XCTUnwrap(party.bikes.first { $0.name == "450CL-C" }).id)
        XCTAssertFalse(party.hasNews)
        // With the ones that go far, the app's own station goes; not the rider's.
        party.remove(try XCTUnwrap(party.bikes.first { $0.name == "Dominar 400" }).id)
        XCTAssertEqual(env.fuel.saveProfile(bigTank(env), for: env.bike.id), .saved)
        m.rebuild()
        XCTAssertEqual(party.lead?.name, "Himalayan 411")
        XCTAssertTrue(party.hasNews)
        party.use()
        XCTAssertEqual(m.plan.stops.map(\.place.name), ["Café La Curva", "Estación Norte", "Mirador del Alto", "Laguna Verde"])
    }

    func testAChangeNotSavedStaysForTheRiderToSave() async throws {
        let env = env(), m = try await sunday(env), party = m.party
        m.setName("Otro nombre")
        party.opened()
        await until { self.isPlan(party.state) }
        party.use()
        XCTAssertTrue(m.hasChanges)
        XCTAssertEqual(env.model.plans.store.route(m.id)?.stops.count, 4)
    }

    func testTheGroupIsKeptWithThePlanAndIsNoChangeOfIt() async throws {
        let env = env(), m = try await sunday(env, party: []), party = m.party
        party.opened()
        XCTAssertEqual(party.state, .alone)
        XCTAssertEqual(asked.current, 0)
        let updated = env.model.plans.store.route(m.id)?.updatedAt
        XCTAssertTrue(party.add(DemoPlans.party[1]))
        XCTAssertTrue(party.has(DemoPlans.party[1]))
        XCTAssertFalse(m.hasChanges)
        XCTAssertEqual(env.model.plans.store.route(m.id)?.party.map(\.name), ["Dominar 400"])
        XCTAssertEqual(env.model.plans.store.route(m.id)?.updatedAt, updated)
        // What is not saved yet does not go with it.
        m.setName("A medias")
        party.add(DemoPlans.party[2])
        XCTAssertNotEqual(env.model.plans.store.route(m.id)?.name, "A medias")
        XCTAssertEqual(env.model.plans.store.route(m.id)?.party.count, 2)
        m.discardChanges()
        XCTAssertEqual(m.plan.party.count, 2)
        // The same model twice is two bikes.
        party.add(DemoPlans.party[2])
        XCTAssertEqual(Set(party.bikes.map(\.id)).count, 4)
        for _ in 0 ..< 10 { party.add(DemoPlans.party[0]) }
        XCTAssertEqual(m.plan.party.count, PlannedRoute.maxParty)
        XCTAssertTrue(party.isFull)
        XCTAssertFalse(party.add(DemoPlans.party[0]))
    }

    func testWhenTheRangesAreEnoughNobodyAsks() async throws {
        let env = env(), m = try await sunday(env, party: [BikeCard(name: "X", rangeKm: 900)!, BikeCard(name: "Y", rangeKm: 400)!])
        XCTAssertEqual(env.fuel.saveProfile(bigTank(env), for: env.bike.id), .saved)
        let party = m.party
        party.opened()
        XCTAssertTrue(isPlan(party.state))
        XCTAssertFalse(party.hasNews, "the station of the plan does")
        XCTAssertEqual(asked.current, 0)
    }

    private func bigTank(_ env: FuelTestEnv) -> FuelProfile {
        var p = env.fuel.draft(from: FuelCatalog.entry(id: "cfmoto-450mt")!)
        (p.tankL, p.seedKmPerL) = (25, 30)
        return p
    }

    func testAMapThatDoesNotAnswerIsNotAStretchWithoutStations() async throws {
        fails.withLock { $0 = true }
        let env = env(), m = try await sunday(env, party: [BikeCard(name: "Chica", rangeKm: 120)!]), party = m.party
        party.opened()
        await until { party.state == .failed }
        fails.withLock { $0 = false }
        party.retry()
        XCTAssertEqual(party.state, .searching)
        await until { party.state != .searching }
        guard case let .gap(g) = party.state else { return XCTFail("\(party.state)") }
        XCTAssertEqual(g.km, 126, accuracy: 3)
        XCTAssertFalse(party.hasNews)
        XCTAssertTrue(party.refuels.isEmpty)
    }

    func testWithoutARoadNothingIsSaid() async throws {
        let env = env()
        env.model.plans.roadQuery = { chain, _ in (Route(points: chain.map { TrackPoint(lat: $0.lat, lon: $0.lon) }, distanceM: 1, durationSec: 1, label: "Direct"), true) }
        var p = DemoPlans.sunday(departAt: nil, now: env.wall.current.timeIntervalSince1970, language: .es)
        p.party = DemoPlans.party
        env.model.plans.write(p)
        let m = try XCTUnwrap(env.model.plans.open(p.id))
        m.party.opened()
        XCTAssertEqual(m.party.state, .measuring)
        await until { m.party.state == .noRoad }
        XCTAssertEqual(asked.current, 0)
    }

    func testTheRidersOwnBikeAndItsCard() async throws {
        let env = env(bike: false), m = try await sunday(env), party = m.party
        XCTAssertNil(party.mine)
        XCTAssertTrue(party.missesMine)
        XCTAssertEqual(party.lead?.name, "450CL-C", "the others still count")
        env.setUp450MT()
        m.rebuild()
        let alone = try XCTUnwrap(party.mine)
        XCTAssertEqual(alone.name, "450MT", "the model, never the name in the Garage nor its Wi-Fi")
        XCTAssertFalse(alone.link.contains(env.bike.ssid))
        XCTAssertFalse(party.missesMine)
        m.setLoad(passenger: true)
        let two = try XCTUnwrap(party.mine)
        XCTAssertTrue(two.load.passenger)
        XCTAssertLessThan(two.rangeKm, alone.rangeKm)
        XCTAssertEqual(party.bikes[0].rangeKm, two.rangeKm)
        XCTAssertTrue(try XCTUnwrap(BikeCard(link: two.link)).isLike(two))
    }

    func testACardArrivesByItsLink() async throws {
        let env = env(), plans = env.model.plans, card = DemoPlans.party[0]
        XCTAssertNil(env.model.handleOpenURL(try XCTUnwrap(URL(string: card.link))))
        XCTAssertTrue(try XCTUnwrap(plans.arrivedCard).isLike(card))
        XCTAssertNil(plans.arrived, "it is no route")
        plans.cardTaken(keeping: true)
        XCTAssertNil(plans.arrivedCard)
        XCTAssertEqual(plans.recentCards.map(\.name), ["450CL-C"])
        XCTAssertEqual(env.model.handleOpenURL(try XCTUnwrap(URL(string: String(card.link.dropLast(2))))), plans.words.unreadableCard)
        XCTAssertNil(plans.arrivedCard)
        // Who came along before, the last one first, each once.
        let m = try await sunday(env, party: [])
        for c in DemoPlans.party + [BikeCard(name: "450CL-C", rangeKm: 190, load: card.load)!] { m.party.add(c) }
        XCTAssertEqual(plans.recentCards.map(\.name), ["450CL-C", "Himalayan 411", "Dominar 400"])
        XCTAssertEqual(plans.recentCards.first?.rangeKm, 190)
        for i in 0 ..< 12 { plans.remember(BikeCard(name: "Moto \(i)", rangeKm: 200)!) }
        XCTAssertEqual(plans.recentCards.count, PlansModel.maxRecent)
    }

    func testAStationWithoutANameHasOneInThePlan() async throws {
        found.withLock { $0 = DemoPlans.stations().map { var p = $0; p.name = "Fuel"; return p } }
        let env = env(), m = try await sunday(env)
        m.party.opened()
        await until { self.isPlan(m.party.state) }
        XCTAssertEqual(m.party.refuels.last?.name, env.model.plans.words.station)
        m.party.use()
        XCTAssertEqual(m.plan.stops[3].place.name, env.model.plans.words.station)
    }
}
