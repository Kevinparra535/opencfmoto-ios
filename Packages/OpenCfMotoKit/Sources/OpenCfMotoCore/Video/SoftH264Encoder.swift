// SPDX-License-Identifier: AGPL-3.0-or-later
// Locked iPhone, Phase 1 (ios-platform-facts.md decision 4, rung 2; media-video.md §17): RoadTrip's own
// CPU H.264 encoder, `cpu-swift`. No third-party code: written from ITU-T H.264 for the dash's
// background stream, where VideoToolbox may be unavailable. Platform-neutral and Linux-tested (decoded
// with ffmpeg and compared bit-exactly with the encoder's own reconstruction).
//
// What it writes — the subset the dash and `H264StreamCheck` accept:
// * Constrained Baseline (profile 66, constraint_set0/1), level `Settings.levelIDC`, CAVLC, one slice
//   per picture, POC type 2, one reference frame, no cropping (the canvas must be a multiple of 16),
//   VUI with BT.601 limited range and bitstream_restriction (no reordering, one frame of buffering).
// * IDR pictures: every macroblock Intra 16×16 (vertical, horizontal or DC prediction; chroma DC).
// * P pictures: per macroblock P_Skip (unchanged), P_L0_16x16 with a zero motion vector and the
//   residual against the previous picture, or Intra 16×16 — whichever costs less. A dash UI is mostly
//   static, so most macroblocks are skipped.
// * The deblocking filter is off (disable_deblocking_filter_idc 1), so the reconstruction is exact
//   without implementing it.
// * Rate control: one QP per picture, adjusted from the size of the last IDR / P picture against the
//   bitrate; static macroblocks coded at a much coarser QP are refreshed a few at a time.

import Foundation

/// A bit writer for H.264 RBSPs: `u(n)`, Exp-Golomb `ue(v)` / `se(v)` and the trailing bits.
struct H264BitWriter {
    private(set) var bytes: [UInt8] = []
    private var acc: UInt64 = 0
    private var pending = 0

    init(capacity: Int = 0) { bytes.reserveCapacity(capacity) }

    var bitCount: Int { bytes.count * 8 + pending }

    /// The low `n` bits of `value` (0 ≤ n ≤ 32).
    mutating func u(_ n: Int, _ value: Int) {
        guard n > 0 else { return }
        let mask: UInt64 = (1 << UInt64(n)) &- 1
        acc = (acc << UInt64(n)) | (UInt64(truncatingIfNeeded: value) & mask)
        pending += n
        while pending >= 8 {
            pending -= 8
            bytes.append(UInt8(truncatingIfNeeded: acc >> UInt64(pending)))
        }
        acc &= (1 << UInt64(pending)) &- 1
    }

    mutating func flag(_ on: Bool) { u(1, on ? 1 : 0) }

    mutating func ue(_ value: Int) {
        let x = UInt64(value) + 1
        let length = 64 - x.leadingZeroBitCount
        u(length - 1, 0)
        u(length, Int(x))
    }

    mutating func se(_ value: Int) { ue(value > 0 ? 2 * value - 1 : -2 * value) }

    /// rbsp_trailing_bits: a 1, then zeros to the byte boundary.
    mutating func trailingBits() {
        u(1, 1)
        if pending > 0 { u(8 - pending, 0) }
    }
}

public final class SoftH264Encoder {
    public struct Settings: Sendable, Equatable {
        public var width: Int
        public var height: Int
        /// level_idc (`H264StreamCheck.expectedLevel`).
        public var levelIDC: Int
        public var bitrate: Int
        public var frameRate: Int
        public var keyframeIntervalSeconds: Double
        public var minQP: Int
        public var maxQP: Int
        /// Tests: one QP for every picture (no rate control).
        public var fixedQP: Int?

        public init(width: Int, height: Int, levelIDC: Int = 31, bitrate: Int = 1_000_000, frameRate: Int = 8,
                    keyframeIntervalSeconds: Double = 1, minQP: Int = 20, maxQP: Int = 46, fixedQP: Int? = nil) {
            self.width = width
            self.height = height
            self.levelIDC = levelIDC
            self.bitrate = bitrate
            self.frameRate = frameRate
            self.keyframeIntervalSeconds = keyframeIntervalSeconds
            self.minQP = minQP
            self.maxQP = maxQP
            self.fixedQP = fixedQP
        }
    }

    public enum SettingsError: Error, Equatable, CustomStringConvertible {
        /// The canvas is not a positive multiple of 16 in both directions (the stream may not crop).
        case size(width: Int, height: Int)

        public var description: String {
            switch self {
            case let .size(w, h): return "canvas \(w)x\(h) is not a multiple of 16"
            }
        }
    }

    /// What the last `encode` produced.
    public struct FrameInfo: Sendable, Equatable {
        public var isKeyframe: Bool
        public var qp: Int
        public var bytes: Int
        public var skipped: Int
        public var intra: Int
        public var inter: Int
    }

    public private(set) var settings: Settings
    /// The SPS / PPS NAL units (header byte included, no start code) put in front of every IDR.
    public private(set) var sequenceParameterSet: [UInt8] = []
    public private(set) var pictureParameterSet: [UInt8] = []
    public private(set) var lastFrame: FrameInfo?

    // Geometry
    private let width: Int, height: Int, mbW: Int, mbH: Int, cw: Int

    // Pictures: the reference (previous reconstruction), the one being built, the previous source.
    private var refY: [UInt8], refCb: [UInt8], refCr: [UInt8]
    private var recY: [UInt8], recCb: [UInt8], recCr: [UInt8]
    private var prevY: [UInt8], prevCb: [UInt8], prevCr: [UInt8]
    private var hasReference = false
    private var hasPrevious = false

    // Per 4×4 block: TotalCoeff, for nC.
    private var nzY: [UInt8], nzCb: [UInt8], nzCr: [UInt8]
    /// Per macroblock: the QP it was last coded at (255: never).
    private var mbQP: [UInt8]

