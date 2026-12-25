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
    var samples: [Lab.Path] = []
    var subscriptions: [Lab.Path] = []
    var closes = 0

    func start(_ receive: @escaping @MainActor (Lab.Event) -> Void) {
        starts += 1
        callback = receive
    }
    func emit(_ event: Lab.Event) { callback?(event) }
    func stopScanning() { stops += 1 }
    func inspect(_ id: UUID) { inspections.append(id) }
    func readBatteryLevel() { reads += 1 }
    func readSample(_ path: Lab.Path) { samples.append(path) }
    func listen(_ path: Lab.Path) { subscriptions.append(path) }
    func close() { closes += 1; callback = nil }
}

final class BikeBluetoothLabTests: XCTestCase {
    private func sample(_ name: String = "CFMOTO-LE-AB1234", connectable: Bool = true) -> Lab.Device {
        Lab.Device(id: UUID(), name: name, connectable: connectable)!
    }
    private func profile(_ service: String = "180F", incomplete: Bool = false) -> Lab.Profile {
        .init(kind: .init(service: service), characteristics: 2, readable: 1, canNotify: 1, incomplete: incomplete)
    }
    @MainActor private func connected(readBattery: Bool = false, observe: Bool = false) -> (Lab, BluetoothDouble) {
        let radio = BluetoothDouble(), device = sample()
        let lab = Lab(transport: radio)
        lab.start(condition: .idling, readBattery: readBattery, observeActivity: observe)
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
        XCTAssertEqual(object["schemaVersion"] as? Int, 3)
        XCTAssertEqual(object["battery"] as? String, "received")
        XCTAssertEqual(lab.batteryPercent, 87)
        lab.clear()
        XCTAssertNil(lab.batteryPercent)
        XCTAssertNil(lab.report)
    }
}

extension BikeBluetoothLabTests {
    private typealias Comparison = BikeBluetoothComparison

    private func signal(_ tag: UInt32, read: Bool = true, notify: Bool = false, indicate: Bool = false,
                        service: String = "FFF0", type: String = "FFF1") -> Lab.Channel {
        Lab.Channel(tag: tag, service: service, characteristic: type, readable: read, notify: notify, indicate: indicate)
    }

    private func catalog(_ tag: UInt32, _ channels: [Lab.Channel], incomplete: Bool = false) -> Lab.Profile {
        .init(kind: .shortCode, characteristics: channels.count, readable: channels.filter(\.readable).count,
              canNotify: channels.filter(\.canNotify).count, incomplete: incomplete, tag: tag, channels: channels)
    }

    @MainActor func testActivityRequiresExplicitConsentAndNeverReadsTheIdentityServices() async {
        let (lab, radio) = connected()
        let inventory = [catalog(10, [signal(11), signal(12, read: false, notify: true)])]
        radio.emit(.catalog(inventory, omitted: 0))
        XCTAssertTrue(radio.samples.isEmpty && radio.subscriptions.isEmpty)
        XCTAssertNil(lab.report?.window)
        XCTAssertEqual(lab.phase, .finished)

        let (active, other) = connected(observe: true)
        let excluded = [signal(1, service: "180A", type: "2A25"), signal(2, service: "180F", type: "2A19"),
                        signal(3, service: "1819", type: "2A67"), signal(4, service: "1800", type: "FFF1"),
                        signal(5, type: "2A00"), signal(6, read: false),
                        signal(7, type: "00002A25-0000-1000-8000-00805F9B34FB")]
        other.emit(.catalog([catalog(20, excluded)], omitted: 0))
        XCTAssertEqual(active.report?.window?.seconds, 0)
        XCTAssertEqual(other.reads, 0)
        XCTAssertTrue(other.samples.isEmpty && other.subscriptions.isEmpty)
        XCTAssertEqual(signal(1, service: "181a", type: "2a6e").kind, .temperature)
        XCTAssertEqual(signal(1, service: "1816", type: "2a5b").kind, .cyclingMeasurement)
        XCTAssertEqual(signal(1, service: UUID().uuidString, type: UUID().uuidString).kind, .longCode)
    }

