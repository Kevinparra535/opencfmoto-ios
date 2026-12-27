// SPDX-License-Identifier: AGPL-3.0-or-later
// The refuel flow on the dash: what each stage puts over the map (DashEco.Fuel — a chip, a card or a short toast) and
// its voice lines, EN / ES like DashStrings (neutral Latin-American Spanish: «gasolinera», «cargar», «hasta la
// reserva»). The deck words its own screens (App/Resources/Localization/deck-fuel.json).
//
// - Silence (01, 02, B, 13 unless close to the reserve): nothing on the dash; the bike shows its own range.
// - A suggestion (03, 10): a chip with an amber edge — the name and the distance. Edge = a suggestion; filled = a stop
//   the rider took (06).
// - 04 near, 14 free ride: a card (kicker, name, the detour, the distance) that folds back into its chip after 15 s —
//   the map stays the map. 11 and 12 (coral) stay cards: the only times the flow insists.
// - 05: within 300 m of a turn every card is its chip; the card comes back after the turn.
// - 07 arriving, 08 at the station: a card; 09: a mint toast with the new range for the stage's 6 s.

import Foundation

public enum RefuelFlowText {
    /// A card of 04 / 14 folds into its chip after this long.
    public static let cardFoldSec: TimeInterval = 15
    /// Within this far from a turn a card is its chip (design 05).
    public static let turnNearM = 300.0

    // MARK: The dash

    /// What `stage` draws on the dash at `now` (nil = nothing).
    /// - Parameters:
    ///   - since: when the stage started (the card's fold).
    ///   - kmToReserve: the estimate now (13's grey chip, the toast of 09).
    public static func dashCue(_ stage: RefuelStage, since: TimeInterval, now: TimeInterval, turnInM: Double?,
                               kmToReserve: Double?, language L: DashLanguage, imperial: Bool,
                               policy: RefuelFlowPolicy = .standard) -> DashEco.Fuel? {
        var cue = cueLook(stage, since: since, now: now, turnInM: turnInM, kmToReserve: kmToReserve, language: L,
                          imperial: imperial, policy: policy)
        cue?.station = markerPlace(stage)?.point
        return cue
    }

    /// The station the dash marks on its map: the one the cue is about (none at the pump or after it).
    static func markerPlace(_ stage: RefuelStage) -> Place? {
        switch stage {
        case let .suggested(t, _), let .next(t, _, _), let .near(t, _), let .lastChance(t), let .stop(t), let .arriving(t):
            return t.place
        case let .noStation(t): return t?.place
        case let .askAfter(_, next): return next?.place
        case let .freeRide(list): return list.first?.place
        case .idle, .calm, .searching, .planned, .offline, .atStation, .refueled: return nil
        }
    }