    private var qpI: Int, qpP: Int
    private var frameNum = 0
    private var idrPicId = 0
    private var lastIDRTime: TimeInterval?
    private static let log2MaxFrameNum = 8

    // Scratch (no allocation per macroblock)
    private var predY = [Int](repeating: 0, count: 256)
    private var predC = [[Int]](repeating: [Int](repeating: 0, count: 64), count: 2)
    private var coef = [Int](repeating: 0, count: 256)      // 16 blocks × 16, raster per block
    private var levelsY = [Int](repeating: 0, count: 256)   // 16 blocks × 16, raster per block
    private var dcY = [Int](repeating: 0, count: 16)        // raster by block position
    private var levelsC = [[Int]](repeating: [Int](repeating: 0, count: 64), count: 2)
    private var dcC = [[Int]](repeating: [Int](repeating: 0, count: 4), count: 2)
    private var scan = [Int](repeating: 0, count: 16)
    private var nzVal = [Int](repeating: 0, count: 16)
    private var nzPos = [Int](repeating: 0, count: 16)
    private var block = [Int](repeating: 0, count: 16)
    private var tmp = [Int](repeating: 0, count: 16)

    public init(settings: Settings) throws {
        guard settings.width > 0, settings.height > 0, settings.width % 16 == 0, settings.height % 16 == 0,
              settings.width <= 4096, settings.height <= 4096 else {
            throw SettingsError.size(width: settings.width, height: settings.height)
        }
        self.settings = settings
        width = settings.width
        height = settings.height
        mbW = width / 16
        mbH = height / 16
        cw = width / 2
        let lumaCount = width * height, chromaCount = lumaCount / 4
        refY = [UInt8](repeating: 0, count: lumaCount)
        refCb = [UInt8](repeating: 128, count: chromaCount)
        refCr = [UInt8](repeating: 128, count: chromaCount)
        recY = refY; recCb = refCb; recCr = refCr
        prevY = refY; prevCb = refCb; prevCr = refCr
        nzY = [UInt8](repeating: 0, count: mbW * 4 * mbH * 4)
        nzCb = [UInt8](repeating: 0, count: mbW * 2 * mbH * 2)
        nzCr = nzCb
        mbQP = [UInt8](repeating: 255, count: mbW * mbH)
        let start = Self.initialQP(settings)
        qpI = start + 2
        qpP = start
        sequenceParameterSet = makeSPS()
        pictureParameterSet = makePPS()
    }

    /// Bitrate / frame rate / IDR interval change; the next picture uses it (no new SPS).
    public func update(bitrate: Int, frameRate: Int, keyframeIntervalSeconds: Double) {
        settings.bitrate = bitrate
        settings.frameRate = frameRate
        settings.keyframeIntervalSeconds = keyframeIntervalSeconds
    }

    /// What a decoder shows after the last `encode` (tests compare it with ffmpeg's output).
    public var reconstruction: I420Frame {
        var frame = I420Frame(width: width, height: height)!
        frame.y = refY
        frame.cb = refCb
        frame.cr = refCr
        return frame
    }

    /// Encodes one picture into an Annex-B access unit (4-byte start codes; SPS + PPS + IDR slice for a
    /// keyframe, one P slice otherwise). An IDR comes first, on `forceKeyframe`, and once the IDR
    /// interval has passed since the last one. Nil when `frame` has another size.
    public func encode(_ frame: I420Frame, pts: TimeInterval, forceKeyframe: Bool) -> [UInt8]? {
        guard frame.width == width, frame.height == height else { return nil }
        let idr: Bool
        if forceKeyframe || !hasReference { idr = true }
        else if let last = lastIDRTime { idr = pts - last >= settings.keyframeIntervalSeconds - 0.001 || pts < last }
        else { idr = true }
        let qp = settings.fixedQP.map { max(0, min(51, $0)) } ?? (idr ? qpI : qpP)

        for i in nzY.indices { nzY[i] = 0 }
        for i in nzCb.indices { nzCb[i] = 0; nzCr[i] = 0 }

        var w = H264BitWriter(capacity: width * height / 4)
        if idr {
            frameNum = 0
            idrPicId = (idrPicId + 1) % 2
        } else {
            frameNum = (frameNum + 1) % (1 << Self.log2MaxFrameNum)
        }
        writeSliceHeader(&w, idr: idr, qp: qp)

        var info = FrameInfo(isKeyframe: idr, qp: qp, bytes: 0, skipped: 0, intra: 0, inter: 0)
        if idr {
            for mby in 0..<mbH {
                for mbx in 0..<mbW {
                    encodeIntra(&w, frame, mbx, mby, qp: qp, inPSlice: false)
                    mbQP[mby * mbW + mbx] = UInt8(qp)
                    info.intra += 1
                }
            }
        } else {
            var skipRun = 0
            var refreshBudget = max(1, mbW * mbH / 16)
            for mby in 0..<mbH {
                for mbx in 0..<mbW {
                    let mb = mby * mbW + mbx
                    let unchanged = hasPrevious && sameAsPrevious(frame, mbx, mby)
                    var useIntra = false
                    if unchanged {
                        if Int(mbQP[mb]) <= qp + 3 || refreshBudget == 0 {
                            copyReference(mbx, mby)
                            skipRun += 1
                            info.skipped += 1
                            continue
                        }
                        refreshBudget -= 1
                    } else {
                        let interCost = sadAgainstReference(frame, mbx, mby)
                        if interCost > 256 * 2 {
                            let intraCost = chooseIntraMode(frame, mbx, mby).sad
                            useIntra = intraCost + 256 < interCost
                        }
                    }
                    if useIntra {
                        w.ue(skipRun)
                        skipRun = 0
                        encodeIntra(&w, frame, mbx, mby, qp: qp, inPSlice: true)
                        info.intra += 1
                    } else if encodeInter(&w, frame, mbx, mby, qp: qp, skipRun: skipRun) {
                        skipRun = 0
                        info.inter += 1
                    } else {
                        skipRun += 1
                        info.skipped += 1
                    }
                    mbQP[mb] = UInt8(qp)
                }
            }
            if skipRun > 0 { w.ue(skipRun) }
        }
        w.trailingBits()

        var au = [UInt8]()
        au.reserveCapacity(w.bytes.count + 64)
        if idr {
            au += [0, 0, 0, 1] + sequenceParameterSet
            au += [0, 0, 0, 1] + pictureParameterSet
            au += Self.nalUnit(type: 5, refIdc: 3, rbsp: w.bytes)
            lastIDRTime = pts
        } else {
            au += Self.nalUnit(type: 1, refIdc: 2, rbsp: w.bytes)
        }

        swap(&refY, &recY); swap(&refCb, &recCb); swap(&refCr, &recCr)
        prevY = frame.y; prevCb = frame.cb; prevCr = frame.cr
        hasReference = true
        hasPrevious = true
        info.bytes = au.count
        lastFrame = info
        if settings.fixedQP == nil { adjustQP(info) }
        return au
    }

