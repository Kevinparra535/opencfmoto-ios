// SPDX-License-Identifier: AGPL-3.0-or-later
// Home's model (docs/spec/app-features.md §16): which moment it is (HomeMoment), the places worth one tap, the sky
// here and on the way to the picked place, how far the fuel reaches when it is low, and the trip that just ended.
//
// - Position: while Home is on screen and location is already allowed, GPS runs only until one good fix arrives
//   (`locateTimeout` at most) and again when that one is old; it never asks for the permission. `here` moves only
//   when the rider did (`hereStepM`), so Home is not redrawn on every fix.
// - Weather: one Open-Meteo forecast for one point rounded to two decimals (about 1 km), at most every
//   `weatherMaxAge` or `weatherMoveM`, only while Home is on screen.
// - The road to a picked place: the altitude and the forecast the trip pack would ask for at Go, asked now and
//   handed to it (TripPackModel.seedSky), so setting off asks nothing twice.
// - Low fuel: the nearest station, one search, again only after 3 km or 30 min.
// - Logs carry counts and states, never positions, names or weather.

import Foundation
import Observation
import OpenCfMotoCore

@MainActor
@Observable
public final class HomeModel {
    @ObservationIgnored let core: AppCore
    @ObservationIgnored let garage: GarageModel
    @ObservationIgnored let navigation: NavigationModel
    @ObservationIgnored let connection: ConnectionModel
    @ObservationIgnored let ride: RideModel
    @ObservationIgnored let fuel: FuelModel
    @ObservationIgnored let refuel: RefuelPlanModel
    @ObservationIgnored let continuity: TripContinuityModel
    @ObservationIgnored let tripPack: TripPackModel
    @ObservationIgnored let trips: TripsModel
    @ObservationIgnored let eco: EcoModel
    @ObservationIgnored let plans: PlansModel

    // MARK: Observable

    /// Where the rider is, to about `hereStepM`.
    public private(set) var here: GeoPoint?
    /// The sky here (nil: no position, no signal, or too old).
    public private(set) var weather: HomeWeather?
    /// The road to the picked place, read as if setting off now.
    public private(set) var previewInsights: RouteSkyInsights?
    /// The picked place: its altitude and its sky at the hour of arriving.
    public private(set) var previewArrival: HomeArrival?
    public private(set) var isLoadingPreviewSky = false
    public private(set) var previewSkyFailed = false
    /// The nearest fuel station while the range is low.
    public private(set) var station: HomePlace?
    /// The trip that just ended, until the rider closes it or starts something else.
    public private(set) var summary: HomeTripSummary?
    /// Home is on screen (the view says so).
    public private(set) var isVisible = false

    // MARK: Seams (tests)

    @ObservationIgnored var forecastQuery: @Sendable ([RouteSkySample]) async throws -> [RouteSkyPoint]
    @ObservationIgnored var stationQuery: @Sendable () async throws -> [Place]
    @ObservationIgnored var hereStepM: Double = 150
    @ObservationIgnored var locateTimeout: TimeInterval = 20
    @ObservationIgnored var fixMaxAge: TimeInterval = 300
    @ObservationIgnored var weatherMaxAge: TimeInterval = 1800
    @ObservationIgnored var weatherMoveM: Double = 5_000
    @ObservationIgnored var retryAfter: TimeInterval = 120
    @ObservationIgnored var stationMaxAge: TimeInterval = 1800
    @ObservationIgnored var stationMoveM: Double = 3_000
    @ObservationIgnored var tickInterval: TimeInterval = 30
    @ObservationIgnored var previewDebounce: TimeInterval = 0.5
    /// A summary nobody closed goes away by itself.
    @ObservationIgnored var summaryMaxAge: TimeInterval = 3 * 3600

    // MARK: Private

    @ObservationIgnored private var holdsLocation = false
    /// A plan waits for the rider's position with Home behind it (`locate`).
    @ObservationIgnored private var isAskedToLocate = false
    @ObservationIgnored private var locateTask: Task<Void, Never>?
    @ObservationIgnored private var tickTask: Task<Void, Never>?
    @ObservationIgnored private var hereAt: TimeInterval?

