// SPDX-License-Identifier: AGPL-3.0-or-later
// `-demoSeed`: «Mis rutas» as in the design, without asking any server: a Sunday loop of four stops (340 km, 6 h 07),
// an errand ridden nine times and a draft, with made-up roads between them. Every place is fictional; the coordinates
// are open country north of the demo loop.

import Foundation
import OpenCfMotoCore

public enum DemoPlans {
    static func place(_ es: String, _ en: String, _ lat: Double, _ lon: Double, _ category: String, _ l: NavLanguage) -> Place {
        Place(name: l == .es ? es : en, lat: lat, lon: lon, category: category)
    }

    public static func cafe(_ l: NavLanguage = .preferred) -> Place { place("Café La Curva", "Café La Curva", 4.8450, -74.0200, "cafe", l) }
    public static func station(_ l: NavLanguage = .preferred) -> Place { place("Estación Norte", "Estación Norte", 5.0600, -73.9300, "fuel", l) }
    public static func lookout(_ l: NavLanguage = .preferred) -> Place { place("Mirador del Alto", "Mirador del Alto", 5.3300, -73.6600, "viewpoint", l) }
    public static func lake(_ l: NavLanguage = .preferred) -> Place { place("Laguna Verde", "Laguna Verde", 4.9300, -73.6600, "", l) }
    public static func workshop(_ l: NavLanguage = .preferred) -> Place { place("Taller Moto Sur", "Taller Moto Sur", 4.5900, -74.1700, "", l) }

    public static func valley(_ l: NavLanguage = .preferred) -> Place { place("Valle Dorado", "Valle Dorado", 5.4300, -73.3800, "town", l) }
    public static func ravine(_ l: NavLanguage = .preferred) -> Place { place("Quebrada Honda", "Quebrada Honda", 4.5600, -73.4900, "town", l) }
    public static func highStation(_ l: NavLanguage = .preferred) -> Place { place("Estación del Alto", "Estación del Alto", 4.5000, -73.8200, "fuel", l) }

    /// The road between two of the demo's points: km and minutes. The three days of «Vuelta al páramo» are 241 km and 4 h 20,
    /// 175 km and 3 h 09, 138 km and 2 h 29. The Sunday loop in order is 340 km and 367 min; with
    /// the station before the café, 61 km and 66 min more.
    private static let legs: [(Int, Int, Double, Double)] = [
        (0, 1, 38, 41), (1, 2, 42, 45), (2, 3, 63, 68), (3, 4, 133, 144), (4, 0, 64, 69),
        (0, 2, 72, 78), (1, 3, 90, 97), (0, 3, 110, 118), (1, 4, 98, 106), (2, 4, 125, 135),
        (2, 5, 161, 174), (5, 4, 100, 108), (4, 6, 75, 81), (6, 7, 60, 64), (7, 0, 78, 85),
        (3, 8, 63, 68), (8, 4, 70, 76),
    ]

    /// On the way down from the lookout, 206 km into the Sunday loop.
    static let descent: Place = {
        let way = Route(points: line([lookout(.es).point, lake(.es).point]), distanceM: 133_000, durationSec: 144 * 60)
        let p = RefuelPlanner.point(RefuelRoute(way), at: 63_000)
        return Place(name: "Estación del Alto", lat: p.lat, lon: p.lon, category: "fuel", subtitle: "Vía al Páramo")
    }()

    private static let points = [DemoPlaces.home(language: .es), cafe(.es), station(.es), lookout(.es), lake(.es), valley(.es), ravine(.es),
                                 highStation(.es)].map(\.point)

    private static func leg(_ a: GeoPoint, _ b: GeoPoint) -> RouteLeg {
        let known = points + [descent.point]
        func index(_ p: GeoPoint) -> Int? { known.firstIndex { GeoMath.haversineM($0, p) < 300 } }
        if let i = index(a), let j = index(b), let l = legs.first(where: { ($0.0, $0.1) == (i, j) || ($0.1, $0.0) == (i, j) }) {
            return RouteLeg(distanceM: l.2 * 1000, durationSec: l.3 * 60)
        }
        let e = PlanTimeline.estimate(a, b)
        return RouteLeg(distanceM: e.distanceM, durationSec: e.durationSec)
    }

