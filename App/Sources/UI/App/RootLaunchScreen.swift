// SPDX-License-Identifier: AGPL-3.0-or-later
// `-uiScreen <name>` (see App/Sources/Services/AppLaunchOptions.swift): the screen RootView opens
// right after launch, so the CI simulator job can screenshot every screen without UI automation
// (tools/ci/e2e/screenshots.sh). Harmless in normal use: iOS never passes the argument.

import SwiftUI
import UIKit
import OpenCfMotoAppModel
import OpenCfMotoCore

enum RootLaunchScreen: Equatable {
    /// Home (nothing to open).
    case home
    /// A pushed root destination.
    case route(MainRoute)
    /// Settings ▸ "Show onboarding again".
    case onboarding
    /// The root QR scanner sheet.
    case scan
    /// The pocket-mode («Modo bolsillo») cover.
    case ride
    /// The Map hub with a demo GPX track opened as a preview over a route to Home (UI/UX P0, UX-17).
    case gpxPreview
    /// Home with the «Modo bolsillo» countdown card, held at its full count (UX-01; review PH-5).
    case pocketOffer
    /// Fuel MVP: the Garage detail of the selected bike scrolled to «Combustible».
    case fuel
    /// The Garage with two demo bikes: the page of the one in use, going with passenger and luggage, and the list.
    case garageLoad, garageBikes
    /// The page «Autonomía y gasolina», the one of the adapter with the demo's, and the sheet «Lo que marca la moto».
    case garageRange, garageAdapter, fuelReading
    /// Controls on a bike that only sends ★, with the sound on other headphones (issues #1 and #3).
    case controlsStar
    /// Fuel MVP: Home with «Cargué gasolina» open.
    case refuel
    /// Fuel MVP: Home with «¿Cuál es tu moto?» open (use with `-demoFuel setup`).
    case fuelPicker
    /// Fuel MVP: the Map hub previewing a route to a demo favourite, with the fuel verdict line.
    case routeVerdict
    /// Fuel MVP: Home with the profile editor («Editar» of the Garage) open.
    case fuelEdit
    /// Fuel MVP: Home with «Corregir nivel» open.
    case fuelLevel
    /// Fuel MVP: Home while the demo GPS rides at 45 km/h (location preview on): the fuel card's moving lock.
    case fuelMoving
    /// The landscape deck on «Mapa» (docs/spec/deck.md).
    case deck
    /// The deck on «Ruta» without a route: home and the favourites.
    case deckRoute
    /// The deck answering a route preview (Go / Cancel / Other route).
    case deckPreview
    /// The deck on «Música», stopped: the demo song's cover and lyrics.
    case deckMusic
    /// The deck on «Ruta» while riding to «Monserrate»: the profile with the demo sky (DemoSky).
    case deckRide
    /// «Lugares» over the same ride: the trip, home, favourites, nearby and recent places.
    case deckPlaces
    /// The same ride with the favourite «Parque Simón Bolívar» picked: a stop on the way, or the destination.
    case deckStop
    /// The Sunday loop of the demo's plans being ridden (DemoRide): `deckahead` (the road ahead with its stops, climb,
    /// curves and descent), `deckstops` («Tus paradas»), `deckstay` («En la parada»), `deckmissed` («¿Volvemos…?»).
    case deckTrip(DemoRideStage)
    /// The same ride with the profile on the dash («Moto · Perfil de la ruta»): the dash's own picture, saved as the
    /// encoder draws it (Documents/dash-route*.png).
    case dashRoute
    /// One of Home's moments, with a pretended link (docs/spec/app-features.md §16).
    case homeMoment(HomeMoment)
    /// Home with one of its sheets open.
    case homeSheet(HomeSheet)

    /// The demo's lookout: its card on Home, its page, and the page of a place without photo or text.
    case place(PlaceShot)
    enum PlaceShot: String, CaseIterable { case card, photo, plain }

    /// «Copia en iCloud» as it comes, turned on, and on a new phone with the copy of the old one.
    case cloud(CloudShot)
    enum CloudShot: String, CaseIterable { case off, on, found }

    /// «Mis rutas» on one of its pages, with the demo's plans (docs/spec/rutas.md).
    case plans(PlansPage)

    /// `plans` + the page: `plans` (the list), `plansedit`, `plansorder`…
    enum PlansPage: String, CaseIterable { case list = "", empty, new, detail, edit, order, stop, start, touch, road, noway, nowayedit, date, place, search, town, nothing
        /// Its code, link and file; one that came from another phone, and one that came damaged.
        case share, received, receivedbad
        /// The trip of three days: «Varios días», in the planner, its page, the list, one of its nights, and other places for it.
        case days, daysplan, daysdetail, dayslist, daysleep, daysnight
        /// «Rodada» of the design: before and after its refuels are in the route, nobody yet, a stretch without a station;
        /// a card just read, a bike by hand, and the rider's own.
        case party, partyused, partyempty, partygap, partyadd, partyhand, partymine

        var isDays: Bool { rawValue.hasPrefix("days") }
        var isParty: Bool { rawValue.hasPrefix("party") }
    }

