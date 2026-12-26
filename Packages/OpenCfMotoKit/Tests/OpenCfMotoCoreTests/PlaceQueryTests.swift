// SPDX-License-Identifier: AGPL-3.0-or-later
// What the rider means by what they typed: points, links, plus codes, kinds and names (navigation-dash.md §7.7).

import XCTest
@testable import OpenCfMotoCore

final class PlaceQueryTests: XCTestCase {
    private func point(_ q: String, file: StaticString = #filePath, line: UInt = #line) -> (GeoPoint, String?)? {
        guard case let .point(p, name) = PlaceQuery(q) else { XCTFail("\(PlaceQuery(q))", file: file, line: line); return nil }
        return (p, name)
    }

    func testCoordinatesAsTheyAreWritten() {
        for q in ["4.6058, -74.0565", "4.6058,-74.0565", "4.6058 -74.0565", "(4.6058, -74.0565)", "4,6058; -74,0565", "4.6058° N, 74.0565° W",
                  "N 4.6058 W 74.0565", "4°36'20.9\"N 74°03'23.4\"W", "4°36'20,9\" N, 74°03'23,4\" O"] {
            guard let (p, name) = point(q) else { continue }
            XCTAssertEqual(p.lat, 4.6058, accuracy: 1e-4, q)
            XCTAssertEqual(p.lon, -74.0565, accuracy: 1e-4, q)
            XCTAssertNil(name, q)
        }
        for q in ["Calle 7 72", "Carrera 7 # 72-41", "Ruta 45", "95, 200", "7 72"] {
            if case .point = PlaceQuery(q) { XCTFail(q) }
        }
    }

    func testMapLinks() {
        let links = [
            ("https://www.google.com/maps/place/Mirador+del+Alto/@4.60,-74.05,17z/data=!3m1!4b1!4m6!3m5!1s0x0:0x0!8m2!3d4.6058!4d-74.0565!16s", "Mirador del Alto"),
            ("https://www.google.com/maps/search/?api=1&query=4.6058%2C-74.0565", nil),
            ("https://maps.google.com/?q=4.6058,-74.0565", nil),
            ("https://www.google.com/maps/@4.6058,-74.0565,15z", nil),
            ("https://www.google.com/maps/search/4.6058,+-74.0565?entry=tts", nil),
            ("https://maps.apple.com/?ll=4.6058,-74.0565&q=Mirador%20del%20Alto", "Mirador del Alto"),
            ("https://maps.apple.com/place?coordinate=4.6058,-74.0565&name=Mirador%20del%20Alto", "Mirador del Alto"),
            ("https://waze.com/ul?ll=4.6058,-74.0565&navigate=yes", nil),
            ("https://www.openstreetmap.org/?mlat=4.6058&mlon=-74.0565#map=15/4.6/-74.0", nil),
            ("https://www.openstreetmap.org/#map=17/4.6058/-74.0565", nil),
            ("https://consent.google.com/m?continue=https%3A%2F%2Fwww.google.com%2Fmaps%3Fq%3D4.6058%2C-74.0565&hl=es", nil),
            ("geo:4.6058,-74.0565", nil),
            ("geo:0,0?q=4.6058,-74.0565(Mirador)", "Mirador"),
            ("Mirador del Alto\nhttps://maps.google.com/?q=4.6058,-74.0565", "Mirador del Alto"),
            ("maps.google.com/?q=4.6058,-74.0565", nil),
        ]
        for (q, expected) in links {
            guard let (p, name) = point(q) else { continue }
            XCTAssertEqual(p.lat, 4.6058, accuracy: 1e-6, q)
            XCTAssertEqual(p.lon, -74.0565, accuracy: 1e-6, q)
            XCTAssertEqual(name, expected, q)
        }
        XCTAssertEqual(PlaceQuery("https://maps.app.goo.gl/AbCd12"), .link(URL(string: "https://maps.app.goo.gl/AbCd12")!, name: nil))
        XCTAssertEqual(PlaceQuery("Café La Curva https://maps.app.goo.gl/AbCd12"),
                       .link(URL(string: "https://maps.app.goo.gl/AbCd12")!, name: "Café La Curva"))
        // Shared from a phone: a name and an address, no point.
        XCTAssertEqual(PlaceQuery("https://maps.google.com?q=Caf%C3%A9+La+Curva,+Valle+Dorado&ftid=0x0:0x0"), .text("Café La Curva, Valle Dorado"))
        // Any other link is not a place.
        XCTAssertEqual(PlaceQuery("https://example.com/maps?q=4.6,-74.0"), .text("https://example.com/maps?q=4.6,-74.0"))
    }

