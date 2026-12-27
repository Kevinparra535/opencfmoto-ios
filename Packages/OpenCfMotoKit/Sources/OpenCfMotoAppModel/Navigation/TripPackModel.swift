// SPDX-License-Identifier: AGPL-3.0-or-later
// The trip pack (docs/spec/navigation-dash.md §15 «Trip pack»): when navigation starts, everything the ride needs
// along the route is fetched ONCE and kept, so a stretch without coverage never leaves the rider without a map.
//
// - Map tiles (TripPackPlanner bands, z12…z17) into the tile cache's disk store, behind the tiles the dash asks
//   for. The OSMF servers refuse it (OSM tile usage policy): the map then only has what was already seen.
// - Speed limits along the route (SpeedLimitCorridor, one Overpass query per 25 km), handed to SpeedLimitService
//   so the dash never asks the network for them on the way.
// - Fuel stations along the whole route (one Overpass query per RefuelPlanner query span), seeded into
//   RefuelPlanModel: the refuel plan works offline.
// - The altitude profile and the weather along the route («Ruta viva», RouteSky): one Open-Meteo elevation request
//   and one forecast request, read offline by RouteSkyModel for the deck and the dash. Once the rest is stored, the
//   altitudes in between (`refineAltitude`, ≤ 3 requests, 20 s apart), so the long climbs and descents are where they
//   are; all of them or none, and tried again later.
// - Limits, stations and the sky are saved in `<support>/active-trip/trip-pack.json` (positions: never logged or
//   exported) so a trip resumed after iOS ended the app (§15 «Trip continuity») needs no network; tiles are
//   already on disk. The file goes when the trip ends or another route starts.
// - A start with no network retries later (`retryAfter`, doubling up to 10 min) while the route is active; the
//   tiles retry skips what is on disk. Logs carry counts and kilometres, never positions or names.

import Foundation
import Observation
import OpenCfMotoCore

@MainActor
@Observable
public final class TripPackModel {
    public enum Status: String, Sendable, Equatable {
        /// No active route.
        case idle
        /// Downloading.
        case preparing
        /// Everything along the route is stored.
        case ready
        /// Done, with gaps (no network for part of it): retried later.
        case partial
    }

    @ObservationIgnored let core: AppCore
    @ObservationIgnored let navigation: NavigationModel
    @ObservationIgnored weak var refuel: RefuelPlanModel?

    // MARK: Observable

    public private(set) var status: Status = .idle
    /// Map tiles on disk, 0…1 (nil: the tile source refuses downloading ahead).
    public private(set) var mapFraction: Double? = 0
    /// The tile source refuses downloading ahead (OpenStreetMap Foundation servers).
    public private(set) var mapRefused = false
    public private(set) var limitsDone = 0
    public private(set) var limitsTotal = 0
    public private(set) var stationsDone = 0
    public private(set) var stationsTotal = 0
    /// Altitude and weather along the route (nil until fetched).
    public private(set) var sky: RouteSky? {
        didSet { if sky != oldValue { onSkyChange?() } }
    }
    /// The sky arrived, was loaded with a saved pack, or went with the trip (the deck reads it again).
    @ObservationIgnored var onSkyChange: (() -> Void)?

    /// Everything that can be stored, 0…1 (the map counts double).
    public var fraction: Double {
        let map = mapRefused ? nil : mapFraction
        var parts = [Double](), weights = [Double]()
        if let map { parts.append(map); weights.append(2) }
        if limitsTotal > 0 { parts.append(Double(limitsDone) / Double(limitsTotal)); weights.append(1) }
        if stationsTotal > 0 { parts.append(Double(stationsDone) / Double(stationsTotal)); weights.append(1) }
        if status != .idle { parts.append(skyComplete ? 1 : 0); weights.append(1) }
        let w = weights.reduce(0, +)
        return w > 0 ? zip(parts, weights).map { $0 * $1 }.reduce(0, +) / w : 0
    }

    // MARK: Seams (tests)

