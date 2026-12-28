// SPDX-License-Identifier: AGPL-3.0-or-later
// The card of a bike (docs/spec/rutas.md, «Rodada»): which bike it is, how far a full tank takes it and what it
// carries this time. It travels in a QR or a link, after the «#» that no browser sends to a server.
//
// Never in it: who rides it, a phone number, a position, the name given to the bike in the Garage or its dash's Wi-Fi.

import Foundation

public struct BikeCard: Sendable, Equatable, Hashable, Codable, Identifiable {
    /// Of this phone only: it does not travel.
    public var id: UUID
    /// The model («450CL-C»). Empty: not known.
    public var name: String
    /// Kilometres of a full tank down to the reserve, with `load`.
    public var rangeKm: Int
    public var load: RideLoad
    /// From tanks the rider logged; false: from the maker's figures or a rough answer.
    public var isMeasured: Bool

    public static let maxNameLength = 40
    /// Less than this is a mistake, and so is more.
    public static let rangeLimits = 40 ... 1_500

    /// nil: that range cannot be one.
    public init?(id: UUID = UUID(), name: String, rangeKm: Double, load: RideLoad = .solo, isMeasured: Bool = false) {
        guard rangeKm.isFinite, rangeKm >= Double(Self.rangeLimits.lowerBound), rangeKm <= Double(Self.rangeLimits.upperBound) else { return nil }
        self.id = id
        self.name = Self.clean(name)
        // Down: the group counts on it.
        self.rangeKm = Int(rangeKm.rounded(.down))
        self.load = load
        self.isMeasured = isMeasured
    }

    /// One of the catalogue, with what it carries.
    public init?(_ entry: FuelCatalogEntry, load: RideLoad = .solo) {
        let full = entry.tankL * (1 - Double(entry.reservePct) / 100) * entry.seedKmPerL * LoadRule.factor(load)
        self.init(name: entry.model, rangeKm: full, load: load)
    }

    /// For who only knows roughly how far theirs goes: the least of each answer.
    public static let roughRanges = [150, 220, 300]

    /// The same bike going the same way, whoever added it.
    public func isLike(_ o: BikeCard) -> Bool {
        name == o.name && rangeKm == o.rangeKm && load == o.load && isMeasured == o.isMeasured
    }

    private static func clean(_ s: String) -> String {
        String(s.trimmingCharacters(in: .whitespacesAndNewlines).prefix(maxNameLength))
    }

    // MARK: Kept with the plan

    private enum Key: String, CodingKey { case id, name, rangeKm, load, isMeasured }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Key.self)
        guard let card = BikeCard(id: try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID(), name: try c.decodeIfPresent(String.self, forKey: .name) ?? "",
                                  rangeKm: Double(try c.decode(Int.self, forKey: .rangeKm)),
                                  load: (try? c.decodeIfPresent(RideLoad.self, forKey: .load)) ?? .solo,
                                  isMeasured: try c.decodeIfPresent(Bool.self, forKey: .isMeasured) ?? false) else {
            throw DecodingError.dataCorruptedError(forKey: .rangeKm, in: c, debugDescription: "not a range")
        }
        self = card
    }
}

// MARK: - Inside a link

public extension BikeCard {
    /// The page that hands the card to the app, or says how to get it (site/m/index.html).
    static let page = "https://kevinparra535.github.io/opencfmoto-ios/m/"
    private static let scheme = SharedRoute.scheme + "://m"
    /// «M», so the code of a route never passes for one.
    private static let mark: UInt8 = 0x4D

    var link: String { Self.page + "#" + payload }

    /// What follows the «#», in a link of either kind. nil: it is something else.
    static func payload(in text: String) -> String? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines), lower = t.lowercased()
        guard let hash = t.firstIndex(of: "#") else { return nil }
        let head = String(lower[..<(lower.firstIndex(of: "#") ?? lower.endIndex)])
        let bare = head.hasSuffix("/") ? String(head.dropLast()) : head
        guard bare == scheme || bare == page.dropLast().lowercased() else { return nil }
        return String(t[t.index(after: hash)...].prefix { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") })
    }

    /// nil: damaged, cut short, or of a newer app.
    init?(link text: String) {
        guard let p = Self.payload(in: text) else { return nil }
        self.init(payload: p)
    }

    // Version 1: the mark, the version, flags, the range and the name, with a check at the end.
    var payload: String {
        var w = ShareWriter()
        w.byte(Self.mark)
        w.byte(1)
        w.byte((load.passenger ? 1 : 0) | (load.luggage ? 2 : 0) | (isMeasured ? 4 : 0))
        w.number(rangeKm)
        w.text(name, Self.maxNameLength)
        return w.finished()
    }

    init?(payload: String) {
        guard var r = ShareReader(payload, max: 512), r.byte() == Self.mark, r.byte() == 1, let flags = r.byte(),
              let km = r.number(), let name = r.text(Self.maxNameLength), r.isAtEnd else { return nil }
        self.init(name: name, rangeKm: Double(km), load: RideLoad(passenger: flags & 1 != 0, luggage: flags & 2 != 0), isMeasured: flags & 4 != 0)
    }
}
