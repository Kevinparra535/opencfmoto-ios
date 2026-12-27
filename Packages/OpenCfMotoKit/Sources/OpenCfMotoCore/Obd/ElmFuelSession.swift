// SPDX-License-Identifier: AGPL-3.0-or-later
// The fuel level from an ELM327-type adapter on the bike's diagnostic connector (docs/spec/app-features.md §15.13).
//
// Why an adapter: the MotoPlay link carries no fuel level known so far, and the bike's own Bluetooth only takes orders
// (its telemetry travels through the maker's cloud). The diagnostic connector is the direct way. READ ONLY: the
// session sends the adapter's own settings (AT…) and standard «show current data» requests (mode 01), nothing else.
//
// Two ways, tried in order:
// 1. The standard request 01 2F (fuel tank level input, A × 100 ÷ 255), when the engine computer says it answers it
//    (the bit maps of 01 00 and 01 20).
// 2. Listening, without asking, to the bike's own broadcast 0x153, whose first byte is the level in % on a 450MT
//    according to public notes of its CAN bus (CREDITS.md). Unverified: the rider compares it with the dash
//    before the app uses it.
//
// Pure: the caller sends what `Step.send` says (the adapter ends its answer with «>»), hands back the answer or a
// timeout, and waits when told to. The level is the median of the last 5 readings (petrol moves about).

import Foundation

/// Bytes from the adapter, cut into answers at its prompt «>».
public struct ElmBuffer: Sendable {
    /// An adapter that never prompts must not grow this for ever.
    static let maxBytes = 8_192
    private var text = ""
    public init() {}

    public mutating func add(_ data: Data) -> [String] {
        // NUL bytes are noise on some clones.
        text += String(decoding: data.filter { $0 != 0 }, as: UTF8.self)
        var out: [String] = []
        while let end = text.firstIndex(of: ">") {
            out.append(String(text[..<end]))
            text = String(text[text.index(after: end)...])
        }
        if text.utf8.count > Self.maxBytes { text = String(text.suffix(Self.maxBytes / 2)) }
        return out
    }

    /// What came since the last prompt (a listening adapter does not prompt).
    public var pending: String { text }
    public mutating func clear() { text = "" }
}

public enum ElmReply {
    /// The payload of a mode 01 answer: the bytes after «41 <pid>». nil: no such answer in the text.
    public static func data(_ reply: String, pid: UInt8) -> [UInt8]? {
        let want = "41" + hex(pid)
        for line in lines(reply) {
            // With several computers answering, or with a length line first, the answer is still a line of its own.
            guard let r = line.range(of: want), line.distance(from: line.startIndex, to: r.lowerBound) % 2 == 0 else { continue }
            let bytes = self.bytes(String(line[r.upperBound...]))
            if !bytes.isEmpty { return bytes }
        }
        return nil
    }

    /// The data bytes of the CAN frames with this 11-bit id (headers on, spaces off).
    public static func frames(_ text: String, id: UInt16) -> [[UInt8]] {
        let want = String(format: "%03X", id)
        return lines(text).compactMap { l in
            guard l.hasPrefix(want) else { return nil }
            let b = bytes(String(l.dropFirst(3)))
            return b.isEmpty ? nil : b
        }
    }

    /// Whether PID `pid` is in the bit map answered to 0100 / 0120 / … (`base`).
    public static func supports(_ pid: UInt8, base: UInt8, map: [UInt8]) -> Bool {
        guard pid > base, map.count >= 4 else { return false }
        let bit = Int(pid - base) - 1
        guard bit < 32 else { return false }
        return map[bit / 8] & (0x80 >> UInt8(bit % 8)) != 0
    }

    static func lines(_ s: String) -> [String] {
        s.uppercased().split(whereSeparator: { $0 == "\r" || $0 == "\n" })
            .map { $0.replacingOccurrences(of: " ", with: "") }
            .filter { !$0.isEmpty }
    }

    /// Pairs of hex digits up to the first thing that is not one.
    static func bytes(_ s: String) -> [UInt8] {
        var out: [UInt8] = [], high: UInt8?
        for c in s.utf8 {
            let v: UInt8
            switch c {
            case 0x30 ... 0x39: v = c - 0x30
            case 0x41 ... 0x46: v = c - 0x41 + 10
            default: return out
            }
            if let h = high { out.append(h << 4 | v); high = nil } else { high = v }
        }
        return out
    }

    static func hex(_ b: UInt8) -> String { String(format: "%02X", b) }
}

public struct ElmFuelSession: Sendable {
    public enum Method: String, Sendable, Equatable { case standard, broadcast }

    public enum Step: Sendable, Equatable {
        /// Send this line (with a carriage return) and hand back the answer; give up after `timeout` seconds.
        case send(String, timeout: TimeInterval)
        /// Send it and listen that long: the adapter streams without a prompt. Then hand back what came
        /// (`listened`); the next step stops it.
        case listen(String, seconds: TimeInterval)
        /// Nothing to do for so long, then `resume()`.
        case wait(TimeInterval)
        /// The bike's ignition seems off (or the adapter is not seated); `resume()` after a while tries again.
        case noBike(retry: TimeInterval)
        /// Neither way gives a level on this bike.
        case unsupported
    }

    /// The bike's own broadcast with the level.
    public static let broadcastId: UInt16 = 0x153
    public static let pollEvery: TimeInterval = 15
    static let setUp = ["ATZ", "ATE0", "ATL0", "ATS0", "ATH0", "ATAT1", "ATSP6"]
    static let medianOf = 5

