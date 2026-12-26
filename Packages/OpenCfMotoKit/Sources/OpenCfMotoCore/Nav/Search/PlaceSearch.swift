// SPDX-License-Identifier: AGPL-3.0-or-later
// Ported from OpenCfMoto (Android) NominatimSearch.kt, GpxDashUi.kt (POI chip results)
//
// Worldwide place search (docs/spec/navigation-dash.md §7): Photon (two location-biased queries:
// everything + settlements) with Nominatim as fallback, one ranking formula, top 12, LRU cache of
// 64 queries; POI chips run Overpass "around me" tag searches at 6 / 18 / 48 km.

import Foundation

/// Place search and "near me" POI chips. Thread-safe (`NSLock` around the cache).
public final class PlaceSearch: @unchecked Sendable {
    /// Category chip (label shown, OSM tag queried).
    public struct PoiChip: Sendable, Equatable, Hashable {
        public var label: String
        public var query: String
        public init(label: String, query: String) { self.label = label; self.query = query }
    }

    /// Android chip order.
    public static let poiChips: [PoiChip] = [
        PoiChip(label: "Fuel", query: "amenity=fuel"),
        PoiChip(label: "Cafe", query: "amenity=cafe"),
        PoiChip(label: "Food", query: "amenity=restaurant"),
        PoiChip(label: "Parking", query: "amenity=parking"),
        PoiChip(label: "Hotel", query: "tourism=hotel"),
        PoiChip(label: "ATM", query: "amenity=atm"),
        PoiChip(label: "Hospital", query: "amenity=hospital"),
        PoiChip(label: "Viewpoint", query: "tourism=viewpoint"),
    ]

    /// A candidate before ranking.
    public struct ScoredPlace: Sendable, Equatable {
        public var place: Place
        public var type: String
        public var importance: Double
        public var nameMatch: String
    }

    public let http: HTTPClient
    public let overpass: OverpassClient
    /// Overpass turns requests away while it is busy: how long to wait before asking again, in seconds.
    let busyRetryS: [TimeInterval]
    private let cacheCapacity: Int
    private let lock = NSLock()
    private var cache: [String: [Place]] = [:]
    private var cacheOrder: [String] = []

    public init(http: HTTPClient, cacheCapacity: Int = 64, busyRetryS: [TimeInterval] = [2, 4]) {
        self.http = http
        self.busyRetryS = busyRetryS
        overpass = OverpassClient(http: http, policy: .places)
        self.cacheCapacity = cacheCapacity
    }

    // MARK: Text search

    /// What the rider typed, found near `near` (`PlaceQuery`): a point needs no service; a kind of place is looked for by
    /// what it is, around the town named with it or along the road of `area`; anything else is a name. Best first, at most 12.
    /// Found places are kept by query and rounded position.
    public func search(_ query: String, near rider: GeoPoint?, in area: SearchArea? = nil) async throws -> [Place] {
        let near = area?.near ?? rider, road = area?.road.map { _ in area } ?? nil
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if q.isEmpty { return [] }
        let asked = PlaceQuery(q)
        if case let .point(p, name) = asked { return [Self.place(at: p, name: name)] }
        let key = Self.cacheKey(query: q, near: near) + (road?.road.map { "|\($0.points.count)|\(Int($0.lengthM))" } ?? "")
        if let hit = cacheGet(key) { return hit }
        let result = try await find(asked, typed: q, near: near, road: road)
        if !result.isEmpty { cachePut(key, result) }
        return result
    }

    private func find(_ asked: PlaceQuery, typed: String, near: GeoPoint?, road: SearchArea?) async throws -> [Place] {
        switch asked {
        case let .point(p, name):
            return [Self.place(at: p, name: name)]
        case let .link(url, name):
            switch try await follow(url) {
            case let .point(p, found): return [Self.place(at: p, name: name ?? found)]
            case let .text(t): return try await names(t, near: near)
            default: return name == nil ? [] : try await names(name ?? "", near: near)
            }
        case let .plusCode(code, town):
            var from = near
            if let town { from = try await settlement(town, near: near)?.point }
            guard let from, let p = PlusCode.complete(code, near: from) else { return [] }
            return [Self.place(at: p, name: typed)]
        case let .kind(kind, brand, town):
            return try await places(of: kind, brand: brand, town: town, typed: typed, near: near, road: road)
        case let .text(t):
            return try await names(t, near: near)
        }
    }

