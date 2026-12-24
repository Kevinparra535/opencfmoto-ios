// SPDX-License-Identifier: AGPL-3.0-or-later
// The deck's words and symbols (docs/spec/deck.md): one short label and one SF Symbol per button, read at a
// glance with gloves on — a toggle names its CURRENT state («Voz activada» / «Voz silenciada»), so the rider
// never has to guess what a tap will do.

import SwiftUI
import OpenCfMotoAppModel
import OpenCfMotoCore

enum DeckLabels {
    static func title(_ view: DeckView) -> LocalizedStringKey {
        switch view {
        case .map: return "Map"
        case .route: return "Route"
        case .music: return "Music"
        case .fuel: return "Fuel"
        }
    }

    static func symbol(_ view: DeckView) -> String {
        switch view {
        case .map: return "location.north.circle.fill"
        case .route: return "point.topleft.down.to.point.bottomright.curvepath.fill"
        case .music: return "music.note"
        case .fuel: return "fuelpump.fill"
        }
    }

    /// The button's words, localized (a button sizes its font so that no word is split).
    static func titleString(_ tile: DeckTile) -> String {
        if let verbatim = tile.title { return verbatim }
        switch tile.action {
        case .zoomOut: return String(localized: "Zoom out")
        case .zoomIn: return String(localized: "Zoom in")
        case .compass: return tile.isOn == true ? String(localized: "Heading up") : String(localized: "North up")
        case .voice: return tile.isOn == true ? String(localized: "Voice on") : String(localized: "Voice muted")
        case .home: return String(localized: "Go home")
        case .record: return tile.isOn == true ? String(localized: "Recording") : String(localized: "Record ride")
        case .recalc: return String(localized: "Recalculate")
        case .endRoute: return String(localized: "End route")
        case .favorite: return ""
        case .musicPrevious: return String(localized: "Previous")
        case .musicPlayPause: return tile.isOn == true ? String(localized: "Pause") : String(localized: "Play")
        case .musicNext: return String(localized: "Next")
        case .go: return String(localized: "Go")
        case .otherRoute: return String(localized: "Other route")
        case .cancelPreview: return String(localized: "Cancel")
        case .confirmYes: return String(localized: "Yes, change it")
        case .confirmNo: return String(localized: "Keep the route")
        case .arrivalDone: return String(localized: "All done")
        case .arrivalPark: return String(localized: "Park here")
        case .dashProfile: return tile.isOn == true ? String(localized: "Profile on the dash") : String(localized: "Profile")
        case .resumeTrip: return String(localized: "Resume route")
        case .places: return String(localized: "Places")
        case .closePlaces: return String(localized: "Close")
        case .placesBack: return String(localized: "Back")
        case .recent, .result: return ""
        case let .nearby(i): return nearbyTitle(i)
        case .addStop: return String(localized: "Add stop")
        case .changeDestination: return String(localized: "Change destination")
        case .stopOption: return ""
        }
    }

    /// The small line under a button's words (nil: none).
    static func detail(_ tile: DeckTile) -> String? {
        switch tile.action {
        case .places: return String(localized: "Change destination")
        default: return nil
        }
    }

    /// «Lugares»' nearby chip `index` (DeckModel.nearbyChips).
    static func nearbyTitle(_ index: Int) -> String {
        guard DeckModel.nearbyChips.indices.contains(index) else { return "" }
        switch PlaceSearch.poiChips[DeckModel.nearbyChips[index]].label {
        case "Fuel": return String(localized: "Fuel")
        case "Food": return String(localized: "Food")
        case "Cafe": return String(localized: "Coffee")
        default: return PlaceSearch.poiChips[DeckModel.nearbyChips[index]].label
        }
    }

    static func nearbySymbol(_ index: Int) -> String {
        guard DeckModel.nearbyChips.indices.contains(index) else { return "mappin" }
        switch PlaceSearch.poiChips[DeckModel.nearbyChips[index]].label {
        case "Fuel": return "fuelpump.fill"
        case "Food": return "fork.knife"
        case "Cafe": return "cup.and.saucer.fill"
        default: return "mappin"
        }
    }

    static func symbol(_ tile: DeckTile) -> String {
        switch tile.action {
        case .zoomOut: return "minus.magnifyingglass"
        case .zoomIn: return "plus.magnifyingglass"
        case .compass: return tile.isOn == true ? "location.north.line.fill" : "safari.fill"
        case .voice: return tile.isOn == true ? "speaker.wave.2.fill" : "speaker.slash.fill"
        case .home: return "house.fill"
        case .record: return tile.isOn == true ? "record.circle.fill" : "record.circle"
        case .recalc: return "arrow.triangle.2.circlepath"
        case .endRoute: return "flag.checkered"
        case .favorite: return "star.fill"
        case .musicPrevious: return "backward.fill"
        case .musicPlayPause: return tile.isOn == true ? "pause.fill" : "play.fill"
        case .musicNext: return "forward.fill"
        case .go: return "arrow.triangle.turn.up.right.diamond.fill"
        case .otherRoute: return "arrow.triangle.branch"
        case .cancelPreview: return "xmark"
        case .confirmYes: return "flag.checkered"
        case .confirmNo: return "arrow.uturn.backward"
        case .arrivalDone: return "checkmark"
        case .arrivalPark: return "parkingsign"
        case .dashProfile: return "mountain.2.fill"
        case .resumeTrip: return "play.fill"
        case .places: return "star.fill"
        case .closePlaces: return "xmark"
        case .placesBack: return "chevron.backward"
        case .recent: return "clock"
        case .result: return "mappin.circle.fill"
        case .addStop: return "mappin.and.ellipse"
        case .changeDestination: return "arrow.left.arrow.right"
        case let .stopOption(i): return i == 0 ? "mappin.and.ellipse" : "arrow.left.arrow.right"
        case let .nearby(i): return nearbySymbol(i)
        }
    }

    /// The confirm card's question and its «yes» button, which depend on what it asks.
    static func question(_ kind: DashConfirmKind) -> Text {
        switch kind {
        case .endRoute: return Text("End the route?")
        case .changeRoute: return Text("Change the route?")
        }
    }

    static func yes(_ kind: DashConfirmKind) -> String {
        switch kind {
        case .endRoute: return String(localized: "Yes, end it")
        case .changeRoute: return String(localized: "Yes, change it")
        }
    }
}