    @ObservationIgnored var tilePolicy: TripPackPolicy = .standard
    /// `tilePolicy` held to the provider's limit (Stadia: `MapTileSource.stadiaPackMaxTiles`) for the running pack.
    @ObservationIgnored private var packPolicy: TripPackPolicy = .standard
    /// The tile provider key in force (`AppCore.tileAPIKey`).
    @ObservationIgnored var tileKey: () -> String = { "" }
    @ObservationIgnored var refuelPolicy: RefuelPolicy = .standard
    @ObservationIgnored var tileTemplate: () -> String
    @ObservationIgnored var speedQuery: @Sendable ([TrackPoint]) async throws -> [SpeedLimitWay]
    @ObservationIgnored var stationQuery: @Sendable ([TrackPoint]) async throws -> [Place]
    @ObservationIgnored var elevationQuery: @Sendable ([RouteSkySample]) async throws -> [RouteSkyElevation]
    @ObservationIgnored var forecastQuery: @Sendable ([RouteSkySample]) async throws -> [RouteSkyPoint]
    @ObservationIgnored var retryAfter: TimeInterval = 60
    /// Before each request of the finer profile: Open-Meteo counts every point, 600 a minute.
    @ObservationIgnored var finePause: TimeInterval = 20
    @ObservationIgnored var store: TripPackStore

    // MARK: Private

    private struct Job {
        var key: String
        var route: Route
        var saved: TripPackFile
        var limitRanges: [ClosedRange<Double>]
        var stationRanges: [ClosedRange<Double>]
        var tilesDone = false
        var tilesComplete = false
        var failures = 0
        var nextTry: TimeInterval = 0
        var fineFailures = 0
        var nextFine: TimeInterval = 0
    }

    @ObservationIgnored private var job: Job?
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var fineTask: Task<Void, Never>?
    @ObservationIgnored private var started = false
    /// The sky Home already fetched for a route the rider was looking at (`seedSky`).
    @ObservationIgnored private var seeded: (key: String, sky: RouteSky)?
    /// A forecast older than this is asked again at the start of the trip.
    @ObservationIgnored var seedMaxAge: TimeInterval = 3600

    init(core: AppCore, navigation: NavigationModel) {
        self.core = core
        self.navigation = navigation
        store = TripPackStore(directory: TripContinuityModel.directory(core.services.files.tripsDirectory))
        let client = OverpassClient(http: core.http)
        speedQuery = { polyline in try await client.maxspeedAlong(polyline: polyline) }
        let skyClient = RouteSkyClient(http: core.http)
        elevationQuery = { samples in try await skyClient.elevation(samples) }
        forecastQuery = { samples in try await skyClient.forecast(samples) }
        stationQuery = { polyline in try await client.fuelAlong(polyline: polyline) }
        let settings = core.settings
        let garage = core.garage
        tileTemplate = { settings.settings(forBike: garage.selected?.id).tileURLTemplate }
        tileKey = { core.tileAPIKey }
    }

    /// The tile source lets the map along a route be stored when the trip starts.
    public var canStoreMap: Bool { !Self.refusesMap(template: tileTemplate(), key: tileKey()) }

    /// OSMF servers and providers whose terms forbid it refuse; so does Stadia without a key (every tile 401).
    private static func refusesMap(template: String, key: String) -> Bool {
        !MapTileSource.allowsCorridorPrefetch(template: template)
            || (MapTileSource.needsAPIKey(template: template) && key.isEmpty)
    }

    /// The altitude and the weather of a route being looked at (HomeModel): if the rider sets off on that route
    /// (`RefuelPlanModel.key`), the pack takes them instead of asking again.
    func seedSky(_ sky: RouteSky, key: String) {
        seeded = (key, sky)
    }

    /// AppModel calls it on every navigation snapshot.
    public func snapshotChanged() {
        let snap = navigation.snapshot
        guard let route = snap.route, route.points.count >= 2 else {
            if job != nil, !snap.mode.isNavigating { end() }
            return
        }
        let key = RefuelPlanModel.key(route)
        if job?.key != key { begin(route, key: key) }
        resumeIfDue()
        refineIfDue()
    }

