import Foundation
import MapKit

let near = CLLocationCoordinate2D(latitude: 4.66, longitude: -74.09)
func km(_ c: CLLocationCoordinate2D, _ a: CLLocationCoordinate2D = near) -> String {
    String(format: "%.1f", CLLocation(latitude: a.latitude, longitude: a.longitude).distance(from: CLLocation(latitude: c.latitude, longitude: c.longitude)) / 1000)
}
@MainActor func show(_ tag: String, _ t0: Date, _ items: [MKMapItem], _ from: CLLocationCoordinate2D = near, max: Int = 8) {
    print("== \(tag) → \(items.count) in \(Int(Date().timeIntervalSince(t0) * 1000)) ms")
    for i in items.prefix(max) {
        let p = i.placemark
        print("   \(i.name ?? "-") | \(i.pointOfInterestCategory?.rawValue ?? "·") | \(km(p.coordinate, from)) km | \(p.title ?? "-") | loc=\(p.locality ?? "-") sub=\(p.subLocality ?? "-") adm=\(p.administrativeArea ?? "-") thr=\(p.thoroughfare ?? "-") \(p.subThoroughfare ?? "-")")
    }
}
@MainActor func search(_ q: String, span: Double = 60_000, at: CLLocationCoordinate2D = near, filter: [MKPointOfInterestCategory]? = nil, required: Bool = false) async {
    let r = MKLocalSearch.Request()
    r.naturalLanguageQuery = q
    r.region = MKCoordinateRegion(center: at, latitudinalMeters: span, longitudinalMeters: span)
    r.resultTypes = filter == nil ? [.address, .pointOfInterest] : .pointOfInterest
    if let filter { r.pointOfInterestFilter = MKPointOfInterestFilter(including: filter) }
    if required, #available(macOS 15, *) { r.regionPriority = .required }
    let t = Date()
    do { show("search «\(q)» span \(Int(span/1000)) km\(filter == nil ? "" : " poi")\(required ? " required" : "")", t, try await MKLocalSearch(request: r).start().mapItems, at) }
    catch { print("== search «\(q)» FAILED \((error as NSError).domain) \((error as NSError).code) \(Int(Date().timeIntervalSince(t) * 1000)) ms") }
}
@MainActor func pois(_ c: [MKPointOfInterestCategory], _ radius: Double, at: CLLocationCoordinate2D = near) async {
    let r = MKLocalPointsOfInterestRequest(center: at, radius: radius)
    r.pointOfInterestFilter = MKPointOfInterestFilter(including: c)
    let t = Date()
    do {
        let items = try await MKLocalSearch(request: r).start().mapItems
        let far = items.map { CLLocation(latitude: at.latitude, longitude: at.longitude).distance(from: CLLocation(latitude: $0.placemark.coordinate.latitude, longitude: $0.placemark.coordinate.longitude)) }.max() ?? 0
        show("pois \(c.map(\.rawValue)) r \(Int(radius/1000)) km (farthest \(Int(far)) m)", t, items, at)
    } catch { print("== pois r \(radius) FAILED \((error as NSError).domain) \((error as NSError).code)") }
}
@MainActor final class Comp: NSObject, MKLocalSearchCompleterDelegate {
    let c = MKLocalSearchCompleter(); var quiet = false; var done: CheckedContinuation<Void, Never>?; var t = Date()
    override init() { super.init(); c.delegate = self; c.region = MKCoordinateRegion(center: near, latitudinalMeters: 60_000, longitudinalMeters: 60_000); c.resultTypes = [.address, .pointOfInterest, .query] }
    func ask(_ q: String) async { t = Date(); await withCheckedContinuation { done = $0; c.queryFragment = q } }
    nonisolated func completerDidUpdateResults(_ x: MKLocalSearchCompleter) { MainActor.assumeIsolated {
        if !quiet { print("== completer «\(c.queryFragment)» → \(c.results.count) in \(Int(Date().timeIntervalSince(t) * 1000)) ms")
        for r in c.results.prefix(8) { print("   \(r.title) | \(r.subtitle)") } }
        done?.resume(); done = nil } }
    nonisolated func completer(_ x: MKLocalSearchCompleter, didFailWithError e: Error) { MainActor.assumeIsolated { print("== completer FAILED \((e as NSError).domain) \((e as NSError).code)"); done?.resume(); done = nil } }
}
let villeta = CLLocationCoordinate2D(latitude: 5.01, longitude: -74.47)
let guaduas = CLLocationCoordinate2D(latitude: 5.07, longitude: -74.60)

