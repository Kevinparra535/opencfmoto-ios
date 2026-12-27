// SPDX-License-Identifier: AGPL-3.0-or-later
// «Mis rutas» (docs/spec/rutas.md), the models: drafts kept as they go, saved plans changed only on «Guardar», the road
// asked once per set of places, the best order said only after its real road, today's fuel, the forecast's reach,
// Home's «Hoy», a GPX as a plan, and riding a plan until it counts as done. Nothing private in the log.
import Foundation
import XCTest
@testable import OpenCfMotoAppModel
@testable import OpenCfMotoCore

@MainActor
final class PlanModelTests: XCTestCase {
    private final class Calls: @unchecked Sendable {
        let roads = Locked<[[GeoPoint]]>([])
        let options = Locked<[RouteOptions]>([])
        let tables = Locked(0)
        let elevations = Locked(0)
        let forecasts = Locked<[Int]>([])
        let offline = Locked(false)
        let honored = Locked(true)
    }

    private let calls = Calls()
    private nonisolated static let home = DemoPlaces.home(language: .es)

    private func env(home: Bool = true) -> FuelTestEnv {
        let env = FuelTestEnv()
        wire(env)
        if home { env.model.navigation.setHome(Self.home) }
        return env
    }

    private func wire(_ env: FuelTestEnv) {
        let calls = calls, plans = env.model.plans
        plans.roadDebounce = 0
        plans.calendar = Calendar(identifier: .gregorian)
        plans.calendar.timeZone = TimeZone(identifier: "America/Bogota")!
        plans.roadQuery = { chain, options in
            calls.roads.withLock { $0.append(chain) }
            calls.options.withLock { $0.append(options) }
            if calls.offline.current { return (RouteOrchestrator.beeline(through: chain).withLabel("Direct"), true) }
            return (DemoPlans.road(chain), calls.honored.current)
        }
        plans.tableQuery = { points in
            calls.tables.withLock { $0 += 1 }
            if calls.offline.current { throw HTTPClientError.noNetwork }
            return DemoPlans.table(points)
        }
        plans.elevationQuery = { samples in
            calls.elevations.withLock { $0 += 1 }
            if calls.offline.current { throw HTTPClientError.noNetwork }
            return DemoSky.elevation(samples)
        }
        let wall = env.wall
        plans.forecastQuery = { samples, days in
            calls.forecasts.withLock { $0.append(days) }
            if calls.offline.current { throw HTTPClientError.noNetwork }
            let t0 = (wall.current.timeIntervalSince1970 / 86_400).rounded(.down) * 86_400
            return samples.map { s in
                RouteSkyPoint(alongM: s.alongM, hours: (0 ..< days * 24).map {
                    RouteSkyHour(time: t0 + Double($0) * 3600, tempC: 12, precipMm: 0, code: 3)
                })
            }
        }
        let pack = env.model.tripPack
        pack.tileTemplate = { "https://tiles.example.com/{z}/{x}/{y}.png" }
        pack.speedQuery = { _ in [] }
        pack.stationQuery = { _ in [] }
        pack.elevationQuery = { _ in throw HTTPClientError.noNetwork }
        pack.forecastQuery = { _ in throw HTTPClientError.noNetwork }
    }

    /// The Sunday loop with the station before the café: 401 km.
    private func badOrder(_ env: FuelTestEnv) -> PlanModel {
        let m = env.model.plans.new()
        for p in [DemoPlans.station(.es), DemoPlans.cafe(.es), DemoPlans.lookout(.es), DemoPlans.lake(.es)] { XCTAssertTrue(m.add(p)) }
        m.setRoundTrip(true)
        return m
    }

    private func settled(_ m: PlanModel, file: StaticString = #filePath, line: UInt = #line) async {
        let ok = await eventually { !m.isMeasuring && m.order != .checking }
        XCTAssertTrue(ok, "measuring \(m.isMeasuring), order \(m.order)", file: file, line: line)
    }

    // MARK: Drafts and saving