    @MainActor func testDualModeSubscribesImmediatelyAndOnlyCountsConfirmedUpdates() async throws {
        let (lab, radio) = connected(readBattery: true, observe: true)
        let p = Lab.Path(service: 0, entry: 0), q = Lab.Path(service: 0, entry: 1)
        radio.emit(.catalog([catalog(20, [signal(101, notify: true), signal(102, read: false, indicate: true)])], omitted: 0))
        XCTAssertEqual(lab.phase, .observing)
        XCTAssertTrue(radio.samples.isEmpty)
        XCTAssertEqual(radio.subscriptions, [p, q])
        radio.emit(.sample(q, Data([44])))
        radio.emit(.sample(p, Data([55])))
        XCTAssertEqual(radio.subscriptions, [p, q])
        radio.emit(.sample(p, Data([88])))
        radio.emit(.subscription(p, true))
        radio.emit(.subscription(q, true))
        radio.emit(.sample(p, Data([55])))
        radio.emit(.sample(p, Data([22, 23])))
        radio.emit(.sample(.init(service: -1, entry: 99), Data([123])))
        lab.expire()
        let report = try XCTUnwrap(lab.report)
        XCTAssertEqual(report.window?.seconds, 20)
        XCTAssertEqual(report.battery, .unavailable)
        let entries = try XCTUnwrap(report.profiles.first?.channels)
        let stats = try XCTUnwrap(entries[0].activity)
        XCTAssertEqual(stats.reads, 0)
        XCTAssertEqual(stats.updates, 2)
        XCTAssertEqual(stats.changes, 1)
        XCTAssertEqual(stats.minBytes, 1)
        XCTAssertEqual(stats.maxBytes, 2)
        XCTAssertEqual(entries[1].activity?.updates, 0)
        XCTAssertEqual(entries[1].activity?.subscription, .confirmed)
        XCTAssertEqual(entries[1].activity?.errors, 0)
        XCTAssertEqual(radio.closes, 1)
        let roundTrip = try Comparison.read(report.exportJSON())
        XCTAssertEqual(roundTrip.profiles, report.profiles)
    }

    func testBoundedReadPollingNoOverlapAndNoRetryAfterRejection() {
        let p = Lab.Path(service: 0, entry: 0), q = Lab.Path(service: 0, entry: 1)
        var plan = BikeBluetoothActivity(profiles: [catalog(1, [signal(8), signal(9)])])
        XCTAssertEqual(plan.poll(), [.read(p), .read(q)])
        XCTAssertTrue(plan.poll().isEmpty)
        plan.receive(q, data: nil)
        for i in 0..<4 {
            if i > 0 { XCTAssertEqual(plan.poll(), [.read(p)]) }
            plan.receive(p, data: Data([UInt8(i)]))
        }
        XCTAssertTrue(plan.poll().isEmpty)
        XCTAssertEqual(plan.samples, 4)
        XCTAssertEqual(plan.changes, 3)
        XCTAssertEqual(plan.finish().count, 1)
        XCTAssertEqual(plan.profiles[0].channels?[1].activity?.errors, 1)
    }

    @MainActor func testFailuresAndNoResponseDifferFromSilence() async throws {
        let (lab, radio) = connected(observe: true)
        let entries = [signal(1), signal(2), signal(3, read: false, notify: true), signal(4, read: false, notify: true)]
        radio.emit(.catalog([catalog(1, entries)], omitted: 0))
        radio.emit(.sample(.init(service: 0, entry: 0), Data(repeating: 0, count: 513)))
        radio.emit(.subscription(.init(service: 0, entry: 2), false))
        lab.expire()
        let result = try XCTUnwrap(lab.report)
        let stats = try XCTUnwrap(result.profiles.first?.channels).compactMap(\.activity)
        XCTAssertEqual(stats.map(\.errors), [1, 0, 1, 0])
        XCTAssertEqual(stats.map { $0.issue?.kind }, [.invalidValue, .noResponse, .unavailable, .noResponse])
        XCTAssertEqual(stats.map(\.subscription), [.none, .none, .failed, .unconfirmed])
        XCTAssertFalse(lab.canKeepReference)
        XCTAssertNoThrow(try Comparison.read(result.exportJSON()))
    }