    /// The trip ended: drop the pack (memory and file).
    private func end() {
        task?.cancel()
        task = nil
        fineTask?.cancel()
        fineTask = nil
        core.services.projection.cancelTilePack()
        core.navigation.speedLimits.clearPacked()
        store.clear()
        job = nil
        status = .idle
        sky = nil
        mapFraction = 0
        mapRefused = false
        limitsDone = 0; limitsTotal = 0; stationsDone = 0; stationsTotal = 0
        Log.i("PACK", "trip pack cleared")
    }

    private func begin(_ route: Route, key: String) {
        task?.cancel()
        task = nil
        fineTask?.cancel()
        fineTask = nil
        core.services.projection.cancelTilePack()
        core.navigation.speedLimits.clearPacked()
        let lengthM = RefuelRoute(route).lengthM
        let limits = SpeedLimitCorridor.stretches(lengthM: lengthM)
        let stations = TripPackPlanner.stationRanges(lengthM: lengthM, policy: refuelPolicy)
        var saved = TripPackFile(key: key)
        if let old = store.load(), old.key == key {
            saved = old // a resumed trip: what was stored is still good
        } else {
            store.clear()
            if let s = seeded, s.key == key,
               core.services.now().timeIntervalSince1970 - s.sky.fetchedAt < seedMaxAge { saved.sky = s.sky }
        }
        seeded = nil
        job = Job(key: key, route: route, saved: saved, limitRanges: limits, stationRanges: stations)
        if !saved.speedCells.isEmpty { core.navigation.speedLimits.pack(saved.speedCells) }
        if !saved.stations.isEmpty { refuel?.seed(route: route, places: saved.stations, searched: saved.stationRanges) }
        sky = saved.sky
        limitsTotal = limits.count
        stationsTotal = stations.count
        limitsDone = limits.filter { r in saved.limitRanges.contains(r) }.count
        stationsDone = stations.filter { r in saved.stationRanges.contains(r) }.count
        let template = tileTemplate()
        mapRefused = Self.refusesMap(template: template, key: tileKey())
        packPolicy = tilePolicy
        if let cap = MapTileSource.packMaxTiles(template: template) { packPolicy.maxTiles = min(packPolicy.maxTiles, cap) }
        mapFraction = mapRefused ? nil : 0
        status = .preparing
        Log.i("PACK", "trip pack for \(RefuelPlanModel.km(lengthM)) km: \(limits.count) limit stretch(es), "
            + "\(stations.count) station stretch(es)\(mapRefused ? ", map refused by the tile source" : "")"
            + (limitsDone + stationsDone > 0 ? ", \(limitsDone + stationsDone) already stored" : "")
            + (saved.sky != nil ? ", sky stored" : ""))
        run()
    }

    private func resumeIfDue() {
        guard task == nil, let j = job, status == .partial, core.services.clock.now() >= j.nextTry else { return }
        status = .preparing
        Log.i("PACK", "trip pack retry \(j.failures)")
        run()
    }

