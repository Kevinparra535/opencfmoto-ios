// SPDX-License-Identifier: AGPL-3.0-or-later
// The copy in the rider's own iCloud (docs/spec/rutas.md §13): what a new iPhone needs to go on where the old one was.
// The saved routes, home and the saved places, and each bike's consumption with its refuels.
//
// Never in it: the bike's Wi-Fi key, its code, its network's name or its serial; recorded rides; where the bike is
// parked; recent places; the riders' weight; the group's bikes; API keys. A bike is known again by a short number made
// from its network's name (`Bike.tag`), which says nothing about its key.

import Foundation

public struct CloudCopy: Sendable, Equatable, Codable {
    public static let version = 1

    public var v: Int
    public var savedAt: TimeInterval
    public var routes: [PlannedRoute]
    public var home: Place?
    public var favorites: [Place]
    public var markers: [Place]
    public var bikes: [Bike]

    public struct Bike: Sendable, Equatable, Codable, Identifiable {
        public var tag: Int
        /// The name the rider gave it; empty when it never got one.
        public var name: String
        public var profile: FuelProfile?
        public var load: RideLoad?
        public var log: RefuelLog
        public var odometer: FuelOdometerState

        public var id: Int { tag }
        public var hasAnything: Bool { profile != nil || !log.entries.isEmpty }
        /// What to call it on the phone it comes to.
        public var title: String { name.isEmpty ? profile?.name ?? "" : name }

        public init(tag: Int, name: String, profile: FuelProfile?, load: RideLoad?, log: RefuelLog, odometer: FuelOdometerState) {
            self.tag = tag; self.name = name; self.profile = profile; self.load = load; self.log = log
            // The last position of the counter is not needed to go on counting.
            var o = odometer
            o.last = nil
            o.openBlindSinceMs = nil
            self.odometer = o
        }
    }

    public struct Counts: Sendable, Equatable {
        public var routes, places, bikes, refuels: Int
        public init(routes: Int = 0, places: Int = 0, bikes: Int = 0, refuels: Int = 0) {
            self.routes = routes; self.places = places; self.bikes = bikes; self.refuels = refuels
        }
        public var isEmpty: Bool { routes + places + bikes + refuels == 0 }
    }

    /// - Parameter routes: all of the phone's; drafts stay out, and so do the bikes of the group.
    public init(savedAt: TimeInterval, routes: [PlannedRoute], home: Place?, favorites: [Place], markers: [Place], bikes: [Bike]) {
        v = Self.version
        self.savedAt = savedAt
        self.routes = routes.filter { !$0.isDraft }.map { r in
            var r = r
            r.party = []
            return r
        }.sorted { $0.id.uuidString < $1.id.uuidString }
        self.home = home
        // The parked bike's pin is among the markers too.
        self.favorites = favorites.filter { $0.category != "parking" }
        self.markers = markers.filter { $0.category != "parking" }
        self.bikes = bikes.filter(\.hasAnything).sorted { $0.tag < $1.tag }
    }

    /// Home is among the favourites and the markers as well: each place counts once.
    public static func countPlaces(home: Place?, favorites: [Place], markers: [Place]) -> Int {
        joined(markers, with: joined(favorites, with: home.map { [$0] } ?? [])).count
    }

    public var counts: Counts {
        Counts(routes: routes.count, places: Self.countPlaces(home: home, favorites: favorites, markers: markers), bikes: bikes.count,
               refuels: bikes.reduce(0) { $0 + $1.log.entries.filter(\.kind.isRefuel).count })
    }

    public func hasSameContents(as other: CloudCopy) -> Bool {
        var b = other
        b.savedAt = savedAt
        return self == b
    }

    // MARK: The bike's number

    /// The same bike on another phone: 16 bits of its network's name, which the bike itself shows to everybody. The
    /// garage's own id is not used: it comes from the whole code, key included.
    public static func tag(ssid: String) -> Int {
        // FNV-1a, folded.
        var h: UInt32 = 2_166_136_261
        for b in ssid.utf8 { h = (h ^ UInt32(b)) &* 16_777_619 }
        return Int((h >> 16) ^ (h & 0xFFFF))
    }

    // MARK: Written and read

    public func data() -> Data? {
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys]
        return try? e.encode(self)
    }

    public enum Reading: Sendable, Equatable {
        case copy(CloudCopy)
        /// Written by a newer version of the app.
        case newer
        case unreadable
    }

    private struct Header: Decodable { var v: Int }
    private struct Lenient<T: Decodable>: Decodable {
        var value: T?
        init(from decoder: Decoder) throws { value = try? T(from: decoder) }
    }

    public static func read(_ data: Data) -> Reading {
        let d = JSONDecoder()
        guard let header = try? d.decode(Header.self, from: data) else { return .unreadable }
        guard header.v <= version else { return .newer }
        guard let copy = try? d.decode(CloudCopy.self, from: data) else { return .unreadable }
        return .copy(copy)
    }

    enum CodingKeys: String, CodingKey { case v, savedAt, routes, home, favorites, markers, bikes }

    /// Each entry on its own: one that does not read does not take the others with it.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func list<T: Decodable>(_ type: T.Type, _ key: CodingKeys) -> [T] {
            ((try? c.decodeIfPresent([Lenient<T>].self, forKey: key)) ?? nil)?.compactMap(\.value) ?? []
        }
        self.init(savedAt: try c.decode(TimeInterval.self, forKey: .savedAt), routes: list(PlannedRoute.self, .routes),
                  home: (try? c.decodeIfPresent(Place.self, forKey: .home)) ?? nil, favorites: list(Place.self, .favorites),
                  markers: list(Place.self, .markers), bikes: list(Bike.self, .bikes))
    }

    /// When it does not fit: without the small pictures of the roads (drawn again when a route opens) and with the last
    /// refuels of each bike only.
    public func lighter() -> CloudCopy {
        var c = self
        c.routes = routes.map { r in
            var r = r
            r.outline = nil
            return r
        }
        c.bikes = bikes.map { b in
            var b = b
            b.log.entries = Array(b.log.entries.suffix(200))
            return b
        }
        return c
    }

    // MARK: Joining it with what the phone has

    /// The routes the phone is missing, and those changed later in the copy. The phone's own group and picture stay.
    public static func newRoutes(_ copy: [PlannedRoute], over mine: [PlannedRoute]) -> [PlannedRoute] {
        var room = max(0, PlannedRouteStore.maxRoutes - mine.count)
        return copy.compactMap { r in
            guard let own = mine.first(where: { $0.id == r.id }) else {
                guard room > 0 else { return nil }
                room -= 1
                return r
            }
            guard r.updatedAt > own.updatedAt else { return nil }
            var r = r
            r.party = own.party
            r.outline = r.outline ?? own.outline
            return r
        }
    }

    /// The phone's list first, then what it did not have.
    public static func joined(_ copy: [Place], with mine: [Place]) -> [Place] {
        copy.reduce(into: mine) { list, p in if !list.contains(where: { PlacesStore.same($0, p) }) { list.append(p) } }
    }
}
