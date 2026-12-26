// SPDX-License-Identifier: AGPL-3.0-or-later
//
// Exact points pasted or typed in the search (docs/spec/navigation-dash.md §7.7): coordinates as maps and GPS devices
// write them, links of Google Maps, Apple Maps, Waze and OpenStreetMap, `geo:` addresses, and plus codes.

import Foundation

enum MapLink {
    /// nil: the text has no point and no map link.
    static func read(_ text: String) -> PlaceQuery? {
        if let p = coordinates(text) { return .point(p, name: nil) }
        guard let (url, before) = firstLink(in: text) else { return nil }
        return read(url, name: before)
    }

    /// `name`: what the share sheet wrote before the link.
    static func read(_ url: URL, name: String? = nil) -> PlaceQuery? {
        let link = url.absoluteString
        if url.scheme?.lowercased() == "geo" {
            // geo:lat,lon?q=lat,lon(Name) · geo:0,0?q=an address
            let body = String(link.dropFirst(4))
            let parts = body.split(separator: "?", maxSplits: 1).map(String.init)
            let q = value(["q"], in: URLComponents(string: "x:?" + (parts.count > 1 ? parts[1] : "")))
            if let q, let p = coordinates(q.components(separatedBy: "(")[0]) {
                return .point(p, name: name ?? between(q, "(", ")"))
            }
            if let p = parts.first.flatMap(coordinates), p.lat != 0 || p.lon != 0 { return .point(p, name: name ?? q) }
            return q.map(PlaceQuery.text)
        }
        guard let host = url.host?.lowercased() else { return nil }
        // Google may ask for its cookies first; the link it goes on to is inside.
        if host.hasPrefix("consent.google."), let next = value(["continue"], in: URLComponents(url: url, resolvingAgainstBaseURL: false)).flatMap(URL.init(string:)),
           next.host?.lowercased().hasPrefix("consent.") == false {
            return read(next, name: name)
        }
        let isShort = ["goo.gl", "maps.app.goo.gl", "g.co", "maps.apple", "osm.org"].contains(host)
        let isMap = isShort || host.hasPrefix("maps.") || host.contains("google.") && url.path.hasPrefix("/maps")
            || host.contains("waze.com") || host.hasSuffix("openstreetmap.org")
        guard isMap else { return nil }
        if isShort { return .link(url, name: name) }

        let parts = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let title = name ?? placeName(url) ?? value(["name"], in: parts)
        // Google writes the place itself after «!3d…!4d…»; «@…» is only where the camera was.
        if let p = lastPin(link.removingPercentEncoding ?? link) { return .point(p, name: title) }
        if let lat = value(["mlat"], in: parts).flatMap(Double.init), let lon = value(["mlon"], in: parts).flatMap(Double.init),
           let p = point(lat, lon) { return .point(p, name: title) }
        for key in ["q", "query", "ll", "coordinate", "destination", "daddr", "center"] {
            guard let v = value([key], in: parts), let p = coordinates(v) else { continue }
            let q = value(["q"], in: parts)
            return .point(p, name: title ?? (q.flatMap(coordinates) == nil ? q : nil))
        }
        for piece in url.pathComponents.reversed() {
            if let p = coordinates(piece.replacingOccurrences(of: "+", with: " ")) { return .point(p, name: title) }
            if piece.hasPrefix("@"), let p = coordinates(piece.dropFirst().split(separator: ",").prefix(2).joined(separator: ",")) {
                return .point(p, name: title)
            }
        }
        if let map = url.fragment?.components(separatedBy: "map=").last?.split(separator: "/"), map.count >= 3,
           let lat = Double(map[1]), let lon = Double(map[2].prefix { $0 != "&" }), let p = point(lat, lon) {
            return .point(p, name: title)
        }
        // No point in it (Google's phone app shares «name, address»): search for that.
        return (value(["q", "query", "address", "destination", "daddr"], in: parts) ?? title).map(PlaceQuery.text)
    }

    // MARK: Coordinates

