// SPDX-License-Identifier: AGPL-3.0-or-later
// The deck ⇄ dash ecosystem, the model side (docs/spec/deck.md §«Ecosistema»). The phone on the handlebar and the
// bike's screen behave as one: what the rider does on the deck shows on the dash at once (the thread's spark, the
// song card), and both read the same road ahead — the altitude and the weather stored with the trip pack at the
// start of the trip (RouteSky), read again as the rider moves, with no request on the way.
//
// Everything here is cheap and local: the reading runs on each navigation snapshot and every 30 s (the hours move
// on), from the stored sky only. Lyrics come from the song itself (the Music app) and only while the bike stands
// still. Logs carry no positions, places, songs or weather.

import Foundation
import Observation
import OpenCfMotoCore

/// What the deck's pause screen shows before the rider sets off again.
public struct DeckPauseInfo: Sendable, Equatable {
    /// Wall clock of the stop.
    public var since: Date
    /// Distance left (router metres).
    public var remainingM: Double?
    /// Rain the rider meets ahead.
    public var rain: RouteSkyRain?
    /// Noticeably colder ahead.
    public var cold: RouteSkySpot?
    /// The refuel pick ahead (metres from here) and whether a refuel is needed on this route.
    public var refuelInM: Double?
    public var refuelNeeded: Bool
    /// Map, limits, stations and sky are stored: the rest of the trip needs no signal.
    public var offlineReady: Bool

    public init(since: Date, remainingM: Double?, rain: RouteSkyRain?, cold: RouteSkySpot?, refuelInM: Double?,
                refuelNeeded: Bool, offlineReady: Bool) {
        self.since = since; self.remainingM = remainingM; self.rain = rain; self.cold = cold; self.refuelInM = refuelInM
        self.refuelNeeded = refuelNeeded; self.offlineReady = offlineReady
    }
}

/// The part of the map the dash shows, for the deck's context map.
public struct DeckDashViewport: Sendable, Equatable {
    public var center: GeoPoint
    /// Ground metres across the dash's width / height.
    public var widthM: Double
    public var heightM: Double
    /// The map's rotation (0 = north up).
    public var bearingDeg: Double

    public init(center: GeoPoint, widthM: Double, heightM: Double, bearingDeg: Double) {
        self.center = center; self.widthM = widthM; self.heightM = heightM; self.bearingDeg = bearingDeg
    }

    /// Ground metres per screen pixel at `zoom` for 256-px tiles drawn `tileSize` px wide.
    public static func metresPerPixel(latitude: Double, zoom: Double, tileSize: Double) -> Double {
        let lat = max(-85, min(85, latitude)) * .pi / 180
        return 156_543.033_92 * cos(lat) / pow(2, zoom) * 256 / max(tileSize, 1)
    }
}

@MainActor
@Observable
public final class EcoModel {
    @ObservationIgnored let core: AppCore
    @ObservationIgnored let ride: RideModel
    @ObservationIgnored let navigation: NavigationModel
    @ObservationIgnored let tripPack: TripPackModel
    @ObservationIgnored let music: MusicModel
    @ObservationIgnored let continuity: TripContinuityModel
    @ObservationIgnored let refuel: RefuelPlanModel
    /// The curves, climbs and descents of the route, and the alert on the dash.
    public let roadAhead: RoadAheadModel
    /// The refuel flow (its stage drives the dash's fuel chip / card / toast and the deck's Gasolina view).
    @ObservationIgnored var refuelFlow: RefuelFlowModel?

    // MARK: Observable

    /// The road ahead (nil: no route, or nothing stored for it).
    public private(set) var insights: RouteSkyInsights?
    /// The profile is on the dash (asked from the deck).
    public private(set) var showsProfileOnDash = false
    /// Counts the deck's commands: the thread sparks on each.
    public private(set) var pulse = 0
    /// The bike stands still (under 2 km/h for 3 s): the deck may show the lyrics.
    public private(set) var isStopped = true
    /// The current song's lyrics (nil: none, or not loaded yet). Loaded at a stop and kept for that song while
    /// riding: the deck shows them only while `isStopped`.
    public private(set) var lyrics: Lyrics?

