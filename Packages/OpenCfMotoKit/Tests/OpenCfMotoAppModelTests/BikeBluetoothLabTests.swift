// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation
import XCTest
@testable import OpenCfMotoAppModel

private typealias Lab = BikeBluetoothLab

@MainActor
private final class BluetoothDouble: BikeBluetoothTransport {
    var callback: (@MainActor (Lab.Event) -> Void)?
    var starts = 0
    var stops = 0
    var inspections: [UUID] = []
    var reads = 0
    var closes = 0

    func start(_ receive: @escaping @MainActor (Lab.Event) -> Void) {
        starts += 1
        callback = receive
    }
    func emit(_ event: Lab.Event) { callback?(event) }
    func stopScanning() { stops += 1 }
    func inspect(_ id: UUID) { inspections.append(id) }
    func readBatteryLevel() { reads += 1 }
    func close() { closes += 1; callback = nil }
}

final class BikeBluetoothLabTests: XCTestCase {
    private func sample(_ name: String = "CFMOTO-LE-AB1234", connectable: Bool = true) -> Lab.Device {
        Lab.Device(id: UUID(), name: name, connectable: connectable)!
    }
    private func profile(_ service: String = "180F", incomplete: Bool = false) -> Lab.Profile {
        .init(kind: .init(service: service), characteristics: 2, readable: 1, canNotify: 1, incomplete: incomplete)
    }
    @MainActor private func connected(readBattery: Bool = false) -> (Lab, BluetoothDouble) {
        let radio = BluetoothDouble(), device = sample()
        let lab = Lab(transport: radio)
        lab.start(condition: .idling, readBattery: readBattery)
        radio.emit(.started)
        radio.emit(.found(device))
        lab.choose()
        lab.inspect(device.id)
        radio.emit(.connected)
        return (lab, radio)
    }

    func testOnlyAdvertisedCFMotoNamesAreEligible() {
        XCTAssertEqual(sample("CFMOTO-BE12").family, .cfmoto)
        XCTAssertEqual(sample("cfmoto-le-342abc").family, .cfmotoLE)
        for name in ["", "CFMOTO-", "CFMOTO-LE", "CFMOTO-LE-", "My CFMOTO", "CFMOTO-🚲",
                     "CFMOTO-ABC\n", "CFMOTO-LE-AB_CD", "CFMOTO-" + String(repeating: "A", count: 13)] {
            XCTAssertNil(Lab.Device(id: UUID(), name: name, connectable: true))
        }
    }

    @MainActor func testPermissionIsLazyAndThereIsNoAutomaticSelection() async {
        let radio = BluetoothDouble(), first = sample(), second = sample("CFMOTO-A42B")
        let lab = Lab(transport: radio)
        XCTAssertEqual(radio.starts, 0)
        lab.start(condition: .engineOff, readBattery: false)
        lab.start(condition: .idling, readBattery: true)
        XCTAssertEqual(radio.starts, 1)
        radio.emit(.started)
        radio.emit(.found(first))
        radio.emit(.found(first))
        lab.inspect(first.id)
        radio.emit(.found(second))
        lab.expire()
        XCTAssertEqual(lab.phase, .choosing)
        XCTAssertEqual(lab.choices, [first, second])
        XCTAssertEqual(radio.stops, 1)
        lab.inspect(UUID())
        XCTAssertTrue(radio.inspections.isEmpty)
        lab.inspect(second.id)
        lab.inspect(first.id)
        XCTAssertEqual(radio.inspections, [second.id])
        XCTAssertTrue(lab.choices.isEmpty)
        radio.emit(.connected)
        radio.emit(.catalog([profile()], omitted: 0))
        XCTAssertEqual(lab.report?.family, .cfmoto)
        XCTAssertEqual(lab.report?.condition, .engineOff)
        XCTAssertEqual(lab.report?.battery, .notRequested)
        XCTAssertEqual(radio.reads, 0)
        XCTAssertEqual(radio.closes, 1)
    }

    @MainActor func testNoMatchDiffersFromUnavailableOrPermissionDenied() async {
        let radio = BluetoothDouble(), lab = Lab(transport: radio)
        for reason in [Lab.Outcome.denied, .poweredOff, .unsupported, .unavailable] {
            lab.start(condition: .idling, readBattery: false)
            radio.emit(.failure(reason))
            XCTAssertEqual(lab.report?.outcome, reason)
            XCTAssertNil(radio.callback)
            lab.clear()
        }
        lab.start(condition: .engineOff, readBattery: false)
        radio.emit(.started)
        lab.expire()
        XCTAssertEqual(lab.report?.outcome, .noMatch)
        XCTAssertNil(lab.report?.family)
        XCTAssertTrue(radio.inspections.isEmpty)
    }

    @MainActor func testAdvertisementOnlyAndBoundedChoices() async {
        let radio = BluetoothDouble(), lab = Lab(transport: radio), first = sample(connectable: false)
        lab.start(condition: .engineOff, readBattery: true)
        radio.emit(.started)
        radio.emit(.found(first))
        for _ in 0...Lab.deviceLimit { radio.emit(.found(sample())) }
        XCTAssertEqual(lab.choices.count, Lab.deviceLimit)
        lab.choose()
        lab.inspect(first.id)
        XCTAssertTrue(radio.inspections.isEmpty)
        XCTAssertEqual(lab.report?.outcome, .advertisementOnly)
    }