    func testAPlanNeverSavedIsKeptAsItGoes() async {
        let env = env()
        let plans = env.model.plans
        let m = plans.new()
        XCTAssertEqual(m.plan.start, .home)
        XCTAssertTrue(plans.routes.isEmpty, "nothing in it yet: nothing to keep")
        m.add(DemoPlans.cafe(.es))
        XCTAssertEqual(plans.routes.map(\.id), [m.id])
        XCTAssertTrue(plans.routes[0].isDraft)
        XCTAssertFalse(m.canRide, "a draft is not ridden")
        m.remove(m.plan.stops[0].id)
        XCTAssertTrue(plans.routes.isEmpty, "empty again")
        m.undoLast()
        XCTAssertEqual(plans.routes.first?.stops.map(\.place.name), ["Café La Curva"])
        XCTAssertNil(m.undo)
        m.save()
        XCTAssertEqual(plans.routes.first?.isDraft, false)
        XCTAssertFalse(m.isDraft)
        XCTAssertTrue(m.canRide)
        // The next launch reads it from the file.
        let again = PlannedRouteStore(directory: plans.store.fileURL.deletingLastPathComponent())
        XCTAssertEqual(again.all().map(\.id), [m.id])
    }

    func testASavedPlanChangesOnlyWhenTheRiderSaves() async {
        let env = env()
        let plans = env.model.plans
        let m = badOrder(env)
        m.setName("Domingo de páramo")
        await settled(m)
        m.save()
        XCTAssertFalse(m.hasChanges)
        m.setStay(75, of: m.plan.stops[0].id)
        m.setNote("Casco de repuesto", of: m.plan.stops[1].id)
        XCTAssertTrue(m.hasChanges)
        XCTAssertFalse(m.canRide, "what would be ridden is not what is on screen")
        XCTAssertEqual(plans.routes.first?.stops.first?.stayMin, 10)
        m.discardChanges()
        XCTAssertFalse(m.hasChanges)
        XCTAssertEqual(m.plan.stops.first?.stayMin, 10)
        XCTAssertTrue(plans.open(m.id) === m, "one object while it is open")
        m.setStay(75, of: m.plan.stops[0].id)
        plans.close(m.id)
        XCTAssertEqual(plans.open(m.id)?.plan.stops.first?.stayMin, 10, "closed without saving")
    }

    func testWhatAStopIsForSetsItsUsualTimeUnlessTheRiderChoseOne() async {
        let env = env()
        let m = env.model.plans.new()
        m.add(DemoPlans.lookout(.es))
        let id = m.plan.stops[0].id
        XCTAssertEqual(m.plan.stops[0].kind, .photo)
        m.setKind(.food, of: id)
        XCTAssertEqual(m.plan.stops[0].stayMin, 45)
        m.setStay(25, of: id)
        m.setKind(.rest, of: id)
        XCTAssertEqual(m.plan.stops[0].stayMin, 25)
        m.setKind(.sleep, of: id)
        XCTAssertEqual(m.plan.stops[0].stayMin, 600)
        m.rename(id, "  ")
        XCTAssertEqual(m.plan.stops[0].place.name, "Mirador del Alto")
        m.rename(id, " Mirador viejo ")
        XCTAssertEqual(m.plan.stops[0].place.name, "Mirador viejo")
    }

    // MARK: Finding places for it

    func testAStationOnTheWayGoesWhereTheRoadPassesIt() async throws {
        let env = env()
        let m = env.model.plans.new()
        XCTAssertNil(m.searchArea.road, "nothing drawn yet")
        XCTAssertEqual(m.searchArea.near, Self.home.point)
        m.add(DemoPlans.cafe(.es))
        m.add(DemoPlans.lookout(.es))
        await settled(m)
        let road = try XCTUnwrap(m.searchArea.road)
        XCTAssertEqual(m.searchArea.near, DemoPlans.lookout(.es).point, "names near where the plan got to")
        func beside(_ t: Double, _ name: String) -> Place {
            let p = RefuelPlanner.point(road, at: road.lengthM * t)
            return Place(name: name, lat: p.lat, lon: p.lon + 0.002, category: "fuel")
        }
        XCTAssertTrue(m.add(beside(0.75, "Estación del Alto")))
        XCTAssertEqual(m.plan.stops.map(\.place.name), ["Café La Curva", "Estación del Alto", "Mirador del Alto"])
        XCTAssertEqual(m.plan.stops[1].kind, .fuel)
        // Its road is not drawn yet: at the end, as a place off the road.
        XCTAssertTrue(m.add(DemoPlans.lake(.es)))
        XCTAssertEqual(m.plan.stops.last?.place.name, "Laguna Verde")
        await settled(m)
        XCTAssertFalse(m.add(DemoPlans.lake(.es)), "already the last one")
        XCTAssertTrue(m.add(DemoPlans.workshop(.es)))
        XCTAssertEqual(m.plan.stops.last?.place.name, "Taller Moto Sur", "off the road")
    }