    @ObservationIgnored private var forecast: (hours: [RouteSkyHour], point: GeoPoint, at: TimeInterval)?
    @ObservationIgnored private var weatherTask: Task<Void, Never>?
    @ObservationIgnored private var weatherFailedAt: TimeInterval?

    @ObservationIgnored private var stationAt: (point: GeoPoint, at: TimeInterval)?
    @ObservationIgnored private var stationTask: Task<Void, Never>?
    @ObservationIgnored private var stationFailedAt: TimeInterval?

    /// The skies fetched for the preview's routes, by route key.
    @ObservationIgnored private var skies: [String: RouteSky] = [:]
    @ObservationIgnored private var previewKey: String?
    @ObservationIgnored private var previewRoute: RefuelRoute?
    @ObservationIgnored private var previewTask: Task<Void, Never>?
    @ObservationIgnored private var previewFailedAt: TimeInterval?

    private struct Tracking {
        var place: Place
        var startedAt: TimeInterval
        var ridenM: Double
        var pausedSec: TimeInterval = 0
        var pausedAt: TimeInterval?
        var stops = 0
        var highestM: Double?
        var coldestC: Double?
        var last: GeoPoint?
        var track: [GeoPoint] = []
        var recorded = false
    }
    @ObservationIgnored private var tracking: Tracking?

    init(core: AppCore, garage: GarageModel, navigation: NavigationModel, connection: ConnectionModel, ride: RideModel,
         fuel: FuelModel, refuel: RefuelPlanModel, continuity: TripContinuityModel, tripPack: TripPackModel,
         trips: TripsModel, eco: EcoModel, plans: PlansModel) {
        self.core = core
        self.garage = garage
        self.navigation = navigation
        self.connection = connection
        self.ride = ride
        self.fuel = fuel
        self.refuel = refuel
        self.continuity = continuity
        self.tripPack = tripPack
        self.trips = trips
        self.eco = eco
        self.plans = plans
        let sky = RouteSkyClient(http: core.http)
        forecastQuery = { samples in try await sky.forecast(samples) }
        let session = core.navigation
        let chip = PlaceSearch.poiChips.first { $0.query == "amenity=fuel" }
            ?? PlaceSearch.PoiChip(label: "Fuel", query: "amenity=fuel")
        stationQuery = { try await session.searchNearby(chip) }
    }

    private var mono: TimeInterval { core.services.clock.now() }
    private var wall: TimeInterval { core.services.now().timeIntervalSince1970 }

    // MARK: - The moment

    public var moment: HomeMoment {
        var i = HomeMoment.Input()
        let snap = navigation.snapshot
        i.hasBike = !garage.bikes.isEmpty
        i.phase = connection.phase
        i.reachedDash = connection.hasReachedDash
        i.isMirror = connection.mode == .mirror
        i.isNavigating = snap.mode.isNavigating && snap.arrival == nil
        i.hasPreview = snap.preview.map { !$0.pinMode } ?? false
        i.isPaused = continuity.pausedSince != nil
        i.hasSummary = summary != nil
        i.hasToday = plans.today != nil
        return HomeMoment.resolve(i)
    }

    public func step(_ step: HomeLinkStep) -> HomeStepState {
        HomeLinkSteps.state(step, phase: connection.phase, failedPhase: connection.failedPhase,
                            dashFound: connection.diagnostics.dashInfo != nil)
    }

    // MARK: - Places

    /// Up to three: home when away from it, favourites, places gone to lately — filled up with nearby searches.
    public var places: [HomePlace] {
        var out: [HomePlace] = []
        let reach = fuelReach
        func add(_ kind: HomePlace.Kind, _ p: Place) {
            guard out.count < Self.placeCount, !out.contains(where: { $0.place?.isSameLocation(as: p) == true }) else { return }
            let point = GeoPoint(lat: p.lat, lon: p.lon)
            let d = here.map { GeoMath.haversineM($0, point) }
            // Standing there already: not somewhere to go.
            if let d, d < (kind == .home ? 2_000 : 300) { return }
            out.append(HomePlace(kind: kind, place: p, distanceM: d, isReachable: reach?.reaches(point) ?? true))
        }
        let home = navigation.home
        if let home { add(.home, home) }
        // Home is stored among the favourites too: near it, it does not come back as one.
        for p in navigation.favorites where home?.isSameLocation(as: p) != true { add(.favorite, p) }
        for p in navigation.recentDestinations { add(.recent, p) }
        for chip in DeckModel.nearbyChips where out.count < Self.placeCount { out.append(HomePlace(kind: .nearby(chip: chip))) }
        return out
    }