    @MainActor func testNotificationAndChannelLimitsAndIncompleteCatalog() async throws {
        let (lab, radio) = connected(observe: true)
        let entries = (0..<10).map { signal(UInt32($0), read: false, notify: true) }
        radio.emit(.catalog([catalog(11, entries), catalog(12, [signal(44)], incomplete: true)], omitted: 0))
        XCTAssertEqual(radio.subscriptions.count, Lab.observationLimit)
        XCTAssertTrue(radio.samples.isEmpty)
        let p = try XCTUnwrap(radio.subscriptions.first)
        radio.emit(.subscription(p, true))
        for _ in 0...Lab.sampleLimit { radio.emit(.sample(p, Data([0]))) }
        lab.expire()
        XCTAssertEqual(lab.report?.outcome, .partial)
        XCTAssertEqual(lab.report?.window?.skipped, 2)
        XCTAssertEqual(lab.samples, Lab.sampleLimit)
        XCTAssertEqual(lab.report?.profiles[0].channels?[0].activity?.capped, true)
        XCTAssertFalse(lab.canKeepReference)
    }

    @MainActor func testCancelAndDisconnectEndTheWindowAndIgnoreLateCallbacks() async throws {
        let (lab, radio) = connected(observe: true)
        radio.emit(.catalog([catalog(1, [signal(2)])], omitted: 0))
        let stale = radio.callback
        let p = try XCTUnwrap(radio.samples.first)
        radio.emit(.sample(p, Data([0])))
        radio.emit(.failure(.disconnected))
        XCTAssertEqual(lab.report?.outcome, .disconnected)
        XCTAssertEqual(lab.samples, 1)
        XCTAssertFalse(lab.canKeepReference)
        XCTAssertNil(radio.callback)
        lab.clear()
        lab.start(condition: .engineOff, readBattery: false)
        radio.emit(.started)
        stale?(.sample(p, Data([20])))
        stale?(.subscription(p, true))
        XCTAssertEqual(lab.phase, .scanning)
        XCTAssertEqual(lab.samples, 0)
        lab.clear()
        XCTAssertNil(lab.report)
    }

    @MainActor func testPairedSamplesRequireSameDeviceAndMatchByTypeNotOrder() async throws {
        for same in [true, false] {
            let (lab, radio) = connected(observe: true)
            let a = catalog(100, [signal(1)]), b = catalog(200, [signal(2)])
            let first = Lab.Path(service: 0, entry: 0), second = Lab.Path(service: 1, entry: 0)
            radio.emit(.catalog([a, b], omitted: 0))
            let secret = Data("private-sample".utf8)
            radio.emit(.sample(first, secret))
            radio.emit(.sample(second, Data([0])))
            lab.expire()
            XCTAssertTrue(lab.canKeepReference)
            let id = try XCTUnwrap(radio.inspections.first)
            lab.keepReference()
            let device = try XCTUnwrap(Lab.Device(id: same ? id : UUID(), name: "CFMOTO-LE-AB1234", connectable: true))
            lab.start(condition: .engineOff, readBattery: false, observeActivity: true)
            radio.emit(.started)
            radio.emit(.found(device))
            lab.choose()
            lab.inspect(device.id)
            radio.emit(.connected)
            radio.emit(.catalog([b, a], omitted: 0))
            radio.emit(.sample(first, Data([1])))
            radio.emit(.sample(second, secret))
            lab.expire()
            let report = try XCTUnwrap(lab.report)
            XCTAssertEqual(report.profiles[0].channels?[0].activity?.differsFromReference, same ? true : nil)
            XCTAssertEqual(report.profiles[1].channels?[0].activity?.differsFromReference, same ? false : nil)
            let bytes = try report.exportJSON()
            let json = String(decoding: bytes, as: UTF8.self)
            for forbidden in [id.uuidString, secret.base64EncodedString(), "private-sample", "FFF0", device.name] {
                XCTAssertFalse(json.contains(forbidden))
            }
            let diff = Comparison(before: try XCTUnwrap(lab.reference), after: try Comparison.read(bytes))
            XCTAssertTrue(diff.countsMatch)
            XCTAssertEqual(diff.rows.count, 2)
            XCTAssertEqual(diff.rows.compactMap(\.activityChanged), [false, false])
            lab.forgetSamples()
            XCTAssertFalse(lab.canKeepReference)
            XCTAssertNil(lab.reference)
        }
    }

    @MainActor func testAmbiguousTypesAreNotPaired() async throws {
        let (lab, radio) = connected(observe: true)
        let duplicate = catalog(100, [signal(1)])
        radio.emit(.catalog([duplicate, duplicate], omitted: 0))
        for path in radio.samples { radio.emit(.sample(path, Data([7]))) }
        lab.expire()
        XCTAssertFalse(lab.canKeepReference)
        let r = try XCTUnwrap(lab.report)
        let diff = Comparison(before: r, after: r)
        XCTAssertEqual(diff.rows.first?.ambiguous, true)
        XCTAssertNil(diff.rows.first?.activityChanged)
    }