    // MARK: - Rate control

    private static func initialQP(_ s: Settings) -> Int {
        if let q = s.fixedQP { return q }
        let pixelsPerSecond = Double(s.width * s.height * max(1, s.frameRate))
        let bpp = Double(s.bitrate) / pixelsPerSecond
        let q: Int
        switch bpp {
        case 0.25...: q = 24
        case 0.12...: q = 27
        case 0.06...: q = 30
        case 0.03...: q = 33
        default: q = 36
        }
        return max(s.minQP, min(s.maxQP, q))
    }

    private func adjustQP(_ info: FrameInfo) {
        let fps = Double(max(1, settings.frameRate))
        let perFrame = max(1.0, Double(settings.bitrate) / 8 / fps)
        let framesPerIDR = max(1.0, fps * settings.keyframeIntervalSeconds)
        let target = info.isKeyframe ? perFrame * max(2, framesPerIDR / 2) : perFrame
        let ratio = Double(info.bytes) / target
        var step = 0
        if ratio > 3 { step = 3 } else if ratio > 2 { step = 2 } else if ratio > 1.3 { step = 1 }
        let coded = info.intra + info.inter
        if step == 0, ratio < 0.6, info.isKeyframe || coded * 8 >= mbW * mbH { step = -1 }
        if info.isKeyframe { qpI = max(settings.minQP, min(settings.maxQP, qpI + step)) }
        else { qpP = max(settings.minQP, min(settings.maxQP, qpP + step)) }
    }

    // MARK: - Parameter sets and slice header

    private func makeSPS() -> [UInt8] {
        var w = H264BitWriter()
        w.u(8, 66)                       // profile_idc: Baseline
        w.u(8, 0b1100_0000)              // constraint_set0 + set1 (Constrained Baseline), reserved
        w.u(8, settings.levelIDC)
        w.ue(0)                          // seq_parameter_set_id
        w.ue(Self.log2MaxFrameNum - 4)   // log2_max_frame_num_minus4
        w.ue(2)                          // pic_order_cnt_type
        w.ue(1)                          // max_num_ref_frames
        w.flag(false)                    // gaps_in_frame_num_value_allowed_flag
        w.ue(mbW - 1)
        w.ue(mbH - 1)
        w.flag(true)                     // frame_mbs_only_flag
        w.flag(true)                     // direct_8x8_inference_flag
        w.flag(false)                    // frame_cropping_flag
        w.flag(true)                     // vui_parameters_present_flag
        w.flag(false)                    // aspect_ratio_info_present_flag
        w.flag(false)                    // overscan_info_present_flag
        w.flag(true)                     // video_signal_type_present_flag
        w.u(3, 5)                        // video_format: unspecified
        w.flag(false)                    // video_full_range_flag: limited (BGRAToI420)
        w.flag(true)                     // colour_description_present_flag
        w.u(8, 6); w.u(8, 6); w.u(8, 6) // SMPTE 170M primaries, transfer, matrix (BT.601)
        w.flag(false)                    // chroma_loc_info_present_flag
        w.flag(false)                    // timing_info_present_flag
        w.flag(false)                    // nal_hrd_parameters_present_flag
        w.flag(false)                    // vcl_hrd_parameters_present_flag
        w.flag(false)                    // pic_struct_present_flag
        w.flag(true)                     // bitstream_restriction_flag
        w.flag(true)                     // motion_vectors_over_pic_boundaries_flag
        w.ue(2)                          // max_bytes_per_pic_denom
        w.ue(1)                          // max_bits_per_mb_denom
        w.ue(9)                          // log2_max_mv_length_horizontal
        w.ue(9)                          // log2_max_mv_length_vertical
        w.ue(0)                          // max_num_reorder_frames
        w.ue(1)                          // max_dec_frame_buffering
        w.trailingBits()
        return Array(Self.nalUnit(type: 7, refIdc: 3, rbsp: w.bytes).dropFirst(4))
    }

    private func makePPS() -> [UInt8] {
        var w = H264BitWriter()
        w.ue(0)              // pic_parameter_set_id
        w.ue(0)              // seq_parameter_set_id
        w.flag(false)        // entropy_coding_mode_flag: CAVLC
        w.flag(false)        // bottom_field_pic_order_in_frame_present_flag
        w.ue(0)              // num_slice_groups_minus1
        w.ue(0)              // num_ref_idx_l0_default_active_minus1
        w.ue(0)              // num_ref_idx_l1_default_active_minus1
        w.flag(false)        // weighted_pred_flag
        w.u(2, 0)            // weighted_bipred_idc
        w.se(0)              // pic_init_qp_minus26
        w.se(0)              // pic_init_qs_minus26
        w.se(0)              // chroma_qp_index_offset
        w.flag(true)         // deblocking_filter_control_present_flag
        w.flag(false)        // constrained_intra_pred_flag
        w.flag(false)        // redundant_pic_cnt_present_flag
        w.trailingBits()
        return Array(Self.nalUnit(type: 8, refIdc: 3, rbsp: w.bytes).dropFirst(4))
    }