    // MARK: Seams (tests)

    /// Rain further than this is not on the dash yet (the deck still shows it).
    @ObservationIgnored var rainDashRangeM: Double = 30_000
    /// The song card follows a deck skip when the song changes within this time.
    @ObservationIgnored var songCardWindow: TimeInterval = 6
    @ObservationIgnored var rereadInterval: TimeInterval = 30

    // MARK: Private

    @ObservationIgnored private var pulseAt: TimeInterval?
    @ObservationIgnored private var songCardAt: TimeInterval?
    @ObservationIgnored private var songSkipAt: TimeInterval?
    @ObservationIgnored private var lastTrackID: String?
    /// The wet stretch being told and since when its card shows (nil: it waits for its turn, RoadAlertPicker).
    @ObservationIgnored private var rainCard: (key: Int, since: TimeInterval?)?
    @ObservationIgnored private var routeCache: (key: String, route: RefuelRoute)?
    @ObservationIgnored private var stop = StopDetector(stopped: true)
    @ObservationIgnored private var lyricsTrackID: String?
    @ObservationIgnored private var lyricsTask: Task<Void, Never>?
    @ObservationIgnored private var lastReadAt: TimeInterval?
    @ObservationIgnored private var lastEco: DashEco?
    /// «Giro cerca»: the turn last seen ahead (index, metres) and when the rider took one.
    @ObservationIgnored private var lastTurn: (index: Int, m: Double)?
    /// When the rider last took a turn (the model's clock): the dash's card and the deck's edge sweep once.
    public private(set) var turnPassedAt: TimeInterval?
    /// «Canción nueva»: the cover's colour (0xRRGGBB) for the song now, measured by the app from the image.
    public private(set) var coverTint: UInt32?
    @ObservationIgnored private var coverTintTrackID: String?

    init(core: AppCore, ride: RideModel, navigation: NavigationModel, tripPack: TripPackModel, music: MusicModel,
         continuity: TripContinuityModel, refuel: RefuelPlanModel) {
        self.core = core
        self.ride = ride
        self.navigation = navigation
        self.tripPack = tripPack
        self.music = music
        self.continuity = continuity
        self.refuel = refuel
        roadAhead = RoadAheadModel(core: core)
    }

    private var mono: TimeInterval { core.services.clock.now() }

    // MARK: Inputs

    /// Every navigation snapshot (AppModel), and the deck's tick.
    func snapshotChanged() {
        read()
    }

    /// The deck's UI loop (about twice a second while the deck is up): the stop detector, the lyrics, the hours.
    public func tick() {
        let now = mono
        let kmh = ride.lastFix?.speedMps.map { $0 * 3.6 }
        if stop.update(speedKmh: kmh, now: now) { isStopped = stop.isStopped }
        if let last = lastReadAt, now - last >= rereadInterval { read() }
        loadLyricsIfNeeded()
    }

    /// A deck command reached the dash: the thread sparks.
    func noteDeckCommand(skipsSong: Bool = false) {
        let now = mono
        pulse &+= 1
        pulseAt = now
        if skipsSong {
            songSkipAt = now
            lastTrackID = music.snapshot.track?.id
        }
        ride.setNeedsModelUpdate()
    }

    /// «Perfil» on the deck: the altitude and temperature view on the dash, or back to the map.
    public func toggleProfileOnDash() {
        guard canShowProfile else {
            if showsProfileOnDash { showsProfileOnDash = false; ride.setNeedsModelUpdate() }
            return
        }
        showsProfileOnDash.toggle()
        Log.i("DECK", "dash profile \(showsProfileOnDash ? "on" : "off")")
        noteDeckCommand()
    }

