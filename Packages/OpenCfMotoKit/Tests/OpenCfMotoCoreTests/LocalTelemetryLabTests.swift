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

    func testOnlyBoundedNumericTopLevelFieldsOnEligibleCommands() {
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
}
