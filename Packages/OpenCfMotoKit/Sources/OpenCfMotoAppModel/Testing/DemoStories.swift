// SPDX-License-Identifier: AGPL-3.0-or-later
// `-demoSeed`: what the page of a place tells about the demo's lookout. The place is made up, and so are its text and
// its credits; the app draws the photo. Nobody is asked.

import Foundation
import OpenCfMotoCore

public enum DemoStories {
    public static func lookout(_ l: NavLanguage) -> PlaceStory {
        let page = URL(string: l == .es ? "https://es.wikipedia.org/wiki/Mirador" : "https://en.wikipedia.org/wiki/Scenic_viewpoint")!
        return PlaceStory(title: "Mirador del Alto",
                          text: l == .es ? "Balcón natural sobre el valle, en la vía al páramo. En días claros se ve la laguna. La niebla suele cerrar después del mediodía."
                              : "A natural balcony over the valley, on the road to the moor. On clear days you can see the lagoon. Fog usually closes in after noon.",
                          language: l, page: page,
                          photo: .init(url: URL(string: "https://upload.wikimedia.org/demo.jpg")!, width: 1280, height: 1192, author: "RoadTrip demo",
                                       license: "CC BY-SA 4.0", page: URL(string: "https://commons.wikimedia.org/wiki/Main_Page")!))
    }
}

public extension AppModel {
    /// `-demoSeed`: the lookout has its photo and its text; the other places have none.
    func useDemoStories(picture: Data?) {
        let l = stories.shownLanguage
        stories.useDemo([(DemoPlans.lookout(l), DemoStories.lookout(l), picture)])
    }
}
