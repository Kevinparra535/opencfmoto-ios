// SPDX-License-Identifier: AGPL-3.0-or-later
// Home's background, the parts that are plain geometry: where the names of the places go without covering each other,
// and the contour lines drawn where there is no map (the design's own valley, so no request and no map view).

import Foundation
import OpenCfMotoCore

/// Which side of its ring each name goes to, or nowhere when there is no room for it: the ring stays.
public enum HomeLabels {
    public enum Side: Sendable, Equatable { case right, left }

    public struct Mark: Sendable, Equatable {
        public var x: Double
        public var y: Double
        /// The name's width.
        public var width: Double

        public init(x: Double, y: Double, width: Double) {
            self.x = x
            self.y = y
            self.width = width
        }
    }

    public static let height = 34.0
    /// From the middle of the ring to the name.
    public static let reach = 14.0
    private static let ring = 20.0
    private static let margin = 8.0

    /// - Parameters:
    ///   - marks: the most important first; it chooses first.
    ///   - keepClear: what no name may cover (the rider).
    public static func sides(_ marks: [Mark], screenWidth: Double, keepClear: [DashRect] = []) -> [Side?] {
        let rings = marks.map { DashRect(x: $0.x - ring / 2, y: $0.y - ring / 2, width: ring, height: ring) }
        var taken = keepClear
        return marks.enumerated().map { i, m in
            let order: [Side] = m.x <= screenWidth / 2 ? [.right, .left] : [.left, .right]
            for side in order {
                let r = rect(m, side)
                guard r.x >= margin, r.x + r.width <= screenWidth - margin else { continue }
                let others = rings.enumerated().filter { $0.offset != i }.map(\.element)
                guard !(taken + others).contains(where: { $0.intersects(r) }) else { continue }
                taken.append(r)
                return side
            }
            return nil
        }
    }

    /// Where the name goes on that side.
    public static func rect(_ m: Mark, _ side: Side) -> DashRect {
        DashRect(x: side == .right ? m.x + reach : m.x - reach - m.width, y: m.y - height / 2, width: m.width, height: height)
    }
}

/// The contour lines of the design's valley, as short segments.
public enum HomeContours {
    public struct Segment: Sendable, Equatable {
        public var x0, y0, x1, y1: Double
    }

    /// The drawing's size: the segments go from (0, 0) to here.
    public static let width = 430.0
    public static let height = 820.0

    /// The thin lines, and every fourth, stronger. Worked out once.
    public static let lines: (minor: [Segment], major: [Segment]) = draw(step: 0.16, cell: 8)

    private static func hill(_ x: Double, _ y: Double, _ cx: Double, _ cy: Double, _ sx: Double, _ sy: Double, _ h: Double,
                             _ rot: Double) -> Double {
        let c = cos(rot), s = sin(rot)
        let u = (x - cx) * c + (y - cy) * s, v = -(x - cx) * s + (y - cy) * c
        return h * exp(-(u * u / (2 * sx * sx) + v * v / (2 * sy * sy)))
    }

    static func altitude(_ x: Double, _ yy: Double) -> Double {
        let y = yy - 120
        var z = 0.35 * (x * 0.0016 - y * 0.0011)
        z += hill(x, y, 300, 170, 95, 60, 1.25, 0.5) + hill(x, y, 420, 60, 80, 110, 0.9, 0.2)
        z += hill(x, y, 60, 210, 70, 95, 0.85, -0.4) + hill(x, y, -60, 420, 90, 70, 0.7, 0.3)
        z += hill(x, y, 210, 560, 120, 60, 0.75, -0.2) + hill(x, y, 470, 330, 60, 80, 0.55, 0.1)
        z -= hill(x, y, 318, 440, 62, 46, 0.95, -0.35) + hill(x, y, 160, 400, 80, 60, 0.35, 0.6)
        return z + 0.06 * sin(x * 0.045 + y * 0.02) + 0.05 * sin(y * 0.05 - x * 0.018)
    }

    /// Marching squares over a grid of `cell` points.
    static func draw(step: Double, cell: Double) -> (minor: [Segment], major: [Segment]) {
        let nx = Int((width / cell).rounded(.up)), ny = Int((height / cell).rounded(.up))
        let z = (0 ... ny).map { j in (0 ... nx).map { i in altitude(Double(i) * cell, Double(j) * cell) } }
        var minor: [Segment] = [], major: [Segment] = []
        for j in 0 ..< ny {
            for i in 0 ..< nx {
                let x = Double(i) * cell, y = Double(j) * cell
                let c = [z[j][i], z[j][i + 1], z[j + 1][i + 1], z[j + 1][i]]
                guard let lo = c.min(), let hi = c.max(), hi > lo else { continue }
                var k = Int((lo / step).rounded(.up))
                while Double(k) * step < hi {
                    let level = Double(k) * step
                    let cuts = crossings(c, level, x, y, cell)
                    for n in stride(from: 0, to: cuts.count - 1, by: 2) {
                        let s = Segment(x0: cuts[n].0, y0: cuts[n].1, x1: cuts[n + 1].0, y1: cuts[n + 1].1)
                        if k.isMultiple(of: 4) { major.append(s) } else { minor.append(s) }
                    }
                    k += 1
                }
            }
        }
        return (minor, major)
    }

    /// Where the level crosses the cell's four edges, clockwise from the top.
    private static func crossings(_ c: [Double], _ level: Double, _ x: Double, _ y: Double, _ s: Double) -> [(Double, Double)] {
        let corners = [(x, y), (x + s, y), (x + s, y + s), (x, y + s)]
        var out: [(Double, Double)] = []
        for e in 0 ..< 4 {
            let a = c[e], b = c[(e + 1) % 4]
            guard (a < level) != (b < level) else { continue }
            let t = (level - a) / (b - a)
            let p = corners[e], q = corners[(e + 1) % 4]
            out.append((p.0 + (q.0 - p.0) * t, p.1 + (q.1 - p.1) * t))
        }
        return out
    }
}
