// SPDX-License-Identifier: AGPL-3.0-or-later
// The raster tile source of the dash map (`BikeSettings.tileURLTemplate`) and the two rules that follow
// from it — docs/spec/navigation-dash.md §10.4 (iOS). Pure and unit-tested on Linux:
// - The OpenStreetMap Foundation tile servers (tile.openstreetmap.org, the default; its legacy
//   a. / b. / c.tile aliases; any other *.openstreetmap.org or *.osm.org host) forbid prefetching and
//   offline or bulk downloads (OSMF Tile Usage Policy). The route-corridor prefetch therefore runs only
//   for a tile server the rider configured (`allowsCorridorPrefetch`).
// - Their tiles need a visible credit next to the map: the dash draws "© OpenStreetMap" in a free
//   corner of the map (`attribution` → `DashModel.mapAttribution`). Other servers get no label.
//
// When in doubt the rules choose the OSMF side: a template whose host cannot be read never prefetches,
// and a template counts as OSMF when any reading of its host (this parser, or Foundation's `URL`, which
// the downloader uses) is an OSMF host.
//
// Offline map (navigation-dash.md §10.5): the hosted providers whose terms were read (December 2026) —
// - Stadia Maps (stadiamaps.com): allows «caching small amounts of data for offline use in a mobile
//   application, not to exceed 100MB cached at a time per device». The app's offline provider: the trip
//   pack and the corridor prefetch run, the disk cache for it is held to `stadiaCacheCapBytes` (90 MiB),
//   the pack to `stadiaPackMaxTiles`, and the dash draws «© Stadia Maps © OpenMapTiles © OpenStreetMap».
//   The API key goes in the `api_key` query parameter (`authorizedTemplate`), never into the stored template.
// - Thunderforest: no «pre-downloading, pre-caching or anything similar without an appropriate plan»
//   (Small Business or higher, which the app cannot see) → no prefetch.
// - MapTiler Cloud: «batch or excessive bulk download of map tiles» prohibited → no prefetch.
// - Mapbox: offline regions only through the Mapbox Maps SDKs, and use related to vehicles needs its own
//   licence → no prefetch.
// Any other server is the rider's own: prefetch allowed, no label (unchanged).

import Foundation

public enum MapTileSource {
    /// The credit drawn on the dash map next to tiles from the OSMF servers.
    public static let openStreetMapCredit = "© OpenStreetMap"

    /// Domains of the OSMF tile servers (the domain itself and every subdomain); osm.org is the
    /// Foundation's short domain.
    static let osmfDomains = ["openstreetmap.org", "osm.org"]

    /// True when `host` belongs to the OpenStreetMap Foundation: openstreetmap.org, osm.org or any of their
    /// subdomains (tile.openstreetmap.org, a.tile.openstreetmap.org …). Case, a trailing dot and a port
    /// are ignored; look-alikes such as openstreetmap.org.example.com or notopenstreetmap.org are not OSMF.
    public static func isOpenStreetMapFoundation(host: String) -> Bool {
        guard let h = normalized(host) else { return false }
        return osmfDomains.contains { h == $0 || h.hasSuffix("." + $0) }
    }

    /// Every host a reader of the template could connect to (lower-cased, without port or trailing dot):
    /// the authority of `http(s)://authority/…` read per RFC 3986 (userinfo before the last "@" dropped;
    /// "{…}" placeholders lose their braces, so `{s}.tile.openstreetmap.org` reads as
    /// s.tile.openstreetmap.org), plus Foundation's `URL.host` when it differs. Only http and https
    /// templates have a host (the downloader fetches nothing else). Empty when no host can be read.
    public static func hosts(template: String) -> [String] {
        let t = template.trimmingCharacters(in: .whitespacesAndNewlines)
        var out: [String] = []
        if let h = rfcHost(t) { out.append(h) }
        // The downloader (`TileURLTemplate.url`) fills {z}/{x}/{y} and asks Foundation's URL for the host.
        let filled = t.replacingOccurrences(of: "{z}", with: "1").replacingOccurrences(of: "{x}", with: "1")
            .replacingOccurrences(of: "{y}", with: "1").replacingOccurrences(of: "{", with: "").replacingOccurrences(of: "}", with: "")
        if let url = URL(string: filled), let scheme = url.scheme, isWebScheme(scheme), let raw = url.host,
           let h = normalized(raw), !out.contains(h) {
            out.append(h)
        }
        return out
    }

