// SPDX-License-Identifier: AGPL-3.0-or-later
// «Manejar por día» (docs/spec/rutas.md): the app puts the nights and the rider changes them, each day has its road and
// its sky, and a trip is ridden stage by stage.
import Foundation
import XCTest
@testable import OpenCfMotoAppModel
@testable import OpenCfMotoCore

@MainActor
final class PlanDaysModelTests: XCTestCase {
    private let roads = Locked<[[GeoPoint]]>([])
    private let asked = Locked(0)
    private let forecasts = Locked<[Int]>([])
    private let offline = Locked(false)
    private let nobody = Locked(false)
    private var kept: FuelTestEnv?

    private func env() -> FuelTestEnv {
        let env = FuelTestEnv(), plans = env.model.plans
        kept = env
        let (roads, asked, forecasts, offline, nobody, wall) = (roads, asked, forecasts, offline, nobody, env.wall)
        plans.roadDebounce = 0
        plans.calendar = Calendar(identifier: .gregorian)
        plans.calendar.timeZone = TimeZone(identifier: "America/Bogota")!
        plans.roadQuery = { chain, _ in
            roads.withLock { $0.append(chain) }
            if offline.current { return (RouteOrchestrator.beeline(through: chain).withLabel("Direct"), true) }
            return (DemoPlans.road(chain), true)
        }
        plans.tableQuery = { DemoPlans.table($0) }
        plans.elevationQuery = { DemoSky.elevation($0) }
        plans.forecastQuery = { samples, days in
            forecasts.withLock { $0.append(days) }
            let t0 = (wall.current.timeIntervalSince1970 / 86_400).rounded(.down) * 86_400
            return samples.map { s in
                RouteSkyPoint(alongM: s.alongM, hours: (0 ..< days * 24).map { RouteSkyHour(time: t0 + Double($0) * 3600, tempC: Double($0 / 24), precipMm: 0, code: 3) })
            }
        }
        plans.nightsQuery = { line in
            asked.withLock { $0 += 1 }
            return nobody.current ? ([], []) : DemoPlans.beds(line)
        }
        let pack = env.model.tripPack
        pack.tileTemplate = { "https://tiles.example.com/{z}/{x}/{y}.png" }
        pack.speedQuery = { _ in [] }
        pack.stationQuery = { _ in [] }
        pack.elevationQuery = { _ in throw HTTPClientError.noNetwork }
        pack.forecastQuery = { _ in throw HTTPClientError.noNetwork }
        env.model.navigation.setHome(DemoPlaces.home(language: .es))
        return env
    }

    private func open(_ env: FuelTestEnv, nights: Bool, in days: Double = 1) throws -> PlanModel {
        let leave = env.wall.current.addingTimeInterval(days * 86_400)
        let seven = env.model.plans.calendar.date(bySettingHour: 7, minute: 0, second: 0, of: leave)!
        let p = DemoPlans.highlands(departAt: seven.timeIntervalSince1970, nights: nights, now: env.wall.current.timeIntervalSince1970, language: .es)
        env.model.plans.write(p)
        return try XCTUnwrap(env.model.plans.open(p.id))
    }

    private func settled(_ m: PlanModel, file: StaticString = #filePath, line: UInt = #line) async {
        let ok = await eventually { !m.isMeasuring && m.nights != .looking && m.road != nil }
        XCTAssertTrue(ok, "measuring \(m.isMeasuring), nights \(m.nights)", file: file, line: line)
    }

    func testThreeDaysAsDesigned() async throws {
        let m = try open(env(), nights: true)
        await settled(m)
        XCTAssertEqual(m.days.map { Int(($0.distanceM / 1000).rounded()) }, [241, 175, 138])
        XCTAssertEqual(m.days.map { Int(($0.ridingSec / 60).rounded()) }, [260, 189, 149])
        XCTAssertEqual(m.days.map(\.refuels), [1, 0, 1])
        XCTAssertEqual(roads.current.map(\.count).sorted(), [3, 3, 4], "a request for each day")
        XCTAssertEqual(m.dayEnds.count, 3)
        XCTAssertEqual(m.end(ofDay: 0)?.place.name, "Valle Dorado")
        XCTAssertNil(m.end(ofDay: 2), "back home")
        XCTAssertEqual(m.order, .none, "the days are in the rider's order")
        XCTAssertFalse(m.days.contains(where: m.isTooLong))
        // A change in the last day asks only for its road.
        m.remove(m.plan.stops[5].id)
        await settled(m)
        XCTAssertEqual(roads.current.count, 4)
    }

    func testTheAppPutsTheNights() async throws {
        let m = try open(env(), nights: false)
        await settled(m)
        XCTAssertEqual(m.days.count, 1)
        XCTAssertTrue(m.asksForDays)
        m.splitDays()
        await settled(m)
        let nights = m.plan.stops.filter { $0.kind == .sleep }
        XCTAssertGreaterThanOrEqual(nights.count, 1)
        XCTAssertTrue(nights.allSatisfy { $0.isSuggested == true && ["Valle Dorado", "Quebrada Honda"].contains($0.place.name) })
        XCTAssertEqual(m.plan.stops.filter { $0.kind != .sleep }.map(\.place.name), ["Café La Curva", "Estación Norte", "Laguna Verde", "Estación del Alto"])
        XCTAssertFalse(m.days.contains(where: m.isTooLong), "\(m.days.map { $0.ridingSec / 3600 })")
        XCTAssertEqual(m.plan.dayHours, 5)
        XCTAssertFalse(m.asksForDays)
        XCTAssertTrue(m.hasChanges, "until it is saved")
        // More hours a day: the nights the app had put are looked for again.
        let short = m.days.count
        m.setDayHours(12)
        await settled(m)
        XCTAssertLessThan(m.days.count, short)
        m.setDayHours(5)
        await settled(m)
        XCTAssertEqual(m.days.count, short)
        m.setDayHours(3)
        await settled(m)
        XCTAssertGreaterThan(m.days.count, short)
        XCTAssertFalse(m.days.contains(where: m.isTooLong), "\(m.days.map { $0.ridingSec / 3600 })")
    }

