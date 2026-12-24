// SPDX-License-Identifier: AGPL-3.0-or-later
// RoadTrip's CPU H.264 encoder (`SoftH264Encoder`, locked iPhone Phase 1): the CAVLC tables are prefix
// codes, the stream passes `H264StreamCheck`, and — when ffmpeg is installed (Linux CI image, a Mac
// with Homebrew) — ffmpeg decodes every picture exactly as the encoder reconstructed it.

import Foundation
import XCTest
@testable import OpenCfMotoCore

final class SoftH264EncoderTests: XCTestCase {
    // MARK: - Tables

    private func assertPrefixCode(_ codes: [(len: Int, val: Int)], _ name: String, file: StaticString = #filePath, line: UInt = #line) {
        let used = codes.filter { $0.len > 0 }
        for (i, a) in used.enumerated() {
            XCTAssertLessThan(a.val, 1 << a.len, "\(name): value wider than its length", file: file, line: line)
            for (j, b) in used.enumerated() where i != j && a.len <= b.len {
                XCTAssertNotEqual(b.val >> (b.len - a.len), a.val, "\(name): \(a) is a prefix of \(b)", file: file, line: line)
            }
        }
        let kraft = used.reduce(0.0) { $0 + pow(2.0, -Double($1.len)) }
        XCTAssertLessThanOrEqual(kraft, 1.0 + 1e-12, "\(name): Kraft sum", file: file, line: line)
    }

    func testEveryCAVLCTableIsAPrefixCode() {
        for t in 0..<3 {
            var codes: [(len: Int, val: Int)] = []
            for tc in 0...16 {
                for t1 in 0...min(3, tc) {
                    let i = tc * 4 + t1
                    codes.append((Int(SoftH264Tables.coeffTokenLength[t][i]), Int(SoftH264Tables.coeffTokenCode[t][i])))
                }
            }
            XCTAssertEqual(codes.filter { $0.len == 0 }.count, 0, "coeff_token table \(t) has a hole")
            assertPrefixCode(codes, "coeff_token \(t)")
        }
        var dc: [(len: Int, val: Int)] = []
        for tc in 0...4 { for t1 in 0...min(3, tc) { dc.append((Int(SoftH264Tables.chromaDCCoeffTokenLength[tc * 4 + t1]), Int(SoftH264Tables.chromaDCCoeffTokenCode[tc * 4 + t1]))) } }
        assertPrefixCode(dc, "chroma DC coeff_token")
        for (row, lengths) in SoftH264Tables.totalZerosLength.enumerated() {
            XCTAssertEqual(lengths.count, 16 - row, "total_zeros row \(row + 1) size")
            assertPrefixCode(zip(lengths, SoftH264Tables.totalZerosCode[row]).map { (Int($0), Int($1)) }, "total_zeros \(row + 1)")
        }
        for (row, lengths) in SoftH264Tables.chromaDCTotalZerosLength.enumerated() {
            assertPrefixCode(zip(lengths, SoftH264Tables.chromaDCTotalZerosCode[row]).map { (Int($0), Int($1)) }, "chroma DC total_zeros \(row + 1)")
        }
        for (row, lengths) in SoftH264Tables.runBeforeLength.enumerated() {
            assertPrefixCode(zip(lengths, SoftH264Tables.runBeforeCode[row]).map { (Int($0), Int($1)) }, "run_before \(row + 1)")
        }
        XCTAssertEqual(Set(SoftH264Tables.interCBPCodeNum).count, 48, "inter cbp map is a permutation")
    }

    // MARK: - Pictures

    /// A dash-like picture: a dark background, a moving bright card, map-ish noise and text-like stripes.
    private func picture(_ w: Int, _ h: Int, frame: Int, seed: UInt64 = 7) -> I420Frame {
        var f = I420Frame(width: w, height: h)!
        var rng = seed &+ 0x9E37_79B9
        func next() -> Int {
            rng ^= rng << 13; rng ^= rng >> 7; rng ^= rng << 17
            return Int(rng & 0xFF)
        }
        for y in 0..<h {
            for x in 0..<w {
                var v = 30 + (x * 3 + y) % 40
                if x > w / 2 { v = 60 + next() % 120 }                       // noisy "map" half
                if (y / 3) % 5 == 0 && x < w / 3 { v = 230 }                  // text-like stripes
                let cx = 16 + frame * 6, cy = 24 + frame * 2
                if x >= cx && x < cx + 40 && y >= cy && y < cy + 24 { v = 200 + (x ^ y) % 50 }
                f.y[y * w + x] = UInt8(max(16, min(235, v)))
            }
        }
        for y in 0..<(h / 2) {
            for x in 0..<(w / 2) {
                f.cb[y * (w / 2) + x] = UInt8(100 + (x + frame) % 60)
                f.cr[y * (w / 2) + x] = UInt8(x > w / 4 ? 90 + next() % 80 : 150)
            }
        }
        return f
    }

