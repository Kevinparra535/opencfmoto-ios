// SPDX-License-Identifier: AGPL-3.0-or-later
import Charts
import CoreTransferable
import SwiftUI
import UniformTypeIdentifiers
import OpenCfMotoCore

private struct RideTraceExport: Transferable {
    let timeline: RideTimeline

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .json) { (item: RideTraceExport) in
            try item.timeline.exportJSON()
        }
        .suggestedFileName("roadtrip-trace.json")
    }
}

private extension RideChannel {
    var label: LocalizedStringKey {
        switch self {
        case .speed: return "GPS speed"
        case .acceleration: return "GPS acceleration"
        case .lean: return "GPS lean estimate"
        case .roll: return "iPhone roll"
        case .forward: return "iPhone acceleration"
        case .yaw: return "iPhone turn rate"
        }
    }

    var unit: String {
        switch self {
        case .speed: return "km/h"
        case .acceleration, .forward: return "m/s²"
        case .lean, .roll: return "°"
        case .yaw: return "°/s"
        }
    }
}

private extension RideEventKind {
    var label: LocalizedStringKey {
        switch self {
        case .acceleration: return "Rapid acceleration"
        case .deceleration: return "Rapid deceleration"
        case .left: return "Sustained left turn"
        case .right: return "Sustained right turn"
        }
    }
}

@MainActor
struct RideTraceView: View {
    let trip: Trip
    @State private var timeline: RideTimeline?

    var body: some View {
        Group {
            if let timeline {
                if !timeline.samples.isEmpty {
                    RideTracePanel(trip: trip, trace: timeline)
                }
            } else {
                ProgressView("Analyzing saved GPS points…")
            }
        }
        .task(id: trip) {
            timeline = nil
            guard let result = try? await RideTimeline.build(trip), !Task.isCancelled else { return }
            timeline = result
        }
    }
}

@MainActor
private struct RideTracePanel: View {
    let trip: Trip
    let trace: RideTimeline
    @State private var channel: RideChannel = .speed
    @State private var selection: Double?
    @State private var filter: RideEventKind?
    @State private var plot: [RideChannel.PlotPoint] = []
    @State private var loading = true

    private var events: [RideEvent] {
        trace.events.filter { filter == nil || $0.kind == filter }
    }

    private func time(_ seconds: Double) -> String {
        TripFormat.durationText(movingTimeMs: Int64(exactly: (seconds * 1000).rounded()) ?? 0)
    }

    var body: some View {
        let items = events
        let index = trace.nearest(to: selection ?? 0) ?? 0
        let sample = trace.samples[index]
        VStack(alignment: .leading, spacing: 14) {
            Label("Ride timeline", systemImage: "waveform.path.ecg").font(.headline)
            Picker("Reading", selection: $channel) {
                ForEach(RideChannel.allCases.filter { !$0.needsMount || trace.phoneMotionFixes > 0 }, id: \.self) { item in
                    Text(item.label).tag(item)
                }
            }
            .pickerStyle(.menu)
            HStack {
                Text(verbatim: TripFormat.durationText(movingTimeMs: sample.elapsedMs))
                Spacer()
                if let value = channel.value(sample) {
                    Text(verbatim: value.formatted(.number.precision(.fractionLength(1))) + " " + channel.unit)
                        .foregroundStyle(Theme.brand)
                } else {
                    Text(verbatim: "— " + channel.unit)
                }
            }
            .font(.headline.monospacedDigit())
            graph
            FeatureNote("Slide on the chart to find a reading on the route. Gaps in the readings are left blank.")
            if channel.needsMount {
                FeatureNote("Phone estimates depend on mount position, vibration and motion. Positive angles and turns point right.")
            }
            Divider()
            if items.isEmpty && trace.events.isEmpty {
                Text("No GPS events confirmed for this ride.").font(.subheadline)
            } else {
                eventControls(items, index: index)
            }
            let point = trip.points[sample.pointIndex]
            NavigationLink {
                TripsTrackMap(trip: trip, selectedPoint: point)
                    .navigationTitle("Selected sample")
                    .navigationBarTitleDisplayMode(.inline)
            } label: {
                VStack(spacing: 8) {
                    RideRoutePreview(trip: trip, selected: sample.pointIndex)
                    Label("View sample on map", systemImage: "map")
                }
            }
            .buttonStyle(.plain)
            Divider()
            FeatureNote("The detailed file contains speeds, relative times, events, comparison counts and available phone readings. It omits locations, dates and IDs. Share only with people you trust.")
            ShareLink(item: RideTraceExport(timeline: trace), preview: SharePreview("Ride timeline")) {
                Label("Share detailed readings (JSON)", systemImage: "square.and.arrow.up")
            }
            .buttonStyle(TonalButtonStyle())
        }
        .cardStyle()
        .task(id: channel) {
            loading = true
            plot = []
            guard let values = try? await channel.plot(trace.samples), !Task.isCancelled else { return }
            plot = values
            loading = false
        }
        .onAppear {
            if selection == nil { selection = items.first.map { Double($0.elapsedMs) / 1000 } ?? 0 }
        }
    }