    /// «4.6533, -74.0836» · «4.6533 -74.0836» · «4,6533; -74,0836» · «4°39'11.9"N 74°05'01.0"W» · «N 4.6533 W 74.0836».
    static func coordinates(_ text: String) -> GeoPoint? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "()[]"))
        guard t.count >= 3, t.count <= 60, t.contains(where: \.isNumber) else { return nil }
        return plain(t) ?? sexagesimal(t)
    }

    private static func plain(_ t: String) -> GeoPoint? {
        func number(_ s: Substring) -> Double? {
            let n = s.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "\u{2212}", with: "-")
            guard !n.isEmpty, n.allSatisfy({ $0.isASCII && ($0.isNumber || ".,-+".contains($0)) }) else { return nil }
            return Double(n.replacingOccurrences(of: ",", with: "."))
        }
        // «4,65; -74,08» first: there the comma is the decimal mark.
        for mark in [";", ",", " "] as [Character] {
            let parts = t.split(separator: mark, omittingEmptySubsequences: true)
            guard parts.count == 2, let lat = number(parts[0]), let lon = number(parts[1]) else { continue }
            // «Calle 7 72» is a street: without a comma, a point has decimals.
            if mark == " ", !(parts[0].contains(".") || parts[0].contains(",")) || !(parts[1].contains(".") || parts[1].contains(",")) { continue }
            return point(lat, lon)
        }
        return nil
    }

    private static func sexagesimal(_ t: String) -> GeoPoint? {
        var values: [(axis: Character, value: Double)] = []
        var numbers: [Double] = []
        var before: Character?
        var digits = ""
        func flush() {
            if let n = Double(digits.replacingOccurrences(of: ",", with: ".")) { numbers.append(n) }
            digits = ""
        }
        func close(_ axis: Character) {
            guard (1 ... 3).contains(numbers.count) else { numbers = []; return }
            let v = numbers[0] + (numbers.count > 1 ? numbers[1] / 60 : 0) + (numbers.count > 2 ? numbers[2] / 3600 : 0)
            values.append((axis, "SWO".contains(axis) ? -v : v))
            numbers = []
        }
        for c in t.uppercased() {
            if c.isASCII, c.isNumber || c == "." {
                digits.append(c)
            } else if c == ",", !digits.isEmpty, before != nil || !digits.contains(".") {
                digits.append(c) // «11,9"»
            } else if "NSEWO".contains(c) {
                flush()
                if let b = before, !numbers.isEmpty { close(b); before = c } else if numbers.isEmpty { before = c } else { close(c) }
            } else if c.isLetter {
                return nil
            } else {
                flush()
            }
        }
        flush()
        if let b = before, !numbers.isEmpty { close(b) }
        guard values.count == 2, let lat = values.first(where: { "NS".contains($0.axis) })?.value,
              let lon = values.first(where: { "EWO".contains($0.axis) })?.value else { return nil }
        return point(lat, lon)
    }

    private static func point(_ lat: Double, _ lon: Double) -> GeoPoint? {
        GeoMath.isValidCoordinate(lat: lat, lon: lon) ? GeoPoint(lat: lat, lon: lon) : nil
    }

    // MARK: Pieces of a link

    private static func firstLink(in text: String) -> (URL, String?)? {
        for word in text.components(separatedBy: .whitespacesAndNewlines) where !word.isEmpty {
            let low = word.lowercased()
            let whole = low.hasPrefix("http://") || low.hasPrefix("https://") || low.hasPrefix("geo:") ? word
                : ["maps.app.goo.gl/", "goo.gl/maps/", "maps.google.", "www.google.", "google.com/maps", "maps.apple.com/", "maps.apple/",
                   "waze.com/", "www.waze.com/", "ul.waze.com/"].contains(where: low.hasPrefix) ? "https://" + word : nil
            guard let whole, let url = URL(string: whole) else { continue }
            let before = text.components(separatedBy: word)[0].trimmingCharacters(in: .whitespacesAndNewlines)
                .components(separatedBy: .newlines)[0]
            return (url, before.isEmpty ? nil : before)
        }
        return nil
    }

    private static func value(_ keys: [String], in parts: URLComponents?) -> String? {
        for key in keys {
            guard let v = parts?.queryItems?.first(where: { $0.name.lowercased() == key })?.value else { continue }
            let text = v.replacingOccurrences(of: "+", with: " ").trimmingCharacters(in: .whitespaces)
            if !text.isEmpty { return text }
        }
        return nil
    }

    /// `/maps/place/<name>/…`
    private static func placeName(_ url: URL) -> String? {
        let p = url.pathComponents
        guard let i = p.firstIndex(of: "place"), i + 1 < p.count else { return nil }
        let name = p[i + 1].replacingOccurrences(of: "+", with: " ").trimmingCharacters(in: .whitespaces)
        return name.isEmpty || name.hasPrefix("@") || coordinates(name) != nil ? nil : name
    }

    private static func lastPin(_ link: String) -> GeoPoint? {
        guard let at = link.range(of: "!3d", options: .backwards) else { return nil }
        let rest = link[at.upperBound...]
        guard let mid = rest.range(of: "!4d"), let lat = Double(rest[..<mid.lowerBound]),
              let lon = Double(rest[mid.upperBound...].prefix { $0.isNumber || $0 == "." || $0 == "-" }) else { return nil }
        return point(lat, lon)
    }

    private static func between(_ s: String, _ a: String, _ b: String) -> String? {
        guard let i = s.range(of: a), let j = s.range(of: b, range: i.upperBound ..< s.endIndex) else { return nil }
        let t = String(s[i.upperBound ..< j.lowerBound])
        return t.isEmpty ? nil : t
    }
}

