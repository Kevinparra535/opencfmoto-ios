// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation
import XCTest
@testable import OpenCfMotoCore

final class LocalTelemetryLabTests: XCTestCase {
    private let sample = PxcFrame(cmd: 0x12345, text: #"{"rpm":3179,"gear":3}"#)

    func testOffByDefaultStopFreezesAndClearForgets() {
        let clock = LinkManualClock(41)
        let lab = LocalTelemetryLab(clock: clock)
        lab.receive(sample, channel: .carData)
        let idle = lab.snapshot()
        XCTAssertFalse(idle.isRecording)
        XCTAssertEqual(idle.frameCount, 0)
        lab.start()
        clock.set(51)
        lab.receive(sample, channel: .carData)
        lab.stop()
        let frozen = lab.snapshot()
        XCTAssertEqual(frozen.elapsedSeconds, 10)
        XCTAssertEqual(frozen.frameCount, 1)
        XCTAssertFalse(frozen.isRecording)
        clock.set(66)
        lab.receive(sample, channel: .carCtrl)
        XCTAssertEqual(lab.snapshot(), frozen)
        lab.start()
        XCTAssertTrue(lab.snapshot().groups.isEmpty)
        lab.receive(sample, channel: .carData)
        lab.clear()
        XCTAssertEqual(lab.snapshot(), idle)
    }

    func testTimeoutWithAndWithoutIncomingFrames() {
        let clock = LinkManualClock(200)
        let lab = LocalTelemetryLab(clock: clock)
        lab.start()
        clock.set(499.9)
        lab.receive(sample, channel: nil)
        clock.set(500)
        lab.receive(sample, channel: nil)
        XCTAssertEqual(lab.snapshot().frameCount, 1)
        XCTAssertFalse(lab.snapshot().isRecording)
        lab.start()
        clock.set(2000)
        XCTAssertFalse(lab.snapshot().isRecording)
        XCTAssertEqual(lab.snapshot().elapsedSeconds, 300)
    }

    func testCandidatesArePerChannelAndExcludeValuesFromExport() throws {
        let clock = LinkManualClock()
        let lab = LocalTelemetryLab(clock: clock)
        lab.start()
        lab.receive(sample, channel: .carData)
        clock.set(12)
        let frame = PxcFrame(cmd: sample.cmd, text:
            #"{"rpm":4123,"vin":"privateVIN","ssid":"networkName","pwd":"secretOnly","lat":4.61234,"X":2}"#)
        lab.receive(frame, channel: .carData)
        lab.receive(sample, channel: .carCtrl)
        lab.receive(MediaMessage(cmdType: MediaCmd.touch, token: 87654321, body: frame.payload), port: 10921)
        let report = lab.snapshot()
        XCTAssertEqual(report.frameCount, 4)
        XCTAssertEqual(report.unclassifiedFrames, 3)
        XCTAssertEqual(report.groups.map(\.channel), ["CAR_DATA", "CAR_CTRL", "MEDIA_10921"])
        let group = try XCTUnwrap(report.groups.first)
        XCTAssertEqual(group.count, 2)
        XCTAssertEqual(group.minBytes, sample.payload.count)
        XCTAssertEqual(group.maxBytes, frame.payload.count)
        XCTAssertEqual(group.candidates.map(\.signal), [.rpm, .gear])
        let rpm = try XCTUnwrap(group.candidates.first)
        XCTAssertEqual(rpm.occurrences, 2)
        XCTAssertEqual(rpm.lastValue, 4123)
        XCTAssertEqual(rpm.lastSecond, 12)
        XCTAssertTrue(report.groups.last?.candidates.isEmpty == true)

        let json = String(decoding: try report.exportJSON(), as: UTF8.self)
        XCTAssertTrue(json.contains(#""rpm""#))
        XCTAssertTrue(json.contains("0x12345"))
        for forbidden in ["lastValue", "3179", "4123", "privateVIN", "networkName", "secretOnly", "4.61234",
                          "87654321", "pwd", "ssid", "payload", "token", "vin"] {
            XCTAssertFalse(json.contains(forbidden), forbidden)
        }
    }

    func testNetworkSpeedIdentityConfigurationAndMediaNeverProduceSignals() {
        let lab = LocalTelemetryLab()
        lab.start()
        for cmd in [PxcCmd.querySpeed, PxcCmd.clientInfo, PxcCmd.checkSn, PxcCmd.otaFtpInfo, PxcCmd.logReport,
                    PxcCmd.sockServerInfo, PxcCmd.bluetoothNotify, PxcCmd.voiceGrammarNotify, PxcCmd.naviFeatureNotify] {
            lab.receive(PxcFrame(cmd: cmd, payload: sample.payload), channel: .carCtrl)
        }
        lab.receive(MediaMessage(cmdType: -1, body: sample.payload), port: 10920)
        let report = lab.snapshot()
        XCTAssertEqual(report.unclassifiedFrames, 1)
        XCTAssertEqual(report.groups.last?.command, "0xffff")
        XCTAssertTrue(report.groups.allSatisfy { $0.candidates.isEmpty })
    }

    func testBoundedNumericFieldsAndExcludedPaths() {
        let lab = LocalTelemetryLab()
        lab.start()
        let tooLong = String(repeating: " ", count: LocalTelemetryLab.jsonLimit) + #"{"rpm":900}"#
        for text in ["", "?", "[]", tooLong, #"{"rpm":true,"gear":"1","gps":{"speedKmh":50},"speed":70}"#,
                     #"{"rpm":-1,"gear":1.5,"coolantTempC":181,"batteryVoltage":45,"fuelLevelPercent":101}"#,
                     #"{"rpm":0.1,"gear":12,"speedKmh":-1,"fuelLevelPercent":null,"coolantTempC":"100"}"#] {
            lab.receive(PxcFrame(cmd: PxcCmd.rvInfo, text: text), channel: .carCtrl)
        }
        XCTAssertTrue(lab.snapshot().groups.first?.candidates.isEmpty == true)
        let valid = #"{"rpm":0,"gear":0,"speedKmh":0,"fuelLevelPercent":99.5,"coolantTempC":86,"batteryVoltage":13.2}"#
        lab.receive(PxcFrame(cmd: PxcCmd.rvInfo, text: valid), channel: .carCtrl)
        XCTAssertEqual(lab.snapshot().groups.first?.candidates.map(\.signal), LocalTelemetryLab.Signal.allCases)
    }

    func testGroupLimitDoesNotStopCountingOrUpdatingExistingEntries() {
        let lab = LocalTelemetryLab()
        lab.start()
        for index in 0..<(LocalTelemetryLab.groupLimit + 4) {
            lab.receive(PxcFrame(cmd: UInt32(index)), channel: nil)
        }
        lab.receive(PxcFrame(cmd: 0), channel: nil)
        let result = lab.snapshot()
        XCTAssertEqual(result.groups.count, LocalTelemetryLab.groupLimit)
        XCTAssertEqual(result.omittedFrames, 4)
        XCTAssertEqual(result.groups.first?.count, 2)
        XCTAssertEqual(result.frameCount, result.groups.reduce(0) { $0 + $1.count } + result.omittedFrames)
    }
    func testLongRideBinsAreBoundedAndExpireWithoutTheScreenOpen() {
        for window in LocalTelemetryLab.Window.allCases {
            let clock = LinkManualClock(50)
            let lab = LocalTelemetryLab(clock: clock)
            lab.start(window: window, condition: .ride)
            for i in 0..<window.rawValue {
                clock.set(50 + Double(60 * i))
                for _ in 0..<100 {
                    lab.receive(MediaMessage(cmdType: MediaCmd.reqDataNext), port: 10920)
                }
                lab.receive(sample, channel: .carData)
            }
            clock.set(50 + Double(window.seconds))
            lab.receive(sample, channel: .carData)
            lab.stop(sessionEnded: true)
            let report = lab.snapshot()
            XCTAssertEqual(report.limitSeconds, window.seconds)
            XCTAssertEqual(report.elapsedSeconds, window.seconds)
            XCTAssertEqual(report.condition, .ride)
            XCTAssertEqual(report.endReason, .timeLimit)
            XCTAssertFalse(report.isRecording)
            XCTAssertEqual(report.groups.count, 2)
            XCTAssertEqual(report.minutes.count, window.rawValue)
            XCTAssertEqual(report.minutes.last?.startSecond, window.seconds - 60)
            XCTAssertTrue(report.minutes.allSatisfy {
                $0.projection == 100 && $0.frames == 101 && $0.inspectedJSON == 1 && $0.withCandidates == 1
            })
            XCTAssertEqual(report.frameCount, window.rawValue * 101)
            XCTAssertEqual(report.framesWithBody, window.rawValue)
            XCTAssertEqual(report.groups.first?.firstSecond, 0)
            XCTAssertEqual(report.groups.first?.lastSecond, window.seconds - 60)
            XCTAssertFalse(report.sawSetup)
        }
    }

    func testFiveSetupBodiesAreCountedWithoutTreatingLinkSpeedOrIdentityAsReadings() throws {
        let lab = LocalTelemetryLab()
        lab.start(condition: .engineOff)
        let text = #"{"rpm":1700,"data":{"gear":4},"gps":{"speedKmh":28},"secret":"neverShare"}"#
        for cmd in [PxcCmd.clientInfo, PxcCmd.checkSn, PxcCmd.querySpeed] {
            lab.receive(PxcFrame(cmd: cmd, text: text), channel: .carCtrl)
        }
        lab.receive(MediaMessage(cmdType: MediaCmd.reqConfigCapture, body: Data([0, 4, 0])), port: 10921)
        lab.receive(MediaMessage(cmdType: MediaCmd.reqConfigCaptureExtend, body: Data(text.utf8)), port: 10921)
        lab.receive(MediaMessage(cmdType: MediaCmd.reqDataNext), port: 10920)
        lab.receive(PxcFrame(cmd: PxcCmd.heartbeatAck), channel: .carData)
        lab.stop()
        let report = lab.snapshot()
        XCTAssertTrue(report.sawSetup)
        XCTAssertEqual(report.endReason, .manual)
        XCTAssertEqual(report.frameCount, 7)
        XCTAssertEqual(report.framesWithBody, 5)
        XCTAssertEqual(report.framesWithCandidates, 0)
        XCTAssertEqual(report.coverage.empty, 2)
        XCTAssertEqual(report.coverage.excluded, 3)
        XCTAssertEqual(report.coverage.inspectedJSON, 2)
        XCTAssertEqual(report.minutes.first?.setup, 5)
        let exported = String(decoding: try report.exportJSON(), as: UTF8.self)
        XCTAssertFalse(exported.contains("neverShare"))
        XCTAssertFalse(exported.contains("speedKmh"))
    }

    func testNestedFieldsOnlyInsideRecognizedContainersAndOncePerMessage() throws {
        let lab = LocalTelemetryLab()
        lab.start()
        let json = #"{"data":{"vehicle":{"sensors":[{"rpm":4601,"gear":3},{"gear":3}]}},"token":"hideMe","gps":{"speedKmh":70}}"#
        lab.receive(PxcFrame(cmd: PxcCmd.clientInfo, text: json), channel: .carCtrl)
        lab.receive(MediaMessage(cmdType: MediaCmd.reqConfigCaptureExtend, body: Data(json.utf8)), port: 10921)
        lab.receive(PxcFrame(cmd: PxcCmd.rvInfo, text: #"{"engine":{"rpm":1000},"rpm":2000,"gear":true}"#), channel: nil)
        lab.receive(PxcFrame(cmd: PxcCmd.periodicNotify,
                             text: #"{"data":{"data":{"data":{"data":{"data":{"rpm":450}}}}}}"#), channel: nil)
        lab.receive(PxcFrame(cmd: PxcCmd.checkSn, text: json), channel: .carCtrl)
        let report = lab.snapshot()
        XCTAssertEqual(report.framesWithCandidates, 2)
        XCTAssertEqual(report.groups.flatMap(\.candidates).map(\.signal), [.rpm, .gear, .rpm, .gear])
        XCTAssertTrue(report.groups.flatMap(\.candidates).allSatisfy { $0.occurrences == 1 })
        let export = String(decoding: try report.exportJSON(), as: UTF8.self)
        for forbidden in ["lastValue", "4601", "hideMe", "token", "gps", "speedKmh"] {
            XCTAssertFalse(export.contains(forbidden), forbidden)
        }
    }

    func testInspectionSeparatesBinaryTextExcludedAndOversizedFromJSON() {
        let lab = LocalTelemetryLab()
        lab.start()
        let cmd = PxcCmd.periodicNotify
        for body in [Data(), Data([0xff]), Data([0, 0, 0]), Data("broken".utf8), Data("{}".utf8),
                     Data(repeating: 0x20, count: LocalTelemetryLab.jsonLimit + 1)] {
            lab.receive(PxcFrame(cmd: cmd, payload: body), channel: nil)
        }
        let report = lab.snapshot()
        let c = report.coverage
        XCTAssertEqual(report.groups.first?.coverage, c)
        XCTAssertEqual(c.empty, 1)
        XCTAssertEqual(c.binary, 2)
        XCTAssertEqual(c.otherText, 1)
        XCTAssertEqual(c.inspectedJSON, 1)
        XCTAssertEqual(c.oversized, 1)
        XCTAssertEqual(c.excluded, 0)
        XCTAssertEqual(report.framesWithBody, 5)
    }

    // MARK: Schema v3: field names, never values

    func testFieldNamesCountChangesAndSpansWithoutValues() throws {
        let clock = LinkManualClock()
        let lab = LocalTelemetryLab(clock: clock)
        lab.start(condition: .ride)
        for (second, level, acc, mode) in [(0, 62, true, "sportX"), (30, 62, true, "sportX"), (60, 61, true, "comfortY"),
                                           (90, 60.5, false, "comfortY")] as [(Int, Double, Bool, String)] {
            clock.set(Double(second))
            let text = """
            {"data":{"oilLevel":\(level),"acc":\(acc),"mode":"\(mode)","lat":4.61234,"gps":{"speedKmh":40},
             "deviceId":"abc","a1b2c3d4e5":5,"vin":"privateVIN","odo123456":1,"bars":[{"n":3},{"n":4}],"nothing":null}}
            """
            lab.receive(PxcFrame(cmd: PxcCmd.periodicNotify, text: text), channel: .carData)
        }
        let report = lab.snapshot()
        XCTAssertEqual(report.schemaVersion, 3)
        let group = try XCTUnwrap(report.groups.first)
        XCTAssertEqual(group.fields.map(\.path), ["data.acc", "data.bars.[].n", "data.mode", "data.oilLevel"])
        let level = try XCTUnwrap(group.fields.last)
        XCTAssertEqual(level.kind, .number)
        XCTAssertEqual(level.occurrences, 4)
        XCTAssertEqual(level.changes, 2)
        XCTAssertEqual(level.distinct, 3)
        XCTAssertEqual(level.range, .percent)
        XCTAssertEqual(level.integers, false)
        XCTAssertEqual(level.lastSecond, 90)
        let acc = group.fields[0]
        XCTAssertEqual(acc.kind, .bool)
        XCTAssertEqual(acc.changes, 1)
        XCTAssertNil(acc.range)
        XCTAssertEqual(group.fields[1].range, .small) // the first array item only, once per message
        XCTAssertEqual(group.fields[1].distinct, 1)
        XCTAssertEqual(group.fields[2].kind, .string)
        XCTAssertEqual(group.fields[2].changes, 1)
        XCTAssertEqual(group.fields[2].distinct, 2)

        let json = String(decoding: try report.exportJSON(), as: UTF8.self)
        XCTAssertTrue(json.contains(#""data.oilLevel""#))
        XCTAssertTrue(json.contains("0…100"))
        for forbidden in ["62", "60.5", "61", "sportX", "comfortY", "lat", "4.61234", "gps", "speedKmh", "deviceId", "abc",
                          "a1b2c3d4e5", "vin", "privateVIN", "odo123456", "nothing", "last\"", "seen", "low", "high"] {
            XCTAssertFalse(json.contains(forbidden), forbidden)
        }
    }

    func testFieldNamesFollowTheMessagePolicy() throws {
        let lab = LocalTelemetryLab()
        lab.start()
        let text = #"{"brand":"x","vehicle":{"fuel":40,"engine":{"rpm":900}},"data":{"gear":2}}"#
        lab.receive(PxcFrame(cmd: PxcCmd.clientInfo, text: text), channel: .carCtrl)       // vehicle sections only
        lab.receive(PxcFrame(cmd: PxcCmd.checkSn, text: text), channel: .carCtrl)          // skipped
        lab.receive(PxcFrame(cmd: PxcCmd.naviFeatureNotify, text: text), channel: .carCtrl) // known, skipped
        lab.receive(PxcFrame(cmd: PxcCmd.rvInfo, text: text), channel: .carCtrl)            // the whole body
        lab.receive(MediaMessage(cmdType: MediaCmd.touch, body: Data(text.utf8)), port: 10921)
        let groups = lab.snapshot().groups
        XCTAssertEqual(groups.map(\.fields.count), [2, 0, 0, 4, 0])
        XCTAssertEqual(groups[0].fields.map(\.path), ["vehicle.engine.rpm", "vehicle.fuel"])
        XCTAssertEqual(groups[3].fields.map(\.path), ["brand", "data.gear", "vehicle.engine.rpm", "vehicle.fuel"])
        XCTAssertEqual(groups[3].fields[2].range, .thousand)
    }

    func testFieldLimitsAndTheDistinctCap() throws {
        let clock = LinkManualClock()
        let lab = LocalTelemetryLab(clock: clock)
        lab.start()
        let a = (0..<32).map { "\"a\($0)\":\($0)" }.joined(separator: ",")
        let b = (0..<32).map { "\"b\($0)\":\($0)" }.joined(separator: ",")
        lab.receive(PxcFrame(cmd: PxcCmd.periodicNotify, text: "{\"x\":{\(a)},\"y\":{\(b)}}"), channel: nil)
        for value in 0..<40 {
            clock.set(Double(value))
            lab.receive(PxcFrame(cmd: PxcCmd.rvInfo, text: "{\"rpm\":\(value * 100)}"), channel: nil)
        }
        let groups = lab.snapshot().groups
        XCTAssertEqual(groups[0].fields.count, LocalTelemetryLab.fieldLimit)
        XCTAssertGreaterThan(groups[0].omittedFields, 0)
        let rpm = try XCTUnwrap(groups[1].fields.first)
        XCTAssertEqual(rpm.distinct, LocalTelemetryLab.distinctCap + 1)
        XCTAssertEqual(rpm.changes, 39)
        XCTAssertEqual(rpm.range, .of(min: 0, max: 3900))
        XCTAssertEqual(rpm.integers, true)
    }

    func testFieldNameFilter() {
        typealias Name = LocalTelemetryLab.FieldName
        XCTAssertEqual(Name.words("fuelLevel_2"), ["fuel", "level", "2"])
        XCTAssertEqual(Name.words("speedKmh"), ["speed", "kmh"])
        for ok in ["rpm", "X", "fuelLevelPercent", "acc", "oil_mass", "remainOil", "gear2", "engineState"] {
            XCTAssertTrue(Name.allowed(ok), ok)
        }
        for denied in ["", "2fast", "ID", "deviceID", "phoneNumber", "lat", "gpsSpeed", "user_name", "wifiPwd",
                       "deadbeef12", "odo123456", "día", "a-b", "carVIN", String(repeating: "a", count: 33)] {
            XCTAssertFalse(Name.allowed(denied), denied)
        }
        XCTAssertEqual(LocalTelemetryLab.FieldRange.of(min: 0, max: 1), .flag)
        XCTAssertEqual(LocalTelemetryLab.FieldRange.of(min: 0, max: 100), .percent)
        XCTAssertEqual(LocalTelemetryLab.FieldRange.of(min: 2, max: 250), .byte)
        XCTAssertEqual(LocalTelemetryLab.FieldRange.of(min: -5, max: 20), .negative)
        XCTAssertEqual(LocalTelemetryLab.FieldRange.of(min: 0, max: 1e6), .wider)
    }
}
