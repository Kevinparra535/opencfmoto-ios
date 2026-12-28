// SPDX-License-Identifier: AGPL-3.0-or-later
// A route inside a link, a code or a file (docs/spec/rutas.md, «Compartir una ruta»): it comes back whole, a damaged one
// never comes in, and the home stays out unless the rider says so.
import XCTest
@testable import OpenCfMotoCore

final class RouteShareTests: XCTestCase {
    private let home = Place(name: "Mi casa de verdad", lat: 4.6097, lon: -74.0817)

    private func plan(start: PlanStart = .home, roundTrip: Bool = true) -> PlannedRoute {
        PlannedRoute(name: "Domingo de páramo", start: start, departAt: 1_900_000_000, stops: [
            PlannedStop(place: Place(name: "Café La Curva", lat: 4.7101, lon: -73.9702, category: "cafe"), kind: .food, stayMin: 45),
            PlannedStop(place: Place(name: "Estación Norte", lat: 4.8203, lon: -73.9011, category: "fuel"), kind: .fuel),
            PlannedStop(place: Place(name: "Mirador del Alto", lat: 4.9011, lon: -73.8504), kind: .photo, stayMin: 25,
                        note: "El parqueo de motos queda detrás de la tienda"),
            PlannedStop(place: Place(name: "Posada del Río", lat: 5.0201, lon: -73.7003), kind: .sleep, leaveMin: 7 * 60 + 30, isSuggested: true),
        ], roundTrip: roundTrip, avoidHighways: true, curvy: true, dayHours: 4.5, createdAt: 1)
    }

    private func shared(_ p: PlannedRoute, hides: Bool = true, notes: Bool = false) -> SharedRoute {
        SharedRoute(p, home: home, timeline: nil, options: .init(hidesHome: hides, includesNotes: notes), startName: "Punto de salida")
    }

    func testTheHomeStaysOutUnlessTheRiderSaysSo() throws {
        let hidden = shared(plan())
        XCTAssertNil(hidden.start)
        XCTAssertFalse(hidden.roundTrip, "there is nowhere to go back to")
        XCTAssertEqual(hidden.stops.map(\.name), ["Café La Curva", "Estación Norte", "Mirador del Alto", "Posada del Río"])
        for text in [String(decoding: try hidden.file(), as: UTF8.self), hidden.gpx(road: nil)] {
            XCTAssertFalse(text.contains("4.6097") || text.contains("casa"), text)
        }
        let open = shared(plan(), hides: false)
        XCTAssertEqual(open.start?.point, home.point)
        XCTAssertEqual(open.start?.name, "Punto de salida", "never by its name")
        XCTAssertTrue(open.roundTrip)

        // It is also the home when it was put as a place or as a stop.
        var p = plan(start: .place(Place(name: "Donde vivo", lat: home.lat + 0.0005, lon: home.lon)), roundTrip: false)
        p.add(home)
        XCTAssertEqual(shared(p).stops.count, 4)
        XCTAssertNil(shared(p).start)
        XCTAssertEqual(shared(p, hides: false).stops.last?.name, "Punto de salida")
        // Another start is part of the route.
        let from = shared(plan(start: .place(Place(name: "Valle Dorado", lat: 4.5, lon: -74.2))))
        XCTAssertEqual(from.start?.name, "Valle Dorado")
        XCTAssertTrue(from.roundTrip)
        // «Donde estoy» is nobody's business.
        XCTAssertNil(shared(plan(start: .here), hides: false).start)
    }

    func testNotesOnlyWhenAsked() {
        XCTAssertTrue(shared(plan()).stops.allSatisfy(\.note.isEmpty))
        XCTAssertEqual(shared(plan(), notes: true).stops[2].note, "El parqueo de motos queda detrás de la tienda")
    }

    func testTheOtherPhoneGetsTheSamePlan() throws {
        let sent = shared(plan(start: .place(Place(name: "Valle Dorado", lat: 4.5, lon: -74.2))), notes: true)
        let got = try XCTUnwrap(SharedRoute(link: sent.link)).plan(now: 77)
        XCTAssertEqual(got.name, "Domingo de páramo")
        XCTAssertEqual(got.stops.map(\.kind), [.food, .fuel, .photo, .sleep])
        XCTAssertEqual(got.stops.map(\.stayMin), [45, 10, 25, 600])
        XCTAssertEqual(got.stops[3].leavesAtMin, 450)
        XCTAssertEqual(got.stops[2].note, "El parqueo de motos queda detrás de la tienda")
        XCTAssertEqual(got.options().avoids, [.motorway])
        XCTAssertTrue(got.curvy && got.roundTrip)
        XCTAssertEqual(got.dayHours, 4.5)
        XCTAssertNil(got.departAt)
        XCTAssertNil(got.load)
        XCTAssertEqual(got.timesRidden, 0)
        XCTAssertNil(got.stops[3].isSuggested, "who gives it chose that place")
        for (a, b) in zip(got.stops, plan().stops) { XCTAssertLessThan(GeoMath.haversineM(a.place.point, b.place.point), 1.5) }
        XCTAssertLessThan(sent.link.count, 420)
        XCTAssertNotNil(sent.code)
    }

