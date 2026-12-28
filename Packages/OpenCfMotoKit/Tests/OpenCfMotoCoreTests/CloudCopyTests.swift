// SPDX-License-Identifier: AGPL-3.0-or-later
// What the copy in iCloud holds, what it never holds, and how it joins what the phone has (docs/spec/rutas.md §13).
import Foundation
import XCTest
@testable import OpenCfMotoCore

final class CloudCopyTests: XCTestCase {
    private let lagoon = Place(name: "Laguna Verde", lat: 4.98, lon: -73.77, category: "water")
    private let cafe = Place(name: "Café La Curva", lat: 4.90, lon: -73.90, category: "cafe")

    private func route(_ name: String, draft: Bool = false, updatedAt: Double = 1_000, party: [BikeCard] = []) -> PlannedRoute {
        PlannedRoute(name: name, stops: [PlannedStop(place: lagoon)], isDraft: draft, createdAt: 900, updatedAt: updatedAt,
                     outline: PlanOutline(distanceM: 84_000, durationSec: 5_400, points: [GeoPoint(lat: 4.9, lon: -73.9), GeoPoint(lat: 4.98, lon: -73.77)]), party: party)
    }

    private func bike(_ entries: Int = 2, tag: Int = 7) -> CloudCopy.Bike {
        var odo = FuelOdometerState()
        odo.totalKm = 500
        odo.gapsMs = [5]
        odo.openBlindSinceMs = 9
        let log = RefuelLog(entries: (0..<entries).map { RefuelEntry(id: "e\($0)", atMs: Int64($0), kind: $0 == 0 ? .level : .full, odometerKm: Double($0) * 100) })
        return CloudCopy.Bike(tag: tag, name: "Mi 450MT", profile: .manual(nowMs: 0), load: RideLoad(passenger: true), log: log, odometer: odo)
    }

    private func copy(routes: [PlannedRoute] = [], bikes: [CloudCopy.Bike] = []) -> CloudCopy {
        CloudCopy(savedAt: 1_793_000_000.25, routes: routes, home: cafe, favorites: [lagoon], markers: [], bikes: bikes)
    }

    func testWrittenAndReadTheSame() throws {
        let c = copy(routes: [route("Laguna"), route("Café")], bikes: [bike()])
        let data = try XCTUnwrap(c.data())
        XCTAssertEqual(CloudCopy.read(data), .copy(c))
        XCTAssertEqual(c.counts, .init(routes: 2, places: 2, bikes: 1, refuels: 1), "correcting the level is not a refuel")
        XCTAssertFalse(copy().counts.isEmpty)
        XCTAssertTrue(CloudCopy(savedAt: 1, routes: [], home: nil, favorites: [], markers: [], bikes: []).counts.isEmpty)
    }

    func testDraftsAndTheGroupStayOut() throws {
        let card = try XCTUnwrap(BikeCard(name: "CB 190R", rangeKm: 280))
        let c = copy(routes: [route("Laguna", party: [card]), route("A medias", draft: true)])
        XCTAssertEqual(c.routes.map(\.name), ["Laguna"])
        XCTAssertEqual(c.routes.first?.party.count, 0)
    }

    func testABikeIsKnownWithoutItsKeyOrItsNetwork() throws {
        let ssid = "CFMOTO-b0b0b0"
        XCTAssertEqual(CloudCopy.tag(ssid: ssid), CloudCopy.tag(ssid: ssid))
        XCTAssertNotEqual(CloudCopy.tag(ssid: ssid), CloudCopy.tag(ssid: "CFMOTO-b0b0b1"))
        XCTAssertTrue((0...0xFFFF).contains(CloudCopy.tag(ssid: ssid)))
        // Neither where the counter was last, nor a spell it did not see.
        let b = bike()
        XCTAssertNil(b.odometer.last)
        XCTAssertNil(b.odometer.openBlindSinceMs)
        XCTAssertEqual(b.odometer.totalKm, 500)
        XCTAssertFalse(copy(bikes: [.init(tag: 1, name: "Nueva", profile: nil, load: nil, log: RefuelLog(), odometer: .init())]).bikes.contains { $0.tag == 1 })
    }

    func testABadEntryDoesNotTakeTheOthersAndANewerCopyIsSaid() throws {
        let data = try XCTUnwrap(copy(routes: [route("Laguna")]).data())
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        json["routes"] = (json["routes"] as! [Any]) + [["nada": 1]]
        guard case .copy(let c) = CloudCopy.read(try JSONSerialization.data(withJSONObject: json)) else { return XCTFail("unreadable") }
        XCTAssertEqual(c.routes.map(\.name), ["Laguna"])
        json["v"] = 99
        XCTAssertEqual(CloudCopy.read(try JSONSerialization.data(withJSONObject: json)), .newer)
        XCTAssertEqual(CloudCopy.read(Data("hola".utf8)), .unreadable)
    }

    func testLighterKeepsTheRoutesAndTheLastRefuels() {
        let c = copy(routes: [route("Laguna")], bikes: [bike(300)]).lighter()
        XCTAssertNil(c.routes.first?.outline)
        XCTAssertEqual(c.routes.first?.stops.count, 1)
        XCTAssertEqual(c.bikes.first?.log.entries.count, 200)
        XCTAssertEqual(c.bikes.first?.log.entries.last?.id, "e299")
    }

    func testJoiningAddsAndNeverTakesAway() throws {
        let card = try XCTUnwrap(BikeCard(name: "CB 190R", rangeKm: 280))
        var mine = route("Laguna", updatedAt: 1_000, party: [card])
        let only = route("Solo aquí")
        var later = mine
        later.name = "Laguna y café"; later.updatedAt = 2_000; later.party = []; later.outline = nil
        let new = route("Páramo")
        let r = CloudCopy.newRoutes([later, new], over: [mine, only])
        XCTAssertEqual(r.map(\.name), ["Laguna y café", "Páramo"])
        XCTAssertEqual(r.first?.party, [card])
        XCTAssertNotNil(r.first?.outline)
        mine.updatedAt = 3_000
        XCTAssertEqual(CloudCopy.newRoutes([later], over: [mine]), [], "changed later here")
        XCTAssertEqual(CloudCopy.joined([lagoon, cafe], with: [cafe]).map(\.name), ["Café La Curva", "Laguna Verde"])
    }

    func testMergeWritesOnceAndKeepsTheRest() {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = PlannedRouteStore(directory: dir)
        store.save(route("Solo aquí"))
        let told = Locked(0)
        store.onChange { told.withLock { $0 += 1 } }
        XCTAssertTrue(store.merge([route("Laguna"), route("Páramo")]))
        XCTAssertEqual(told.current, 1)
        XCTAssertEqual(PlannedRouteStore(directory: dir).all().map(\.name), ["Solo aquí", "Laguna", "Páramo"])
    }
}