    /// A profile needs a route and at least two altitudes along it.
    public var canShowProfile: Bool {
        navigation.snapshot.mode.isNavigating && (insights?.profile.count ?? 0) >= 2
    }

    // MARK: The road ahead

    private func read() {
        lastReadAt = mono
        let snap = navigation.snapshot
        guard snap.mode.isNavigating, let route = snap.route, route.points.count >= 2 else {
            if insights != nil { insights = nil }
            if showsProfileOnDash { showsProfileOnDash = false }
            routeCache = nil
            updateRainCard(nil)
            roadAhead.clear()
            ride.setNeedsModelUpdate()
            return
        }
        let r = refuelRoute(route)
        let done = r.routeMetres(fromPolylineM: snap.progress?.doneM ?? 0)
        let sky = tripPack.sky.flatMap { $0.hasElevation || $0.hasWeather ? $0 : nil }
        if let sky {
            let wall = core.services.now()
            var stays = snap.trip.ahead.compactMap { s -> RouteSkyStay? in
                guard let along = s.alongM, let min = s.stayMin, min > 0 else { return nil }
                return RouteSkyStay(alongM: r.routeMetres(fromPolylineM: along), sec: Double(min) * 60)
            }
            if let left = snap.trip.stay?.leftSec(now: wall), left > 0 { stays.insert(RouteSkyStay(alongM: done, sec: left), at: 0) }
            let next = RouteSkyReader.read(sky, lengthM: r.lengthM, durationSec: route.durationSec, doneM: done,
                                           now: wall.timeIntervalSince1970, remainSec: snap.progress?.etaSec.map(Double.init),
                                           gpsAltitudeM: ride.lastFix?.altitudeM, stays: stays)
            if next != insights { insights = next }
        } else if insights != nil {
            insights = nil
        }
        if (insights?.profile.count ?? 0) < 2, showsProfileOnDash { showsProfileOnDash = false }
        updateRainCard(insights?.rain.flatMap { $0.inM <= rainDashRangeM ? $0 : nil })
        if !r.isStraightLine {
            roadAhead.follow(route, as: r, key: RefuelPlanModel.key(route), elevation: sky?.elevation ?? [],
                             stopsAlongM: snap.trip.ahead.compactMap { $0.alongM.map(r.routeMetres(fromPolylineM:)) })
            let fuelCard = refuelFlow?.dashCue(now: mono, turnInM: snap.progress?.upcomingTurn?.distanceFromRiderM).map { $0.look != .chip } ?? false
            roadAhead.update(snap, doneM: done, speedMps: max(0, ride.lastFix?.speedMps ?? 0), fuelCard: fuelCard,
                             rainWaiting: rainCard.map { $0.since == nil } ?? false, sky: sky, insights: insights)
            if let since = roadAhead.rainSince, let card = rainCard, card.since == nil {
                rainCard = (card.key, since)
                Log.i("DECK", "rain ahead on the dash")
            }
        } else {
            // A straight line has no road to read: the rain needs no turn.
            roadAhead.clear()
            if let card = rainCard, card.since == nil { rainCard = (card.key, mono) }
        }
        ride.setNeedsModelUpdate()
    }

    func refuelRoute(_ route: Route) -> RefuelRoute {
        let key = RefuelPlanModel.key(route)
        if let c = routeCache, c.key == key { return c.route }
        let r = RefuelRoute(route)
        routeCache = (key, r)
        return r
    }

    /// A new wet stretch (a different start, to the kilometre) asks for its card again; the same one keeps its time.
    private func updateRainCard(_ rain: RouteSkyRain?) {
        guard let rain else {
            if rainCard != nil { rainCard = nil }
            return
        }
        // The stretch's start along the route; raining here is one stretch however far the rider goes in it.
        let key = rain.inM <= 0 ? -1 : Int(rain.startM / 1000)
        if rainCard?.key != key {
            rainCard = (key, nil)
        }
    }

    // MARK: The dash

    // MARK: The turn ahead, the pause, the cover

