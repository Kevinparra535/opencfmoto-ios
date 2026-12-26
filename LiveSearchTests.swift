// Temporary: the app's own search against the real services, around public places, request by request.
import XCTest
@testable import OpenCfMotoApple
@testable import OpenCfMotoCore

private final class Metrics: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    var text = ""
    func urlSession(_ session: URLSession, task: URLSessionTask, didFinishCollecting m: URLSessionTaskMetrics) {
        text = m.transactionMetrics.map { "\($0.networkProtocolName ?? "-")\($0.isReusedConnection ? " reused" : " new")" }.joined(separator: ",")
    }
}

/// What `SystemHTTPClient` does, telling the raw error.
private final class Traced: HTTPClient, @unchecked Sendable {
    let session = URLSession(configuration: .default)
    var isPhotonDown = false
    func send(_ request: HTTPRequest) async throws -> HTTPResponse {
        if isPhotonDown, request.url.host == "photon.komoot.io" { throw HTTPClientError.noNetwork }
        var r = URLRequest(url: request.url, cachePolicy: .useProtocolCachePolicy, timeoutInterval: request.timeout)
        r.httpMethod = request.method
        for (k, v) in request.headers { r.setValue(v, forHTTPHeaderField: k) }
        if r.value(forHTTPHeaderField: "User-Agent") == nil { r.setValue(AppHTTPIdentity.userAgent, forHTTPHeaderField: "User-Agent") }
        r.httpBody = request.body
        let m = Metrics(), t = Date(), host = request.url.host ?? ""
        func ms() -> Int { Int(Date().timeIntervalSince(t) * 1000) }
        do {
            let (d, resp) = try await session.data(for: r, delegate: m)
            let h = resp as! HTTPURLResponse
            print("LIVE    \(host) \(h.statusCode) \(ms()) ms \(d.count) B [\(m.text)]\(h.statusCode == 200 ? "" : " " + String(decoding: d.prefix(140), as: UTF8.self).replacingOccurrences(of: "\n", with: " "))")
            return HTTPResponse(status: h.statusCode, headers: SystemHTTPErrorMapping.lowercasedHeaders(h.allHeaderFields), body: d, url: h.url)
        } catch let e as URLError {
            print("LIVE    \(host) URLError \(e.code.rawValue) \(ms()) ms [\(m.text)] \(e.localizedDescription)")
            throw SystemHTTPErrorMapping.map(e.code, description: e.localizedDescription) ?? .noNetwork
        }
    }
}

final class LiveSearchTests: XCTestCase {
    func testLive() async throws {
        let http = Traced(), search = PlaceSearch(http: ThrottledHTTPClient(base: http))
        let near = GeoPoint(lat: 4.6058, lon: -74.0565) // Monserrate, a public landmark
        let road = await RouteOrchestrator(http: http).route(from: near, to: GeoPoint(lat: 5.204, lon: -74.742), options: RouteOptions())
        let area = SearchArea(near: near, road: road.isDirectFallback ? nil : RefuelRoute(road))
        func ask(_ q: String, _ a: SearchArea? = nil, pause: Double = 1.5) async throws {
            let t = Date()
            do {
                let r = try await search.search(q, near: near, in: a)
                print("LIVE \(a == nil ? "" : "ROAD ")\(q) [\(Int(Date().timeIntervalSince(t) * 1000)) ms] \(r.count): " + r.prefix(4).map {
                    "\($0.name) <\($0.category)> \(Int(GeoMath.haversineKm(near.lat, near.lon, $0.lat, $0.lon)))km" }.joined(separator: " | "))
            } catch { print("LIVE \(q): ERROR \(error)") }
            try await Task.sleep(nanoseconds: UInt64(pause * 1e9))
        }
        for q in ["Puente de Occidente", "Embalse del Neusa", "Parque Simón Bolívar", "Salto del Tequendama", "Piedra del Peñol", "Desierto de la Tatacoa",
                  "EDS Villeta", "gasolineras en La Dorada", "Hotel Villa de Leyva", "Brio Villeta"] { try await ask(q, pause: 1) }
        for q in ["hotel", "gasolinera", "Terpel", "mirador"] { try await ask(q, area, pause: 1) }
        print("LIVE == Photon down")
        http.isPhotonDown = true
        for q in ["Embalse del Neusa ", "Parque Simón Bolívar ", "Laguna de Guatavita"] { try await ask(q.trimmingCharacters(in: .whitespaces) + ",", pause: 1) }
    }
}
