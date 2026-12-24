// SPDX-License-Identifier: AGPL-3.0-or-later
// Schema v3: the NAMES of the fields a message carries, so one capture can say which message and which field
// may hold the fuel level or the ignition — never a value. A name must pass a strict filter; a denied name
// (location, identity, network, credentials, media) hides its whole subtree. Per field the export keeps only
// counts and a coarse span: how often it came, how often it changed, how many distinct values (capped), and
// for numbers a bucket such as «0…100». The values themselves stay in memory on the phone.
import Foundation

extension LocalTelemetryLab {
    public static let fieldLimit = 48
    static let distinctCap = 16
    static let shapeNodeBudget = 96
    static let shapeDepth = 6
    static let shapeKeysPerObject = 32
    static let shapeArrayItems = 8

    public enum FieldKind: String, Encodable, Sendable { case number, bool, string }

    /// The span of a number over the capture: enough to tell a 0–100 level from an rpm or a flag.
    public enum FieldRange: String, Encodable, Sendable {
        case flag = "0…1", small = "0…8", percent = "0…100", byte = "0…255", thousand = "0…1000",
             rpm = "0…20000", wider, negative

        static func of(min: Double, max: Double) -> FieldRange {
            if min < 0 { return .negative }
            for (top, range) in [(1.0, FieldRange.flag), (8, .small), (100, .percent), (255, .byte),
                                 (1000, .thousand), (20000, .rpm)] where max <= top {
                return range
            }
            return .wider
        }
    }

    public struct Field: Sendable, Encodable, Equatable, Identifiable {
        public let path: String
        public let kind: FieldKind
        public fileprivate(set) var occurrences = 0
        public fileprivate(set) var lastSecond = 0
        /// Messages in which the value differed from the previous one.
        public fileprivate(set) var changes = 0
        public var id: String { path }
        /// Distinct values seen; `distinctCap + 1` means «more».
        public var distinct: Int { seen.count }
        public var range: FieldRange? { kind == .number && occurrences > 0 ? .of(min: low, max: high) : nil }
        public var integers: Bool? { kind == .number && occurrences > 0 ? whole : nil }

        // Phone only, never exported.
        fileprivate var last: Double?
        fileprivate var seen: Set<Double> = []
        fileprivate var low = Double.infinity
        fileprivate var high = -Double.infinity
        fileprivate var whole = true

        init(path: String, kind: FieldKind) {
            self.path = path
            self.kind = kind
        }

        fileprivate mutating func add(_ value: Double, second: Int) {
            occurrences += 1
            lastSecond = second
            if let last, last != value { changes += 1 }
            last = value
            if seen.count <= LocalTelemetryLab.distinctCap { seen.insert(value) }
            guard kind == .number else { return }
            low = Swift.min(low, value)
            high = Swift.max(high, value)
            if value.rounded() != value { whole = false }
        }

        private enum CodingKeys: String, CodingKey {
            case path, kind, occurrences, lastSecond, changes, distinct, range, integers
        }

