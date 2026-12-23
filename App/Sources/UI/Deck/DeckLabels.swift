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

    static func title(_ tile: DeckTile) -> Text {
        if let verbatim = tile.title { return Text(verbatim: verbatim) }
        switch tile.action {
        case .zoomOut: return Text("Zoom out")
        case .zoomIn: return Text("Zoom in")
        case .compass: return tile.isOn == true ? Text("Heading up") : Text("North up")
        case .voice: return tile.isOn == true ? Text("Voice on") : Text("Voice muted")
        case .home: return Text("Go home")
        case .record: return tile.isOn == true ? Text("Recording") : Text("Record ride")
        case .recalc: return Text("Recalculate")
        case .endRoute: return Text("End route")
        case .favorite: return Text(verbatim: "")
        case .musicPrevious: return Text("Previous")
        case .musicPlayPause: return tile.isOn == true ? Text("Pause") : Text("Play")
        case .musicNext: return Text("Next")
        case .go: return Text("Go")
        case .otherRoute: return Text("Other route")
        case .cancelPreview: return Text("Cancel")
        case .confirmYes: return Text("Yes, change it")
        case .confirmNo: return Text("Keep the route")
        case .arrivalDone: return Text("All done")
        case .arrivalPark: return Text("Park here")
        case .dashProfile: return tile.isOn == true ? Text("Profile on the dash") : Text("Profile")
        case .resumeTrip: return Text("Resume route")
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
        }
    }

    /// The confirm card's question and its «yes» button, which depend on what it asks.
    static func question(_ kind: DashConfirmKind) -> Text {
        switch kind {
        case .endRoute: return Text("End the route?")
        case .changeRoute: return Text("Change the route?")
        }
    }

    static func yes(_ kind: DashConfirmKind) -> Text {
        switch kind {
        case .endRoute: return Text("Yes, end it")
        case .changeRoute: return Text("Yes, change it")
        }
    }
}