    private static func cueLook(_ stage: RefuelStage, since: TimeInterval, now: TimeInterval, turnInM: Double?,
                                kmToReserve: Double?, language L: DashLanguage, imperial: Bool,
                                policy: RefuelFlowPolicy) -> DashEco.Fuel? {
        let turnNear = (turnInM ?? .infinity) < turnNearM
        let folded = now - since >= cardFoldSec
        func dist(_ m: Double) -> String { DashEcoFormat.distance(m, imperial: imperial, language: L) }
        func chip(_ t: RefuelTarget, tone: DashEco.Fuel.Tone, prefix: String? = nil, filled: Bool = false) -> DashEco.Fuel {
            DashEco.Fuel(look: .chip, tone: tone, filled: filled, prefix: prefix, title: name(t.place, L), distance: dist(t.inM),
                         since: since)
        }
        switch stage {
        case .idle, .calm, .searching, .planned:
            return nil
        case .offline:
            guard let km = kmToReserve, km < policy.offlineDashKm else { return nil }
            return DashEco.Fuel(look: .chip, tone: .muted, title: text(.noStationData, L), since: since)
        case let .suggested(t, _):
            return chip(t, tone: .suggest)
        case let .next(t, _, _):
            return chip(t, tone: .suggest, prefix: text(.next, L))
        case let .askAfter(_, next):
            return next.map { chip($0, tone: .suggest, prefix: text(.next, L)) }
        case let .near(t, _):
            if turnNear || folded { return chip(t, tone: .suggest) }
            return DashEco.Fuel(look: .card, tone: .suggest, kicker: text(.suggestedRefuel, L), title: name(t.place, L),
                                meta: routeMeta(t, L, imperial: imperial), distance: dist(t.inM), since: since)
        case let .lastChance(t):
            if turnNear || t.inM > policy.nearM { return chip(t, tone: .urgent) }
            return DashEco.Fuel(look: .card, tone: .urgent, kicker: text(.lastBeforeReserve, L), title: name(t.place, L),
                                meta: routeMeta(t, L, imperial: imperial), distance: dist(t.inM), since: since)
        case let .noStation(t):
            if let t {
                if turnNear { return chip(t, tone: .urgent) }
                return DashEco.Fuel(look: .card, tone: .urgent, kicker: text(.noStationOnRoute, L), title: name(t.place, L),
                                    meta: text(.offRouteNearest, L), distance: dist(t.inM), since: since)
            }
            if turnNear { return nil }
            return DashEco.Fuel(look: .card, tone: .urgent, kicker: text(.noStationOnRoute, L), title: text(.findingNearest, L),
                                since: since)
        case let .stop(t):
            return chip(t, tone: .stop, prefix: text(.stop, L), filled: true)
        case let .arriving(t):
            if turnNear { return chip(t, tone: .stop, prefix: text(.stop, L), filled: true) }
            return DashEco.Fuel(look: .card, tone: .stop, filled: true, kicker: text(.arriving, L), title: name(t.place, L),
                                distance: dist(t.inM), since: since)
        case let .atStation(p):
            return DashEco.Fuel(look: .card, tone: .stop, filled: true, kicker: name(p, L).uppercased(),
                                title: text(.didYouRefuel, L), meta: text(.answerOnPhone, L), since: since)
        case let .refueled(full, km):
            return DashEco.Fuel(look: .toast, tone: .ok, title: text(full ? .fullTank : .refuelLogged, L),
                                meta: km.map { rangeLine($0, L, imperial: imperial) }, since: since)
        case let .freeRide(list):
            guard let t = list.first else { return nil }
            if folded { return chip(t, tone: .suggest) }
            var meta = text(t.ahead ? .ahead : .behind, L)
            if let s = t.etaSec { meta += " · \(max(1, Int((s / 60).rounded()))) min" }
            return DashEco.Fuel(look: .card, tone: .suggest, kicker: text(t.ahead ? .nearestAhead : .nearest, L),
                                title: name(t.place, L), meta: meta, distance: dist(t.inM), since: since)
        }
    }

    /// "on the route · 200 m detour" / "sobre la ruta · desvío 200 m".
    static func routeMeta(_ t: RefuelTarget, _ L: DashLanguage, imperial: Bool) -> String {
        guard let d = t.detourM else { return text(.onRoute, L) }
        let detour = shortDistance(d, imperial: imperial, language: L)
        switch L {
        case .en: return "on the route · \(detour) detour"
        case .es: return "sobre la ruta · desvío \(detour)"
        }
    }

    /// "~350 km to reserve" / "~350 km hasta la reserva" (rounded down to 10 km / 5 mi).
    public static func rangeLine(_ km: Double, _ L: DashLanguage, imperial: Bool) -> String {
        let v = imperial ? km / 1.609344 : km
        let step = imperial ? 5.0 : 10.0
        let n = Int((max(0, v) / step).rounded(.down) * step)
        let unit = imperial ? "mi" : "km"
        switch L {
        case .en: return "~\(n) \(unit) to reserve"
        case .es: return "~\(n) \(unit) hasta la reserva"
        }
    }

    /// "200 m" under a kilometre (to 10 m, ft to 50 when imperial), else DashEcoFormat's.
    public static func shortDistance(_ m: Double, imperial: Bool, language L: DashLanguage) -> String {
        if imperial {
            let ft = m * 3.28084
            return ft < 1000 ? "\(Int((ft / 50).rounded()) * 50) ft" : DashEcoFormat.distance(m, imperial: true, language: L)
        }
        return m < 1000 ? "\(max(10, Int((m / 10).rounded()) * 10)) m" : DashEcoFormat.distance(m, imperial: false, language: L)
    }