    static let placeCount = 3

    // MARK: - Fuel

    /// The range is low, or already on the reserve, and the estimate can be trusted.
    public var isFuelLow: Bool {
        guard let e = fuel.current?.estimate, e.isTrustworthy else { return false }
        switch e.state {
        case .low, .reserve: return true
        case .ok, .unknown, .checkRefuel: return false
        }
    }

    /// Only while the range is low and there is something left before the reserve.
    public var fuelReach: HomeFuelReach? {
        guard isFuelLow, let here, let km = fuel.current?.estimate.kmToReserve, km >= 5 else { return nil }
        return HomeFuelReach(center: here, radiusM: km * 1000 / HomeFuelReach.roadFactor)
    }

    // MARK: - The road

    /// The ways to the picked place.
    public var routeOptions: [HomeRouteOption] {
        guard let p = navigation.snapshot.preview else { return [] }
        let words = NavStrings(language: core.language, decimalSeparator: core.language.conventionalDecimalSeparator)
        return p.routes.enumerated().map { i, r in
            let kind: HomeRouteOption.Kind
            if p.stop != nil {
                kind = i == 0 ? .asStop : .asDestination
            } else {
                kind = .route(words.routeLabel(r.label.isEmpty ? (i == 0 ? "Fast" : "Alt") : r.label))
            }
            return HomeRouteOption(id: i, kind: kind, durationSec: r.durationSec, distanceM: r.distanceM,
                                   isSelected: i == p.selectedIndex)
        }
    }

    /// «Antes de salir»: at most three lines.
    public var checklist: [HomeNotice] {
        var out = HomeNotice.sky(previewInsights, loading: isLoadingPreviewSky, failed: previewSkyFailed)
        if !refuel.isActiveRoute, let f = HomeNotice.fuel(refuel.plan, searching: refuel.isSearching) {
            // Having to refuel comes before anything the sky has to say.
            if case .fuelOK = f { out.append(f) } else { out.insert(f, at: 0) }
        }
        return out
    }

    /// The same for the trip on its way (riding, at a stop).
    public var ahead: [HomeNotice] {
        var out = HomeNotice.sky(eco.insights, loading: false, failed: false)
        if refuel.isActiveRoute, let f = HomeNotice.fuel(refuel.plan, searching: refuel.isSearching) { out.append(f) }
        return out
    }

    /// While riding: the one thing that asks for something, if any.
    public var nextAhead: HomeNotice? {
        let list = ahead
        return list.first { if case .fuelStop = $0 { return true }; return false }
            ?? list.first { if case .rain = $0 { return true }; return false }
            ?? list.first { if case .cold = $0 { return true }; return false }
    }

    /// The route's vertices under rain, for the map.
    public var previewRainVertices: ClosedRange<Int>? {
        guard let rain = previewInsights?.rain, let r = previewRoute else { return nil }
        return EcoModel.vertices(r, from: rain.startM, to: rain.endM)
    }

    // MARK: - Actions

    /// «Conectar y salir»: the trip starts, and the dash with it.
    public func connectAndGo() {
        navigation.go()
        if !connection.isSessionActive { connection.connect() }
    }

    /// «Reintentar ahora», in the session's own mode.
    public func retry() {
        connection.dismissIssue()
        if connection.mode == .mirror { connection.startMirror() } else { connection.connect() }
    }

    /// «Retomar ruta»: go on now; without a session, reach for the dash too.
    public func resumeTrip() {
        continuity.resumeNow()
        if !connection.isSessionActive { connection.connect() }
    }