    /// The template's tiles come from an OSMF server (any reading of its host is an OSMF host).
    public static func isOpenStreetMapFoundation(template: String) -> Bool {
        hosts(template: template).contains(where: isOpenStreetMapFoundation(host:))
    }

    /// The route-corridor prefetch (and the trip pack) may run for this template: Stadia Maps or a tile
    /// server the rider runs, never an OSMF host (no prefetch, offline or bulk downloads there), never a
    /// hosted provider whose terms forbid it (Thunderforest without a business plan, MapTiler, Mapbox) and
    /// never a template whose host cannot be read (fail closed). Any reading of the host that falls in a
    /// forbidding domain refuses.
    public static func allowsCorridorPrefetch(template: String) -> Bool {
        let hosts = hosts(template: template)
        return !hosts.isEmpty && !hosts.contains(where: isOpenStreetMapFoundation(host:))
            && !hosts.contains { h in noPrefetchDomains.contains { inDomain(h, $0) } }
    }

    /// The credit for the dash map: "© OpenStreetMap" for tiles from the OSMF servers, the Stadia Maps line
    /// for Stadia (with Stamen Design for its Stamen styles), nil otherwise (the rider's own server: no label).
    public static func attribution(template: String) -> String? {
        if isOpenStreetMapFoundation(template: template) { return openStreetMapCredit }
        guard provider(template: template) == .stadia else { return nil }
        let t = template.lowercased()
        if t.contains("/stamen_watercolor/") { return "© Stadia Maps © Stamen Design © OpenStreetMap" }
        if t.contains("/stamen_") { return "© Stadia Maps © Stamen Design © OpenMapTiles © OpenStreetMap" }
        return stadiaCredit
    }

    // MARK: - Hosted providers (offline map)

    /// Who serves the template's tiles, by the domain of its host (`hosts(template:)`; the first reading wins).
    public enum Provider: String, Sendable, Equatable {
        case openStreetMap, stadia, thunderforest, mapTiler, mapbox, other
    }

    /// The Stadia Maps credit (docs.stadiamaps.com/attribution) for its OpenMapTiles styles.
    public static let stadiaCredit = "© Stadia Maps © OpenMapTiles © OpenStreetMap"
    /// Stadia allows at most 100 MB cached per device: the tile cache keeps its tiles under 90 MiB (94 MB).
    public static let stadiaCacheCapBytes: Int64 = 90 * 1024 * 1024
    /// A trip pack from Stadia: at most this many tiles (≈ 25 KB each at 256 px, well under the cap, so the
    /// pack never purges its own start).
    public static let stadiaPackMaxTiles = 2_500

    static let stadiaDomains = ["stadiamaps.com"]
    /// Hosted providers whose terms forbid downloading tiles ahead of need (see the header).
    static let noPrefetchDomains = ["thunderforest.com", "maptiler.com", "mapbox.com"]

    public static func provider(template: String) -> Provider {
        guard let h = hosts(template: template).first else { return .other }
        if isOpenStreetMapFoundation(host: h) { return .openStreetMap }
        if stadiaDomains.contains(where: { inDomain(h, $0) }) { return .stadia }
        if inDomain(h, "thunderforest.com") { return .thunderforest }
        if inDomain(h, "maptiler.com") { return .mapTiler }
        if inDomain(h, "mapbox.com") { return .mapbox }
        return .other
    }

    /// The template asks for an API key the app supplies (`authorizedTemplate`): Stadia without its own
    /// `api_key` parameter.
    public static func needsAPIKey(template: String) -> Bool {
        provider(template: template) == .stadia && !hasQueryParameter(template, named: "api_key")
    }

    /// The disk cap the provider's terms set for its tiles on this device; nil = the cache's own cap.
    public static func cacheCapBytes(template: String) -> Int64? {
        provider(template: template) == .stadia ? stadiaCacheCapBytes : nil
    }

