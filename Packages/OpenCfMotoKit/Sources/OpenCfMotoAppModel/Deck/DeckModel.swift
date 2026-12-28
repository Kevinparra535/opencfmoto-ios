// SPDX-License-Identifier: AGPL-3.0-or-later
// The landscape companion deck (docs/spec/deck.md) — the model side. The deck is a full-screen landscape
// cover (like «Modo bolsillo», never both; RideModel.isDeckActive) with big buttons for a phone mounted on
// the bike. A selector on top picks what the DASH shows — «Mapa» (the map following the rider), «Ruta» (the
// whole route, held) or «Música» (the dash's Music sheet) — and the six buttons under it change with that
// view. While the dash waits for an answer the deck answers it with big buttons too: a route preview
// («Ir» / «Otra ruta» / «Cancelar»), the confirm card («Seguir con la ruta» / «Terminar») and the arrival
// card («Listo» / «Estacionar aquí»).
//
// Every button goes through what the dash itself does: `RideModel.performDashIntent` (the dash shows its
// own feedback toast and, for an end or a route change, its own confirm card) or NavigationModel (a
// favourite opens a preview on the dash, never a route by itself). One tap = one outcome; nothing opens a
// keyboard, a list or a sheet, so every button may be used while riding.
//
// The selector shows what the dash really shows: the rider's pick, reconciled with the dash's state — the
// Music sheet closing by itself (10 s idle while moving) or a recenter from the handlebar puts «Mapa» back.
//
// The ecosystem (EcoModel): every deck command sparks the thread on the dash; «Gasolina» reads the range and the
// refuel pick; «Perfil» (in «Ruta») puts the altitude and the temperature ahead on the dash; and while the bike is
// off at a stop the deck turns into the pause screen — what waits ahead, and «Retomar ruta».

import Foundation
import Observation
import OpenCfMotoCore

/// What the deck's selector asks the dash to show.
public enum DeckView: String, Sendable, CaseIterable {
    /// The map following the rider (sheets closed, recentered).
    case map
    /// While navigating: the whole remaining route, north up, held (`DashIntent.routeOverview`). Without a
    /// route: the saved destinations (home and favourites) — the dash keeps the map.
    case route
    /// The dash's Music sheet (transport buttons on the deck).
    case music
    /// The range and the refuel pick on the deck; the dash keeps the map.
    case fuel
}

/// One deck button's outcome.
public enum DeckAction: Hashable, Sendable {
    case zoomOut, zoomIn
    /// Heading up ⇄ north up.
    case compass
    /// Voice guidance on ⇄ muted.
    case voice
    /// Preview the way home on the dash.
    case home
    /// Record the ride ⇄ stop recording.
    case record
    case recalc
    /// End the route: the dash's confirm card asks first.
    case endRoute
    /// Preview favourite `index` (NavigationModel.favorites) on the dash.
    case favorite(Int)
    case musicPrevious, musicPlayPause, musicNext
    /// Route preview: Go / the next candidate route / Cancel.
    case go, otherRoute, cancelPreview
    /// Confirm card: its action (end the route / change it) / keep the route.
    case confirmYes, confirmNo
    /// Arrival card: done / park here.
    case arrivalDone, arrivalPark
    /// The altitude and temperature profile on the dash ⇄ the map.
    case dashProfile
    /// The pause screen: go on with the route now.
    case resumeTrip
    /// «Lugares»: open the saved places / close them / back from a nearby search to the saved places.
    case places, closePlaces, placesBack
    /// Preview recent place `index` (DeckPlaces.recents) on the dash.
    case recent(Int)
    /// Search around the rider for POI chip `index` (DeckPlaces.nearbyChips), shown in «Lugares».
    case nearby(Int)
    /// Preview search result `index` (NavigationModel.results) on the dash.
    case result(Int)
    /// A place picked while navigating: add it as a stop / make it the destination (the dash's change card asks).
    case addStop, changeDestination
    /// Show the trip with the place as a stop (0) or as the destination (1) on the dash.
    case stopOption(Int)
    /// «Lugares»: drop stop `index` of the trip (DeckPlaces.Trip.stops); the route is asked again through the others.
    case removeStop(Int)
    /// «Tus paradas»: open / close it; the stops ahead in the best order; skip the next one.
    case stops, closeStops, bestOrder, skipNextStop
    /// «En la parada»: ten minutes more / go on now.
    case stayMore, leaveStop
    /// A stop ridden past: go back to it / go on.
    case returnToStop, forgetStop
    /// The refuel flow (§15.10.1): «Ir a cargar» to the offer / to option `index` of «Ver opciones»; «Ahora no»;
    /// «Quitar parada»; «Ver opciones» / back; «Tanqueé» (a full tank) / «Parcial» (the ¼ ½ ¾ picker) and a level
    /// from it; «Todavía no»; «Tengo gasolina» (the level picker); «No tanqueé»; «Reintentar».
    case refuelGo, refuelOption(Int), refuelNotNow, refuelRemoveStop, refuelOptions, refuelBack
    case refuelFull, refuelPartial, refuelLevel(TankLevel), refuelNotYet, refuelHaveFuel, refuelDidNot, refuelRetry
}

