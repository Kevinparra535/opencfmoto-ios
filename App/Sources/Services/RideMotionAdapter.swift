// SPDX-License-Identifier: AGPL-3.0-or-later
import CoreMotion
import Foundation
import OpenCfMotoAppModel
import OpenCfMotoCore

@MainActor
final class RideMotionAdapter: RideMotionSensor {
    private let manager = CMMotionManager()

    func start(_ receive: @escaping @MainActor (RideMotionFrame?) -> Void) -> Bool {
        guard manager.isDeviceMotionAvailable else { return false }
        manager.deviceMotionUpdateInterval = 0.1
        manager.startDeviceMotionUpdates(using: .xArbitraryZVertical, to: .main) { data, error in
            // Convert the sample's monotonic timestamp, not the callback time, to the GPS clock.
            let epoch = Date().timeIntervalSince1970 - ProcessInfo.processInfo.systemUptime
            guard error == nil, let data, let ms = Int64(exactly: ((epoch + data.timestamp) * 1000).rounded()) else {
                Task { @MainActor in receive(nil) }
                return
            }
            let g = data.gravity, a = data.userAcceleration, r = data.rotationRate
            let frame = RideMotionFrame(timeMs: ms, gravity: .init(g.x, g.y, g.z),
                                        acceleration: .init(a.x, a.y, a.z), rotation: .init(r.x, r.y, r.z))
            Task { @MainActor in receive(frame) }
        }
        return true
    }

    func stop() { manager.stopDeviceMotionUpdates() }
}
