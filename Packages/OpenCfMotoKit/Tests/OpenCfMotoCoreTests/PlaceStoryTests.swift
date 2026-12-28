// SPDX-License-Identifier: AGPL-3.0-or-later
// A place's story (docs/spec/rutas.md §12): the article is surely that place's or there is none; whole sentences; a
// photo only with its credit; the place's name never leaves the phone; what was read opens again without signal.
import Foundation
import XCTest
@testable import OpenCfMotoCore

final class PlaceStoryRulesTests: XCTestCase {
    // Titles and points as es.wikipedia.org gives them around Monserrate.
    private let around: [PlaceStoryRules.Article] = [
        .init(id: 1, title: "Monserrate", point: GeoPoint(lat: 4.605833, lon: -74.056389)),
        .init(id: 2, title: "Basílica del Señor de Monserrate", point: GeoPoint(lat: 4.60556, lon: -74.05528)),
        .init(id: 3, title: "Teleférico a Monserrate", point: GeoPoint(lat: 4.6031, lon: -74.0605)),
        .init(id: 4, title: "San Diego (estación de TransMilenio)", point: GeoPoint(lat: 4.6128, lon: -74.0692)),
        .init(id: 5, title: "San Diego (Bogotá)", point: GeoPoint(lat: 4.6140, lon: -74.0690)),
        .init(id: 6, title: "Museo Nacional (estación)", point: GeoPoint(lat: 4.6151, lon: -74.0683)),
        .init(id: 7, title: "Museo Nacional de Colombia", point: GeoPoint(lat: 4.6155, lon: -74.0681)),
        .init(id: 8, title: "Parque de la Independencia (Bogotá)", point: GeoPoint(lat: 4.6118, lon: -74.0680)),
        .init(id: 9, title: "Hotel Tequendama", point: GeoPoint(lat: 4.6124, lon: -74.0713)),
    ]

    private func pick(_ name: String, _ lat: Double = 4.6058, _ lon: Double = -74.0564, _ category: String = "", around town: String = "Bogotá, Colombia") -> String? {
        PlaceStoryRules.pick(around, for: Place(name: name, lat: lat, lon: lon, category: category, subtitle: town))?.title
    }

    func testAPlaceGetsItsOwnArticle() {
        XCTAssertEqual(pick("Monserrate", 4.6058, -74.0564, "peak"), "Monserrate")
        XCTAssertEqual(pick("Cerro de Monserrate"), "Monserrate")
        XCTAssertEqual(pick("MIRADOR MONSERRATE"), "Monserrate")
        XCTAssertEqual(pick("Museo Nacional", 4.6155, -74.0682, "museum"), "Museo Nacional de Colombia", "not the station of the same name")
        XCTAssertEqual(pick("San Diego", 4.6135, -74.0691, "neighbourhood"), "San Diego (Bogotá)")
        XCTAssertEqual(pick("Hotel Tequendama", 4.6124, -74.0713, "hotel"), "Hotel Tequendama")
    }

    func testADoubtMeansNoStory() {
        XCTAssertNil(pick("Hotel Monserrate", 4.6058, -74.0564, "hotel"), "a business next to the place")
        XCTAssertNil(pick("Restaurante Monserrate"))
        XCTAssertNil(pick("Café Monserrate", 4.6058, -74.0564, "cafe"))
        XCTAssertNil(pick("Plaza de la Independencia", 4.6118, -74.0680), "a square is not the park")
        XCTAssertNil(pick("Mirador", 4.6058, -74.0564, "viewpoint"), "no name of its own")
        XCTAssertNil(pick("Cerro de Guadalupe"))
        XCTAssertNil(pick("Monserrate", 4.70, -74.0564, "peak"), "the same name, ten kilometres away")
        XCTAssertNil(pick("Tequendama", 4.6124, -74.0713), "the place is not the hotel named after it")
        XCTAssertNil(pick("Teleférico", 4.6031, -74.0605))
    }

