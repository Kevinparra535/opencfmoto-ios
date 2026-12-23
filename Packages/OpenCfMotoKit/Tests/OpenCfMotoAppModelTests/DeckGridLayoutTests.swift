// SPDX-License-Identifier: AGPL-3.0-or-later
// The deck's button grid (DeckGridLayout, docs/spec/deck.md): 6 half columns × 2 rows, reading order, first free
// spot; whole-column buttons land where the 3-column grid put them; nothing overlaps or leaves the grid.
import Foundation
import XCTest
@testable import OpenCfMotoAppModel

final class DeckGridLayoutTests: XCTestCase {
    private func cells(_ slots: [DeckGridLayout.Slot]) -> [[Int]] {
        slots.map { [$0.halfColumn, $0.row, $0.tile.halfColumns, $0.tile.rows] }
    }

    func testWholeColumnsLandWhereTheyAlwaysDid() {
        // the map view: six 1 × 1 buttons, three per row
        let six: [DeckAction] = [.zoomOut, .zoomIn, .compass, .voice, .home, .record]
        XCTAssertEqual(cells(DeckGridLayout.place(six.map { DeckTile($0) })),
                       [[0, 0, 2, 1], [2, 0, 2, 1], [4, 0, 2, 1], [0, 1, 2, 1], [2, 1, 2, 1], [4, 1, 2, 1]])
        // a preview: Go 2 × 2 on the left, Other route and Cancel stacked on the right
        let preview = [DeckTile(.go, columns: 2, rows: 2), DeckTile(.otherRoute), DeckTile(.cancelPreview)]
        XCTAssertEqual(cells(DeckGridLayout.place(preview)), [[0, 0, 4, 2], [4, 0, 2, 1], [4, 1, 2, 1]])
        XCTAssertEqual(DeckTile(.go, columns: 2).columns, 2)
    }

    func testPlayAcrossTheTopAndTheSkipsHalfARowEach() {
        let tiles = [DeckTile(.musicPlayPause, columns: 3), DeckTile(.musicPrevious, halfColumns: 3),
                     DeckTile(.musicNext, halfColumns: 3)]
        XCTAssertEqual(cells(DeckGridLayout.place(tiles)), [[0, 0, 6, 1], [0, 1, 3, 1], [3, 1, 3, 1]])
        XCTAssertEqual(tiles[1].columns, 2, "half a row rounds up to 2 columns")
    }

    func testNothingOverlapsOrLeavesTheGrid() {
        let spans: [(Int, Int)] = [(1, 1), (2, 1), (3, 1), (4, 1), (6, 1), (2, 2), (3, 2), (6, 2), (9, 3), (0, 0)]
        var seed: UInt64 = 0x9E37_79B9_7F4A_7C15
        func next() -> Int {
            seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Int(seed >> 33)
        }
        let actions: [DeckAction] = [.zoomOut, .zoomIn, .compass, .voice, .home, .record, .recalc, .endRoute]
        for _ in 0 ..< 500 {
            let tiles = actions.prefix(1 + next() % actions.count).map { a -> DeckTile in
                let s = spans[next() % spans.count]
                return DeckTile(a, halfColumns: s.0, rows: s.1)
            }
            var used = Set<[Int]>()
            for slot in DeckGridLayout.place(Array(tiles)) {
                let w = min(max(slot.tile.halfColumns, 1), 6), h = min(max(slot.tile.rows, 1), 2)
                XCTAssertGreaterThanOrEqual(slot.halfColumn, 0)
                XCTAssertLessThanOrEqual(slot.halfColumn + w, 6)
                XCTAssertLessThanOrEqual(slot.row + h, 2)
                for r in slot.row ..< slot.row + h {
                    for c in slot.halfColumn ..< slot.halfColumn + w {
                        XCTAssertTrue(used.insert([c, r]).inserted, "overlap at \(c),\(r)")
                    }
                }
            }
        }
    }

    func testAButtonThatNoLongerFitsIsLeftOut() {
        let tiles = [DeckTile(.go, columns: 3, rows: 2), DeckTile(.cancelPreview)]
        XCTAssertEqual(DeckGridLayout.place(tiles).map(\.tile.action), [.go])
    }
}
