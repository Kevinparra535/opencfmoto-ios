// SPDX-License-Identifier: AGPL-3.0-or-later
// Giving a route away and receiving one (docs/spec/rutas.md): it opens as a plan nobody saved, and a damaged one leaves
// nothing behind.
import Foundation
import XCTest
@testable import OpenCfMotoAppModel
@testable import OpenCfMotoCore

@MainActor
final class PlanShareModelTests: XCTestCase {
    private var kept: FuelTestEnv?

    private func env() -> FuelTestEnv {
        let env = FuelTestEnv(), plans = env.model.plans
        kept = env
        plans.roadDebounce = 0
        plans.roadQuery = { chain, _ in (DemoPlans.road(chain), true) }
        plans.tableQuery = { DemoPlans.table($0) }
        plans.elevationQuery = { DemoSky.elevation($0) }
        plans.forecastQuery = { _, _ in throw HTTPClientError.noNetwork }
        plans.hereProvider = { DemoPlaces.home(language: .es).point }
        let pack = env.model.tripPack
        pack.tileTemplate = { "https://tiles.example.com/{z}/{x}/{y}.png" }
        pack.speedQuery = { _ in [] }
        pack.stationQuery = { _ in [] }
        pack.elevationQuery = { _ in throw HTTPClientError.noNetwork }
        pack.forecastQuery = { _ in throw HTTPClientError.noNetwork }
        env.model.navigation.setHome(DemoPlaces.home(language: .es))
        return env
    }

    private func until(line: UInt = #line, _ condition: () -> Bool) async {
        let ok = await eventually(condition)
        XCTAssertTrue(ok, "never", line: line)
    }

    /// The demo's round trip from home, open and measured.
    private func own(_ env: FuelTestEnv) async throws -> PlanModel {
        let p = DemoPlans.highlands(departAt: nil, nights: false, now: env.wall.current.timeIntervalSince1970, language: .es)
        env.model.plans.write(p)
        let m = try XCTUnwrap(env.model.plans.open(p.id))
        await until { m.isMeasured }
        return m
    }

    func testWhatGoesOut() async throws {
        let env = env(), m = try await own(env)
        XCTAssertTrue(m.showsHome)
        let hidden = m.shared(.init()), open = m.shared(.init(hidesHome: false))
        XCTAssertNil(hidden.start)
        XCTAssertGreaterThan(hidden.km, 0)
        XCTAssertLessThan(hidden.km, open.km)
        XCTAssertNotNil(hidden.code)

        let file = try env.model.plans.exportRoute(hidden)
        XCTAssertTrue(file.fileName.hasSuffix(".roadtrip"), file.fileName)
        XCTAssertEqual(SharedRoute(file: try Data(contentsOf: file.url)), hidden)
        let gpx = try env.model.plans.exportGPX(hidden, of: m)
        let track = try GpxParser.importTrack(Data(contentsOf: gpx.url), fileName: gpx.fileName)
        XCTAssertGreaterThan(track.points.count, m.plan.stops.count)
        let home = DemoPlaces.home(language: .es).point
        XCTAssertTrue(track.points.allSatisfy { GeoMath.haversineM($0.point, home) > 1_000 }, "no trace of the home")

        m.setStart(.here)
        XCTAssertFalse(m.showsHome, "nothing to hide")
    }

    func testAReceivedRouteIsNotSavedUntilTheRiderSaysSo() async throws {
        let env = env(), plans = env.model.plans
        let link = try await own(env).shared(.init()).link
        let before = plans.routes.map(\.id)
        XCTAssertNil(env.model.handleOpenURL(try XCTUnwrap(URL(string: link))), "its page says it")
        var id = try XCTUnwrap(plans.arrived)
        plans.arrivedShown()
        XCTAssertNil(plans.arrived)
        var m = try XCTUnwrap(plans.open(id))
        XCTAssertEqual(m.plan.start, .here)
        XCTAssertNotNil(m.ownDistanceM, "from who shared it, until its own road is drawn")
        await until { m.isMeasured }
        let way = try XCTUnwrap(m.wayToStart)
        XCTAssertFalse(way.isRough)
        XCTAssertEqual(try XCTUnwrap(m.ownDistanceM) + way.meters, try XCTUnwrap(m.timeline?.distanceM), accuracy: 1)
        XCTAssertEqual(plans.routes.map(\.id), before, "nothing saved yet")
        plans.close(id)
        XCTAssertNil(plans.open(id), "gone with its page")
        XCTAssertEqual(plans.routes.map(\.id), before)

        // By the other door, and it stays.
        XCTAssertTrue(plans.receive("roadtrip://r#" + (try XCTUnwrap(SharedRoute.payload(in: link)))))
        id = try XCTUnwrap(plans.arrived)
        m = try XCTUnwrap(plans.open(id))
        plans.keep(m)
        XCTAssertNil(m.received)
        plans.close(id)
        XCTAssertEqual(Set(plans.routes.map(\.id)), Set(before + [id]), "kept")
        XCTAssertFalse(try XCTUnwrap(plans.routes.first { $0.id == id }).isDraft)
    }