    func testATownIsNotItsLagoon() {
        let list: [PlaceStoryRules.Article] = [
            .init(id: 1, title: "Laguna de Guatavita", point: GeoPoint(lat: 4.977, lon: -73.775)),
            .init(id: 2, title: "Guatavita", point: GeoPoint(lat: 4.935, lon: -73.834)),
        ]
        func pick(_ name: String, _ category: String, _ p: GeoPoint) -> Int? {
            PlaceStoryRules.pick(list, for: Place(name: name, lat: p.lat, lon: p.lon, category: category))?.id
        }
        XCTAssertEqual(pick("Guatavita", "town", GeoPoint(lat: 4.94, lon: -73.83)), 2)
        XCTAssertEqual(pick("Laguna de Guatavita", "water", GeoPoint(lat: 4.98, lon: -73.77)), 1)
        XCTAssertNil(pick("Laguna del Cacique Guatavita", "water", GeoPoint(lat: 4.98, lon: -73.77)), "one word more: not surely the same")
        let lagoon = [list[0]]
        XCTAssertNil(PlaceStoryRules.pick(lagoon, for: Place(name: "Guatavita", lat: 4.94, lon: -73.83, category: "town")))
        // Any other place there by that name is the lagoon.
        XCTAssertEqual(PlaceStoryRules.pick(lagoon, for: Place(name: "Guatavita", lat: 4.977, lon: -73.775, category: "viewpoint"))?.id, 1)
    }

    func testWhatIsNeverAsked() {
        func asks(_ name: String, _ category: String = "") -> Bool { PlaceStoryRules.isWorthAsking(Place(name: name, lat: 4, lon: -74, category: category)) }
        XCTAssertTrue(asks("Laguna Verde"))
        XCTAssertTrue(asks("Zipaquirá", "town"))
        XCTAssertFalse(asks("Estación Norte", "fuel"))
        XCTAssertFalse(asks("Calle 26 # 13-19"))
        XCTAssertFalse(asks("Carrera 7 con 72"))
        XCTAssertFalse(asks("Km 4 vía a La Curva"))
        XCTAssertFalse(asks("4.6058, -74.0564"))
        XCTAssertFalse(asks("Mi casa", "home"))
        XCTAssertFalse(asks("Los Álamos", "residential"))
        XCTAssertFalse(asks("Mirador", "viewpoint"))
        XCTAssertFalse(asks(""))
        XCTAssertFalse(asks("Punto en el mapa", PlaceSearch.pointCategory))
    }

    func testTheTextIsWholeSentences() {
        let raw = "El cerro de Prueba es el más conocido de los cerros. Tiene una altitud de 3152 m s. n. m. y se ubica sobre la cordillera.\u{200B}[1]\u{200B} \nOtro párrafo."
        XCTAssertEqual(PlaceStoryRules.excerpt(raw), "El cerro de Prueba es el más conocido de los cerros. Tiene una altitud de 3152 m s. n. m. y se ubica sobre la cordillera.")
        XCTAssertEqual(PlaceStoryRules.excerpt(raw, limit: 80), "El cerro de Prueba es el más conocido de los cerros.")
        XCTAssertEqual(PlaceStoryRules.excerpt("Prueba (; ) es un pueblo ( en inglés: Test ).  Queda a 3 km.", limit: 200), "Prueba es un pueblo ( en inglés: Test). Queda a 3 km.")
        let long = String(repeating: "palabra ", count: 80)
        let cut = PlaceStoryRules.excerpt(long, limit: 100)
        XCTAssertLessThanOrEqual(cut.count, 101)
        XCTAssertTrue(cut.hasSuffix("palabra…"))
        XCTAssertEqual(PlaceStoryRules.excerpt("Mount St. Helens is a volcano. It is in Washington. It erupted in 1980.", limit: 55), "Mount St. Helens is a volcano. It is in Washington.")
        XCTAssertEqual(PlaceStoryRules.excerpt("Queda a 2600 m s. n. m. Es frío. Fin.", limit: 25), "Queda a 2600 m s. n. m.")
    }

