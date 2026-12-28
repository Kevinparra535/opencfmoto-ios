// SPDX-License-Identifier: AGPL-3.0-or-later
import Charts
import CoreTransferable
import SwiftUI
import UniformTypeIdentifiers
import OpenCfMotoAppModel
import OpenCfMotoCore

private struct RideReportExport: Transferable {
    let report: RideReport

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .json) { (item: RideReportExport) in
            try item.report.exportJSON()
        }
        .suggestedFileName("roadtrip-analytics.json")
    }
}

@MainActor
struct RideAnalyticsScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.calendar) private var calendar
    @State private var period: RidePeriod = .day
    @State private var anchor: Date?
    let tripID: String?

    init(tripID: String? = nil) { self.tripID = tripID }

    var body: some View {
        // The observable list already owns full tracks. Use the current list even for a single
        // ride, so a deletion or reload cannot leave an old, shareable copy in this screen.
        let all = model.trips.sections.flatMap(\.trips)
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let tripID {
                    if let trip = all.first(where: { $0.id == tripID }) {
                        Text(verbatim: trip.dateText() + "  ·  " + trip.timeRangeText())
                            .font(.headline)
                        RideTraceView(trip: trip)
                            .id(trip.id)
                        RideReportPanel(trips: [trip])
                    } else {
                        empty
                    }
                } else if let latest = all.first {
                    let date = anchor ?? Date(timeIntervalSince1970: Double(latest.start) / 1000)
                    Picker("Period", selection: $period) {
                        Text("Day").tag(RidePeriod.day)
                        Text("Week").tag(RidePeriod.week)
                        Text("Month").tag(RidePeriod.month)
                        Text("Year").tag(RidePeriod.year)
                    }
                    .pickerStyle(.segmented)
                    if let history = period.history(all, containing: date, calendar: calendar) {
                        navigation(history)
                        if history.trips.isEmpty {
                            empty
                        } else {
                            RideDistanceChart(period: period, history: history)
                                .id(history.span)
                            rideList(history.trips)
                                .id(history.span)
                            RideReportPanel(trips: history.trips)
                                .id(history.span)
                        }
                    }
                } else {
                    empty
                }
            }
            .padding(Theme.padding)
        }
        .navigationTitle("Ride analysis")
        .navigationBarTitleDisplayMode(.inline)
        .featureScreenChrome()
    }

    private func rideList(_ trips: [Trip]) -> some View {
        let days = Set(trips.map { calendar.startOfDay(for: Date(timeIntervalSince1970: Double($0.start) / 1000)) })
        let distance = trips.reduce(0.0) { $0 + $1.distanceMeters }
        return VStack(alignment: .leading, spacing: 12) {
            Grid(alignment: .leading, horizontalSpacing: 12) {
                GridRow {
                    FeatureStatCell(title: "Days ridden", value: String(days.count))
                    FeatureStatCell(title: "Per ride", value: TripFormat.distanceText(meters: distance / Double(trips.count)))
                }
            }
            DisclosureGroup("Explore individual rides") {
                LazyVStack(alignment: .leading, spacing: 12) {
                    ForEach(trips) { trip in
                        NavigationLink {
                            RideAnalyticsScreen(tripID: trip.id)
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(verbatim: trip.dateText() + "  ·  " + trip.timeRangeText())
                                    .font(.subheadline)
                                Text(verbatim: trip.distanceText + "  ·  " + trip.durationText + "  ·  " + TripFormat.kmhText(trip.maxKmh))
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(Theme.textSecondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
                .padding(.top, 10)
            }
        }
        .cardStyle()
    }

    private var empty: some View {
        ContentUnavailableView("No trips yet", systemImage: "chart.bar")
    }

    private func navigation(_ history: RideHistory) -> some View {
        HStack {
            Button { anchor = history.previous } label: {
                Image(systemName: "chevron.backward").frame(width: 44, height: 44)
            }
            .accessibilityLabel("Previous period with rides")
            .disabled(history.previous == nil)
            Spacer()
            Text(verbatim: title(history.span))
                .font(.headline)
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            Button { anchor = history.next } label: {
                Image(systemName: "chevron.forward").frame(width: 44, height: 44)
            }
            .accessibilityLabel("Next period with rides")
            .disabled(history.next == nil)
        }
    }

    private func title(_ span: DateInterval) -> String {
        switch period {
        case .day: return span.start.formatted(date: .long, time: .omitted)
        case .week:
            let last = span.end.addingTimeInterval(-1)
            return span.start.formatted(date: .abbreviated, time: .omitted) + " – "
                + last.formatted(date: .abbreviated, time: .omitted)
        case .month: return span.start.formatted(.dateTime.month(.wide).year())
        case .year: return span.start.formatted(.dateTime.year())
        }
    }
}

private struct RideDistanceChart: View {
    let period: RidePeriod
    let history: RideHistory
    @State private var selection: Date?

    private var unit: Calendar.Component {
        switch period {
        case .day: return .hour
        case .week, .month: return .day
        case .year: return .month
        }
    }

    private var selected: RideHistory.Bin? {
        if let selection, let bin = history.bins.last(where: { $0.start <= selection }) { return bin }
        return history.bins.max(by: { $0.distanceKm < $1.distanceKm })
    }

    private func label(_ date: Date) -> String {
        switch period {
        case .day: return date.formatted(date: .omitted, time: .shortened)
        case .week, .month: return date.formatted(.dateTime.weekday().day().month())
        case .year: return date.formatted(.dateTime.month(.wide))
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Distance by ride start").font(.headline)
            if let selected {
                Text(verbatim: label(selected.start) + "  ·  " + TripFormat.distanceText(meters: selected.distanceKm * 1000))
                    .monospacedDigit().foregroundStyle(Theme.brand)
            }
            Chart(history.bins) { bin in
                BarMark(x: .value("Ride start", bin.start, unit: unit),
                        y: .value("km", bin.distanceKm))
                    .foregroundStyle(bin.start == selected?.start ? Theme.brand : Theme.brand.opacity(0.58))
                    .cornerRadius(3)
                    .accessibilityLabel(Text(verbatim: label(bin.start)))
                    .accessibilityValue(Text(verbatim: TripFormat.distanceText(meters: bin.distanceKm * 1000)))
            }
            .chartXScale(domain: history.span.start...history.span.end)
            .chartXSelection(value: $selection)
            .frame(height: 140)
            FeatureNote("Tap a bar to inspect it. Each ride counts in full when it starts.")
        }
        .cardStyle()
    }
}

@MainActor
private struct RideReportPanel: View {
    let trips: [Trip]
    @State private var report: RideReport?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let report {
                totals(report)
                behavior(report)
                quality(report)
                ShareLink(item: RideReportExport(report: report), preview: SharePreview("Ride analysis")) {
                    Label("Share summary (JSON)", systemImage: "square.and.arrow.up")
                }
                .buttonStyle(TonalButtonStyle())
                FeatureNote("Only totals and estimates are shared. The file omits coordinates, dates, start times and identifiers.")
            } else {
                ProgressView("Analyzing saved GPS points…")
                    .frame(maxWidth: .infinity)
            }
        }
        .task(id: trips) {
            report = nil
            guard let value = try? await RideAnalytics.analyze(trips), !Task.isCancelled else { return }
            report = value
        }
    }

    private func totals(_ report: RideReport) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("Saved rides · Phone GPS", systemImage: "location.fill")
                .font(.headline)
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 12) {
                GridRow {
                    FeatureStatCell(title: "Distance", value: TripFormat.distanceText(meters: report.distanceMeters))
                    FeatureStatCell(title: "Ride count", value: String(report.tripCount))
                }
                GridRow {
                    FeatureStatCell(title: "Moving time", value: TripFormat.durationText(movingTimeMs: report.movingTimeMs))
                    FeatureStatCell(title: "Elapsed time", value: TripFormat.durationText(movingTimeMs: report.elapsedMs))
                }
                GridRow {
                    FeatureStatCell(title: "Avg speed", value: report.averageKmh.map(TripFormat.kmhText) ?? "—")
                    FeatureStatCell(title: "Max speed", value: report.maximumKmh.map(TripFormat.kmhText) ?? "—")
                }
            }
        }
        .cardStyle()
    }

    private func value(_ number: Int?, suffix: String = "") -> String {
        number.map { String($0) + suffix } ?? "—"
    }

    private func smoothLabel(_ report: RideReport) -> String {
        guard let value = report.smoothTimePercent else { return "—" }
        if report.rapidChangeMs > 0, value >= 99.95 { return "<100 %" }
        return value.formatted(.number.precision(.fractionLength(1))) + " %"
    }

    private func behavior(_ report: RideReport) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("GPS estimates", systemImage: "waveform.path.ecg")
                .font(.headline)
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 12) {
                GridRow {
                    FeatureStatCell(title: "Rapid accelerations", value: value(report.rapidAccelerations))
                    FeatureStatCell(title: "Rapid decelerations", value: value(report.rapidDecelerations))
                }
                GridRow {
                    FeatureStatCell(title: "Sustained turns", value: value(report.turns))
                    FeatureStatCell(title: "Est. peak lean", value: value(report.estimatedPeakLeanDegrees, suffix: "°"))
                }
                GridRow {
                    FeatureStatCell(title: "Left turns", value: value(report.leftTurns))
                    FeatureStatCell(title: "Right turns", value: value(report.rightTurns))
                }
            }
            FeatureNote("The angle is an estimate from speed and course on level ground. Phone GPS cannot measure the bike’s actual lean or brake use.")
            Divider()
            FeatureStatCell(title: "Smooth time", value: smoothLabel(report))
            if let smooth = report.smoothTimePercent {
                ProgressView(value: smooth, total: 100)
                FeatureStatCell(title: "Time in rapid speed changes",
                                value: TripFormat.durationText(movingTimeMs: report.rapidChangeMs))
            }
            FeatureNote("Share of analyzed motion without rapid speed changes. Requires 60 seconds and 80% coverage. This is a RoadTrip metric, unrelated to CFMOTO’s score.")
        }
        .cardStyle()
    }

    private func quality(_ report: RideReport) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Motion coverage", systemImage: "antenna.radiowaves.left.and.right")
                .font(.headline)
            FeatureStatCell(title: "GPS fixes with phone readings",
                            value: String(report.phoneMotionFixes) + " / " + String(report.totalFixes))
            FeatureStatCell(title: "Analyzed time", value: TripFormat.durationText(movingTimeMs: report.analyzedMotionMs))
            if let coverage = report.motionCoveragePercent {
                ProgressView(value: Double(coverage), total: 100) {
                    Text(verbatim: String(coverage) + "%")
                }
            }
            Text("Speed changes analyzed in \(report.analyzedTrips) of \(report.tripCount) rides.")
            Text("Turns analyzed in \(report.tripsWithCourse) of \(report.tripCount) rides.")
            FeatureNote("Counts only cover usable segments. A dash means there is too little data or no sustained angle to show.")
            DisclosureGroup("How we count events") {
                VStack(alignment: .leading, spacing: 10) {
                    FeatureNote("Two consecutive changes over at least 1.5 s must reach +2.5 or −3 m/s². A continuing change counts once.")
                    FeatureNote("A turn needs 20° of course change and two lean estimates of at least 12° in the same direction. Unless both reach 18°, we require a third at 7° or more. Short or slow turns may be missed.")
                    FeatureNote("We skip jumps and gaps over 2.5 s. Coverage compares usable time with moving time and gaps between moving fixes.")
                }
                .padding(.top, 8)
            }
        }
        .font(.subheadline)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle()
    }
}
