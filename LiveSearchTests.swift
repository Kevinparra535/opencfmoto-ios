// Temporary: the app's own search against the real services, around public places.
import XCTest
@testable import OpenCfMotoApple
@testable import OpenCfMotoCore

final class LiveSearchTests: XCTestCase {
    func testLive() async throws {
        let http = SystemHTTPClient(), search = PlaceSearch(http: http)
        let near = GeoPoint(lat: 4.6058, lon: -74.0565) // Monserrate, a public landmark
        for q in ["EDS Villeta", "Terpel", "Hotel Villa de Leyva", "Embalse del Neusa", "Villa de Leyva", "Parque Simón Bolívar", "Mirador La Calera",
                  "gasolineras en La Dorada", "EDS Guaduas", "Brio Villeta"] {
            let t = Date()
            do {
                let r = try await search.search(q, near: near)
                print("LIVE \(q) [\(Int(Date().timeIntervalSince(t) * 1000)) ms] \(r.count): " + r.prefix(6).map {
                    "\($0.name) <\($0.category)> \(Int(GeoMath.haversineKm(near.lat, near.lon, $0.lat, $0.lon)))km (\($0.subtitle.prefix(40)))" }.joined(separator: " | "))
            } catch { print("LIVE \(q): ERROR \(error)") }
            try await Task.sleep(nanoseconds: 1_500_000_000)
        }
        // A real road, a public one: Bogotá → Honda.
        let road = await RouteOrchestrator(http: http).route(from: near, to: GeoPoint(lat: 5.204, lon: -74.742), options: RouteOptions())
        if !road.isDirectFallback {
            let area = SearchArea(near: near, road: RefuelRoute(road))
            for q in ["gasolinera", "Terpel", "hotel"] {
                let t = Date()
                do {
                    let r = try await search.search(q, near: near, in: area)
                    print("LIVE road \(Int(road.distanceM / 1000)) km, \(q) [\(Int(Date().timeIntervalSince(t) * 1000)) ms] \(r.count): "
                        + r.map { "\(Int((area.alongM($0.point) ?? -1000) / 1000)):\($0.name.prefix(16))" }.joined(separator: " | "))
                } catch { print("LIVE road \(q): ERROR \(error)") }
                try await Task.sleep(nanoseconds: 1_500_000_000)
            }
        }
    }
}
