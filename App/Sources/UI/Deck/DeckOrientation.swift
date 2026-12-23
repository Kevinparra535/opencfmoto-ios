// SPDX-License-Identifier: AGPL-3.0-or-later
// The deck is landscape only (docs/spec/deck.md): while it is up the app allows landscape alone, so it shows in
// landscape even with the iPhone's rotation lock on (a landscape-only screen is drawn in landscape whatever the
// lock), and leaving it gives every orientation but upside down back and returns to portrait. The app delegate
// is the one place iOS asks for the allowed orientations.

import SwiftUI
import UIKit
import OpenCfMotoAppModel
import OpenCfMotoCore

@MainActor
enum DeckOrientation {
    /// True while the deck is on screen.
    private(set) static var landscapeOnly = false

    /// What the app allows now.
    static var mask: UIInterfaceOrientationMask { landscapeOnly ? .landscape : .allButUpsideDown }

    /// The deck appears (true) or leaves (false): change the allowed orientations and rotate.
    static func lock(_ on: Bool) {
        guard landscapeOnly != on else { return }
        landscapeOnly = on
        guard let scene = activeScene() else {
            Log.w("UI", "deck orientation: no window scene")
            return
        }
        for window in scene.windows {
            var controller = window.rootViewController
            while let c = controller {
                c.setNeedsUpdateOfSupportedInterfaceOrientations()
                controller = c.presentedViewController
            }
        }
        let target: UIInterfaceOrientationMask
        if on {
            // Already landscape: keep that side. Else the side the -uiOrientation launch uses (CI screenshots).
            target = scene.interfaceOrientation == .landscapeLeft ? .landscapeLeft : .landscapeRight
        } else {
            target = .portrait
        }
        scene.requestGeometryUpdate(.iOS(interfaceOrientations: target)) { @Sendable error in
            Log.w("UI", "deck orientation refused: \(error.localizedDescription)")
        }
    }

    /// The interface is in landscape now (a mounted phone): the dash going live opens the deck by itself.
    static func isLandscapeNow() -> Bool {
        activeScene()?.interfaceOrientation.isLandscape == true
    }

    private static func activeScene() -> UIWindowScene? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
    }
}

/// Only for the allowed orientations (DeckOrientation); everything else stays with SwiftUI.
@MainActor
final class OpenCfMotoAppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        DeckOrientation.mask
    }
}
