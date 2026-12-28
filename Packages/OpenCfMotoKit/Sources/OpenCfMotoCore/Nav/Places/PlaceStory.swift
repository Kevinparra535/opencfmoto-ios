// SPDX-License-Identifier: AGPL-3.0-or-later
// A place told in a few lines (docs/spec/rutas.md §12, design «DestinoFoto»): a short text and a photo from Wikipedia,
// with the credit both ask for.
//
// What leaves the phone is the area around the place, rounded to about 1 km, and then the number of the article that
// was picked; never the place's name. The articles around are compared with the name here, and a doubt means no story:
// the wrong place's photo is worse than none. Nothing is asked for homes, addresses, stations or parking.

import Foundation

public struct PlaceStory: Sendable, Equatable, Codable {
    public struct Photo: Sendable, Equatable, Codable {
        /// The picture, at most `PlaceStoryClient.photoWidth` wide.
        public var url: URL
        public var width: Int
        public var height: Int
        /// Who took it («» only for the public domain).
        public var author: String
        /// As its page says it: «CC BY-SA 4.0».
        public var license: String
        /// The page of the file, with the whole credit.
        public var page: URL

        public init(url: URL, width: Int, height: Int, author: String, license: String, page: URL) {
            self.url = url; self.width = width; self.height = height; self.author = author; self.license = license; self.page = page
        }
    }

    public var title: String
    public var text: String
    /// The language of the text: the rider's when there is an article in it, else the other one.
    public var language: NavLanguage
    /// The article.
    public var page: URL
    public var photo: Photo?

    /// The licence of every text of Wikipedia.
    public static let textLicense = "CC BY-SA 4.0"

    public init(title: String, text: String, language: NavLanguage, page: URL, photo: Photo? = nil) {
        self.title = title; self.text = text; self.language = language; self.page = page; self.photo = photo
    }
}

// MARK: - Which article is this place's

public enum PlaceStoryRules {
    /// Worth asking about: a place with a name of its own. Home and the parked bike are the caller's to leave out.
    public static func isWorthAsking(_ place: Place) -> Bool {
        let category = place.category.lowercased()
        guard !everyday.contains(category), !roads.contains(category), !isAddress(place.name) else { return false }
        return !Name(place.name, around: "").own.isEmpty
    }

    /// Kinds of place nobody writes about, or that say where somebody lives.
    static let everyday: Set<String> = [
        "fuel", "parking", "motorcycle_parking", "atm", "bank", "pharmacy", "charging_station", "car_repair", "motorcycle",
        "motorcycle_repair", "toilets", "supermarket", "convenience", "house", "apartments", "residential", "building", "yes",
        "house_number", "address", "home", "marker", "pin", "wpt", "lap", "gpx", "mode", PlaceSearch.pointCategory,
    ]
    static let roads: Set<String> = [
        "motorway", "trunk", "primary", "secondary", "tertiary", "unclassified", "service", "living_street", "track", "street",
        "road", "motorway_junction", "footway", "path",
    ]
    static let streets: Set<String> = [
        "calle", "carrera", "cra", "kra", "cl", "cll", "kr", "avenida", "av", "diagonal", "dg", "transversal", "tv", "autopista", "km", "kilometro",
        "street", "st", "avenue", "ave", "road", "rd",
    ]

    /// «Calle 26 # 13-19», «Km 4 vía…», a pair of coordinates.
    static func isAddress(_ name: String) -> Bool {
        if name.contains("#") { return true }
        let words = PlaceText.words(name)
        guard let first = words.first else { return true }
        if words.allSatisfy({ $0.allSatisfy(\.isNumber) }) { return true }
        return streets.contains(first) && words.dropFirst().contains { $0.first?.isNumber == true }
    }

    /// Towns, and what is as big as one: their article's point may be kilometres from the map's.
    static let wide: Set<String> = [
        "city", "town", "village", "municipality", "hamlet", "suburb", "neighbourhood", "administrative", "county", "state", "locality",
        "peak", "volcano", "mountain_range", "national_park", "protected_area", "nature_reserve", "water", "lake", "reservoir", "river",
        "waterfall", "valley", "canyon", "wood", "island", "beach", "desert",
    ]
    static let settlements: Set<String> = ["city", "town", "village", "municipality", "hamlet", "administrative", "locality"]

