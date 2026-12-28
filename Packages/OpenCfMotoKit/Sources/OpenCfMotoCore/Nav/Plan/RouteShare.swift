// SPDX-License-Identifier: AGPL-3.0-or-later
// A route to give away (docs/spec/rutas.md, «Compartir una ruta»): its places in order and how to go, without the road
// drawn — the other phone asks for its own. It travels whole inside a link or a QR, after the «#» that no browser sends
// to a server, or in a file.
//
// Never in it: the date, the load, the weights, how often it was ridden, or where the rider is. The home only when they
// ask for it, and never by its name.

import Foundation

public struct SharedRoute: Sendable, Equatable {
    public struct Stop: Sendable, Equatable {
        public var name: String
        public var point: GeoPoint
        /// What the map calls it (only in a file: a code has no room).
        public var category: String
        public var kind: PlanStopKind
        public var stayMin: Int
        public var leaveMin: Int?
        public var note: String
    }

    public var name: String
    /// nil: it begins at the first stop.
    public var start: Stop?
    public var stops: [Stop]
    public var roundTrip: Bool
    public var avoids: Set<RoadKind>
    public var curvy: Bool
    public var dayHours: Double?
    /// The road of who gives it, to say something before asking for another. 0: not known.
    public var km: Int
    public var minutes: Int

    /// What there is to hide or to add.
    public struct Options: Sendable, Equatable {
        /// Begins at the first stop and ends at the last, and nothing is said of the home.
        public var hidesHome = true
        public var includesNotes = false
        public init(hidesHome: Bool = true, includesNotes: Bool = false) {
            self.hidesHome = hidesHome; self.includesNotes = includesNotes
        }
    }

    /// This close to the home is the home.
    static let homeM = 200.0
    static let maxPlaceName = 80
    public static func isHome(_ p: GeoPoint, _ home: Place) -> Bool { GeoMath.haversineM(home.point, p) <= homeM }

    /// - Parameters:
    ///   - timeline: the plan's own, for its distance.
    ///   - startName: what to call the start when it is the home («Salida»).
    public init(_ p: PlannedRoute, home: Place?, timeline: PlanTimeline?, options: Options, startName: String) {
        func isHome(_ q: GeoPoint) -> Bool { home.map { Self.isHome(q, $0) } ?? false }
        let kept = p.stops.enumerated().filter { !(options.hidesHome && isHome($0.element.place.point)) }
        name = String((p.title ?? "").prefix(PlannedRoute.maxNameLength))
        stops = kept.map { _, s in
            Stop(name: isHome(s.place.point) ? startName : String(s.place.name.prefix(Self.maxPlaceName)), point: s.place.point, category: s.place.category, kind: s.kind, stayMin: PlannedStop.clampStay(s.stayMin),
                 leaveMin: s.leaveMin, note: options.includesNotes ? String(s.note.prefix(PlannedStop.maxNoteLength)) : "")
        }
        func from(_ q: GeoPoint, _ name: String) -> Stop {
            Stop(name: name, point: q, category: "", kind: .other, stayMin: 0, leaveMin: nil, note: "")
        }
        switch p.start {
        case .home: start = options.hidesHome ? nil : home.map { from($0.point, startName) }
        case .here: start = nil
        case let .place(place): start = options.hidesHome && isHome(place.point) ? nil : from(place.point, isHome(place.point) ? startName : String(place.name.prefix(Self.maxPlaceName)))
        }
        roundTrip = p.roundTrip && start != nil
        avoids = p.options().avoids
        curvy = p.curvy
        dayHours = p.dayHours
        (km, minutes) = (0, 0)
        if let t = timeline, !t.isEstimate, t.stops.count == p.stops.count {
            // Without the way from the home and back to it.
            var legs = t.stops.map(\.leg) + (roundTrip ? [t.returnLeg].compactMap { $0 } : [])
            if start == nil {
                let first = kept.first?.offset ?? 0, last = kept.last?.offset ?? 0
                legs = first < last ? Array(legs[first + 1 ... last]) : []
            }
            km = Int((legs.reduce(0) { $0 + $1.distanceM } / 1000).rounded())
            minutes = Int((legs.reduce(0) { $0 + $1.durationSec } / 60).rounded())
        }
    }