    func testAKindIsLookedForAlongThePlansRoad() async throws {
        let env = env()
        let m = env.model.plans.new(), nav = env.model.navigation
        m.add(DemoPlans.lookout(.es))
        await settled(m)
        let area = m.searchArea
        nav.demoAnswer = { asked, area in asked == "amenity=fuel" ? DemoPlans.found(asked, in: area) : nil }
        nav.searchArea = area
        nav.searchNearby(PlaceSearch.poiChips[0])
        await LDTest.expect { !nav.results.isEmpty }
        XCTAssertEqual(nav.results.count, 5)
        XCTAssertFalse(nav.results.contains { $0.name == "Fuel" }, "a station without a name says what it is")
        let along = nav.results.compactMap { nav.resultsAlongM[$0] }
        XCTAssertEqual(along.count, 5)
        XCTAssertEqual(along, along.sorted())
        nav.searchArea = nil
        nav.clearSearch()
        XCTAssertTrue(nav.results.isEmpty)
    }

    // MARK: The road

    func testTheRoadIsAskedOncePerSetOfPlaces() async {
        let env = env()
        let m = env.model.plans.new()
        m.add(DemoPlans.cafe(.es))
        await settled(m)
        XCTAssertEqual(calls.roads.current.count, 1)
        XCTAssertEqual(m.timeline?.distanceM ?? 0, 38_000, accuracy: 1)
        XCTAssertTrue(m.isMeasured)
        // A note, a stay, a name or an hour do not change the road.
        let id = m.plan.stops[0].id
        m.setNote("x", of: id); m.setStay(5, of: id); m.setName("y"); m.setDeparture(env.wall.current.timeIntervalSince1970 + 9_000)
        await settle()
        XCTAssertEqual(calls.roads.current.count, 1)
        m.setRoundTrip(true)
        XCTAssertEqual(m.timeline?.isEstimate, true, "roughly while the road comes")
        await settled(m)
        XCTAssertEqual(calls.roads.current.count, 2)
        m.setRoundTrip(false)
        XCTAssertFalse(m.isMeasuring, "seen already")
        await settle()
        XCTAssertEqual(calls.roads.current.count, 2)
        m.setAvoids(.motorway, true)
        await settled(m)
        XCTAssertEqual(calls.options.current.last?.avoidHighways, true)
        XCTAssertFalse(m.avoidsIgnored)
    }

    func testItSaysWhenTheRoadCouldNotKeepOffMotorways() async {
        let env = env()
        calls.honored.set(false)
        let m = env.model.plans.new()
        m.setAvoids(.motorway, true)
        m.add(DemoPlans.cafe(.es))
        await settled(m)
        XCTAssertTrue(m.avoidsIgnored)
        m.setAvoids(.motorway, false)
        await settled(m)
        XCTAssertFalse(m.avoidsIgnored)
    }

    func testItSaysWhatIsLeftOfWhatItKeepsOff() async {
        let env = env()
        calls.honored.set(false)
        env.model.plans.roadQuery = { chain, _ in
            var r = DemoPlans.road(chain)
            r.roadUse = RouteRoadUse(motorway: .absent, toll: .present, unpaved: .absent, ferry: .metres(5_000))
            return (r, false)
        }
        let m = env.model.plans.new()
        m.setAvoids(.ferry, true)
        m.setAvoids(.motorway, true)
        m.add(DemoPlans.cafe(.es))
        await settled(m)
        XCTAssertEqual(m.avoidsLeft.map(\.kind), [.ferry], "the toll was not asked for")
        XCTAssertEqual(m.avoidsLeft.first?.amount, .metres(5_000))
    }

    // MARK: «Cómo ir»

    private func waysSettled(_ m: PlanModel) async {
        await settled(m)
        let ok = await eventually { !m.ways.isLoading && m.ways.curvy != nil && m.ways.quick != nil }
        XCTAssertTrue(ok, "the ways to go")
    }

