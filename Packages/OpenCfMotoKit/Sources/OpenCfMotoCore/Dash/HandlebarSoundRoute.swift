// SPDX-License-Identifier: AGPL-3.0-or-later
// Where the phone's sound goes (issue #1). The bike's ▲/▼ set the volume of ITS Bluetooth sound; an app can only
// watch the volume of the output in use, so with headphones or a helmet intercom playing they never reach it.

import Foundation

public enum HandlebarSoundRoute: String, Sendable, Equatable, CaseIterable {
    /// The bike's own Bluetooth.
    case bike
    /// Headphones, a helmet intercom, a car, AirPlay…
    case other
    /// The phone's own speaker.
    case phone
    case unknown

    /// From the names iOS gives the outputs in use. The names stay here: they are never logged or stored.
    /// - Parameter outputs: `AVAudioSession.Port` raw value and port name of each output.
    public static func classify(_ outputs: [(port: String, name: String)]) -> HandlebarSoundRoute {
        guard !outputs.isEmpty else { return .unknown }
        let isBike = outputs.contains { $0.port.hasPrefix("Bluetooth") && $0.name.uppercased().contains("CFMOTO") }
        if isBike { return .bike }
        return outputs.allSatisfy { ["Speaker", "Receiver"].contains($0.port) } ? .phone : .other
    }
}
