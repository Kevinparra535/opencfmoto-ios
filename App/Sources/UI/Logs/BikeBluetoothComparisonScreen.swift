// SPDX-License-Identifier: AGPL-3.0-or-later
import SwiftUI
import CoreBluetooth
import UniformTypeIdentifiers
import OpenCfMotoAppModel
import OpenCfMotoCore

extension BikeBluetoothLab.Condition {
    var bleTitle: LocalizedStringKey {
        self == .engineOff ? "Engine off" : "At idle"
    }
}

/// Only fixed descriptions and the allowlisted numeric codes are shown or exported.
private struct BluetoothDiagnosticView: View {
    let issue: BikeBluetoothLab.Diagnostic

    private var operation: LocalizedStringKey {
        switch issue.operation {
        case .connect: return "Bluetooth connection"
        case .services: return "Service discovery"
        case .characteristics: return "Characteristic discovery"
        case .battery: return "Battery read"
        case .read: return "Bluetooth read"
        case .subscribe: return "Bluetooth subscription"
        case .update: return "Bluetooth update"
        case .disconnect: return "Bluetooth disconnection"
        }
    }

    private var reason: LocalizedStringKey {
        switch issue.kind {
        case .interrupted: return "The test ended before a response arrived."
        case .noResponse: return "No response within 20 seconds."
        case .invalidValue: return "Empty or invalid sample."
        case .unavailable: return "The operation was unavailable."
        case .noCode: return "iOS supplied no error code."
        case .other: return "Unrecognized error domain."
        case .bluetooth:
            guard let code = issue.code else { return "iOS supplied no error code." }
            switch code {
            case Int(CBError.Code.connectionTimeout.rawValue): return "Bluetooth connection timed out."
            case Int(CBError.Code.peripheralDisconnected.rawValue): return "iOS reported a lost connection."
            case Int(CBError.Code.operationCancelled.rawValue): return "Bluetooth operation canceled."
            case Int(CBError.Code.notConnected.rawValue): return "The device was not connected."
            case Int(CBError.Code.connectionFailed.rawValue): return "Could not establish a Bluetooth connection."
            default: return "Bluetooth error reported by iOS."
            }
        case .attribute:
            guard let code = issue.code else { return "iOS supplied no error code." }
            switch code {
            case Int(CBATTError.Code.insufficientAuthentication.rawValue): return "Insufficient authentication."
            case Int(CBATTError.Code.insufficientAuthorization.rawValue): return "Insufficient authorization."
            case Int(CBATTError.Code.insufficientEncryption.rawValue): return "Insufficient encryption."
            case Int(CBATTError.Code.readNotPermitted.rawValue): return "Read not permitted."
            case Int(CBATTError.Code.writeNotPermitted.rawValue): return "Write not permitted."
            default: return "Bluetooth attribute error."
            }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(operation).bold()
            Text(reason)
            if let code = issue.code {
                Text(verbatim: "\(issue.kind.rawValue) · \(code)").monospaced()
            }
        }
        .font(.footnote)
        .foregroundStyle(Theme.busy)
    }
}

struct BluetoothReportStatus: View {
    let report: BikeBluetoothLab.Report

    var body: some View {
        if report.interrupted {
            Label("Partial summary. The observation was interrupted.", systemImage: "exclamationmark.triangle")
                .foregroundStyle(Theme.busy)
            if report.schemaVersion == 2 {
                Text("Build 13 did not record the cause of the interruption.").font(.footnote)
            }
        }
        if let diagnostics = report.diagnostics {
            ForEach(diagnostics, id: \.operation) { issue in
                BluetoothDiagnosticView(issue: issue)
            }
        }
    }
}

struct BluetoothChannelView: View {
    let channel: BikeBluetoothLab.Channel

    private var title: LocalizedStringKey {
        switch channel.kind {
        case .batteryLevel: return "Battery level"
        case .temperature: return "Environmental temperature"
        case .pressure: return "Environmental pressure"
        case .humidity: return "Environmental humidity"
        case .cyclingMeasurement: return "Cycling measurement"
        case .locationAndSpeed: return "Location and speed"
        case .shortCode: return "Unrecognized entry · short UUID"
        case .longCode: return "Unrecognized entry · 128-bit UUID"
        case .other: return "Other Bluetooth entry"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).fontWeight(.semibold)
            Text(verbatim: String(format: "%08X", channel.tag)).monospaced()
            if channel.readable { Label("Supports reading", systemImage: "doc.text") }
            if channel.notify { Label("Supports notifications", systemImage: "bell") }
            if channel.indicate { Label("Supports indications", systemImage: "bell.badge") }
            if let a = channel.activity {
                BluetoothCounts(stats: a)
                if let changed = a.differsFromReference {
                    if changed {
                        Text("Last sample differs from reference A").foregroundStyle(Theme.busy)
                    } else {
                        Text("Last sample matches reference A")
                    }
                }
            } else if !channel.eligible {
                Text("Outside the activity test").foregroundStyle(Theme.textSecondary)
            }
        }
        .font(.footnote)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 10))
    }
}

private struct BluetoothCounts: View {
    let stats: BikeBluetoothLab.Activity
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            switch stats.subscription {
            case .confirmed:
                if stats.updates == 0 { Text("Subscribed, no updates received") }
                else { Text("Subscription confirmed") }
            case .failed: Text("Subscription failed").foregroundStyle(Theme.busy)
            case .unconfirmed: Text("Subscription not confirmed").foregroundStyle(Theme.busy)
            case .pending, .none: EmptyView()
            }
            Text("\(stats.reads) reads · \(stats.updates) updates · \(stats.changes) changes")
            if let low = stats.minBytes, let high = stats.maxBytes {
                Text(verbatim: "\(low)–\(high) B")
            }
            if let issue = stats.issue {
                BluetoothDiagnosticView(issue: issue)
            } else if stats.errors > 0 {
                Text("Incomplete observation").foregroundStyle(Theme.busy)
            }
            if stats.capped { Text("Sample limit reached").foregroundStyle(Theme.busy) }
        }
        .font(.footnote.monospacedDigit())
    }
}