    func testHowToGoComparesTheTwoWaysAndSaysWhatEachThingMeans() async {
        let env = env()
        let calls = calls, plans = env.model.plans, measured = Locked(0)
        plans.roadQuery = { chain, options in
            calls.options.withLock { $0.append(options) }
            return (DemoPlans.road(chain, options), true)
        }
        plans.useQuery = { r in measured.withLock { $0 += 1 }; return r.roadUse ?? RouteRoadUse() }
        let sunday = DemoPlans.sunday(departAt: nil, now: 0, language: .es)
        plans.write(sunday)
        guard let m = plans.open(sunday.id) else { return XCTFail("not opened") }
        await settled(m)
        XCTAssertEqual(calls.options.current.filter { !$0.curvy }.count, 0, "nothing else is asked until the page opens")
        XCTAssertEqual(measured.current, 0)

        m.readsWays(true)
        await waysSettled(m)
        XCTAssertEqual((m.ways.curvy?.durationSec ?? 0) / 60, 367, accuracy: 0.5)
        XCTAssertEqual((m.ways.quick?.durationSec ?? 0) / 60, 341, accuracy: 0.5)
        XCTAssertEqual((m.ways.quick?.distanceM ?? 0) / 1000, 328, accuracy: 0.5)
        XCTAssertFalse(m.ways.isOneRoad)
        XCTAssertEqual(m.ways.notes, [.motorway: .takesOff(metres: 45_000), .unpaved: .takesOff(metres: 9_000), .toll: .absent, .ferry: .absent])
        XCTAssertEqual((m.ways.extraSec ?? 0) / 60, 18, accuracy: 0.5)
        XCTAssertEqual(measured.current, 2, "the road shown and the one without keeping off anything")

        // The other way is already drawn.
        let asked = calls.options.current.count
        m.setCurvy(false)
        XCTAssertEqual((m.timeline?.ridingSec ?? 0) / 60, 341, accuracy: 0.5)
        await waysSettled(m)
        XCTAssertEqual(calls.options.current.count, asked + 1, "only the quickest without keeping off anything")

        m.setAvoids(.motorway, false)
        XCTAssertTrue(m.ways.isLoading)
        XCTAssertEqual(m.ways.notes, [:], "nothing of another road")
        await waysSettled(m)
        XCTAssertEqual(m.ways.notes[.motorway], .has(metres: 45_000))
        m.readsWays(false)
    }

    func testARoadFromAnotherRouterIsAskedAgainForThePage() async {
        let env = env()
        let down = Locked(true), plans = env.model.plans
        plans.roadQuery = { chain, options in
            // The other router says neither what the road is made of nor keeps off anything.
            if down.current { return (DemoPlans.road(chain), !options.wantsAvoids) }
            return (DemoPlans.road(chain, options), true)
        }
        plans.useQuery = { $0.roadUse ?? RouteRoadUse() }
        let m = plans.new()
        m.setAvoids(.unpaved, true)
        m.add(DemoPlans.cafe(.es))
        await settled(m)
        XCTAssertTrue(m.avoidsIgnored)
        XCTAssertTrue(m.avoidsLeft.isEmpty)
        down.set(false)
        m.readsWays(true)
        await waysSettled(m)
        XCTAssertFalse(m.avoidsIgnored)
        XCTAssertEqual(m.ways.notes[.unpaved], .absent)
        XCTAssertTrue(m.ways.isOneRoad)
    }

    func testWithoutInternetItCountsRoughlyAndAsksAgainLater() async {
        let env = env()
        calls.offline.set(true)
        let m = badOrder(env)
        await settled(m)
        XCTAssertEqual(m.timeline?.isEstimate, true)
        XCTAssertNil(m.plan.outline, "no picture of a road nobody drew")
        let asked = calls.roads.current.count
        m.setNote("sin señal", of: m.plan.stops[0].id)
        m.tick()
        await settle()
        XCTAssertEqual(calls.roads.current.count, asked, "not at every change")
        calls.offline.set(false)
        env.clock.jump(env.model.plans.retryAfter + 1)
        m.tick()
        let ok = await eventually { m.isMeasured && m.order != .checking }
        XCTAssertTrue(ok)
        XCTAssertEqual(m.timeline?.distanceM ?? 0, 401_000, accuracy: 1)
        guard case let .better(offer) = m.order else { return XCTFail("\(m.order)") }
        XCTAssertNotNil(offer.savedM, "compared with the real road now")
    }

    // MARK: The hours

    func testTheHoursOfTheDesign() async {
        let env = env()
        let cal = env.model.plans.calendar
        let sunday7 = PlanIdea.next(weekday: 1, hour: 7, after: env.wall.current, calendar: cal)!
        let m = badOrder(env)
        m.setDeparture(sunday7)
        await settled(m)
        m.applyBetterOrder()
        await settled(m)
        for (i, stay) in [30, 10, 20, 60].enumerated() { m.setStay(stay, of: m.plan.stops[i].id) }
        let t = m.timeline!
        func hm(_ x: TimeInterval) -> String {
            let c = cal.dateComponents([.hour, .minute], from: Date(timeIntervalSince1970: x))
            return String(format: "%02d:%02d", c.hour!, c.minute!)
        }
        XCTAssertEqual(t.stops.map { hm($0.arriveAt) }, ["07:41", "08:56", "10:14", "12:58"])
        XCTAssertEqual(hm(t.arriveAt), "15:07")
        XCTAssertEqual(t.distanceM, 340_000, accuracy: 1)
        XCTAssertEqual(t.ridingSec, 367 * 60, accuracy: 1)
    }