/// Buttons drawn as one control (a shared frame, a title, a divider).
public enum DeckTileGroup: String, Sendable, Equatable {
    case zoom
}

/// How a deck button looks.
public enum DeckTileStyle: Sendable, Equatable {
    case normal
    /// The main answer (Go, Done, keep the route).
    case primary
    /// Ends something (End route, Change route).
    case caution
}

/// One deck button.
public struct DeckTile: Identifiable, Sendable, Equatable {
    public var id: DeckAction { action }
    public let action: DeckAction
    /// On / off for a toggle (voice on, heading up, recording, playing); nil for a plain action.
    public var isOn: Bool?
    public var isEnabled: Bool
    public var style: DeckTileStyle
    /// Width in half columns (1…6) of the 3 × 2 grid: two per column, so a button can take half a row
    /// (Previous / Next under a full-width Play).
    public var halfColumns: Int
    /// Grid columns it spans (1…3, rounded up) and rows (1…2).
    public var columns: Int { (halfColumns + 1) / 2 }
    public var rows: Int
    /// A verbatim title (a favourite's name); nil = the UI's label for the action.
    public var title: String?
    /// Adjacent buttons of the same group share one frame (Zoom − | +).
    public var group: DeckTileGroup?

    /// `halfColumns`, when given, wins over `columns`.
    public init(_ action: DeckAction, isOn: Bool? = nil, isEnabled: Bool = true, style: DeckTileStyle = .normal,
                columns: Int = 1, halfColumns: Int? = nil, rows: Int = 1, title: String? = nil,
                group: DeckTileGroup? = nil) {
        self.action = action
        self.isOn = isOn
        self.isEnabled = isEnabled
        self.style = style
        self.halfColumns = halfColumns ?? columns * 2
        self.rows = rows
        self.title = title
        self.group = group
    }
}

/// Where the deck's buttons go: a 3 × 2 grid of 6 half columns × 2 rows, each button taking its half columns × rows,
/// placed in reading order in the first free spot; a button that no longer fits is left out (never overlaps).
public enum DeckGridLayout {
    public static let columns = 3
    public static let halfColumns = 6
    public static let rows = 2

    public struct Slot: Equatable, Sendable {
        public let tile: DeckTile
        /// The first half column (0…5) and row (0…1).
        public let halfColumn: Int
        public let row: Int
    }

    public static func place(_ tiles: [DeckTile]) -> [Slot] {
        var used = Array(repeating: Array(repeating: false, count: halfColumns), count: rows)
        var slots: [Slot] = []
        for tile in tiles {
            let w = min(max(tile.halfColumns, 1), halfColumns), h = min(max(tile.rows, 1), rows)
            search: for r in 0 ... (rows - h) {
                for c in 0 ... (halfColumns - w) {
                    let free = (r ..< r + h).allSatisfy { rr in (c ..< c + w).allSatisfy { !used[rr][$0] } }
                    guard free else { continue }
                    for rr in r ..< r + h { for cc in c ..< c + w { used[rr][cc] = true } }
                    slots.append(Slot(tile: tile, halfColumn: c, row: r))
                    break search
                }
            }
        }
        return slots
    }
}

/// What the deck shows under its top row.
public enum DeckPage: Sendable, Equatable {
    /// The selector with `view` active, and that view's buttons.
    case main(view: DeckView, tiles: [DeckTile])
    /// A route preview waits on the dash: the place and its route summary, Go / Other route / Cancel.
    case preview(place: String, meta: String, tiles: [DeckTile])
    /// The dash's confirm card is open.
    case confirm(DashConfirmKind, tiles: [DeckTile])
    /// The arrival card is on the dash.
    case arrival(title: String, tiles: [DeckTile])
    /// The bike is off at a stop on the way: what waits ahead, «Retomar ruta» / «Terminar».
    case paused(DeckPauseInfo, tiles: [DeckTile])
    /// «Lugares»: the route in short (Recalculate / End) and where to go — home, favourites, nearby, recent.
    case places(DeckPlaces, tiles: [DeckTile])
    /// A place picked while navigating: on the way, as a stop, or instead of the destination.
    case stopChoice(DeckStopChoice, tiles: [DeckTile])
    /// «Tus paradas»: the ones done, where the rider is, the ones ahead.
    case stops(DeckTripStops, tiles: [DeckTile])
    /// «En la parada»: the time left and what comes next.
    case atStop(DeckStay, tiles: [DeckTile])
    /// A stop was ridden past: go back?
    case missedStop(DeckMissedStop, tiles: [DeckTile])
    /// The refuel flow takes the deck: «¿Tanqueaste?» at the pump or after leaving it, the ¼ ½ ¾ picker, the
    /// stations to choose from, the refuel confirmation.
    case refuel(DeckRefuel, tiles: [DeckTile])