    /// «Giro cerca»: metres to the next turn when within 300 m, on the route and guided (nil otherwise).
    public var turnNearM: Double? {
        let snap = navigation.snapshot
        guard snap.mode.isNavigating, !snap.guidancePaused, snap.preview == nil, let p = snap.progress,
              p.offTrackM <= RouteFollower.offRouteGuideM, let turn = p.upcomingTurn,
              turn.distanceFromRiderM <= DashEco.turnNearM else { return nil }
        return max(0, turn.distanceFromRiderM)
    }

    /// The beat of the deck's edge now (0…1), in step with the dash's turn card; nil: no turn near.
    public func turnBeat() -> Double? {
        guard let m = turnNearM else { return nil }
        return DashEco.turnBeat(inM: m, at: (mono * DashEcoDraw.loopFPS).rounded(.down) / DashEcoDraw.loopFPS)
    }

    /// The sweep after a turn (0…1 over `DashEco.turnSweepDuration`); nil when there is none.
    public func turnSweep() -> Double? {
        guard let at = turnPassedAt else { return nil }
        let t = (mono - at) / DashEco.turnSweepDuration
        return t >= 0 && t < 1 ? t : nil
    }

    /// The app measured the cover's colour (0xRRGGBB) for a song; only the song playing keeps it.
    public func setCoverTint(_ rgb: UInt32?, trackID: String) {
        guard music.snapshot.track?.id == trackID else { return }
        coverTintTrackID = trackID
        if coverTint != rgb { coverTint = rgb }
        ride.setNeedsModelUpdate()
    }

    /// What the ecosystem adds to the dash now (RideModel.buildModel). nil keeps the dash exactly as without it.
    func dashEco() -> DashEco? {
        let now = mono
        // The song card: a song change soon after a deck skip.
        let track = music.snapshot.track?.id
        if track != lastTrackID {
            if let at = songSkipAt, now - at <= songCardWindow, track != nil { songCardAt = now; songSkipAt = nil }
            lastTrackID = track
        }
        let snap = navigation.snapshot
        var eco = DashEco(deckLinked: ride.isDeckActive)
        if let at = pulseAt, now - at < DashEco.pulseDuration + 1 { eco.pulseAt = at }
        if let at = songCardAt, now - at < DashEco.songCardDuration + 1 { eco.songCardAt = at }
        if let card = rainCard, let rain = insights?.rain, let route = snap.route {
            let r = refuelRoute(route)
            let cold = insights?.coldAhead.flatMap { $0.alongM >= rain.endM - 1 ? $0.tempC : nil }
            eco.rain = DashEco.Rain(inM: rain.inM, start: Date(timeIntervalSince1970: rain.startTime),
                                    durationMin: max(1, Int((rain.durationSec / 60).rounded())), intensity: rain.intensity,
                                    coldAfterC: cold, routePoints: Self.vertices(r, from: rain.startM, to: rain.endM),
                                    cardSince: card.since)
        }
        eco.road = roadAhead.dashCard(now: now)
        if showsProfileOnDash, let profile = chartProfile { eco.profile = profile }
        // The refuel flow: chip, card or toast at the right lane (RefuelFlowText.dashCue).
        eco.fuel = refuelFlow?.dashCue(now: now, turnInM: snap.progress?.upcomingTurn?.distanceFromRiderM)
        // «Giro cerca»: the card beats from 300 m; taking the turn (the next one is another, this one was close)
        // sweeps it once.
        let near = turnNearM
        let upcoming = snap.progress?.upcomingTurn
        if let last = lastTurn, last.m <= 80, upcoming?.index != last.index { turnPassedAt = now }
        lastTurn = upcoming.map { ($0.index, $0.distanceFromRiderM) }
        if eco.deckLinked { eco.turnInM = near }
        if let at = turnPassedAt, now - at < DashEco.turnSweepDuration + 1 { eco.turnPassedAt = at }
        // «Apagas y enciendes»: the route ahead draws itself again when the trip resumes.
        if let at = continuity.resumedAt, now - at < DashEco.redrawDuration + 1, snap.mode.isNavigating { eco.resumedAt = at }
        // «Canción nueva»: the song card takes the cover's colour.
        if let id = track, id == coverTintTrackID { eco.songTint = coverTint }
        let empty = !eco.deckLinked && eco.pulseAt == nil && eco.songCardAt == nil && eco.rain == nil && eco.profile == nil
            && eco.turnPassedAt == nil && eco.resumedAt == nil && eco.fuel == nil && eco.road == nil
        lastEco = empty ? nil : eco
        return lastEco
    }