    func testANightTheRiderChoseStays() async throws {
        let m = try open(env(), nights: false)
        await settled(m)
        m.splitDays()
        await settled(m)
        let night = try XCTUnwrap(m.plan.stops.first { $0.kind == .sleep })
        let others = await m.choices(for: night.id)
        XCTAssertTrue(others.contains { $0.place.name == "Hotel El Portal" })
        let town = try XCTUnwrap(others.first { $0.place.isSameLocation(as: night.place) })
        XCTAssertEqual(town.ridingSec, m.days[0].ridingSec, accuracy: 1, "as the card of the day")
        let inn = try XCTUnwrap(others.first { !$0.isTown })
        m.sleep(at: inn.place, instead: night.id)
        m.setLeave(6 * 60 + 30, of: night.id)
        await settled(m)
        m.setDayHours(12)
        await settled(m)
        XCTAssertEqual(m.plan.stops.filter { $0.kind == .sleep }.map(\.place.name), [inn.place.name])
        XCTAssertEqual(m.days.count, 2)
        let leaves = m.plans.calendar.dateComponents([.hour, .minute], from: Date(timeIntervalSince1970: m.days[1].departAt))
        XCTAssertEqual([leaves.hour, leaves.minute], [6, 30])
    }

    func testWithoutBedsOrWithoutInternetItSaysSo() async throws {
        let e = env()
        nobody.withLock { $0 = true }
        let m = try open(e, nights: false)
        await settled(m)
        m.splitDays()
        await settled(m)
        XCTAssertEqual(m.nights, .nowhere(day: 0))
        XCTAssertEqual(m.days.count, 1)
        offline.withLock { $0 = true }
        let n = try open(e, nights: false, in: 2)
        n.splitDays()
        let failed = await eventually { n.nights == .failed }
        XCTAssertFalse(failed && n.days.count != 1)
    }

    func testTheSkyOfEachDay() async throws {
        let m = try open(env(), nights: true)
        await settled(m)
        m.readsSky(true)
        let all = await eventually { m.daySkies.count == 3 && m.insights != nil }
        XCTAssertTrue(all, "\(m.daySkies.count)")
        XCTAssertLessThan(m.daySkies[0]?.maxC ?? 99, m.daySkies[2]?.minC ?? 0, "each day has its own hours")
        XCTAssertEqual(m.insights?.routeLengthM ?? 0, 241_000, accuracy: 500)
        let first = m.highest
        m.focus(day: 1)
        let second = await eventually { abs((m.insights?.routeLengthM ?? 0) - 175_000) < 500 && m.chartProfile != nil && m.highest != nil }
        XCTAssertTrue(second)
        XCTAssertNotNil(first)
        XCTAssertEqual(forecasts.current.count, 3, "each day's weather once")
    }

    func testAForecastThatDoesNotReach() async throws {
        let m = try open(env(), nights: true, in: 5)
        await settled(m)
        m.readsSky(true)
        let some = await eventually { m.insights?.hasWeather == true && !m.isLoadingSky && m.daySkies.count >= 1 }
        XCTAssertTrue(some)
        _ = await eventually { m.daySkies.count == 2 }
        XCTAssertNil(m.daySkies[2], "beyond the week")
        XCTAssertFalse(forecasts.current.contains { $0 > RouteSkyClient.maxForecastDays })
    }

    func testRiddenStageByStage() async throws {
        let e = env(), plans = e.model.plans
        let m = try open(e, nights: true, in: 0)
        await settled(m)
        XCTAssertTrue(m.canRide)
        XCTAssertTrue(plans.ride(m))
        let nav = e.model.navigation
        let first = await eventually { nav.snapshot.destination?.name == "Valle Dorado" }
        XCTAssertTrue(first)
        XCTAssertEqual(nav.snapshot.stops.map(\.name), ["Café La Curva", "Estación Norte"])
        XCTAssertEqual(plans.store.ridingNow?.day, 0)
        plans.store.endRiding(arrived: true, at: e.wall.current.timeIntervalSince1970)
        plans.refresh()
        XCTAssertEqual(m.plan.daysDone, 1)
        XCTAssertEqual(m.focusDay, 1)
        XCTAssertTrue(m.plan.isUnderWay)
        e.wall.withLock { $0 = $0.addingTimeInterval(86_400) }
        plans.refresh()
        XCTAssertEqual(plans.today?.id, m.id, "the second day is today's trip")
        XCTAssertTrue(plans.ride(m))
        let second = await eventually { nav.snapshot.destination?.name == "Quebrada Honda" }
        XCTAssertTrue(second)
        e.model.connection.stop()
        plans.store.endRiding(arrived: true, at: e.wall.current.timeIntervalSince1970)
        plans.refresh()
        m.restart()
        XCTAssertEqual(m.plan.daysDone, 0)
        XCTAssertEqual(m.focusDay, 0)
    }

    func testLookingAtAnotherDayEndsWithItsPage() async throws {
        let m = try open(env(), nights: true)
        await settled(m)
        m.setVisible(true)
        m.focus(day: 2)
        XCTAssertEqual(m.focusDay, 2)
        m.setVisible(false)
        XCTAssertEqual(m.focusDay, 0)
    }
}
