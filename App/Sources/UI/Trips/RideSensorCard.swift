// SPDX-License-Identifier: AGPL-3.0-or-later
import SwiftUI
import OpenCfMotoAppModel

@MainActor
struct RideSensorCard: View {
    @Environment(AppModel.self) private var model
    @State private var expanded = false

    var body: some View {
        let motion = model.trips.motion
        DisclosureGroup(isExpanded: $expanded) {
            VStack(alignment: .leading, spacing: 12) {
                Text("With the bike stationary and upright, secure the iPhone facing you. Hold it still for two seconds. Recalibrate if you move the mount.")
                switch motion.phase {
                case .calibrating:
                    ProgressView("Keep the bike upright and still…")
                case .ready:
                    Text("Ready for one recording. Start within 10 minutes.")
                case .recording:
                    Text("Saving phone readings with GPS when available.")
                case .unstable:
                    Text("Could not calibrate. Check the angle, stop moving and try again.")
                case .unavailable:
                    Text("Motion data unavailable. You can still record with GPS.")
                case .off:
                    Text("Optional. Without calibration the ride uses GPS only.")
                }
                if motion.phase == .recording || motion.phase == .calibrating || motion.phase == .ready {
                    Button("Turn off motion for this ride") { motion.disable() }
                        .buttonStyle(.borderless)
                } else {
                    Button("Calibrate mounted iPhone") { motion.calibrate() }
                        .buttonStyle(TonalButtonStyle())
                        .disabled(!model.fuel.canLogNow)
                }
                Divider()
                Label("Start with Bluetooth", systemImage: "bolt.fill").font(.headline)
                Text("In Shortcuts, create a Bluetooth automation for your bike and select Start RoadTrip ride. Use End RoadTrip ride to stop it. The iPhone may need to be unlocked. No dash projection required.")
            }
            .font(.subheadline)
            .padding(.vertical, 10)
        } label: {
            Label {
                switch motion.phase {
                case .ready: Text("iPhone calibrated")
                case .recording: Text("iPhone sensors active")
                default: Text("iPhone sensors and shortcuts")
                }
            } icon: {
                Image(systemName: "gyroscope")
            }
        }
    }
}