    func testSettingOffWithAReceivedRouteKeepsIt() async throws {
        let env = env(), plans = env.model.plans
        plans.receive(try await own(env).shared(.init()).link)
        let m = try XCTUnwrap(plans.open(try XCTUnwrap(plans.arrived)))
        await until { m.isMeasured }
        XCTAssertTrue(m.isWhole, "«Salir ahora» can be tapped")
        XCTAssertFalse(m.canRide, "not before it is kept")
        plans.keep(m)
        XCTAssertTrue(plans.ride(m))
        XCTAssertEqual(plans.ridingID, m.id)
        await until { env.model.navigation.snapshot.destination != nil }
        env.model.connection.stop()
    }

    func testDamagedOrForeign() async throws {
        let env = env(), plans = env.model.plans
        let link = try await own(env).shared(.init()).link, before = plans.routes
        let said = env.model.handleOpenURL(try XCTUnwrap(URL(string: String(link.dropLast(3)))))
        XCTAssertEqual(said, PlanWords(env.model.core.language).unreadableRoute)
        XCTAssertNil(plans.arrived)
        XCTAssertNil(plans.importError, "said once")
        XCTAssertFalse(plans.receive("WIFI:S:something;T:WPA;P:else;;"), "for the pairing to look at")
        XCTAssertNil(plans.importError)
        XCTAssertNil(plans.bring(Data("{\"format\":\"roadtrip.route\",\"version\":1}".utf8), fileName: "x.roadtrip"))
        XCTAssertEqual(plans.importError, PlanWords(env.model.core.language).unreadableRoute)
        XCTAssertEqual(plans.routes, before)
    }

    func testPastingAMessageFromTheChat() async throws {
        let env = env(), plans = env.model.plans, link = try await own(env).shared(.init()).link
        plans.paste("Vamos el domingo:\n\(link) a las 7")
        XCTAssertNotNil(plans.arrived)
        XCTAssertNil(plans.importError)
        plans.arrivedShown()
        plans.paste("Es esta (\(link)). ¿Vamos?")
        XCTAssertNotNil(plans.arrived, "the end of a sentence is not part of the link")
        plans.arrivedShown()
        for nothing in ["", "Vamos el domingo", "https://example.com/r/#abc"] {
            plans.paste(nothing)
            XCTAssertNil(plans.arrived)
            XCTAssertEqual(plans.importError, PlanWords(env.model.core.language).noRouteThere)
        }
        plans.paste(String(link.dropLast(5)))
        XCTAssertEqual(plans.importError, PlanWords(env.model.core.language).unreadableRoute)
    }

    func testAFileOpenedFromAnotherApp() async throws {
        let env = env(), plans = env.model.plans
        let sent = try await own(env).shared(.init(includesNotes: true)), file = try plans.exportRoute(sent)
        let copy = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".roadtrip")
        try FileManager.default.copyItem(at: file.url, to: copy)
        XCTAssertNil(env.model.handleOpenURL(copy))
        XCTAssertEqual(try XCTUnwrap(plans.open(try XCTUnwrap(plans.arrived))).received, sent)
        // The same through «Traer una ruta».
        plans.arrivedShown()
        XCTAssertNil(plans.bring(try sent.file(), fileName: "sin-extension"))
        XCTAssertNotNil(plans.arrived)
        XCTAssertNil(plans.importError)
    }
}