    /// As a plan of whoever receives it. Without a start they come from wherever they are.
    public func plan(now: TimeInterval) -> PlannedRoute {
        func place(_ s: Stop) -> Place { Place(name: s.name, lat: s.point.lat, lon: s.point.lon, category: s.category) }
        return PlannedRoute(name: name, start: start.map { .place(place($0)) } ?? .here,
                            stops: stops.map { PlannedStop(place: place($0), kind: $0.kind, stayMin: $0.stayMin, note: $0.note, leaveMin: $0.leaveMin) },
                            roundTrip: roundTrip && start != nil, avoidTolls: avoids.contains(.toll), avoidHighways: avoids.contains(.motorway),
                            avoidFerries: avoids.contains(.ferry), avoidUnpaved: avoids.contains(.unpaved), curvy: curvy, dayHours: dayHours, createdAt: now)
    }
}

// MARK: - Inside a link

public extension SharedRoute {
    /// The page that opens the app with the route, or says how to get it (site/r/index.html).
    static let page = "https://kevinparra535.github.io/opencfmoto-ios/r/"
    static let scheme = "roadtrip"
    /// A code with more than this is too fine for the camera of a phone.
    static let maxQRLength = 1_200
    /// Nobody writes a route longer than this.
    static let maxPayload = 64 * 1024
    /// What came from somebody else's phone stays within what a trip can be.
    internal static func clampKm(_ n: Int) -> Int { min(max(n, 0), 50_000) }
    internal static func clampMinutes(_ n: Int) -> Int { min(max(n, 0), 100_000) }

    var link: String { Self.page + "#" + payload }
    /// nil: so long that a chat could cut it.
    var sendableLink: String? { link.utf8.count <= 4_000 ? link : nil }
    /// nil: too long for a code, it goes as a file.
    var code: String? { link.utf8.count <= Self.maxQRLength ? link : nil }

