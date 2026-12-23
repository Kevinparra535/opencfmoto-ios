// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation
import XCTest
@testable import OpenCfMotoCore

final class TelemetryComparisonTests: XCTestCase {
    typealias Summary = TelemetryComparison.Summary

    // Synthetic legacy files. "name" is intentionally untrusted and never displayed.
    private let legacy = """
    {"schemaVersion":1,"elapsedSeconds":60,"frameCount":12,"isRecording":false,
     "omittedFrames":0,"unclassifiedFrames":0,"groups":[
      {"channel":"MEDIA_10920","command":"0x72","name":"unused","count":10,"minBytes":0,"maxBytes":0,"candidates":[]},
      {"channel":"CAR_CTRL","command":"0x10010","count":1,"minBytes":100,"maxBytes":100,"candidates":[]},
      {"channel":"CAR_DATA","command":"0x70000001","count":1,"minBytes":0,"maxBytes":0,"candidates":[]}
     ]}
    """

    func testTwoBuild8CapturesShowOnlyChangesInFrequency() throws {
        let first = try Summary(data: Data(legacy.utf8))
        let second = try Summary(data: Data(legacy.replacingOccurrences(of: "60", with: "120").utf8))
        XCTAssertEqual(first.framesWithBody, 1)
        XCTAssertEqual(first.condition, .unspecified)
        let result = TelemetryComparison(before: first, after: second)
        XCTAssertEqual(result.added + result.missing + result.resized + result.signalChanges, 0)
        let video = try XCTUnwrap(result.rows.first { $0.id == "MEDIA_10920/0x72" })
        XCTAssertEqual(video.before?.perMinute(seconds: first.elapsedSeconds), 10)
        XCTAssertEqual(video.after?.perMinute(seconds: second.elapsedSeconds), 5)
        XCTAssertNil(video.before?.perMinute(seconds: 0))
    }

    func testCompareLegacyWithFreshSummaryAndDetectNewSignalsAndLengths() throws {
        let before = try Summary(data: Data(legacy.utf8))
        let lab = LocalTelemetryLab()
        lab.start(condition: .ride)
        lab.receive(PxcFrame(cmd: PxcCmd.clientInfo, text: #"{"telemetry":{"rpm":1999}}"#), channel: .carCtrl)
        lab.receive(MediaMessage(cmdType: MediaCmd.reqDataNext), port: 10920)
        lab.receive(PxcFrame(cmd: PxcCmd.rvInfo), channel: .carData)
        lab.stop()
        let after = try Summary(data: lab.snapshot().exportJSON())
        XCTAssertEqual(after.schemaVersion, 2)
        XCTAssertEqual(after.condition, .ride)
        XCTAssertEqual(after.framesWithBody, 1)
        let diff = TelemetryComparison(before: before, after: after)
        XCTAssertEqual(diff.added, 1)
        XCTAssertEqual(diff.missing, 1)
        XCTAssertEqual(diff.resized, 1)
        XCTAssertEqual(diff.signalChanges, 1)
        XCTAssertEqual(diff.rows.first { $0.signalsChanged }?.after?.signals, [.rpm])
    }

    func testSizeRangeInAnOldCaptureDoesNotInventABodyCount() throws {
        let mixed = legacy.replacingOccurrences(of: #""count":10,"minBytes":0,"maxBytes":0"#,
                                                with: #""count":10,"minBytes":0,"maxBytes":35"#)
        XCTAssertNil(try Summary(data: Data(mixed.utf8)).framesWithBody)
    }

    func testRejectsUnsupportedFilesUnsafeIdentifiersAndInconsistentCounts() {
        for (old, new) in [(#""schemaVersion":1"#, #""schemaVersion":8"#), ("false", "true"),
                           ("CAR_CTRL", "privateField"), ("0x72", "0x10702"), ("0x72", "SSID"),
                           (#""frameCount":12"#, #""frameCount":-12"#), (#""count":10"#, #""count":11"#),
                           (#""minBytes":100"#, #""minBytes":101"#),
                           (#""channel":"CAR_DATA","command":"0x70000001""#, #""channel":"CAR_CTRL","command":"0x10010""#)] {
            XCTAssertThrowsError(try Summary(data: Data(legacy.replacingOccurrences(of: old, with: new).utf8)))
        }
        XCTAssertThrowsError(try Summary(data: Data(repeating: 32, count: Summary.maxFileBytes + 1)))
        XCTAssertThrowsError(try Summary(data: Data("{}".utf8)))
    }

    func testMaximumDurationAndInventoryRemainImportable() throws {
        let clock = LinkManualClock()
        let lab = LocalTelemetryLab(clock: clock)
        lab.start(window: .longRide)
        let sample = #"{"rpm":1900,"gear":1,"speedKmh":5,"coolantTempC":66,"batteryVoltage":13,"fuelLevelPercent":70}"#
        for minute in 0..<120 {
            clock.set(Double(minute * 60))
            lab.receive(PxcFrame(cmd: 0x88800 + UInt32(minute), text: sample), channel: .carCtrl)
        }
        lab.stop()
        let summary = try Summary(data: lab.snapshot().exportJSON())
        XCTAssertEqual(summary.omittedFrames, 120 - LocalTelemetryLab.groupLimit)
        XCTAssertEqual(summary.groupCount, LocalTelemetryLab.groupLimit)
        XCTAssertEqual(summary.framesWithBody, 120)
        XCTAssertEqual(summary.frameCount, 120)
    }
}
