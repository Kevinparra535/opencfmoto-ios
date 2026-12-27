// SPDX-License-Identifier: AGPL-3.0-or-later
// The diagnostic adapter: its answers, the two ways to the fuel level, and a bike that is off.
import Foundation
import XCTest
@testable import OpenCfMotoCore

final class ElmFuelSessionTests: XCTestCase {
    /// Plays an adapter: answers each command until the session waits or gives up. Returns the last step.
    private func run(_ s: inout ElmFuelSession, from first: ElmFuelSession.Step, sent: inout [String],
                     stream: String = "", _ answer: (String) -> String?) -> ElmFuelSession.Step {
        var step = first
        for _ in 0 ..< 60 {
            switch step {
            case let .send(c, _):
                sent.append(c)
                step = s.answered(answer(c))
            case let .listen(c, _):
                sent.append(c)
                step = s.listened(stream)
            default:
                return step
            }
        }
        XCTFail("never settles")
        return step
    }

    func testTheStandardWay() {
        var s = ElmFuelSession(), sent: [String] = []
        let end = run(&s, from: s.start(), sent: &sent) { c in
            switch c {
            case "ATZ": return "\r\rELM327 v1.5\r\r"
            case "0100": return "SEARCHING...\r41 00 BE 3E B8 13 \r\r"
            case "0120": return "4120 00 02 00 00\r"
            case "012F": return "412F99\r"
            default: return "OK\r"
            }
        }
        XCTAssertEqual(end, .wait(ElmFuelSession.pollEvery))
        XCTAssertEqual(s.method, .standard)
        XCTAssertEqual(s.level ?? 0, 60, accuracy: 1e-9)
        XCTAssertEqual(sent, ["ATZ", "ATE0", "ATL0", "ATS0", "ATH0", "ATAT1", "ATSP6", "0100", "0120", "012F"])
        // Again later; the middle of the last readings, so that a splash does not count.
        for a in ["FF", "99", "96"] { _ = run(&s, from: s.resume(), sent: &sent) { _ in "412F\(a)" } }
        XCTAssertEqual(s.level ?? 0, 60, accuracy: 1e-9)
        XCTAssertEqual(run(&s, from: s.resume(), sent: &sent) { _ in "NO DATA" }, .noBike(retry: 30), "switched off")
        XCTAssertTrue(sent.allSatisfy { $0.isEmpty || $0.hasPrefix("AT") || $0.hasPrefix("01") }, "nothing but settings and mode 01")
    }

    func testListeningWhenTheComputerHasNoLevel() {
        var s = ElmFuelSession(), sent: [String] = []
        let end = run(&s, from: s.start(), sent: &sent, stream: "1533E00112233\r1533D0011") { c in
            switch c {
            case "0100": return "4100BE3EB811\r"
            case "0120": return "412080000000\r"
            default: return "OK"
            }
        }
        XCTAssertEqual(end, .wait(ElmFuelSession.pollEvery))
        XCTAssertEqual(s.method, .broadcast)
        XCTAssertEqual(s.level, 61)
        XCTAssertEqual(Array(sent.suffix(4)), ["ATH1", "ATCRA153", "ATMA", ""])
        // The next one goes straight to listening.
        sent = []
        _ = run(&s, from: s.resume(), sent: &sent, stream: "1533C00") { _ in "STOPPED" }
        XCTAssertEqual(sent, ["ATMA", ""])
    }

    func testABikeWithNeitherIsSaidSo() {
        var s = ElmFuelSession(), sent: [String] = []
        let end = run(&s, from: s.start(), sent: &sent, stream: "") { $0 == "0100" ? "4100BE3EB810" : "OK" }
        XCTAssertEqual(end, .unsupported)
        XCTAssertEqual(s.resume(), .unsupported)
        XCTAssertNil(s.level)
        // 0xFF is «not ready», not a level.
        var t = ElmFuelSession()
        XCTAssertEqual(run(&t, from: t.start(), sent: &sent, stream: "153FF00") { $0 == "0100" ? "4100BE3EB810" : "OK" }, .unsupported)
    }

    func testIgnitionOffTriesTheOtherProtocolThenWaits() {
        var s = ElmFuelSession(), sent: [String] = []
        let end = run(&s, from: s.start(), sent: &sent) { $0.hasPrefix("01") ? "UNABLE TO CONNECT\r" : "OK" }
        XCTAssertEqual(end, .noBike(retry: 30))
        XCTAssertEqual(sent.filter { $0 == "0100" }.count, 2)
        XCTAssertTrue(sent.contains("ATSP0"))
        // Switched on: everything again, from the protocol.
        sent = []
        let on = run(&s, from: s.resume(), sent: &sent) { c in
            c == "0100" ? "4100BE3EB813" : c == "0120" ? "412000020000" : c == "012F" ? "412F80" : "OK"
        }
        XCTAssertEqual(on, .wait(15))
        XCTAssertEqual(sent.first, "ATSP6")
        XCTAssertEqual(s.level ?? 0, 128 * 100 / 255, accuracy: 1e-9)
        // An adapter that says nothing at all.
        var mute = ElmFuelSession()
        XCTAssertEqual(run(&mute, from: mute.start(), sent: &sent) { _ in nil }, .noBike(retry: 30))
    }

    func testAnswersInTheWild() {
        XCTAssertEqual(ElmReply.data("012F\r41 2F 7F \r", pid: 0x2F), [0x7F], "echo still on")
        XCTAssertEqual(ElmReply.data("41 00 BE 3E B8 13\r41 00 80 00 00 00", pid: 0x00), [0xBE, 0x3E, 0xB8, 0x13], "two computers")
        XCTAssertNil(ElmReply.data("NO DATA", pid: 0x2F))
        XCTAssertNil(ElmReply.data("7F0112", pid: 0x2F))
        XCTAssertNil(ElmReply.data("", pid: 0x2F))
        XCTAssertFalse(ElmReply.supports(0x2F, base: 0x20, map: [0, 2]), "a short map")
        XCTAssertTrue(ElmReply.supports(0x2F, base: 0x20, map: [0, 2, 0, 0]))
        XCTAssertEqual(ElmReply.frames("15 3 4B\r1524B", id: 0x153), [[0x4B]])
    }

    func testTheBufferCutsAtThePromptAcrossPackets() {
        var b = ElmBuffer()
        XCTAssertEqual(b.add(Data("41 2F".utf8)), [])
        XCTAssertEqual(b.add(Data([0x20, 0x37, 0x46, 0x0D, 0x00, 0x3E])), ["41 2F 7F\r"])
        XCTAssertEqual(b.add(Data("OK\r>OK\r>x".utf8)), ["OK\r", "OK\r"])
        XCTAssertEqual(b.pending, "x")
        _ = b.add(Data(repeating: 0x41, count: 20_000))
        XCTAssertLessThanOrEqual(b.pending.count, ElmBuffer.maxBytes)
        b.clear()
        XCTAssertEqual(b.pending, "")
    }

    func testWhichDevicesAreShown() {
        XCTAssertTrue(ElmBluetooth.looksLikeAdapter(name: "OBDII", services: []))
        XCTAssertTrue(ElmBluetooth.looksLikeAdapter(name: "IOS-Vlink", services: []))
        XCTAssertTrue(ElmBluetooth.looksLikeAdapter(name: nil, services: ["fff0"]))
        XCTAssertFalse(ElmBluetooth.looksLikeAdapter(name: "Auriculares", services: ["180F"]))
        XCTAssertFalse(ElmBluetooth.looksLikeAdapter(name: nil, services: []))
    }
}
