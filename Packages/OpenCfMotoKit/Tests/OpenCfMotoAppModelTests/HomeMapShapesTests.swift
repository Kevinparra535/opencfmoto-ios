// SPDX-License-Identifier: AGPL-3.0-or-later
// Home's plain geometry: the names on the map never cover each other nor the rider, and the contour lines stay inside
// their drawing.

import XCTest
import OpenCfMotoCore
@testable import OpenCfMotoAppModel

final class HomeMapShapesTests: XCTestCase {
    func testANameGoesToTheSideWithMoreRoom() {
        let sides = HomeLabels.sides([.init(x: 60, y: 100, width: 90), .init(x: 340, y: 300, width: 90)], screenWidth: 402)
        XCTAssertEqual(sides, [.right, .left])
    }

    func testANameThatDoesNotFitOnOneSideTakesTheOther() {
        // On the left half, but another ring is where the name would go.
        let sides = HomeLabels.sides([.init(x: 180, y: 100, width: 90), .init(x: 230, y: 100, width: 60)], screenWidth: 402)
        XCTAssertEqual(sides, [.left, .right])
    }

    func testTheFirstNameStaysWhenTwoCollide() {
        let marks: [HomeLabels.Mark] = [.init(x: 60, y: 100, width: 300), .init(x: 64, y: 112, width: 300)]
        let sides = HomeLabels.sides(marks, screenWidth: 402)
        XCTAssertNil(sides[1])
        XCTAssertEqual(HomeLabels.sides([marks[0]], screenWidth: 402), [.right])
    }

    func testNoNameCoversTheRider() {
        let mark = HomeLabels.Mark(x: 100, y: 100, width: 80)
        let rider = DashRect(x: 130, y: 90, width: 28, height: 28)
        XCTAssertEqual(HomeLabels.sides([mark], screenWidth: 402), [.right])
        XCTAssertEqual(HomeLabels.sides([mark], screenWidth: 402, keepClear: [rider]), [nil])
    }

    func testPlacedNamesNeverOverlap() {
        var marks: [HomeLabels.Mark] = []
        for i in 0 ..< 40 { marks.append(.init(x: Double((i * 97) % 402), y: Double((i * 61) % 300), width: Double(40 + (i * 13) % 90))) }
        let sides = HomeLabels.sides(marks, screenWidth: 402)
        let rects = zip(marks, sides).compactMap { m, s in s.map { HomeLabels.rect(m, $0) } }
        XCTAssertGreaterThan(rects.count, 3)
        for (i, a) in rects.enumerated() {
            XCTAssertGreaterThanOrEqual(a.minX, 0)
            XCTAssertLessThanOrEqual(a.maxX, 402)
            for b in rects[(i + 1)...] { XCTAssertFalse(a.intersects(b)) }
        }
    }

    func testTheContourLinesStayInsideTheDrawing() {
        let lines = HomeContours.lines
        XCTAssertGreaterThan(lines.minor.count, 500)
        XCTAssertGreaterThan(lines.major.count, 100)
        // Few enough to draw in one go.
        XCTAssertLessThan(lines.minor.count + lines.major.count, 12_000)
        for s in lines.minor + lines.major {
            for x in [s.x0, s.x1] { XCTAssertTrue((-0.01 ... HomeContours.width + 8).contains(x)) }
            for y in [s.y0, s.y1] { XCTAssertTrue((-0.01 ... HomeContours.height + 8).contains(y)) }
        }
    }

    @MainActor
    func testTheDemoRiderCanStandStill() async throws {
        let location = PreviewLocation()
        location.start(rideActive: true)
        var fixes: [LocationFix] = []
        location.onFix = { fixes.append($0) }
        let player = DemoRoutePlayer(location: location, interval: 0.05)
        player.step()
        XCTAssertGreaterThan(fixes.last?.speedMps ?? 0, 1)
        let end = GeoPoint(lat: 4.7, lon: -74.0)
        player.stand(at: end)
        for _ in 0 ..< 100 where fixes.count < 4 { await sleepSeconds(0.02) }
        player.stop()
        XCTAssertGreaterThanOrEqual(fixes.count, 4)
        for f in fixes.dropFirst() {
            XCTAssertEqual(f.speedMps, 0)
            XCTAssertEqual(f.lat, end.lat, accuracy: 1e-9)
            XCTAssertEqual(f.lon, end.lon, accuracy: 1e-9)
        }
    }
}