    /// The route in a link of either kind, or in the bare text of a code. nil: it is something else.
    static func payload(in text: String) -> String? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = t.lowercased()
        let page = Self.page.dropFirst("https://".count).lowercased()
        guard lower.hasPrefix(scheme + ":") || lower.hasPrefix("https://" + page) || lower.hasPrefix("https://" + page.dropLast()),
              let hash = t.firstIndex(of: "#"), BikeCard.payload(in: t) == nil else { return nil }
        // A sentence may go on right after the link: «…#AbC.»
        return String(t[t.index(after: hash)...].prefix { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") })
    }

    /// nil: damaged, cut short, or of a newer app.
    init?(link text: String) {
        guard let p = Self.payload(in: text) else { return nil }
        self.init(payload: p)
    }

    // Version 1: flags, name, start, stops, distance, and a check at the end; the figures as varints and each place as
    // the step from the one before (about a metre fine), in the letters a link may carry.
    private static let kinds: [PlanStopKind] = [.food, .fuel, .photo, .rest, .sleep, .other]
    private static let roads: [RoadKind] = [.motorway, .toll, .unpaved, .ferry]

    var payload: String {
        var w = ShareWriter()
        w.byte(1)
        var flags = roundTrip ? 1 : 0
        if start != nil { flags |= 2 }
        if curvy { flags |= 4 }
        if dayHours != nil { flags |= 8 }
        for (i, r) in Self.roads.enumerated() where avoids.contains(r) { flags |= 16 << i }
        w.byte(UInt8(flags))
        if let dayHours { w.byte(UInt8(min(max(dayHours * 2, 0), 255))) }
        w.text(name, PlannedRoute.maxNameLength)
        if let start { w.point(start.point); w.text(start.name, Self.maxPlaceName) }
        w.number(stops.count)
        for s in stops {
            var head = Self.kinds.firstIndex(of: s.kind) ?? 5
            if s.stayMin != s.kind.usualStayMin { head |= 16 }
            if s.leaveMin != nil { head |= 32 }
            if !s.note.isEmpty { head |= 64 }
            w.byte(UInt8(head))
            w.point(s.point)
            w.text(s.name, Self.maxPlaceName)
            if head & 16 != 0 { w.number(s.stayMin) }
            if let m = s.leaveMin { w.number(m) }
            if head & 64 != 0 { w.text(s.note, PlannedStop.maxNoteLength) }
        }
        w.number(max(0, km))
        w.number(max(0, minutes))
        return w.finished()
    }

    init?(payload: String) {
        guard var r = ShareReader(payload, max: Self.maxPayload), r.byte() == 1, let f = r.byte() else { return nil }
        let flags = Int(f)
        roundTrip = flags & 1 != 0
        curvy = flags & 4 != 0
        avoids = Set(Self.roads.enumerated().filter { flags & (16 << $0.offset) != 0 }.map(\.element))
        dayHours = nil
        if flags & 8 != 0 {
            guard let h = r.byte() else { return nil }
            dayHours = PlannedRoute.clampDayHours(Double(h) / 2)
        }
        guard let name = r.text(PlannedRoute.maxNameLength) else { return nil }
        self.name = name
        start = nil
        if flags & 2 != 0 {
            guard let p = r.point(), let n = r.text(Self.maxPlaceName) else { return nil }
            start = Stop(name: n, point: p, category: "", kind: .other, stayMin: 0, leaveMin: nil, note: "")
        }
        guard let count = r.number(), (1 ... PlannedRoute.maxTotalStops).contains(count) else { return nil }
        var out: [Stop] = []
        for _ in 0 ..< count {
            guard let h = r.byte(), let p = r.point(), let n = r.text(Self.maxPlaceName) else { return nil }
            let head = Int(h), kind = Self.kinds[min(head & 7, 5)]
            var s = Stop(name: n, point: p, category: "", kind: kind, stayMin: kind.usualStayMin, leaveMin: nil, note: "")
            if head & 16 != 0 { guard let m = r.number() else { return nil }; s.stayMin = PlannedStop.clampStay(m) }
            if head & 32 != 0 { guard let m = r.number() else { return nil }; s.leaveMin = PlannedStop.clampLeave(m) }
            if head & 64 != 0 { guard let t = r.text(PlannedStop.maxNoteLength) else { return nil }; s.note = t }
            out.append(s)
        }
        stops = out
        guard let k = r.number(), let m = r.number(), r.isAtEnd else { return nil }
        (km, minutes) = (Self.clampKm(k), Self.clampMinutes(m))
    }
}

// MARK: - In a file

/// `.roadtrip`: the same in JSON, so other programs can read it.
extension SharedRoute: Codable {
    public static let fileExtension = "roadtrip"
    public static let typeIdentifier = "io.github.kevinparra535.roadtrip.route"
    static let format = "roadtrip.route"

    /// It says it is one, read or not.
    public static func looksLikeFile(_ data: Data) -> Bool {
        let head = String(decoding: data.prefix(4096), as: UTF8.self)
        return head.hasPrefix("{") && head.contains("\"\(format)\"")
    }

    public func file() throws -> Data {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try e.encode(self)
    }

    /// nil: not a route, or damaged.
    public init?(file data: Data) {
        guard data.count <= 1024 * 1024, let r = try? JSONDecoder().decode(SharedRoute.self, from: data) else { return nil }
        self = r
    }

    private enum Key: String, CodingKey { case format, version, name, start, stops, roundTrip, avoids, curvy, dayHours, km, minutes }
    private struct FileStop: Codable {
        var name: String
        var lat: Double
        var lon: Double
        var category: String?
        var kind: PlanStopKind?
        var stayMin: Int?
        var leaveMin: Int?
        var note: String?

        init(_ s: Stop) {
            name = s.name; lat = s.point.lat; lon = s.point.lon
            category = s.category.isEmpty ? nil : s.category
            kind = s.kind; stayMin = s.stayMin; leaveMin = s.leaveMin
            note = s.note.isEmpty ? nil : s.note
        }

