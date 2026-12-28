// SPDX-License-Identifier: AGPL-3.0-or-later
// «Mis rutas» with the finger, on the simulator (docs/spec/rutas.md): what a picture cannot show — the stops moving by
// their handle, the stay menu, the swipe back that a changed plan holds, deleting a plan and bringing it back.
// The plans are the demo's; nothing asks a server.

import XCTest

final class PlanGestureTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    override func tearDown() {
        app.terminate()
        super.tearDown()
    }

    /// A failure leaves what was on the screen in the log.
    override func record(_ issue: XCTIssue) {
        print("SCREEN OF \(name)\n\(app.debugDescription)\nEND OF THE SCREEN")
        super.record(issue)
    }

    private func launch(_ screen: String) {
        app = XCUIApplication()
        app.launchArguments = ["-demo", "-demoSeed", "-demoStill", "-uiScreen", screen, "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
    }

    private func button(_ start: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", start)).firstMatch
    }

    /// Any element that says it: a figure and its label are read as one.
    private func text(_ part: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", part)).firstMatch
    }

    private func see(_ e: XCUIElement, _ what: String, _ seconds: TimeInterval = 10, line: UInt = #line) {
        XCTAssertTrue(e.waitForExistence(timeout: seconds), what, line: line)
    }

    /// The names from top to bottom.
    private func order() -> [String] {
        ["Estación Norte", "Café La Curva", "Mirador del Alto", "Laguna Verde"].sorted { button($0).frame.minY < button($1).frame.minY }
    }

    private func eventually(_ what: String, line: UInt = #line, _ isTrue: () -> Bool) {
        let end = Date().addingTimeInterval(8)
        while Date() < end { if isTrue() { return }; usleep(200_000) }
        XCTFail(what, line: line)
    }

    private func swipeBack() {
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.0, dy: 0.6))
            .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.6)))
    }

    func testTheStopsMoveAndTheOrderIsOffered() {
        launch("plansedit")
        see(button("Best order"), "the best order is offered")
        XCTAssertEqual(order().prefix(2), ["Estación Norte", "Café La Curva"])

        // «Undo» goes away by itself after 7 s, and a busy machine takes that long to read the screen: touched first.
        button("Best order").tap()
        let undo = app.buttons["Undo"]
        see(undo, "the way back")
        undo.tap()
        eventually("undo brings the rider's order back") { order().first == "Estación Norte" }

        // By the handle.
        let handles = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Reorder'"))
        XCTAssertEqual(handles.count, 4, "a handle for each stop")
        let from = handles.element(boundBy: 0), under = handles.element(boundBy: 1).coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.9))
        from.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .press(forDuration: 1, thenDragTo: under, withVelocity: .slow, thenHoldForDuration: 1)
        eventually("the station moved under the café") { order().prefix(2) == ["Café La Curva", "Estación Norte"] }
    }

    func testTheBestOrderSaysWhatItSaves() {
        launch("plansedit")
        see(button("Best order"), "the best order is offered")
        button("Best order").tap()
        see(text("You save"), "what it saves")
        see(button("It is the best order"), "it says it is the best order")
        XCTAssertEqual(order().prefix(2), ["Café La Curva", "Estación Norte"])
    }

    func testTheStayMenuAndTheStop() {
        launch("plansedit")
        let stay = button("Time at Café La Curva")
        see(stay, "the time at the café")
        XCTAssertEqual(stay.value as? String, "30 min")
        stay.tap()
        see(app.buttons["45 min"], "the menu of times")
        app.buttons["45 min"].tap()
        eventually("the café takes 45 min") { stay.value as? String == "45 min" }

        button("Café La Curva").tap()
        see(app.buttons["More time"], "the stop opens")
        app.buttons["More time"].tap()
        eventually("one step more") { text("1 h, Arrive").exists }
        app.buttons["Eat"].tap()
        XCTAssertTrue(app.buttons["Eat"].isSelected)
        swipeBack()
        see(button("Time at Café La Curva"), "the swipe goes back to the planner")
    }

    func testAChangedPlanHoldsTheSwipeAndAsks() {
        launch("plansedit")
        see(button("Time at Café La Curva"), "the planner")
        swipeBack()
        usleep(800_000)
        XCTAssertTrue(button("Time at Café La Curva").exists, "with changes the swipe does not leave")
        app.buttons["Back"].tap()
        see(app.buttons["Leave it as it was"], "it asks")
        app.buttons["Leave it as it was"].tap()
        see(app.buttons["Edit"], "back on the plan")
        swipeBack()
        see(app.buttons["New route"], "and from the plan to the list")
    }

    func testDeletingAndUndoing() {
        launch("plans")
        let card = button("Workshop and coffee")
        see(card, "the errand")
        card.swipeLeft()
        see(app.buttons["Delete"], "the actions of the row")
        XCTAssertTrue(app.buttons["Duplicate"].exists)
        app.buttons["Delete"].tap()
        see(text("Workshop and coffee deleted"), "it says what it deleted")
        eventually("the card is gone") { !card.exists }
        app.buttons["Undo"].tap()
        see(button("Workshop and coffee"), "it came back")
    }

    func testANewRouteFromAPlaceToTheButton() {
        launch("plansnew")
        see(button("Choose a place"), "how do we start")
        button("Choose a place").tap()
        let first = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Mirador' OR label CONTAINS 'Parque' OR label CONTAINS 'Monserrate'")).firstMatch
        // The first keyboard of a cold simulator: the sheet has been seen to come after more than 10 s.
        see(first, "the favourites", 40)
        first.tap()
        see(app.buttons["Save route"], "the planner with its first stop")
        app.buttons["Save route"].tap()
        see(app.buttons["Connect and set off"], "saved: the same button rides it")
        app.buttons["Add stop"].tap()
        see(app.textFields.firstMatch, "the search again")
    }

    func testTouchingTheMapAddsAStop() {
        launch("planstouch")
        see(app.buttons["Remove the last one"], "the map to touch")
        see(text("Stops, 4"), "four stops")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)).tap()
        eventually("a fifth stop") { text("Stops, 5").exists }
        app.buttons["Remove the last one"].tap()
        eventually("four again") { text("Stops, 4").exists }
    }
}
