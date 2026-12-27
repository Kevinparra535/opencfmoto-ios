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
        case .removeStop: return String(localized: "Remove stop")
        case .stops: return String(localized: "Stops")
        case .closeStops: return String(localized: "Back")
        case .bestOrder: return String(localized: "Best order")
        case .skipNextStop: return String(localized: "Skip the next one")
        case .stayMore: return String(localized: "\(DeckModel.stayStepMin) more min")
        case .leaveStop: return String(localized: "Go on now")
        case .returnToStop: return String(localized: "Go back")
        case .forgetStop: return String(localized: "Keep going")
        case .refuelGo: return String(localized: "Go refuel")
        case .refuelOption: return ""
        case .refuelNotNow: return String(localized: "Not now")
        case .refuelRemoveStop: return String(localized: "Remove stop")
        case .refuelOptions: return String(localized: "Options")
        case .refuelBack: return String(localized: "Back")
        case .refuelFull: return String(localized: "Full tank")
        case .refuelPartial: return String(localized: "Partial")
        case let .refuelLevel(level): return levelTitle(level)
        case .refuelNotYet: return String(localized: "Not yet")
        case .refuelHaveFuel: return String(localized: "I have fuel")
        case .refuelDidNot: return String(localized: "Didn't refuel")
        case .refuelRetry: return String(localized: "Try again")
        }
    }

    static func levelTitle(_ level: TankLevel) -> String {
        switch level {
        case .reserve: return String(localized: "Reserve")
        case .quarter: return "¼"
        case .half: return "½"
        case .threeQuarters: return "¾"
        }
    }

    /// The small line under a button's words (nil: none).
    static func detail(_ tile: DeckTile) -> String? {
        switch tile.action {
        case .places: return String(localized: "Change destination")
        case .refuelOption: return String(localized: "Go")
        case .refuelPartial: return "¼ · ½ · ¾"
        case .refuelHaveFuel: return String(localized: "Correct the level")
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
        case .removeStop: return "mappin.slash"
        case let .nearby(i): return nearbySymbol(i)
        case .stops, .bestOrder: return "arrow.up.arrow.down"
        case .closeStops: return "chevron.backward"
        case .skipNextStop: return "forward.end.fill"
        case .stayMore: return "plus"
        case .leaveStop, .forgetStop: return "location.north.fill"
        case .returnToStop: return "arrow.uturn.backward"
        case .refuelGo, .refuelOption: return "fuelpump.fill"
        case .refuelNotNow, .refuelNotYet: return "clock"
        case .refuelRemoveStop: return "mappin.slash"
        case .refuelOptions: return "list.bullet"
        case .refuelBack: return "chevron.backward"
        case .refuelFull: return "checkmark"
        case .refuelPartial: return "fuelpump"
        case let .refuelLevel(level):
            switch level {
            case .reserve: return "gauge.with.dots.needle.0percent"
            case .quarter: return "gauge.with.dots.needle.33percent"
            case .half: return "gauge.with.dots.needle.50percent"
            case .threeQuarters: return "gauge.with.dots.needle.67percent"
            }
        case .refuelHaveFuel: return "gauge.with.dots.needle.50percent"
        case .refuelDidNot: return "xmark"
        case .refuelRetry: return "arrow.clockwise"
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