    /// The most tiles a trip pack may hold for this provider; nil = the planner's own limit.
    public static func packMaxTiles(template: String) -> Int? {
        provider(template: template) == .stadia ? stadiaPackMaxTiles : nil
    }

    /// The template the downloader uses: for Stadia, `api_key=<key>` added to the query (percent-encoded;
    /// a template that carries its own `api_key` keeps it). Anything else, or an empty key: unchanged. The
    /// stored template, the disk folder and the logs never see the key.
    public static func authorizedTemplate(_ template: String, apiKey: String) -> String {
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty, needsAPIKey(template: template) else { return template }
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        let encoded = key.addingPercentEncoding(withAllowedCharacters: allowed) ?? key
        let (base, fragment) = splitFragment(template)
        return base + (base.contains("?") ? "&" : "?") + "api_key=" + encoded + fragment
    }

    /// A ready-made template the Settings screen offers.
    public struct Preset: Sendable, Equatable, Identifiable {
        public var id: String
        /// English title (a localization key).
        public var title: String
        public var template: String
    }

    /// Stadia Maps raster styles (256-px PNG, zoom ≤ 20) the app offers: Alidade Smooth suits the dash's muted
    /// treatment, Outdoors shows terrain and trails.
    public static let stadiaPresets: [Preset] = [
        Preset(id: "stadia.alidade_smooth", title: "Stadia Maps · Alidade Smooth",
               template: "https://tiles.stadiamaps.com/tiles/alidade_smooth/{z}/{x}/{y}.png"),
        Preset(id: "stadia.outdoors", title: "Stadia Maps · Outdoors",
               template: "https://tiles.stadiamaps.com/tiles/outdoors/{z}/{x}/{y}.png"),
    ]

    static func inDomain(_ host: String, _ domain: String) -> Bool { host == domain || host.hasSuffix("." + domain) }

    static func hasQueryParameter(_ template: String, named name: String) -> Bool {
        let (base, _) = splitFragment(template)
        guard let q = base.firstIndex(of: "?") else { return false }
        return base[base.index(after: q)...].split(separator: "&").contains { pair in
            pair.split(separator: "=", maxSplits: 1).first.map { String($0).lowercased() == name } ?? false
        }
    }

    private static func splitFragment(_ t: String) -> (String, String) {
        guard let hash = t.firstIndex(of: "#") else { return (t, "") }
        return (String(t[..<hash]), String(t[hash...]))
    }

    // MARK: - Parsing

    /// The only schemes the tile downloader fetches (`TileURLTemplate.url`).
    static func isWebScheme(_ scheme: some StringProtocol) -> Bool {
        let s = scheme.lowercased()
        return s == "http" || s == "https"
    }

    /// Host of `http(s)://[userinfo@]host[:port][/?#…]`, RFC 3986 delimiters only (a backslash is NOT one,
    /// like Foundation), braces dropped, normalized.
    private static func rfcHost(_ s: String) -> String? {
        guard let sep = s.range(of: "://"), isWebScheme(s[..<sep.lowerBound]) else { return nil }
        var authority = s[sep.upperBound...]
        if let end = authority.firstIndex(where: { $0 == "/" || $0 == "?" || $0 == "#" }) {
            authority = authority[..<end]
        }
        if let at = authority.lastIndex(of: "@") { authority = authority[authority.index(after: at)...] }
        var host = String(authority).replacingOccurrences(of: "{", with: "").replacingOccurrences(of: "}", with: "")
        if host.hasPrefix("[") {
            if let close = host.firstIndex(of: "]") { host = String(host[...close]) } // IPv6 literal, port dropped
        } else if let colon = host.lastIndex(of: ":") {
            host = String(host[..<colon])
        }
        return normalized(host)
    }

    /// Percent-decoded, lower-cased, without a port or trailing dots; nil when empty.
    private static func normalized(_ raw: String) -> String? {
        var h = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        h = (h.removingPercentEncoding ?? h).lowercased()
        if !h.hasPrefix("["), let colon = h.lastIndex(of: ":"), h[h.index(after: colon)...].allSatisfy(\.isNumber) {
            h = String(h[..<colon])
        }
        while h.hasSuffix(".") { h.removeLast() }
        return h.isEmpty ? nil : h
    }
}
