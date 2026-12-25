// SPDX-License-Identifier: AGPL-3.0-or-later
import SwiftUI
import CoreTransferable
import UniformTypeIdentifiers
import OpenCfMotoAppModel

private struct BluetoothExport: Transferable {
    let report: BikeBluetoothLab.Report

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .json) { (item: BluetoothExport) in
            try item.report.exportJSON()
        }
        .suggestedFileName("roadtrip-ble.json")
    }
}

@MainActor
struct BikeBluetoothScreen: View {
    private typealias Lab = BikeBluetoothLab
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    @State private var lab = BikeBluetoothLab(transport: BikeBluetoothAdapter())
    @State private var condition: Lab.Condition = .engineOff
    @State private var readBattery = false
    @State private var observeActivity = false
    @State private var comparing = false
    @State private var pending: Lab.Device?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if !model.fuel.canLogNow {
                    Label("Stop the bike to use the lab.", systemImage: "lock.fill")
                } else if let report = lab.report {
                    result(report)
                } else if lab.phase == .idle {
                    setup
                } else {
                    activeTest
                }
                if model.fuel.canLogNow, lab.phase == .idle || lab.phase == .finished {
                    Button { comparing = true } label: {
                        Label("Compare Bluetooth tests", systemImage: "arrow.left.arrow.right")
                    }
                    .buttonStyle(TonalButtonStyle())
                }
            }
            .padding(Theme.padding)
        }
        .navigationTitle("Bike Bluetooth")
        .navigationBarTitleDisplayMode(.inline)
        .featureScreenChrome()
        .sheet(isPresented: $comparing) {
            NavigationStack {
                BikeBluetoothComparisonScreen(first: lab.reference, second: lab.report)
            }
        }
        .alert(item: $pending) { device in
            Alert(title: Text("Is this your bike?"),
                  message: Text(verbatim: device.name),
                  primaryButton: .default(observeActivity ? Text("Observe for 20 seconds") : Text("Check services")) {
                      guard model.fuel.canLogNow, scenePhase == .active else { reset(); return }
                      lab.inspect(device.id)
                  },
                  secondaryButton: .cancel())
        }
        .onChange(of: lab.phase) { _, phase in
            if phase != .choosing { pending = nil }
        }
        .onChange(of: model.fuel.canLogNow) { _, stopped in
            if !stopped { comparing = false; reset() }
        }
        .onChange(of: scenePhase) { _, phase in
            // System permission prompts briefly make the scene inactive. A real background
            // transition always stops the radio. Keep a finished report through the share sheet.
            if phase == .background { lab.forgetSamples() }
            guard lab.phase != .finished else { return }
            if phase == .background || (phase == .inactive && lab.phase != .preparing) { reset() }
        }
        .onDisappear { reset() }
    }

    private func reset() {
        pending = nil
        lab.clear()
        readBattery = false
        observeActivity = false
    }

    private var setup: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("Local Bluetooth test", systemImage: "antenna.radiowaves.left.and.right")
                .font(.headline)
            if let reference = lab.reference {
                if reference.interrupted {
                    Label("Partial summary A saved for this screen", systemImage: "doc.text")
                    Text("Only the counters are kept. This test cannot serve as a sample reference.")
                        .font(.footnote)
                } else {
                    Label("Reference A saved for this screen", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(Theme.live)
                    Text("Keep this screen open. Select the same device to compare the last samples.")
                        .font(.footnote)
                }
                Text(reference.condition.bleTitle)
                Button("Discard reference") { reset() }.buttonStyle(TonalButtonStyle())
            }
            Text("Park the bike and turn on the dash. Keep this screen open. Only Bluetooth LE devices advertising a CFMOTO name appear here.")
            Picker("Test condition", selection: $condition) {
                Text("Engine off").tag(Lab.Condition.engineOff)
                Text("At idle").tag(Lab.Condition.idling)
            }
            .pickerStyle(.segmented)
            Toggle("Observe activity for 20 seconds", isOn: $observeActivity)
            Text("Optional. Subscribe to updates immediately and sample read-only entries. The summary includes counts, sizes, changes and error codes.")
                .font(.footnote)
                .foregroundStyle(Theme.textSecondary)
            Toggle("Read device battery level", isOn: $readBattery)
            Text("Optional. A standard Bluetooth battery percentage belongs to the device. It does not measure tank level or bike voltage.")
                .font(.footnote)
                .foregroundStyle(Theme.textSecondary)
            Button {
                guard model.fuel.canLogNow, scenePhase == .active else { return }
                lab.start(condition: condition, readBattery: readBattery, observeActivity: observeActivity)
            } label: {
                Label("Search for 15 seconds", systemImage: "magnifyingglass")
            }
            .buttonStyle(PrimaryButtonStyle())
            Text("You choose the device. RoadTrip sends no control commands. This test works without MotoPlay or internet.")
                .font(.footnote)
                .foregroundStyle(Theme.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle()
    }

    private var activeTest: some View {
        VStack(alignment: .leading, spacing: 12) {
            if lab.phase == .choosing {
                Text("Choose only your own bike").font(.headline)
                Text("Check the name against the dash. A matching name alone cannot verify a device.")
                    .font(.subheadline)
                ForEach(lab.choices) { device in
                    Button {
                        guard model.fuel.canLogNow, scenePhase == .active else { reset(); return }
                        if device.connectable { pending = device } else { lab.inspect(device.id) }
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(verbatim: device.name).font(.body.monospaced()).privacySensitive()
                            if !device.connectable {
                                Text("Advertisement only").font(.caption)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(TonalButtonStyle())
                }
            } else if lab.phase == .observing {
                Label("Observing Bluetooth activity", systemImage: "waveform.path.ecg").font(.headline)
                ProgressView(value: Double(lab.elapsed), total: Double(Lab.observationSeconds))
                    .tint(Theme.live)
                Text("\(lab.elapsed) s / 20 s · \(lab.samples) samples · \(lab.changes) changes")
                    .monospacedDigit()
                Text("Stay parked and keep this screen open.").font(.footnote)
            } else {
                HStack(spacing: 10) {
                    ProgressView()
                    Text(progress).font(.headline)
                }
                if lab.phase == .scanning, !lab.choices.isEmpty {
                    Button("Choose a device") { lab.choose() }
                        .buttonStyle(TonalButtonStyle())
                }
            }
            Button("Cancel", role: .cancel) { reset() }
                .buttonStyle(StopButtonStyle())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle()
    }

    private var progress: LocalizedStringKey {
        switch lab.phase {
        case .scanning: return "Looking for your CFMOTO…"
        case .connecting: return "Connecting to the selected device…"
        case .discovering: return "Checking Bluetooth services…"
        case .reading: return "Reading the device battery…"
        default: return "Waiting for Bluetooth…"
        }
    }

    @ViewBuilder
    private func result(_ report: Lab.Report) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Bluetooth result", systemImage: "list.clipboard").font(.headline)
            LabeledContent("Test condition") {
                if report.condition == .engineOff { Text("Engine off") } else { Text("At idle") }
            }
            Text(outcome(report.outcome))
            BluetoothReportStatus(report: report)
            if let window = report.window {
                if window.seconds == 0 && report.outcome == .complete {
                    Text("No eligible entries to observe.").foregroundStyle(Theme.busy)
                } else {
                    Text("\(window.seconds) s · \(lab.samples) samples · \(lab.changes) changes")
                        .font(.headline.monospacedDigit())
                    if let baseline = window.referenceCondition {
                        LabeledContent("Reference A") { Text(baseline.bleTitle) }
                    } else if lab.reference?.interrupted == true {
                        Text("Partial counts are shown separately. Activity cannot be compared.").foregroundStyle(Theme.busy)
                    } else if lab.reference != nil {
                        Text("Last samples could not be paired. Check the device and both test results.")
                            .foregroundStyle(Theme.busy)
                    }
                    if window.skipped > 0 {
                        Text("\(window.skipped) entries beyond the observation limit").foregroundStyle(Theme.busy)
                    }
                }
            }
            if let percent = lab.batteryPercent {
                LabeledContent("Bluetooth device battery") { Text(verbatim: "\(percent)%") }
            } else if report.battery != .notRequested {
                Text("No usable standard battery reading.").foregroundStyle(Theme.textSecondary)
            }
            if !report.profiles.isEmpty {
                Text("Readable entries and notifications describe capabilities. They do not confirm any engine data.")
                    .font(.footnote)
                    .foregroundStyle(Theme.textSecondary)
                ForEach(report.profiles.indices, id: \.self) { index in
                    let profile = report.profiles[index]
                    Divider()
                    Text(service(profile.kind)).font(.subheadline.bold())
                    if let tag = profile.tag {
                        Text(verbatim: String(format: "%08X", tag)).font(.caption.monospaced())
                    }
                    if profile.incomplete {
                        Text("Details unavailable").font(.caption)
                    } else {
                        Text("\(profile.characteristics) entries · \(profile.readable) readable · \(profile.canNotify) with notifications")
                            .font(.caption.monospacedDigit())
                        if let channels = profile.channels {
                            ForEach(channels.indices, id: \.self) { entry in
                                BluetoothChannelView(channel: channels[entry])
                            }
                        }
                    }
                }
                if report.omittedServices > 0 {
                    Text("\(report.omittedServices) services beyond the limit").font(.footnote)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle()

        Text("Save before leaving. The JSON contains local labels for Bluetooth types. It omits device names, UUIDs and readings.")
            .font(.footnote)
            .foregroundStyle(Theme.textSecondary)
        ShareLink(item: BluetoothExport(report: report), preview: SharePreview("Bluetooth result")) {
            Label("Share Bluetooth summary (JSON)", systemImage: "square.and.arrow.up")
        }
        .buttonStyle(PrimaryButtonStyle())
        if lab.canKeepReference {
            Button {
                lab.keepReference()
                condition = report.condition == .engineOff ? .idling : .engineOff
            } label: {
                Label("Keep as A and repeat", systemImage: "arrow.triangle.2.circlepath")
            }
            .buttonStyle(TonalButtonStyle())
            Text("Save this JSON first. The last samples stay in memory only for the comparison, until you leave or clear the test.")
                .font(.footnote).foregroundStyle(Theme.textSecondary)
        } else if report.interrupted && report.inspectable {
            Button {
                lab.keepPartialSummary()
                condition = report.condition == .engineOff ? .idling : .engineOff
            } label: {
                Label("Keep partial summary as A and repeat", systemImage: "arrow.triangle.2.circlepath")
            }
            .buttonStyle(TonalButtonStyle())
            Text("Only the counters are kept. This test cannot serve as a sample reference.")
                .font(.footnote).foregroundStyle(Theme.textSecondary)
        }
        Button("Clear Bluetooth test") { reset() }
            .buttonStyle(TonalButtonStyle())
    }

    private func service(_ kind: Lab.Profile.Kind) -> LocalizedStringKey {
        switch kind {
        case .battery: return "Battery service"
        case .deviceInformation: return "Device information"
        case .environmentalSensing: return "Environmental sensing"
        case .cycling: return "Cycling speed and cadence"
        case .navigation: return "Location and navigation"
        case .generic: return "Bluetooth system service"
        case .shortCode: return "Unrecognized service · short UUID"
        case .longCode: return "Unrecognized service · 128-bit UUID"
        case .other: return "Other service"
        }
    }

    private func outcome(_ value: Lab.Outcome) -> LocalizedStringKey {
        switch value {
        case .denied: return "Bluetooth access denied. Check RoadTrip in iPhone Settings."
        case .unsupported: return "This device does not support Bluetooth LE."
        case .poweredOff: return "Turn on Bluetooth and repeat the test."
        case .unavailable: return "Bluetooth changed during the test. Try again."
        case .noMatch: return "No matching announcement. Check the dash and try again. A silent device can still support other connections."
        case .advertisementOnly: return "The device appeared without a connection offer."
        case .timedOut: return "The test timed out. Keep the bike nearby and try again."
        case .failed: return "The connection or service check failed."
        case .disconnected: return "The device disconnected during the test."
        case .noServices: return "Connected. No services were visible to RoadTrip."
        case .partial: return "Connected. Some service details are missing."
        case .complete: return "Bluetooth services checked. The connection is now closed."
        }
    }
}