    /// A winding line through the points.
    private static func line(_ chain: [GeoPoint]) -> [TrackPoint] {
        guard let first = chain.first else { return [] }
        var points = [TrackPoint(lat: first.lat, lon: first.lon)]
        for (a, b) in zip(chain, chain.dropFirst()) {
            let hairpins = GeoMath.haversineM(a, lookout(.es).point) < 300 && GeoMath.haversineM(b, lake(.es).point) < 300
            let dLat = b.lat - a.lat, dLon = b.lon - a.lon
            for k in 1 ... 60 {
                let t = Double(k) / 60
                // Bends that vanish at both ends, so the line passes through every stop.
                let bend = sin(.pi * t) * (0.055 * sin(9 * t + a.lat * 40) + 0.03 * sin(23 * t + a.lon * 30))
                points.append(TrackPoint(lat: a.lat + dLat * t - dLon * bend, lon: a.lon + dLon * t + dLat * bend))
                // Hairpins on the way down from the lookout, too small to see on the plan's map.
                if hairpins, k == 9, let p = points.last {
                    for j in 1 ... 5 { points.append(TrackPoint(lat: p.lat - 0.0003 * Double(j), lon: p.lon + (j % 2 == 0 ? 0.0 : 0.0006))) }
                }
            }
        }
        return points
    }

    /// The line, with the legs above.
    public static func road(_ chain: [GeoPoint]) -> Route {
        guard chain.count >= 2 else { return Route(points: [], distanceM: 0, durationSec: 0) }
        let l = zip(chain, chain.dropFirst()).map { leg($0, $1) }
        return Route(points: line(chain), distanceM: l.map(\.distanceM).reduce(0, +), durationSec: l.map(\.durationSec).reduce(0, +),
                     label: "Fast", legs: l)
    }

    /// The stations along the Sunday loop, besides the one of the plan: 20, 206 and 282 km into it.
    static func stations() -> [Place] {
        func at(_ a: Place, _ b: Place, _ share: Double, _ name: String) -> Place {
            let way = RefuelRoute(Route(points: line([a.point, b.point]), distanceM: 1_000, durationSec: 60))
            let p = RefuelPlanner.point(way, at: 1_000 * share)
            return Place(name: name, lat: p.lat, lon: p.lon, category: "fuel")
        }
        return [at(DemoPlaces.home(language: .es), cafe(.es), 0.52, "Estación La Curva"), descent,
                at(lake(.es), DemoPlaces.home(language: .es), 0.1, "Estación Valle Dorado")]
    }

    /// The group of the design: a 450CL-C that decides, a Dominar 400 and a Himalayan 411.
    public static var party: [BikeCard] {
        [BikeCard(name: "450CL-C", rangeKm: 200, load: RideLoad(passenger: true, luggage: true), isMeasured: true),
         BikeCard(name: "Dominar 400", rangeKm: 308), BikeCard(name: "Himalayan 411", rangeKm: 370, isMeasured: true)].compactMap { $0 }
    }

    /// The road as the plan asks for it. The Sunday loop with more curves, off motorways and off unpaved roads is the one
    /// of the design; the quickest saves 26 min and 12 km, and without keeping off anything there are 45 km of motorway
    /// and 9 km unpaved. Around town there is one way, with 4 km of toll road.
    static func road(_ chain: [GeoPoint], _ options: RouteOptions) -> Route {
        var r = road(chain)
        guard r.distanceM > 200_000 else {
            r.roadUse = RouteRoadUse(motorway: .absent, toll: .metres(4_000), unpaved: .absent, ferry: .absent)
            return r
        }
        let off = options.avoids
        r.roadUse = RouteRoadUse(motorway: off.contains(.motorway) ? .absent : .metres(45_000), toll: .absent,
                                 unpaved: off.contains(.unpaved) ? .absent : .metres(9_000), ferry: .absent)
        func change(minutes: Double, km: Double) {
            guard let legs = r.legs else { return }
            let (t, m) = (1 + minutes * 60 / r.durationSec, 1 + km * 1000 / r.distanceM)
            r.legs = legs.map { RouteLeg(distanceM: $0.distanceM * m, durationSec: $0.durationSec * t) }
            r.durationSec += minutes * 60
            r.distanceM += km * 1000
        }
        if !options.curvy { change(minutes: -26, km: -12) }
        if off.isDisjoint(with: [.motorway, .unpaved]) { change(minutes: -18, km: -5) }
        return r
    }