        var stop: Stop? {
            guard GeoMath.isValidCoordinate(lat: lat, lon: lon) else { return nil }
            let k = kind ?? .other
            return Stop(name: String(name.prefix(SharedRoute.maxPlaceName)), point: GeoPoint(lat: lat, lon: lon), category: String((category ?? "").prefix(40)), kind: k,
                        stayMin: PlannedStop.clampStay(stayMin ?? k.usualStayMin), leaveMin: leaveMin.map(PlannedStop.clampLeave),
                        note: String((note ?? "").prefix(PlannedStop.maxNoteLength)))
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Key.self)
        try c.encode(Self.format, forKey: .format)
        try c.encode(1, forKey: .version)
        try c.encode(name, forKey: .name)
        try c.encodeIfPresent(start.map(FileStop.init), forKey: .start)
        try c.encode(stops.map(FileStop.init), forKey: .stops)
        try c.encode(roundTrip, forKey: .roundTrip)
        try c.encode(avoids.map(\.rawValue).sorted(), forKey: .avoids)
        try c.encode(curvy, forKey: .curvy)
        try c.encodeIfPresent(dayHours, forKey: .dayHours)
        if km > 0 { try c.encode(km, forKey: .km) }
        if minutes > 0 { try c.encode(minutes, forKey: .minutes) }
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Key.self)
        func bad(_ k: Key) -> DecodingError { .dataCorruptedError(forKey: k, in: c, debugDescription: "not a route") }
        guard try c.decode(String.self, forKey: .format) == Self.format else { throw bad(.format) }
        guard try c.decode(Int.self, forKey: .version) == 1 else { throw bad(.version) }
        name = String((try c.decodeIfPresent(String.self, forKey: .name) ?? "").prefix(PlannedRoute.maxNameLength))
        let raw = try c.decode([FileStop].self, forKey: .stops), all = raw.compactMap(\.stop)
        guard all.count == raw.count, (1 ... PlannedRoute.maxTotalStops).contains(all.count) else { throw bad(.stops) }
        stops = all
        start = nil
        if let s = try c.decodeIfPresent(FileStop.self, forKey: .start) {
            guard let from = s.stop else { throw bad(.start) }
            start = from
        }
        roundTrip = try c.decodeIfPresent(Bool.self, forKey: .roundTrip) ?? false
        avoids = Set((try c.decodeIfPresent([String].self, forKey: .avoids) ?? []).compactMap(RoadKind.init(rawValue:)))
        curvy = try c.decodeIfPresent(Bool.self, forKey: .curvy) ?? false
        dayHours = try c.decodeIfPresent(Double.self, forKey: .dayHours).map(PlannedRoute.clampDayHours)
        km = Self.clampKm(try c.decodeIfPresent(Int.self, forKey: .km) ?? 0)
        minutes = Self.clampMinutes(try c.decodeIfPresent(Int.self, forKey: .minutes) ?? 0)
    }
}

// MARK: - For other apps

public extension SharedRoute {
    /// The stops as waypoints and the road as a track, cut where the route begins and ends. Without a road, its places
    /// in order (a GPX route).
    func gpx(road: Route?) -> String {
        let places = ([start] + stops.map { Optional($0) } + (roundTrip ? [start] : [])).compactMap { $0 }
        let marks = stops.map { TrackPoint(lat: $0.point.lat, lon: $0.point.lon, name: $0.name) }
        guard let road, !road.isDirectFallback, road.points.count > 1, let first = places.first, let last = places.last else {
            return GpxWriter.write(GpxTrack(name: name, points: places.map { TrackPoint(lat: $0.point.lat, lon: $0.point.lon, name: $0.name) }, waypoints: []),
                                   asRoute: true)
        }
        var line = road.points
        if start == nil {
            // The way from the home and back to it is nobody's business.
            func nearest(_ p: GeoPoint, _ range: Range<Int>) -> Int {
                range.min { GeoMath.approxMetres(line[$0].lat, line[$0].lon, p.lat, p.lon) < GeoMath.approxMetres(line[$1].lat, line[$1].lon, p.lat, p.lon) } ?? range.lowerBound
            }
            let a = nearest(first.point, 0 ..< line.count), b = nearest(last.point, a ..< line.count)
            line = a < b ? Array(line[a ... b]) : []
        }
        return GpxWriter.write(GpxTrack(name: name, points: line, waypoints: marks))
    }
}

