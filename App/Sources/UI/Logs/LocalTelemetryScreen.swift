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

    init(lab: LocalTelemetryLab) {
        self.lab = lab
        _report = State(initialValue: lab.snapshot())
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                if model.fuel.canLogNow {
                    controls
                    if report.frameCount > 0 {
                        candidates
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
                ProgressView(value: Double(report.elapsedSeconds), total: Double(LocalTelemetryLab.duration))
                    .tint(Theme.live)
                Text("Listening · \(report.elapsedSeconds) s / \(LocalTelemetryLab.duration) s")
                    .font(.headline.monospacedDigit())
                if report.frameCount == 0 {
                    Text("Waiting for messages. Close this sheet and connect to the dash as usual.")
                }
                stopButton
            } else if report.frameCount > 0 || report.elapsedSeconds > 0 {
                Text("Capture ended · \(report.elapsedSeconds) s")
                    .font(.headline.monospacedDigit())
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
                Button {
                    lab.start()
                    report = lab.snapshot()
                } label: {
                    Label("Start 5-minute capture", systemImage: "play.fill")
                }
                .buttonStyle(PrimaryButtonStyle())
            }
            Text("Closing this screen keeps the capture running. It stops after 5 minutes or when the session ends. Results stay in memory until cleared or the app quits.")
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
                Text("No matching fields so far. The dash may only send projection messages.")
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