    private func run() {
        guard let j = job else { return }
        let key = j.key
        let route = j.route
        let tiles = mapRefused || j.tilesComplete ? [] : TripPackPlanner.tiles(route: route.points, policy: packPolicy,
                                                                               maxZoom: MapProjection.defaultMaxTileZoom).tiles
        let limitsTodo = j.limitRanges.filter { !j.saved.limitRanges.contains($0) }
        let stationsTodo = j.stationRanges.filter { !j.saved.stationRanges.contains($0) }
        let projection = core.services.projection
        let speedQuery = self.speedQuery, stationQuery = self.stationQuery
        let elevationQuery = self.elevationQuery, forecastQuery = self.forecastQuery
        let skyTodo = !Self.isComplete(j.saved.sky)
        let oldSky = j.saved.sky
        let wallNow = core.services.now
        let refuelPolicy = self.refuelPolicy
        let refuelRoute = RefuelRoute(route)
        let onTiles: @Sendable (TripPackTileProgress) -> Void = { [weak self] p in
            Task { @MainActor in self?.tileProgress(p, key: key) }
        }
        task = Task { [weak self] in
            // Tiles and Overpass run side by side (different servers); Overpass queries one at a time.
            async let tileResult: TripPackTileProgress? = tiles.isEmpty ? nil : projection.packTiles(tiles, progress: onTiles)
            var gaps = 0
            if skyTodo {
                // Altitude and weather first: two small requests the deck shows from the first kilometre.
                var sky = oldSky ?? RouteSky()
                var offline = false
                if !sky.hasElevation {
                    do { sky.elevation = try await elevationQuery(RouteSkyPlanner.elevationSamples(refuelRoute)) } catch {
                        gaps += 1
                        offline = Self.isOffline(error)
                    }
                }
                if !sky.hasWeather, !offline, !Task.isCancelled {
                    do {
                        sky.weather = try await forecastQuery(RouteSkyPlanner.weatherSamples(refuelRoute))
                        sky.fetchedAt = wallNow().timeIntervalSince1970
                    } catch { gaps += 1 }
                }
                if sky.hasElevation || sky.hasWeather { self?.storeSky(sky, key: key) }
            }
            for range in limitsTodo {
                if Task.isCancelled { break }
                let polyline = SpeedLimitCorridor.polyline(route.points, range: range)
                do {
                    let ways = try await speedQuery(polyline)
                    let cells = SpeedLimitCorridor.cells(route: route.points, range: range, ways: ways)
                    self?.storeLimits(cells, range: range, key: key)
                } catch {
                    gaps += 1
                    if Self.isOffline(error) { break }
                }
            }
            for range in stationsTodo {
                if Task.isCancelled { break }
                let polyline = RefuelPlanner.queryPolyline(refuelRoute, range: range, policy: refuelPolicy)
                guard !polyline.isEmpty else { self?.storeStations([], range: range, key: key); continue }
                do {
                    let places = try await stationQuery(polyline)
                    self?.storeStations(places, range: range, key: key)
                } catch {
                    gaps += 1
                    if Self.isOffline(error) { break }
                }
            }
            let t = await tileResult
            guard !Task.isCancelled else { return }
            self?.finish(key: key, tiles: t, overpassGaps: gaps)
        }
    }

    /// The altitudes between the ones already stored, once everything else is.
    private func refineIfDue() {
        guard task == nil, fineTask == nil, let j = job, let sky = j.saved.sky, sky.hasElevation, !sky.isFine,
              core.services.clock.now() >= j.nextFine else { return }
        let key = j.key
        let requests = RouteSkyPlanner.fineElevationSamples(RefuelRoute(j.route), coarse: sky.elevation)
        let query = elevationQuery, pause = finePause
        fineTask = Task { [weak self] in
            var more: [RouteSkyElevation]? = []
            for samples in requests {
                if pause > 0 { try? await Task.sleep(nanoseconds: UInt64(pause * 1_000_000_000)) }
                if Task.isCancelled { return }
                guard let part = try? await query(samples) else { more = nil; break }
                more?.append(contentsOf: part)
            }
            guard !Task.isCancelled else { return }
            self?.refined(more, key: key)
        }
    }

    private func refined(_ more: [RouteSkyElevation]?, key: String) {
        fineTask = nil
        guard var j = job, j.key == key else { return }
        guard let more, var sky = j.saved.sky else {
            j.fineFailures += 1
            j.nextFine = core.services.clock.now() + min(600, retryAfter * pow(2, Double(min(j.fineFailures, 6) - 1)))
            job = j
            return
        }
        sky.refine(with: more)
        storeSky(sky, key: key)
    }

    /// No network: the rest of the queries would fail the same way.
    nonisolated static func isOffline(_ error: Error) -> Bool {
        if let e = error as? HTTPClientError { return e == .noNetwork || e == .timeout }
        return false
    }

    /// Both the profile and the forecast are stored.
    nonisolated static func isComplete(_ sky: RouteSky?) -> Bool {
        guard let sky else { return false }
        return sky.hasElevation && sky.hasWeather
    }

    var skyComplete: Bool { Self.isComplete(sky) }