    /// The category of a point the rider gave: it has no kind.
    public static let pointCategory = "point"

    private static func place(at p: GeoPoint, name: String?) -> Place {
        let written = NavNumberFormat.fixed(p.lat, decimals: 5) + ", " + NavNumberFormat.fixed(p.lon, decimals: 5)
        return Place(name: name ?? written, lat: p.lat, lon: p.lon, category: pointCategory, subtitle: name == nil ? "" : written)
    }

    /// Where a short map link goes. The phone's client follows it by itself (`url`); the one used on the bike's Wi-Fi
    /// hands back each step.
    private func follow(_ link: URL) async throws -> PlaceQuery? {
        var at = link
        for _ in 0 ..< 5 {
            let r = try await http.send(NavHTTP.getRequest(at, accept: "text/html"))
            if let landed = r.url, landed != at, let found = MapLink.read(landed), !found.isLink { return found }
            guard (300 ..< 400).contains(r.status), let to = r.headers["location"], let next = URL(string: to, relativeTo: at)?.absoluteURL,
                  next.scheme == "https" else { return nil }
            if let found = MapLink.read(next), !found.isLink { return found }
            at = next
        }
        return nil
    }

    // MARK: Names

    private func names(_ q: String, near: GeoPoint?) async throws -> [Place] {
        if let near {
            do {
                var items = try await fetchPhotonBiased(q, near: near)
                // Only some of the words here («Banco de Occidente» for «Puente de Occidente»): the place may be too far
                // for a search that leans to where the rider is.
                if !Self.hasWholeMatch(items, query: q, near: near), case let .success(anywhere) = await answer({
                    try await self.fetchPhoton(Self.photonURL(query: q, limit: 12))
                }) { items += anywhere }
                let found = Self.rank(items, query: q, near: near)
                if !found.isEmpty { return found }
            } catch {
                try Task.checkCancellation()
                Log.i("NAV", "[search] Photon failed: \(NavServiceError.message(for: error, fallback: "error"))")
            }
        }
        let found = Self.rank(try await fetchNominatim(q, near: near), query: q, near: near)
        // Nominatim wants every word: «Embalse del Neusa» is not «Embalse de Neusa».
        let telling = PlaceText.split(q).filter { !PlaceText.fillers.contains(PlaceText.fold($0)) }.joined(separator: " ")
        guard found.isEmpty, !telling.isEmpty, telling.count < q.count else { return found }
        return Self.rank(try await fetchNominatim(telling, near: near), query: q, near: near)
    }

    /// Everything, and the settlements apart: a town is not lost behind a street with its name.
    private func fetchPhotonBiased(_ q: String, near: GeoPoint) async throws -> [ScoredPlace] {
        async let general = answer { try await self.fetchPhoton(Self.photonURL(query: q, near: near, limit: 12, settlementsOnly: false)) }
        async let settlements = answer { try await self.fetchPhoton(Self.photonURL(query: q, near: near, limit: 10, settlementsOnly: true)) }
        // One that hangs does not take the other's answer with it.
        switch await (general, settlements) {
        case let (.success(a), .success(b)): return a + b
        case let (.success(a), .failure), let (.failure, .success(a)): return a
        case let (.failure(e), .failure): throw e
        }
    }

    /// Photon says 503 at times, for a moment: asked once more.
    private func answer(_ ask: @Sendable () async throws -> [ScoredPlace]) async -> Result<[ScoredPlace], Error> {
        do { return .success(try await ask()) } catch {
            guard case let .http(_, _, busy)? = error as? NavServiceError, busy, let pause = busyRetryS.first else { return .failure(error) }
            await sleepSeconds(min(pause, 0.6))
        }
        do { return .success(try await ask()) } catch { return .failure(error) }
    }

    private static let settlements: Set<String> = ["city", "town", "municipality", "village", "administrative", "suburb", "hamlet",
                                                   "borough", "quarter", "neighbourhood", "locality", "city_district"]

    private static let transitStops: Set<String> = ["bus_station", "bus_stop", "tram_stop", "subway_entrance", "platform", "stop_position"]