    // Synthetic copies of the structure of the two build 12 reports. No owner data.
    private func legacy(_ condition: String, battery: String, count: Int = 2) -> Data {
        let entry = #"{"kind":"other","canNotify":1,"characteristics":2,"incomplete":false,"readable":1}"#
        let items = Array(repeating: entry, count: count).joined(separator: ",")
        return Data("""
            {"format":"roadtrip-ble","schemaVersion":1,"condition":"\(condition)","family":"cfmoto",
             "omittedServices":0,"outcome":"complete","battery":"\(battery)","profiles":[\(items)]}
            """.utf8)
    }

    func testBuild12ComparisonPreservesDuplicatesAndDoesNotInventActivity() throws {
        let a = try Comparison.read(legacy("engineOff", battery: "notRequested"))
        let b = try Comparison.read(legacy("idling", battery: "unavailable"))
        let one = try Comparison.read(legacy("idling", battery: "notRequested", count: 1))
        let diff = Comparison(before: a, after: b)
        XCTAssertTrue(diff.countsMatch)
        XCTAssertTrue(diff.legacy)
        XCTAssertTrue(diff.rows.isEmpty)
        XCTAssertFalse(Comparison(before: a, after: one).countsMatch)
    }

    @MainActor func testActivityAndPropertiesAreComparedSeparately() async throws {
        let (lab, radio) = connected(observe: true)
        radio.emit(.catalog([catalog(5, [signal(6), signal(7)])], omitted: 0))
        for p in radio.samples { radio.emit(.sample(p, Data([1]))) }
        lab.expire()
        let a = try XCTUnwrap(lab.report)
        let (next, other) = connected(observe: true)
        other.emit(.catalog([catalog(5, [signal(7, read: false, notify: true), signal(6)])], omitted: 0))
        other.emit(.sample(.init(service: 0, entry: 1), Data([2, 4])))
        other.emit(.subscription(.init(service: 0, entry: 0), true))
        next.expire()
        let b = try XCTUnwrap(next.report)
        let diff = Comparison(before: a, after: b)
        XCTAssertEqual(diff.rows.filter(\.propertiesChanged).count, 1)
        XCTAssertEqual(diff.rows.compactMap(\.activityChanged), [true])
        let legacyReport = try Comparison.read(legacy("idling", battery: "unavailable"))
        XCTAssertTrue(Comparison(before: a, after: legacyReport).rows.isEmpty)
        let bytes = try a.exportJSON()
        let text = String(decoding: bytes, as: UTF8.self)
        for broken in [text.replacingOccurrences(of: "\"reads\" : 1", with: "\"reads\" : 99"),
                       text.replacingOccurrences(of: "\"changes\" : 0", with: "\"changes\" : -1")] {
            XCTAssertNotEqual(broken, text)
            XCTAssertThrowsError(try Comparison.read(Data(broken.utf8)))
        }
    }

    // The shape of the two 14 s build 13 captures, with synthetic tags only.
    private func build13(_ condition: String, seconds: Int = 14) -> Data {
        let profiles = [10, 20].map { tag in
            """
            {"canNotify":1,"characteristics":2,"incomplete":false,"kind":"longCode","readable":1,"tag":\(tag),
             "channels":[
              {"indicate":false,"kind":"longCode","notify":false,"readable":false,"tag":\(tag+1)},
              {"indicate":false,"kind":"longCode","notify":true,"readable":true,"tag":\(tag+2),
               "activity":{"capped":false,"changes":0,"errors":1,"reads":0,"subscription":"none","updates":0}}]}
            """
        }.joined(separator: ",")
        return Data("""
            {"format":"roadtrip-ble","schemaVersion":2,"condition":"\(condition)","family":"cfmoto",
             "omittedServices":0,"outcome":"disconnected","battery":"unavailable","profiles":[\(profiles)],
             "window":{"seconds":\(seconds),"skipped":0}}
            """.utf8)
    }