    static func isWide(_ place: Place) -> Bool { wide.contains(place.category.lowercased()) }
    /// How far around the place articles are looked for (the point asked about may be 800 m off).
    static func searchRadiusM(_ place: Place) -> Int { isWide(place) ? 10_000 : 2_500 }
    /// How far from the place its own article may be.
    static func reachM(_ place: Place) -> Double { isWide(place) ? 9_000 : 1_500 }

    /// An article near the place, as the search gives it.
    struct Article: Equatable {
        var id: Int
        var title: String
        var point: GeoPoint
    }

    /// Words that say what a place is. Two names with words of different groups are two places.
    private static let groups: [[String]] = [
        ["cerro", "monte", "montana", "alto", "pico", "mirador", "morro", "loma", "hill", "mount", "mountain", "peak", "viewpoint", "volcan", "nevado", "volcano"],
        ["iglesia", "templo", "basilica", "catedral", "santuario", "capilla", "convento", "church", "cathedral", "sanctuary", "chapel", "temple"],
        ["laguna", "lago", "embalse", "represa", "lagoon", "lake", "reservoir"],
        ["parque", "reserva", "santuario", "park", "reserve"],
        ["plaza", "plazoleta", "square"],
        ["municipio", "ciudad", "pueblo", "town", "city", "village", "municipality"],
        ["museo", "museum"], ["castillo", "castle", "fuerte", "fortaleza", "fort"], ["puente", "bridge"], ["rio", "quebrada", "river", "creek"],
        ["cascada", "salto", "chorro", "waterfall", "falls"], ["canon", "canyon"], ["valle", "valley"], ["playa", "beach"], ["isla", "island"],
        ["paramo"], ["teatro", "theatre", "theater"], ["estadio", "stadium"], ["universidad", "university"], ["biblioteca", "library"], ["jardin", "garden"],
        ["autodromo", "circuito", "circuit"], ["torre", "tower"], ["zoologico", "zoo"], ["mina", "mine"], ["termales", "termas"],
    ]
    private static let groupsOfWord: [String: Set<Int>] = {
        var out: [String: Set<Int>] = [:]
        for (i, words) in groups.enumerated() { for w in words { out[w, default: []].insert(i) } }
        return out
    }()
    /// They do not tell one place from another when it also has a name.
    private static let qualities: Set<String> = [
        "nacional", "national", "natural", "regional", "municipal", "metropolitano", "metropolitan", "turistico", "ecologico", "arqueologico",
        "ecopark", "publico", "historico",
    ]
    /// A business takes its name from the place next to it: «Hotel Monserrate» is not Monserrate.
    private static let businesses: Set<String> = [
        "hotel", "hostal", "hostel", "posada", "hospedaje", "motel", "cabanas", "finca", "restaurante", "restaurant", "cafe", "cafeteria", "bar", "pub",
        "asadero", "panaderia", "tienda", "taller", "estacion", "station", "parqueadero", "terminal", "edificio", "building", "conjunto", "torres", "club",
        "clinica", "hospital", "colegio", "school", "centro", "center", "centre", "teleferico", "funicular", "peaje",
    ]
    private static let shops: Set<String> = [
        "hotel", "hostel", "motel", "guest_house", "chalet", "apartment", "camp_site", "restaurant", "cafe", "fast_food", "bar", "pub", "biergarten",
        "nightclub", "clothes", "bakery", "station", "bus_station", "bus_stop", "platform", "mall",
    ]

    /// A name taken apart: what it says it is, and what it is called.
    struct Name {
        var words: [String]
        var own: Set<String>
        var kinds: Set<Int>
        var businesses: Set<String>
        /// What the brackets of a title say: «San Diego (estación)».
        var aside: Set<String>

        /// - Parameter around: the town and country of the place; they add nothing to its name.
        init(_ raw: String, around: String) {
            var text = raw, inside = ""
            while let open = text.firstIndex(of: "("), let close = text[open...].firstIndex(of: ")") {
                inside += " " + text[text.index(after: open) ..< close]
                text.removeSubrange(open ... close)
            }
            words = PlaceText.words(text)
            aside = Set(PlaceText.words(inside))
            let said = Set(words).subtracting(PlaceText.fillers).subtracting(["a", "al", "s"])
            var groups = Set<Int>()
            var name = Set<String>()
            for w in said { if let g = PlaceStoryRules.groupsOfWord[w] { groups.formUnion(g) } else { name.insert(w) } }
            kinds = groups
            businesses = said.intersection(PlaceStoryRules.businesses)
            func without(_ words: Set<String>) { let rest = name.subtracting(words); if !rest.isEmpty { name = rest } }
            without(Set(PlaceText.words(around)))
            without(PlaceStoryRules.qualities)
            own = name.joined().count >= 3 ? name : []
        }
    }