    func testAnHourAlreadyPastMeansNow() async {
        let env = env()
        let m = env.model.plans.new()
        m.add(DemoPlans.cafe(.es))
        let now = env.wall.current.timeIntervalSince1970
        m.setDeparture(now - 3_600)
        XCTAssertEqual(m.departAt, now, accuracy: 60)
        XCTAssertFalse(m.hasDepartureAhead)
        env.wall.withLock { $0 += 600 }
        m.tick()
        XCTAssertEqual(m.timeline?.departAt ?? 0, now + 600, accuracy: 60, "the clock moves the hours")
    }

    // MARK: The best order

    func testTheBestOrderSaysWhatItsRealRoadSaves() async {
        let env = env()
        let m = badOrder(env)
        await settled(m)
        guard case let .better(offer) = m.order else { return XCTFail("\(m.order)") }
        XCTAssertEqual(offer.savedM ?? 0, 61_000, accuracy: 1)
        XCTAssertEqual(offer.savedSec ?? 0, 66 * 60, accuracy: 1)
        let asked = calls.roads.current.count
        m.applyBetterOrder()
        XCTAssertEqual(m.plan.stops.map(\.place.name), ["Café La Curva", "Estación Norte", "Mirador del Alto", "Laguna Verde"])
        XCTAssertEqual(m.order, .best, "nothing to ask again")
        XCTAssertFalse(m.isMeasuring)
        XCTAssertEqual(m.undo?.what, .order(savedM: offer.savedM, savedSec: offer.savedSec))
        await settle()
        XCTAssertEqual(calls.roads.current.count, asked)
        // A note written since stays when going back.
        m.setNote("hola", of: m.plan.stops[0].id)
        m.undoLast()
        XCTAssertEqual(m.plan.stops.map(\.place.name), ["Estación Norte", "Café La Curva", "Mirador del Alto", "Laguna Verde"])
        XCTAssertEqual(m.plan.stops[1].note, "hola")
        guard case .better = m.order else { return XCTFail("\(m.order)") }
    }

    func testWithoutInternetTheOrderIsProposedWithoutFigures() async {
        let env = env()
        calls.offline.set(true)
        let m = env.model.plans.new()
        for p in [DemoPlans.lookout(.es), DemoPlans.cafe(.es), DemoPlans.station(.es), DemoPlans.lake(.es)] { m.add(p) }
        await settled(m)
        guard case let .better(offer) = m.order else { return XCTFail("\(m.order)") }
        XCTAssertNil(offer.savedM)
        XCTAssertEqual(offer.stops.last, 3, "one way: the end stays")
        XCTAssertEqual(calls.tables.current, 0)
    }

    func testOneStopHasNoOrder() async {
        let env = env()
        let m = env.model.plans.new()
        m.add(DemoPlans.cafe(.es))
        m.add(DemoPlans.lake(.es))
        await settled(m)
        XCTAssertEqual(m.order, .none)
        XCTAssertEqual(calls.tables.current, 0)
    }

    // MARK: Fuel

    func testTheFuelOfAnotherDayIsAFullTankAndTodaysIsWhatIsLeft() async {
        let env = env()
        env.setUp450MT()
        env.startCountable()
        env.rideKm(120, everyMs: 5_000)
        env.endSession()
        guard let e = env.fuel.current?.estimate, let full = e.fullRangeToReserveKm, let left = e.kmToReserve else {
            return XCTFail("no estimate")
        }
        XCTAssertLessThan(left, full)
        let m = env.model.plans.new()
        m.add(DemoPlans.cafe(.es))
        await settled(m)
        XCTAssertTrue(m.fuelIsToday)
        if left > 38 { XCTAssertEqual(m.fuel, .enough(spareKm: left - 38, refuels: 0)) } else {
            XCTAssertEqual(m.fuel, .shortOfEnd(afterKm: left, missingKm: 38 - left))
        }
        m.setDeparture(env.wall.current.timeIntervalSince1970 + 3 * 86_400)
        XCTAssertFalse(m.fuelIsToday)
        guard case let .enough(spare, _) = m.fuel else { return XCTFail("\(m.fuel)") }
        XCTAssertEqual(spare, full - 38, accuracy: 0.01)
    }

    // MARK: The sky