    private enum Stage: Sendable, Equatable {
        case setUp(Int)
        case support0, support20
        /// The protocol was set to «find it yourself» after CAN 500 kbit/s got no answer.
        case autoProtocol
        case poll
        case headers, filter, listen, stop
        case idle, done
    }

    private var stage: Stage = .setUp(0)
    private var triedAuto = false
    private var readings: [Double] = []
    /// Listening came up empty this many times in a row.
    private var silent = 0
    public private(set) var method: Method?
    /// The bike answered at least once.
    public private(set) var isBikeThere = false

    public init() {}

    /// 0…100 % of the tank; nil until there is a reading.
    public var level: Double? {
        guard !readings.isEmpty else { return nil }
        let s = readings.sorted()
        return s[s.count / 2]
    }

    public mutating func start() -> Step {
        self = ElmFuelSession()
        return command(Self.setUp[0])
    }

    /// The adapter's answer; nil = it did not answer in time.
    public mutating func answered(_ reply: String?) -> Step {
        switch stage {
        case let .setUp(i):
            // A clone may refuse one setting (ATAT1); none is worth stopping for.
            guard i + 1 < Self.setUp.count else {
                stage = .support0
                return command("0100")
            }
            stage = .setUp(i + 1)
            return command(Self.setUp[i + 1])
        case .support0:
            guard let map = reply.flatMap({ ElmReply.data($0, pid: 0x00) }) else {
                if !triedAuto {
                    triedAuto = true
                    stage = .autoProtocol
                    return command("ATSP0")
                }
                return askListening()
            }
            isBikeThere = true
            guard ElmReply.supports(0x20, base: 0x00, map: map) else { return askListening() }
            stage = .support20
            return command("0120")
        case .autoProtocol:
            stage = .support0
            return command("0100")
        case .support20:
            guard let map = reply.flatMap({ ElmReply.data($0, pid: 0x20) }), ElmReply.supports(0x2F, base: 0x20, map: map) else {
                return askListening()
            }
            method = .standard
            stage = .poll
            return command("012F")
        case .poll:
            stage = .idle
            guard let a = reply.flatMap({ ElmReply.data($0, pid: 0x2F) })?.first else { return .noBike(retry: Self.pollEvery * 2) }
            note(Double(a) * 100 / 255)
            return .wait(Self.pollEvery)
        case .headers:
            stage = .filter
            return command(String(format: "ATCRA%03X", Self.broadcastId))
        case .filter:
            stage = .listen
            return .listen("ATMA", seconds: 2)
        case .stop:
            stage = .idle
            guard silent == 0 else {
                if method == nil, isBikeThere {
                    stage = .done
                    return .unsupported
                }
                return .noBike(retry: Self.pollEvery * 2)
            }
            return .wait(Self.pollEvery)
        case .listen, .idle, .done:
            return .wait(Self.pollEvery)
        }
    }

    /// What the adapter streamed while listening.
    public mutating func listened(_ text: String) -> Step {
        guard stage == .listen else { return .wait(Self.pollEvery) }
        // The unused values of a byte (over 100 %) mean «not ready».
        if let level = ElmReply.frames(text, id: Self.broadcastId).last?.first, level <= 100 {
            method = .broadcast
            isBikeThere = true
            silent = 0
            note(Double(level))
        } else {
            silent += 1
        }
        stage = .stop
        // Any character stops the stream.
        return command("")
    }

    /// After `.wait` / `.noBike`.
    public mutating func resume() -> Step {
        guard stage != .done else { return .unsupported }
        switch method {
        case .standard:
            stage = .poll
            return command("012F")
        case .broadcast:
            stage = .listen
            return .listen("ATMA", seconds: 2)
        case nil:
            // The bike was off: everything again.
            triedAuto = false
            stage = .setUp(Self.setUp.count - 1)
            return command(Self.setUp[Self.setUp.count - 1])
        }
    }

    private mutating func askListening() -> Step {
        stage = .headers
        return command("ATH1")
    }

    private mutating func note(_ percent: Double) {
        readings.append(min(100, max(0, percent)))
        if readings.count > Self.medianOf { readings.removeFirst() }
    }

    private func command(_ s: String) -> Step {
        // A reset takes a second; finding the protocol up to several.
        .send(s, timeout: s == "ATZ" ? 4 : s.hasPrefix("01") ? 8 : 2)
    }
}

/// Which nearby Bluetooth LE devices look like a diagnostic adapter, and how to talk to them.
public enum ElmBluetooth {
    /// A serial link over GATT: the service and its two characteristics (they may be the same one).
    public struct Link: Sendable, Equatable {
        public var service: String
        public var notify: String
        public var write: String
    }

    public static let links = [
        Link(service: "FFF0", notify: "FFF1", write: "FFF2"),
        Link(service: "FFE0", notify: "FFE1", write: "FFE1"),
        Link(service: "18F0", notify: "2AF0", write: "2AF1"),
        Link(service: "E7810A71-73AE-499D-8C15-FAA9AEF0C3F2", notify: "BEF8D6C9-9C21-4C9E-B632-BD58C1009F9F",
             write: "BEF8D6C9-9C21-4C9E-B632-BD58C1009F9F"),
    ]
    /// Bytes per write: the smallest packet every adapter takes.
    public static let chunk = 20

    public static func looksLikeAdapter(name: String?, services: [String]) -> Bool {
        if services.contains(where: { s in links.contains { $0.service == s.uppercased() } }) { return true }
        guard let n = name?.uppercased() else { return false }
        return ["OBD", "ELM", "VLINK", "V-LINK", "VGATE", "ICAR", "VEEPEAK", "LELINK", "CARISTA", "KONNWEI", "KW9"].contains { n.contains($0) }
    }
}