    func testNotAMultipleOf16IsRefused() {
        XCTAssertThrowsError(try SoftH264Encoder(settings: .init(width: 800, height: 380)))
        XCTAssertNoThrow(try SoftH264Encoder(settings: .init(width: 800, height: 384)))
    }

    func testTheStreamPassesTheDashChecks() throws {
        let canvas = VideoCanvas(width: 800, height: 384)
        let level = H264StreamCheck.expectedLevel(canvas: canvas, frameRate: 8)
        let enc = try SoftH264Encoder(settings: .init(width: 800, height: 384, levelIDC: level, bitrate: 1_200_000, frameRate: 8))
        let idr = try XCTUnwrap(enc.encode(picture(800, 384, frame: 0), pts: 0, forceKeyframe: false))
        XCTAssertEqual(H264StreamCheck.check(accessUnit: Data(idr), canvas: canvas, requireKeyframe: true, frameRate: 8), [])
        XCTAssertEqual(enc.lastFrame?.isKeyframe, true)
        let p = try XCTUnwrap(enc.encode(picture(800, 384, frame: 1), pts: 0.125, forceKeyframe: false))
        XCTAssertEqual(H264StreamCheck.check(accessUnit: Data(p), canvas: canvas, requireKeyframe: false, frameRate: 8), [])
        XCTAssertEqual(enc.lastFrame?.isKeyframe, false)
        XCTAssertGreaterThan(enc.lastFrame?.skipped ?? 0, 0, "the static parts are skipped")

        let sps = try XCTUnwrap(H264SPS.parse(accessUnit: Data(idr)))
        XCTAssertEqual(sps.profileIdc, 66)
        XCTAssertEqual(sps.levelIdc, level)
        XCTAssertEqual(sps.width, 800)
        XCTAssertEqual(sps.height, 384)
        XCTAssertEqual(sps.pocType, 2)
        XCTAssertEqual(sps.maxNumRefFrames, 1)
        XCTAssertEqual(sps.maxNumReorderFrames, 0)
        XCTAssertFalse(sps.frameCropping)
        XCTAssertEqual(Data([0, 0, 0, 1] + enc.sequenceParameterSet), Data(idr.prefix(4 + enc.sequenceParameterSet.count)))

        // A keyframe comes back after the IDR interval, and on request.
        _ = enc.encode(picture(800, 384, frame: 2), pts: 1.0, forceKeyframe: false)
        XCTAssertEqual(enc.lastFrame?.isKeyframe, true)
        _ = enc.encode(picture(800, 384, frame: 3), pts: 1.1, forceKeyframe: true)
        XCTAssertEqual(enc.lastFrame?.isKeyframe, true)
        _ = enc.encode(picture(800, 384, frame: 3), pts: 1.2, forceKeyframe: false)
        XCTAssertEqual(enc.lastFrame?.isKeyframe, false)
        // Unchanged: P_Skip, except at most 1/16 of the macroblocks refreshed when the IDR's QP was coarser.
        XCTAssertGreaterThanOrEqual(enc.lastFrame?.skipped ?? 0, 50 * 24 - 50 * 24 / 16)
    }

    func testAnUnchangedPictureAtOneQPIsAllSkipped() throws {
        let enc = try SoftH264Encoder(settings: .init(width: 800, height: 384, fixedQP: 30))
        _ = enc.encode(picture(800, 384, frame: 0), pts: 0, forceKeyframe: false)
        _ = enc.encode(picture(800, 384, frame: 0), pts: 0.125, forceKeyframe: false)
        XCTAssertEqual(enc.lastFrame?.skipped, 50 * 24)
        XCTAssertLessThan(enc.lastFrame?.bytes ?? .max, 16, "start code, NAL header, a slice header and one skip run")
    }

    func testAStaticPictureCostsAlmostNothing() throws {
        let enc = try SoftH264Encoder(settings: .init(width: 800, height: 384, bitrate: 1_000_000, frameRate: 8))
        let still = picture(800, 384, frame: 0)
        let idr = try XCTUnwrap(enc.encode(still, pts: 0, forceKeyframe: false))
        var pSizes: [Int] = []
        for i in 1..<6 { pSizes.append(enc.encode(still, pts: Double(i) * 0.125, forceKeyframe: false)?.count ?? -1) }
        XCTAssertGreaterThan(idr.count, 5_000)
        XCTAssertTrue(pSizes.allSatisfy { $0 > 0 && $0 < 600 }, "P pictures of a still dash: \(pSizes)")
    }