    func testTheAuthorIsPlainText() {
        XCTAssertEqual(PlaceStoryRules.plain("<a href=\"//commons.wikimedia.org/wiki/User:X\" title=\"User:X\">Pérez &amp; Co</a>"), "Pérez & Co")
        XCTAssertEqual(PlaceStoryRules.plain("<bdi>Unknown author</bdi><span>Unknown author</span>"), "Unknown author")
        let long = PlaceStoryRules.plain(String(repeating: "xyz ", count: 40))
        XCTAssertTrue(long.count <= 61 && long.hasSuffix("xyz…"), long)
    }
}

final class PlaceStoryClientTests: XCTestCase {
    private let place = Place(name: "Laguna Verde", lat: 4.98123, lon: -73.76987, category: "water", subtitle: "Colombia")

    static func around(_ title: String, lat: Double = 4.981, lon: Double = -73.77) -> String {
        #"{"batchcomplete":true,"query":{"geosearch":[{"pageid":77,"ns":0,"title":"\#(title)","lat":\#(lat),"lon":\#(lon),"dist":120.5,"primary":true}]}}"#
    }
    static func article(_ file: String? = "Laguna_Verde.jpg") -> String {
        let image = file.map { #","pageimage":"\#($0)""# } ?? ""
        return #"{"query":{"pages":[{"pageid":77,"ns":0,"title":"Laguna Verde","extract":"La laguna Verde es un espejo de agua entre montañas. Está protegida.""#
            + image + #","fullurl":"https://es.wikipedia.org/wiki/Laguna_Verde","canonicalurl":"https://es.wikipedia.org/wiki/Laguna_Verde"}]}}"#
    }
    static func photo(license: String = "CC BY-SA 4.0", artist: String = #"<a href=\"//commons.wikimedia.org/w/index.php?title=User:Ana&amp;action=edit\" class=\"new\" title=\"User:Ana (page does not exist)\">Ana Ruiz</a>"#, mime: String = "image/jpeg") -> String {
        #"{"query":{"pages":[{"ns":6,"title":"File:X.jpg","missing":true,"known":true,"imagerepository":"shared","imageinfo":[{"size":900000,"width":1600,"height":1200,"thumburl":"https://thumb.wikimedia.org/wikipedia/commons/thumb/6/64/X.jpg/1280px-X.jpg?utm_source=es.wikipedia.org&utm_campaign=imageinfo&utm_content=thumbnail","thumbwidth":1280,"thumbheight":960,"url":"https://upload.wikimedia.org/wikipedia/commons/6/64/X.jpg","descriptionurl":"https://commons.wikimedia.org/wiki/File:X.jpg","mime":"\#(mime)","extmetadata":{"LicenseShortName":{"value":"\#(license)","source":"commons-desc-page"},"Artist":{"value":"\#(artist)"}}}]}]}}"#
    }

    private func client(_ answer: @escaping @Sendable (String) -> String?) -> (PlaceStoryClient, NavFakeHTTPClient) {
        let http = NavFakeHTTPClient { r in
            guard let text = answer(r.url.absoluteString) else { return HTTPResponse(status: 429) }
            return .navOK(Data(text.utf8))
        }
        return (PlaceStoryClient(http: http), http)
    }

    @Sendable private static func usual(_ url: String) -> String? {
        url.contains("geosearch") ? around("Laguna Verde") : url.contains("imageinfo") ? photo() : article()
    }

    func testAStoryWithItsPhotoAndBothCredits() async throws {
        let (c, http) = client(Self.usual)
        let found = try await c.story(of: place, language: .es)
        let story = try XCTUnwrap(found)
        XCTAssertEqual(story.text, "La laguna Verde es un espejo de agua entre montañas. Está protegida.")
        XCTAssertEqual(story.language, .es)
        XCTAssertEqual(story.page.absoluteString, "https://es.wikipedia.org/wiki/Laguna_Verde")
        XCTAssertEqual(story.photo?.author, "Ana Ruiz")
        XCTAssertEqual(story.photo?.license, "CC BY-SA 4.0")
        XCTAssertEqual(story.photo?.url.absoluteString, "https://thumb.wikimedia.org/wikipedia/commons/thumb/6/64/X.jpg/1280px-X.jpg", "without the visit counter")
        XCTAssertEqual(story.photo?.page.absoluteString, "https://commons.wikimedia.org/wiki/File:X.jpg")
        XCTAssertEqual(http.requests.count, 3)
    }

    func testTheNameAndTheExactPointStayOnThePhone() async throws {
        let (c, http) = client { $0.contains("geosearch") ? Self.around("Otra cosa") : nil }
        let story = try await c.story(of: place, language: .es)
        XCTAssertNil(story)
        XCTAssertEqual(http.requests.map { $0.url.host }, ["es.wikipedia.org", "en.wikipedia.org"], "the rider's language first")
        for r in http.requests {
            let text = r.url.absoluteString
            XCTAssertFalse(text.lowercased().contains("laguna") || text.lowercased().contains("verde"))
            XCTAssertTrue(text.contains("gscoord=4.98%7C-73.77"), text)
            XCTAssertNil(r.headers["User-Agent"], "the app's own, put by the throttled client")
        }
    }

    func testNothingIsAskedForAStation() async throws {
        let (c, http) = client(Self.usual)
        let story = try await c.story(of: Place(name: "Estación Norte", lat: 4, lon: -74, category: "fuel"), language: .es)
        XCTAssertNil(story)
        XCTAssertTrue(http.requests.isEmpty)
    }

    func testAPhotoWithoutItsCreditIsNotShown() async throws {
        for bad in [Self.photo(license: ""), Self.photo(artist: ""), Self.photo(mime: "image/png"), "{}"] {
            let (c, _) = client { $0.contains("imageinfo") ? bad : Self.usual($0) }
            let story = try await c.story(of: place, language: .es)
            XCTAssertNotNil(story)
            XCTAssertNil(story?.photo)
        }
        let (free, _) = client { $0.contains("imageinfo") ? Self.photo(license: "Public domain", artist: "") : Self.usual($0) }
        let story = try await free.story(of: place, language: .es)
        XCTAssertEqual(story?.photo?.author, "")
        for drawing in ["Bandera_de_Laguna_Verde.jpg", "Mapa.jpg", "Escudo.svg"] {
            let (c, http) = client { $0.contains("geosearch") ? Self.around("Laguna Verde") : Self.article(drawing) }
            let story = try await c.story(of: place, language: .es)
            XCTAssertNil(story?.photo)
            XCTAssertEqual(http.requests.count, 2)
        }
    }

    func testABusyWikipediaIsNotAnEmptyOne() async {
        for refusal in [nil, #"{"error":{"code":"ratelimited","info":"…"}}"#] as [String?] {
            let (c, _) = client { _ in refusal }
            do {
                _ = try await c.story(of: place, language: .es)
                XCTFail("it was not answered")
            } catch {}
        }
        // The photo alone refused: the text is shown.
        let (c, _) = client { $0.contains("imageinfo") ? nil : Self.usual($0) }
        let story = try? await c.story(of: place, language: .es)
        XCTAssertNotNil(story)
    }

    func testOnlyRealPhotosOfWikimediaAreDownloaded() async throws {
        XCTAssertNil(PlaceStoryClient.webURL("http://upload.wikimedia.org/a.jpg"))
        XCTAssertNil(PlaceStoryClient.webURL("https://example.com/a.jpg"))
        XCTAssertNil(PlaceStoryClient.webURL("https://wikimedia.org.example.com/a.jpg"))
        XCTAssertNil(PlaceStoryClient.webURL("javascript:alert(1)"))
        XCTAssertEqual(PlaceStoryClient.webURL("//es.wikipedia.org/wiki/A")?.absoluteString, "https://es.wikipedia.org/wiki/A")
        let photo = PlaceStory.Photo(url: URL(string: "https://upload.wikimedia.org/a.jpg")!, width: 1, height: 1, author: "A", license: "CC0", page: URL(string: "https://commons.wikimedia.org/x")!)
        let html = PlaceStoryClient(http: NavFakeHTTPClient { _ in .navOK(Data("<html>".utf8)) })
        do { _ = try await html.picture(photo); XCTFail("not a photo") } catch {}
        let jpeg = Data([0xFF, 0xD8, 0xFF, 0xE0, 1, 2])
        let good = try await PlaceStoryClient(http: NavFakeHTTPClient { _ in .navOK(jpeg) }).picture(photo)
        XCTAssertEqual(good, jpeg)
    }
}

final class PlaceStoryStoreTests: XCTestCase {
    private var directory: URL!
    override func setUp() { directory = FileManager.default.temporaryDirectory.appendingPathComponent("stories-\(UUID().uuidString)") }
    override func tearDown() { try? FileManager.default.removeItem(at: directory) }