    /// The town written next to a kind of place.
    private func settlement(_ name: String, near: GeoPoint?) async throws -> Place? {
        try await names(name, near: near).first { Self.settlements.contains($0.category) }
    }

    // MARK: Kinds

    /// Around the rider, as Android.
    static let nearRadiiM = [6_000, 18_000, 48_000]
    /// Overpass answers in no order: asked for few, a big city gives any 60 stations and not the nearest (iOS deviation:
    /// Android asks for 60).
    static let nearbyAsked = 250
    static let nearbyShown = 30

    /// Around a town the rider named: what counts as being there, then the outskirts.
    static let townRadiiM = [8_000, 25_000]
    /// Farther than this from the rider, a «town» is a word that also names a town somewhere («Mirador de la Laguna»).
    static let townReachKm = 800.0

    private func places(of kind: PlaceKind, brand: String?, town: String?, typed: String, near: GeoPoint?,
                        road: SearchArea?) async throws -> [Place] {
        let wanted = brand.map(PlaceText.fold)
        let keep = { (p: Place) in wanted.map { PlaceText.words(p.name + " " + p.subtitle).contains($0) } ?? true }
        func around(_ p: GeoPoint, _ radii: [Int]) async throws -> [Place] {
            try await whenFree {
                try await self.overpass.nearbyByTag(kind.osmTag, lat: p.lat, lon: p.lon, radii: radii, maxResults: Self.nearbyAsked, keep: keep)
            }
        }
        var found: [Place]
        if let town {
            // «Hotel Villa del Alto»: a hotel in that town, or one with that name. Both are looked for.
            async let named = called(typed, kind: kind, town: town, near: near)
            let centre = try await settlement(town, near: near)
            var there: [Place] = [], busy: Error?
            if let centre, near.map({ GeoMath.haversineKm($0.lat, $0.lon, centre.lat, centre.lon) < Self.townReachKm }) ?? true {
                do { there = try await around(centre.point, Self.townRadiiM) } catch { busy = error }
            }
            try Task.checkCancellation()
            found = await named.filter(keep)
            // Busy, and none carries that name: say so, never «nothing there».
            if found.isEmpty, let busy { throw busy }
            for p in there where !found.contains(where: { GeoMath.approxMetres($0.lat, $0.lon, p.lat, p.lon) < 60 }) { found.append(p) }
            if found.isEmpty { return try await names(typed, near: near) }
        } else if let road {
            return try await along(road, tag: kind.osmTag, keep: keep)
        } else if let near {
            found = try await around(near, Self.nearRadiiM)
        } else {
            return try await names(typed, near: nil)
        }
        return Array(found.prefix(Self.nearbyShown))
    }

    static let alongLimit = 60
    /// Bogotá to Honda, 160 km, has 137 stations: a whole day is asked for complete, and thinned out here.
    static let alongAsked = 1_000

    /// The places with an OSM tag beside a plan's road, in riding order, from its start to its end.
    private func along(_ area: SearchArea, tag: String, keep: (Place) -> Bool = { _ in true }) async throws -> [Place] {
        area.beside(try await whenFree {
            try await self.overpass.along(tag, polyline: area.queryLine, radiusM: Int(SearchArea.besideRoadM), maxResults: Self.alongAsked)
        }.filter(keep), limit: Self.alongLimit)
    }

    /// Asks Overpass again after a pause when it is busy or drops the connection.
    private func whenFree(_ ask: () async throws -> [Place]) async throws -> [Place] {
        var hasHung = false
        for pause in busyRetryS {
            do { return try await ask() } catch {
                try Task.checkCancellation()
                let hung = error as? HTTPClientError == .timeout
                guard Self.isBusy(error) || hung, !(hung && hasHung) else { throw error }
                hasHung = hasHung || hung
                Log.i("NAV", "[search] Overpass busy, again in \(Int(pause)) s")
                await sleepSeconds(pause)
                try Task.checkCancellation()
            }
        }
        return try await ask()
    }

    static func isBusy(_ error: Error) -> Bool {
        if case let .http(_, _, busy)? = error as? NavServiceError { return busy }
        return error as? HTTPClientError == .noNetwork
    }