@MainActor func resolve(_ q: String, types: MKLocalSearchCompleter.ResultType, take: Int, at: CLLocationCoordinate2D = near, span: Double = 60_000) async {
    let k = Comp(); k.quiet = true; k.c.resultTypes = types; k.c.region = MKCoordinateRegion(center: at, latitudinalMeters: span, longitudinalMeters: span)
    let t = Date(); await k.ask(q); let ms = Int(Date().timeIntervalSince(t) * 1000)
    print("== resolve «\(q)» \(types == .query ? "QUERY" : "PLACES") → \(k.c.results.count) completions in \(ms) ms")
    for c in k.c.results.prefix(take) {
        let t = Date(); let r = MKLocalSearch.Request(completion: c)
        do { let m = try await MKLocalSearch(request: r).start().mapItems
            print("  [\(c.title) | \(c.subtitle)] → \(m.count) in \(Int(Date().timeIntervalSince(t) * 1000)) ms: " + m.prefix(5).map { "\($0.name ?? "-") \($0.pointOfInterestCategory?.rawValue.replacingOccurrences(of: "MKPOICategory", with: "") ?? "·") \(km($0.placemark.coordinate, at)) km" }.joined(separator: " ; "))
        } catch { print("  [\(c.title)] FAILED \((error as NSError).code)") }
    }
}
@MainActor func geo(_ q: String) async {
    let t = Date()
    do { let p = try await CLGeocoder().geocodeAddressString(q, in: CLCircularRegion(center: near, radius: 60_000, identifier: "x"))
        print("== geocoder «\(q)» \(Int(Date().timeIntervalSince(t)*1000)) ms: " + p.map { "\($0.name ?? "-") | \($0.thoroughfare ?? "-") \($0.subThoroughfare ?? "-") | \($0.locality ?? "-") | \(km($0.location!.coordinate)) km r=\(Int(($0.region as? CLCircularRegion)?.radius ?? -1))" }.joined(separator: " ; "))
    } catch { print("== geocoder «\(q)» FAILED \((error as NSError).code)") }
}
Task { @MainActor in
    let all: MKLocalSearchCompleter.ResultType = [.address, .pointOfInterest]
    await resolve("Terpel", types: .query, take: 2)
    await resolve("gasolinera", types: .query, take: 2)
    await resolve("EDS", types: .query, take: 2)
    await resolve("restaurantes", types: .query, take: 2, at: guaduas, span: 20_000)
    await resolve("mirador la calera", types: all, take: 6)
    await resolve("EDS Villeta", types: all, take: 4)
    await resolve("Andrés carne de res chia", types: all, take: 4)
    await resolve("Carrera 7 72-41 Bogota", types: all, take: 3)
    for q in ["Guaduas", "Villeta", "La Vega", "Chía"] { await search(q) }
    for q in ["Carrera 7 72-41 Bogotá", "Carrera 7 72-41"] { await search(q); await geo(q) }
    await geo("Carrera 7 # 72-41, Bogotá"); await geo("Villeta"); await geo("Guaduas")
    for q in ["gasolinera", "gas station", "estación de servicio", "gasolineras", "fuel"] { await search(q, span: 20_000, at: villeta, filter: [.gasStation], required: true) }
    await search("gas station", span: 6_000, filter: [.gasStation], required: true)
    await search("gas station", span: 60_000, at: guaduas, filter: [.gasStation], required: true)
    await search("restaurant", span: 20_000, at: guaduas, filter: [.restaurant], required: true)
    await search("viewpoint", span: 60_000, at: guaduas, required: true)
    await search("mirador", span: 60_000, at: guaduas, required: true)
    await search("Terpel", span: 60_000, filter: [.gasStation])
    await search("Terpel", span: 40_000, at: villeta, filter: [.gasStation], required: true)
    await search("Mirador La Calera", required: true)
    await search("motorcycle repair", span: 20_000, required: true)
    exit(0)
}
RunLoop.main.run()