    private func place(_ i: Int) -> Place { Place(name: "Lugar \(i)", lat: 4 + Double(i) / 100, lon: -74) }
    private func story(_ i: Int) -> PlaceStory {
        let page = URL(string: "https://es.wikipedia.org/wiki/\(i)")!
        return PlaceStory(title: "Lugar \(i)", text: "Texto \(i).", language: .es, page: page,
                          photo: PlaceStory.Photo(url: page, width: 1280, height: 960, author: "A", license: "CC0", page: page))
    }

    func testItOpensAgainWithoutSignal() {
        let a = PlaceStoryStore(directory: directory)
        XCTAssertEqual(a.saved(place(1), language: .es, now: 0), .unknown)
        a.save(story(1), picture: Data([1, 2, 3]), for: place(1), language: .es, now: 10)
        a.save(nil, picture: nil, for: place(2), language: .es, now: 10)
        let b = PlaceStoryStore(directory: directory)
        XCTAssertEqual(b.saved(place(1), language: .es, now: 20), .story(story(1)))
        XCTAssertEqual(b.picture(place(1), language: .es), Data([1, 2, 3]))
        XCTAssertEqual(b.saved(place(1), language: .en, now: 20), .unknown, "another language is another story")
        XCTAssertEqual(b.saved(place(2), language: .es, now: 20), .nothing)
        XCTAssertEqual(b.saved(place(2), language: .es, now: 10 + PlaceStoryStore.nothingAge + 1), .unknown, "asked again after a month")
        XCTAssertFalse(b.isOld(place(1), language: .es, now: 20))
        XCTAssertTrue(b.isOld(place(1), language: .es, now: 11 + PlaceStoryStore.storyAge))
    }