    /// Vectors of the Open Location Code project.
    func testPlusCodes() throws {
        let whole = try XCTUnwrap(point("7FG49QCJ+2V")?.0)
        XCTAssertEqual(whole.lat, 20.3700625, accuracy: 1e-7)
        XCTAssertEqual(whole.lon, 2.7821875, accuracy: 1e-7)
        let finer = try XCTUnwrap(PlusCode.decode("7FG49QCJ+2VX"))
        XCTAssertEqual(finer.lat, 20.3701125, accuracy: 1e-7)
        XCTAssertEqual(finer.lon, 2.782234375, accuracy: 1e-7)
        XCTAssertEqual(PlaceQuery("9QCJ+2VX Valle Dorado"), .plusCode("9QCJ+2VX", town: "Valle Dorado"))
        XCTAssertEqual(PlaceQuery("9qcj+2vx"), .plusCode("9QCJ+2VX", town: nil))
        XCTAssertEqual(PlaceQuery("Café + Pan"), .kind(.cafe, named: nil, town: "Pan"))
        let short = try XCTUnwrap(PlusCode.complete("9QCJ+2VX", near: GeoPoint(lat: 51.3708675, lon: -1.217765625)))
        XCTAssertEqual(short.lat, 51.3701125, accuracy: 1e-7)
        XCTAssertEqual(short.lon, -1.217765625, accuracy: 1e-7)
        // Across the edge of a square: the nearest one, not the one the rider is in.
        let edge = try XCTUnwrap(PlusCode.complete("9QCJ+2VX", near: GeoPoint(lat: 50.98, lon: -0.98)))
        XCTAssertEqual(edge.lat, 51.3701125, accuracy: 1e-7)
        XCTAssertEqual(edge.lon, -1.217765625, accuracy: 1e-7)
    }

    func testKinds() {
        func kind(_ q: String, _ k: PlaceKind, _ named: String? = nil, _ town: String? = nil, line: UInt = #line) {
            XCTAssertEqual(PlaceQuery(q), .kind(k, named: named, town: town), q, line: line)
        }
        for q in ["gasolinera", "Gasolineras", "gasolinera cerca", "gasolineras cerca de mí", "EDS", "estación de servicio", "bomba de gasolina",
                  "gas station", "gas stations near me", "fuel"] { kind(q, .fuel) }
        kind("EDS Valle Dorado", .fuel, nil, "Valle Dorado")
        kind("Estación de servicio en Valle Dorado", .fuel, nil, "Valle Dorado")
        kind("Valle Dorado gasolinera", .fuel, nil, "Valle Dorado")
        kind("Terpel", .fuel, "Terpel")
        kind("EDS Terpel Valle Dorado", .fuel, "Terpel", "Valle Dorado")
        kind("Valle Dorado primax", .fuel, "primax", "Valle Dorado")
        kind("hotel en Valle Dorado", .hotel, nil, "Valle Dorado")
        kind("Miradores", .viewpoint)
        kind("cajero automático", .atm)
        kind("parqueadero cerca", .parking)
        for q in ["Valle Dorado", "Edson", "Cafetal", "Calle de la Bomba Atómica Vieja 3", "Shellharbour"] { XCTAssertEqual(PlaceQuery(q), .text(q)) }
    }
}