@MainActor
struct BikeBluetoothComparisonScreen: View {
    private typealias Comparison = BikeBluetoothComparison
    private typealias Report = BikeBluetoothLab.Report
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var first: Report?
    @State private var second: Report?
    @State private var pickingFirst = true
    @State private var isPicking = false
    @State private var isReading = false
    @State private var failed = false

    init(first: BikeBluetoothLab.Report?, second: BikeBluetoothLab.Report?) {
        _first = State(initialValue: first?.inspectable == true ? first : nil)
        _second = State(initialValue: second?.inspectable == true ? second : nil)
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 14) {
                if model.fuel.canLogNow {
                    Text("Choose two Bluetooth summaries. You can inspect interrupted tests here. Wi-Fi files use a separate comparison.")
                    picker(first, isFirst: true)
                    picker(second, isFirst: false)
                    if isReading { ProgressView() }
                    if let first, let second {
                        results(Comparison(before: first, after: second))
                    }
                } else {
                    Label("Stop the bike to use the lab.", systemImage: "lock.fill")
                }
            }
            .padding(Theme.padding)
        }
        .navigationTitle("Compare Bluetooth tests")
        .navigationBarTitleDisplayMode(.inline)
        .featureScreenChrome()
        .toolbar {
            ToolbarItem(placement: .confirmationAction) { Button("Close") { dismiss() } }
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
            Text("Choose a roadtrip-ble JSON with a complete catalog, version 1, 2 or 3, up to 256 KiB.")
        }
    }

    private func picker(_ report: Report?, isFirst: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if let report {
                Text(report.condition.bleTitle).font(.headline)
                BluetoothReportStatus(report: report)
                Text("\(report.profiles.count) services · \(report.profiles.reduce(0) { $0 + $1.characteristics }) entries")
                if let window = report.window {
                    Text("\(window.seconds) seconds observed")
                    if window.skipped > 0 {
                        Text("\(window.skipped) entries beyond the observation limit").foregroundStyle(Theme.busy)
                    }
                } else {
                    Text("Catalog only").foregroundStyle(Theme.textSecondary)
                }
            }
            Button {
                pickingFirst = isFirst
                isPicking = true
            } label: {
                Label(isFirst ? LocalizedStringKey("Choose A") : LocalizedStringKey("Choose B"), systemImage: "folder")
            }
            .buttonStyle(TonalButtonStyle())
            .disabled(isReading)
        }
        .font(.subheadline.monospacedDigit())
        .cardStyle()
    }

    @ViewBuilder
    private func results(_ diff: Comparison) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Changes from A to B").font(.headline)
            if diff.countsMatch { Text("Service categories and counts match") }
            else { Text("Service categories or counts changed") }
            if diff.differentFamily {
                Text("Different name families. Entries cannot be paired.").foregroundStyle(Theme.busy)
            } else if diff.legacy {
                Text("Build 12 only recorded totals. No samples can be inferred from those files.")
            } else {
                Text("Labels match types on the same installation. Check that both tests used your device. Files compare activity, not actual readings.")
                Text("\(diff.rows.filter { $0.propertiesChanged }.count) entries with different properties")
                if diff.interrupted {
                    Text("Partial counts are shown separately. Activity cannot be compared.").foregroundStyle(Theme.busy)
                } else if diff.rows.contains(where: { $0.activityChanged != nil }) {
                    Text("\(diff.rows.filter { $0.activityChanged == true }.count) entries with different activity")
                } else {
                    Text("No comparable activity").foregroundStyle(Theme.textSecondary)
                }
            }
        }
        .font(.subheadline)
        .cardStyle()
        ForEach(diff.rows) { row in
            VStack(alignment: .leading, spacing: 5) {
                Text(verbatim: row.id).font(.subheadline.monospaced())
                if row.ambiguous {
                    Text("Repeated type. No individual match.").foregroundStyle(Theme.busy)
                } else {
                    if row.before == nil { Text("Only in B") }
                    if row.after == nil { Text("Only in A") }
                    if row.propertiesChanged { Text("Properties changed") }
                    if let changed = row.activityChanged {
                        if changed { Text("Activity changed").foregroundStyle(Theme.busy) }
                        else { Text("Activity counts and sizes match") }
                    } else if row.before != nil && row.after != nil {
                        Text("No comparable activity").foregroundStyle(Theme.textSecondary)
                    }
                    if let a = row.before?.activity {
                        Text(verbatim: "A").bold()
                        BluetoothCounts(stats: a)
                    }
                    if let b = row.after?.activity {
                        Text(verbatim: "B").bold()
                        BluetoothCounts(stats: b)
                    }
                }
            }
            .font(.footnote)
            .frame(maxWidth: .infinity, alignment: .leading)
            .cardStyle()
        }
    }

    private func read(_ url: URL, asFirst: Bool) {
        guard model.fuel.canLogNow, !isReading else { return }
        isReading = true
        Task {
            defer { isReading = false }
            do {
                let data = try await FeatureFileReader.read(url, maxBytes: Comparison.maxFileBytes)
                let result = try await Task.detached(priority: .userInitiated) { try Comparison.read(data) }.value
                guard model.fuel.canLogNow else { return }
                if asFirst { first = result } else { second = result }
            } catch {
                failed = true
            }
        }
    }
}