    func testTheSkyIsAskedOnlyWhereItShowsAndForTheDayOfThePlan() async {
        let env = env()
        let m = env.model.plans.new()
        m.add(DemoPlans.cafe(.es))
        await settled(m)
        XCTAssertEqual(calls.forecasts.current, [], "the planner does not show it")
        m.readsSky(true)
        let ok = await eventually { m.insights?.hasWeather == true }
        XCTAssertTrue(ok)
        XCTAssertEqual(calls.forecasts.current, [2])
        XCTAssertNotNil(m.highest)
        XCTAssertEqual(m.skyNotices, [.clear(minC: 12, maxC: 12)])
        XCTAssertNil(m.rainVertices)
        let chart = m.chartProfile
        XCTAssertGreaterThan(chart?.points.count ?? 0, 2)
        XCTAssertNil(chart?.fuel, "no station in the plan")
        XCTAssertEqual(chart?.arrival?.timeIntervalSince1970 ?? 0, m.timeline?.arriveAt ?? -1, accuracy: 1)
        m.setDeparture(env.wall.current.timeIntervalSince1970 + 4 * 86_400)
        m.tick()
        let later = await eventually { self.calls.forecasts.current.count == 2 }
        XCTAssertTrue(later)
        XCTAssertGreaterThanOrEqual(calls.forecasts.current.last ?? 0, 5)
        XCTAssertEqual(calls.elevations.current, 1, "the mountains do not move")
        m.setDeparture(env.wall.current.timeIntervalSince1970 + 20 * 86_400)
        m.tick()
        XCTAssertTrue(m.isBeyondForecast)
        XCTAssertEqual(m.skyNotices, [])
        XCTAssertNotNil(m.insights, "the altitude is still there")
        await settle()
        XCTAssertEqual(calls.forecasts.current.count, 2)
        m.readsSky(false)
    }

    // MARK: Where it starts

    func testFromWhereTheRiderIsWaitsForThePositionAndDoesNotMoveWithThem() async {
        let env = env(home: false)
        let m = env.model.plans.new()
        XCTAssertEqual(m.plan.start, .here, "no home saved")
        XCTAssertTrue(env.h.location.isUpdating, "it asks where the rider is")
        m.add(DemoPlans.cafe(.es))
        XCTAssertNil(m.start)
        XCTAssertNil(m.timeline)
        XCTAssertEqual(calls.roads.current.count, 0)
        env.h.location.emit(FuelFix.at(env.nowMs, north: 0))
        XCTAssertEqual(m.start?.name, PlanWords(env.core.language).startingPoint)
        await settled(m)
        XCTAssertEqual(calls.roads.current.count, 1)
        XCTAssertFalse(env.h.location.isUpdating)
        env.h.location.emit(FuelFix.at(env.nowMs + 1000, north: 4_000))
        await settle()
        XCTAssertEqual(calls.roads.current.count, 1, "riding around does not redraw it")
        m.startFromHere()
        await settled(m)
        XCTAssertEqual(calls.roads.current.count, 2)
        m.setStart(.place(DemoPlans.lake(.es)))
        XCTAssertEqual(m.start?.name, "Laguna Verde")
    }

    // MARK: Home's «Hoy»

    func testTodaysPlanShowsOnHomeUntilPutAwayOrChanged() async {
        let env = env()
        let model = env.model
        XCTAssertEqual(model.home.moment, .ready)
        model.useDemoPlanToday()
        XCTAssertEqual(model.home.moment, .today)
        let m = model.plans.today!
        XCTAssertTrue(m.hasDepartureAhead)
        await settled(m)
        XCTAssertEqual(m.timeline?.distanceM ?? 0, 340_000, accuracy: 1)
        model.plans.dismissToday()
        XCTAssertNil(model.plans.today)
        XCTAssertEqual(model.home.moment, .ready)
        model.plans.refresh()
        XCTAssertNil(model.plans.today, "still away")
        XCTAssertEqual(model.plans.routes.count, 1, "and still in the list")
        // Another hour is another trip.
        let again = model.plans.open(m.id)!
        again.setDeparture(again.plan.departAt! + 1_800)
        again.save()
        XCTAssertEqual(model.plans.today?.id, m.id)
        // The next day it is not today's any more.
        env.wall.withLock { $0 += 30 * 3600 }
        model.plans.tick()
        XCTAssertNil(model.plans.today)
    }

    // MARK: The list