    public var tiles: [DeckTile] {
        switch self {
        case let .main(_, tiles), let .preview(_, _, tiles), let .confirm(_, tiles), let .arrival(_, tiles),
             let .paused(_, tiles), let .places(_, tiles), let .stopChoice(_, tiles), let .refuel(_, tiles),
             let .stops(_, tiles), let .atStop(_, tiles), let .missedStop(_, tiles): return tiles
        }
    }
}

/// What the refuel flow's deck page shows.
public enum DeckRefuel: Sendable, Equatable {
    /// 08: stopped at the station — «¿Tanqueaste?».
    case ask(place: String)
    /// S: left the station without answering — asked once.
    case askAfter(place: String)
    /// P: how full the tank is now — after a partial refuel, or «Tengo gasolina» (a reading, not a refuel).
    case picker(PickerKind)
    /// L: the stations to choose from, best first.
    case options([RefuelTarget])
    /// 09: logged; the range back (km to the reserve, when known).
    case done(full: Bool, kmToReserve: Double?)

    public enum PickerKind: Sendable, Equatable { case partial, level }
}

/// A place picked while navigating, before anything changes: the trip through it (a stop) or to it (the new
/// destination). The dash previews the option selected.
public struct DeckStopChoice: Sendable, Equatable {
    public let place: String
    /// The destination kept with a stop, dropped without.
    public let destination: String
    /// The road from the rider to the place (nil until routed).
    public let toPlaceM: Double?
    public let toPlaceSec: Double?
    /// Arrival at the destination through the stop, and the time the stop adds to the trip now.
    public let viaArrival: String?
    public let viaExtraSec: Double?
    /// Arrival at the place made the destination.
    public let directArrival: String?
    /// 0: as a stop, 1: as the destination — the one the dash shows.
    public let selected: Int
    public let loading: Bool
}

/// What «Lugares» lists. Every row is one tap: a place opens its route preview on the dash (Go / Other route /
/// Cancel answer it on the deck); nothing here changes the route by itself.
public struct DeckPlaces: Sendable, Equatable {
    public struct Row: Sendable, Equatable, Identifiable {
        public enum Kind: Sendable, Equatable { case home, favorite, recent, result }
        public var id: DeckAction { action }
        public let action: DeckAction
        public let kind: Kind
        public let place: Place
        /// Straight-line distance from the rider (nil: no position yet).
        public let distanceM: Double?
    }

    /// The route now (nil: not navigating).
    public struct Trip: Sendable, Equatable {
        public let destination: String
        public let remainingM: Double?
        /// Seconds to the end, the time at the stops counted.
        public let etaSec: Int?
        /// The stops on the way, in riding order (the next one first).
        public var stops: [Place] = []
    }

    public enum List: Sendable, Equatable {
        /// Home, favourites, the nearby chips and the recent places.
        case saved
        /// The results of a nearby search (`chip` = PlaceSearch.poiChips index).
        case nearby(chip: Int, searching: Bool)
    }

    public let trip: Trip?
    public let list: List
    /// Home and the favourites (saved list) or the search results (nearby list).
    public let rows: [Row]
    public let recents: [Row]
    /// The nearby chips offered: PlaceSearch.poiChips indices (Fuel, Food, Cafe).
    public let nearbyChips: [Int]
}

@MainActor
@Observable
public final class DeckModel {
    @ObservationIgnored let ride: RideModel
    @ObservationIgnored let navigation: NavigationModel
    @ObservationIgnored let music: MusicModel
    @ObservationIgnored let settings: SettingsModel
    @ObservationIgnored let trips: TripsModel
    @ObservationIgnored let continuity: TripContinuityModel
    /// The ecosystem: the road ahead, the thread, lyrics, the dash's frame.
    public let eco: EcoModel

    /// Favourites offered in «Ruta» without a route (home takes the first button).
    public static let destinationSlots = 5
    /// «Lugares»: favourites, recent places and search results listed.
    public static let placesFavorites = 6
    public static let placesRecents = 3
    public static let placesResults = 6
    /// The nearby chips in «Lugares»: Fuel, Food, Cafe (PlaceSearch.poiChips indices).
    public static let nearbyChips = [0, 2, 1]
    /// «10 min más».
    public static let stayStepMin = 10

