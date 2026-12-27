// SPDX-License-Identifier: AGPL-3.0-or-later
// RouteProfileChart: the one layout behind the deck's «Ruta» chart and the dash's profile — the smoothed line,
// the rider, the wet stretch, the pills (never on each other, never on the rider), the refuel ring, the flag, the
// altitude levels and the time axis (labels never touch).
import Foundation
import XCTest
@testable import OpenCfMotoCore

final class RouteProfileChartTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_790_000_000)

    /// The design's road: flat, a climb to a cold pass (rain just before it), the refuel, a warm valley, a last rise.
    private func design(done: Double = 0.4) -> DashEco.Profile {
        var points: [DashEco.ProfilePoint] = []
        for i in 0 ... 140 {
            let f = Double(i) / 140
            let e: Double
            switch f {
            case ..<0.4: e = 2_300 + 40 * sin(f * 30)
            case ..<0.56: e = 2_300 + (f - 0.4) / 0.16 * 820
            case ..<0.83: e = 3_120 - (f - 0.56) / 0.27 * 1_670
            default: e = 1_450 + (f - 0.83) / 0.17 * 900
            }
            let t = f < 0.56 ? 14 - (f / 0.56) * 7 : 7 + min(1, (f - 0.56) / 0.27) * 19
            points.append(DashEco.ProfilePoint(fraction: f, elevationM: e + 6 * sin(Double(i) * 1.7), tempC: t,
                                               wet: (0.48 ... 0.55).contains(f)))
        }
        return DashEco.Profile(altitudeM: 2_640, tempNowC: 14, coldC: 7, coldInMin: 36, points: points, doneFraction: done,
                               rain: 0.48 ... 0.55, rainStart: t0.addingTimeInterval(18 * 60),
                               cold: DashEco.Mark(fraction: 0.56, tempC: 7, elevationM: 3_120, time: t0.addingTimeInterval(38 * 60)),
                               warm: DashEco.Mark(fraction: 0.83, tempC: 26, elevationM: 1_450, time: t0.addingTimeInterval(98 * 60)),
                               fuel: DashEco.Mark(fraction: 0.7, time: t0.addingTimeInterval(71 * 60)),
                               now: t0, arrival: t0.addingTimeInterval(138 * 60))
    }

    private let rect = DashRect(x: 0, y: 0, width: 702, height: 190)

    private func layout(_ p: DashEco.Profile, in r: DashRect? = nil, unit: Double = 1, times: Bool = true,
                        imperial: Bool = false) -> RouteProfileChart.Layout? {
        let clockFmt = DateFormatter()
        clockFmt.dateFormat = "HH:mm"
        clockFmt.timeZone = TimeZone(identifier: "UTC")
        return RouteProfileChart.layout(p, in: r ?? rect, unit: unit, showTimes: times, imperial: imperial, you: "Tú",
                                        clock: { clockFmt.string(from: $0) }, temperature: { "\(Int($0.rounded()))°" },
                                        altitude: { imperial ? "\(Int(($0 / 0.3048).rounded())) ft" : "\(Int($0.rounded())) m" },
                                        textWidth: { text, small in Double(text.count) * (small ? 6.5 : 7.5) * unit })
    }

    func testTheLineIsSmoothAndInsideThePlot() throws {
        let l = try XCTUnwrap(layout(design()))
        XCTAssertEqual(l.curve.first?.x ?? 0, 8, accuracy: 0.001)
        XCTAssertEqual(l.curve.last?.x ?? 0, 694, accuracy: 0.001)
        for (a, b) in zip(l.curve, l.curve.dropFirst()) { XCTAssertGreaterThan(b.x, a.x, "the line never folds back") }
        for p in l.curve {
            XCTAssertGreaterThanOrEqual(p.y, l.plot.minY)
            XCTAssertLessThanOrEqual(p.y, l.plot.maxY)
        }
        // The noise is averaged out: no step between neighbours is a spike.
        let jumps = zip(l.curve, l.curve.dropFirst()).map { abs($1.y - $0.y) }
        XCTAssertLessThan(jumps.max() ?? 0, 8)
        // The pass is the highest point, the valley the lowest.
        let top = l.curve.min { $0.y < $1.y }!, low = l.curve.max { $0.y < $1.y }!
        XCTAssertEqual(top.x, 8 + 686 * 0.56, accuracy: 25)
        XCTAssertEqual(low.x, 8 + 686 * 0.83, accuracy: 25)
        // Temperatures follow the line for its colour.
        XCTAssertEqual(l.stops.first?.fraction, 0)
        XCTAssertEqual(l.stops.last?.fraction, 1)
        XCTAssertTrue(l.stops.allSatisfy { $0.tempC != nil })
    }

    func testTheRiderSitsOnTheLineUnderTheYouPill() throws {
        let l = try XCTUnwrap(layout(design()))
        XCTAssertEqual(l.doneX, 8 + 686 * 0.4, accuracy: 0.001)
        XCTAssertEqual(l.rider.x, l.doneX)
        XCTAssertEqual(l.rider.y, RouteProfileChart.curveY(l.curve, at: l.doneX), accuracy: 0.001)
        let you = try XCTUnwrap(l.pills.first { $0.kind == .you })
        XCTAssertEqual(you.rect.midX, l.rider.x, accuracy: 0.001)
        XCTAssertEqual(you.text, "Tú")
        XCTAssertLessThan(you.rect.maxY, l.plot.minY)
        // At the very start the pill stays inside the chart.
        let start = try XCTUnwrap(layout(design(done: 0)))
        XCTAssertGreaterThanOrEqual(start.pills.first { $0.kind == .you }!.rect.minX, 0)
    }

    func testRainBandAndChipAreAheadOfTheRider() throws {
        let l = try XCTUnwrap(layout(design()))
        let band = try XCTUnwrap(l.rainBand)
        XCTAssertEqual(band.minX, 8 + 686 * 0.48, accuracy: 0.001)
        XCTAssertEqual(band.maxX, 8 + 686 * 0.55, accuracy: 0.001)
        let chip = try XCTUnwrap(l.pills.first { $0.kind == .rain })
        XCTAssertEqual(chip.text, "14:31")
        XCTAssertFalse(chip.rect.intersects(l.pills.first { $0.kind == .you }!.rect))
        // Raining where the rider already is: the band starts at the rider, never behind.
        var wetHere = design(done: 0.5)
        wetHere.cold = nil; wetHere.warm = nil
        let w = try XCTUnwrap(layout(wetHere))
        XCTAssertEqual(w.rainBand?.minX ?? 0, w.doneX, accuracy: 0.001)
        XCTAssertNotNil(w.pills.first { $0.kind == .rain }, "the chip moves clear of «Tú» instead of vanishing")
        XCTAssertFalse(w.pills.first { $0.kind == .rain }!.rect.intersects(w.pills.first { $0.kind == .you }!.rect))
        // A stretch fully behind the rider draws nothing.
        XCTAssertNil(layout(design(done: 0.6))?.rainBand)
    }

    func testTemperaturePillsSitOnTheirPointsAndNeverOverlap() throws {
        for done in stride(from: 0.0, through: 0.8, by: 0.05) {
            for size in [rect, DashRect(x: 20, y: 40, width: 420, height: 150), DashRect(x: 0, y: 0, width: 760, height: 120)] {
                let l = try XCTUnwrap(layout(design(done: done), in: size))
                for (i, a) in l.pills.enumerated() {
                    XCTAssertGreaterThanOrEqual(a.rect.minX, size.minX - 0.001)
                    XCTAssertLessThanOrEqual(a.rect.maxX, size.maxX + 0.001)
                    XCTAssertGreaterThanOrEqual(a.rect.minY, size.minY - 0.001)
                    for b in l.pills.dropFirst(i + 1) {
                        XCTAssertFalse(a.rect.intersects(b.rect), "\(a.kind) on \(b.kind) at done \(done) in \(size)")
                    }
                    if a.kind == .cold || a.kind == .warm {
                        let anchor = try XCTUnwrap(a.anchor)
                        XCTAssertEqual(anchor.y, RouteProfileChart.curveY(l.curve, at: anchor.x), accuracy: 0.001)
                        XCTAssertFalse(a.rect.contains(l.rider), "a pill never hides the rider")
                    }
                }
            }
        }
        let l = try XCTUnwrap(layout(design()))
        XCTAssertEqual(l.pills.map(\.kind), [.you, .rain, .cold, .warm])
        XCTAssertEqual(l.pills.first { $0.kind == .cold }?.text, "7°")
        XCTAssertEqual(l.pills.first { $0.kind == .warm }?.text, "26°")
    }

    func testThePillsShowOnlyWhatIsWorthIt() throws {
        // Behind the rider: gone.
        let past = try XCTUnwrap(layout(design(done: 0.9)))
        XCTAssertFalse(past.pills.contains { $0.kind == .cold || $0.kind == .warm })
        XCTAssertNil(past.fuel)
        // A «warm» point barely warmer than the cold one is not told apart.
        var flat = design()
        flat.warm?.tempC = 8
        XCTAssertFalse(try XCTUnwrap(layout(flat)).pills.contains { $0.kind == .warm })
        // No weather: no temperature pills, no chip.
        var dry = design()
        dry.cold = nil; dry.warm = nil; dry.rain = nil; dry.rainStart = nil
        XCTAssertEqual(try XCTUnwrap(layout(dry)).pills.map(\.kind), [.you])
    }

    func testRefuelRingAndFlagAreOnTheLine() throws {
        let l = try XCTUnwrap(layout(design()))
        let fuel = try XCTUnwrap(l.fuel)
        XCTAssertEqual(fuel.x, 8 + 686 * 0.7, accuracy: 0.001)
        XCTAssertEqual(fuel.y, RouteProfileChart.curveY(l.curve, at: fuel.x), accuracy: 0.001)
        XCTAssertEqual(l.flag, l.curve.last)
    }

    func testAltitudeLevelsAreRoundAndInside() throws {
        let l = try XCTUnwrap(layout(design()))
        XCTAssertTrue((1 ... 2).contains(l.grid.count))
        for g in l.grid {
            XCTAssertGreaterThan(g.y, l.plot.minY)
            XCTAssertLessThan(g.y, l.plot.maxY)
            let metres = Int(g.label.dropLast(2))!
            XCTAssertEqual(metres % 250 == 0 || metres % 200 == 0, true, g.label)
        }
        let feet = try XCTUnwrap(layout(design(), imperial: true))
        XCTAssertTrue((1 ... 2).contains(feet.grid.count))
        for g in feet.grid { XCTAssertEqual(Int(g.label.dropLast(3))! % 100, 0, g.label) }
    }

    func testTheTimeAxisNeverOverlaps() throws {
        let l = try XCTUnwrap(layout(design()))
        XCTAssertEqual(l.times.first?.text, "14:13")
        let now = try XCTUnwrap(l.times.first)
        XCTAssertTrue(now.isNow)
        XCTAssertEqual(now.x, l.doneX, accuracy: 0.001)
        let arrival = try XCTUnwrap(l.times.first { $0.trailing })
        XCTAssertEqual(arrival.x, 694)
        XCTAssertEqual(Set(l.times.map(\.text)).count, l.times.count)
        XCTAssertEqual(l.times.count, 5, "now, arrival, cold, warm, refuel all fit at full width")
        // Squeezed: labels that would touch are left out, never drawn over each other.
        let narrow = try XCTUnwrap(layout(design(), in: DashRect(x: 0, y: 0, width: 300, height: 160)))
        let spans = narrow.times.map { t -> ClosedRange<Double> in
            let w = Double(t.text.count) * 6.5
            return t.trailing ? (t.x - w) ... t.x : (t.x - w / 2) ... (t.x + w / 2)
        }
        for (i, a) in spans.enumerated() { for b in spans.dropFirst(i + 1) { XCTAssertFalse(a.overlaps(b)) } }
        XCTAssertLessThan(narrow.times.count, 5)
        XCTAssertTrue(narrow.times.contains { $0.isNow }, "now always stays")
        // The dash leaves the axis out.
        let dash = try XCTUnwrap(layout(design(), times: false))
        XCTAssertTrue(dash.times.isEmpty)
        XCTAssertNil(dash.timesY)
        XCTAssertGreaterThan(dash.plot.height, l.plot.height)
    }

    func testTooSmallOrTooFewPoints() {
        XCTAssertNil(layout(design(), in: DashRect(x: 0, y: 0, width: 50, height: 190)))
        var one = design()
        one.points = Array(one.points.prefix(1))
        XCTAssertNil(layout(one))
    }

    func testScalesWithTheUnit() throws {
        let a = try XCTUnwrap(layout(design()))
        let b = try XCTUnwrap(layout(design(), in: DashRect(x: 0, y: 0, width: 1404, height: 380), unit: 2))
        XCTAssertEqual(b.doneX, a.doneX * 2, accuracy: 0.001)
        XCTAssertEqual(b.pills.map(\.kind), a.pills.map(\.kind))
        XCTAssertEqual(b.pills.first { $0.kind == .cold }!.rect.width, a.pills.first { $0.kind == .cold }!.rect.width * 2,
                       accuracy: 0.001)
    }

    /// The field photo of build 11: the coldest point beside the arrival put «19°» on the flag. No temperature pill
    /// covers the flag, the refuel mark or the rider, wherever the marks fall, on the deck and on the dash.
    func testNoPillCoversTheFlagTheRefuelMarkOrTheRider() throws {
        for style in [RouteProfileChart.Style.deck, .dash] {
            let r = style == .deck ? rect : DashRect(x: 0, y: 226, width: 800, height: 120)
            for k in 0 ... 40 {
                let f = 0.6 + 0.4 * Double(k) / 40
                var p = design(done: 0.05)
                p.cold = DashEco.Mark(fraction: f, tempC: 19)
                p.warm = DashEco.Mark(fraction: 0.62, tempC: 35)
                p.fuel = DashEco.Mark(fraction: 0.645)
                let l = try XCTUnwrap(RouteProfileChart.layout(
                    p, in: r, unit: 1, style: style, showTimes: false, imperial: false, you: "Tú", clock: { _ in "08:18" },
                    temperature: { "\(Int($0))°" }, altitude: { "\(Int($0))" }, textWidth: { t, _ in Double(t.count) * 9 }))
                let end = try XCTUnwrap(l.flag), fuel = try XCTUnwrap(l.fuel)
                let foot = RouteProfileChart.curveY(l.curve, at: end.x - 6)
                let marks = [("flag", DashRect(x: end.x - 6, y: foot - 22, width: 13, height: 22)),
                             ("refuel", DashRect(x: fuel.x - 6, y: fuel.y - 6, width: 12, height: 12)),
                             ("rider", DashRect(x: l.rider.x - 8, y: l.rider.y - 8, width: 16, height: 16))]
                for pill in l.pills where pill.kind == .cold || pill.kind == .warm {
                    for (name, mark) in marks {
                        XCTAssertFalse(pill.rect.intersects(mark), "\(pill.text) on the \(name) at \(f)")
                    }
                }
                // Both extremes on one spot: one pill gives way. Apart, the warm one stays beside the refuel mark.
                if f > 0.7 { XCTAssertTrue(l.pills.contains { $0.kind == .warm }, "the warm pill stays, \(f)") }
            }
        }
    }

    func testTheStopsAreNumberedAndTheCurvesMarked() throws {
        var p = design()
        p.stops = [DashEco.StopMark(number: 1, fraction: 0.2), DashEco.StopMark(number: 3, fraction: 0.62, time: t0.addingTimeInterval(50 * 60)),
                   DashEco.StopMark(number: 4, fraction: 0.625), DashEco.StopMark(number: 5, fraction: 0.71, time: t0.addingTimeInterval(72 * 60))]
        p.curves = [0.1 ... 0.12, 0.6 ... 0.6005, 0.602 ... 0.603, 0.8 ... 0.86]
        let l = try XCTUnwrap(layout(p))
        XCTAssertEqual(l.tripStops.map(\.number), [3, 5], "the ones ahead; two that would touch: the first")
        for s in l.tripStops {
            XCTAssertTrue(l.pills.allSatisfy { !$0.rect.intersects(DashRect(x: s.at.x - 12, y: s.at.y - 12, width: 24, height: 24)) }, "no pill over a number")
        }
        XCTAssertNil(l.fuel, "the refuel is one of the stops: its number says it")
        XCTAssertEqual(l.bends.count, 2, "close curves are one stretch, the ones behind are gone")
        for b in l.bends { XCTAssertGreaterThanOrEqual(b.last!.x - b.first!.x, 4.9) }
        XCTAssertTrue(["15:03", "15:25"].allSatisfy { t in l.times.contains { $0.text == t } }, "the stops' hours on the axis: \(l.times.map(\.text))")
        // The dash's own chart stays clean.
        let dash = try XCTUnwrap(RouteProfileChart.layout(p, in: rect, unit: 1, style: .dash, showTimes: false, imperial: false, you: "", clock: { _ in "" },
                                                          temperature: { _ in "" }, altitude: { _ in "" }, textWidth: { _, _ in 0 }))
        XCTAssertTrue(dash.tripStops.isEmpty && dash.bends.isEmpty)
    }
}