    func testBothInterruptedBuild13FilesOpenWithoutInventingAComparisonOrCause() throws {
        let a = try Comparison.read(build13("engineOff"))
        let b = try Comparison.read(build13("idling"))
        XCTAssertEqual(a.window?.seconds, 14)
        XCTAssertNil(a.diagnostics)
        XCTAssertEqual(a.profiles, b.profiles)
        let diff = Comparison(before: a, after: b)
        XCTAssertTrue(diff.countsMatch && diff.interrupted)
        XCTAssertEqual(diff.rows.count, 4)
        XCTAssertEqual(diff.rows.compactMap { $0.before?.activity?.errors }, [1, 1])
        XCTAssertTrue(diff.rows.compactMap(\.activityChanged).isEmpty)
        for n in [-1, 21] {
            XCTAssertThrowsError(try Comparison.read(build13("engineOff", seconds: n)))
        }
        let raw = String(decoding: build13("idling"), as: UTF8.self)
        for (before, after) in [("disconnected", "complete"), ("disconnected", "partial"),
                                (#""skipped":0"#, #""skipped":0,"referenceCondition":"engineOff""#),
                                (#""schemaVersion":2"#, #""schemaVersion":3"#)] {
            let broken = raw.replacingOccurrences(of: before, with: after)
            XCTAssertNotEqual(raw, broken)
            XCTAssertThrowsError(try Comparison.read(Data(broken.utf8)))
        }
    }

    @MainActor func testBuild13TopologyNowRequestsBothSubscriptionsWithoutAnyRead() async throws {
        let (lab, radio) = connected(observe: true)
        let inventory = try Comparison.read(build13("engineOff")).profiles
        radio.emit(.catalog(inventory, omitted: 0))
        let first = Lab.Path(service: 0, entry: 1), second = Lab.Path(service: 1, entry: 1)
        XCTAssertEqual(radio.subscriptions, [first, second])
        XCTAssertTrue(radio.samples.isEmpty)
        radio.emit(.subscription(first, true))
        radio.emit(.sample(first, Data([1, 2])))
        radio.emit(.sample(first, Data([2, 3])))
        let issue = Lab.Diagnostic(.disconnect, error: NSError(domain: "CBErrorDomain", code: 6,
            userInfo: [NSLocalizedDescriptionKey: "private device name"]))
        radio.emit(.diagnostic(issue))
        radio.emit(.failure(.disconnected))
        let report = try XCTUnwrap(lab.report)
        XCTAssertTrue(report.interrupted)
        XCTAssertEqual(lab.samples, 2)
        XCTAssertEqual(lab.changes, 1)
        XCTAssertFalse(lab.canKeepReference)
        XCTAssertNil(report.window?.referenceCondition)
        let data = try report.exportJSON()
        XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("private device name"))
        let imported = try Comparison.read(data)
        XCTAssertEqual(imported.diagnostics, [issue])
        XCTAssertEqual(issue.kind, .bluetooth)
        XCTAssertEqual(issue.code, 6)
        let received = try XCTUnwrap(imported.profiles[0].channels?[1].activity)
        XCTAssertEqual(received.updates, 2)
        XCTAssertEqual(received.subscription, .confirmed)
        let pending = try XCTUnwrap(imported.profiles[1].channels?[1].activity)
        XCTAssertEqual(pending.subscription, .unconfirmed)
        XCTAssertEqual(pending.errors, 0)
        XCTAssertEqual(pending.issue?.kind, .interrupted)
        XCTAssertTrue(Comparison(before: report, after: imported).rows.compactMap(\.activityChanged).isEmpty)
        lab.keepReference()
        XCTAssertNil(lab.reference)
        lab.keepPartialSummary()
        XCTAssertEqual(lab.phase, .idle)
        XCTAssertEqual(lab.reference?.profiles, report.profiles)
        let device = try XCTUnwrap(Lab.Device(id: radio.inspections[0], name: "CFMOTO-A12", connectable: true))
        lab.start(condition: .engineOff, readBattery: false, observeActivity: true)
        radio.emit(.started)
        radio.emit(.found(device))
        lab.choose()
        lab.inspect(device.id)
        radio.emit(.connected)
        radio.emit(.catalog(inventory, omitted: 0))
        radio.emit(.subscription(first, true))
        radio.emit(.sample(first, Data([8])))
        lab.expire()
        XCTAssertNil(lab.report?.window?.referenceCondition)
        XCTAssertNil(lab.report?.diagnostics)
        XCTAssertNil(lab.report?.profiles[0].channels?[1].activity?.differsFromReference)
        lab.clear()
        XCTAssertNil(lab.reference)
    }

    func testPendingSubscriptionIsNeverPolledOrRetriedAfterRejection() {
        var plan = BikeBluetoothActivity(profiles: [catalog(1, [signal(7), signal(8, indicate: true)])])
        let read = Lab.Path(service: 0, entry: 0), dual = Lab.Path(service: 0, entry: 1)
        XCTAssertEqual(plan.poll(), [.subscribe(dual), .read(read)])
        XCTAssertTrue(plan.poll().isEmpty)
        plan.subscribed(dual, success: false)
        plan.subscribed(dual, success: true)
        plan.receive(dual, data: Data([1]))
        XCTAssertTrue(plan.poll().isEmpty)
        XCTAssertTrue(plan.finish(interrupted: true).isEmpty)
        XCTAssertEqual(plan.profiles[0].channels?[0].activity?.issue?.kind, .interrupted)
        XCTAssertEqual(plan.profiles[0].channels?[1].activity?.subscription, .failed)
        XCTAssertEqual(plan.samples, 0)
    }

    @MainActor func testATTFailuresAreLocalToTheirChannelAndSurviveDisconnect() async throws {
        let (lab, radio) = connected(observe: true)
        let inventory = [signal(1, notify: true), signal(2), signal(3, notify: true)]
        radio.emit(.catalog([catalog(10, inventory)], omitted: 0))
        let denied = NSError(domain: "CBATTErrorDomain", code: 5, userInfo: ["private": "do not export"])
        let a = radio.subscriptions[0], b = radio.subscriptions[1]
        radio.emit(.subscription(a, false, issue: .init(.subscribe, error: denied)))
        radio.emit(.sample(radio.samples[0], nil, issue: .init(.read, error: denied)))
        radio.emit(.subscription(b, true))
        radio.emit(.sample(b, nil, issue: .init(.update, error: denied)))
        radio.emit(.sample(b, Data([9])))
        radio.emit(.diagnostic(.init(.disconnect, error: nil)))
        radio.emit(.failure(.disconnected))
        let data = try XCTUnwrap(lab.report).exportJSON()
        XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("do not export"))
        let report = try Comparison.read(data)
        XCTAssertEqual(report.diagnostics?.first?.kind, .noCode)
        XCTAssertNil(report.diagnostics?.first?.code)
        let entries = try XCTUnwrap(report.profiles.first?.channels)
        let issues = entries.compactMap { $0.activity?.issue }
        XCTAssertEqual(issues.map(\.operation), [.subscribe, .read, .update])
        XCTAssertTrue(issues.allSatisfy { $0.kind == .attribute && $0.code == 5 })
        XCTAssertEqual(entries[2].activity?.updates, 1)
        let raw = String(decoding: data, as: UTF8.self)
        let forged = raw.replacingOccurrences(of: "CBATTErrorDomain", with: "other")
        XCTAssertThrowsError(try Comparison.read(Data(forged.utf8)))
    }

