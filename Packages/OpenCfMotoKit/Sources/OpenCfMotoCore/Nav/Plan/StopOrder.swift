// SPDX-License-Identifier: AGPL-3.0-or-later
// «Mejor orden»: the order of a plan's stops that takes the least time. Every combination is weighed on the phone
// (up to 8 stops) over a table of times between every pair of points: the OSRM table service, or straight lines
// without internet. The table only proposes: the road through the new order is drawn and compared with the one the
// rider has before anything is said about what it saves (PlanEditorModel).
//
// One way, the last stop is where the trip ends and stays last; on a round trip every stop may move.
// OSRM table service: https://github.com/Project-OSRM/osrm-backend/blob/master/docs/http.md#table-service

import Foundation

/// Seconds and metres from every point to every other; row = from. Index 0 is the start, 1… the stops in order.
public struct TravelMatrix: Sendable, Equatable {
    public var seconds: [[Double]]
    public var metres: [[Double]]
    public var isEstimate: Bool

    public init(seconds: [[Double]], metres: [[Double]], isEstimate: Bool = false) {
        self.seconds = seconds; self.metres = metres; self.isEstimate = isEstimate
    }

    public var count: Int { seconds.count }

    public static func straightLines(_ points: [GeoPoint]) -> TravelMatrix {
        let legs = points.map { a in points.map { PlanTimeline.estimate(a, $0) } }
        return TravelMatrix(seconds: legs.map { $0.map(\.durationSec) }, metres: legs.map { $0.map(\.distanceM) }, isEstimate: true)
    }
}

public enum StopOrder {
    /// Less than this is noise between two road measures: the rider's own order stays.
    public static let worthSec = 120.0

    /// The stops (0-based) in the best order; the identity when no other order saves `worthSec`.
    public static func best(_ m: TravelMatrix, roundTrip: Bool) -> [Int] {
        let n = m.count - 1
        let identity = Array(0 ..< max(n, 0))
        let free = roundTrip ? n : n - 1
        guard free >= 2, n <= PlannedRoute.maxStops, m.seconds.allSatisfy({ $0.count == n + 1 && $0.allSatisfy { $0.isFinite && $0 >= 0 } })
        else { return identity }
        /// The point every order ends at: the start again, or the last stop.
        let end = roundTrip ? 0 : n
        // Held–Karp: cost[set][last] = least time from the start through `set`, ending at `last`.
        let full = (1 << free) - 1
        var cost = [[Double]](repeating: [Double](repeating: .infinity, count: free), count: full + 1)
        var from = [[Int]](repeating: [Int](repeating: -1, count: free), count: full + 1)
        for k in 0 ..< free { cost[1 << k][k] = m.seconds[0][k + 1] }
        for set in 1 ... full {
            for last in 0 ..< free where set & (1 << last) != 0 && cost[set][last].isFinite {
                for next in 0 ..< free where set & (1 << next) == 0 {
                    let c = cost[set][last] + m.seconds[last + 1][next + 1]
                    let to = set | (1 << next)
                    if c < cost[to][next] { cost[to][next] = c; from[to][next] = last }
                }
            }
        }
        var last = 0, total = Double.infinity
        for k in 0 ..< free where cost[full][k] + m.seconds[k + 1][end] < total {
            total = cost[full][k] + m.seconds[k + 1][end]
            last = k
        }
        var order: [Int] = [], set = full
        while last >= 0 {
            order.append(last)
            let previous = from[set][last]
            set &= ~(1 << last)
            last = previous
        }
        order.reverse()
        if !roundTrip { order.append(n - 1) }
        guard seconds(identity, m, roundTrip: roundTrip) - total >= worthSec else { return identity }
        // There and back the other way round costs much the same: keep the way nearer to the rider's own order.
        if roundTrip {
            let other = Array(order.reversed())
            if inversions(other) < inversions(order), seconds(other, m, roundTrip: true) - total < worthSec / 2 { return other }
        }
        return order
    }

    /// The time of the trip with the stops in `order`.
    public static func seconds(_ order: [Int], _ m: TravelMatrix, roundTrip: Bool) -> Double { along(order, m.seconds, roundTrip) }
    public static func metres(_ order: [Int], _ m: TravelMatrix, roundTrip: Bool) -> Double { along(order, m.metres, roundTrip) }

    private static func along(_ order: [Int], _ table: [[Double]], _ roundTrip: Bool) -> Double {
        var at = 0, sum = 0.0
        for k in order { sum += table[at][k + 1]; at = k + 1 }
        return roundTrip ? sum + table[at][0] : sum
    }

    static func inversions(_ order: [Int]) -> Int {
        order.indices.reduce(0) { sum, i in sum + order[(i + 1)...].filter { $0 < order[i] }.count }
    }
}

// MARK: - The table of times

public struct OsrmTable: Sendable {
    public static let baseURL = "https://router.project-osrm.org/table/v1/driving/"

    public let http: HTTPClient
    public init(http: HTTPClient) { self.http = http }

    /// `{lon},{lat};…?annotations=duration,distance`
    public static func url(_ points: [GeoPoint]) -> URL? {
        guard points.count >= 2 else { return nil }
        let path = points.map { NavNumberFormat.javaString($0.lon) + "," + NavNumberFormat.javaString($0.lat) }.joined(separator: ";")
        return URL(string: baseURL + path + "?annotations=duration,distance")
    }

    /// `null` (no road between two points) and a table of another size are errors: the order would be a guess.
    public static func parse(_ data: Data, count n: Int) throws -> TravelMatrix {
        let root = try NavJSON.parse(data)
        guard root["code"].string() == "Ok" else { throw NavServiceError.service("No table") }
        func table(_ key: String) throws -> [[Double]] {
            let rows = root[key].elements.map { row in row.elements.map { $0.doubleOrNil ?? .nan } }
            guard rows.count == n, rows.allSatisfy({ $0.count == n && $0.allSatisfy { $0.isFinite && $0 >= 0 } }) else {
                throw NavServiceError.service("Incomplete table")
            }
            return rows
        }
        return TravelMatrix(seconds: try table("durations"), metres: try table("distances"))
    }

    public func matrix(_ points: [GeoPoint]) async throws -> TravelMatrix {
        guard let url = Self.url(points) else { throw NavServiceError.service("No table") }
        let body = try await NavHTTP.fetch(http, NavHTTP.getRequest(url, policy: .getText), maxBytes: NavHTTPPolicy.getText.maxBytes)
        return try Self.parse(body, count: points.count)
    }
}