    private func writeSliceHeader(_ w: inout H264BitWriter, idr: Bool, qp: Int) {
        w.ue(0)                               // first_mb_in_slice
        w.ue(idr ? 7 : 5)                     // slice_type: I / P (all slices of the picture)
        w.ue(0)                               // pic_parameter_set_id
        w.u(Self.log2MaxFrameNum, frameNum)   // frame_num
        if idr { w.ue(idrPicId) }             // idr_pic_id
        if !idr {
            w.flag(false)                     // num_ref_idx_active_override_flag
            w.flag(false)                     // ref_pic_list_modification_flag_l0
        }
        if idr {
            w.flag(false)                     // no_output_of_prior_pics_flag
            w.flag(false)                     // long_term_reference_flag
        } else {
            w.flag(false)                     // adaptive_ref_pic_marking_mode_flag
        }
        w.se(qp - 26)                         // slice_qp_delta
        w.ue(1)                               // disable_deblocking_filter_idc: off
    }

    /// `00 00 00 01`, the NAL header and the RBSP with emulation prevention bytes.
    static func nalUnit(type: UInt8, refIdc: UInt8, rbsp: [UInt8]) -> [UInt8] {
        var out: [UInt8] = [0, 0, 0, 1, (refIdc << 5) | type]
        out.reserveCapacity(rbsp.count + rbsp.count / 64 + 8)
        var zeros = 0
        for b in rbsp {
            if zeros >= 2 && b <= 3 {
                out.append(3)
                zeros = 0
            }
            out.append(b)
            zeros = b == 0 ? zeros + 1 : 0
        }
        return out
    }

    // MARK: - Macroblock decisions

    private func sameAsPrevious(_ f: I420Frame, _ mbx: Int, _ mby: Int) -> Bool {
        for y in 0..<16 {
            let o = (mby * 16 + y) * width + mbx * 16
            for x in 0..<16 where f.y[o + x] != prevY[o + x] { return false }
        }
        for y in 0..<8 {
            let o = (mby * 8 + y) * cw + mbx * 8
            for x in 0..<8 where f.cb[o + x] != prevCb[o + x] || f.cr[o + x] != prevCr[o + x] { return false }
        }
        return true
    }

    private func sadAgainstReference(_ f: I420Frame, _ mbx: Int, _ mby: Int) -> Int {
        var sad = 0
        for y in 0..<16 {
            let o = (mby * 16 + y) * width + mbx * 16
            for x in 0..<16 { sad += abs(Int(f.y[o + x]) - Int(refY[o + x])) }
        }
        return sad
    }

    private func copyReference(_ mbx: Int, _ mby: Int) {
        for y in 0..<16 {
            let o = (mby * 16 + y) * width + mbx * 16
            for x in 0..<16 { recY[o + x] = refY[o + x] }
        }
        for y in 0..<8 {
            let o = (mby * 8 + y) * cw + mbx * 8
            for x in 0..<8 {
                recCb[o + x] = refCb[o + x]
                recCr[o + x] = refCr[o + x]
            }
        }
    }

    /// Fills `predY` with the best Intra 16×16 prediction (vertical 0, horizontal 1, DC 2) by SAD.
    @discardableResult
    private func chooseIntraMode(_ f: I420Frame, _ mbx: Int, _ mby: Int) -> (mode: Int, sad: Int) {
        let top = mby > 0, left = mbx > 0
        let x0 = mbx * 16, y0 = mby * 16
        var best = (mode: 2, sad: Int.max)
        for mode in [2, 0, 1] {
            if mode == 0 && !top { continue }
            if mode == 1 && !left { continue }
            var dc = 128
            if mode == 2 {
                var sum = 0
                if top { for x in 0..<16 { sum += Int(recY[(y0 - 1) * width + x0 + x]) } }
                if left { for y in 0..<16 { sum += Int(recY[(y0 + y) * width + x0 - 1]) } }
                if top && left { dc = (sum + 16) >> 5 } else if top || left { dc = (sum + 8) >> 4 }
            }
            var sad = 0
            for y in 0..<16 {
                for x in 0..<16 {
                    let p: Int
                    switch mode {
                    case 0: p = Int(recY[(y0 - 1) * width + x0 + x])
                    case 1: p = Int(recY[(y0 + y) * width + x0 - 1])
                    default: p = dc
                    }
                    sad += abs(Int(f.y[(y0 + y) * width + x0 + x]) - p)
                }
            }
            if sad < best.sad {
                best = (mode, sad)
            }
        }
        // Fill predY for the winner.
        var dc = 128
        if best.mode == 2 {
            var sum = 0
            if top { for x in 0..<16 { sum += Int(recY[(y0 - 1) * width + x0 + x]) } }
            if left { for y in 0..<16 { sum += Int(recY[(y0 + y) * width + x0 - 1]) } }
            if top && left { dc = (sum + 16) >> 5 } else if top || left { dc = (sum + 8) >> 4 }
        }
        for y in 0..<16 {
            for x in 0..<16 {
                switch best.mode {
                case 0: predY[y * 16 + x] = Int(recY[(y0 - 1) * width + x0 + x])
                case 1: predY[y * 16 + x] = Int(recY[(y0 + y) * width + x0 - 1])
                default: predY[y * 16 + x] = dc
                }
            }
        }
        return best
    }