    static func name(_ p: Place, _ L: DashLanguage) -> String {
        let n = p.name.trimmingCharacters(in: .whitespacesAndNewlines)
        return n.isEmpty ? text(.station, L) : n
    }

    // MARK: Voice

    public static func voice(_ v: RefuelVoice, language L: DashLanguage, imperial: Bool) -> String {
        func spoken(_ name: String) -> String? {
            let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
            return n.isEmpty ? nil : n
        }
        switch (v, L) {
        case let (.near(name, m), .en):
            let d = voiceDistance(m, imperial: imperial, language: L)
            return spoken(name).map { "Fuel station in \(d): \($0). Tap Go to refuel to stop there." }
                ?? "Fuel station in \(d), on the route. Tap Go to refuel to stop there."
        case let (.near(name, m), .es):
            let d = voiceDistance(m, imperial: imperial, language: L)
            return spoken(name).map { "Gasolinera en \(d): \($0). Toca Ir a cargar si quieres parar." }
                ?? "Gasolinera en \(d), sobre la ruta. Toca Ir a cargar si quieres parar."
        case let (.advice(name, m, point), .en):
            let d = voiceDistance(m, imperial: imperial, language: L)
            return "Good place to refuel in \(d)" + (spoken(name).map { ": \($0). " } ?? ". ") + keepsAbove(point, L)
        case let (.advice(name, m, point), .es):
            let d = voiceDistance(m, imperial: imperial, language: L)
            return "Buen lugar para cargar en \(d)" + (spoken(name).map { ": \($0). " } ?? ". ") + keepsAbove(point, L)
        case let (.lastChance(name, m), .en):
            let d = voiceDistance(m, imperial: imperial, language: L)
            return "Last fuel station before the reserve, in \(d)" + (spoken(name).map { ": \($0)." } ?? ".")
        case let (.lastChance(name, m), .es):
            let d = voiceDistance(m, imperial: imperial, language: L)
            return "Última gasolinera antes de la reserva, en \(d)" + (spoken(name).map { ": \($0)." } ?? ".")
        case let (.noStation(name, m), .en):
            var s = "No fuel station on the route before the reserve."
            if let m { s += " The nearest is \(voiceDistance(m, imperial: imperial, language: L)) away" + (name.flatMap(spoken).map { ": \($0)." } ?? ".") }
            return s
        case let (.noStation(name, m), .es):
            var s = "No hay gasolineras en la ruta antes de la reserva."
            if let m { s += " La más cercana está a \(voiceDistance(m, imperial: imperial, language: L))" + (name.flatMap(spoken).map { ": \($0)." } ?? ".") }
            return s
        case let (.freeRide(name, m), .en):
            let d = voiceDistance(m, imperial: imperial, language: L)
            return "Low range. Nearest fuel station in \(d)" + (spoken(name).map { ": \($0)." } ?? ".")
        case let (.freeRide(name, m), .es):
            let d = voiceDistance(m, imperial: imperial, language: L)
            return "Autonomía baja. Gasolinera más cercana en \(d)" + (spoken(name).map { ": \($0)." } ?? ".")
        }
    }

    /// "It keeps you above half a tank." / "Así no bajas de medio tanque."
    static func keepsAbove(_ p: RefuelPoint, _ L: DashLanguage) -> String {
        switch (p, L) {
        case (.half, .en): return "It keeps you above half a tank."
        case (.half, .es): return "Así no bajas de medio tanque."
        case (.quarter, .en): return "It keeps you above a quarter tank."
        case (.quarter, .es): return "Así no bajas de un cuarto de tanque."
        case (.reserve, .en): return "It keeps you off the reserve."
        case (.reserve, .es): return "Así no llegas a la reserva."
        }
    }

