// SPDX-License-Identifier: AGPL-3.0-or-later
// Mirror mode, «Mirror orientation» (issue #5): what the dash shows while the phone's picture lies across the
// shape the rider asked to hold. iOS never lets an app turn the phone or another app: when the phone turns, that
// app has already drawn itself again in portrait, so its landscape picture no longer exists. What the mirror can
// do is not jump at every bump and never show a slice: the last picture of the held shape stays for
// `holdSeconds`, then the whole screen is shown, with black bars.

import Foundation

public struct MirrorOrientationHold: Sendable, Equatable {
    /// How long the last picture of the held shape stays. Long enough for a bump, short enough that nobody rides
    /// with a frozen picture.
    public static let holdSeconds: TimeInterval = 4

    public enum Decision: Sendable, Equatable {
        /// Draw this picture with this fit.
        case draw(ScreenFit)
        /// Keep what the dash shows; look again at this time (same clock as `now`).
        case keepLast(until: TimeInterval)
    }

    /// A picture of the held shape was drawn since the setting was chosen.
    private var hasHeldPicture = false
    /// When the picture turned across the held shape.
    private var crossSince: TimeInterval?

    public init() {}

    /// Whether `width × height` (as shown, upright) lies across the shape `orientation` holds.
    public static func isAcross(_ orientation: MirrorOrientation, width: Int, height: Int) -> Bool {
        switch orientation {
        case .matchDash, .follow: return false
        case .landscape: return width < height
        case .portrait: return width > height
        }
    }

    /// The fit for a picture: one that lies across the held shape is shown whole, never as a slice.
    public static func fit(_ configured: ScreenFit, orientation: MirrorOrientation, width: Int, height: Int) -> ScreenFit {
        isAcross(orientation, width: width, height: height) ? .fit : configured
    }

    /// What to do with a new screen picture of `width × height` (as shown, upright).
    public mutating func decide(width: Int, height: Int, orientation: MirrorOrientation, fit: ScreenFit,
                                now: TimeInterval) -> Decision {
        let drawn = Self.fit(fit, orientation: orientation, width: width, height: height)
        guard Self.isAcross(orientation, width: width, height: height) else {
            crossSince = nil
            hasHeldPicture = orientation == .landscape || orientation == .portrait
            return .draw(drawn)
        }
        guard hasHeldPicture else { return .draw(drawn) }
        let since = crossSince ?? now
        crossSince = since
        if now - since < Self.holdSeconds { return .keepLast(until: since + Self.holdSeconds) }
        hasHeldPicture = false // the turn was meant: follow it until the held shape is back
        crossSince = nil
        return .draw(drawn)
    }
}