        public func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(path, forKey: .path)
            try c.encode(kind, forKey: .kind)
            try c.encode(occurrences, forKey: .occurrences)
            try c.encode(lastSecond, forKey: .lastSecond)
            try c.encode(changes, forKey: .changes)
            try c.encode(distinct, forKey: .distinct)
            try c.encodeIfPresent(range, forKey: .range)
            try c.encodeIfPresent(integers, forKey: .integers)
        }
    }

    /// One leaf of one message: a filtered path, its kind and its value (the value never leaves the phone).
    struct Leaf: Equatable {
        let path: String
        let kind: FieldKind
        let value: Double
    }

    /// Adds one message's leaves to a group's fields; a path beyond `fieldLimit` is counted, not kept.
    static func merge(_ leaves: [Leaf], into fields: inout [Field], omitted: inout Int, second: Int) {
        for leaf in leaves {
            if let i = fields.firstIndex(where: { $0.path == leaf.path && $0.kind == leaf.kind }) {
                fields[i].add(leaf.value, second: second)
            } else if fields.count < fieldLimit {
                var field = Field(path: leaf.path, kind: leaf.kind)
                field.add(leaf.value, second: second)
                fields.append(field)
            } else {
                omitted += 1
            }
        }
    }

    /// Walks a JSON object and lists its leaves. `vehicleOnly` opens only under telemetry / vehicle / engine /
    /// sensors (setup and unknown media); otherwise the whole body.
    struct Shapes: Decodable {
        static let scopeKey = CodingUserInfoKey(rawValue: "LocalTelemetryLab.shapes")!
        static let vehicleNodes: Set<String> = ["telemetry", "vehicle", "engine", "sensors"]

        private struct AnyKey: CodingKey {
            let stringValue: String
            var intValue: Int? { nil }
            init?(stringValue: String) { self.stringValue = stringValue }
            init?(intValue: Int) { nil }
        }

        private(set) var leaves: [Leaf] = []
        private var budget = LocalTelemetryLab.shapeNodeBudget

        init(from decoder: Decoder) throws {
            _ = try decoder.container(keyedBy: AnyKey.self)
            let vehicleOnly = decoder.userInfo[Self.scopeKey] as? Bool ?? true
            visit(decoder, path: [], depth: 0, open: !vehicleOnly)
            var once = Set<String>()
            leaves = leaves.filter { once.insert($0.path).inserted }
        }

        private mutating func visit(_ decoder: Decoder, path: [String], depth: Int, open: Bool) {
            guard depth <= LocalTelemetryLab.shapeDepth, budget > 0 else { return }
            budget -= 1
            if let node = try? decoder.container(keyedBy: AnyKey.self) {
                let keys = node.allKeys.map(\.stringValue).sorted().prefix(LocalTelemetryLab.shapeKeysPerObject)
                for name in keys where FieldName.allowed(name) {
                    guard let key = AnyKey(stringValue: name), let child = try? node.superDecoder(forKey: key) else { continue }
                    visit(child, path: path + [name], depth: depth + 1, open: open || Self.vehicleNodes.contains(name))
                }
            } else if var items = try? decoder.unkeyedContainer() {
                for _ in 0..<LocalTelemetryLab.shapeArrayItems {
                    guard !items.isAtEnd, budget > 0, let child = try? items.superDecoder() else { break }
                    visit(child, path: path + ["[]"], depth: depth + 1, open: open)
                }
            } else if open, !path.isEmpty, let single = try? decoder.singleValueContainer() {
                let joined = path.joined(separator: ".")
                if let flag = try? single.decode(Bool.self) {
                    leaves.append(Leaf(path: joined, kind: .bool, value: flag ? 1 : 0))
                } else if let number = try? single.decode(Double.self), number.isFinite {
                    leaves.append(Leaf(path: joined, kind: .number, value: number))
                } else if let text = try? single.decode(String.self) {
                    leaves.append(Leaf(path: joined, kind: .string, value: FieldName.fingerprint(text)))
                }
            }
        }
    }

    /// The filter every field name passes before it is kept or walked into.
    enum FieldName {
        /// Words that hide a field and everything under it: where the rider is, who they are, the network,
        /// credentials, and media or messages.
        static let denied: Set<String> = [
            "lat", "latitude", "lon", "lng", "long", "longitude", "gps", "gnss", "geo", "location", "loc", "position",
            "pos", "coord", "coords", "coordinate", "coordinates", "address", "addr", "ssid", "bssid", "mac", "wifi",
            "password", "pass", "passwd", "pwd", "pin", "token", "secret", "key", "auth", "cert", "sign", "signature",
            "vin", "sn", "serial", "huid", "uuid", "udid", "imei", "imsi", "iccid", "phone", "tel", "mobile", "user",
            "username", "account", "name", "email", "mail", "ip", "host", "url", "uri", "path", "file", "ota", "ftp",
            "log", "sock", "contact", "contacts", "sms", "message", "msg", "title", "artist", "album", "song",
            "lyric", "lyrics", "id",
        ]

        static func allowed(_ name: String) -> Bool {
            let scalars = Array(name.unicodeScalars)
            guard (1...32).contains(scalars.count), isLetter(scalars[0]),
                  scalars.allSatisfy({ isLetter($0) || isDigit($0) || $0 == "_" }) else { return false }
            // Identifiers used as keys: long hex runs, six or more digits in a row.
            if scalars.count >= 8, scalars.allSatisfy({ $0.properties.isASCIIHexDigit }), scalars.contains(where: isDigit) {
                return false
            }
            var run = 0
            for s in scalars {
                run = isDigit(s) ? run + 1 : 0
                if run >= 6 { return false }
            }
            return words(name).allSatisfy { !denied.contains($0) }
        }

        /// camelCase, snake_case and letter/digit boundaries, lowercased: «fuelLevel_2» → fuel, level, 2.
        static func words(_ name: String) -> [String] {
            var out: [String] = []
            var current = ""
            var previous: Unicode.Scalar?
            for s in name.unicodeScalars {
                if s == "_" {
                    if !current.isEmpty { out.append(current) }
                    current = ""
                    previous = nil
                    continue
                }
                if let p = previous {
                    let lowerToUpper = isLower(p) && isUpper(s)
                    let letterDigit = isLetter(p) != isLetter(s)
                    if lowerToUpper || letterDigit, !current.isEmpty {
                        out.append(current)
                        current = ""
                    }
                }
                current.unicodeScalars.append(s)
                previous = s
            }
            if !current.isEmpty { out.append(current) }
            return out.map { $0.lowercased() }
        }

        /// A stand-in to count changes and distinct strings without keeping them (FNV-1a, 52 bits).
        static func fingerprint(_ text: String) -> Double {
            var h: UInt64 = 0xcbf29ce484222325
            for b in text.utf8 { h = (h ^ UInt64(b)) &* 0x100000001b3 }
            return Double(h & 0xF_FFFF_FFFF_FFFF)
        }

        private static func isLetter(_ s: Unicode.Scalar) -> Bool { isLower(s) || isUpper(s) }
        private static func isLower(_ s: Unicode.Scalar) -> Bool { ("a"..."z").contains(s) }
        private static func isUpper(_ s: Unicode.Scalar) -> Bool { ("A"..."Z").contains(s) }
        private static func isDigit(_ s: Unicode.Scalar) -> Bool { ("0"..."9").contains(s) }
    }
}