    // MARK: - ffmpeg round trip

    private func ffmpegPath() -> String? {
        for p in ["/usr/bin/ffmpeg", "/usr/local/bin/ffmpeg", "/opt/homebrew/bin/ffmpeg"] where FileManager.default.isExecutableFile(atPath: p) {
            return p
        }
        return nil
    }

    /// Decodes an Annex-B stream to raw I420 with ffmpeg; nil (skip) without ffmpeg.
    private func decode(_ stream: [UInt8], width: Int, height: Int) throws -> [UInt8]? {
        guard let ffmpeg = ffmpegPath() else { return nil }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("softh264-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let input = dir.appendingPathComponent("in.h264"), output = dir.appendingPathComponent("out.yuv")
        try Data(stream).write(to: input)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: ffmpeg)
        process.arguments = ["-v", "error", "-err_detect", "explode", "-f", "h264", "-i", input.path,
                             "-f", "rawvideo", "-pix_fmt", "yuv420p", "-y", output.path]
        let errors = Pipe()
        process.standardError = errors
        try process.run()
        process.waitUntilExit()
        let message = String(decoding: errors.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        XCTAssertEqual(process.terminationStatus, 0, "ffmpeg: \(message)")
        XCTAssertEqual(message.trimmingCharacters(in: .whitespacesAndNewlines), "", "ffmpeg reported errors")
        return [UInt8](try Data(contentsOf: output))
    }

    private func roundTrip(width: Int, height: Int, qp: Int?, frames: Int, keyAt: Set<Int> = [],
                           make: (Int) -> I420Frame, file: StaticString = #filePath, line: UInt = #line) throws {
        let enc = try SoftH264Encoder(settings: .init(width: width, height: height, bitrate: 900_000, frameRate: 8,
                                                      keyframeIntervalSeconds: 100, fixedQP: qp))
        var stream: [UInt8] = []
        var expected: [UInt8] = []
        for i in 0..<frames {
            stream += try XCTUnwrap(enc.encode(make(i), pts: Double(i) * 0.125, forceKeyframe: keyAt.contains(i)))
            let rec = enc.reconstruction
            expected += rec.y + rec.cb + rec.cr
        }
        guard let decoded = try decode(stream, width: width, height: height) else {
            throw XCTSkip("ffmpeg is not installed")
        }
        XCTAssertEqual(decoded.count, expected.count, "decoded picture count", file: file, line: line)
        let frameSize = width * height * 3 / 2
        for i in 0..<min(decoded.count, expected.count) / frameSize {
            let a = decoded[(i * frameSize)..<((i + 1) * frameSize)]
            let b = expected[(i * frameSize)..<((i + 1) * frameSize)]
            if a != b {
                let first = zip(a, b).enumerated().first { $0.element.0 != $0.element.1 }?.offset ?? -1
                XCTFail("picture \(i) differs from the reconstruction at byte \(first) (qp \(qp.map(String.init) ?? "auto"))",
                        file: file, line: line)
                return
            }
        }
    }

    func testFFmpegDecodesExactlyWhatTheEncoderReconstructs() throws {
        for qp in [14, 22, 30, 38, 48] {
            try roundTrip(width: 160, height: 96, qp: qp, frames: 6, keyAt: [4]) { self.picture(160, 96, frame: $0, seed: UInt64(qp)) }
        }
    }

    func testRandomNoiseExercisesTheLargeCodes() throws {
        // Pure noise at a low QP: many coefficients, big levels, every suffix length and escape.
        try roundTrip(width: 64, height: 48, qp: 10, frames: 3) { i in
            var f = I420Frame(width: 64, height: 48)!
            var s: UInt64 = 0xDEAD_BEEF &+ UInt64(i) &* 977
            func r() -> UInt8 { s ^= s << 13; s ^= s >> 7; s ^= s << 17; return UInt8(truncatingIfNeeded: s) }
            for k in f.y.indices { f.y[k] = r() }
            for k in f.cb.indices { f.cb[k] = r(); f.cr[k] = r() }
            return f
        }
    }

    func testRateControlledDashSequenceDecodes() throws {
        try roundTrip(width: 800, height: 384, qp: nil, frames: 10, keyAt: [8]) { self.picture(800, 384, frame: $0) }
    }
}