    func testDuplicateAndDeleteCanGoBack() async {
        let env = env()
        let plans = env.model.plans
        let m = badOrder(env)
        m.setName("Vuelta")
        m.save()
        plans.duplicate(m.id)
        let copy = PlanWords(env.core.language).copy(of: "Vuelta")
        XCTAssertEqual(Set(plans.routes.map(\.name)), ["Vuelta", copy])
        XCTAssertEqual(Set(plans.routes.flatMap { $0.stops.map(\.id) }).count, 8, "stops of their own")
        plans.delete(m.id)
        XCTAssertEqual(plans.routes.map(\.name), [copy])
        plans.undoDelete()
        XCTAssertEqual(plans.routes.count, 2)
        XCTAssertNil(plans.deleted)
    }

    func testAnIdeaOnlyLeavesThePreferencesReady() async {
        let env = env()
        let m = env.model.plans.new(.sunday)
        XCTAssertTrue(m.plan.roundTrip)
        XCTAssertTrue(m.plan.avoidHighways)
        XCTAssertTrue(m.plan.stops.isEmpty)
        XCTAssertTrue(env.model.plans.routes.isEmpty)
    }

    func testAGpxComesAsADraftToChange() async throws {
        let env = env()
        let plans = env.model.plans
        XCTAssertNil(plans.bring(Data("nope".utf8), fileName: "x.gpx"))
        XCTAssertNotNil(plans.importError)
        let gpx = """
        <gpx version="1.1"><trk><name>Vuelta al valle</name><trkseg>
        <trkpt lat="4.70" lon="-74.00"/><trkpt lat="4.80" lon="-74.00"/><trkpt lat="4.90" lon="-74.00"/><trkpt lat="5.00" lon="-74.00"/>
        </trkseg></trk></gpx>
        """
        let m = try XCTUnwrap(plans.bring(Data(gpx.utf8), fileName: "valle.gpx"))
        XCTAssertNil(plans.importError)
        XCTAssertEqual(m.plan.name, "Vuelta al valle")
        XCTAssertEqual(plans.routes.map(\.isDraft), [true])
        XCTAssertGreaterThanOrEqual(m.plan.stops.count, 1)
    }

    // MARK: Riding it

    private func emit(_ env: FuelTestEnv, _ p: GeoPoint, speed: Double = 0) {
        env.wall.withLock { $0 += 1 }
        env.h.location.emit(LocationFix(lat: p.lat, lon: p.lon, speedMps: speed, accuracyM: 5, timeMs: env.nowMs))
    }

    func testRidingAPlanTakesItsRoadAndItsSkyAndConnects() async {
        let env = env()
        let model = env.model
        emit(env, Self.home.point)
        model.useDemoPlanToday()
        let m = model.plans.today!
        m.readsSky(true)
        let ready = await eventually { m.isMeasured && m.insights?.hasWeather == true }
        XCTAssertTrue(ready)
        let asked = calls.roads.current.count
        XCTAssertTrue(model.plans.ride(m))
        let ok = await eventually { model.navigation.snapshot.route != nil }
        XCTAssertTrue(ok)
        let snap = model.navigation.snapshot
        XCTAssertEqual(snap.stops.map(\.name), ["Café La Curva", "Estación Norte", "Mirador del Alto", "Laguna Verde"])
        XCTAssertEqual(snap.route?.distanceM ?? 0, 340_000, accuracy: 1, "the road drawn")
        XCTAssertEqual(snap.tripOptions?.avoidHighways, true)
        XCTAssertEqual(calls.roads.current.count, asked)
        XCTAssertEqual(model.plans.ridingID, m.id)
        XCTAssertNil(model.plans.today, "it is on its way")
        XCTAssertFalse(model.plans.open(m.id) === m, "Home let it go; the next to open it reads it again")
        XCTAssertTrue(model.connection.isSessionActive)
        let sky = await eventually { model.tripPack.sky?.hasWeather == true }
        XCTAssertTrue(sky, "nothing asked twice: \(String(describing: model.tripPack.sky))")
        model.connection.stop()
        // Given up: the plan stays as it was, for later today.
        model.navigation.endNavigation()
        let over = await eventually { model.plans.ridingID == nil }
        XCTAssertTrue(over)
        XCTAssertEqual(model.plans.routes.first?.timesRidden, 0)
        XCTAssertEqual(model.plans.today?.id, m.id)
    }

    func testTheChartRingsTheFirstStationAndMarksTheRain() async {
        let env = env()
        env.model.useDemoPlanToday()
        let m = env.model.plans.today!
        m.readsSky(true)
        let ok = await eventually { m.insights?.hasWeather == true }
        XCTAssertTrue(ok)
        XCTAssertEqual(m.chartProfile?.fuel?.fraction ?? 0, 80.0 / 340, accuracy: 0.001)
        XCTAssertEqual(m.rainVertices != nil, m.insights?.rain != nil)
        m.readsSky(false)
    }

