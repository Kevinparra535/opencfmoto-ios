// SPDX-License-Identifier: AGPL-3.0-or-later
import AppIntents
import OpenCfMotoAppModel
import UIKit

/// User-selected Shortcuts actions. Pairing stays with iOS, and neither action talks to the bike.
struct StartRoadTripRide: AppIntent {
    static var title: LocalizedStringResource = "Start RoadTrip ride"
    static var openAppWhenRun: Bool = true

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let dialog = try await rideAction(start: true)
        return .result(dialog: dialog)
    }
}

struct StopRoadTripRide: AppIntent {
    static var title: LocalizedStringResource = "End RoadTrip ride"
    static var openAppWhenRun: Bool = true

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let dialog = try await rideAction(start: false)
        return .result(dialog: dialog)
    }
}

@MainActor
private func rideAction(start: Bool) async throws -> IntentDialog {
    // A cold launch may still be activating its scene. Only start background GPS from the foreground.
    for _ in 0..<30 {
        if UIApplication.shared.applicationState == .active { break }
        try await Task.sleep(nanoseconds: 100_000_000)
    }
    try Task.checkCancellation()
    guard UIApplication.shared.applicationState == .active else { return "Open RoadTrip and try again." }
    switch AppPlatform.shared.model.ride.runRideShortcut(start: start) {
    case .started: return "Recording your ride with GPS."
    case .stopped: return "Recording ended. Only trips of at least 100 m and 15 seconds in motion are saved."
    case .alreadyRecording: return "A ride is already recording."
    case .noShortcutRide: return "There is no ride started by Shortcuts to end."
    case .needsLocation: return "Allow location access in RoadTrip before using this shortcut."
    case .needsForeground: return "Open RoadTrip and try again."
    }
}
