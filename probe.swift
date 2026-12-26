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
    let c = MKLocalSearchCompleter(); var done: CheckedContinuation<Void, Never>?; var t = Date()
    override init() { super.init(); c.delegate = self; c.region = MKCoordinateRegion(center: near, latitudinalMeters: 60_000, longitudinalMeters: 60_000); c.resultTypes = [.address, .pointOfInterest, .query] }
    func ask(_ q: String) async { t = Date(); await withCheckedContinuation { done = $0; c.queryFragment = q } }
    nonisolated func completerDidUpdateResults(_ x: MKLocalSearchCompleter) { MainActor.assumeIsolated {
        print("== completer «\(c.queryFragment)» → \(c.results.count) in \(Int(Date().timeIntervalSince(t) * 1000)) ms")
        for r in c.results.prefix(8) { print("   \(r.title) | \(r.subtitle)") }
        done?.resume(); done = nil } }
    nonisolated func completer(_ x: MKLocalSearchCompleter, didFailWithError e: Error) { MainActor.assumeIsolated { print("== completer FAILED \((e as NSError).domain) \((e as NSError).code)"); done?.resume(); done = nil } }
}
let villeta = CLLocationCoordinate2D(latitude: 5.01, longitude: -74.47)
let guaduas = CLLocationCoordinate2D(latitude: 5.07, longitude: -74.60)
Task { @MainActor in
    for q in ["EDS Guaduas", "EDS Villeta", "Terpel Villeta", "Terpel", "Primax Chía", "gasolinera", "gasolineras", "estación de servicio", "gas station", "bomba de gasolina", "EDS",
              "Guatavita", "Mirador La Calera", "Represa del Sisga", "Andrés Carne de Res Chía", "Carrera 7 # 72-41", "Calle 93 # 11-27 Bogotá", "Parque Simon Boli", "Puente Piedra Terpel", "Alto del Vino", "Vereda El Eden Guaduas", "restaurante Guaduas"] { await search(q) }
    await search("gasolinera", span: 200_000)
    await search("gasolinera", span: 20_000, at: guaduas)
    await search("EDS", span: 20_000, at: guaduas, filter: [.gasStation])
    await search("gasolinera", span: 20_000, at: guaduas, filter: [.gasStation], required: true)
    await pois([.gasStation], 5_000); await pois([.gasStation], 20_000); await pois([.gasStation], 50_000)
    await pois([.gasStation], 10_000, at: villeta); await pois([.gasStation], 10_000, at: guaduas)
    await pois([.cafe], 10_000, at: guaduas); await pois([.restaurant], 10_000, at: guaduas); await pois([.hotel], 10_000, at: guaduas); await pois([.atm], 10_000, at: guaduas)
    let k = Comp()
    for q in ["terp", "EDS Guad", "guatav", "mirador la cal", "carrera 7 # 72", "gasoli"] { await k.ask(q) }
    var ok = 0, bad = 0
    for i in 0..<45 { let r = MKLocalSearch.Request(); r.naturalLanguageQuery = "Terpel \(i)"; r.region = MKCoordinateRegion(center: near, latitudinalMeters: 60_000, longitudinalMeters: 60_000)
        do { _ = try await MKLocalSearch(request: r).start(); ok += 1 } catch { bad += 1; if bad == 1 { print("throttle after \(ok): \((error as NSError).domain) \((error as NSError).code) \((error as NSError).userInfo.keys)") } } }
    print("burst ok \(ok) bad \(bad)")
    exit(0)
}
RunLoop.main.run()
