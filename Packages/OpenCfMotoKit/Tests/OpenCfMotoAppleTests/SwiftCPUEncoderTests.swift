// SPDX-License-Identifier: AGPL-3.0-or-later
// Locked iPhone, Phase 1: `SwiftCPUEncoder` (`cpu-swift`) behind the engine's `DashVideoEncoder` seam —
// synchronous output, an IDR with SPS + PPS that passes `H264StreamCheck` first, P pictures after it,
// refused sizes, nothing after `invalidate()`, and the ladder taking it as rung 2. The encoder itself
// (`SoftH264Encoder`) is checked bit-exact against ffmpeg on Linux (SoftH264EncoderTests).
#if canImport(Accelerate) && canImport(CoreVideo)
import CoreVideo
import Foundation
import XCTest
import OpenCfMotoCore
@testable import OpenCfMotoApple

final class SwiftCPUEncoderTests: XCTestCase {
    private let parameters = EncoderParameters(bitrate: 1_500_000, frameRate: 8)

    /// An 800×384 picture: a dark map-like background with a bright square at `offset`.
    private func picture(width: Int = 800, height: Int = 384, offset: Int = 0) throws -> CVPixelBuffer {
        let buffer = try XCTUnwrap(PixelBufferFactory.makeStandaloneBuffer(width: width, height: height))
        XCTAssertEqual(CVPixelBufferLockBaseAddress(buffer, []), kCVReturnSuccess)
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        let base = try XCTUnwrap(CVPixelBufferGetBaseAddress(buffer)).assumingMemoryBound(to: UInt8.self)
        let stride = CVPixelBufferGetBytesPerRow(buffer)
        for y in 0 ..< height {
            for x in 0 ..< width {
                let p = base + y * stride + x * 4
                let square = (x - offset) >= 100 && (x - offset) < 180 && y >= 100 && y < 180
                p[0] = square ? 0xE8 : UInt8(0x18 + (x / 32) % 8) // B
                p[1] = square ? 0x73 : UInt8(0x14 + (y / 32) % 8) // G
                p[2] = square ? 0x1A : 0x10                         // R
                p[3] = 0xFF
            }
        }
        return buffer
    }

    private func makeEncoder() -> (SwiftCPUEncoder, Locked<[EncodedFrame]>, Locked<[DashEncoderFailure]>) {
        let enc = SwiftCPUEncoder(label: "own-cpu")
        let frames = Locked<[EncodedFrame]>([])
        let failures = Locked<[DashEncoderFailure]>([])
        enc.onFrame = { f in frames.withLock { $0.append(f) } }
        enc.onFailure = { e in failures.withLock { $0.append(e) } }
        return (enc, frames, failures)
    }

    func testTheFirstOutputIsACheckedIDRThenPPicturesSynchronously() throws {
        let (enc, frames, failures) = makeEncoder()
        XCTAssertEqual(enc.kind.description, "cpu-swift")
        XCTAssertEqual(enc.kind.backgroundRung, .cpu)
        XCTAssertEqual(enc.usesHardware, false)
        XCTAssertFalse(enc.isConfigured)
        XCTAssertFalse(enc.encode(pixelBuffer: try picture(), pts: 0, forceKeyframe: true), "not configured")
        try enc.configure(width: 800, height: 384, parameters: parameters)
        XCTAssertTrue(enc.isConfigured)
        XCTAssertTrue(enc.isSessionValid)
        XCTAssertEqual(enc.parameters, parameters)
        let canvas = VideoCanvas(width: 800, height: 384)
        for n in 0 ..< 4 {
            XCTAssertTrue(enc.encode(pixelBuffer: try picture(offset: n * 8), pts: Double(n) / 8, forceKeyframe: n == 0))
            XCTAssertEqual(frames.current.count, n + 1, "output before encode returns")
            XCTAssertEqual(enc.framesInFlight, 0)
        }
        let out = frames.current
        XCTAssertEqual(out.map(\.isKeyframe), [true, false, false, false])
        XCTAssertEqual(out.map(\.sequence), [1, 2, 3, 4])
        XCTAssertEqual(H264StreamCheck.check(accessUnit: out[0].accessUnit, canvas: canvas, requireKeyframe: true,
                                             frameRate: parameters.frameRate), [])
        for p in out.dropFirst() {
            XCTAssertEqual(H264StreamCheck.check(accessUnit: p.accessUnit, canvas: canvas, requireKeyframe: false,
                                                 frameRate: parameters.frameRate), [])
            XCTAssertLessThan(p.accessUnit.count, out[0].accessUnit.count / 2, "a small change costs little")
        }
        let sets = enc.lastParameterSets
        XCTAssertEqual(sets.sps.count, 1)
        XCTAssertEqual(sets.pps.count, 1)
        XCTAssertEqual(sets.sps.first?.first.map { $0 & 0x1F }, 7)
        XCTAssertGreaterThan(enc.averageEncodeMs, 0)
        XCTAssertEqual(failures.current, [])
        XCTAssertTrue(enc.encode(pixelBuffer: try picture(), pts: 1, forceKeyframe: true))
        XCTAssertTrue(try XCTUnwrap(frames.current.last).isKeyframe, "a forced IDR")
    }

    func testASizeTheStreamCannotCarryIsRefusedAtConfigure() throws {
        let (enc, _, _) = makeEncoder()
        XCTAssertThrowsError(try enc.configure(width: 800, height: 386, parameters: parameters)) { error in
            XCTAssertTrue(error is DashEncoderFailure, "\(error)")
        }
        XCTAssertFalse(enc.isConfigured)
    }

    func testAPictureOfAnotherSizeIsAFailureAndNothingComesOutAfterInvalidate() throws {
        let (enc, frames, failures) = makeEncoder()
        try enc.configure(width: 800, height: 384, parameters: parameters)
        XCTAssertFalse(enc.encode(pixelBuffer: try picture(width: 640, height: 384), pts: 0, forceKeyframe: true))
        XCTAssertEqual(failures.current.count, 1)
        XCTAssertTrue(enc.encode(pixelBuffer: try picture(), pts: 0.1, forceKeyframe: true), "still usable")
        XCTAssertEqual(frames.current.count, 1)
        enc.invalidate()
        XCTAssertFalse(enc.isSessionValid)
        XCTAssertFalse(enc.encode(pixelBuffer: try picture(), pts: 0.2, forceKeyframe: false))
        XCTAssertEqual(frames.current.count, 1)
    }

    func testUpdateChangesTheParametersWithoutANewSPS() throws {
        let (enc, frames, _) = makeEncoder()
        try enc.configure(width: 800, height: 384, parameters: parameters)
        XCTAssertTrue(enc.encode(pixelBuffer: try picture(), pts: 0, forceKeyframe: true))
        let sps = enc.lastParameterSets.sps
        var lower = parameters
        lower.frameRate = 3
        lower.bitrate = 600_000
        enc.update(parameters: lower)
        XCTAssertEqual(enc.parameters, lower)
        XCTAssertTrue(enc.encode(pixelBuffer: try picture(offset: 4), pts: 0.4, forceKeyframe: false))
        XCTAssertFalse(try XCTUnwrap(frames.current.last).isKeyframe)
        XCTAssertEqual(enc.lastParameterSets.sps, sps)
    }
}
#endif