    /// Hundreds of routes, there and back.
    func testAnyRouteComesBackWhole() throws {
        var g = SystemRandomNumberGenerator()
        let letters = Array("abcdefghijklmnñopqrstuvwxyzáéíóúABCÑ 0123456789,.-/#&<>\"'🏍️🌧中")
        func word(_ n: ClosedRange<Int>) -> String { String((0 ..< Int.random(in: n, using: &g)).map { _ in letters.randomElement(using: &g)! }) }
        func point() -> GeoPoint {
            GeoPoint(lat: Double(Int.random(in: -8_900_000 ... 8_900_000, using: &g)) / 1e5, lon: Double(Int.random(in: -17_999_999 ... 17_999_999, using: &g)) / 1e5)
        }
        for _ in 0 ..< 600 {
            let n = Int.random(in: 1 ... PlannedRoute.maxTotalStops, using: &g)
            let stops = (0 ..< n).map { _ -> PlannedStop in
                let p = point(), kind = PlanStopKind.allCases.randomElement(using: &g)!
                return PlannedStop(place: Place(name: word(0 ... 80), lat: p.lat, lon: p.lon), kind: kind,
                                   stayMin: Bool.random(using: &g) ? nil : Int.random(in: 0 ... 1440, using: &g),
                                   note: Bool.random(using: &g) ? "" : word(1 ... 280), leaveMin: kind == .sleep ? Int.random(in: 0 ... 1439, using: &g) : nil)
            }
            let q = point()
            let p = PlannedRoute(name: word(0 ... 60), start: Bool.random(using: &g) ? .here : .place(Place(name: word(0 ... 80), lat: q.lat, lon: q.lon)),
                                 stops: stops, roundTrip: Bool.random(using: &g), avoidTolls: Bool.random(using: &g), avoidHighways: Bool.random(using: &g),
                                 avoidFerries: Bool.random(using: &g), avoidUnpaved: Bool.random(using: &g), curvy: Bool.random(using: &g),
                                 dayHours: Bool.random(using: &g) ? nil : Double(Int.random(in: 4 ... 24, using: &g)) / 2, createdAt: 0)
            var r = SharedRoute(p, home: nil, timeline: nil, options: .init(includesNotes: true), startName: "")
            r.km = Int.random(in: 0 ... 9_000, using: &g)
            r.minutes = Int.random(in: 0 ... 9_000, using: &g)
            XCTAssertEqual(SharedRoute(link: r.link), r)
            XCTAssertEqual(SharedRoute(link: "roadtrip://r#" + r.payload), r)
            XCTAssertEqual(SharedRoute(file: try r.file()), r)
        }
    }

    func testADamagedCodeNeverComesIn() {
        let payload = shared(plan(), notes: true).payload, letters = Array("ABCDwxyz0189-_")
        XCTAssertNotNil(SharedRoute(payload: payload))
        for n in 0 ..< payload.count { XCTAssertNil(SharedRoute(payload: String(payload.prefix(n))), "cut at \(n)") }
        var chars = Array(payload)
        for i in chars.indices {
            let old = chars[i]
            for new in letters where new != old {
                chars[i] = new
                // The last letter may carry bits that mean nothing.
                if let r = SharedRoute(payload: String(chars)) { XCTAssertEqual(r, SharedRoute(payload: payload), "letter \(i)") }
            }
            chars[i] = old
        }
        for bad in ["", "#", "====", "AQ", String(repeating: "A", count: 400), String(repeating: "_", count: 70_000)] { XCTAssertNil(SharedRoute(payload: bad)) }
    }

    func testWhatIsALinkOfOurs() {
        XCTAssertEqual(SharedRoute.payload(in: " https://kevinparra535.github.io/opencfmoto-ios/r/#abc \n"), "abc")
        XCTAssertEqual(SharedRoute.payload(in: "HTTPS://KevinParra535.github.io/opencfmoto-ios/r#aBc"), "aBc")
        XCTAssertEqual(SharedRoute.payload(in: "roadtrip://r#x"), "x")
        for other in ["https://example.com/r/#abc", "WIFI:S:x;T:WPA;P:y;;", "geo:4.6,-74.1", "https://kevinparra535.github.io/opencfmoto-ios/",
                      "https://kevinparra535.github.io.example.com/opencfmoto-ios/r/#abc", "roadtrip://r", ""] {
            XCTAssertNil(SharedRoute.payload(in: other), other)
        }
        XCTAssertNil(SharedRoute(link: "roadtrip://r#x"), "ours, and damaged")
    }