    /// Chroma DC prediction (intra_chroma_pred_mode 0) of both planes into `predC`.
    private func predictChromaDC(_ mbx: Int, _ mby: Int) {
        let top = mby > 0, left = mbx > 0
        let x0 = mbx * 8, y0 = mby * 8
        for (plane, rec) in [recCb, recCr].enumerated() {
            for by in 0..<2 {
                for bx in 0..<2 {
                    var sumTop = 0, sumLeft = 0
                    if top { for x in 0..<4 { sumTop += Int(rec[(y0 - 1) * cw + x0 + bx * 4 + x]) } }
                    if left { for y in 0..<4 { sumLeft += Int(rec[(y0 + by * 4 + y) * cw + x0 - 1]) } }
                    let dc: Int
                    if (bx == 0 && by == 0) || (bx == 1 && by == 1) {
                        if top && left { dc = (sumTop + sumLeft + 4) >> 3 }
                        else if left { dc = (sumLeft + 2) >> 2 }
                        else if top { dc = (sumTop + 2) >> 2 }
                        else { dc = 128 }
                    } else if bx == 1 {
                        if top { dc = (sumTop + 2) >> 2 } else if left { dc = (sumLeft + 2) >> 2 } else { dc = 128 }
                    } else {
                        if left { dc = (sumLeft + 2) >> 2 } else if top { dc = (sumTop + 2) >> 2 } else { dc = 128 }
                    }
                    for y in 0..<4 { for x in 0..<4 { predC[plane][(by * 4 + y) * 8 + bx * 4 + x] = dc } }
                }
            }
        }
    }

    // MARK: - Transforms

    /// Forward 4×4 core transform of `block` (raster) into `coef[offset..<offset+16]`.
    private func forward4x4(into offset: Int) {
        for i in 0..<4 {
            let x0 = block[i * 4], x1 = block[i * 4 + 1], x2 = block[i * 4 + 2], x3 = block[i * 4 + 3]
            let s0 = x0 + x3, s1 = x1 + x2, s2 = x1 - x2, s3 = x0 - x3
            tmp[i * 4] = s0 + s1
            tmp[i * 4 + 2] = s0 - s1
            tmp[i * 4 + 1] = 2 * s3 + s2
            tmp[i * 4 + 3] = s3 - 2 * s2
        }
        for j in 0..<4 {
            let x0 = tmp[j], x1 = tmp[4 + j], x2 = tmp[8 + j], x3 = tmp[12 + j]
            let s0 = x0 + x3, s1 = x1 + x2, s2 = x1 - x2, s3 = x0 - x3
            coef[offset + j] = s0 + s1
            coef[offset + 8 + j] = s0 - s1
            coef[offset + 4 + j] = 2 * s3 + s2
            coef[offset + 12 + j] = s3 - 2 * s2
        }
    }

    /// Inverse 4×4 transform of the scaled coefficients in `block` (raster), in place, as in clause
    /// 8.5.12.2: rows first, then columns, then (x + 32) >> 6.
    private func inverse4x4() {
        for i in 0..<4 {
            let d0 = block[i * 4], d1 = block[i * 4 + 1], d2 = block[i * 4 + 2], d3 = block[i * 4 + 3]
            let e0 = d0 + d2, e1 = d0 - d2, e2 = (d1 >> 1) - d3, e3 = d1 + (d3 >> 1)
            tmp[i * 4] = e0 + e3
            tmp[i * 4 + 1] = e1 + e2
            tmp[i * 4 + 2] = e1 - e2
            tmp[i * 4 + 3] = e0 - e3
        }
        for j in 0..<4 {
            let f0 = tmp[j], f1 = tmp[4 + j], f2 = tmp[8 + j], f3 = tmp[12 + j]
            let g0 = f0 + f2, g1 = f0 - f2, g2 = (f1 >> 1) - f3, g3 = f1 + (f3 >> 1)
            block[j] = (g0 + g3 + 32) >> 6
            block[4 + j] = (g1 + g2 + 32) >> 6
            block[8 + j] = (g1 - g2 + 32) >> 6
            block[12 + j] = (g0 - g3 + 32) >> 6
        }
    }

    @inline(__always)
    private static func quantize(_ value: Int, mf: Int, round: Int, shift: Int) -> Int {
        let level = min(2047, (abs(value) * mf + round) >> shift)
        return value < 0 ? -level : level
    }

    @inline(__always)
    private static func clip(_ v: Int) -> UInt8 { UInt8(max(0, min(255, v))) }

    // MARK: - Luma

    /// Intra 16×16: residual against `predY`, DC Hadamard, AC; levels into `dcY` / `levelsY`, the
    /// reconstruction into `recY`. Returns whether any AC level is non-zero.
    private func lumaIntra16(_ f: I420Frame, _ mbx: Int, _ mby: Int, qp: Int) -> Bool {
        let x0 = mbx * 16, y0 = mby * 16
        let qbits = 15 + qp / 6, round = (1 << qbits) / 3, m = qp % 6
        for b in 0..<16 {
            let bx = b % 4, by = b / 4
            for y in 0..<4 {
                for x in 0..<4 {
                    let py = by * 4 + y, px = bx * 4 + x
                    block[y * 4 + x] = Int(f.y[(y0 + py) * width + x0 + px]) - predY[py * 16 + px]
                }
            }
            forward4x4(into: b * 16)
        }
        // DC: Hadamard of the 16 DC coefficients (raster by block position), halved, quantised.
        for b in 0..<16 { block[b] = coef[b * 16] }
        hadamard4x4()
        var anyAC = false
        for b in 0..<16 {
            dcY[b] = Self.quantize(block[b] / 2, mf: Int(SoftH264Tables.quantMF[m][0]), round: 2 * round,
                                   shift: qbits + 1)
        }
        for b in 0..<16 {
            levelsY[b * 16] = 0
            for p in 1..<16 {
                let level = Self.quantize(coef[b * 16 + p], mf: Int(SoftH264Tables.quantMF[m][SoftH264Tables.positionClass[p]]),
                                          round: round, shift: qbits)
                levelsY[b * 16 + p] = level
                if level != 0 { anyAC = true }
            }
        }
        // Reconstruction: inverse Hadamard + DC scaling (8.5.10), then each block.
        for b in 0..<16 { block[b] = dcY[b] }
        hadamard4x4()
        let scale = 16 * Int(SoftH264Tables.dequantV[m][0])
        var dcScaled = [Int](repeating: 0, count: 16)
        for b in 0..<16 {
            dcScaled[b] = qp >= 36 ? (block[b] * scale) << (qp / 6 - 6)
                : (block[b] * scale + (1 << (5 - qp / 6))) >> (6 - qp / 6)
        }
        for b in 0..<16 {
            let bx = b % 4, by = b / 4
            block[0] = dcScaled[b]
            for p in 1..<16 {
                block[p] = (levelsY[b * 16 + p] * Int(SoftH264Tables.dequantV[m][SoftH264Tables.positionClass[p]])) << (qp / 6)
            }
            inverse4x4()
            for y in 0..<4 {
                for x in 0..<4 {
                    let py = by * 4 + y, px = bx * 4 + x
                    recY[(y0 + py) * width + x0 + px] = Self.clip(predY[py * 16 + px] + block[y * 4 + x])
                }
            }
        }
        return anyAC
    }