    /// "3 kilómetros", "800 metros", "1 kilómetro"; imperial "2 miles", "500 feet".
    public static func voiceDistance(_ m: Double, imperial: Bool, language L: DashLanguage) -> String {
        if imperial {
            let mi = m / 1609.344
            if mi < 0.25 {
                let ft = max(100, Int((m * 3.28084 / 100).rounded()) * 100)
                return L == .es ? "\(ft) pies" : "\(ft) feet"
            }
            let v = mi < 10 ? (mi * 2).rounded() / 2 : mi.rounded()
            let s = v == v.rounded() ? "\(Int(v))" : (L == .es ? String(format: "%.1f", v).replacingOccurrences(of: ".", with: ",")
                                                                : String(format: "%.1f", v))
            if v == 1 { return L == .es ? "1 milla" : "1 mile" }
            return L == .es ? "\(s) millas" : "\(s) miles"
        }
        if m < 950 {
            let r = max(100, Int((m / 100).rounded()) * 100)
            return L == .es ? "\(r) metros" : "\(r) meters"
        }
        let km = Int((m / 1000).rounded())
        if km == 1 { return L == .es ? "1 kilómetro" : "1 kilometer" }
        return L == .es ? "\(km) kilómetros" : "\(km) kilometers"
    }

    // MARK: Words

    public enum Word: Sendable, CaseIterable {
        case noStationData, next, stop, suggestedRefuel, lastBeforeReserve, noStationOnRoute, offRouteNearest
        case findingNearest, arriving, didYouRefuel, answerOnPhone, fullTank, refuelLogged, ahead, behind, nearestAhead
        case nearest, onRoute, station
    }

    public static func text(_ w: Word, _ L: DashLanguage) -> String {
        switch (w, L) {
        case (.noStationData, .en): return "No station data"
        case (.noStationData, .es): return "Sin datos de gasolineras"
        case (.next, .en): return "Next"
        case (.next, .es): return "Siguiente"
        case (.stop, .en): return "Stop"
        case (.stop, .es): return "Parada"
        case (.suggestedRefuel, .en): return "SUGGESTED REFUEL"
        case (.suggestedRefuel, .es): return "CARGA SUGERIDA"
        case (.lastBeforeReserve, .en): return "LAST BEFORE THE RESERVE"
        case (.lastBeforeReserve, .es): return "ÚLTIMA ANTES DE LA RESERVA"
        case (.noStationOnRoute, .en): return "NO STATION ON THE ROUTE"
        case (.noStationOnRoute, .es): return "SIN GASOLINERA EN LA RUTA"
        case (.offRouteNearest, .en): return "the nearest · off the route"
        case (.offRouteNearest, .es): return "la más cercana · fuera de ruta"
        case (.findingNearest, .en): return "Finding the nearest…"
        case (.findingNearest, .es): return "Buscando la más cercana…"
        case (.arriving, .en): return "ARRIVING"
        case (.arriving, .es): return "LLEGANDO"
        case (.didYouRefuel, .en): return "Did you refuel?"
        case (.didYouRefuel, .es): return "¿Tanqueaste?"
        case (.answerOnPhone, .en): return "Answer on the phone"
        case (.answerOnPhone, .es): return "Responde en el teléfono"
        case (.fullTank, .en): return "Full tank"
        case (.fullTank, .es): return "Tanque lleno"
        case (.refuelLogged, .en): return "Refuel logged"
        case (.refuelLogged, .es): return "Carga registrada"
        case (.ahead, .en): return "ahead"
        case (.ahead, .es): return "en tu dirección"
        case (.behind, .en): return "behind you"
        case (.behind, .es): return "detrás de ti"
        case (.nearestAhead, .en): return "NEAREST AHEAD"
        case (.nearestAhead, .es): return "MÁS CERCANA ADELANTE"
        case (.nearest, .en): return "NEAREST"
        case (.nearest, .es): return "MÁS CERCANA"
        case (.onRoute, .en): return "on the route"
        case (.onRoute, .es): return "sobre la ruta"
        case (.station, .en): return "Fuel station"
        case (.station, .es): return "Gasolinera"
        }
    }
}
