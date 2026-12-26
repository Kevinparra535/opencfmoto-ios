// SPDX-License-Identifier: AGPL-3.0-or-later
//
// What the rider means by what they typed (docs/spec/navigation-dash.md §7.7): a point (coordinates, a pasted map
// link, a plus code), places of a kind («gasolinera», «EDS Villa del Alto», «Terpel», «hotel cerca de…») or a name.
// A search service takes «EDS Villa del Alto» as one name and finds nothing: the kind and the town are asked apart.

import Foundation

/// The kinds of place a rider looks for by what they are. The raw value is the category a found place carries.
public enum PlaceKind: String, Sendable, CaseIterable, Equatable {
    case fuel, cafe, restaurant, parking, hotel, atm, hospital, viewpoint

    /// `key=value` in OpenStreetMap.
    public var osmTag: String {
        switch self {
        case .hotel, .viewpoint: return "tourism=\(rawValue)"
        default: return "amenity=\(rawValue)"
        }
    }

    /// What a place without a name is called in the answers (`OverpassClient.parseNearby`): «Fuel».
    public var unnamed: String { rawValue.navCapitalizedFirst }

    public init?(osmTag: String) {
        guard let k = Self.allCases.first(where: { $0.osmTag == osmTag }) else { return nil }
        self = k
    }

    /// How riders write it (folded words), the longest first.
    var phrases: [String] {
        switch self {
        case .fuel:
            return ["estaciones de servicio", "estacion de servicio", "estaciones de gasolina", "estacion de gasolina",
                    "bombas de gasolina", "bomba de gasolina", "petrol stations", "petrol station", "fuel stations", "fuel station",
                    "gas stations", "gas station", "gasolineras", "gasolinera", "gasolina", "bencinera", "bomba", "petrol", "fuel", "eds"]
        case .cafe: return ["coffee shops", "coffee shop", "cafeterias", "cafeteria", "cafes", "cafe", "coffee"]
        case .restaurant: return ["restaurantes", "restaurante", "restaurants", "restaurant"]
        case .parking: return ["parqueaderos", "parqueadero", "estacionamientos", "estacionamiento", "aparcamientos", "aparcamiento", "parking"]
        case .hotel: return ["hospedajes", "hospedaje", "hoteles", "hostales", "hostal", "hotels", "hotel", "hostel"]
        case .atm: return ["cajeros automaticos", "cajero automatico", "cajeros", "cajero", "atms", "atm"]
        case .hospital: return ["hospitales", "hospital", "hospitals"]
        case .viewpoint: return ["miradores", "mirador", "viewpoints", "viewpoint", "lookout"]
        }
    }
}

public enum PlaceQuery: Sendable, Equatable {
    /// An exact point; `name` when it came with one.
    case point(GeoPoint, name: String?)
    /// A short map link: only its service knows where it goes.
    case link(URL, name: String?)
    /// The end of a plus code and the town it is read from.
    case plusCode(String, town: String?)
    /// Places of a kind: `named` (a fuel brand) and `town` as written, nil when the rider did not say.
    case kind(PlaceKind, named: String?, town: String?)
    case text(String)

    public init(_ typed: String) {
        let text = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        if let place = MapLink.read(text) { self = place; return }
        if let code = PlusCode.read(text) { self = code; return }
        self = Self.kind(in: text) ?? .text(text)
    }

    var isLink: Bool { if case .link = self { return true } else { return false } }
    /// A kind of place, with or without a town.
    public var isKind: Bool { if case .kind = self { return true } else { return false } }

    /// Fuel brands a rider names instead of the station.
    static let fuelBrands: Set<String> = [
        "terpel", "primax", "texaco", "biomax", "petromil", "brio", "mobil", "esso", "zeuss", "petrobras", "puma", "shell", "repsol",
        "cepsa", "bp", "pemex", "ypf", "copec", "petroperu", "petroecuador", "chevron", "omv", "petrom", "lukoil", "mol", "galp", "eni",
        "axion", "ipiranga", "octano",
    ]
    private static let joins: Set<String> = ["en", "cerca", "de", "del", "por", "near", "nearby", "in", "around", "close", "to", "by"]
    /// «cerca de mí»: around the rider, which is what no town means.
    private static let here: Set<String> = ["mi", "me", "aqui", "here", "cerca", "nearby", "near", "around"]

    private static func kind(in text: String) -> PlaceQuery? {
        let written = PlaceText.split(text)
        let words = written.map(PlaceText.fold)
        guard !words.isEmpty else { return nil }
        for kind in PlaceKind.allCases {
            for phrase in kind.phrases {
                let p = phrase.split(separator: " ").map(String.init)
                guard words.count >= p.count else { continue }
                let rest: ArraySlice<String>
                if Array(words.prefix(p.count)) == p {
                    rest = written.dropFirst(p.count)
                } else if Array(words.suffix(p.count)) == p {
                    rest = written.dropLast(p.count)
                } else {
                    continue
                }
                return split(kind, Array(rest))
            }
        }
        // A brand alone, or with a town: its stations.
        guard fuelBrands.contains(words[0]) || fuelBrands.contains(words[words.count - 1]) else { return nil }
        return split(.fuel, written)
    }

    private static func split(_ kind: PlaceKind, _ rest: [String]) -> PlaceQuery {
        var rest = rest
        var brand: String?
        if kind == .fuel, let i = rest.firstIndex(where: { fuelBrands.contains(PlaceText.fold($0)) }) {
            brand = rest.remove(at: i)
        }
        while let first = rest.first, joins.contains(PlaceText.fold(first)) { rest.removeFirst() }
        if rest.count == 1, here.contains(PlaceText.fold(rest[0])) { rest = [] }
        return .kind(kind, named: brand, town: rest.isEmpty ? nil : rest.joined(separator: " "))
    }
}

/// Words as they are compared: lower case, without accents or marks.
enum PlaceText {
    static func fold(_ s: String) -> String {
        s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX")).lowercased()
    }

    /// The words as written (letters and digits; everything else separates).
    static func split(_ s: String) -> [String] {
        s.split { !($0.isLetter || $0.isNumber) }.map(String.init)
    }

    static func words(_ s: String) -> [String] { split(fold(s)) }

    /// Words that say nothing about which place it is.
    static let fillers: Set<String> = ["de", "del", "la", "las", "el", "los", "y", "en", "the", "of", "and", "at", "no", "n", "nro"]

    /// 1: the same; less for the beginning of a word and for a slip of the finger; 0: another word.
    static func likeness(_ typed: String, _ word: String) -> Double {
        if typed == word { return 1 }
        if typed.count >= 2, word.hasPrefix(typed) { return 0.9 }
        let slips = typed.count >= 8 ? 2 : typed.count >= 5 ? 1 : 0
        guard slips > 0, abs(typed.count - word.count) <= slips, typed.first == word.first else { return 0 }
        return distance(typed, word) <= slips ? 0.75 : 0
    }

    private static func distance(_ a: String, _ b: String) -> Int {
        let a = Array(a), b = Array(b)
        var row = Array(0 ... b.count)
        for i in 1 ... a.count {
            var corner = row[0]
            row[0] = i
            for j in 1 ... b.count {
                let next = min(row[j] + 1, row[j - 1] + 1, corner + (a[i - 1] == b[j - 1] ? 0 : 1))
                corner = row[j]
                row[j] = next
            }
        }
        return row[b.count]
    }
}
