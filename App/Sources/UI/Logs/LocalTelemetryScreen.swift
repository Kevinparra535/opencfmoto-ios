// SPDX-License-Identifier: AGPL-3.0-or-later
import SwiftUI
import CoreTransferable
import UniformTypeIdentifiers
import OpenCfMotoCore
import OpenCfMotoAppModel

/// The system asks for the aggregate JSON only when the rider chooses a share destination.
private struct LabExport: Transferable {
    let snapshot: LocalTelemetryLab.Snapshot

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .json) { (item: LabExport) in
            try item.snapshot.exportJSON()
        }
        .suggestedFileName("opencfmoto-local.json")
    }
}

@MainActor
struct LocalTelemetryScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    private let lab: LocalTelemetryLab
    @State private var report: LocalTelemetryLab.Snapshot
    @State private var confirmClear = false
    @State private var window: LocalTelemetryLab.Window = .quick
    @State private var condition: LocalTelemetryLab.Condition = .unspecified

    init(lab: LocalTelemetryLab) {
        self.lab = lab
        _report = State(initialValue: lab.snapshot())
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                if model.fuel.canLogNow {
                    controls
                    if !report.isRecording {
                        NavigationLink {
                            BikeBluetoothScreen()
                        } label: {
                            Label("Bike Bluetooth", systemImage: "antenna.radiowaves.left.and.right")
                        }
                        .buttonStyle(TonalButtonStyle())
                        NavigationLink {
                            TelemetryComparisonScreen(capture: report.frameCount > 0 ? report : nil)
                        } label: {
                            Label("Compare captures", systemImage: "arrow.left.arrow.right")
                        }
                        .buttonStyle(TonalButtonStyle())
                    }
                    if report.frameCount > 0 {
                        candidates
                        fieldNames
                        coverage
                        timeline
                        inventory
                    }
                } else {
                    Label("Stop the bike to use the lab.", systemImage: "lock.fill")
                    if report.isRecording { stopButton }
                }
            }
            .padding(Theme.padding)
        }
        .navigationTitle("Local telemetry")
        .navigationBarTitleDisplayMode(.inline)
        .featureScreenChrome()
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Close") { dismiss() }
            }
        }
        .confirmationDialog("Clear this capture?", isPresented: $confirmClear, titleVisibility: .visible) {
            Button("Clear", role: .destructive) {
                lab.clear()
                report = lab.snapshot()
            }
            Button("Cancel", role: .cancel) {}
        }
        .task {
            // Only sample the bounded inventory while the sheet is visible. The connection owns it.
            while !Task.isCancelled {
                report = lab.snapshot()
                do { try await Task.sleep(for: .seconds(1)) } catch { return }
            }
        }
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("MotoPlay · Wi-Fi", systemImage: "wifi")
                .font(.headline)
            if report.isRecording {
                ProgressView(value: Double(report.elapsedSeconds), total: Double(report.limitSeconds))
                    .tint(Theme.live)
                Text("Listening · \(report.elapsedSeconds) s / \(report.limitSeconds) s")
                    .font(.headline.monospacedDigit())
                if report.frameCount == 0 {
                    Text("Waiting for messages. Close this sheet and connect to the dash as usual.")
                }
                stopButton
            } else if let reason = report.endReason {
                Text("Capture ended · \(report.elapsedSeconds) s")
                    .font(.headline.monospacedDigit())
                switch reason {
                case .manual: Text("Stopped manually")
                case .sessionEnded: Text("MotoPlay session ended")
                case .timeLimit: Text("Time limit reached")
                }
                if report.frameCount == 0 {
                    Text("No messages received. Check the MotoPlay connection and try again.")
                } else {
                    ShareLink(item: LabExport(snapshot: report), preview: SharePreview("Local telemetry")) {
                        Label("Share summary (JSON)", systemImage: "square.and.arrow.up")
                    }
                    .buttonStyle(TonalButtonStyle())
                    Text("The summary excludes readings, message bodies and bike identifiers.")
                        .font(.footnote)
                        .foregroundStyle(Theme.textSecondary)
                }
                Button("Clear capture", role: .destructive) { confirmClear = true }
                    .frame(minHeight: 44)
            } else {
                Text("With the bike parked, start here and connect to MotoPlay. The lab only listens to messages the dash sends to this app.")
                Picker("Capture length", selection: $window) {
                    ForEach(LocalTelemetryLab.Window.allCases, id: \.self) { length in
                        Text("\(length.rawValue) min").tag(length)
                    }
                }
                .pickerStyle(.segmented)
                Picker("Test condition", selection: $condition) {
                    ForEach(LocalTelemetryLab.Condition.allCases, id: \.self) { test in
                        Text(test.labTitle).tag(test)
                    }
                }
                .pickerStyle(.menu)
                Button {
                    guard model.fuel.canLogNow else { return }
                    lab.start(window: window, condition: condition)
                    report = lab.snapshot()
                } label: {
                    Label("Start capture", systemImage: "play.fill")
                }
                .buttonStyle(PrimaryButtonStyle())
            }
            if report.isRecording || report.endReason != nil {
                LabeledContent("Test condition") { Text(report.condition.labTitle) }
                    .font(.subheadline)
            }
            Text("You can close this screen. Capture ends at the time limit or when the session ends. Save the summary before clearing it or quitting the app.")
                .font(.footnote)
                .foregroundStyle(Theme.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle()
    }

    private var stopButton: some View {
        Button("Stop capture") {
            lab.stop()
            report = lab.snapshot()
        }
        .buttonStyle(StopButtonStyle())
    }

    private var candidates: some View {
        let matches = report.groups.filter { !$0.candidates.isEmpty }
        return VStack(alignment: .leading, spacing: 10) {
            Label("Possible readings", systemImage: "waveform.path.ecg")
                .font(.headline)
            if matches.isEmpty {
                if report.framesWithBody == 0 {
                    Text("All received messages had empty bodies.")
                } else if report.coverage.inspectedJSON == 0 {
                    Text("No eligible JSON object was available to check for readings.")
                } else {
                    Text("The inspected messages contained no recognized readings.")
                }
            } else {
                Text("Unverified. Compare the last sample with the dash. These values never affect speed or range.")
                    .foregroundStyle(Theme.busy)
                ForEach(matches) { group in
                    Text(verbatim: group.id)
                        .font(.caption.monospaced())
                        .foregroundStyle(Theme.textSecondary)
                    ForEach(group.candidates, id: \.signal) { field in
                        VStack(alignment: .leading, spacing: 2) {
                            LabeledContent {
                                Text(field.lastValue, format: .number.precision(.fractionLength(0...2)))
                                    .monospacedDigit()
                            } label: {
                                Text(verbatim: field.signal.rawValue)
                            }
                            Text("Last sample at \(field.lastSecond) s · \(field.occurrences) total")
                                .font(.caption)
                                .foregroundStyle(Theme.textSecondary)
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle()
    }

    /// Schema v3: which message carries which field, slow fields (a level) first. Names only, never values.
    private var fieldNames: some View {
        let groups = report.groups.filter { !$0.fields.isEmpty }
        return VStack(alignment: .leading, spacing: 10) {
            Label("Field names", systemImage: "list.bullet.rectangle")
                .font(.headline)
            if groups.isEmpty {
                Text("No field names yet. They appear when the dash sends JSON in a control message.")
                    .foregroundStyle(Theme.textSecondary)
            } else {
                Text("Names, how often they change and a rough span. The values are not saved or shared.")
                    .font(.footnote)
                    .foregroundStyle(Theme.textSecondary)
                ForEach(groups) { group in
                    DisclosureGroup {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(group.fields) { field in
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(verbatim: field.path).font(.caption.monospaced())
                                    Text(fieldLine(field))
                                        .font(.caption2.monospacedDigit())
                                        .foregroundStyle(Theme.textSecondary)
                                }
                            }
                            if group.omittedFields > 0 {
                                Text("\(group.omittedFields) more names past the limit")
                                    .font(.caption2)
                                    .foregroundStyle(Theme.busy)
                            }
                        }
                        .padding(.top, 4)
                    } label: {
                        Text(verbatim: "\(group.name ?? group.id) · \(group.fields.count)")
                            .font(.caption.monospaced())
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle()
    }

    private func fieldLine(_ field: LocalTelemetryLab.Field) -> String {
        let distinct = field.distinct > 16 ? "16+" : String(field.distinct)
        var parts = [field.kind.rawValue, "×\(field.occurrences)",
                     String(localized: "\(field.changes) changes"), String(localized: "\(distinct) values")]
        if let range = field.range { parts.append(range.rawValue) }
        return parts.joined(separator: " · ")
    }

    private var coverage: some View {
        let counts = report.coverage
        return VStack(alignment: .leading, spacing: 10) {
            Text("What the lab checked").font(.headline)
            LabeledContent("Messages with a body", value: String(report.framesWithBody))
            LabeledContent("JSON objects inspected", value: String(counts.inspectedJSON))
            LabeledContent("Messages with possible readings", value: String(report.framesWithCandidates))
            if !report.sawSetup {
                Text("No setup messages seen. Start the next capture before connecting.")
                    .font(.footnote)
                    .foregroundStyle(Theme.busy)
            }
            DisclosureGroup("Other messages") {
                VStack(spacing: 6) {
                    LabeledContent("Empty body", value: String(counts.empty))
                    LabeledContent("Excluded by message type", value: String(counts.excluded))
                    LabeledContent("Over 4 KiB", value: String(counts.oversized))
                    LabeledContent("Possible binary data", value: String(counts.binary))
                    LabeledContent("Other text", value: String(counts.otherText))
                }
                .font(.subheadline)
                .padding(.top, 6)
            }
            if report.omittedFrames > 0 {
                Text("Some messages exceeded the group limit. The analysis is partial.")
                    .font(.footnote)
                    .foregroundStyle(Theme.busy)
            }
        }
        .cardStyle()
    }

    private var timeline: some View {
        DisclosureGroup("Activity by minute") {
            VStack(alignment: .leading, spacing: 8) {
                Text("Only minutes with traffic are shown, starting at the beginning of the capture.")
                    .foregroundStyle(Theme.textSecondary)
                ForEach(report.minutes) { minute in
                    Divider()
                    Text("Minute \(minute.startSecond / 60 + 1) · \(minute.frames) messages")
                        .font(.subheadline.weight(.semibold))
                    Text("\(minute.withBody) with a body · \(minute.inspectedJSON) inspected · \(minute.withCandidates) with possible readings")
                    Text("\(minute.setup) setup · \(minute.projection) projection")
                        .foregroundStyle(Theme.textSecondary)
                }
            }
            .font(.footnote.monospacedDigit())
            .padding(.top, 8)
        }
        .cardStyle()
    }

    private func roleTitle(_ role: LocalTelemetryLab.Role) -> LocalizedStringKey {
        switch role {
        case .setup: return "Connection setup"
        case .keepAlive: return "Keepalive"
        case .projection: return "Projection"
        case .control: return "Control message"
        case .unknown: return "Unclassified"
        }
    }

    private var inventory: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Incoming messages").font(.headline)
            LabeledContent("Received", value: String(report.frameCount))
            LabeledContent("Unclassified", value: String(report.unclassifiedFrames))
            if report.omittedFrames > 0 {
                LabeledContent("Outside the group limit", value: String(report.omittedFrames))
            }
            Text("QUERY_SPEED measures the Wi-Fi link.")
                .font(.footnote)
                .foregroundStyle(Theme.textSecondary)
            ForEach(report.groups) { group in
                Divider()
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 4) {
                        if let name = group.name {
                            Text(verbatim: name)
                        } else {
                            Text("Unclassified").foregroundStyle(Theme.busy)
                        }
                        Text(verbatim: "\(group.id) · \(group.minBytes)–\(group.maxBytes) B")
                            .foregroundStyle(Theme.textSecondary)
                        Text(roleTitle(group.role)).foregroundStyle(Theme.logText)
                        Text("First \(group.firstSecond) s · last \(group.lastSecond) s")
                        if group.maxBytes > 0 {
                            Text("\(group.coverage.inspectedJSON) JSON inspected · \(group.coverage.binary) possibly binary")
                                .foregroundStyle(Theme.textSecondary)
                        }
                    }
                    Spacer()
                    Text(verbatim: "×\(group.count)").foregroundStyle(Theme.logText)
                }
                .font(.caption.monospaced())
                .accessibilityElement(children: .combine)
            }
        }
        .cardStyle()
    }
}