    /// «Lugares» is open (and which list it shows).
    public private(set) var placesOpen = false
    public private(set) var placesList: DeckPlaces.List = .saved

    /// «Tus paradas» is open.
    public var stopsOpen: Bool { stopsOpenFor != nil && stopsOpenFor == navigation.snapshot.destination }
    /// The trip it was opened for: another one does not find it open.
    private var stopsOpenFor: Place?
    /// What «Mejor orden» found.
    public internal(set) var stopOrder: DeckTripStops.Order = .idle
    @ObservationIgnored var orderTask: Task<Void, Never>?
    /// Travel times between points for «Mejor orden» (AppModel wires it; nil: straight lines).
    @ObservationIgnored var tableQuery: (@Sendable ([GeoPoint]) async throws -> TravelMatrix)?
    /// The stay the rider left for another tab: «Ruta» brings it back.
    private var hiddenStay: Int64?

    /// The view the rider last picked with the selector.
    public private(set) var chosen: DeckView = .map
    /// The refuel flow's picker / list opened on the deck (nil: none).
    public private(set) var refuelOverlay: RefuelOverlay?
    public enum RefuelOverlay: Sendable, Equatable { case partial, level, options }

    init(ride: RideModel, navigation: NavigationModel, music: MusicModel, settings: SettingsModel, trips: TripsModel,
         continuity: TripContinuityModel, eco: EcoModel) {
        self.ride = ride
        self.navigation = navigation
        self.music = music
        self.settings = settings
        self.trips = trips
        self.continuity = continuity
        self.eco = eco
    }

    // MARK: State

    /// The view the selector shows as active: the rider's pick, as far as the dash still shows it.
    public var view: DeckView {
        _ = ride.revision // the dash UI state is read below; the revision makes the deck follow it
        let dash = ride.dashUIState
        if dash.sheet == .music { return .music }
        switch chosen {
        case .map:
            return .map
        case .music:
            // The dash closed its Music sheet (idle while moving, BACK): the map is back. Without music on the
            // dash there is no sheet to show — the transport buttons stay.
            return music.isShownOnDash ? .map : .music
        case .route:
            // Navigating, «Ruta» is the held overview: a recenter (handlebar, Recalc, a Go) ends it — unless the
            // profile is what the dash shows.
            if navigation.snapshot.mode.isNavigating, dash.camera.follow, !eco.showsProfileOnDash { return .map }
            return .route
        case .fuel:
            return .fuel
        }
    }

    /// What the deck shows now.
    public var page: DeckPage {
        _ = ride.revision
        let snap = navigation.snapshot
        let dash = ride.dashUIState
        if dash.sheet == .confirm, let kind = dash.confirmKind {
            return .confirm(kind, tiles: [
                DeckTile(.confirmNo, style: .primary, columns: 2, rows: 2),
                DeckTile(.confirmYes, style: .caution, rows: 2),
            ])
        }
        if let preview = snap.preview, let choice = preview.stop {
            let routed = !preview.loading && preview.routes.count == 2
            let info = DeckStopChoice(place: preview.place.name, destination: choice.destination.name,
                                      toPlaceM: choice.toPlaceM, toPlaceSec: choice.toPlaceSec,
                                      viaArrival: choice.viaArrival, viaExtraSec: choice.viaExtraSec,
                                      directArrival: choice.directArrival, selected: preview.selectedIndex,
                                      loading: preview.loading)
            return .stopChoice(info, tiles: [
                DeckTile(.addStop, isEnabled: routed, style: .primary, columns: 2, rows: 2),
                DeckTile(.changeDestination, isEnabled: routed),
                DeckTile(.cancelPreview),
                DeckTile(.stopOption(0), isEnabled: routed),
                DeckTile(.stopOption(1), isEnabled: routed),
            ])
        }
        if let preview = snap.preview {
            return .preview(place: preview.place.name, meta: preview.meta, tiles: [
                DeckTile(.go, isEnabled: !preview.loading && !preview.routes.isEmpty, style: .primary, columns: 2, rows: 2),
                DeckTile(.cancelPreview),
                DeckTile(.otherRoute, isEnabled: preview.routes.count > 1),
            ])
        }
        if let arrival = snap.arrival {
            return .arrival(title: arrival.title, tiles: [
                DeckTile(.arrivalDone, style: .primary, columns: 2, rows: 2),
                DeckTile(.arrivalPark, rows: 2),
            ])
        }
        // At a stop of the trip «En la parada» says it better than the pause does.
        if let pause = eco.pauseInfo, snap.trip.stay == nil {
            return .paused(pause, tiles: [
                DeckTile(.resumeTrip, style: .primary, columns: 2, rows: 2),
                DeckTile(.endRoute, style: .caution, rows: 2),
            ])
        }
        if let refuel = refuelPage() { return refuel }
        if placesOpen {
            let places = self.places(snap)
            var tiles = [DeckTile(.closePlaces)]
            if let trip = places.trip {
                tiles += [DeckTile(.recalc), DeckTile(.endRoute, style: .caution)]
                tiles += trip.stops.indices.map { DeckTile(.removeStop($0), title: trip.stops[$0].name) }
            }
            if case .nearby = places.list { tiles.append(DeckTile(.placesBack)) }
            tiles += (places.rows + places.recents).map { DeckTile($0.action, title: $0.place.name) }
            tiles += places.nearbyChips.indices.map { DeckTile(.nearby($0)) }
            return .places(places, tiles: tiles)
        }
        if stopsOpen, snap.mode.isNavigating, !snap.trip.isEmpty {
            let stops = tripStops(snap)
            return .stops(stops, tiles: [
                DeckTile(.places), DeckTile(.bestOrder, isEnabled: stops.canReorder && stops.order != .checking),
                DeckTile(.skipNextStop, isEnabled: !snap.trip.ahead.isEmpty), DeckTile(.endRoute, style: .caution), DeckTile(.closeStops),
            ])
        }
        if let stay = stayInfo(snap), hiddenStay != stay.stay.sinceMs {
            return .atStop(stay, tiles: [DeckTile(.stayMore), DeckTile(.leaveStop, style: .primary, columns: 2), DeckTile(.stops)])
        }
        let view = self.view
        if view == .map || view == .route, let missed = missedStop(snap) {
            return .missedStop(missed, tiles: [
                DeckTile(.returnToStop, style: .primary, columns: 2, rows: 2), DeckTile(.forgetStop, rows: 2),
            ])
        }
        return .main(view: view, tiles: tiles(for: view, navigating: snap.mode.isNavigating, headingUp: dash.camera.headingUp))
    }

