// SPDX-License-Identifier: AGPL-3.0-or-later
// Locked iPhone, Phase 1 (design §3.2, rung 2): RoadTrip's own CPU H.264 encoder behind the engine's
// `DashVideoEncoder` seam (`cpu-swift`). The 32BGRA picture is converted to I420 with vImage
// (`BGRAToI420Converter`), then `SoftH264Encoder` (Core, tested bit-exact against ffmpeg on Linux) writes a
// Baseline, CAVLC, one-reference stream that passes `H264StreamCheck`. No VideoToolbox, no third-party
// code: it keeps working where iOS refuses a VideoToolbox session in the background.
//
// Synchronous: `encode` calls `onFrame` before it returns (`framesInFlight` is always 0). Called on the
// engine's render queue; the read-only properties may be read from any thread.
#if canImport(Accelerate) && canImport(CoreVideo)
import CoreVideo
import Foundation
import OpenCfMotoCore

public final class SwiftCPUEncoder: DashVideoEncoder, @unchecked Sendable {
    public let kind = DashEncoderKind.cpu(backend: "swift")
    public let label: String

    private let lock = NSLock()
    private var _onFrame: (@Sendable (EncodedFrame) -> Void)?
    private var _onFailure: (@Sendable (DashEncoderFailure) -> Void)?
    private var encoder: SoftH264Encoder?
    private var converter: BGRAToI420Converter?
    private var picture: I420Frame?
    private var _parameters: EncoderParameters?
    private var size: (width: Int, height: Int)?
    private var sequence: UInt64 = 0
    private var _averageEncodeMs = 0.0
    private var sps: [Data] = []
    private var pps: [Data] = []

    public init(label: String) {
        self.label = label
    }

    public var onFrame: (@Sendable (EncodedFrame) -> Void)? {
        get { lock.withLock { _onFrame } }
        set { lock.withLock { _onFrame = newValue } }
    }

    public var onFailure: (@Sendable (DashEncoderFailure) -> Void)? {
        get { lock.withLock { _onFailure } }
        set { lock.withLock { _onFailure = newValue } }
    }

    public var isConfigured: Bool { lock.withLock { size != nil } }
    public var isSessionValid: Bool { lock.withLock { encoder != nil } }
    public var framesInFlight: Int { 0 }
    public var parameters: EncoderParameters? { lock.withLock { _parameters } }
    public var usesHardware: Bool? { false }
    public var averageEncodeMs: Double { lock.withLock { _averageEncodeMs } }
    public var lastParameterSets: (sps: [Data], pps: [Data]) { lock.withLock { (sps, pps) } }

    public func configure(width: Int, height: Int, parameters: EncoderParameters) throws {
        let level = H264StreamCheck.expectedLevel(canvas: VideoCanvas(width: width, height: height),
                                                  frameRate: parameters.frameRate)
        let settings = SoftH264Encoder.Settings(width: width, height: height, levelIDC: level, bitrate: parameters.bitrate,
                                                frameRate: parameters.frameRate,
                                                keyframeIntervalSeconds: parameters.keyframeIntervalSeconds)
        let made: SoftH264Encoder
        do {
            made = try SoftH264Encoder(settings: settings)
        } catch {
            lock.withLock { encoder = nil; size = nil }
            throw DashEncoderFailure(message: "cpu-swift: \(error)")
        }
        guard let converter = BGRAToI420Converter(), let frame = I420Frame(width: width, height: height) else {
            lock.withLock { encoder = nil; size = nil }
            throw DashEncoderFailure(message: "cpu-swift: no BGRA to I420 converter")
        }
        lock.withLock {
            encoder = made
            self.converter = converter
            picture = frame
            size = (width, height)
            _parameters = parameters
            sps = []
            pps = []
            _averageEncodeMs = 0
        }
    }

    @discardableResult
    public func encode(pixelBuffer: CVPixelBuffer, pts: TimeInterval, forceKeyframe: Bool) -> Bool {
        // The I420 planes are taken out while encoding (uniquely referenced: converted in place, no copy).
        let taken: (encoder: SoftH264Encoder, converter: BGRAToI420Converter, frame: I420Frame,
                    sink: (@Sendable (EncodedFrame) -> Void)?)? = lock.withLock {
            // Explicit `self.`: a bare `encoder` here would name the local declared below.
            guard let current = self.encoder, let converter = self.converter, let picture = self.picture else { return nil }
            self.picture = nil
            return (current, converter, picture, self._onFrame)
        }
        guard let taken else { return false }
        let encoder = taken.encoder
        var frame = taken.frame
        func giveBack() {
            lock.withLock { if self.encoder === encoder, self.picture == nil { self.picture = frame } }
        }
        let width = CVPixelBufferGetWidth(pixelBuffer), height = CVPixelBufferGetHeight(pixelBuffer)
        guard width == frame.width, height == frame.height else {
            giveBack()
            report(DashEncoderFailure(message: "cpu-swift: picture \(width)x\(height), configured \(frame.width)x\(frame.height)"))
            return false
        }
        let started = Date()
        guard taken.converter.convert(pixelBuffer, into: &frame) else {
            giveBack()
            report(DashEncoderFailure(message: "cpu-swift: BGRA to I420 conversion failed"))
            return false
        }
        guard let bytes = encoder.encode(frame, pts: pts, forceKeyframe: forceKeyframe), !bytes.isEmpty else {
            giveBack()
            report(DashEncoderFailure(message: "cpu-swift: encode failed"))
            return false
        }
        let ms = Date().timeIntervalSince(started) * 1000
        let isKeyframe = encoder.lastFrame?.isKeyframe ?? false
        let out: EncodedFrame? = lock.withLock {
            // Invalidated (or re-configured) while encoding: nothing comes out after `invalidate()`.
            guard self.encoder === encoder else { return nil }
            self.picture = frame
            self._averageEncodeMs = self._averageEncodeMs == 0 ? ms : self._averageEncodeMs * 0.9 + ms * 0.1
            if isKeyframe {
                self.sps = [Data(encoder.sequenceParameterSet)]
                self.pps = [Data(encoder.pictureParameterSet)]
            }
            self.sequence += 1
            return EncodedFrame(accessUnit: Data(bytes), isKeyframe: isKeyframe, presentationTime: pts, sequence: self.sequence)
        }
        guard let out else { return false }
        taken.sink?(out)
        return true
    }

    public func update(parameters: EncoderParameters) {
        let encoder: SoftH264Encoder? = lock.withLock {
            _parameters = parameters
            return self.encoder
        }
        encoder?.update(bitrate: parameters.bitrate, frameRate: parameters.frameRate,
                        keyframeIntervalSeconds: parameters.keyframeIntervalSeconds)
    }

    public func invalidate() {
        lock.withLock {
            encoder = nil
            converter = nil
            picture = nil
        }
    }

    private func report(_ failure: DashEncoderFailure) {
        let sink = lock.withLock { _onFailure }
        sink?(failure)
    }
}
#endif