    public static func table(_ points: [GeoPoint]) -> TravelMatrix {
        let l = points.map { a in points.map { b in a == b ? RouteLeg(distanceM: 0, durationSec: 0) : leg(a, b) } }
        return TravelMatrix(seconds: l.map { $0.map(\.durationSec) }, metres: l.map { $0.map(\.distanceM) })
    }

    /// «Domingo de páramo», in its best order or with the station first.
    public static func sunday(departAt: TimeInterval?, bestOrder: Bool = true, now: TimeInterval, language l: NavLanguage = .preferred) -> PlannedRoute {
        var stops = [
            PlannedStop(place: cafe(l), kind: .food, stayMin: 30,
                        note: l == .es ? "Pide las arepas. Aceptan tarjeta." : "Try the arepas. They take cards."),
            PlannedStop(place: station(l), kind: .fuel, stayMin: 10),
            PlannedStop(place: lookout(l), kind: .photo, stayMin: 20,
                        note: l == .es ? "La foto es mejor antes de las 10:30, después entra la niebla." : "The photo is better before 10:30; the fog comes in later."),
            PlannedStop(place: lake(l), kind: .rest, stayMin: 60),
        ]
        if !bestOrder { stops.swapAt(0, 1) }
        var p = PlannedRoute(name: l == .es ? "Domingo de páramo" : "Sunday in the highlands", start: .home, departAt: departAt, stops: stops,
                             roundTrip: true, avoidHighways: true, avoidUnpaved: true, curvy: true, isDraft: false, createdAt: now - 86_400)
        p.outline = outline(p)
        return p
    }

    /// «Vuelta al páramo»: three days, 554 km, the nights in Valle Dorado and Quebrada Honda (or still to be found).
    public static func highlands(departAt: TimeInterval?, nights: Bool = true, now: TimeInterval, language l: NavLanguage = .preferred) -> PlannedRoute {
        var stops = [
            PlannedStop(place: cafe(l), kind: .food, stayMin: 70),
            PlannedStop(place: station(l), kind: .fuel, stayMin: 10),
            PlannedStop(place: valley(l), kind: .sleep, leaveMin: 8 * 60, isSuggested: true),
            PlannedStop(place: lake(l), kind: .rest, stayMin: 60),
            PlannedStop(place: ravine(l), kind: .sleep, leaveMin: 9 * 60, isSuggested: true),
            PlannedStop(place: highStation(l), kind: .fuel, stayMin: 10),
        ]
        if !nights { stops.removeAll { $0.kind == .sleep } }
        var p = PlannedRoute(name: l == .es ? "Vuelta al páramo" : "Around the highlands", start: .home, departAt: departAt, stops: stops,
                             roundTrip: true, avoidHighways: true, dayHours: nights ? 5 : nil, isDraft: false, createdAt: now - 2 * 86_400)
        p.outline = outline(p)
        return p
    }

    /// What the map knows to sleep in near a stretch of road, in the demo: its towns, or one of them moved to the middle.
    static func beds(_ line: [TrackPoint]) -> (towns: [Place], lodgings: [Place]) {
        guard !line.isEmpty else { return ([], []) }
        let mid = line[line.count / 2], known = [valley(.es), ravine(.es)]
        func off(_ p: Place, _ q: TrackPoint) -> Double { GeoMath.approxMetres(q.lat, q.lon, p.lat, p.lon) }
        var towns = known.filter { p in line.contains { off(p, $0) < 9_000 } }
        if towns.isEmpty, var moved = known.min(by: { off($0, mid) < off($1, mid) }) {
            (moved.lat, moved.lon) = (mid.lat, mid.lon)
            towns = [moved]
        }
        let inns = towns.flatMap { t in
            [("Hotel El Portal", 0.004), ("Hostal La Montaña", -0.003), ("Posada del Río", 0.007)].map {
                Place(name: $0.0, lat: t.lat + $0.1, lon: t.lon + $0.1 / 2, category: "hotel")
            }
        }
        return (towns, inns)
    }

    private static func outline(_ p: PlannedRoute) -> PlanOutline { PlanOutline(road(p.chain(from: DemoPlaces.home().point))) }