    private func tiles(for view: DeckView, navigating: Bool, headingUp: Bool) -> [DeckTile] {
        let voiceOn = settings.current.map.voiceOn
        switch view {
        case .map:
            // Zoom − | + as one control, heading, then voice, recording and «Lugares» (home, favourites, nearby,
            // recent — and, navigating, Recalculate / End).
            return [
                DeckTile(.zoomOut, group: .zoom), DeckTile(.zoomIn, group: .zoom), DeckTile(.compass, isOn: headingUp),
                DeckTile(.voice, isOn: voiceOn), DeckTile(.record, isOn: trips.isRecording), DeckTile(.places),
            ]
        case .route:
            let favorites = navigation.favorites
            if navigating {
                // The profile takes the whole deck (`panelOnly`): its header carries these two.
                let both = [DeckTile(.dashProfile, isOn: eco.showsProfileOnDash, isEnabled: eco.canShowProfile), DeckTile(.places)]
                return navigation.snapshot.trip.isEmpty ? both : both + [DeckTile(.stops)]
            }
            var tiles = [DeckTile(.home, isEnabled: navigation.home != nil)]
            for i in favorites.indices.prefix(Self.destinationSlots) { tiles.append(DeckTile(.favorite(i), title: favorites[i].name)) }
            return tiles
        case .music:
            // Play / Pause across the top, the biggest target; Previous and Next under it, half a row each.
            let usable = music.isEnabled && music.authorization == .authorized
            let playing = music.snapshot.state == .playing
            return [
                DeckTile(.musicPlayPause, isOn: playing, isEnabled: usable, columns: 3),
                DeckTile(.musicPrevious, isEnabled: usable, halfColumns: 3),
                DeckTile(.musicNext, isEnabled: usable, halfColumns: 3),
            ]
        case .fuel:
            return refuelTiles()
        }
    }

    // MARK: Refuel flow