    /// 4×4 Hadamard of `block` in place (rows then columns), no scaling.
    private func hadamard4x4() {
        for i in 0..<4 {
            let a = block[i * 4], b = block[i * 4 + 1], c = block[i * 4 + 2], d = block[i * 4 + 3]
            tmp[i * 4] = a + b + c + d
            tmp[i * 4 + 1] = a + b - c - d
            tmp[i * 4 + 2] = a - b - c + d
            tmp[i * 4 + 3] = a - b + c - d
        }
        for j in 0..<4 {
            let a = tmp[j], b = tmp[4 + j], c = tmp[8 + j], d = tmp[12 + j]
            block[j] = a + b + c + d
            block[4 + j] = a + b - c - d
            block[8 + j] = a - b - c + d
            block[12 + j] = a - b + c - d
        }
    }

    /// Inter (mv 0): residual against the reference, all 16 coefficients per block; levels into
    /// `levelsY`, the reconstruction into `recY`. Returns the luma coded_block_pattern.
    private func lumaInter(_ f: I420Frame, _ mbx: Int, _ mby: Int, qp: Int) -> Int {
        let x0 = mbx * 16, y0 = mby * 16
        let qbits = 15 + qp / 6, round = (1 << qbits) / 6, m = qp % 6
        var cbp = 0
        for b in 0..<16 {
            let bx = b % 4, by = b / 4
            for y in 0..<4 {
                for x in 0..<4 {
                    let o = (y0 + by * 4 + y) * width + x0 + bx * 4 + x
                    block[y * 4 + x] = Int(f.y[o]) - Int(refY[o])
                }
            }
            forward4x4(into: b * 16)
            for p in 0..<16 {
                let level = Self.quantize(coef[b * 16 + p], mf: Int(SoftH264Tables.quantMF[m][SoftH264Tables.positionClass[p]]),
                                          round: round, shift: qbits)
                levelsY[b * 16 + p] = level
                if level != 0 { cbp |= 1 << ((by / 2) * 2 + bx / 2) }
            }
        }
        for b in 0..<16 {
            let bx = b % 4, by = b / 4
            let coded = cbp & (1 << ((by / 2) * 2 + bx / 2)) != 0
            for p in 0..<16 {
                block[p] = coded ? (levelsY[b * 16 + p] * Int(SoftH264Tables.dequantV[m][SoftH264Tables.positionClass[p]])) << (qp / 6) : 0
            }
            inverse4x4()
            for y in 0..<4 {
                for x in 0..<4 {
                    let o = (y0 + by * 4 + y) * width + x0 + bx * 4 + x
                    recY[o] = Self.clip(Int(refY[o]) + block[y * 4 + x])
                }
            }
        }
        return cbp
    }

    // MARK: - Chroma

    /// Both chroma planes against `predC` (intra) or the reference (inter): DC 2×2 + AC levels into
    /// `dcC` / `levelsC`, the reconstruction into `recCb` / `recCr`. Returns the chroma
    /// coded_block_pattern (0 none, 1 DC only, 2 DC and AC).
    private func chroma(_ f: I420Frame, _ mbx: Int, _ mby: Int, qp: Int, intra: Bool) -> Int {
        let qpc = SoftH264Tables.chromaQP(qp)
        let qbits = 15 + qpc / 6, round = (1 << qbits) / (intra ? 3 : 6), m = qpc % 6
        let x0 = mbx * 8, y0 = mby * 8
        var anyDC = false, anyAC = false
        for plane in 0..<2 {
            for b in 0..<4 {
                let bx = b % 2, by = b / 2
                for y in 0..<4 {
                    for x in 0..<4 {
                        let o = (y0 + by * 4 + y) * cw + x0 + bx * 4 + x
                        let src = Int(plane == 0 ? f.cb[o] : f.cr[o])
                        let pred = intra ? predC[plane][(by * 4 + y) * 8 + bx * 4 + x] : Int(plane == 0 ? refCb[o] : refCr[o])
                        block[y * 4 + x] = src - pred
                    }
                }
                forward4x4(into: b * 16)
            }
            let d0 = coef[0], d1 = coef[16], d2 = coef[32], d3 = coef[48]
            let hd = [d0 + d1 + d2 + d3, d0 - d1 + d2 - d3, d0 + d1 - d2 - d3, d0 - d1 - d2 + d3]
            for i in 0..<4 {
                dcC[plane][i] = Self.quantize(hd[i], mf: Int(SoftH264Tables.quantMF[m][0]), round: 2 * round, shift: qbits + 1)
                if dcC[plane][i] != 0 { anyDC = true }
            }
            for b in 0..<4 {
                levelsC[plane][b * 16] = 0
                for p in 1..<16 {
                    let level = Self.quantize(coef[b * 16 + p], mf: Int(SoftH264Tables.quantMF[m][SoftH264Tables.positionClass[p]]),
                                              round: round, shift: qbits)
                    levelsC[plane][b * 16 + p] = level
                    if level != 0 { anyAC = true }
                }
            }
        }
        let cbp = anyAC ? 2 : (anyDC ? 1 : 0)
        let scale = 16 * Int(SoftH264Tables.dequantV[m][0])
        for plane in 0..<2 {
            let c = dcC[plane]
            let f0 = c[0] + c[1] + c[2] + c[3], f1 = c[0] - c[1] + c[2] - c[3]
            let f2 = c[0] + c[1] - c[2] - c[3], f3 = c[0] - c[1] - c[2] + c[3]
            let dc = [f0, f1, f2, f3].map { (($0 * scale) << (qpc / 6)) >> 5 }
            for b in 0..<4 {
                let bx = b % 2, by = b / 2
                block[0] = cbp > 0 ? dc[b] : 0
                for p in 1..<16 {
                    block[p] = cbp == 2 ? (levelsC[plane][b * 16 + p] * Int(SoftH264Tables.dequantV[m][SoftH264Tables.positionClass[p]])) << (qpc / 6) : 0
                }
                inverse4x4()
                for y in 0..<4 {
                    for x in 0..<4 {
                        let o = (y0 + by * 4 + y) * cw + x0 + bx * 4 + x
                        let pred = intra ? predC[plane][(by * 4 + y) * 8 + bx * 4 + x] : Int(plane == 0 ? refCb[o] : refCr[o])
                        let v = Self.clip(pred + block[y * 4 + x])
                        if plane == 0 { recCb[o] = v } else { recCr[o] = v }
                    }
                }
            }
        }
        return cbp
    }