    @MainActor func testCancellationAndStaleCallbackCannotAffectNextTest() async {
        let (lab, radio) = connected(readBattery: true)
        let stale = radio.callback
        lab.clear()
        XCTAssertNil(radio.callback)
        XCTAssertNil(lab.report)
        lab.start(condition: .engineOff, readBattery: false)
        radio.emit(.started)
        stale?(.failure(.disconnected))
        stale?(.catalog([profile()], omitted: 0))
        radio.emit(.connected)
        radio.emit(.battery(Data([42])))
        XCTAssertEqual(lab.phase, .scanning)
        XCTAssertNil(lab.batteryPercent)
        lab.clear()
        XCTAssertEqual(lab.phase, .idle)
        XCTAssertEqual(radio.closes, 2)
    }

    @MainActor func testEarlyDisconnectAndTimeoutCloseTheConnection() async {
        let (lab, radio) = connected()
        radio.emit(.failure(.disconnected))
        XCTAssertEqual(lab.report?.outcome, .disconnected)
        XCTAssertEqual(radio.closes, 1)
        let (waiting, other) = connected(readBattery: true)
        other.emit(.catalog([profile()], omitted: 0))
        XCTAssertEqual(waiting.phase, .reading)
        waiting.expire()
        XCTAssertEqual(waiting.report?.outcome, .timedOut)
        XCTAssertEqual(waiting.report?.battery, .failed)
        XCTAssertEqual(other.closes, 1)
    }

    @MainActor func testMissingPartialAndAmbiguousServicesCannotTriggerARead() async {
        for (items, skipped, outcome) in [
            ([Lab.Profile](), 0, Lab.Outcome.noServices),
            ([profile("F00D")], 0, .complete),
            ([profile(), profile()], 0, .complete),
            ([profile(incomplete: true)], 0, .partial),
            ([profile()], 2, .partial)
        ] {
            let (lab, radio) = connected(readBattery: true)
            radio.emit(.catalog(items, omitted: skipped))
            XCTAssertEqual(radio.reads, 0)
            XCTAssertEqual(lab.report?.outcome, outcome)
            XCTAssertEqual(lab.report?.omittedServices, skipped)
        }
        let (lab, radio) = connected()
        radio.emit(.catalog(Array(repeating: profile(), count: Lab.serviceLimit + 3), omitted: 0))
        XCTAssertEqual(lab.report?.profiles.count, Lab.serviceLimit)
        XCTAssertEqual(lab.report?.omittedServices, 3)
    }

    func testOnlyTheReadableSIGBatteryLevelIsEligible() {
        XCTAssertTrue(Lab.permitsBatteryRead(service: "180F", characteristic: "2a19", readable: true))
        XCTAssertFalse(Lab.permitsBatteryRead(service: "180F", characteristic: "2A19", readable: false))
        XCTAssertFalse(Lab.permitsBatteryRead(service: "180A", characteristic: "2A19", readable: true))
        XCTAssertFalse(Lab.permitsBatteryRead(service: "180F", characteristic: "2A25", readable: true))
    }

    @MainActor func testValidateBatteryAndDiscardMalformedOrMissingValues() async {
        for value in [Data(), Data([101]), Data([9, 2]), Data([0]), Data([100])] {
            let (lab, radio) = connected(readBattery: true)
            radio.emit(.catalog([profile()], omitted: 0))
            radio.emit(.battery(value))
            let expected = value.count == 1 && value[0] <= 100 ? Int(value[0]) : nil
            XCTAssertEqual(lab.batteryPercent, expected)
            XCTAssertEqual(lab.report?.battery, expected == nil ? .invalid : .received)
            XCTAssertEqual(radio.reads, 1)
            XCTAssertNil(radio.callback)
        }
        let (lab, radio) = connected(readBattery: true)
        radio.emit(.catalog([profile()], omitted: 0))
        radio.emit(.batteryUnavailable)
        XCTAssertEqual(lab.report?.battery, .unavailable)
    }

    @MainActor func testExportIsAllowlistedAndNeverIncludesReadingOrIdentifiers() async throws {
        let (lab, radio) = connected(readBattery: true)
        let privateService = UUID().uuidString
        radio.emit(.catalog([profile(privateService), profile()], omitted: 0))
        radio.emit(.battery(Data([87])))
        let data = try XCTUnwrap(lab.report).exportJSON()
        let text = String(decoding: data, as: UTF8.self)
        for forbidden in ["CFMOTO-LE-AB1234", privateService, try XCTUnwrap(radio.inspections.first).uuidString, "87"] {
            XCTAssertFalse(text.contains(forbidden))
        }
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(Set(object.keys), ["format", "schemaVersion", "condition", "outcome",
                                          "family", "profiles", "omittedServices", "battery"])
        XCTAssertEqual(object["format"] as? String, "roadtrip-ble")
        XCTAssertEqual(object["battery"] as? String, "received")
        XCTAssertEqual(lab.batteryPercent, 87)
        lab.clear()
        XCTAssertNil(lab.batteryPercent)
        XCTAssertNil(lab.report)
    }
}