    /// The refuel flow's takeover, if any: the picker or the list the rider opened, the question at the pump or
    /// after leaving it, the confirmation.
    private func refuelPage() -> DeckPage? {
        guard let flow = eco.refuelFlow else { return nil }
        let stage = flow.stage
        switch refuelOverlay {
        case .partial:
            return .refuel(.picker(.partial), tiles: [
                DeckTile(.refuelLevel(.quarter)), DeckTile(.refuelLevel(.half)), DeckTile(.refuelLevel(.threeQuarters)),
                DeckTile(.refuelFull, style: .primary, columns: 2), DeckTile(.refuelBack),
            ])
        case .level:
            return .refuel(.picker(.level), tiles: [
                DeckTile(.refuelLevel(.quarter)), DeckTile(.refuelLevel(.half)), DeckTile(.refuelLevel(.threeQuarters)),
                DeckTile(.refuelLevel(.reserve), columns: 2), DeckTile(.refuelBack),
            ])
        case .options:
            let list = flow.options
            var tiles = list.prefix(3).enumerated().map { i, t in
                DeckTile(.refuelOption(i), style: i == 0 ? .primary : .normal, title: t.place.name)
            }
            tiles.append(DeckTile(.refuelBack, columns: 3))
            return .refuel(.options(Array(list.prefix(3))), tiles: tiles)
        case nil:
            break
        }
        switch stage {
        case let .atStation(p):
            return .refuel(.ask(place: p.name), tiles: [
                DeckTile(.refuelFull, style: .primary, columns: 3),
                DeckTile(.refuelPartial, halfColumns: 3), DeckTile(.refuelNotYet, halfColumns: 3),
            ])
        case let .askAfter(p, _):
            return .refuel(.askAfter(place: p.name), tiles: [
                DeckTile(.refuelFull, style: .primary, columns: 3),
                DeckTile(.refuelPartial, halfColumns: 3), DeckTile(.refuelDidNot, halfColumns: 3),
            ])
        case let .refueled(full, km):
            return .refuel(.done(full: full, kmToReserve: km), tiles: [])
        default:
            return nil
        }
    }

    /// The Gasolina view's buttons for the flow's stage: the answer it waits for first and biggest.
    private func refuelTiles() -> [DeckTile] {
        guard let flow = eco.refuelFlow else { return [] }
        let stage = flow.stage
        let hasOptions = !flow.options.isEmpty
        let refueled = DeckTile(.refuelFull, halfColumns: 1)
        let options = DeckTile(.refuelOptions, isEnabled: hasOptions, halfColumns: 1)
        switch stage {
        case .suggested, .near, .next, .noStation(.some), .freeRide:
            let canGo = stage.offer != nil
            return [DeckTile(.refuelGo, isEnabled: canGo, style: .primary, columns: 2, rows: 2),
                    DeckTile(.refuelNotNow, isEnabled: stage.canDecline), options, refueled]
        case .lastChance:
            return [DeckTile(.refuelGo, style: .primary, columns: 2, rows: 2),
                    DeckTile(.refuelHaveFuel), options, refueled]
        case .stop:
            return [DeckTile(.refuelFull, style: .primary, columns: 2, rows: 2),
                    DeckTile(.refuelRemoveStop, style: .caution), DeckTile(.refuelOptions, isEnabled: hasOptions)]
        case .arriving:
            return [DeckTile(.refuelFull, style: .primary, columns: 2, rows: 2),
                    DeckTile(.refuelPartial), DeckTile(.refuelRemoveStop, style: .caution)]
        case .planned:
            return [DeckTile(.refuelGo), DeckTile(.refuelOptions, isEnabled: hasOptions), DeckTile(.refuelFull),
                    DeckTile(.refuelHaveFuel)]
        case .offline:
            return [DeckTile(.refuelRetry, style: .primary, columns: 2), DeckTile(.refuelFull), DeckTile(.refuelHaveFuel)]
        case .idle, .calm, .searching, .noStation(.none), .atStation, .askAfter, .refueled:
            return [DeckTile(.refuelFull), DeckTile(.refuelHaveFuel)]
        }
    }

    private func refuelPerform(_ action: DeckAction) {
        guard let flow = eco.refuelFlow else { return }
        switch action {
        case .refuelGo:
            refuelOverlay = nil
            flow.send(.go)
        case let .refuelOption(i):
            refuelOverlay = nil
            flow.send(.goOption(i))
        case .refuelNotNow: flow.send(.notNow)
        case .refuelRemoveStop: flow.send(.removeStop)
        case .refuelOptions: refuelOverlay = .options
        case .refuelBack: refuelOverlay = nil
        case .refuelFull:
            refuelOverlay = nil
            flow.send(.refueled(nil))
        case .refuelPartial: refuelOverlay = .partial
        case .refuelHaveFuel: refuelOverlay = .level
        case let .refuelLevel(level):
            let overlay = refuelOverlay
            refuelOverlay = nil
            flow.send(overlay == .level ? .haveFuel(level) : .refueled(level))
        case .refuelNotYet: flow.send(.notYet)
        case .refuelDidNot: flow.send(.didNotRefuel)
        case .refuelRetry: flow.send(.retry)
        default: break
        }
    }

    /// «Ruta» while navigating: the panel takes the whole deck and draws its own buttons (the profile on the
    /// dash, «Lugares» or «Paradas»); `page.tiles` still lists them, so `perform` takes them.
    public var panelOnly: Bool {
        if case .main(.route, _) = page, navigation.snapshot.mode.isNavigating { return true }
        return false
    }

