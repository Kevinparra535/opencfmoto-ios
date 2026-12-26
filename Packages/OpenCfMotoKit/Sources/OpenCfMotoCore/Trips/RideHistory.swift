// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation

/// Saved rides belong to the period of their local start, just like the Trips list.
/// Calendar intervals account for a 23/25-hour day and the user's first weekday.
public enum RidePeriod: CaseIterable, Hashable, Sendable {
    case day, week, month, year

    private var unit: Calendar.Component {
        switch self {
        case .day: return .day
        case .week: return .weekOfYear
        case .month: return .month
        case .year: return .year
        }
    }

    private var binUnit: Calendar.Component {
        switch self {
        case .day: return .hour
        case .week, .month: return .day
        case .year: return .month
        }
    }

    public func history(_ trips: [Trip], containing date: Date, calendar: Calendar = .current) -> RideHistory? {
        guard let span = calendar.dateInterval(of: unit, for: date) else { return nil }
        var selected: [Trip] = []
        var previous: Date?
        var next: Date?
        var distances: [Date: Double] = [:]
        for trip in trips {
            let start = TripFormat.date(trip.start)
            if start < span.start {
                previous = max(previous ?? start, start)
            } else if start >= span.end {
                next = min(next ?? start, start)
            } else {
                selected.append(trip)
                if let bin = calendar.dateInterval(of: binUnit, for: start)?.start,
                   trip.distanceKm.isFinite, trip.distanceKm >= 0 {
                    distances[bin, default: 0] += trip.distanceKm
                }
            }
        }
        var bins: [RideHistory.Bin] = []
        var cursor = span.start
        while cursor < span.end {
            bins.append(.init(start: cursor, distanceKm: distances[cursor, default: 0]))
            guard let end = calendar.dateInterval(of: binUnit, for: cursor)?.end,
                  end > cursor else { break }
            cursor = end
        }
        return RideHistory(span: span, previous: previous, next: next, trips: selected, bins: bins)
    }
}

public struct RideHistory: Sendable {
    public struct Bin: Identifiable, Sendable {
        public var id: Date { start }
        public let start: Date
        public let distanceKm: Double
    }

    public let span: DateInterval
    /// Nearest ride on either side, so paging skips empty intervals.
    public let previous: Date?
    public let next: Date?
    public let trips: [Trip]
    public let bins: [Bin]
}
