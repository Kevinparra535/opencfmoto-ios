// SPDX-License-Identifier: AGPL-3.0-or-later
// TileImageCache with a fake HTTP server (macOS CI): download → decode → memory/disk, night
// variants (lightness inversion by default, osmdroid RGB inversion for parity, never mixed), dedupe,
// 2-download limit, negative caching, stale serving, ancestors, prefetch.
#if canImport(CoreGraphics) && canImport(ImageIO) && canImport(CoreVideo) && canImport(CoreText)
import CoreGraphics
import CoreVideo
import ImageIO
import XCTest
import OpenCfMotoCore
@testable import OpenCfMotoApple

private func pollUntil(_ timeout: TimeInterval = 5, _ condition: () -> Bool) -> Bool {
    let deadline = Date().addingTimeInterval(timeout)
    while Date() < deadline {
        if condition() { return true }
        Thread.sleep(forTimeInterval: 0.01)
    }
    return condition()
}

/// 256×256 PNG: top half `top`, bottom half `bottom` (0xRRGGBB; default red over blue).
private func makePNG(top: UInt32 = 0xFF0000, bottom: UInt32 = 0x0000FF) -> Data {
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    let ctx = CGContext(data: nil, width: 256, height: 256, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    func color(_ rgb: UInt32) -> CGColor {
        CGColor(colorSpace: space, components: [CGFloat((rgb >> 16) & 0xFF) / 255, CGFloat((rgb >> 8) & 0xFF) / 255,
                                                CGFloat(rgb & 0xFF) / 255, 1])!
    }
    ctx.setFillColor(color(top))
    ctx.fill(CGRect(x: 0, y: 128, width: 256, height: 128)) // CG y-up: the top half
    ctx.setFillColor(color(bottom))
    ctx.fill(CGRect(x: 0, y: 0, width: 256, height: 128))
    let image = ctx.makeImage()!
    let data = NSMutableData()
    let dest = CGImageDestinationCreateWithData(data as CFMutableData, "public.png" as CFString, 1, nil)!
    CGImageDestinationAddImage(dest, image, nil)
    XCTAssertTrue(CGImageDestinationFinalize(dest))
    return data as Data
}

private final class FakeTileServer: HTTPClient, @unchecked Sendable {
    private let lock = NSLock()
    private var _requests: [HTTPRequest] = []
    private var inFlight = 0
    private var _maxInFlight = 0
    var status = 200
    var delay: TimeInterval = 0
    var offline = false
    /// Served tile (set before the first request).
    var png = makePNG()

    var requests: [HTTPRequest] { lock.withLock { _requests } }
    var maxInFlight: Int { lock.withLock { _maxInFlight } }

    func send(_ request: HTTPRequest) async throws -> HTTPResponse {
        let (status, delay, offline) = lock.withLock { () -> (Int, TimeInterval, Bool) in
            _requests.append(request)
            inFlight += 1
            _maxInFlight = max(_maxInFlight, inFlight)
            return (self.status, self.delay, self.offline)
        }
        if delay > 0 { try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000)) }
        lock.withLock { inFlight -= 1 }
        if offline { throw HTTPClientError.noNetwork }
        return HTTPResponse(status: status, headers: ["content-type": "image/png"], body: status == 200 ? png : Data())
    }
}