    /// What the search answers in the demo: stations along the plan's road, the ones of a town, and nothing for a name
    /// nobody knows. nil: ask as usual.
    static func found(_ asked: String, in area: SearchArea?) -> [Place]? {
        func station(_ name: String, _ lat: Double, _ lon: Double, _ about: String = "") -> Place {
            Place(name: name, lat: lat, lon: lon, category: "fuel", subtitle: about)
        }
        switch asked {
        case "amenity=fuel":
            guard let road = area?.road else { return nil }
            return zip([0.06, 0.21, 0.38, 0.55, 0.83], [("Estación Norte", "Brío · Vía al Páramo"), ("Fuel", ""), ("Estación del Alto", ""),
                                                      ("Estación La Curva", "Carrera 5 12"), ("Estación Valle Dorado", "")]).map { t, s in
                let p = RefuelPlanner.point(road, at: road.lengthM * t)
                return station(s.0, p.lat, p.lon + 0.001, s.1)
            }
        case "EDS Valle Dorado":
            return [station("EDS Valle Dorado", 5.061, -73.931, "Calle 3 4"), station("Estación Norte", 5.066, -73.936, "Vía al Páramo"), station("Fuel", 5.052, -73.925)]
        case "Altos de Quebrada Honda":
            return []
        default:
            return nil
        }
    }

    /// The plans of the list: the Sunday loop (next Sunday at 7:00), an errand done nine times and a draft.
    static func all(now: Date, calendar: Calendar, language l: NavLanguage) -> [PlannedRoute] {
        let t = now.timeIntervalSince1970
        var errand = PlannedRoute(name: l == .es ? "Taller y café" : "Workshop and coffee", start: .home,
                                  stops: [PlannedStop(place: workshop(l), kind: .other, stayMin: 60), PlannedStop(place: cafe(l), kind: .food, stayMin: 45)],
                                  roundTrip: true, isDraft: false, createdAt: t - 40 * 86_400, updatedAt: t - 6 * 86_400, timesRidden: 9,
                                  lastRiddenAt: t - 6 * 86_400)
        errand.outline = outline(errand)
        var draft = PlannedRoute(name: l == .es ? "Ruta a la laguna" : "Road to the lake", start: .home,
                                 stops: [PlannedStop(place: cafe(l), kind: .food), PlannedStop(place: lake(l), kind: .rest)],
                                 createdAt: t - 3_600)
        draft.outline = outline(draft)
        return [sunday(departAt: PlanIdea.next(weekday: 1, hour: 7, after: now, calendar: calendar), now: t, language: l), errand, draft]
    }
}

public extension AppModel {
    /// `-demoSeed`: the plans of the design, their roads and their sky, made up.
    func useDemoPlans() {
        let now = core.services.now
        plans.roadQuery = { chain, options in
            let r = DemoPlans.road(chain, options)
            return (r, !options.avoids.contains { r.roadUse?[$0] != .absent })
        }
        plans.useQuery = { $0.roadUse ?? RouteRoadUse() }
        plans.tableQuery = { DemoPlans.table($0) }
        plans.elevationQuery = { DemoSky.elevation($0, baseM: 2_560) }
        plans.nightsQuery = { DemoPlans.beds($0) }
        plans.stationQuery = { _ in DemoPlans.stations() }
        // Two days: the Sunday plan leaves tomorrow. One of three days asks for as many as it needs.
        plans.forecastQuery = { samples, days in DemoSky.forecast(samples, now: now().timeIntervalSince1970, hours: max(48, days * 24)) }
        plans.roadDebounce = 0
        navigation.demoAnswer = { asked, area in DemoPlans.found(asked, in: area) }
        for p in DemoPlans.all(now: now(), calendar: plans.calendar, language: core.language) { plans.write(p) }
    }

    /// «Vuelta al páramo», leaving next Saturday at 7:00.
    func useDemoDays() -> UUID {
        let now = core.services.now()
        let p = DemoPlans.highlands(departAt: PlanIdea.next(weekday: 7, hour: 7, after: now, calendar: plans.calendar), now: now.timeIntervalSince1970,
                                    language: core.language)
        plans.write(p)
        return p.id
    }

    /// The Sunday loop, leaving in 25 minutes: Home's «Hoy».
    func useDemoPlanToday() {
        let now = core.services.now()
        let end = plans.calendar.startOfDay(for: now).addingTimeInterval(86_400 - 120)
        plans.write(DemoPlans.sunday(departAt: min(now.addingTimeInterval(25 * 60), end).timeIntervalSince1970, now: now.timeIntervalSince1970,
                                     language: core.language))
    }
}
