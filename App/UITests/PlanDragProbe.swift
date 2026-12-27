// SPDX-License-Identifier: AGPL-3.0-or-later
// Scratch branch only: how often the list of stops ends up showing another order than the plan's after a drag.
import XCTest

final class PlanDragProbe: XCTestCase {
    private var app: XCUIApplication!
    private let names = ["Estación Norte", "Café La Curva", "Mirador del Alto", "Laguna Verde"]

    override func setUp() { super.setUp(); continueAfterFailure = true; XCUIDevice.shared.orientation = .portrait }
    override func tearDown() { app.terminate(); super.tearDown() }

    private func launch() {
        app = XCUIApplication()
        app.launchArguments = ["-demo", "-demoSeed", "-demoStill", "-uiScreen", "plansedit", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        XCTAssertTrue(button("Best order").waitForExistence(timeout: 15))
    }
    private func button(_ start: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", start)).firstMatch
    }
    /// name, y, hour — from top to bottom.
    private func rows() -> [(String, CGFloat, String)] {
        names.map { n in
            let b = button(n), l = b.label
            return (n, b.frame.minY, String(l.dropFirst(n.count + 2).prefix(5)))
        }.sorted { $0.1 < $1.1 }
    }
    private func drag(_ i: Int, under j: Int) {
        let handles = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Reorder'"))
        let a = handles.element(boundBy: i), b = handles.element(boundBy: j)
        a.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .press(forDuration: 1, thenDragTo: b.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.9)), withVelocity: .slow, thenHoldForDuration: 1)
    }
    /// The hours of the rows, top to bottom, only go up: the list shows the order of the plan.
    private func check(_ what: String) {
        for wait in [0, 2, 4] {
            sleep(UInt32(wait))
            let r = rows(), hours = r.map(\.2), y = r.map { Int($0.1.rounded()) }
            let even = zip(y, y.dropFirst()).allSatisfy { abs($1 - $0 - 57) <= 2 }
            let ok = hours == hours.sorted() && even
            print("PROBE \(what) +\(wait)s \(ok ? "ok" : "WRONG") \(r.map { "\($0.0.prefix(4))@\(Int($0.1)) \($0.2)" }.joined(separator: " | "))")
            if ok { return }
        }
        XCTFail("PROBE \(what): the list is not the plan's")
    }

    private var wrong = 0, done = 0
    /// Three readings, 1 s apart, the same wrong picture: stuck.
    private func look(_ what: String) {
        done += 1
        var last = ""
        for n in 0 ..< 4 {
            if n > 0 { sleep(1) }
            let r = rows(), hours = r.map(\.2), y = r.map { Int($0.1.rounded()) }
            let even = zip(y, y.dropFirst()).allSatisfy { abs($1 - $0 - 57) <= 2 }
            last = r.map { "\($0.0.prefix(4))@\(Int($0.1)) \($0.2)" }.joined(separator: " | ")
            if hours == hours.sorted(), even { return }
        }
        wrong += 1
        print("PROBE WRONG \(what) #\(done): \(last)")
    }
    private func finish(_ what: String) { print("PROBE TOTAL \(what): \(wrong) wrong of \(done)") }

    func testLoopDrags() {
        launch()
        let end = Date().addingTimeInterval(840)
        while Date() < end { drag(0, under: 1); look("drag") }
        finish("drags")
    }
    func testLoopUndo() {
        launch()
        let end = Date().addingTimeInterval(840)
        while Date() < end {
            button("Best order").tap()
            let u = app.buttons["Undo"]
            if u.waitForExistence(timeout: 5) { u.tap() }
            look("undo")
            drag(0, under: 1); look("drag after undo")
            drag(0, under: 1); look("drag back")
        }
        finish("undo and drag")
    }
}