    // MARK: - Macroblock layers

    private func encodeIntra(_ w: inout H264BitWriter, _ f: I420Frame, _ mbx: Int, _ mby: Int, qp: Int, inPSlice: Bool) {
        let mode = chooseIntraMode(f, mbx, mby).mode
        let anyAC = lumaIntra16(f, mbx, mby, qp: qp)
        predictChromaDC(mbx, mby)
        let cbpChroma = chroma(f, mbx, mby, qp: qp, intra: true)
        let cbpLuma = anyAC ? 15 : 0
        storeLumaCounts(mbx, mby, intra16: true, coded: anyAC ? 0xF : 0)
        storeChromaCounts(mbx, mby, cbpChroma: cbpChroma)

        w.ue((inPSlice ? 5 : 0) + 1 + mode + 4 * cbpChroma + (cbpLuma == 15 ? 12 : 0))
        w.ue(0)    // intra_chroma_pred_mode: DC
        w.se(0)    // mb_qp_delta
        for i in 0..<16 { scan[i] = dcY[SoftH264Tables.zigzag[i]] }
        writeResidual(&w, count: 16, nC: lumaNC(mbx * 4, mby * 4))
        if cbpLuma == 15 {
            for blk in 0..<16 {
                let bx = SoftH264Tables.lumaBlockX[blk], by = SoftH264Tables.lumaBlockY[blk]
                let b = by * 4 + bx
                for i in 1..<16 { scan[i - 1] = levelsY[b * 16 + SoftH264Tables.zigzag[i]] }
                writeResidual(&w, count: 15, nC: lumaNC(mbx * 4 + bx, mby * 4 + by))
            }
        }
        writeChroma(&w, mbx, mby, cbpChroma: cbpChroma)
    }

    /// P_L0_16x16 with a zero motion vector. Returns false (and writes nothing) when nothing would be
    /// coded: the caller counts it as P_Skip, which reconstructs the same picture.
    private func encodeInter(_ w: inout H264BitWriter, _ f: I420Frame, _ mbx: Int, _ mby: Int, qp: Int, skipRun: Int) -> Bool {
        let cbpLuma = lumaInter(f, mbx, mby, qp: qp)
        let cbpChroma = chroma(f, mbx, mby, qp: qp, intra: false)
        let cbp = cbpLuma | (cbpChroma << 4)
        storeLumaCounts(mbx, mby, intra16: false, coded: cbpLuma)
        storeChromaCounts(mbx, mby, cbpChroma: cbpChroma)
        if cbp == 0 { return false }

        w.ue(skipRun)                                   // mb_skip_run
        w.ue(0)                                         // mb_type: P_L0_16x16
        w.se(0); w.se(0)                                // mvd_l0 (the prediction is always (0, 0))
        w.ue(Int(SoftH264Tables.interCBPCodeNum[cbp]))  // coded_block_pattern
        w.se(0)                                         // mb_qp_delta
        for blk in 0..<16 where cbpLuma & (1 << (blk / 4)) != 0 {
            let bx = SoftH264Tables.lumaBlockX[blk], by = SoftH264Tables.lumaBlockY[blk]
            let b = by * 4 + bx
            for i in 0..<16 { scan[i] = levelsY[b * 16 + SoftH264Tables.zigzag[i]] }
            writeResidual(&w, count: 16, nC: lumaNC(mbx * 4 + bx, mby * 4 + by))
        }
        writeChroma(&w, mbx, mby, cbpChroma: cbpChroma)
        return true
    }

    private func writeChroma(_ w: inout H264BitWriter, _ mbx: Int, _ mby: Int, cbpChroma: Int) {
        guard cbpChroma > 0 else { return }
        for plane in 0..<2 {
            for i in 0..<4 { scan[i] = dcC[plane][i] }
            writeResidual(&w, count: 4, nC: -1)
        }
        guard cbpChroma == 2 else { return }
        for plane in 0..<2 {
            for b in 0..<4 {
                for i in 1..<16 { scan[i - 1] = levelsC[plane][b * 16 + SoftH264Tables.zigzag[i]] }
                writeResidual(&w, count: 15, nC: chromaNC(plane, mbx * 2 + b % 2, mby * 2 + b / 2))
            }
        }
    }