    /// `home` + the moment: `homedestination`, `homejoining`, `homefailed`, `homelinked`, `homeriding`, `homepaused`…
    static let homeMoments = Dictionary(uniqueKeysWithValues: HomeMoment.allCases.map { ("home" + $0.rawValue.lowercased(), $0) })

    /// The names accepted by `-uiScreen` (lower-case).
    static let names = PlansPage.allCases.map { "plans" + $0.rawValue } + PlaceShot.allCases.map { "place" + $0.rawValue }
        + CloudShot.allCases.map { "cloud" + $0.rawValue } + homeMoments.keys.sorted() + ["homesearch", "homemode", "homehelp"] + ["home", "dash", "navigate", "trips", "settings", "controls", "controlsstar", "logs", "garage", "garageload", "garagebikes", "about",
                        "mirror", "onboarding", "scan", "ride", "gpx", "pocketoffer", "fuel", "refuel", "fuelpicker", "fuelreading", "garagerange", "garageadapter",
                        "routeverdict", "fueledit", "fuellevel", "fuelmoving", "deck", "deckroute", "deckpreview",
                        "deckmusic", "deckride", "deckplaces", "deckstop", "dashroute"] + DemoRideStage.allCases.map { "deck" + $0.rawValue }

    /// The screens that need the rider stopped (a fuel sheet refuses to open while moving): they imply
    /// `-demoStill` (AppLaunchOptions).
    static let stillNames: Set<String> = ["garage", "garageload", "garagebikes", "fuel", "refuel", "fuelpicker", "fuel_picker", "fueledit", "fuellevel", "fuelreading", "garagerange", "garageadapter"]

    /// The ones that show the Garage with a second bike (DemoSeed).
    static let twoBikes: Set<String> = ["garageload", "garagebikes"]

    init?(name: String?) {
        guard let name else { return nil }
        switch name.lowercased() {
        case "home": self = .home
        case "dash", "dashpreview": self = .route(.dashPreview)
        case "navigate", "map": self = .route(.navigate)
        case "trips": self = .route(.trips)
        case "settings": self = .route(.settings)
        case "controls": self = .route(.controls)
        case "controlsstar": self = .controlsStar
        case "logs": self = .route(.logs)
        case "garage": self = .route(.garage)
        case "garageload": self = .garageLoad
        case "garagebikes": self = .garageBikes
        case "garagerange": self = .garageRange
        case "garageadapter": self = .garageAdapter
        case "fuelreading": self = .fuelReading
        case "about": self = .route(.about)
        case "mirror": self = .route(.mirror)
        case "onboarding": self = .onboarding
        case "scan": self = .scan
        case "ride": self = .ride
        case "gpx": self = .gpxPreview
        case "pocketoffer", "pocket_offer": self = .pocketOffer
        case "fuel": self = .fuel
        case "refuel": self = .refuel
        case "fuelpicker", "fuel_picker": self = .fuelPicker
        case "routeverdict", "route_verdict": self = .routeVerdict
        case "fueledit": self = .fuelEdit
        case "fuellevel": self = .fuelLevel
        case "fuelmoving": self = .fuelMoving
        case "deck": self = .deck
        case "deckroute", "deck_route": self = .deckRoute
        case "deckpreview", "deck_preview": self = .deckPreview
        case "deckmusic", "deck_music": self = .deckMusic
        case "deckride", "deck_ride": self = .deckRide
        case "deckplaces", "deck_places": self = .deckPlaces
        case "deckstop", "deck_stop": self = .deckStop
        case "deckahead": self = .deckTrip(.ahead)
        case "deckstops": self = .deckTrip(.stops)
        case "deckstay": self = .deckTrip(.stay)
        case "deckmissed": self = .deckTrip(.missed)
        case "dashroute", "dash_route": self = .dashRoute
        case "homesearch": self = .homeSheet(.search)
        case "homemode": self = .homeSheet(.onBike)
        case "homehelp": self = .homeSheet(.help)
        default:
            if name.lowercased().hasPrefix("plans"), let page = PlansPage(rawValue: String(name.lowercased().dropFirst(5))) {
                self = .plans(page)
                return
            }
            if name.lowercased().hasPrefix("place"), let shot = PlaceShot(rawValue: String(name.lowercased().dropFirst(5))) {
                self = .place(shot)
                return
            }
            if name.lowercased().hasPrefix("cloud"), let shot = CloudShot(rawValue: String(name.lowercased().dropFirst(5))) {
                self = .cloud(shot)
                return
            }
            guard let moment = Self.homeMoments[name.lowercased()] else { return nil }
            self = .homeMoment(moment)
        }
    }
}

enum RootLaunchOrientation {
    /// Rotates the interface to landscape (the Simulator keeps its portrait framebuffer, so a
    /// screenshot shows the landscape UI sideways; the CI job rotates the PNG back).
    @MainActor
    static func applyLandscape() {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard let scene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first else {
            Log.w("UI", "-uiOrientation landscape: no window scene")
            return
        }
        for window in scene.windows {
            window.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
        }
        scene.requestGeometryUpdate(.iOS(interfaceOrientations: .landscapeRight)) { @Sendable error in
            Log.w("UI", "-uiOrientation landscape refused: \(error.localizedDescription)")
        }
        Log.i("UI", "-uiOrientation landscape requested")
    }
}