    /// The places of this kind that carry the words of `town` in their own name. One question, and nothing when the
    /// service fails: the ones in the town still count.
    private func called(_ typed: String, kind: PlaceKind, town: String, near: GeoPoint?) async -> [Place] {
        let wanted = PlaceText.words(town).filter { !PlaceText.fillers.contains($0) }
        guard let near, !wanted.isEmpty,
              case let .success(items) = await answer({ try await self.fetchPhoton(Self.photonURL(query: typed, near: near, limit: 12, settlementsOnly: false)) })
        else { return [] }
        return Self.rank(items, query: typed, near: near).filter { p in
            let words = Set(PlaceText.words(p.name))
            return p.category == kind.rawValue && wanted.allSatisfy(words.contains)
                && GeoMath.haversineKm(near.lat, near.lon, p.lat, p.lon) < Self.partialMatchKm
        }
    }

    public static func cacheKey(query: String, near: GeoPoint?) -> String {
        let n = near.map { NavNumberFormat.fixed($0.lat, decimals: 2) + "," + NavNumberFormat.fixed($0.lon, decimals: 2) } ?? "-"
        return query.lowercased() + "|" + n
    }

    /// The position sent to Photon / Nominatim: rounded to 2 decimals (~1 km), plenty for a location
    /// bias, so live suggestions do not hand the exact fix to a third party on every keystroke (iOS
    /// deviation, review SEC-7; Android sends the full-precision fix). Ranking keeps the exact position.
    static func biasPosition(_ p: GeoPoint) -> GeoPoint {
        GeoPoint(lat: roundedCoordinate(p.lat, decimals: 2), lon: roundedCoordinate(p.lon, decimals: 2))
    }

    static func roundedCoordinate(_ v: Double, decimals: Int) -> Double {
        let factor = pow(10.0, Double(decimals))
        return (v * factor).rounded() / factor
    }

    /// `https://photon.komoot.io/api/?q={enc}&lat={lat}&lon={lon}&limit={n}&location_bias_scale=
    /// {0.2|0.12}&lang=default[&osm_tag=place:city&osm_tag=place:town&osm_tag=place:municipality]`
    /// (position rounded: `biasPosition`).
    public static func photonURL(query: String, near: GeoPoint, limit: Int, settlementsOnly: Bool) -> URL {
        let bias = settlementsOnly ? 0.12 : 0.2
        let at = biasPosition(near)
        var s = "https://photon.komoot.io/api/?q=\(FormURLEncoding.encode(query))&lat=\(NavNumberFormat.javaString(at.lat))"
            + "&lon=\(NavNumberFormat.javaString(at.lon))&limit=\(limit)&location_bias_scale=\(NavNumberFormat.javaString(bias))&lang=default"
        if settlementsOnly { s += "&osm_tag=place:city&osm_tag=place:town&osm_tag=place:municipality" }
        return URL(string: s)!
    }

    /// `https://nominatim.openstreetmap.org/search?q={enc}&format=jsonv2&addressdetails=1&limit=20`
    /// `[&viewbox={lon-1.6},{lat+1.6},{lon+1.6},{lat-1.6}&bounded=0]` around `biasPosition(near)`,
    /// each edge rounded to 2 decimals.
    public static func nominatimURL(query: String, near: GeoPoint?) -> URL {
        var s = "https://nominatim.openstreetmap.org/search?q=\(FormURLEncoding.encode(query))&format=jsonv2&addressdetails=1&limit=20"
        if let near {
            let d = 1.6
            let at = biasPosition(near)
            func edge(_ v: Double) -> String { NavNumberFormat.javaString(roundedCoordinate(v, decimals: 2)) }
            s += "&viewbox=\(edge(at.lon - d)),\(edge(at.lat + d)),\(edge(at.lon + d)),\(edge(at.lat - d))&bounded=0"
        }
        return URL(string: s)!
    }

    /// The same without a position: the best known place with that name, anywhere.
    static func photonURL(query: String, limit: Int) -> URL {
        URL(string: "https://photon.komoot.io/api/?q=\(FormURLEncoding.encode(query))&limit=\(limit)&lang=default")!
    }

    private func fetchPhoton(_ url: URL) async throws -> [ScoredPlace] {
        let data = try await NavHTTP.fetch(http, NavHTTP.getRequest(url, policy: .names), maxBytes: NavHTTPPolicy.names.maxBytes)
        return try Self.parsePhoton(data)
    }

