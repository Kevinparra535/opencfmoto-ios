// Temporary: the app's own search against the real services, around public places.
import XCTest
@testable import OpenCfMotoApple
@testable import OpenCfMotoCore

final class LiveSearchTests: XCTestCase {
    func testLive() async throws {
        let http = SystemHTTPClient(), search = PlaceSearch(http: http)
        let near = GeoPoint(lat: 4.6058, lon: -74.0565) // Monserrate, a public landmark
        for q in ["EDS Guaduas", "EDS Villeta", "gasolinera Honda", "gasolineras en La Dorada", "Terpel La Dorada", "gas station", "Terpel",
                  "Guaduas", "Villa de Leyva", "Parque Simón Bolívar", "Autodromo de Tocancipa", "Catedral de Sal", "Mirador La Calera", "Hotel Villa de Leyva",
                  "Embalse del Neusa", "Alto de Letras", "Calle 72 Bogotá", "Andrés Carne de Res Chía", "4.6058, -74.0565", "67P7JW4V+8C",
                  "JW4V+8C Bogotá", "https://maps.google.com/?q=4.6058,-74.0565", "Barrio Inventado del Norte Lejano"] {
            let t = Date()
            do {
                let r = try await search.search(q, near: near)
                print("LIVE \(q) [\(Int(Date().timeIntervalSince(t) * 1000)) ms] \(r.count): " + r.prefix(6).map {
                    "\($0.name) <\($0.category)> \(Int(GeoMath.haversineKm(near.lat, near.lon, $0.lat, $0.lon)))km (\($0.subtitle.prefix(40)))" }.joined(separator: " | "))
            } catch { print("LIVE \(q): ERROR \(error)") }
            try await Task.sleep(nanoseconds: 1_100_000_000)
        }
        // A real road, a public one: Bogotá → Honda.
        let road = await RouteOrchestrator(http: http).route(from: near, to: GeoPoint(lat: 5.204, lon: -74.742), options: RouteOptions())
        if !road.isDirectFallback {
            let area = SearchArea(near: near, road: RefuelRoute(road)), t = Date()
            let r = try await search.nearby(PlaceSearch.poiChips[0], near: near, in: area)
            print("LIVE road \(Int(road.distanceM / 1000)) km \(road.points.count) points, query \(area.queryLine.count) [\(Int(Date().timeIntervalSince(t) * 1000)) ms] \(r.count): "
                + r.map { "\(Int((area.alongM($0.point) ?? -1000) / 1000)):\($0.name)" }.joined(separator: " | "))
        }
    }
}
