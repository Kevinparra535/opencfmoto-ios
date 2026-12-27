// SPDX-License-Identifier: AGPL-3.0-or-later
// A pretended diagnostic adapter for the demo and the screenshots: it answers like a bike whose tank is at 62 %.

import Foundation
import OpenCfMotoCore

@MainActor
public final class DemoObd: ObdTransport {
    private var receive: (@MainActor (ObdModel.Event) -> Void)?

    public init() {}

    public func open(_ receive: @escaping @MainActor (ObdModel.Event) -> Void) {
        self.receive = receive
        receive(.ready)
    }

    public func search() {
        receive?(.found(.init(id: UUID(uuidString: "0B0B0B0B-0000-4000-8000-000000000001") ?? UUID(), name: "OBD BLE")))
    }

    public func connect(_ id: UUID) { receive?(.connected) }

    public func send(_ line: String) {
        let reply: String
        switch line {
        case "0100": reply = "4100BE3EB813"
        case "0120": reply = "412000020000"
        case "012F": reply = "412F9E"
        default: reply = "OK"
        }
        Task { @MainActor [weak self] in self?.receive?(.data(Data((reply + "\r>").utf8))) }
    }

    public func close() { receive = nil }
}