    private func fetchNominatim(_ q: String, near: GeoPoint?) async throws -> [ScoredPlace] {
        let url = Self.nominatimURL(query: q, near: near)
        var request = NavHTTP.getRequest(url)
        // The names on the signs, as Photon's `lang=default`: iOS adds the phone's language by itself, and a phone in
        // English got «Simón Bolívar Park», which is not what was typed.
        request.headers["Accept-Language"] = "und"
        let data = try await NavHTTP.fetch(http, request, maxBytes: NavHTTPPolicy.getText.maxBytes)
        return try Self.parseNominatim(data)
    }

    // MARK: Parsing

    /// Photon GeoJSON: `features[].geometry.coordinates[lon,lat]`, name (blank → street → "Place"),
    /// type = osm_value (blank → type), importance = extent proxy + properties.importance.
    public static func parsePhoton(_ data: Data) throws -> [ScoredPlace] {
        let root = try NavJSON.parse(data)
        var out: [ScoredPlace] = []
        for f in root["features"].elements {
            guard let lon = f["geometry"]["coordinates"][0].doubleOrNil,
                  let lat = f["geometry"]["coordinates"][1].doubleOrNil else {
                throw NavServiceError.invalidJSON("Photon feature without coordinates")
            }
            guard GeoMath.isValidCoordinate(lat: lat, lon: lon) else { continue } // review SEC-1
            let p = f["properties"]
            guard p.object != nil else { throw NavServiceError.invalidJSON("Photon feature without properties") }
            var name = p["name"].string("")
            if name.isNavBlank { name = p["street"].string(""); if name.isNavBlank { name = "Place" } }
            var type = p["osm_value"].string("")
            if type.isNavBlank { type = p["type"].string("") }
            out.append(ScoredPlace(place: Place(name: name, lat: lat, lon: lon, category: type, subtitle: photonSubtitle(p)),
                                   type: type, importance: extentImportance(p) + p["importance"].double(0), nameMatch: name))
        }
        return out
    }