    func testAStoryReadAgainKeepsItsPicture() throws {
        let s = PlaceStoryStore(directory: directory)
        s.save(story(1), picture: Data([1]), for: place(1), language: .es, now: 1)
        s.save(story(1), picture: nil, for: place(1), language: .es, now: 2)
        XCTAssertEqual(s.picture(place(1), language: .es), Data([1]))
        s.save(story(1), picture: Data([2]), for: place(1), language: .es, now: 3)
        XCTAssertEqual(s.picture(place(1), language: .es), Data([2]))
        s.save(nil, picture: nil, for: place(1), language: .es, now: 4)
        XCTAssertNil(s.picture(place(1), language: .es))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: directory.path), ["stories.json"], "no picture left behind")
    }

    func testTheOldestGoButNotThoseOfARoute() throws {
        let s = PlaceStoryStore(directory: directory)
        for i in 0 ..< PlaceStoryStore.maxStories { s.save(story(i), picture: Data([1]), for: place(i), language: .es, now: Double(i)) }
        s.save(story(500), picture: Data([1]), for: place(500), language: .es, now: 1_000, keep: [place(0)])
        XCTAssertEqual(s.count, PlaceStoryStore.maxStories)
        XCTAssertNotEqual(s.saved(place(0), language: .es, now: 1_001), .unknown, "it is in a saved route")
        XCTAssertEqual(s.saved(place(1), language: .es, now: 1_001), .unknown)
        XCTAssertNotEqual(s.saved(place(500), language: .es, now: 1_001), .unknown)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: directory.path).count, PlaceStoryStore.maxStories + 1)
    }

    func testABrokenFileStartsAgain() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data("{".utf8).write(to: directory.appendingPathComponent("stories.json"))
        let s = PlaceStoryStore(directory: directory)
        XCTAssertEqual(s.count, 0)
        s.save(story(1), picture: nil, for: place(1), language: .es, now: 1)
        XCTAssertEqual(PlaceStoryStore(directory: directory).count, 1)
    }
}