    /// What «Lugares» shows now.
    func places(_ snap: NavSnapshot) -> DeckPlaces {
        let here = ride.lastFix.map { GeoPoint(lat: $0.lat, lon: $0.lon) } ?? snap.puck
        func row(_ action: DeckAction, _ kind: DeckPlaces.Row.Kind, _ place: Place) -> DeckPlaces.Row {
            DeckPlaces.Row(action: action, kind: kind, place: place,
                           distanceM: here.map { GeoMath.haversineM($0, place.point) })
        }
        let trip = snap.mode.isNavigating
            ? DeckPlaces.Trip(destination: snap.destination?.name ?? "", remainingM: snap.progress?.remainM,
                              etaSec: snap.tripSecLeft(now: eco.core.services.now()),
                              stops: snap.stops)
            : nil
        let favorites = navigation.favorites
        var rows: [DeckPlaces.Row] = []
        var recents: [DeckPlaces.Row] = []
        switch placesList {
        case .saved:
            if let home = navigation.home { rows.append(row(.home, .home, home)) }
            for i in favorites.indices.prefix(Self.placesFavorites) { rows.append(row(.favorite(i), .favorite, favorites[i])) }
            for (i, p) in recentPlaces().prefix(Self.placesRecents).enumerated() { recents.append(row(.recent(i), .recent, p)) }
        case .nearby:
            for (i, p) in navigation.results.prefix(Self.placesResults).enumerated() { rows.append(row(.result(i), .result, p)) }
        }
        var list = placesList
        if case let .nearby(chip, _) = list { list = .nearby(chip: chip, searching: navigation.isSearching) }
        return DeckPlaces(trip: trip, list: list, rows: rows, recents: recents, nearbyChips: Self.nearbyChips)
    }

    func recentPlaces() -> [Place] { navigation.recentDestinations }

    private func closePlacesState() {
        placesOpen = false
        if case .nearby = placesList { navigation.clearSearch() }
        placesList = .saved
    }

    private func closeStops() {
        stopsOpenFor = nil
        forgetStopOrder()
    }

    // MARK: Actions

    /// The refuel flow wants the rider's eyes (a station within 5 km, the last one, none on the route, low range in
    /// a free ride — once per station): the deck turns to Gasolina, unless the rider is busy in Places.
    func revealFuel() {
        guard !placesOpen, chosen != .fuel else { return }
        chosen = .fuel
        Log.i("DECK", "view fuel (refuel flow)")
    }

    /// The selector: show `view` on the dash.
    public func select(_ view: DeckView) {
        chosen = view
        if view == .fuel { eco.refuelFlow?.clearBadge() }
        if placesOpen { closePlacesState() }
        closeStops()
        hiddenStay = view == .route ? nil : navigation.snapshot.trip.stay?.sinceMs
        let sheetOpen = ride.dashUIState.sheet != .none
        switch view {
        case .map:
            if sheetOpen { ride.performDashIntent(.closeSheets) }
            ride.performDashIntent(.recenter)
        case .route:
            if sheetOpen { ride.performDashIntent(.closeSheets) }
            if navigation.snapshot.mode.isNavigating { ride.performDashIntent(.routeOverview) }
        case .music:
            if music.isShownOnDash { ride.performDashIntent(.openMusic) }
        case .fuel:
            break // the dash keeps what it shows
        }
        if view != .route, eco.showsProfileOnDash { eco.toggleProfileOnDash() }
        eco.noteDeckCommand()
        Log.i("DECK", "view \(view.rawValue)")
    }