    /// Everything the route profile chart shows (RouteProfileChart): the deck's «Ruta» view and the dash's profile
    /// draw the same chart from it. nil: no route, or under two altitudes along it.
    public var chartProfile: DashEco.Profile? {
        guard let i = insights else { return nil }
        let now = core.services.now()
        let snap = navigation.snapshot
        let hours = snap.schedule(now: now)
        let scale = snap.route.map { refuelRoute($0).scale } ?? 1
        let stops = snap.trip.ahead.enumerated().compactMap { k, s -> DashEco.StopMark? in
            guard let along = s.alongM, i.routeLengthM > 0 else { return nil }
            return DashEco.StopMark(number: snap.trip.done.count + k + 1, fraction: max(0, min(1, along * scale / i.routeLengthM)),
                                    time: hours.flatMap { $0.stops.indices.contains(k) ? $0.stops[k].arriveAt : nil })
        }
        let road = roadAhead.road
        let bends = road.curves.indices.compactMap { k -> ClosedRange<Double>? in
            let c = road.curves[k]
            guard i.routeLengthM > 0, c.endM > i.doneM, c.endM <= i.routeLengthM * 1.001, road.standsOut(k) else { return nil }
            return max(c.startM, i.doneM) / i.routeLengthM ... c.endM / i.routeLengthM
        }
        return Self.profile(i, now: now, arrival: navigation.snapshot.tripSecLeft(now: now).map { now.addingTimeInterval(Double($0)) },
                            fuelM: refuel.plan.need?.pick?.station.alongM, stops: stops, curves: bends)
    }

    /// The chart of a road's sky. `now` is when the rider is at `doneM`; `arrival` nil: at the pace of `i`.
    nonisolated static func profile(_ i: RouteSkyInsights, now: Date, arrival: Date?, fuelM: Double?,
                                    stops: [DashEco.StopMark] = [], curves: [ClosedRange<Double>] = []) -> DashEco.Profile? {
        guard i.profile.count >= 2, i.routeLengthM > 0 else { return nil }
        let length = i.routeLengthM
        func f(_ m: Double) -> Double { max(0, min(1, m / length)) }
        func date(_ t: TimeInterval) -> Date { Date(timeIntervalSince1970: t) }
        let points = i.profile.map {
            DashEco.ProfilePoint(fraction: f($0.alongM), elevationM: $0.elevationM, tempC: $0.tempC, wet: $0.wet)
        }
        func mark(_ s: RouteSkySpot) -> DashEco.Mark {
            DashEco.Mark(fraction: f(s.alongM), tempC: s.tempC, elevationM: s.elevationM, time: date(s.time))
        }
        let cold = i.coldAhead
        return DashEco.Profile(
            altitudeM: i.altitudeM, tempNowC: i.tempNowC, coldC: cold?.tempC,
            coldInMin: cold.map { max(0, Int((($0.time - now.timeIntervalSince1970) / 60).rounded())) },
            points: points, doneFraction: f(i.doneM),
            rain: i.rain.map { f($0.startM) ... max(f($0.startM), f($0.endM)) }, rainStart: i.rain.map { date($0.startTime) },
            cold: i.coldest.map(mark), warm: i.warmest.map(mark),
            fuel: fuelM.map { DashEco.Mark(fraction: f($0), time: date(i.time(atAlongM: $0))) },
            now: now, arrival: arrival ?? date(i.time(atAlongM: length)), codeNow: i.codeNow, rainingNow: i.rainingNow,
            climbsToM: i.climbsTo?.elevationM, stops: stops, curves: curves)
    }