    private func storeSky(_ value: RouteSky, key: String) {
        guard var j = job, j.key == key else { return }
        j.saved.sky = value
        job = j
        sky = value
        store.save(j.saved)
        Log.i("PACK", "route sky stored: \(value.elevation.count) altitude point(s), \(value.weather.count) forecast point(s)")
    }

    private func tileProgress(_ p: TripPackTileProgress, key: String) {
        guard job?.key == key, !mapRefused else { return }
        mapFraction = p.outcome == .refused ? nil : p.readyFraction
        if p.outcome == .refused { mapRefused = true }
    }

    private func storeLimits(_ cells: [String: SpeedLimit], range: ClosedRange<Double>, key: String) {
        guard var j = job, j.key == key else { return }
        core.navigation.speedLimits.pack(cells)
        j.saved.speedCells.merge(cells) { _, new in new }
        j.saved.limitRanges.append(range)
        job = j
        limitsDone = j.limitRanges.filter { j.saved.limitRanges.contains($0) }.count
        store.save(j.saved)
    }

    private func storeStations(_ places: [Place], range: ClosedRange<Double>, key: String) {
        guard var j = job, j.key == key else { return }
        j.saved.stations += places
        j.saved.stationRanges.append(range)
        job = j
        stationsDone = j.stationRanges.filter { j.saved.stationRanges.contains($0) }.count
        refuel?.seed(route: j.route, places: places, searched: [range])
        store.save(j.saved)
    }

    private func finish(key: String, tiles: TripPackTileProgress?, overpassGaps: Int) {
        task = nil
        guard var j = job, j.key == key else { return }
        if let tiles {
            if tiles.outcome == .refused { mapRefused = true; mapFraction = nil } else { mapFraction = tiles.readyFraction }
            j.tilesComplete = tiles.outcome == .finished && tiles.failed == 0
        } else if !mapRefused {
            mapFraction = 1
            j.tilesComplete = true
        }
        let complete = (mapRefused || j.tilesComplete) && limitsDone == limitsTotal && stationsDone == stationsTotal
            && Self.isComplete(j.saved.sky)
        if complete {
            status = .ready
            j.failures = 0
        } else {
            status = .partial
            j.failures += 1
            j.nextTry = core.services.clock.now() + min(600, retryAfter * pow(2, Double(min(j.failures, 6) - 1)))
        }
        job = j
        let map = mapRefused ? "refused" : "\(Int(((mapFraction ?? 0) * 100).rounded()))%"
        Log.i("PACK", "trip pack \(status.rawValue): map \(map), limits \(limitsDone)/\(limitsTotal), "
            + "stations \(stationsDone)/\(stationsTotal), sky \(Self.isComplete(j.saved.sky) ? "yes" : "no")\(tiles.map { ", tiles \($0.ready)/\($0.total)" } ?? "")")
    }
}

/// What the trip pack keeps between launches (positions: never logged or exported).
struct TripPackFile: Codable, Equatable {
    static let format = "opencfmoto.trippack"
    var format = TripPackFile.format
    var version = 1
    var key: String
    var speedCells: [String: SpeedLimit] = [:]
    var limitRanges: [ClosedRange<Double>] = []
    var stations: [Place] = []
    var stationRanges: [ClosedRange<Double>] = []
    /// Altitude and weather along the route (missing in a file from build 8: fetched again).
    var sky: RouteSky?

    init(key: String) { self.key = key }
}

/// `<support>/active-trip/trip-pack.json`.
struct TripPackStore {
    let url: URL

    init(directory: URL) {
        url = directory.appendingPathComponent("trip-pack.json")
    }

    func load() -> TripPackFile? {
        guard let data = try? Data(contentsOf: url),
              let f = try? JSONDecoder().decode(TripPackFile.self, from: data),
              f.format == TripPackFile.format, f.version == 1 else { return nil }
        return f
    }

    func save(_ f: TripPackFile) {
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(f).write(to: url, options: [.atomic])
        } catch {
            Log.w("PACK", "trip pack not saved: \(type(of: error))")
        }
    }

    func clear() {
        try? FileManager.default.removeItem(at: url)
    }
}