    @ViewBuilder
    private var graph: some View {
        if loading {
            ProgressView().frame(height: 168)
        } else if plot.isEmpty {
            Text("Too few readings for this chart.").font(.subheadline)
        } else {
            Chart {
                ForEach(plot) { p in
                    LineMark(x: .value("s", p.seconds), y: .value(channel.unit, p.value),
                             series: .value("segment", p.series))
                        .foregroundStyle(Theme.brand)
                        .symbol(.circle)
                        .symbolSize(6)
                }
                if let selection {
                    RuleMark(x: .value("s", selection))
                        .foregroundStyle(Theme.text)
                }
            }
            .chartXScale(domain: 0...max(1.0, Double(trace.samples.last?.elapsedMs ?? 0) / 1000))
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: 3)) { tick in
                    AxisGridLine()
                    AxisValueLabel {
                        if let seconds = tick.as(Double.self) { Text(verbatim: time(seconds)) }
                    }
                }
            }
            .chartXSelection(value: Binding<Double?>(get: { selection }, set: { if let value = $0 { selection = value } }))
            .frame(height: 168)
            .accessibilityLabel(Text(channel.label))
        }
    }

    private func eventControls(_ items: [RideEvent], index: Int) -> some View {
        let previous = items.last { $0.sampleIndex < index }
        let next = items.first { $0.sampleIndex > index }
        let here = items.filter { $0.sampleIndex == index }
        return VStack(alignment: .leading, spacing: 8) {
            Picker("GPS events", selection: $filter) {
                Text("All GPS events").tag(Optional<RideEventKind>.none)
                ForEach(RideEventKind.allCases.filter { kind in trace.events.contains { $0.kind == kind } }, id: \.self) { kind in
                    Text(kind.label).tag(Optional(kind))
                }
            }
            .pickerStyle(.menu)
            .onChange(of: filter) { _, _ in
                if let first = events.first { select(first) }
            }
            HStack {
                Button { if let previous { select(previous) } } label: {
                    Image(systemName: "chevron.backward").frame(width: 44, height: 44)
                }
                .accessibilityLabel("Previous event")
                .disabled(previous == nil)
                Spacer()
                VStack {
                    if here.isEmpty { Text("Between events") }
                    ForEach(here, id: \.kind) { event in Text(event.kind.label) }
                    Text(verbatim: "\(items.prefix { $0.sampleIndex <= index }.count) / \(items.count)")
                        .font(.caption.monospacedDigit())
                }
                .multilineTextAlignment(.center)
                Spacer()
                Button { if let next { select(next) } } label: {
                    Image(systemName: "chevron.forward").frame(width: 44, height: 44)
                }
                .accessibilityLabel("Next event")
                .disabled(next == nil)
            }
            FeatureNote("Markers show where GPS confirmed each event. The maneuver can start earlier.")
        }
    }

    private func select(_ event: RideEvent) {
        selection = Double(event.elapsedMs) / 1000
    }
}

/// Local route by default. Include the precise selection in the thumbnail's subsampling budget.
@MainActor
private struct RideRoutePreview: View {
    let trip: Trip
    let selected: Int

    var body: some View {
        GeometryReader { proxy in
            let indexes = TripThumbnail.subsampleIndices(count: trip.points.count, maxPoints: TripThumbnail.maxPoints - 1)
            let valid = Set(indexes + [selected]).sorted().filter {
                (-90...90).contains(trip.points[$0].lat) && (-180...180).contains(trip.points[$0].lon)
            }
            let route = TripThumbnail.geometry(points: valid.map { trip.points[$0] },
                                               widthPx: Int(proxy.size.width), heightPx: Int(proxy.size.height))
            ZStack {
                Rectangle().fill(Theme.surfaceHigh)
                Path { path in
                    path.addLines(route.polyline.map { CGPoint(x: $0.x, y: $0.y) })
                }
                .stroke(Theme.brand, style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                if let i = valid.firstIndex(of: selected), route.polyline.indices.contains(i) {
                    Circle().fill(Theme.brand).overlay(Circle().stroke(.white, lineWidth: 3))
                        .frame(width: 16, height: 16)
                        .position(x: route.polyline[i].x, y: route.polyline[i].y)
                }
            }
        }
        .frame(height: 154)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .accessibilityHidden(true)
    }
}