    /// A deck button.
    public func perform(_ action: DeckAction) {
        guard page.tiles.contains(where: { $0.action == action && $0.isEnabled }) else {
            Log.d("DECK", "\(Self.logName(action)) ignored: not on the deck now")
            return
        }
        Log.i("DECK", Self.logName(action))
        if action != .dashProfile { // the profile sparks the thread itself
            eco.noteDeckCommand(skipsSong: action == .musicNext || action == .musicPrevious)
        }
        switch action {
        case .zoomOut: ride.performDashIntent(.zoomOut)
        case .zoomIn: ride.performDashIntent(.zoomIn)
        case .compass: ride.performDashIntent(.toggleCompass)
        case .voice: ride.performDashIntent(.toggleVoice)
        case .home:
            closePlacesState()
            ride.performDashIntent(.goHome)
        case .record: ride.performDashIntent(.toggleRecording)
        case .endRoute:
            closePlacesState()
            ride.performDashIntent(.endNavigation)
        case .recalc:
            closePlacesState()
            ride.performDashIntent(.recalc)
        case let .favorite(i):
            guard navigation.favorites.indices.contains(i) else { return }
            let place = navigation.favorites[i]
            closePlacesState()
            navigation.previewStop(place) // navigating elsewhere: as a stop or the new destination
        case .places:
            closeStops()
            placesOpen = true
            placesList = .saved
        case .closePlaces:
            closePlacesState()
        case .placesBack:
            navigation.clearSearch()
            placesList = .saved
        case let .recent(i):
            let fresh = recentPlaces()
            guard fresh.indices.contains(i) else { return }
            let place = fresh[i]
            closePlacesState()
            navigation.previewStop(place) // navigating elsewhere: as a stop or the new destination
        case let .nearby(i):
            guard Self.nearbyChips.indices.contains(i) else { return }
            let chip = Self.nearbyChips[i]
            guard PlaceSearch.poiChips.indices.contains(chip) else { return }
            placesList = .nearby(chip: chip, searching: true)
            navigation.searchNearby(PlaceSearch.poiChips[chip])
        case let .result(i):
            guard navigation.results.indices.contains(i) else { return }
            let place = navigation.results[i]
            closePlacesState()
            navigation.previewStop(place) // navigating elsewhere: as a stop or the new destination
        case .musicPrevious: ride.performDashIntent(.musicPrevious)
        case .musicPlayPause: ride.performDashIntent(.musicPlayPause)
        case .musicNext: ride.performDashIntent(.musicNext)
        case .go: ride.performDashIntent(.go)
        case .otherRoute:
            guard let preview = navigation.snapshot.preview, preview.routes.count > 1 else { return }
            ride.performDashIntent(.selectRoute((preview.selectedIndex + 1) % preview.routes.count))
        case .cancelPreview: ride.performDashIntent(.cancelPreview)
        case .addStop:
            // The dash shows the trip through the stop, and its Go takes it: the destination stays, so no card.
            ride.performDashIntent(.selectRoute(0))
            ride.performDashIntent(.go)
        case .changeDestination:
            // The dash shows the trip to the place; dropping the destination asks there first, like any change.
            ride.performDashIntent(.selectRoute(1))
            ride.performDashIntent(.go)
        case let .stopOption(i):
            ride.performDashIntent(.selectRoute(i))
        case let .removeStop(i):
            let stops = navigation.snapshot.stops
            guard stops.indices.contains(i) else { return }
            navigation.removeStop(stops[i])
        case .confirmYes:
            // The card's action carries the same intent as the button that opened it (DashUIController).
            switch ride.dashUIState.confirmKind {
            case .endRoute: ride.performDashIntent(.endNavigation)
            case .changeRoute: ride.performDashIntent(.go)
            case nil: return
            }
        case .confirmNo: ride.performDashIntent(.closeSheets)
        case .arrivalDone: ride.performDashIntent(.dismissArrival)
        case .arrivalPark: ride.performDashIntent(.markArrivalParking)
        case .dashProfile:
            eco.toggleProfileOnDash()
            // The profile stands over a still map: the overview, not the follow camera.
            if eco.showsProfileOnDash, ride.dashUIState.camera.follow { ride.performDashIntent(.routeOverview) }
        case .resumeTrip: continuity.resumeNow()
        case .stops:
            closePlacesState()
            stopsOpenFor = navigation.snapshot.destination
        case .closeStops: closeStops()
        case .bestOrder: findBestOrder()
        case .skipNextStop:
            forgetStopOrder()
            eco.core.navigation.skipNextStop()
        case .stayMore: eco.core.navigation.extendStay(minutes: Self.stayStepMin)
        case .leaveStop:
            eco.core.navigation.endStay()
            if continuity.pausedSince != nil { continuity.resumeNow() }
        case .returnToStop: eco.core.navigation.returnToMissedStop()
        case .forgetStop: eco.core.navigation.forgetMissedStop()
        case .refuelGo, .refuelOption, .refuelNotNow, .refuelRemoveStop, .refuelOptions, .refuelBack, .refuelFull,
             .refuelPartial, .refuelLevel, .refuelNotYet, .refuelHaveFuel, .refuelDidNot, .refuelRetry:
            refuelPerform(action)
        }
    }

    /// The action's name in the log — never a place name (no positions or places in logs).
    static func logName(_ action: DeckAction) -> String {
        switch action {
        case let .favorite(i): return "favorite \(i + 1)"
        case let .recent(i): return "recent \(i + 1)"
        case let .result(i): return "result \(i + 1)"
        case let .nearby(i): return "nearby \(i + 1)"
        case let .refuelOption(i): return "refuel option \(i + 1)"
        case let .refuelLevel(l): return "refuel level \(l.rawValue)"
        default: return String(describing: action)
        }
    }
}
