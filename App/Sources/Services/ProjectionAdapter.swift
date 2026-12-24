// SPDX-License-Identifier: AGPL-3.0-or-later
// `DashProjecting` on iOS: DashDisplayList → DashRenderer (CoreGraphics, CoreText, raster tiles from
// TileImageCache over the smart HTTP client) → DashProjectionEngine (VideoToolbox H.264, pull-paced,
// hold IDR / software encoder in the background) with ThermalMonitor caps. The same DashRenderer
// draws the phone preview of the dash (AppPlatform.dashRenderer). Album artwork for the Apple Music
// tile / sheet (`DashDrawCommand.image`) comes from `images`, filled by `setDashImage(id:data:)`.
//
// Locked iPhone, Phase 1: while the phone is locked the engine walks the ladder of the rider's policy
// (Settings › Locked iPhone; default `.automatic`): a VideoToolbox software session, then RoadTrip's own
// CPU encoder (`SwiftCPUEncoder`, `cpu-swift`, through `engine.cpuEncoderFactory`), then the hold picture.
// The background budget (`appliesBackgroundBudget`) caps the frame rate from the CPU load, the heat,
// Low Power Mode and the battery (`batteryProvider`: BatteryMonitor's cache, never the main-actor port).
// The Phase 0 dry run is off. `-e2eBackgroundEncoder <policy>` overrides the policy for the whole run.

import Foundation
import OpenCfMotoCore
import OpenCfMotoApple
import OpenCfMotoAppModel

final class ProjectionAdapter: DashProjecting, @unchecked Sendable {
    let engine: DashProjectionEngine
    let renderer: DashRenderer
    let tiles: TileImageCache
    /// Raster images of the dash UI (Apple Music artwork), shared with the phone preview.
    let images = DashImageStore()
    let textMeasurer: DashTextMeasurer = CoreTextMeasurer()
    private let thermal: ThermalMonitor
    private let lock = NSLock()
    private var tileLoaded: (@Sendable () -> Void)?
    /// `-e2eBackgroundEncoder`: wins over the build default and over `setLockedStreamPolicy(_:)`.
    private let lockedStreamPolicyOverride: LockedStreamPolicy?

    /// Corridor prefetch zooms / radius (the bike follow camera sits around z15.4–18.6; the tile
    /// cache caps one prefetch at 400 tiles). Only for a tile server the rider configured: the OSMF
    /// servers (the default tile.openstreetmap.org) forbid prefetching (OSM tile usage policy).
    private static let corridorZooms = 14 ... 17
    private static let corridorRadiusMeters = 250.0

    /// The locked-phone policy until RideModel pushes the stored one: vt-sw → cpu-swift → hold.
    static let defaultLockedStreamPolicy = LockedStreamPolicy.automatic

    init(http: HTTPClient, tileURLTemplate: String, clock: MonotonicClock,
         lockedStreamPolicyOverride: LockedStreamPolicy? = nil) {
        tiles = TileImageCache(httpClient: http, configuration: TileImageCache.Configuration(urlTemplate: tileURLTemplate))
        renderer = DashRenderer(tileCache: tiles, imageStore: images)
        engine = DashProjectionEngine(renderer: renderer, clock: clock)
        thermal = ThermalMonitor()
        self.lockedStreamPolicyOverride = lockedStreamPolicyOverride
        thermal.start()
        engine.attach(thermalMonitor: thermal)
        engine.lockedStreamPolicy = lockedStreamPolicyOverride ?? Self.defaultLockedStreamPolicy
        engine.backgroundDryRun = false // Phase 0 only; the CPU rung now reports its own cost (L9)
        engine.appliesBackgroundBudget = true
        engine.batteryProvider = { BatteryMonitor.shared.status }
        engine.cpuEncoderFactory = { label in SwiftCPUEncoder(label: label) }
        if let policy = lockedStreamPolicyOverride {
            Log.i("VIDEO", "locked-phone policy \(policy.rawValue) (launch argument -e2eBackgroundEncoder)")
        }
        tiles.onTileLoaded = { [weak self] _ in
            guard let self else { return }
            self.engine.invalidate()
            self.onTileLoaded?()
        }
    }

    var frameSource: VideoFrameSource { engine }

    var stats: ProjectionStatsSummary { Self.summary(engine.stats) }

    var onTileLoaded: (@Sendable () -> Void)? {
        get { lock.withLock { tileLoaded } }
        set { lock.withLock { tileLoaded = newValue } }
    }

    var onCanvasPrepared: (@Sendable (VideoCanvas) -> Void)? {
        get { engine.onPrepared }
        set { engine.onPrepared = newValue }
    }