final class VideoTileCacheAppleTests: XCTestCase {
    private func tempDir() -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("ocm-tiles-\(UUID().uuidString)")
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        return dir
    }

    /// A tile server the rider configured (corridor prefetch allowed, navigation-dash.md §10.4).
    static let customTemplate = "https://tiles.example.com/{z}/{x}/{y}.png"

    private func makeCache(_ server: FakeTileServer, dir: URL, template: String = BikeSettings().tileURLTemplate,
                           nightStyle: TileNightStyle = .lightnessInvert) -> (TileImageCache, Locked<[TileCacheKey]>) {
        let cache = TileImageCache(httpClient: server, configuration: .init(urlTemplate: template, directory: dir,
                                                                            nightStyle: nightStyle))
        let loaded = Locked<[TileCacheKey]>([])
        cache.onTileLoaded = { k in loaded.withLock { $0.append(k) } }
        return (cache, loaded)
    }

    private func rgb(_ pb: CVPixelBuffer, _ x: Int, _ y: Int) -> [Int] {
        guard let p = PixelBufferFactory.pixel(pb, x: x, y: y) else { return [] }
        return [Int(p.r), Int(p.g), Int(p.b)]
    }

    /// Channel-wise equality within ±`tolerance` (dimmed values may round either way through CG).
    private func assertRGB(_ got: [Int], _ expected: [Int], tolerance: Int = 1, _ message: String = "",
                           file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(got.count, 3, message, file: file, line: line)
        for (g, e) in zip(got, expected) {
            XCTAssertLessThanOrEqual(abs(g - e), tolerance, "\(message): got \(got), expected \(expected)", file: file, line: line)
        }
    }

    /// Draws tile 16/100/200 day (left half) and night (right half) into a 128×64 buffer.
    private func renderDayAndNight(_ cache: TileImageCache) throws -> CVPixelBuffer {
        let renderer = DashRenderer(tileCache: cache)
        let pb = try XCTUnwrap(PixelBufferFactory.makeStandaloneBuffer(width: 128, height: 64))
        renderer.render(DashDisplayList(size: DashSize(width: 128, height: 64), background: .black, commands: [
            .tile(z: 16, x: 100, y: 200, rect: DashRect(x: 0, y: 0, width: 64, height: 64), treatment: .normal),
            .tile(z: 16, x: 100, y: 200, rect: DashRect(x: 64, y: 0, width: 64, height: 64), treatment: .inverted),
        ]), into: pb)
        XCTAssertEqual(renderer.stats.tilesDrawn, 2)
        return pb
    }

    func testDownloadDecodeAndDrawUprightDayAndNight() throws {
        let server = FakeTileServer()
        let (cache, loaded) = makeCache(server, dir: tempDir())
        XCTAssertNil(cache.image(z: 16, x: 100, y: 200, night: false))
        cache.request(z: 16, x: 100, y: 200)
        XCTAssertTrue(pollUntil { loaded.current.contains(TileCacheKey(z: 16, x: 100, y: 200)) })
        let request = try XCTUnwrap(server.requests.first)
        XCTAssertEqual(request.url.absoluteString, "https://tile.openstreetmap.org/16/100/200.png")
        XCTAssertEqual(request.headers["User-Agent"], AppHTTPIdentity.userAgent)
        let image = try XCTUnwrap(cache.image(z: 16, x: 100, y: 200, night: false))
        XCTAssertEqual(image.width, 256)

        let pb = try renderDayAndNight(cache)
        XCTAssertEqual(rgb(pb, 32, 10), [255, 0, 0], "day tile upright: red on top")
        XCTAssertEqual(rgb(pb, 32, 54), [0, 0, 255])
        // default night = lightness inversion: pure red / blue (L = 0.5) keep their colour, ×0.9 dimmed
        assertRGB(rgb(pb, 96, 10), [230, 0, 0], "night keeps the hue (red on top)")
        assertRGB(rgb(pb, 96, 54), [0, 0, 230])
        XCTAssertEqual(cache.stats.nightVariantsBuilt, 1)
        XCTAssertEqual(server.requests.count, 1)
        XCTAssertEqual(cache.nightStyle, .lightnessInvert)
    }

    /// P0 (D05): the dash map's muted treatments, built once per tile from the decoded image (red top, blue
    /// bottom) through `TileMutedFilter` and cached; the classic variants stay available beside them.
    func testMutedDayAndNightVariantsAreBuiltOnceAndDrawn() throws {
        let server = FakeTileServer()
        let (cache, loaded) = makeCache(server, dir: tempDir())
        cache.request(z: 16, x: 100, y: 200)
        XCTAssertTrue(pollUntil { loaded.current.contains(TileCacheKey(z: 16, x: 100, y: 200)) })
        let renderer = DashRenderer(tileCache: cache)
        let pb = try XCTUnwrap(PixelBufferFactory.makeStandaloneBuffer(width: 128, height: 64))
        let list = DashDisplayList(size: DashSize(width: 128, height: 64), background: .black, commands: [
            .tile(z: 16, x: 100, y: 200, rect: DashRect(x: 0, y: 0, width: 64, height: 64), treatment: .mutedDay),
            .tile(z: 16, x: 100, y: 200, rect: DashRect(x: 64, y: 0, width: 64, height: 64), treatment: .mutedNight),
        ])
        renderer.render(list, into: pb)
        XCTAssertEqual(renderer.stats.tilesDrawn, 2)
        // TileMutedFilter.apply of pure red / blue: a fifth (day) or less (night) of the colour is left
        assertRGB(rgb(pb, 32, 10), [134, 83, 83], tolerance: 2, "muted day red")
        assertRGB(rgb(pb, 32, 54), [88, 88, 139], tolerance: 2, "muted day blue")
        assertRGB(rgb(pb, 96, 10), [137, 99, 99], tolerance: 2, "muted night red")
        assertRGB(rgb(pb, 96, 54), [121, 121, 159], tolerance: 2, "muted night blue")
        XCTAssertEqual(cache.stats.mutedVariantsBuilt, 2)
        XCTAssertEqual(cache.stats.nightVariantsBuilt, 0)
        renderer.render(list, into: pb) // cached: nothing rebuilt
        XCTAssertEqual(cache.stats.mutedVariantsBuilt, 2)
        XCTAssertNotNil(cache.image(z: 16, x: 100, y: 200, treatment: .mutedDay))
        XCTAssertNotNil(cache.image(z: 16, x: 100, y: 200, night: true)) // the classic night variant still builds
        XCTAssertEqual(cache.stats.nightVariantsBuilt, 1)
        XCTAssertEqual(server.requests.count, 1)
    }

    func testNightStylesOnOSMColoursAndSwitchingNeverMixesVariants() throws {
        let server = FakeTileServer()
        server.png = makePNG(top: 0xC8FACC, bottom: 0xAAD3DF) // OSM park over OSM water
        let (cache, loaded) = makeCache(server, dir: tempDir(), nightStyle: .rgbInvert)
        cache.request(z: 16, x: 100, y: 200)
        XCTAssertTrue(pollUntil { loaded.current.contains(TileCacheKey(z: 16, x: 100, y: 200)) })
        // (mid-range colours: ±2 for a possible colour-management step in the PNG round trip)
        // Android parity (osmdroid INVERT_COLORS): the park turns magenta, the water orange
        var pb = try renderDayAndNight(cache)
        assertRGB(rgb(pb, 32, 10), [0xC8, 0xFA, 0xCC], tolerance: 2, "day park")
        assertRGB(rgb(pb, 32, 54), [0xAA, 0xD3, 0xDF], tolerance: 2, "day water")
        assertRGB(rgb(pb, 96, 10), [0x37, 0x05, 0x33], tolerance: 2, "osmdroid night park")
        assertRGB(rgb(pb, 96, 54), [0x55, 0x2C, 0x20], tolerance: 2, "osmdroid night water")
        XCTAssertEqual(cache.stats.nightVariantsBuilt, 1)
        // switching at runtime rebuilds the variant: dark green park, dark blue water (×0.9)
        cache.nightStyle = .lightnessInvert
        pb = try renderDayAndNight(cache)
        assertRGB(rgb(pb, 96, 10), [5, 50, 8], tolerance: 2, "lightness night park")   // (5,55,9) × 0.9
        assertRGB(rgb(pb, 96, 54), [29, 66, 77], tolerance: 2, "lightness night water") // (32,73,85) × 0.9
        let park = rgb(pb, 96, 10), water = rgb(pb, 96, 54)
        XCTAssertTrue(park.count == 3 && park[1] > park[0] + 30 && park[1] > park[2] + 30, "green stays green: \(park)")
        XCTAssertTrue(water.count == 3 && water[2] > water[1] && water[1] > water[0] + 20, "blue stays blue: \(water)")
        assertRGB(rgb(pb, 32, 10), [0xC8, 0xFA, 0xCC], tolerance: 2, "the day image is untouched")
        XCTAssertEqual(cache.stats.nightVariantsBuilt, 2)
        // … and back: never the cached variant of the other style
        cache.nightStyle = .rgbInvert
        pb = try renderDayAndNight(cache)
        assertRGB(rgb(pb, 96, 10), [0x37, 0x05, 0x33], tolerance: 2)
        XCTAssertEqual(cache.stats.nightVariantsBuilt, 3)
        // the same style again is a no-op (variants kept)
        cache.nightStyle = .rgbInvert
        _ = try renderDayAndNight(cache)
        XCTAssertEqual(cache.stats.nightVariantsBuilt, 3)
        XCTAssertEqual(server.requests.count, 1)
    }

    func testRequestsAreDeduplicatedAndAtMostTwoRunConcurrently() throws {
        let server = FakeTileServer()
        server.delay = 0.1
        let (cache, loaded) = makeCache(server, dir: tempDir())
        for _ in 0 ..< 10 { cache.request(z: 15, x: 1, y: 1) }
        for x in 2 ..< 8 { cache.request(z: 15, x: x, y: 1) }
        XCTAssertTrue(pollUntil(10) { Set(loaded.current).count == 7 })
        XCTAssertEqual(server.requests.count, 7)
        XCTAssertLessThanOrEqual(server.maxInFlight, 2)
        XCTAssertGreaterThanOrEqual(server.maxInFlight, 1)
    }

    /// Stadia Maps (navigation-dash.md §10.5): the key rides in the download URL only — the disk folder is the
    /// key-less template's, so a new key keeps the tiles — and the corridor prefetch runs.
    func testTheStadiaKeyIsOnlyInTheDownloadURL() throws {
        let dir = tempDir()
        let server = FakeTileServer()
        let template = MapTileSource.stadiaPresets[0].template
        let (cache, loaded) = makeCache(server, dir: dir, template: template)
        cache.apiKey = "test-key"
        cache.request(z: 14, x: 3, y: 4)
        XCTAssertTrue(pollUntil { !loaded.current.isEmpty })
        let url = try XCTUnwrap(server.requests.first?.url)
        XCTAssertEqual(url.host, "tiles.stadiamaps.com")
        XCTAssertEqual(url.query, "api_key=test-key")
        let file = dir.appendingPathComponent(TileDiskLayout.sourceKey(for: template)).appendingPathComponent("14/3/4.png")
        XCTAssertTrue(pollUntil { FileManager.default.fileExists(atPath: file.path) })
        XCTAssertFalse(TileDiskLayout.sourceKey(for: template).contains("test-key"))
        cache.apiKey = "other-key"
        XCTAssertEqual(cache.urlTemplate, template, "the stored template never carries the key")
        XCTAssertGreaterThan(cache.prefetch(corridor: [GeoPoint(lat: 45.0, lon: 25.0), GeoPoint(lat: 45.01, lon: 25.02)],
                                            zooms: 14 ... 14, radiusMeters: 100), 0)
        XCTAssertTrue(pollUntil(10) { server.requests.count > 1 })
        XCTAssertTrue(server.requests.dropFirst().allSatisfy { $0.url.query == "api_key=other-key" })
    }

    /// Stadia's terms: at most 100 MB cached on the device. With a Stadia template the cache purges to the 90 MiB cap
    /// even when its own cap is larger; with another template it keeps its own.
    func testTheStadiaCapHoldsTheDiskUnder90MiB() throws {
        let dir = tempDir()
        // 100 MiB of old tiles in another source's folder.
        let old = dir.appendingPathComponent("tiles.example.com-00000000/14/1", isDirectory: true)
        try FileManager.default.createDirectory(at: old, withIntermediateDirectories: true)
        let chunk = Data(count: 5 * 1024 * 1024)
        for i in 0 ..< 20 { try chunk.write(to: old.appendingPathComponent("\(i).png")) }
        func total() -> Int64 {
            let files = FileManager.default.enumerator(at: dir, includingPropertiesForKeys: [.fileSizeKey])?
                .compactMap { $0 as? URL } ?? []
            return files.reduce(0) { $0 + Int64((try? $1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
        }
        let server = FakeTileServer()
        let (cache, _) = makeCache(server, dir: dir, template: Self.customTemplate)
        _ = cache
        Thread.sleep(forTimeInterval: 3.5) // the start-up sweep
        XCTAssertEqual(total(), 100 * 1024 * 1024, "512 MiB cap: nothing purged")
        cache.urlTemplate = MapTileSource.stadiaPresets[0].template
        XCTAssertTrue(pollUntil(10) { total() <= MapTileSource.stadiaCacheCapBytes }, "\(total() / 1_048_576) MiB")
    }

    func testDiskCacheServesANewInstanceOffline() throws {
        let dir = tempDir()
        let server = FakeTileServer()
        let (cache, loaded) = makeCache(server, dir: dir)
        cache.request(z: 14, x: 3, y: 4)
        XCTAssertTrue(pollUntil { !loaded.current.isEmpty })
        let file = dir.appendingPathComponent(TileDiskLayout.sourceKey(for: cache.urlTemplate)).appendingPathComponent("14/3/4.png")
        XCTAssertTrue(pollUntil { FileManager.default.fileExists(atPath: file.path) })

        let offline = FakeTileServer()
        offline.offline = true
        let (second, loaded2) = makeCache(offline, dir: dir)
        second.request(z: 14, x: 3, y: 4)
        XCTAssertTrue(pollUntil { !loaded2.current.isEmpty })
        XCTAssertNotNil(second.image(z: 14, x: 3, y: 4, night: false))
        XCTAssertEqual(second.stats.diskHits, 1)
        XCTAssertEqual(offline.requests.count, 0, "fresh disk tile: no network")
    }

    func testStaleDiskTileIsServedAndRefreshed() throws {
        let dir = tempDir()
        let server = FakeTileServer()
        let (cache, loaded) = makeCache(server, dir: dir)
        let file = dir.appendingPathComponent(TileDiskLayout.sourceKey(for: cache.urlTemplate)).appendingPathComponent("13/5/6.png")
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try server.png.write(to: file)
        let old = Date().addingTimeInterval(-100 * 24 * 3600)
        try FileManager.default.setAttributes([.creationDate: old, .modificationDate: old], ofItemAtPath: file.path)
        cache.request(z: 13, x: 5, y: 6)
        XCTAssertTrue(pollUntil { !loaded.current.isEmpty })
        XCTAssertEqual(cache.stats.staleServed, 1)
        XCTAssertTrue(pollUntil { server.requests.count == 1 }, "expired tile refreshed in the background")
        XCTAssertTrue(pollUntil { cache.stats.downloads == 1 })
    }

    func testMissingTileIsNotHammered() throws {
        let server = FakeTileServer()
        server.status = 404
        let (cache, _) = makeCache(server, dir: tempDir())
        cache.request(z: 19, x: 10, y: 10)
        XCTAssertTrue(pollUntil { cache.stats.downloadFailures == 1 })
        for _ in 0 ..< 5 { cache.request(z: 19, x: 10, y: 10) }
        Thread.sleep(forTimeInterval: 0.3)
        XCTAssertEqual(server.requests.count, 1)
        XCTAssertNil(cache.image(z: 19, x: 10, y: 10, night: false))
    }

    func testTilesBeyondTheServerZoomAreNeverFetched() throws {
        let server = FakeTileServer()
        let (cache, _) = makeCache(server, dir: tempDir())
        cache.request(z: 20, x: 10, y: 10) // OSM serves 0…19
        Thread.sleep(forTimeInterval: 0.3)
        XCTAssertEqual(server.requests.count, 0)
    }

    func testAncestorFallbackCropsTheRightQuadrant() throws {
        let server = FakeTileServer()
        let (cache, loaded) = makeCache(server, dir: tempDir())
        cache.request(z: 15, x: 50, y: 100)
        XCTAssertTrue(pollUntil { !loaded.current.isEmpty })
        // Children of 15/50/100 at z16: (100,200) top-left, (100,201) bottom-left.
        let topLeft = try XCTUnwrap(cache.fallbackImage(z: 16, x: 100, y: 200, night: false))
        XCTAssertEqual(topLeft.width, 128)
        let pb = try XCTUnwrap(PixelBufferFactory.makeStandaloneBuffer(width: 64, height: 64))
        let renderer = DashRenderer(tileCache: cache)
        renderer.render(DashDisplayList(size: DashSize(width: 64, height: 64), background: .black, commands: [
            .tile(z: 16, x: 100, y: 200, rect: DashRect(x: 0, y: 0, width: 32, height: 64), treatment: .normal),
            .tile(z: 16, x: 100, y: 201, rect: DashRect(x: 32, y: 0, width: 32, height: 64), treatment: .normal),
        ]), into: pb)
        XCTAssertEqual(rgb(pb, 16, 32), [255, 0, 0], "top-left child is entirely in the red half")
        XCTAssertEqual(rgb(pb, 48, 32), [0, 0, 255], "bottom-left child is entirely in the blue half")
        XCTAssertEqual(renderer.stats.tilesFromParent, 2)
    }

    func testPrefetchDownloadsTheCorridorFromACustomServer() throws {
        let server = FakeTileServer()
        let (cache, _) = makeCache(server, dir: tempDir(), template: Self.customTemplate)
        let n = cache.prefetch(corridor: [GeoPoint(lat: 45.0, lon: 25.0), GeoPoint(lat: 45.01, lon: 25.02)],
                               zooms: 14 ... 15, radiusMeters: 150)
        XCTAssertGreaterThan(n, 0)
        XCTAssertLessThanOrEqual(n, cache.configuration.maxPrefetchTiles)
        XCTAssertTrue(pollUntil(10) { server.requests.count == n }, "\(server.requests.count) of \(n)")
        XCTAssertTrue(pollUntil { cache.stats.downloads == n })
        XCTAssertTrue(server.requests.allSatisfy { $0.url.host == "tiles.example.com" })
    }

    /// OSMF tile usage policy: no prefetch from the OpenStreetMap Foundation servers (the default template
    /// and its aliases) — not one request, while a visible tile still loads.
    func testNoPrefetchFromTheOSMFServers() throws {
        for template in [BikeSettings().tileURLTemplate, "https://a.tile.openstreetmap.org/{z}/{x}/{y}.png"] {
            let server = FakeTileServer()
            let (cache, loaded) = makeCache(server, dir: tempDir(), template: template)
            let n = cache.prefetch(corridor: [GeoPoint(lat: 45.0, lon: 25.0), GeoPoint(lat: 45.01, lon: 25.02)],
                                   zooms: 14 ... 17, radiusMeters: 250)
            XCTAssertEqual(n, 0, template)
            cache.request(z: 14, x: 1, y: 2)
            XCTAssertTrue(pollUntil { loaded.current.contains(TileCacheKey(z: 14, x: 1, y: 2)) }, template)
            Thread.sleep(forTimeInterval: 0.3)
            XCTAssertEqual(server.requests.map(\.url.path), ["/14/1/2.png"], "\(template): only the visible tile")
            XCTAssertEqual(cache.stats.prefetchQueued, 0, template)
        }
    }

    // MARK: trip pack (navigation-dash.md §15 «Trip pack»)

    private func tiles(_ n: Int, z: Int = 15, x0: Int = 18_000, y0: Int = 11_000) -> [TripPackTile] {
        (0 ..< n).map { TripPackTile(z: z, x: x0 + $0 % 8, y: y0 + $0 / 8) }
    }

    private func diskFile(_ dir: URL, _ template: String, _ k: TileCacheKey) -> URL {
        dir.appendingPathComponent(TileDiskLayout.sourceKey(for: template), isDirectory: true)
            .appendingPathComponent(TileDiskLayout.relativePath(k))
    }

    /// Offline with the pack on disk: a deeper tile the dash asks for is drawn from its ancestor read from disk
    /// (memory was empty), instead of a blank map.
    func testAMissingTileIsDrawnFromAnAncestorOnDisk() throws {
        let server = FakeTileServer()
        server.offline = true
        let dir = tempDir()
        let parent = TileCacheKey(z: 15, x: 50, y: 100)
        let file = diskFile(dir, Self.customTemplate, parent)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try makePNG().write(to: file)
        let (cache, loaded) = makeCache(server, dir: dir, template: Self.customTemplate)
        XCTAssertNil(cache.fallbackImage(z: 17, x: 200, y: 400, night: false))
        cache.request(z: 17, x: 200, y: 400) // two levels below 15/50/100, top-left quadrant
        XCTAssertTrue(pollUntil { loaded.current.contains(parent) }, "the ancestor is loaded and reported")
        let img = try XCTUnwrap(cache.fallbackImage(z: 17, x: 200, y: 400, night: false))
        XCTAssertEqual(img.width, 64)
        XCTAssertNil(cache.image(z: 17, x: 200, y: 400, night: false), "the tile itself is still missing")
    }

    func testThePackDownloadsToDiskWithoutFillingMemory() async throws {
        let server = FakeTileServer()
        let dir = tempDir()
        let (cache, loaded) = makeCache(server, dir: dir, template: Self.customTemplate)
        let want = tiles(12)
        let reports = Locked<[TripPackTileProgress]>([])
        let p = await cache.pack(want) { r in reports.withLock { $0.append(r) } }
        XCTAssertEqual(p.outcome, .finished)
        XCTAssertEqual(p.total, 12)
        XCTAssertEqual(p.downloaded, 12)
        XCTAssertEqual(p.readyFraction, 1)
        XCTAssertEqual(server.requests.count, 12)
        XCTAssertGreaterThanOrEqual(reports.current.count, 12)
        XCTAssertEqual(reports.current.last, p)
        XCTAssertTrue(loaded.current.isEmpty, "packed tiles do not trigger re-renders")
        for t in want {
            XCTAssertNil(cache.image(z: t.z, x: t.x, y: t.y, night: false), "not decoded into memory")
            let k = TileCacheKey(z: t.z, x: t.x, y: t.y)
            XCTAssertTrue(pollUntil { FileManager.default.fileExists(atPath: self.diskFile(dir, Self.customTemplate, k).path) })
        }
        // The same trip again: everything is on disk, nothing is downloaded.
        let again = await cache.pack(want + want)
        XCTAssertEqual(again.outcome, .finished)
        XCTAssertEqual(again.total, 12, "duplicates counted once")
        XCTAssertEqual(again.cached, 12)
        XCTAssertEqual(server.requests.count, 12)
    }

    func testThePackStopsWhenTheNetworkIsGone() async throws {
        let server = FakeTileServer()
        server.offline = true
        let (cache, _) = makeCache(server, dir: tempDir(), template: Self.customTemplate)
        let p = await cache.pack(tiles(40))
        XCTAssertEqual(p.outcome, .offline)
        XCTAssertEqual(p.downloaded, 0)
        XCTAssertGreaterThanOrEqual(p.failed, TileImageCache.packOfflineAfter)
        XCTAssertGreaterThan(p.skipped, 0)
        XCTAssertEqual(p.done, 40)
        XCTAssertLessThan(server.requests.count, 40, "the rest was never tried")
    }

    func testTheOSMFServersRefuseThePack() async throws {
        let server = FakeTileServer()
        let (cache, _) = makeCache(server, dir: tempDir())
        let p = await cache.pack(tiles(5))
        XCTAssertEqual(p.outcome, .refused)
        XCTAssertEqual(p.skipped, 5)
        Thread.sleep(forTimeInterval: 0.2)
        XCTAssertEqual(server.requests.count, 0)
    }

    /// The dash never waits behind the pack: a tile it asks for jumps the queue and lands in memory.
    func testAVisibleTileJumpsThePackQueue() async throws {
        let server = FakeTileServer()
        server.delay = 0.05
        let (cache, loaded) = makeCache(server, dir: tempDir(), template: Self.customTemplate)
        let want = tiles(40)
        let late = want[39]
        let run = Task { await cache.pack(want) }
        XCTAssertTrue(pollUntil { server.requests.count >= 2 })
        cache.request(z: late.z, x: late.x, y: late.y)
        let key = TileCacheKey(z: late.z, x: late.x, y: late.y)
        XCTAssertTrue(pollUntil { loaded.current.contains(key) })
        let path = "/\(late.z)/\(late.x)/\(late.y).png"
        let order = server.requests.map(\.url.path)
        let at = try XCTUnwrap(order.firstIndex(of: path))
        XCTAssertLessThan(at, 10, "asked for by the dash: not the 40th download")
        XCTAssertNotNil(cache.image(z: late.z, x: late.x, y: late.y, night: false))
        let p = await run.value
        XCTAssertEqual(p.outcome, .finished)
        XCTAssertEqual(p.downloaded, 40, "the promoted tile still counts for the pack")
    }

    func testCancellingThePackDropsItsQueue() async throws {
        let server = FakeTileServer()
        server.delay = 0.1
        let (cache, _) = makeCache(server, dir: tempDir(), template: Self.customTemplate)
        let run = Task { await cache.pack(self.tiles(40)) }
        XCTAssertTrue(pollUntil { server.requests.count >= 2 })
        cache.cancelPack()
        let p = await run.value
        XCTAssertEqual(p.outcome, .cancelled)
        XCTAssertGreaterThan(p.skipped, 30)
        Thread.sleep(forTimeInterval: 0.4)
        XCTAssertLessThan(server.requests.count, 10)
    }

    /// A corridor queued for a custom server is dropped when the template becomes an OSMF one: none of it
    /// is ever fetched from the new server.
    func testAQueuedCorridorNeverMovesToTheOSMFServer() throws {
        let server = FakeTileServer()
        server.delay = 0.2 // two downloads at a time: the rest of the corridor waits in the queue
        let (cache, _) = makeCache(server, dir: tempDir(), template: Self.customTemplate)
        let n = cache.prefetch(corridor: [GeoPoint(lat: 45.0, lon: 25.0), GeoPoint(lat: 45.05, lon: 25.08)],
                               zooms: 14 ... 16, radiusMeters: 250)
        XCTAssertGreaterThan(n, 4)
        XCTAssertTrue(pollUntil { !server.requests.isEmpty })
        cache.urlTemplate = BikeSettings().tileURLTemplate
        Thread.sleep(forTimeInterval: 1)
        XCTAssertFalse(server.requests.contains { $0.url.host == "tile.openstreetmap.org" }, "\(server.requests.map(\.url))")
        XCTAssertLessThan(server.requests.count, n, "the rest of the corridor was dropped")
        XCTAssertEqual(cache.prefetch(corridor: [GeoPoint(lat: 45.0, lon: 25.0), GeoPoint(lat: 45.01, lon: 25.02)],
                                      zooms: 14 ... 15, radiusMeters: 150), 0, "and the OSMF server gets no new one")
    }

    func testTemplateChangeDropsMemory() throws {
        let server = FakeTileServer()
        let (cache, loaded) = makeCache(server, dir: tempDir())
        cache.request(z: 12, x: 1, y: 2)
        XCTAssertTrue(pollUntil { !loaded.current.isEmpty })
        XCTAssertNotNil(cache.image(z: 12, x: 1, y: 2, night: false))
        cache.urlTemplate = "https://tiles.example.com/{z}/{x}/{y}.png"
        XCTAssertNil(cache.image(z: 12, x: 1, y: 2, night: false))
        cache.request(z: 12, x: 1, y: 2)
        XCTAssertTrue(pollUntil { server.requests.contains { $0.url.host == "tiles.example.com" } })
    }
}
#endif
