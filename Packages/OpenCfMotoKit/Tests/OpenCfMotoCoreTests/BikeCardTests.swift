// SPDX-License-Identifier: AGPL-3.0-or-later
import XCTest
@testable import OpenCfMotoCore

final class BikeCardTests: XCTestCase {
    private func card(_ name: String, _ km: Double, _ load: RideLoad = .solo, measured: Bool = false) -> BikeCard {
        BikeCard(name: name, rangeKm: km, load: load, isMeasured: measured)!
    }

    func testItComesBackFromItsLinkAsItWas() throws {
        for load in RideLoad.all {
            for measured in [true, false] {
                let c = card("Himalayan 411", 370.9, load, measured: measured)
                XCTAssertEqual(c.rangeKm, 370, "rounded down: the group counts on it")
                let back = try XCTUnwrap(BikeCard(link: c.link))
                XCTAssertTrue(back.isLike(c))
                XCTAssertNotEqual(back.id, c.id, "the id stays in the phone")
                XCTAssertTrue(try XCTUnwrap(BikeCard(link: "roadtrip://m#" + c.payload)).isLike(c))
            }
        }
    }

    func testALinkMayComeInsideASentenceEnd() throws {
        let c = card("450CL-C", 200)
        XCTAssertTrue(try XCTUnwrap(BikeCard(link: " " + c.link + ".\n")).isLike(c))
        XCTAssertTrue(try XCTUnwrap(BikeCard(link: c.link.replacingOccurrences(of: "/m/#", with: "/m#"))).isLike(c))
    }

    func testItIsShortEnoughForACoarseCode() {
        XCTAssertLessThan(card(String(repeating: "Ñ", count: 60), 1_500, RideLoad(passenger: true, luggage: true)).link.utf8.count, 200)
        XCTAssertLessThan(card("Himalayan 411", 370).link.utf8.count, 90)
    }

    func testACardIsNotARouteNorTheOtherWayRound() {
        let c = card("450MT", 300)
        XCTAssertNil(SharedRoute.payload(in: c.link), "a card says nothing of a broken route")
        XCTAssertNil(SharedRoute.payload(in: "roadtrip://m#" + c.payload))
        XCTAssertNil(SharedRoute(payload: c.payload))
        let route = SharedRoute(PlannedRoute(stops: [PlannedStop(place: Place(name: "Laguna Verde", lat: 4.9, lon: -73.6))], createdAt: 0),
                                home: nil, timeline: nil, options: .init(), startName: "")
        XCTAssertNil(BikeCard.payload(in: route.link))
        XCTAssertNil(BikeCard.payload(in: "roadtrip://r#" + route.payload))
        XCTAssertNil(BikeCard(payload: route.payload))
        for text in ["", "450MT", "https://example.com/m/#AbC", "roadtrip://mm#AbC", "WIFI:T:WPA;S:x;P:y;;"] { XCTAssertNil(BikeCard.payload(in: text)) }
    }

    func testADamagedOneIsKnownForACardAndNotRead() {
        let link = card("Dominar 400", 308).link
        for cut in 1 ... 6 { XCTAssertNil(BikeCard(link: String(link.dropLast(cut)))) }
        XCTAssertNotNil(BikeCard.payload(in: String(link.dropLast(3))), "it is still a card: the app says it could not read it")
        var other = Array(link)
        other[other.count - 6] = other[other.count - 6] == "A" ? "B" : "A"
        XCTAssertNil(BikeCard(link: String(other)))
        XCTAssertNil(BikeCard(link: BikeCard.page + "#"))
        XCTAssertNil(BikeCard(payload: String(repeating: "A", count: 5_000)))
    }

    func testARangeThatCannotBeIsNoCard() {
        for km in [0, -5, 39.9, 1_501, .nan, .infinity] { XCTAssertNil(BikeCard(name: "X", rangeKm: km), "\(km)") }
        XCTAssertNotNil(BikeCard(name: "", rangeKm: 40))
        // Written by another phone with a range out of this world.
        var w = ShareWriter()
        w.byte(0x4D); w.byte(1); w.byte(0); w.number(90_000); w.text("X", 40)
        XCTAssertNil(BikeCard(payload: w.finished()))
        // Of a newer app.
        var n = ShareWriter()
        n.byte(0x4D); n.byte(2); n.byte(0); n.number(300); n.text("X", 40)
        XCTAssertNil(BikeCard(payload: n.finished()))
    }

    func testTheCatalogueKnowsHowFarItGoesWithWhatItCarries() throws {
        let e = try XCTUnwrap(FuelCatalog.entry(id: "cfmoto-450mt"))
        let solo = try XCTUnwrap(BikeCard(e)), both = try XCTUnwrap(BikeCard(e, load: RideLoad(passenger: true, luggage: true)))
        XCTAssertEqual(solo.name, e.model)
        XCTAssertLessThan(both.rangeKm, solo.rangeKm)
        XCTAssertFalse(solo.isMeasured)
        XCTAssertTrue(FuelCatalog.all.allSatisfy { BikeCard($0, load: RideLoad(passenger: true, luggage: true)) != nil })
    }

    func testThePlanKeepsItsGroupAndSurvivesACardItCannotRead() throws {
        let cards = [card("450CL-C", 200, RideLoad(luggage: true), measured: true), card("", 150)]
        let p = PlannedRoute(stops: [PlannedStop(place: Place(name: "Laguna Verde", lat: 4.9, lon: -73.6))], createdAt: 1, party: cards)
        let data = try JSONEncoder().encode(p)
        XCTAssertEqual(try JSONDecoder().decode(PlannedRoute.self, from: data).party, cards)
        var json = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        json["party"] = [["name": "X", "rangeKm": 3], ["rangeKm": 220], "?", ["name": "sin rango"]] as [Any]
        let read = try JSONDecoder().decode(PlannedRoute.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertEqual(read.party.map(\.rangeKm), [220])
        json["party"] = nil
        XCTAssertEqual(try JSONDecoder().decode(PlannedRoute.self, from: JSONSerialization.data(withJSONObject: json)).party, [])
        XCTAssertEqual(PlannedRoute(createdAt: 0, party: Array(repeating: cards[0], count: 20)).party.count, PlannedRoute.maxParty)
        XCTAssertEqual(p.duplicate(name: "x", now: 2).party, cards, "the same people, another day")
        XCTAssertFalse(SharedRoute(p, home: nil, timeline: nil, options: .init(), startName: "").link.contains("450"))
    }
}