    @MainActor func testUnknownErrorDomainAndUserInfoNeverLeaveTheAdapter() async throws {
        let (lab, radio) = connected()
        let secret = NSError(domain: "private-domain", code: 99999, userInfo: [NSLocalizedDescriptionKey: "secret"])
        let issue = Lab.Diagnostic(.services, error: secret)
        radio.emit(.diagnostic(issue))
        radio.emit(.diagnostic(issue))
        radio.emit(.failure(.failed))
        let report = try XCTUnwrap(lab.report)
        XCTAssertEqual(report.diagnostics?.count, 1)
        XCTAssertEqual(issue.kind, .other)
        XCTAssertNil(issue.code)
        let text = String(decoding: try report.exportJSON(), as: UTF8.self)
        for forbidden in ["private-domain", "99999", "secret"] { XCTAssertFalse(text.contains(forbidden)) }
    }

    func testRejectsIncompleteForeignAndOversizedFiles() {
        let text = String(decoding: legacy("engineOff", battery: "notRequested"), as: UTF8.self)
        for (from, to) in [("roadtrip-ble", "opencfmoto-local"), ("complete\"", "partial\""),
                           ("Version\":1", "Version\":3"), ("\"readable\":1", "\"readable\":99"),
                           ("\"characteristics\":2", "\"characteristics\":-1")] {
            XCTAssertThrowsError(try Comparison.read(Data(text.replacingOccurrences(of: from, with: to).utf8)))
        }
        XCTAssertThrowsError(try Comparison.read(Data(repeating: 32, count: Comparison.maxFileBytes + 1)))
        XCTAssertThrowsError(try Comparison.read(legacy("idling", battery: "unavailable", count: 25)))
    }
}