    /// The place's own article among those around it; nil when none is surely it.
    static func pick(_ articles: [Article], for place: Place) -> Article? {
        let wanted = Name(place.name, around: place.subtitle)
        guard !wanted.own.isEmpty else { return nil }
        let category = place.category.lowercased()
        let isShop = shops.contains(category) || !wanted.businesses.isEmpty
        let isTown = settlements.contains(category)
        let reach = reachM(place)
        func rank(_ a: Article) -> (Int, Double)? {
            let far = GeoMath.haversineM(place.point, a.point)
            guard far <= reach else { return nil }
            let title = Name(a.title, around: place.subtitle)
            guard title.aside.isDisjoint(with: businesses) || !wanted.businesses.isEmpty else { return nil }
            if title.words == wanted.words { return (0, far) }
            // Only the same name will do for a business, and nothing named after a place is the place.
            guard !isShop, title.businesses.isEmpty, title.own == wanted.own else { return nil }
            if isTown { return title.kinds.subtracting(townKinds).isEmpty ? (1, far) : nil }
            if !title.kinds.isEmpty, !wanted.kinds.isEmpty, title.kinds.isDisjoint(with: wanted.kinds) { return nil }
            // «Guatavita» the town, for its lagoon: the kind is the difference.
            return (title.kinds.isEmpty == wanted.kinds.isEmpty ? 1 : 2, far)
        }
        return articles.compactMap { a in rank(a).map { (a, $0) } }.min { $0.1 < $1.1 }?.0
    }

    private static let townKinds: Set<Int> = groupsOfWord["ciudad"] ?? []

    // MARK: The text

    static let textLength = 300

    /// The first sentences of an article, whole, up to about `limit` characters.
    static func excerpt(_ raw: String, limit: Int = textLength) -> String {
        var text = raw.replacingOccurrences(of: "\u{00A0}", with: " ").replacingOccurrences(of: "\u{200B}", with: "")
        // Notes («[1]») and what a taken away pronunciation leaves behind («( ; )»).
        text = text.replacingOccurrences(of: "\\[[^\\]]{0,20}\\]", with: "", options: .regularExpression)
        text = text.replacingOccurrences(of: "\\(\\s*[;,.:]*\\s*\\)", with: "", options: .regularExpression)
        text = text.replacingOccurrences(of: "\\(\\s*[;,]\\s*", with: "(", options: .regularExpression)
        // One paragraph is enough when it says something.
        let paragraphs = text.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        var joined = ""
        for p in paragraphs where joined.count < 80 { joined += (joined.isEmpty ? "" : " ") + p }
        joined = joined.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "\\s+([,.;:)])", with: "$1", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
        guard joined.count > limit else { return joined }
        let ends = sentenceEnds(joined)
        if let last = ends.last(where: { $0 <= limit }), last >= limit / 4 { return String(joined.prefix(last)) }
        // A first sentence longer than the room: cut at a word.
        let cut = joined.prefix(limit)
        let words = cut.lastIndex(of: " ").map { cut[..<$0] } ?? cut
        return words.trimmingCharacters(in: CharacterSet(charactersIn: " ,;:(")) + "…"
    }

    /// Where the sentences end. «3152 m s. n. m.» and «St. James» do not end one.
    private static func sentenceEnds(_ text: String) -> [Int] {
        let c = Array(text)
        var out: [Int] = []
        for i in c.indices where c[i] == "." || c[i] == "!" || c[i] == "?" {
            guard i + 1 < c.count else { out.append(i + 1); continue }
            guard c[i + 1] == " ", i + 2 < c.count, c[i + 2].isUppercase || c[i + 2].isNumber || "¿¡«\"".contains(c[i + 2]) else { continue }
            if c[i] == "." {
                var start = i
                while start > 0, c[start - 1].isLetter { start -= 1 }
                let word = String(c[start ..< i])
                // One letter is an initial, except the last of «s. n. m.».
                let endsAltitude = word == "m" && start >= 3 && c[start - 2] == "."
                if word.count == 1, !endsAltitude { continue }
                if ["st", "sta", "sto", "mt", "dr", "dra", "sr", "sra", "av", "aprox", "fig", "ca", "lat", "gen", "cap"].contains(word.lowercased()) { continue }
            }
            out.append(i + 1)
        }
        return out
    }

