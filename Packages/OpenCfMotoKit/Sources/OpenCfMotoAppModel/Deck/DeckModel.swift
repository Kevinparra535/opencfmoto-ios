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

    /// `halfColumns`, when given, wins over `columns`.
    public init(_ action: DeckAction, isOn: Bool? = nil, isEnabled: Bool = true, style: DeckTileStyle = .normal,
                columns: Int = 1, halfColumns: Int? = nil, rows: Int = 1, title: String? = nil) {
        self.action = action
        self.isOn = isOn
        self.isEnabled = isEnabled
        self.style = style
        self.halfColumns = halfColumns ?? columns * 2
        self.rows = rows
        self.title = title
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

    public var tiles: [DeckTile] {
        switch self {
        case let .main(_, tiles), let .preview(_, _, tiles), let .confirm(_, tiles), let .arrival(_, tiles),
             let .paused(_, tiles): return tiles
        }
    }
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

    /// The view the rider last picked with the selector.
    public private(set) var chosen: DeckView = .map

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
        if let pause = eco.pauseInfo {
            return .paused(pause, tiles: [
                DeckTile(.resumeTrip, style: .primary, columns: 2, rows: 2),
                DeckTile(.endRoute, style: .caution, rows: 2),
            ])
        }
        let view = self.view
        return .main(view: view, tiles: tiles(for: view, navigating: snap.mode.isNavigating, headingUp: dash.camera.headingUp))
    }

    private func tiles(for view: DeckView, navigating: Bool, headingUp: Bool) -> [DeckTile] {
        let voiceOn = settings.current.map.voiceOn
        switch view {
        case .map:
            return [
                DeckTile(.zoomOut), DeckTile(.zoomIn), DeckTile(.compass, isOn: headingUp),
                DeckTile(.voice, isOn: voiceOn), DeckTile(.home, isEnabled: navigation.home != nil),
                DeckTile(.record, isOn: trips.isRecording),
            ]
        case .route:
            let favorites = navigation.favorites
            if navigating {
                var tiles = [DeckTile(.recalc), DeckTile(.voice, isOn: voiceOn), DeckTile(.endRoute, style: .caution),
                             DeckTile(.home, isEnabled: navigation.home != nil),
                             DeckTile(.dashProfile, isOn: eco.showsProfileOnDash, isEnabled: eco.canShowProfile)]
                for i in favorites.indices.prefix(1) { tiles.append(DeckTile(.favorite(i), title: favorites[i].name)) }
                return tiles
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
            // Read-only: the range and the refuel pick fill the deck; nothing here changes the route.
            return []
        }
    }

    // MARK: Actions

    /// The selector: show `view` on the dash.
    public func select(_ view: DeckView) {
        chosen = view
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
        case .home: ride.performDashIntent(.goHome)
        case .record: ride.performDashIntent(.toggleRecording)
        case .recalc: ride.performDashIntent(.recalc)
        case .endRoute: ride.performDashIntent(.endNavigation)
        case let .favorite(i):
            guard navigation.favorites.indices.contains(i) else { return }
            navigation.preview(navigation.favorites[i])
        case .musicPrevious: ride.performDashIntent(.musicPrevious)
        case .musicPlayPause: ride.performDashIntent(.musicPlayPause)
        case .musicNext: ride.performDashIntent(.musicNext)
        case .go: ride.performDashIntent(.go)
        case .otherRoute:
            guard let preview = navigation.snapshot.preview, preview.routes.count > 1 else { return }
            ride.performDashIntent(.selectRoute((preview.selectedIndex + 1) % preview.routes.count))
        case .cancelPreview: ride.performDashIntent(.cancelPreview)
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
        }
    }

    /// The action's name in the log — never a place name (no positions or places in logs).
    static func logName(_ action: DeckAction) -> String {
        switch action {
        case let .favorite(i): return "favorite \(i + 1)"
        default: return String(describing: action)
        }
    }
}
