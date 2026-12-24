// SPDX-License-Identifier: AGPL-3.0-or-later
import SwiftUI
import UniformTypeIdentifiers
import OpenCfMotoCore
import OpenCfMotoAppModel

extension LocalTelemetryLab.Condition {
    var labTitle: LocalizedStringKey {
        switch self {
        case .unspecified: return "Unlabeled"
        case .engineOff: return "Engine off"
        case .idling: return "At idle"
        case .ride: return "On a ride"
        }
    }
}

/// Compare any two saved summaries or use the just-finished session as B. A document is never
/// handed to the link and no imported string is treated as a display name.
@MainActor
struct TelemetryComparisonScreen: View {
    typealias Summary = TelemetryComparison.Summary
    @Environment(AppModel.self) private var model
    let capture: LocalTelemetryLab.Snapshot?
    @State private var first: Summary?
    @State private var second: Summary?
    @State private var pickingFirst = true
    @State private var isPicking = false
    @State private var isReading = false
    @State private var failed = false
    @State private var loadedCurrent = false

    init(capture: LocalTelemetryLab.Snapshot?) { self.capture = capture }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 14) {
                if model.fuel.canLogNow {
                    Text("Open two local JSON summaries, including exports from build 8. A is the reference.")
                        .font(.subheadline).foregroundStyle(Theme.textSecondary)
                    picker(first, isFirst: true)
                    picker(second, isFirst: false)
                    if isReading { ProgressView() }
                    if let first, let second {
                        results(first, second)
                    }
                } else {
                    Label("Stop the bike to use the lab.", systemImage: "lock.fill")
                }
            }
            .padding(Theme.padding)
        }
        .navigationTitle("Compare captures")
        .navigationBarTitleDisplayMode(.inline)
        .featureScreenChrome()
        .task {
            guard !loadedCurrent, let capture else { return }
            loadedCurrent = true
            do { second = try Summary(data: capture.exportJSON()) }
            catch { failed = true }
        }
        .fileImporter(isPresented: $isPicking, allowedContentTypes: [.json], allowsMultipleSelection: false) { result in
            guard case .success(let urls) = result, let url = urls.first else {
                if case .failure = result { failed = true }
                return
            }
            read(url, asFirst: pickingFirst)
        }
        .alert("Could not read the summary", isPresented: $failed) {
            Button("Close", role: .cancel) {}
        } message: {
            Text("Choose a completed local telemetry JSON export (version 1 or 2, up to 512 KiB).")
        }
    }

    private func picker(_ summary: Summary?, isFirst: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if let summary {
                Text(summary.condition.labTitle).font(.headline)
                Text("\(summary.elapsedSeconds) s · \(summary.frameCount) messages · \(summary.groupCount) groups")
                if let bodies = summary.framesWithBody {
                    Text("\(bodies) messages with a body")
                }
            }
            Button {
                pickingFirst = isFirst
                isPicking = true
            } label: {
                Label(isFirst ? LocalizedStringKey("Choose A") : LocalizedStringKey("Choose B"),
                      systemImage: "folder")
            }
            .buttonStyle(TonalButtonStyle())
            .disabled(isReading)
        }
        .font(.subheadline.monospacedDigit())
        .cardStyle()
    }

    @ViewBuilder
    private func results(_ a: Summary, _ b: Summary) -> some View {
        let diff = TelemetryComparison(before: a, after: b)
        VStack(alignment: .leading, spacing: 8) {
            Text("Changes from A to B").font(.headline)
            LabeledContent("Only in B", value: String(diff.added))
            LabeledContent("Only in A", value: String(diff.missing))
            LabeledContent("Different size ranges", value: String(diff.resized))
            LabeledContent("Different candidate fields", value: String(diff.signalChanges))
            if a.schemaVersion != b.schemaVersion {
                Text("The detectors differ between versions. New fields may reflect better detection.")
                    .foregroundStyle(Theme.busy)
            }
            if a.omittedFrames > 0 || b.omittedFrames > 0 {
                Text("Some messages exceeded the group limit. The analysis is partial.")
                    .foregroundStyle(Theme.busy)
            }
            Text("Rates use the full capture time, including connection delays. Equal sizes do not prove equal content.")
                .font(.footnote).foregroundStyle(Theme.textSecondary)
        }
        .cardStyle()
        ForEach(diff.rows) { row in
            VStack(alignment: .leading, spacing: 6) {
                Text(verbatim: row.id).font(.subheadline.monospaced()).foregroundStyle(Theme.logText)
                if row.before == nil { Text("Only in B") }
                if row.after == nil { Text("Only in A") }
                if row.sizesChanged { Text("Size range changed") }
                if row.signalsChanged { Text("Candidate fields changed") }
                if let entry = row.before { line("A", entry: entry, seconds: a.elapsedSeconds) }
                if let entry = row.after { line("B", entry: entry, seconds: b.elapsedSeconds) }
            }
            .font(.footnote.monospacedDigit())
            .frame(maxWidth: .infinity, alignment: .leading)
            .cardStyle()
        }
    }

    private func line(_ side: String, entry: TelemetryComparison.Entry, seconds: Int) -> some View {
        let rate = entry.perMinute(seconds: seconds)?.formatted(.number.precision(.fractionLength(0...1))) ?? "–"
        return VStack(alignment: .leading) {
            Text(verbatim: "\(side)   ×\(entry.count)   \(rate)/min   \(entry.minBytes)–\(entry.maxBytes) B")
            if !entry.signals.isEmpty {
                Text(verbatim: entry.signals.map(\.rawValue).sorted().joined(separator: ", "))
                    .foregroundStyle(Theme.busy)
            }
        }
    }

    private func read(_ url: URL, asFirst: Bool) {
        guard model.fuel.canLogNow, !isReading else { return }
        isReading = true
        Task {
            defer { isReading = false }
            do {
                let bytes = try await FeatureFileReader.read(url, maxBytes: Summary.maxFileBytes)
                let result = try await Task.detached(priority: .userInitiated) { try Summary(data: bytes) }.value
                if asFirst { first = result } else { second = result }
            } catch {
                failed = true
            }
        }
    }
}