    func setDisplayListProvider(_ provider: (@Sendable (TimeInterval) -> DashDisplayList)?) {
        engine.displayListProvider = provider
    }

    func setHoldDisplayListProvider(_ provider: (@Sendable (TimeInterval) -> DashDisplayList)?) {
        engine.holdDisplayListProvider = provider
    }

    func setEncoderParameters(_ parameters: EncoderParameters) {
        engine.parameters = parameters
    }

    func setThermalCapsEnabled(_ enabled: Bool) {
        engine.appliesThermalCaps = enabled
    }

    func invalidate() { engine.invalidate() }
    func prepareHoldPicture() { engine.prepareHoldPicture() }
    func prepareHoldPicture(expectedCanvas: VideoCanvas) { engine.prepareHoldPicture(expectedCanvas: expectedCanvas) }
    func startWireDump(to url: URL, maxFrames: Int) throws { try engine.startWireDump(to: url, maxFrames: maxFrames) }
    func stopWireDump() { engine.stopWireDump() }
    var isWireDumpFinished: Bool { engine.isWireDumpFinished }
    func enterBackground() { engine.enterBackground() }
    func enterForeground() { engine.enterForeground() }
    func stop() { engine.stop() }

    /// Locked iPhone (P0-4): called by RideModel at `.inactive`, right after `prepareHoldPicture`.
    func prepareBackgroundEncoder() { engine.prepareBackgroundEncoder() }

    /// Locked iPhone: a stored policy (RideModel at start). `-e2eBackgroundEncoder` wins for the whole run.
    func setLockedStreamPolicy(_ policy: LockedStreamPolicy) {
        if let override = lockedStreamPolicyOverride {
            if policy != override {
                Log.i("VIDEO", "locked-phone policy \(policy.rawValue) not applied: the launch argument says \(override.rawValue)")
            }
            return
        }
        engine.lockedStreamPolicy = policy
    }

    func requestTiles(_ tiles: [DashMapTile]) {
        for t in tiles { self.tiles.request(z: t.z, x: t.x, y: t.y) }
    }

    /// The route corridor ahead of the ride, for a custom tile server only: RideModel does not ask while
    /// the template is an OSMF server (`MapTileSource.allowsCorridorPrefetch`), and the tile cache
    /// refuses it then as well.
    func prefetchCorridor(_ points: [GeoPoint]) {
        guard points.count >= 2 else { return }
        tiles.prefetch(corridor: points, zooms: Self.corridorZooms, radiusMeters: Self.corridorRadiusMeters)
    }

    /// The trip pack (nav spec §15): the route's tiles to disk, behind what the dash asks for.
    func packTiles(_ tiles: [TripPackTile], progress: @escaping @Sendable (TripPackTileProgress) -> Void) async
        -> TripPackTileProgress {
        await self.tiles.pack(tiles, progress: progress)
    }

    func cancelTilePack() {
        tiles.cancelPack()
    }

    func setTileURLTemplate(_ template: String) {
        tiles.urlTemplate = template
    }

    /// The Stadia Maps key (navigation-dash.md §10.5): the tile cache adds it to download URLs only.
    func setTileAPIKey(_ key: String) {
        tiles.apiKey = key
    }

    func clearTileCache() {
        tiles.clearDisk()
    }

    func setDashImage(id: String, data: Data?) {
        if let data {
            if !images.set(id: id, data: data) {
                // No id (F4): "music.art.<track id>" holds the song's catalog id. MusicModel's artwork
                // line just before this one names the song by its keyed token.
                Log.w("MUSIC", "artwork bytes rejected (\(data.count) bytes)")
            }
        } else {
            images.remove(id: id)
        }
        engine.invalidate()
    }

    private static func summary(_ s: DashProjectionStats) -> ProjectionStatsSummary {
        let mode: String
        switch s.mode {
        case .idle: mode = "idle"
        case .foreground: mode = "foreground"
        case .backgroundSoftware: mode = "background-software"
        case .hold: mode = "hold"
        case .stopped: mode = "stopped"
        }
        return ProjectionStatsSummary(mode: mode, renderedFrames: s.renderedFrames, encodedFrames: s.outputFrames,
                                      framesPerSecond: s.outputFPS, bitrate: s.effectiveParameters.bitrate,
                                      lastError: s.encoderErrors > 0 ? "encoder errors: \(s.encoderErrors)" : nil,
                                      encoder: s.encoder, pullRate: s.pullRate, pullsServed: s.pullsServed,
                                      holdFramesServed: s.holdFramesServed, fallbackKeyframesServed: s.fallbackKeyframesServed,
                                      encoderErrors: s.encoderErrors, cpuPercent: s.cpuPercent,
                                      backgroundFpsCap: s.backgroundFpsCap)
    }
}