    func testTooLongForACodeStillGoesInAFile() throws {
        var p = plan(start: .here)
        for i in 0 ..< 16 { p.stops.append(PlannedStop(place: Place(name: "Parada número \(i) del camino largo", lat: 5 + Double(i) / 10, lon: -73), note: String(repeating: "nota ", count: 20))) }
        let r = shared(p, notes: true)
        XCTAssertNil(r.code)
        XCTAssertEqual(SharedRoute(file: try r.file()), r)
        XCTAssertNotNil(shared(p).code, "without the notes it fits: \(shared(p).link.count)")
    }

    func testAFileOfSomethingElse() throws {
        XCTAssertNil(SharedRoute(file: Data("{}".utf8)))
        XCTAssertNil(SharedRoute(file: Data("{\"format\":\"opencfmoto.settings\",\"version\":1}".utf8)))
        XCTAssertFalse(SharedRoute.looksLikeFile(Data("{\"format\":\"opencfmoto.settings\"}".utf8)))
        let whole = try shared(plan()).file()
        XCTAssertTrue(SharedRoute.looksLikeFile(whole))
        XCTAssertNil(SharedRoute(file: whole.dropLast(20)), "cut short")
        let text = String(decoding: whole, as: UTF8.self)
        XCTAssertNil(SharedRoute(file: Data(text.replacingOccurrences(of: "4.8203", with: "94.8203").utf8)), "not on this planet")
        XCTAssertNil(SharedRoute(file: Data(text.replacingOccurrences(of: "\"version\" : 1", with: "\"version\" : 2").utf8)), "of a newer app")
        for gone in ["departAt", "load", "weight", "timesRidden", "1900000000"] { XCTAssertFalse(text.contains(gone), gone) }
    }

    /// The figures are of what is given away, and the GPX does not lead to the home.
    func testTheWayFromTheHomeIsNotToldInFiguresNorInTheGpx() throws {
        let p = plan(), chain = p.chain(from: home.point)
        var points: [TrackPoint] = []
        for (a, b) in zip(chain, chain.dropFirst()) {
            for k in 0 ..< 10 {
                let f = Double(k) / 10
                points.append(TrackPoint(lat: a.lat + (b.lat - a.lat) * f, lon: a.lon + (b.lon - a.lon) * f))
            }
        }
        points.append(TrackPoint(lat: home.lat, lon: home.lon))
        let stops = p.stops.enumerated().map { i, s in
            PlanTimeline.Stop(id: s.id, leg: .init(distanceM: Double(i + 1) * 10_000, durationSec: Double(i + 1) * 600), alongM: 0, arriveAt: 0, leaveAt: 0)
        }
        let t = PlanTimeline(departAt: 0, stops: stops, returnLeg: .init(distanceM: 90_000, durationSec: 5_400), arriveAt: 0, distanceM: 190_000, ridingSec: 11_400, stayMin: 0, isEstimate: false)
        func give(_ hides: Bool) -> SharedRoute { SharedRoute(p, home: home, timeline: t, options: .init(hidesHome: hides), startName: "S") }
        XCTAssertEqual(give(true).km, 90, "from the first stop to the last")
        XCTAssertEqual(give(true).minutes, 90)
        XCTAssertEqual(give(false).km, 190)
        let road = Route(points: points, distanceM: 190_000, durationSec: 11_400)
        let track = try GpxParser.importTrack(Data(give(true).gpx(road: road).utf8), fileName: "x.gpx")
        XCTAssertEqual(track.points.count, 31)
        XCTAssertLessThan(GeoMath.haversineM(track.points[0].point, p.stops[0].place.point), 2)
        XCTAssertLessThan(GeoMath.haversineM(track.points[30].point, p.stops[3].place.point), 2)
        XCTAssertEqual(track.waypoints.map(\.name), p.stops.map { Optional($0.place.name) })
        XCTAssertEqual(try GpxParser.importTrack(Data(give(false).gpx(road: road).utf8), fileName: "x.gpx").points.count, points.count)
        let bare = try GpxParser.importTrack(Data(give(true).gpx(road: nil).utf8), fileName: "x.gpx")
        XCTAssertEqual(bare.points.count, 4)
    }
}