    /// Route vertices between two router metres (one vertex of margin each side).
    nonisolated static func vertices(_ r: RefuelRoute, from a: Double, to b: Double) -> ClosedRange<Int>? {
        guard r.alongM.count >= 2, b > a else { return nil }
        let first = max(0, (r.alongM.firstIndex { $0 >= a } ?? r.alongM.count - 1) - 1)
        let last = min(r.alongM.count - 1, (r.alongM.lastIndex { $0 <= b } ?? 0) + 1)
        return last > first ? first ... last : nil
    }

    /// The route vertices under the rain ahead, for the deck's map (nil: no rain on the route).
    public var rainVertices: ClosedRange<Int>? {
        guard let rain = insights?.rain, let route = routeCache?.route else { return nil }
        return Self.vertices(route, from: rain.startM, to: rain.endM)
    }

    /// The dash's map frame, for the deck's context map (nil: no camera yet).
    public var dashViewport: DeckDashViewport? {
        _ = ride.revision
        let cam = ride.dashUIState.camera
        guard let center = cam.center else { return nil }
        let canvas = ride.canvasSize
        let tile = 256 * DashDensity.scale(canvasWidth: canvas.width, overrideDpi: nil)
        let mpp = DeckDashViewport.metresPerPixel(latitude: center.lat, zoom: cam.zoom, tileSize: tile)
        return DeckDashViewport(center: center, widthM: mpp * canvas.width, heightM: mpp * canvas.height,
                                bearingDeg: cam.bearingDeg)
    }

    // MARK: The pause

    /// The pause screen's checklist (nil: not paused).
    public var pauseInfo: DeckPauseInfo? {
        guard let since = continuity.pausedSince, navigation.snapshot.mode.isNavigating else { return nil }
        let snap = navigation.snapshot
        let need = refuel.plan.need
        let refuelIn = need?.pick.map { max(0, $0.station.alongM - need!.progressM) }
        return DeckPauseInfo(since: since, remainingM: snap.progress?.remainM ?? insights.map { $0.routeLengthM - $0.doneM },
                             rain: insights?.rain, cold: insights?.coldAhead, refuelInM: refuelIn,
                             refuelNeeded: need != nil, offlineReady: tripPack.status == .ready)
    }

    // MARK: Lyrics

    /// Seconds into the current song now: the last sample run forward while it plays (nil without a song).
    public func songPosition() -> TimeInterval? {
        let s = music.snapshot
        guard s.track != nil else { return nil }
        guard s.state == .playing else { return s.position }
        return s.position + max(0, mono - s.sampledAt) * (s.rate > 0 ? s.rate : 1)
    }

    /// The line of the lyrics being sung now (nil: plain lyrics, none, or before the first line).
    public func currentLyricsLine() -> Int? {
        guard let lyrics, let position = songPosition() else { return nil }
        return lyrics.currentIndex(at: position)
    }

    private func loadLyricsIfNeeded() {
        let track = music.snapshot.track?.id
        guard isStopped, let track else {
            if track != lyricsTrackID { lyrics = nil; lyricsTrackID = nil; lyricsTask?.cancel(); lyricsTask = nil }
            return
        }
        guard track != lyricsTrackID else { return }
        lyricsTrackID = track
        lyrics = nil
        lyricsTask?.cancel()
        lyricsTask = Task { [weak self] in
            guard let self else { return }
            let found = await self.music.lyrics(trackID: track)
            guard !Task.isCancelled, self.lyricsTrackID == track else { return }
            self.lyrics = found
            Log.d("DECK", "lyrics \(found == nil ? "none" : found!.isSynced ? "synced" : "plain")")
        }
    }
}
