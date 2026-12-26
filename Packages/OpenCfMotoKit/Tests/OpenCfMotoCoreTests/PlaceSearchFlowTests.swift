// SPDX-License-Identifier: AGPL-3.0-or-later
// The place search end to end over a fake web (navigation-dash.md §7.7). Every place here is made up.

import XCTest
@testable import OpenCfMotoCore

final class PlaceSearchFlowTests: XCTestCase {
    private let rider = GeoPoint(lat: 4.60, lon: -74.05)

    private static func photon(_ features: [(name: String, type: String, lat: Double, lon: Double, state: String, country: String)]) -> HTTPResponse {
        let f = features.map {
            #"{"geometry":{"coordinates":[\#($0.lon),\#($0.lat)]},"properties":{"osm_value":"\#($0.type)","name":"\#($0.name)","state":"\#($0.state)","country":"\#($0.country)"}}"#
        }
        return .navOK(Data(#"{"features":[\#(f.joined(separator: ","))]}"#.utf8))
    }

    private static func overpass(_ e: [(name: String, lat: Double, lon: Double)]) -> HTTPResponse {
        let f = e.map { #"{"type":"node","lat":\#($0.lat),"lon":\#($0.lon),"tags":{"name":"\#($0.name)"}}"# }
        return .navOK(Data(#"{"elements":[\#(f.joined(separator: ","))]}"#.utf8))
    }

    private static let town = (name: "Valle Dorado", type: "town", lat: 5.10, lon: -74.60, state: "Provincia Sur", country: "País")

    /// The town's stations come out, not one 120 km away; the town itself is not a station.
    func testKindInATown() async throws {
        let c = NavFakeHTTPClient { r in
            if r.url.host == "overpass-api.de" {
                let q = r.navBodyText.removingPercentEncoding ?? ""
                XCTAssertTrue(q.contains("5.1,-74.6"), q)
                return Self.overpass([("Estación Norte", 5.101, -74.601), ("Terpel La Curva", 5.12, -74.61)])
            }
            return Self.photon([Self.town, ("EDS Valle Dorado", "fuel", 5.13, -74.62, "Provincia Sur", "País"),
                                ("Calle Valle Dorado", "residential", 4.61, -74.06, "Capital", "País")])
        }
        let search = PlaceSearch(http: c)
        let all = try await search.search("EDS Valle Dorado", near: rider)
        XCTAssertEqual(all.map(\.name), ["EDS Valle Dorado", "Estación Norte", "Terpel La Curva"])
        let brand = try await search.search("terpel en valle dorado", near: rider)
        XCTAssertEqual(brand.map(\.name), ["Terpel La Curva"])
    }

    /// «Mirador de la Laguna» is a name; the town called like that is on another continent.
    func testAFarTownIsNotTheOneMeant() async throws {
        let c = NavFakeHTTPClient { r in
            if r.url.host == "overpass-api.de" { XCTFail("asked around a far town"); return HTTPResponse(status: 500) }
            return Self.photon([("Laguna Verde", "town", 41.0, 2.0, "Costa", "Otro País"),
                                ("Mirador de la Laguna Verde", "viewpoint", 4.70, -74.10, "Capital", "País")])
        }
        let got = try await PlaceSearch(http: c).search("Mirador de la Laguna Verde", near: rider)
        XCTAssertEqual(got.map(\.name), ["Mirador de la Laguna Verde"])
    }

    func testAKindAloneIsAroundTheRiderOrAlongTheRoad() async throws {
        let c = NavFakeHTTPClient { r in
            guard r.url.host == "overpass-api.de" else { XCTFail("no name to look for"); return HTTPResponse(status: 500) }
            return Self.overpass([("Estación Norte", 4.61, -74.05)])
        }
        let search = PlaceSearch(http: c)
        let here = try await search.search("gasolinera", near: rider)
        XCTAssertEqual(here.map(\.name), ["Estación Norte"])
        XCTAssertEqual(here.first?.category, "fuel")
        let line = [TrackPoint(lat: 4.6, lon: -74.05), TrackPoint(lat: 5.1, lon: -74.6)]
        let area = SearchArea(near: rider, road: RefuelRoute(Route(points: line, distanceM: 90_000, durationSec: 5_400)))
        let onRoad = try await search.search("gasolinera", near: nil, in: area)
        XCTAssertEqual(onRoad.map(\.name), ["Estación Norte"])
        let q = c.requests.last?.navBodyText.removingPercentEncoding ?? ""
        XCTAssertTrue(q.contains("(around:2000,4.6,-74.05,5.1,-74.6)"), q)
        XCTAssertEqual(c.requests.count, 2, "the road is another question, not the cached one")
    }

    /// The nearest stations are of another brand: the search goes on, farther.
    func testABrandIsLookedForFartherThanTheNearestStations() async throws {
        let c = NavFakeHTTPClient { r in
            let q = r.navBodyText.removingPercentEncoding ?? ""
            return Self.overpass(q.contains("around:6000,") ? [("Estación Norte", 4.61, -74.05)]
                                 : [("Estación Norte", 4.61, -74.05), ("Terpel La Curva", 4.70, -74.05)])
        }
        let got = try await PlaceSearch(http: c).search("Terpel", near: rider)
        XCTAssertEqual(got.map(\.name), ["Terpel La Curva"])
        XCTAssertEqual(c.requests.count, 2)
    }

    /// One of the two questions to Photon hangs: the other's answer counts, and Nominatim is not asked.
    func testOneHangingQuestionDoesNotLoseTheOther() async throws {
        let c = NavFakeHTTPClient { r in
            if r.url.host == "nominatim.openstreetmap.org" { XCTFail("not needed"); return HTTPResponse(status: 500) }
            XCTAssertLessThanOrEqual(r.timeout, 8)
            if r.url.absoluteString.contains("osm_tag=place:town") { throw HTTPClientError.timeout }
            return Self.photon([("Laguna Verde", "reservoir", 5.0, -73.9, "Provincia Sur", "País")])
        }
        let got = try await PlaceSearch(http: c).search("Laguna Verde", near: rider)
        XCTAssertEqual(got.map(\.name), ["Laguna Verde"])
    }

    /// Around the rider only banks with one of the words: the bridge 280 km away is asked for without a position.
    func testAFamousPlaceFarAway() async throws {
        let c = NavFakeHTTPClient { r in
            let url = r.url.absoluteString
            if url.contains("osm_tag=") { return Self.photon([]) }
            return url.contains("&lat=") ? Self.photon([("Puente Viejo", "yes", 4.70, -74.20, "Sabana del Lago", "País"), ("Banco del Lago", "bank", 4.61, -74.06, "Capital", "País")])
                : Self.photon([("Puente del Lago", "attraction", 6.6, -75.8, "Provincia Norte", "País"), ("Puente del Lago", "attraction", 45, 9, "Norte", "Otro País")])
        }
        let search = PlaceSearch(http: c), got = try await search.search("Puente del Lago", near: rider)
        XCTAssertEqual(got.map(\.name).first, "Puente del Lago")
        XCTAssertEqual(Set(got.map(\.name)), ["Puente del Lago", "Puente Viejo", "Banco del Lago"], "a word of the address is not one of the name")
        XCTAssertEqual(got.first?.lat, 6.6)
        XCTAssertEqual(c.requests.count, 3)
        _ = try await search.search("Banco del Lago", near: rider)
        XCTAssertEqual(c.requests.count, 5, "found here: nothing else is asked")
    }

    /// Photon turns one question away for a moment (503). And a kind in a town takes few questions: the town by name
    /// (two), the kind called like it (one) and the places themselves (one).
    func testFewQuestionsAndPhotonAskedAgain() async throws {
        let turns = NavCounter()
        let c = NavFakeHTTPClient { r in
            if r.url.host == "overpass-api.de" { return Self.overpass([("Estación Norte", 5.101, -74.601)]) }
            return Self.photon([Self.town])
        }
        let got = try await PlaceSearch(http: c, busyRetryS: [0]).search("EDS Valle Dorado", near: rider)
        XCTAssertEqual(got.map(\.name), ["Estación Norte"])
        XCTAssertEqual(c.requests.count, 4)
        let busy = NavFakeHTTPClient { _ in turns.next() <= 2 ? HTTPResponse(status: 503) : Self.photon([Self.town]) }
        let town = try await PlaceSearch(http: busy, busyRetryS: [0]).search("Valle Dorado", near: rider)
        XCTAssertEqual(town.map(\.name), ["Valle Dorado"])
        XCTAssertTrue(busy.requests.allSatisfy { $0.url.host == "photon.komoot.io" })
    }

    /// Photon down: Nominatim gets the names of the signs, and the words that tell when it wants every one of them.
    func testNominatimWithoutTheSmallWords() async throws {
        let c = NavFakeHTTPClient { r in
            guard r.url.host == "nominatim.openstreetmap.org" else { throw HTTPClientError.noNetwork }
            XCTAssertEqual(r.headers["Accept-Language"], "und")
            guard r.url.absoluteString.contains("q=Laguna+Alto&") else { return .navOK(Data("[]".utf8)) }
            return .navOK(Data(#"[{"lat":"4.9","lon":"-74.1","name":"Laguna de Alto","type":"reservoir","display_name":"Laguna de Alto, País","importance":0.2}]"#.utf8))
        }
        let got = try await PlaceSearch(http: c).search("Laguna del Alto", near: rider)
        XCTAssertEqual(got.map(\.name), ["Laguna de Alto"])
    }

    /// Hung once: asked again. Hung twice: that is enough waiting.
    func testAHungServiceIsAskedOnceMore() async throws {
        let turns = NavCounter()
        let c = NavFakeHTTPClient { r in
            XCTAssertLessThanOrEqual(r.timeout, 12)
            if turns.next() == 1 { throw HTTPClientError.timeout }
            return Self.overpass([("Estación Norte", 4.61, -74.05)])
        }
        let got = try await PlaceSearch(http: c, busyRetryS: [0, 0]).search("gasolinera", near: rider)
        XCTAssertEqual(got.count, 1)
        let dead = NavFakeHTTPClient { _ in throw HTTPClientError.timeout }
        _ = try? await PlaceSearch(http: dead, busyRetryS: [0, 0]).search("gasolinera", near: rider)
        XCTAssertEqual(dead.requests.count, 2)
    }

    func testABusyServiceIsAskedAgain() async throws {
        let turns = NavCounter()
        let c = NavFakeHTTPClient { r in
            guard r.url.host == "overpass-api.de" else { return Self.photon([Self.town]) }
            switch turns.next() {
            case 1: return HTTPResponse(status: 429)
            case 2: throw HTTPClientError.noNetwork
            default: return Self.overpass([("Estación Norte", 4.61, -74.05)])
            }
        }
        let got = try await PlaceSearch(http: c, busyRetryS: [0, 0]).search("gasolinera", near: rider)
        XCTAssertEqual(got.map(\.name), ["Estación Norte"])
        XCTAssertEqual(c.requests.count, 3)
        // Busy to the end: an error, never «nothing there»; a hotel found by its name is still shown.
        let busy = NavFakeHTTPClient { r in
            guard r.url.host == "overpass-api.de" else { return Self.photon([Self.town, ("Hotel Valle Dorado", "hotel", 5.1, -74.6, "Provincia Sur", "País")]) }
            return HTTPResponse(status: 429)
        }
        let search = PlaceSearch(http: busy, busyRetryS: [0])
        do {
            _ = try await search.search("gasolinera en Valle Dorado", near: rider)
            XCTFail("said nothing about being busy")
        } catch { XCTAssertTrue(PlaceSearch.isBusy(error)) }
        let hotel = try await search.search("Hotel Valle Dorado", near: rider)
        XCTAssertEqual(hotel.map(\.name), ["Hotel Valle Dorado"])
        // Not a matter of waiting.
        let refused = NavFakeHTTPClient { _ in HTTPResponse(status: 400) }
        _ = try? await PlaceSearch(http: refused, busyRetryS: [0, 0]).search("gasolinera", near: rider)
        XCTAssertEqual(refused.requests.count, 1)
    }

    /// The town, not the middle of its municipality; the park, not the bus stop called like it.
    func testTheTownAndThePark() {
        func sp(_ n: String, _ type: String, _ lat: Double) -> PlaceSearch.ScoredPlace {
            .init(place: Place(name: n, lat: lat, lon: -74.05, category: type, subtitle: "Provincia Sur"), type: type, importance: 0.1, nameMatch: n)
        }
        XCTAssertEqual(PlaceSearch.rank([sp("Valle Dorado", "administrative", 4.70), sp("Valle Dorado", "town", 4.73), sp("Valle Dorado", "administrative", 6.4)],
                                        query: "valle dorado", near: rider).map(\.lat), [4.73, 6.4])
        XCTAssertEqual(PlaceSearch.rank([sp("Parque del Alto", "bus_station", 4.61), sp("Parque Metropolitano del Alto", "park", 4.62)],
                                        query: "parque del alto", near: rider).map(\.category), ["park", "bus_station"])
    }

    /// A neighbourhood nobody has mapped: nothing, instead of towns abroad that share one word.
    func testPartialMatchesAbroadAreDropped() async throws {
        let c = NavFakeHTTPClient { r in
            if r.url.host == "nominatim.openstreetmap.org" { return .navOK(Data("[]".utf8)) }
            return Self.photon([("Altos del Mar", "municipality", 14.0, -87.0, "Costa", "Otro País"),
                                ("Altos", "city", 19.0, -99.0, "Centro", "Tercer País")])
        }
        let got = try await PlaceSearch(http: c).search("Altos de Quebrada Honda", near: rider)
        XCTAssertEqual(got, [])
    }

    func testTheWordsDecideAndNearerWins() {
        func sp(_ n: String, _ type: String, _ lat: Double, _ address: String) -> PlaceSearch.ScoredPlace {
            .init(place: Place(name: n, lat: lat, lon: -74.05, category: type, subtitle: address), type: type, importance: 0.5, nameMatch: n)
        }
        let got = PlaceSearch.rank([sp("Villa Curva", "municipality", 8.9, "Norte, País"), sp("Café La Curva", "cafe", 4.9, "Valle Dorado, País"),
                                    sp("Café La Curva", "cafe", 4.61, "Capital, País"), sp("Cafe la curva", "cafe", 4.6101, "Capital, País"),
                                    sp("Café La Curva", "cafe", 45, "Otro País")], query: "cafe la curva", near: rider)
        XCTAssertEqual(got.map(\.lat), [4.61, 4.9])
        XCTAssertEqual(got.map(\.subtitle), ["Capital", "Valle Dorado"], "their own country is not written")
        // One letter wrong, and a word of the address.
        XCTAssertEqual(PlaceSearch.rank([sp("Mirador del Alto", "viewpoint", 4.8, "Valle Dorado, País")], query: "miradr alto dorado",
                                        near: rider).count, 1)
    }

    func testPointsAndLinks() async throws {
        let far = "https://www.google.com/maps/place/Mirador+del+Alto/data=!3d4.7!4d-74.1"
        let c = NavFakeHTTPClient { r in
            switch r.url.absoluteString {
            case "https://maps.app.goo.gl/one": return HTTPResponse(status: 200, url: URL(string: far))
            case "https://maps.app.goo.gl/two": return HTTPResponse(status: 302, headers: ["location": far])
            case "https://maps.app.goo.gl/none": return HTTPResponse(status: 302, headers: ["location": "https://example.com/"])
            case "https://example.com/": return HTTPResponse(status: 200)
            default: return Self.photon([Self.town])
            }
        }
        let search = PlaceSearch(http: c)
        let typed = try await search.search("4.7, -74.1", near: nil)
        XCTAssertEqual(typed, [Place(name: "4.70000, -74.10000", lat: 4.7, lon: -74.1, category: "point")])
        XCTAssertTrue(c.requests.isEmpty, "a point is asked to nobody")
        for link in ["one", "two"] {
            let got = try await search.search("https://maps.app.goo.gl/\(link)", near: rider)
            XCTAssertEqual(got, [Place(name: "Mirador del Alto", lat: 4.7, lon: -74.1, category: "point", subtitle: "4.70000, -74.10000")], link)
        }
        let nothing = try await search.search("https://maps.app.goo.gl/none", near: rider)
        XCTAssertEqual(nothing, [])
        // The end of a plus code is read from the town written with it.
        let code = try await search.search("49QC+2V Valle Dorado", near: rider)
        XCTAssertEqual(code.count, 1)
        XCTAssertEqual(code.first?.lat ?? 0, 5.10, accuracy: 0.6)
        XCTAssertEqual(code.first?.lon ?? 0, -74.60, accuracy: 0.6)
    }
}

/// Counts the calls of a fake answer.
private final class NavCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var n = 0
    func next() -> Int { lock.withLock { n += 1; return n } }
}

final class SearchAreaTests: XCTestCase {
    private let out = [TrackPoint(lat: 4.6, lon: -74.0), TrackPoint(lat: 4.8, lon: -74.0), TrackPoint(lat: 5.0, lon: -74.0)]

    private func area(_ points: [TrackPoint]) -> SearchArea {
        SearchArea(road: RefuelRoute(Route(points: points, distanceM: GeoMath.pathLength(points), durationSec: 3_600)))
    }

    func testWhereTheRoadPasses() throws {
        let a = area(out)
        XCTAssertEqual(try XCTUnwrap(a.alongM(GeoPoint(lat: 4.7, lon: -74.005))), 11_120, accuracy: 60)
        XCTAssertNil(a.alongM(GeoPoint(lat: 4.7, lon: -74.05)), "5 km off is a detour")
        XCTAssertNil(SearchArea(near: GeoPoint(lat: 4.7, lon: -74)).alongM(GeoPoint(lat: 4.7, lon: -74)))
        // Out and back: the first pass, though the way back is a few metres nearer.
        let back = out.reversed().map { TrackPoint(lat: $0.lat, lon: $0.lon + 0.0001) }
        XCTAssertEqual(try XCTUnwrap(area(out + back).alongM(GeoPoint(lat: 4.7, lon: -73.999))), 11_120, accuracy: 60)
    }

    func testBesideTheRoadInRidingOrder() {
        let places = [Place(name: "C", lat: 4.95, lon: -74.001), Place(name: "Lejos", lat: 4.7, lon: -74.1), Place(name: "A", lat: 4.62, lon: -74.0),
                      Place(name: "B", lat: 4.8, lon: -73.999)]
        XCTAssertEqual(area(out).beside(places).map(\.name), ["A", "B", "C"])
    }

    /// A city with 100 stations at the start: the ten of the rest of the road are all there.
    func testACityAtTheStartDoesNotUseUpTheList() {
        let city = (0 ..< 100).map { Place(name: "Ciudad \($0)", lat: 4.6 + Double($0) * 0.0002, lon: -74.0) }
        let rest = (1 ... 10).map { Place(name: "Vía \($0)", lat: 4.64 + Double($0) * 0.035, lon: -74.0) }
        let a = area(out), got = a.beside(city + rest, limit: 40)
        XCTAssertEqual(got.count, 40)
        XCTAssertEqual(got.filter { $0.name.hasPrefix("Vía") }.map(\.name), rest.map(\.name))
        let at = got.compactMap { a.alongM($0.point) }
        XCTAssertEqual(at, at.sorted(), "riding order")
        XCTAssertEqual(a.beside(city, limit: 100).count, 100, "all of them when they fit")
        XCTAssertEqual(a.beside(city + rest, limit: 1).count, 1)
    }
}