    // MARK: - nC bookkeeping

    /// Stores TotalCoeff of each luma block: AC levels (Intra 16×16) or all levels (inter) of the
    /// coded 8×8 quadrants (`coded` bits), 0 elsewhere.
    private func storeLumaCounts(_ mbx: Int, _ mby: Int, intra16: Bool, coded: Int) {
        let stride = mbW * 4
        for b in 0..<16 {
            let bx = b % 4, by = b / 4
            var n = 0
            if coded & (1 << ((by / 2) * 2 + bx / 2)) != 0 {
                for p in (intra16 ? 1 : 0)..<16 where levelsY[b * 16 + p] != 0 { n += 1 }
            }
            nzY[(mby * 4 + by) * stride + mbx * 4 + bx] = UInt8(n)
        }
    }

    private func storeChromaCounts(_ mbx: Int, _ mby: Int, cbpChroma: Int) {
        let stride = mbW * 2
        for plane in 0..<2 {
            for b in 0..<4 {
                var n = 0
                if cbpChroma == 2 { for p in 1..<16 where levelsC[plane][b * 16 + p] != 0 { n += 1 } }
                let i = (mby * 2 + b / 2) * stride + mbx * 2 + b % 2
                if plane == 0 { nzCb[i] = UInt8(n) } else { nzCr[i] = UInt8(n) }
            }
        }
    }

    private func lumaNC(_ bx: Int, _ by: Int) -> Int {
        let stride = mbW * 4
        let left = bx > 0, top = by > 0
        let a = left ? Int(nzY[by * stride + bx - 1]) : 0
        let b = top ? Int(nzY[(by - 1) * stride + bx]) : 0
        if left && top { return (a + b + 1) >> 1 }
        return left ? a : (top ? b : 0)
    }

    private func chromaNC(_ plane: Int, _ bx: Int, _ by: Int) -> Int {
        let stride = mbW * 2
        let nz = plane == 0 ? nzCb : nzCr
        let left = bx > 0, top = by > 0
        let a = left ? Int(nz[by * stride + bx - 1]) : 0
        let b = top ? Int(nz[(by - 1) * stride + bx]) : 0
        if left && top { return (a + b + 1) >> 1 }
        return left ? a : (top ? b : 0)
    }

    // MARK: - CAVLC residual_block

    /// Writes `scan[0..<count]` (levels in scan order) as residual_block_cavlc with `count` =
    /// maxNumCoeff (16, 15 or 4 for chroma DC, which takes nC = −1).
    private func writeResidual(_ w: inout H264BitWriter, count: Int, nC: Int) {
        var total = 0
        var i = count - 1
        while i >= 0 {
            if scan[i] != 0 {
                nzVal[total] = scan[i]
                nzPos[total] = i
                total += 1
            }
            i -= 1
        }
        var trailingOnes = 0
        while trailingOnes < min(3, total) && abs(nzVal[trailingOnes]) == 1 { trailingOnes += 1 }

        let index = total * 4 + trailingOnes
        if nC == -1 {
            w.u(Int(SoftH264Tables.chromaDCCoeffTokenLength[index]), Int(SoftH264Tables.chromaDCCoeffTokenCode[index]))
        } else {
            let table = nC < 2 ? 0 : (nC < 4 ? 1 : (nC < 8 ? 2 : 3))
            w.u(Int(SoftH264Tables.coeffTokenLength[table][index]), Int(SoftH264Tables.coeffTokenCode[table][index]))
        }
        guard total > 0 else { return }

        for k in 0..<trailingOnes { w.u(1, nzVal[k] < 0 ? 1 : 0) }
        var suffixLength = total > 10 && trailingOnes < 3 ? 1 : 0
        for k in trailingOnes..<total {
            let level = nzVal[k]
            var levelCode = level > 0 ? 2 * level - 2 : -2 * level - 1
            if k == trailingOnes && trailingOnes < 3 { levelCode -= 2 }
            if suffixLength == 0 {
                if levelCode < 14 {
                    w.u(levelCode, 0); w.u(1, 1)
                } else if levelCode < 30 {
                    w.u(14, 0); w.u(1, 1); w.u(4, levelCode - 14)
                } else {
                    w.u(15, 0); w.u(1, 1); w.u(12, min(4095, levelCode - 30))
                }
            } else {
                if levelCode < (15 << suffixLength) {
                    w.u(levelCode >> suffixLength, 0); w.u(1, 1)
                    w.u(suffixLength, levelCode & ((1 << suffixLength) - 1))
                } else {
                    w.u(15, 0); w.u(1, 1); w.u(12, min(4095, levelCode - (15 << suffixLength)))
                }
            }
            if suffixLength == 0 { suffixLength = 1 }
            if abs(level) > (3 << (suffixLength - 1)) && suffixLength < 6 { suffixLength += 1 }
        }

        var zerosLeft = nzPos[0] + 1 - total
        if total < count {
            if count == 4 {
                w.u(Int(SoftH264Tables.chromaDCTotalZerosLength[total - 1][zerosLeft]),
                    Int(SoftH264Tables.chromaDCTotalZerosCode[total - 1][zerosLeft]))
            } else {
                w.u(Int(SoftH264Tables.totalZerosLength[total - 1][zerosLeft]),
                    Int(SoftH264Tables.totalZerosCode[total - 1][zerosLeft]))
            }
        }
        var k = 0
        while k < total - 1 && zerosLeft > 0 {
            let run = nzPos[k] - nzPos[k + 1] - 1
            let row = min(zerosLeft, 7) - 1
            w.u(Int(SoftH264Tables.runBeforeLength[row][run]), Int(SoftH264Tables.runBeforeCode[row][run]))
            zerosLeft -= run
            k += 1
        }
    }
}