    /// A place tapped on Home: its road, for the rider to look at.
    public func pick(_ place: Place) {
        closeSummary()
        navigation.previewStop(place)
    }

    /// Closes the finished trip (and the dash's card about it).
    public func closeSummary() {
        if summary != nil { summary = nil }
        guard navigation.snapshot.arrival != nil else { return }
        navigation.dismissArrival(announce: false)
        if navigation.snapshot.mode.isNavigating { navigation.endNavigation() }
    }

    // MARK: - On screen

    /// Home is the screen the rider sees (nothing pushed or covering it, the app in front).
    public func setVisible(_ on: Bool) {
        guard on != isVisible else { return }
        isVisible = on
        if on {
            tick()
            let interval = tickInterval
            tickTask = Task { [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: UInt64(interval * 1_000_000_000))
                    guard !Task.isCancelled, let self else { return }
                    self.tick()
                }
            }
        } else {
            tickTask?.cancel()
            tickTask = nil
            if !isAskedToLocate { releaseLocation() }
        }
    }

    /// Everything that gets old, looked at again.
    private func tick() {
        if let s = summary, wall - s.arrivedAt.timeIntervalSince1970 > summaryMaxAge { summary = nil }
        locateIfNeeded()
        readWeather()
        refreshWeather()
        refreshStation()
        previewChanged()
        readPreview()
        plans.tick()
    }

    // MARK: - Inputs (AppModel)

    /// Every GPS fix (RideModel).
    func ingest(_ fix: LocationFix) {
        let good = (fix.accuracyM ?? 0) <= 100
        if good {
            let p = fix.point
            hereAt = mono
            if here.map({ GeoMath.haversineM($0, p) >= hereStepM }) ?? true { here = p }
            releaseLocation()
            track(fix)
        }
        guard isVisible, good else { return }
        refreshWeather()
        refreshStation()
    }

    /// Every navigation snapshot.
    func snapshotChanged() {
        trackTrip()
        previewChanged()
    }

    /// The fuel estimate changed.
    func fuelChanged() {
        if !isFuelLow, station != nil { station = nil; stationAt = nil }
        if isVisible { refreshStation() }
    }

    // MARK: - Position

    /// A plan opened needs to know where the rider is («Donde estoy»), Home on screen or not. The rider asked for it,
    /// so this may ask for the permission.
    func locate() {
        guard here == nil, !holdsLocation else { return }
        isAskedToLocate = true
        if core.services.location.permission == .notDetermined { core.services.location.requestPermission() }
        locateIfNeeded()
    }

    /// The permission arrived while a plan was waiting for it.
    func locationPermissionChanged() { if isAskedToLocate { locateIfNeeded() } }

    private func locateIfNeeded() {
        guard isVisible || isAskedToLocate, !holdsLocation, core.services.location.permission.isAuthorized else { return }
        if let at = hereAt, mono - at < fixMaxAge { return }
        holdsLocation = true
        ride.startLocationPreview()
        let timeout = locateTimeout
        locateTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(timeout * 1_000_000_000))
            guard !Task.isCancelled else { return }
            self?.releaseLocation()
        }
    }

    private func releaseLocation() {
        isAskedToLocate = false
        guard holdsLocation else { return }
        holdsLocation = false
        locateTask?.cancel()
        locateTask = nil
        ride.stopLocationPreview()
    }

    // MARK: - Weather here

    private func readWeather() {
        let next = forecast.flatMap { HomeWeather.read($0.hours, now: wall) }
        if next != weather { weather = next }
    }

    private func refreshWeather() {
        guard isVisible, weatherTask == nil, let here else { return }
        if let f = forecast, mono - f.at < weatherMaxAge, GeoMath.haversineM(f.point, here) < weatherMoveM { return }
        if let failed = weatherFailedAt, mono - failed < retryAfter { return }
        // About 1 km: enough for the sky, not where the rider lives.
        let point = GeoPoint(lat: (here.lat * 100).rounded() / 100, lon: (here.lon * 100).rounded() / 100)
        let query = forecastQuery
        weatherTask = Task { [weak self] in
            let hours = try? await query([RouteSkySample(alongM: 0, lat: point.lat, lon: point.lon)]).first?.hours
            guard let self else { return }
            self.weatherTask = nil
            if let hours, !hours.isEmpty {
                self.forecast = (hours, point, self.mono)
                self.weatherFailedAt = nil
                Log.i("HOME", "forecast for here: \(hours.count) hour(s)")
            } else {
                self.weatherFailedAt = self.mono
                Log.i("HOME", "no forecast for here (retry in \(Int(self.retryAfter)) s)")
            }
            self.readWeather()
        }
    }

    // MARK: - The nearest station

    private func refreshStation() {
        guard isVisible, isFuelLow, stationTask == nil, let here else { return }
        if let s = stationAt, mono - s.at < stationMaxAge, GeoMath.haversineM(s.point, here) < stationMoveM { return }
        if let failed = stationFailedAt, mono - failed < retryAfter { return }
        let query = stationQuery
        stationTask = Task { [weak self] in
            let found = try? await query()
            guard let self else { return }
            self.stationTask = nil
            guard let found else {
                self.stationFailedAt = self.mono
                Log.i("HOME", "station search failed (retry in \(Int(self.retryAfter)) s)")
                return
            }
            self.stationFailedAt = nil
            self.stationAt = (here, self.mono)
            Log.i("HOME", "stations around: \(found.count)")
            let nearest = found.map { ($0, GeoMath.haversineM(here, GeoPoint(lat: $0.lat, lon: $0.lon))) }.min { $0.1 < $1.1 }
            guard self.isFuelLow else { return }
            self.station = nearest.map { HomePlace(kind: .nearby(chip: 0), place: $0.0, distanceM: $0.1) }
        }
    }

    // MARK: - The road to the picked place

    private func previewChanged() {
        let route = navigation.snapshot.preview?.selectedRoute
        guard let route, route.points.count >= 2, !route.isStraightLine else {
            if previewKey != nil { endPreview() }
            if navigation.snapshot.preview == nil, !skies.isEmpty { skies = [:] }
            return
        }
        let key = RefuelPlanModel.key(route)
        if key != previewKey {
            endPreview()
            previewKey = key
            previewRoute = RefuelRoute(route)
            previewFailedAt = nil
        }
        if skies[key] != nil {
            readPreview()
        } else if isVisible, previewTask == nil {
            if let failed = previewFailedAt, mono - failed < retryAfter { return }
            fetchPreview(key: key, route: previewRoute ?? RefuelRoute(route))
        }
    }

    private func endPreview() {
        previewTask?.cancel()
        previewTask = nil
        previewKey = nil
        previewRoute = nil
        if previewInsights != nil { previewInsights = nil }
        if previewArrival != nil { previewArrival = nil }
        if isLoadingPreviewSky { isLoadingPreviewSky = false }
        if previewSkyFailed { previewSkyFailed = false }
    }

    private func fetchPreview(key: String, route: RefuelRoute) {
        isLoadingPreviewSky = true
        if previewSkyFailed { previewSkyFailed = false }
        let elevationQuery = tripPack.elevationQuery, forecastQuery = tripPack.forecastQuery
        let wallNow = core.services.now
        let debounce = previewDebounce
        previewTask = Task { [weak self] in
            // The rider may be going through the options: ask only for the one they stay on.
            if debounce > 0 { try? await Task.sleep(nanoseconds: UInt64(debounce * 1_000_000_000)) }
            guard !Task.isCancelled else { return }
            async let elevation = try? elevationQuery(RouteSkyPlanner.elevationSamples(route))
            async let weather = try? forecastQuery(RouteSkyPlanner.weatherSamples(route))
            let sky = RouteSky(elevation: await elevation ?? [], weather: await weather ?? [],
                               fetchedAt: wallNow().timeIntervalSince1970)
            guard !Task.isCancelled, let self, self.previewKey == key else { return }
            self.previewTask = nil
            self.isLoadingPreviewSky = false
            if sky.hasElevation || sky.hasWeather {
                self.skies[key] = sky
                self.tripPack.seedSky(sky, key: key)
            }
            self.previewSkyFailed = !sky.hasWeather
            self.previewFailedAt = sky.hasWeather ? nil : self.mono
            Log.i("HOME", "sky of the picked road: \(sky.elevation.count) altitude point(s), \(sky.weather.count) forecast point(s)")
            self.readPreview()
        }
    }

    private func readPreview() {
        guard let key = previewKey, let sky = skies[key], let r = previewRoute,
              let route = navigation.snapshot.preview?.selectedRoute else { return }
        let next = RouteSkyReader.read(sky, lengthM: r.lengthM, durationSec: route.durationSec, doneM: 0, now: wall,
                                       remainSec: nil, gpsAltitudeM: nil)
        if next != previewInsights { previewInsights = next }
        let there = HomeArrival.read(sky, at: wall + route.durationSec)
        if there != previewArrival { previewArrival = there }
    }

    // MARK: - The trip, for its summary

    private func trackTrip() {
        let snap = navigation.snapshot
        guard case let .navTo(place) = snap.mode else {
            finishTrip(arrived: snap.arrival != nil)
            return
        }
        if snap.arrival != nil {
            finishTrip(arrived: true)
            return
        }
        if summary != nil { summary = nil } // off again
        if tracking == nil || tracking?.place.isSameLocation(as: place) == false {
            var t = Tracking(place: place, startedAt: mono, ridenM: 0)
            // A trip resumed half way: what was already ridden counts.
            if let done = snap.progress?.doneM, done > 1_000 { t.ridenM = done }
            tracking = t
        }
        let paused = continuity.pausedSince != nil
        if paused, tracking?.pausedAt == nil {
            tracking?.pausedAt = mono
            tracking?.stops += 1
        } else if !paused, let at = tracking?.pausedAt {
            tracking?.pausedAt = nil
            let sec = mono - at
            tracking?.pausedSec += sec
        }
        if let t = eco.insights?.tempNowC {
            let coldest = tracking?.coldestC ?? t
            tracking?.coldestC = min(coldest, t)
        }
        if trips.isRecording { tracking?.recorded = true }
    }

    private func track(_ fix: LocationFix) {
        guard var t = tracking else { return }
        if let a = fix.altitudeM ?? eco.insights?.altitudeM { t.highestM = max(t.highestM ?? a, a) }
        let p = fix.point
        if let last = t.last {
            let d = GeoMath.haversineM(last, p)
            // Standing still, GPS wanders: only a step counts.
            if d >= 15 {
                t.ridenM += d
                t.last = p
                if t.track.last.map({ GeoMath.haversineM($0, p) >= 80 }) ?? true { t.track.append(p) }
            }
        } else {
            t.last = p
            t.track = [p]
        }
        if t.track.count > 1_200 { t.track = t.track.enumerated().filter { $0.offset % 2 == 0 }.map(\.element) }
        tracking = t
    }

    /// The launch screen `-uiScreen homearrived`: the summary of a made-up trip along `track`.
    public func showSummaryForScreenshot(_ place: Place, distanceM: Double, movingSec: TimeInterval, track: [GeoPoint]) {
        tracking = nil
        summary = HomeTripSummary(place: place, arrivedAt: core.services.now(), distanceM: distanceM, movingSec: movingSec,
                                  stops: 1, highestM: 3_120, coldestC: 7, isRecorded: true, track: track)
    }

    private func finishTrip(arrived: Bool) {
        guard let t = tracking else { return }
        tracking = nil
        guard arrived else { return }
        let paused = t.pausedSec + (t.pausedAt.map { mono - $0 } ?? 0)
        summary = HomeTripSummary(place: t.place, arrivedAt: core.services.now(), distanceM: t.ridenM,
                                  movingSec: max(0, mono - t.startedAt - paused), stops: t.stops, highestM: t.highestM,
                                  coldestC: t.coldestC, isRecorded: t.recorded, track: t.track)
        Log.i("HOME", "trip summary ready (\(t.stops) stop(s))")
    }
}