    /// Text out of the HTML the file pages give for an author.
    static func plain(_ html: String, limit: Int = 60) -> String {
        var s = html.replacingOccurrences(of: "<[^>]*>", with: "", options: .regularExpression)
        for (code, char) in [("&amp;", "&"), ("&quot;", "\""), ("&#039;", "'"), ("&#39;", "'"), ("&lt;", "<"), ("&gt;", ">"), ("&nbsp;", " "), ("&#160;", " ")] {
            s = s.replacingOccurrences(of: code, with: char)
        }
        s = s.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces)
        // «Unknown authorUnknown author»: the page says it twice, once hidden.
        let half = s.count / 2
        if s.count % 2 == 0, half > 0, s.prefix(half) == s.suffix(half) { s = String(s.prefix(half)) }
        return s.count > limit ? s.prefix(limit).trimmingCharacters(in: .whitespaces) + "…" : s
    }
}

// MARK: - Asking Wikipedia

/// At most five small requests for a place, one after another; the answers are kept by `PlaceStoryStore`.
public struct PlaceStoryClient: Sendable {
    public let http: HTTPClient
    /// A width Wikimedia keeps ready; others are refused.
    public static let photoWidth = 1280
    static let maxPhotoBytes = 3 * 1024 * 1024
    static let policy = NavHTTPPolicy(connectTimeout: 8, readTimeout: 10, maxBytes: 2 * 1024 * 1024)

    public init(http: HTTPClient) { self.http = http }

    static func host(_ language: NavLanguage) -> String { language == .es ? "es.wikipedia.org" : "en.wikipedia.org" }

    private static func url(_ language: NavLanguage, _ parameters: [(String, String)]) -> URL {
        let all = [("action", "query"), ("format", "json"), ("formatversion", "2")] + parameters
        return URL(string: "https://\(host(language))/w/api.php?" + all.map { "\($0)=\(FormURLEncoding.encode($1))" }.joined(separator: "&"))!
    }

    /// The articles around the place. Its position goes rounded to 2 decimals (~1 km), without its name.
    static func aroundURL(_ place: Place, language: NavLanguage) -> URL {
        let lat = NavNumberFormat.javaString(PlaceSearch.roundedCoordinate(place.lat, decimals: 2))
        let lon = NavNumberFormat.javaString(PlaceSearch.roundedCoordinate(place.lon, decimals: 2))
        return url(language, [("list", "geosearch"), ("gscoord", "\(lat)|\(lon)"),
                              ("gsradius", String(PlaceStoryRules.searchRadiusM(place))), ("gslimit", "500")])
    }

    static func articleURL(_ id: Int, language: NavLanguage) -> URL {
        url(language, [("pageids", String(id)), ("prop", "extracts|pageimages|info"), ("inprop", "url"), ("exintro", "1"),
                       ("explaintext", "1"), ("piprop", "name"), ("pilicense", "free")])
    }

    static func photoURL(_ file: String, language: NavLanguage) -> URL {
        url(language, [("titles", "File:" + file), ("prop", "imageinfo"), ("iiprop", "url|size|mime|extmetadata"),
                       ("iiurlwidth", String(photoWidth)), ("iiextmetadatafilter", "Artist|LicenseShortName")])
    }

    /// The story of a place, or nil when Wikipedia has none that is surely its own. Throws when it could not be asked.
    public func story(of place: Place, language: NavLanguage) async throws -> PlaceStory? {
        guard PlaceStoryRules.isWorthAsking(place) else { return nil }
        for l in [language, language == .es ? .en : .es] {
            let around = Self.parseAround(try await get(Self.aroundURL(place, language: l)))
            guard let article = PlaceStoryRules.pick(around, for: place) else { continue }
            guard let read = Self.parseArticle(try await get(Self.articleURL(article.id, language: l)), language: l) else { continue }
            var story = read.story
            // The text is worth it without the photo.
            if let file = read.photo, let answer = try? await get(Self.photoURL(file, language: l)) { story.photo = Self.parsePhoto(answer) }
            return story
        }
        return nil
    }