    /// Nominatim jsonv2 array: lat/lon arrive as strings; name blank → display_name before the
    /// first ',' → "Place"; type blank → addresstype; subtitle = display_name.
    public static func parseNominatim(_ data: Data) throws -> [ScoredPlace] {
        let root = try NavJSON.parse(data)
        guard root.array != nil else { throw NavServiceError.invalidJSON("Nominatim response is not an array") }
        var out: [ScoredPlace] = []
        for o in root.elements {
            guard o.object != nil, let lat = o["lat"].doubleOrNil, let lon = o["lon"].doubleOrNil else {
                throw NavServiceError.invalidJSON("Nominatim result without lat/lon")
            }
            guard GeoMath.isValidCoordinate(lat: lat, lon: lon) else { continue } // review SEC-1
            let display = o["display_name"].string("")
            var name = o["name"].string("")
            if name.isNavBlank {
                name = display.split(separator: ",", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? ""
                if name.isNavBlank { name = "Place" }
            }
            var type = o["type"].string("")
            if type.isNavBlank { type = o["addresstype"].string("") }
            out.append(ScoredPlace(place: Place(name: name, lat: lat, lon: lon, category: type, subtitle: display),
                                   type: type, importance: o["importance"].double(0), nameMatch: name))
        }
        return out
    }

    /// `min(0.9, |e2−e0|·|e1−e3|·80)` from `properties.extent[4]` (0 if absent).
    static func extentImportance(_ p: NavJSON) -> Double {
        let ext = p["extent"]
        guard ext.array != nil, ext.count >= 4 else { return 0 }
        let w = abs(ext[2].double(0) - ext[0].double(0))
        let h = abs(ext[1].double(0) - ext[3].double(0))
        return min(0.9, w * h * 80.0)
    }

    /// The distinct non-blank of city, county, state and country, without the place's own name. What it is goes in
    /// `category` (iOS deviation: Android writes OSM's own word first, «residential · …»).
    static func photonSubtitle(_ p: NavJSON) -> String {
        var parts: [String] = []
        for k in ["city", "county", "state", "country"] {
            let v = p[k].string("")
            if !v.isNavBlank && !parts.contains(v) && (k == "country" || v != p["name"].string("")) { parts.append(v) }
        }
        return parts.joined(separator: ", ")
    }

    // MARK: Ranking

    /// A word found in the address and not in the name: «Puente Balsillas», in Sabana de Occidente, is not «Puente de Occidente».
    static let addressWorth = 0.6
    /// Farther than this, a place that only holds some of the typed words is another place.
    static let partialMatchKm = 300.0
    /// Farther than this, a place gives way to a nearer one with the same words.
    static let otherCountryKm = 1_500.0

    /// iOS deviation: Android adds up the kind of place, its size and the distance, so a municipality 480 km away came
    /// before the station asked for. Here the typed words decide; size and distance only order what matches.
    public static func rank(_ items: [ScoredPlace], query: String, near: GeoPoint?) -> [Place] {
        ranked(items, query: query, near: near).places
    }

    /// Whether something in this part of the world has all the typed words in its name.
    static func hasWholeMatch(_ items: [ScoredPlace], query: String, near: GeoPoint) -> Bool {
        ranked(items, query: query, near: near).hasWhole
    }

    private static func ranked(_ items: [ScoredPlace], query: String, near: GeoPoint?) -> (places: [Place], hasWhole: Bool) {
        let all = PlaceText.words(query)
        let telling = all.filter { !PlaceText.fillers.contains($0) }
        let words = telling.isEmpty ? all : telling
        guard !words.isEmpty else { return ([], false) }
        let whole = words.joined(separator: " ")
        struct Scored { var place: Place; var score: Double; var km: Double?; var isWhole: Bool; var isNamed: Bool }
        var scored: [Scored] = []
        for item in items {
            let name = PlaceText.words(item.nameMatch), address = PlaceText.words(item.place.subtitle)
            var sum = 0.0, inName = 0
            for w in words {
                let n = name.map { PlaceText.likeness(w, $0) }.max() ?? 0
                if n > 0 { inName += 1 }
                sum += max(n, addressWorth * (address.map { PlaceText.likeness(w, $0) }.max() ?? 0))
            }
            // Only the address matches: something else in that town.
            guard inName > 0 else { continue }
            let coverage = sum / Double(words.count), isWhole = coverage >= 0.7
            let km = near.map { GeoMath.haversineKm($0.lat, $0.lon, item.place.lat, item.place.lon) }
            if !isWhole, coverage < 0.4 || (km ?? 0) > partialMatchKm { continue }
            let bare = name.filter { !PlaceText.fillers.contains($0) }.joined(separator: " ")
            // The name of a town alone means the town, also when a street here is called like it.
            let type = item.type.lowercased()
            // A bus stop carries the name of what is beside it.
            let likeName = transitStops.contains(type) ? -10.0 : bare == whole ? (settlements.contains(type) ? 50 : 25)
                : words.allSatisfy(name.contains) ? 10 : 0
            var place = item.place
            if let km, km < partialMatchKm { place.subtitle = withoutCountry(place.subtitle) }
            scored.append(Scored(place: place, score: coverage * 100 + likeName + typeWeight(item.type) * 0.15 + min(1, item.importance) * 10
                - distancePenalty(km ?? 0), km: km, isWhole: isWhole, isNamed: inName == words.count))
        }
        if scored.contains(where: { $0.isWhole && ($0.km ?? .infinity) < partialMatchKm }) {
            scored.removeAll { ($0.km ?? 0) > otherCountryKm }
        }
        let sorted = scored.enumerated().sorted { a, b in
            a.element.score != b.element.score ? a.element.score > b.element.score : a.offset < b.offset
        }.map(\.element.place)
        let towns = sorted.filter { ["city", "town", "village"].contains($0.category) }
        var out: [Place] = []
        for p in sorted where out.count < 12 {
            // A municipality is drawn around its town: its middle is a field, the town is where one goes.
            if p.category == "administrative", towns.contains(where: {
                PlaceText.fold($0.name) == PlaceText.fold(p.name) && GeoMath.approxMetres($0.lat, $0.lon, p.lat, p.lon) < 20_000
            }) { continue }
            // One place mapped twice (a node and its outline, two services).
            let isRepeated = out.contains {
                PlaceText.fold($0.name) == PlaceText.fold(p.name) && GeoMath.approxMetres($0.lat, $0.lon, p.lat, p.lon) < 250
            }
            if !isRepeated { out.append(p) }
        }
        return (out, scored.contains { $0.isNamed && ($0.km ?? 0) <= otherCountryKm })
    }

    /// «Villa del Alto, Provincia, País» → without the last part: near the rider it is their own country.
    private static func withoutCountry(_ address: String) -> String {
        let parts = address.components(separatedBy: ", ")
        return parts.count > 1 ? parts.dropLast().joined(separator: ", ") : address
    }

    /// 5 km: 7 · 50 km: 31 · 500 km: 68 · 5 000 km: 108. Never enough to beat a word more in common.
    public static func distancePenalty(_ km: Double) -> Double { 12 * log2(1 + max(0, km) / 10) }

    /// Place-type weight (city/municipality 100 … else 20).
    public static func typeWeight(_ type: String) -> Double {
        switch type.lowercased() {
        case "city", "municipality": return 100
        case "town": return 88
        case "administrative", "county", "state", "region": return 70
        case "village": return 60
        case "suburb", "borough", "quarter", "neighbourhood", "neighborhood": return 45
        case "highway", "road", "residential": return 30
        case "locality", "hamlet": return 25
        case "isolated_dwelling", "farm", "allotments": return 8
        case "station", "bus_stop", "tram_stop", "subway_entrance": return 12
        default: return 20
        }
    }

    // MARK: POI chips

    /// Overpass tag search for a chip, results rewritten for display like the dash
    /// (`withDistance`): category = chip label, subtitle = "<distance> · <old subtitle>", nearest first.
    public func nearby(_ chip: PoiChip, near: GeoPoint, units: MapUnits = .metric,
                       decimalSeparator: Character = ".", in area: SearchArea? = nil) async throws -> [Place] {
        // Along a plan's road: in riding order, and the row says at which kilometre.
        if let area, area.road != nil {
            return try await along(area, tag: chip.query)
        }
        let list = Array(try await whenFree {
            try await self.overpass.nearbyByTag(chip.query, lat: near.lat, lon: near.lon, radii: Self.nearRadiiM, maxResults: Self.nearbyAsked)
        }.prefix(Self.nearbyShown))
        return Self.withDistance(list, from: near, label: chip.label, units: units, decimalSeparator: decimalSeparator)
    }

    /// `GpxDashUi.withDistance`: tags each POI with its planar distance and sorts nearest first.
    public static func withDistance(_ list: [Place], from: GeoPoint, label: String, units: MapUnits,
                                    decimalSeparator: Character = ".") -> [Place] {
        let tagged: [(Place, Double)] = list.map { p in
            let d = GeoMath.approxMetres(from.lat, from.lon, p.lat, p.lon)
            let dist = NavFormat.formatDistance(d, units: units, decimalSeparator: decimalSeparator)
            let sub = [dist, p.subtitle].filter { !$0.isNavBlank }.joined(separator: " · ")
            var q = p
            q.category = label
            q.subtitle = sub
            return (q, d)
        }
        return tagged.enumerated().sorted { a, b in
            a.element.1 != b.element.1 ? a.element.1 < b.element.1 : a.offset < b.offset
        }.map { $0.element.0 }
    }

    // MARK: Cache

    private func cacheGet(_ key: String) -> [Place]? {
        lock.lock(); defer { lock.unlock() }
        guard let v = cache[key] else { return nil }
        if let i = cacheOrder.firstIndex(of: key) { cacheOrder.remove(at: i) }
        cacheOrder.append(key)
        return v
    }

    private func cachePut(_ key: String, _ value: [Place]) {
        lock.lock(); defer { lock.unlock() }
        if cache[key] != nil, let i = cacheOrder.firstIndex(of: key) { cacheOrder.remove(at: i) }
        cache[key] = value
        cacheOrder.append(key)
        while cacheOrder.count > cacheCapacity {
            let eldest = cacheOrder.removeFirst()
            cache[eldest] = nil
        }
    }

    /// Number of cached queries (diagnostics / tests).
    public var cachedQueryCount: Int {
        lock.lock(); defer { lock.unlock() }
        return cache.count
    }
}
