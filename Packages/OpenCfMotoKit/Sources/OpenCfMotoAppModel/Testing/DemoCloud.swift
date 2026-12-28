// SPDX-License-Identifier: AGPL-3.0-or-later
// `-uiScreen cloudon` / `cloudfound`: the page of the iCloud copy already on, and on a new phone with the copy of the
// old one waiting. The iCloud is in memory (PreviewCloud).

import Foundation
import OpenCfMotoCore

public extension AppModel {
    func useDemoCloud(found: Bool) {
        guard let cloud = core.services.cloud as? PreviewCloud else { return }
        if found {
            let now = core.services.now().timeIntervalSince1970
            let l = stories.shownLanguage
            let stops = [DemoPlans.lookout(l), DemoPlans.lake(l)]
            var profile = FuelProfile.manual(nowMs: 0)
            profile.name = "CFMOTO 450MT"
            let refuels = (0..<31).map { RefuelEntry(id: "d\($0)", atMs: Int64($0) * 86_400_000, kind: .full, litres: 12, odometerKm: Double($0) * 260) }
            let old = CloudCopy(savedAt: now - 40 * 3_600,
                                routes: (0..<3).map { PlannedRoute(name: ["Páramo", "Laguna", "Café"][$0], stops: stops.map { PlannedStop(place: $0) },
                                                                   isDraft: false, createdAt: now, updatedAt: now) },
                                home: nil, favorites: (0..<12).map { Place(name: "Mirador \($0 + 1)", lat: 4.7 + Double($0) / 50, lon: -73.9) }, markers: [],
                                bikes: [.init(tag: -1, name: "CFMOTO 450MT", profile: profile, load: nil, log: RefuelLog(entries: refuels), odometer: .init())])
            cloud.values["copy.v1.demo"] = old.data()
        }
        cloudCopy.turnOn()
    }
}