/// Plus codes (Open Location Code): what Google Maps shows for a place without an address. A whole code is a point by
/// itself; its end («9QCJ+2V») needs a place nearby to be read from.
enum PlusCode {
    private static let alphabet = Array("23456789CFGHJMPQRVWX")
    /// Digits before the «+» of a whole code.
    private static let whole = 8

    static func read(_ text: String) -> PlaceQuery? {
        let words = text.split(whereSeparator: \.isWhitespace).map(String.init)
        guard let first = words.first?.trimmingCharacters(in: CharacterSet(charactersIn: ",")).uppercased(),
              let plus = first.firstIndex(of: "+") else { return nil }
        let head = first[..<plus], tail = first[first.index(after: plus)...]
        guard (4 ... whole).contains(head.count), head.count % 2 == 0, (2 ... 5).contains(tail.count),
              (head + tail).allSatisfy(alphabet.contains) else { return nil }
        if head.count == whole { return decode(first).map { .point($0, name: nil) } }
        let town = words.dropFirst().joined(separator: " ").trimmingCharacters(in: .whitespaces)
        return .plusCode(first, town: town.isEmpty ? nil : town)
    }

    /// The middle of the square of a whole code.
    static func decode(_ code: String) -> GeoPoint? {
        let digits = code.uppercased().filter { $0 != "+" }.compactMap(alphabet.firstIndex(of:))
        guard digits.count >= 10 else { return nil }
        var lat = -90.0, lon = -180.0, height = 400.0, width = 400.0
        for i in stride(from: 0, to: 10, by: 2) {
            height /= 20; width /= 20
            lat += Double(digits[i]) * height
            lon += Double(digits[i + 1]) * width
        }
        // Past ten digits, each one is a cell of a 4 × 5 grid.
        for d in digits.dropFirst(10) {
            height /= 5; width /= 4
            lat += Double(d / 4) * height
            lon += Double(d % 4) * width
        }
        let p = GeoPoint(lat: lat + height / 2, lon: lon + width / 2)
        return GeoMath.isValidCoordinate(lat: p.lat, lon: p.lon) ? p : nil
    }

    /// The point nearest `near` whose code ends like `short`.
    static func complete(_ short: String, near: GeoPoint) -> GeoPoint? {
        guard let plus = short.firstIndex(of: "+") else { return nil }
        let missing = whole - short.distance(from: short.startIndex, to: plus)
        guard missing > 0, missing % 2 == 0 else { return decode(short) }
        // The missing digits name a square of this side; take them from `near`, then step to the nearest square.
        let side = pow(20, 2 - Double(missing) / 2)
        var prefix = "", height = 400.0, width = 400.0
        var lat = min(max(near.lat, -90), 89.999999) + 90, lon = near.lon + 180
        for _ in 0 ..< missing / 2 {
            height /= 20; width /= 20
            let a = min(19, max(0, Int(lat / height))), b = min(19, max(0, Int(lon / width)))
            prefix += String([alphabet[a], alphabet[b]])
            lat -= Double(a) * height
            lon -= Double(b) * width
        }
        guard var p = decode(prefix + short) else { return nil }
        if near.lat + side / 2 < p.lat, p.lat - side >= -90 { p.lat -= side } else if near.lat - side / 2 > p.lat, p.lat + side <= 90 { p.lat += side }
        if near.lon + side / 2 < p.lon { p.lon -= side } else if near.lon - side / 2 > p.lon { p.lon += side }
        return p
    }
}