    /// The picture itself.
    public func picture(_ photo: PlaceStory.Photo) async throws -> Data {
        var r = NavHTTP.getRequest(photo.url, policy: Self.policy, accept: "image/jpeg,image/*")
        r.timeout = 25
        let answer = try await http.send(r)
        guard answer.isSuccess else { throw NavServiceError.forStatus(answer.status) }
        guard answer.body.count <= Self.maxPhotoBytes else { throw NavServiceError.responseTooLarge }
        guard answer.body.starts(with: [0xFF, 0xD8, 0xFF]) else { throw NavServiceError.service("Not a photo") }
        return answer.body
    }

    private func get(_ url: URL) async throws -> NavJSON {
        let answer = try await http.send(NavHTTP.getRequest(url, policy: Self.policy))
        guard answer.isSuccess else { throw NavServiceError.forStatus(answer.status) }
        let root = try NavJSON.parse(answer.body)
        // Refusals come with a 200 too: «{"error":{"code":"ratelimited",…}}».
        guard !root.has("error") else { throw NavServiceError.service("Wikipedia refused") }
        return root
    }

    static func parseAround(_ root: NavJSON) -> [PlaceStoryRules.Article] {
        root["query"]["geosearch"].elements.compactMap { o in
            guard let id = o["pageid"].doubleOrNil, let lat = o["lat"].doubleOrNil, let lon = o["lon"].doubleOrNil,
                  GeoMath.isValidCoordinate(lat: lat, lon: lon) else { return nil }
            let title = o["title"].string("")
            return title.isNavBlank ? nil : PlaceStoryRules.Article(id: Int(id), title: title, point: GeoPoint(lat: lat, lon: lon))
        }
    }

    /// The story without its photo, and the name of the photo's file.
    static func parseArticle(_ root: NavJSON, language: NavLanguage) -> (story: PlaceStory, photo: String?)? {
        let page = root["query"]["pages"][0]
        let text = PlaceStoryRules.excerpt(page["extract"].string(""))
        guard text.count >= 20, let url = webURL(page["canonicalurl"].string("")) ?? webURL(page["fullurl"].string("")) else { return nil }
        let file = page["pageimage"].string("")
        return (PlaceStory(title: page["title"].string(""), text: text, language: language, page: url), isPhotoName(file) ? file : nil)
    }

    /// A photo, not the town's flag, coat of arms or map.
    static func isPhotoName(_ file: String) -> Bool {
        let name = file.lowercased()
        guard name.hasSuffix(".jpg") || name.hasSuffix(".jpeg") else { return false }
        let drawings: Set<String> = ["mapa", "map", "escudo", "bandera", "flag", "logo", "coat", "locator", "plano"]
        return Set(PlaceText.words(name)).isDisjoint(with: drawings)
    }

    /// nil without a licence, or without the author a licence asks to name.
    static func parsePhoto(_ root: NavJSON) -> PlaceStory.Photo? {
        let info = root["query"]["pages"][0]["imageinfo"][0]
        let width = Int(info["thumbwidth"].double(0)), height = Int(info["thumbheight"].double(0))
        guard info["mime"].string("") == "image/jpeg", width >= 400, height >= 250,
              let url = webURL(info["thumburl"].string("")), let page = webURL(info["descriptionurl"].string("")) else { return nil }
        let license = PlaceStoryRules.plain(info["extmetadata"]["LicenseShortName"]["value"].string(""), limit: 40)
        let author = PlaceStoryRules.plain(info["extmetadata"]["Artist"]["value"].string(""))
        guard !license.isEmpty else { return nil }
        let isPublic = license.lowercased().hasPrefix("public domain") || license.uppercased().hasPrefix("CC0")
        guard isPublic || !author.isEmpty else { return nil }
        return PlaceStory.Photo(url: url, width: width, height: height, author: author, license: license, page: page)
    }

    /// Only addresses of Wikimedia are opened or downloaded, always over https, without what they add to count visits.
    static func webURL(_ text: String) -> URL? {
        let whole = text.hasPrefix("//") ? "https:" + text : text
        guard var parts = URLComponents(string: whole), parts.scheme == "https", let host = parts.host?.lowercased(),
              host.hasSuffix(".wikipedia.org") || host.hasSuffix(".wikimedia.org") else { return nil }
        parts.query = nil
        return parts.url
    }
}