    func testWithoutABikeThePhoneGuidesAlone() async {
        let env = env()
        let model = env.model
        model.garage.bikes.map(\.id).forEach { model.garage.remove($0) }
        let m = model.plans.new()
        m.add(DemoPlans.cafe(.es))
        await settled(m)
        m.save()
        emit(env, Self.home.point)
        XCTAssertTrue(model.plans.ride(m))
        let going = await eventually { model.navigation.snapshot.mode.isNavigating }
        XCTAssertTrue(going)
        XCTAssertFalse(model.connection.isSessionActive)
        XCTAssertNil(model.connection.issue, "it does not ask for a bike")
    }

    func testFromSomewhereElseTheWayToTheFirstStopIsAsked() async {
        let env = env()
        let m = env.model.plans.new()
        m.add(DemoPlans.cafe(.es))
        await settled(m)
        m.save()
        emit(env, GeoPoint(lat: 4.6, lon: -74.2))
        XCTAssertTrue(env.model.plans.ride(m))
        await settle()
        XCTAssertNotEqual(env.model.navigation.snapshot.route?.distanceM, 38_000)
        env.model.connection.stop()
    }

    func testArrivingCountsThePlanAsDone() async {
        let env = env()
        let model = env.model
        emit(env, Self.home.point)
        let m = model.plans.new()
        m.add(DemoPlans.cafe(.es))
        m.setDeparture(env.wall.current.timeIntervalSince1970 + 600)
        await settled(m)
        m.save()
        XCTAssertTrue(model.plans.ride(m))
        let going = await eventually { model.navigation.snapshot.mode.isNavigating }
        XCTAssertTrue(going)
        for p in DemoPlans.road([Self.home.point, DemoPlans.cafe(.es).point]).points { emit(env, p.point, speed: 15) }
        emit(env, DemoPlans.cafe(.es).point)
        emit(env, DemoPlans.cafe(.es).point)
        let done = await eventually { model.plans.ridingID == nil }
        XCTAssertTrue(done)
        let p = model.plans.routes.first
        XCTAssertEqual(p?.timesRidden, 1)
        XCTAssertNil(p?.departAt, "its date is used up")
        XCTAssertEqual(m.plan.timesRidden, 1)
        model.connection.stop()
    }

    func testGoingSomewhereElseIsNotThePlan() async {
        let env = env()
        let model = env.model
        emit(env, Self.home.point)
        let m = model.plans.new()
        m.add(DemoPlans.cafe(.es))
        await settled(m)
        m.save()
        model.plans.ride(m)
        _ = await eventually { model.navigation.snapshot.mode.isNavigating }
        model.navigation.navigate(to: DemoPlans.lake(.es))
        let over = await eventually { model.plans.ridingID == nil }
        XCTAssertTrue(over)
        XCTAssertEqual(model.plans.routes.first?.timesRidden, 0)
        model.connection.stop()
    }

    func testAPlanWhoseTripIsGoneIsNotBeingRidden() async {
        let env = env()
        let m = env.model.plans.new()
        m.add(DemoPlans.cafe(.es))
        m.save()
        env.model.plans.store.startRiding(m.id, at: env.wall.current.timeIntervalSince1970 - 80_000)
        env.model.plans.refresh()
        XCTAssertEqual(env.model.plans.ridingID, m.id)
        env.model.plans.start(tripMayGoOn: true)
        XCTAssertEqual(env.model.plans.ridingID, m.id, "the trip may go on")
        env.model.plans.start(tripMayGoOn: false)
        XCTAssertNil(env.model.plans.ridingID)
    }

    // MARK: Privacy

    func testNothingPrivateInTheLog() async {
        let env = env()
        let all = await FuelTestEnv.captureLog {
            emit(env, Self.home.point)
            let m = badOrder(env)
            m.setName("Escapada secreta")
            m.setNote("nota privada", of: m.plan.stops[0].id)
            m.readsSky(true)
            await settled(m)
            m.applyBetterOrder()
            m.save()
            env.model.plans.duplicate(m.id)
            env.model.plans.ride(m)
            await settle()
            env.model.connection.stop()
        }
        XCTAssertTrue(all.contains { $0.hasPrefix("PLAN: ") })
        for word in ["secreta", "privada", "Laguna", "Mirador", "Café", "4.93", "-73.66", "5.33"] {
            XCTAssertFalse(all.contains { $0.contains(word) }, "«\(word)» in the log")
        }
    }
}