// MARK: - Bytes

/// Varints, short texts and places, with a CRC-16 at the end, in base64url.
struct ShareWriter {
    private var bytes: [UInt8] = []
    private var last = (lat: 0, lon: 0)

    mutating func byte(_ b: UInt8) { bytes.append(b) }

    mutating func number(_ n: Int) {
        var v = UInt64(bitPattern: Int64(n))
        while v >= 0x80 { bytes.append(UInt8(v & 0x7F) | 0x80); v >>= 7 }
        bytes.append(UInt8(v))
    }

    mutating func text(_ s: String, _ max: Int) {
        let utf8 = Array(String(s.prefix(max)).utf8)
        number(utf8.count)
        bytes += utf8
    }

    mutating func point(_ p: GeoPoint) {
        let at = (lat: Int((p.lat * 1e5).rounded()), lon: Int((p.lon * 1e5).rounded()))
        signed(at.lat - last.lat)
        signed(at.lon - last.lon)
        last = at
    }

    private mutating func signed(_ n: Int) { number(n < 0 ? -n * 2 - 1 : n * 2) }

    func finished() -> String {
        let crc = shareCheck(bytes)
        return Data(bytes + [UInt8(crc >> 8), UInt8(crc & 0xFF)]).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }
}

struct ShareReader {
    private var bytes: [UInt8]
    private var i = 0
    private var last = (lat: 0, lon: 0)

    init?(_ text: String, max: Int) {
        guard text.utf8.count <= max else { return nil }
        var t = text.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        t += String(repeating: "=", count: (4 - t.utf8.count % 4) % 4)
        guard let data = Data(base64Encoded: t), data.count > 4 else { return nil }
        let all = [UInt8](data), body = Array(all.dropLast(2))
        guard shareCheck(body) == UInt16(all[all.count - 2]) << 8 | UInt16(all[all.count - 1]) else { return nil }
        bytes = body
    }

    var isAtEnd: Bool { i == bytes.count }

    mutating func byte() -> UInt8? {
        guard i < bytes.count else { return nil }
        defer { i += 1 }
        return bytes[i]
    }

    mutating func number() -> Int? {
        var v: UInt64 = 0
        for shift in stride(from: 0, to: 35, by: 7) {
            guard let b = byte() else { return nil }
            v |= UInt64(b & 0x7F) << UInt64(shift)
            if b & 0x80 == 0 { return Int(v) }
        }
        return nil
    }

    mutating func text(_ max: Int) -> String? {
        guard let n = number(), n >= 0, n <= bytes.count - i else { return nil }
        defer { i += n }
        guard let s = String(validatingUTF8: bytes[i ..< i + n].map { CChar(bitPattern: $0) } + [0]) else { return nil }
        // One line, whatever the other phone wrote.
        var line = String.UnicodeScalarView()
        line.append(contentsOf: s.unicodeScalars.map { $0.properties.generalCategory == .control ? " " : $0 })
        return String(String(line).prefix(max))
    }

    mutating func point() -> GeoPoint? {
        guard let a = signed(), let b = signed() else { return nil }
        last = (last.lat + a, last.lon + b)
        let p = GeoPoint(lat: Double(last.lat) / 1e5, lon: Double(last.lon) / 1e5)
        return GeoMath.isValidCoordinate(lat: p.lat, lon: p.lon) ? p : nil
    }

    private mutating func signed() -> Int? { number().map { $0 & 1 == 0 ? $0 / 2 : -($0 + 1) / 2 } }
}

/// CRC-16/CCITT.
private func shareCheck(_ bytes: [UInt8]) -> UInt16 {
    var crc: UInt16 = 0xFFFF
    for b in bytes {
        crc ^= UInt16(b) << 8
        for _ in 0 ..< 8 { crc = crc & 0x8000 != 0 ? (crc << 1) ^ 0x1021 : crc << 1 }
    }
    return crc
}
