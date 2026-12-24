// SPDX-License-Identifier: AGPL-3.0-or-later
// Locked iPhone, Phase 1: the CAVLC code tables of ITU-T H.264 (clause 9.2) that RoadTrip's own CPU
// encoder (`SoftH264Encoder`) writes. Written from the standard's tables; `SoftH264TablesTests` checks
// that every table is a prefix code, and `SoftH264EncoderTests` decodes the encoder's output with
// ffmpeg (when it is installed) and compares it bit-exactly with the encoder's own reconstruction.

enum SoftH264Tables {
    /// coeff_token (Table 9-5) for 0 ≤ nC < 2, 2 ≤ nC < 4, 4 ≤ nC < 8 and 8 ≤ nC: code length and value,
    /// indexed `totalCoeff * 4 + trailingOnes`.
    static let coeffTokenLength: [[UInt8]] = [
        [1, 0, 0, 0,
         6, 2, 0, 0, 8, 6, 3, 0, 9, 8, 7, 5, 10, 9, 8, 6,
         11, 10, 9, 7, 13, 11, 10, 8, 13, 13, 11, 9, 13, 13, 13, 10,
         14, 14, 13, 11, 14, 14, 14, 13, 15, 15, 14, 14, 15, 15, 15, 14,
         16, 15, 15, 15, 16, 16, 16, 15, 16, 16, 16, 16, 16, 16, 16, 16],
        [2, 0, 0, 0,
         6, 2, 0, 0, 6, 5, 3, 0, 7, 6, 6, 4, 8, 6, 6, 4,
         8, 7, 7, 5, 9, 8, 8, 6, 11, 9, 9, 6, 11, 11, 11, 7,
         12, 11, 11, 9, 12, 12, 12, 11, 12, 12, 12, 11, 13, 13, 13, 12,
         13, 13, 13, 13, 13, 14, 13, 13, 14, 14, 14, 13, 14, 14, 14, 14],
        [4, 0, 0, 0,
         6, 4, 0, 0, 6, 5, 4, 0, 6, 5, 5, 4, 7, 5, 5, 4,
         7, 5, 5, 4, 7, 6, 6, 4, 7, 6, 6, 4, 8, 7, 7, 5,
         8, 8, 7, 6, 9, 8, 8, 7, 9, 9, 8, 8, 9, 9, 9, 8,
         10, 9, 9, 9, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10],
        [6, 0, 0, 0,
         6, 6, 0, 0, 6, 6, 6, 0, 6, 6, 6, 6, 6, 6, 6, 6,
         6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6,
         6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6,
         6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6],
    ]
    static let coeffTokenCode: [[UInt16]] = [
        [1, 0, 0, 0,
         5, 1, 0, 0, 7, 4, 1, 0, 7, 6, 5, 3, 7, 6, 5, 3,
         7, 6, 5, 4, 15, 6, 5, 4, 11, 14, 5, 4, 8, 10, 13, 4,
         15, 14, 9, 4, 11, 10, 13, 12, 15, 14, 9, 12, 11, 10, 13, 8,
         15, 1, 9, 12, 11, 14, 13, 8, 7, 10, 9, 12, 4, 6, 5, 8],
        [3, 0, 0, 0,
         11, 2, 0, 0, 7, 7, 3, 0, 7, 10, 9, 5, 7, 6, 5, 4,
         4, 6, 5, 6, 7, 6, 5, 8, 15, 6, 5, 4, 11, 14, 13, 4,
         15, 10, 9, 4, 11, 14, 13, 12, 8, 10, 9, 8, 15, 14, 13, 12,
         11, 10, 9, 12, 7, 11, 6, 8, 9, 8, 10, 1, 7, 6, 5, 4],
        [15, 0, 0, 0,
         15, 14, 0, 0, 11, 15, 13, 0, 8, 12, 14, 12, 15, 10, 11, 11,
         11, 8, 9, 10, 9, 14, 13, 9, 8, 10, 9, 8, 15, 14, 13, 13,
         11, 14, 10, 12, 15, 10, 13, 12, 11, 14, 9, 12, 8, 10, 13, 8,
         13, 7, 9, 12, 9, 12, 11, 10, 5, 8, 7, 6, 1, 4, 3, 2],
        [3, 0, 0, 0,
         0, 1, 0, 0, 4, 5, 6, 0, 8, 9, 10, 11, 12, 13, 14, 15,
         16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31,
         32, 33, 34, 35, 36, 37, 38, 39, 40, 41, 42, 43, 44, 45, 46, 47,
         48, 49, 50, 51, 52, 53, 54, 55, 56, 57, 58, 59, 60, 61, 62, 63],
    ]

    /// coeff_token for nC = −1 (chroma DC, 4:2:0), indexed `totalCoeff * 4 + trailingOnes`.
    static let chromaDCCoeffTokenLength: [UInt8] = [2, 0, 0, 0, 6, 1, 0, 0, 6, 6, 3, 0, 6, 7, 7, 6, 6, 8, 8, 7]
    static let chromaDCCoeffTokenCode: [UInt16] = [1, 0, 0, 0, 7, 1, 0, 0, 4, 6, 1, 0, 3, 3, 2, 5, 2, 3, 2, 0]

    /// total_zeros for 4×4 blocks (Tables 9-7, 9-8), row `totalCoeff − 1`, column total_zeros.
    static let totalZerosLength: [[UInt8]] = [
        [1, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, 8, 8, 9, 9, 9],
        [3, 3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 6, 6, 6, 6],
        [4, 3, 3, 3, 4, 4, 3, 3, 4, 5, 5, 6, 5, 6],
        [5, 3, 4, 4, 3, 3, 3, 4, 3, 4, 5, 5, 5],
        [4, 4, 4, 3, 3, 3, 3, 3, 4, 5, 4, 5],
        [6, 5, 3, 3, 3, 3, 3, 3, 4, 3, 6],
        [6, 5, 3, 3, 3, 2, 3, 4, 3, 6],
        [6, 4, 5, 3, 2, 2, 3, 3, 6],
        [6, 6, 4, 2, 2, 3, 2, 5],
        [5, 5, 3, 2, 2, 2, 4],
        [4, 4, 3, 3, 1, 3],
        [4, 4, 2, 1, 3],
        [3, 3, 1, 2],
        [2, 2, 1],
        [1, 1],
    ]
    static let totalZerosCode: [[UInt8]] = [
        [1, 3, 2, 3, 2, 3, 2, 3, 2, 3, 2, 3, 2, 3, 2, 1],
        [7, 6, 5, 4, 3, 5, 4, 3, 2, 3, 2, 3, 2, 1, 0],
        [5, 7, 6, 5, 4, 3, 4, 3, 2, 3, 2, 1, 1, 0],
        [3, 7, 5, 4, 6, 5, 4, 3, 3, 2, 2, 1, 0],
        [5, 4, 3, 7, 6, 5, 4, 3, 2, 1, 1, 0],
        [1, 1, 7, 6, 5, 4, 3, 2, 1, 1, 0],
        [1, 1, 5, 4, 3, 3, 2, 1, 1, 0],
        [1, 1, 1, 3, 3, 2, 2, 1, 0],
        [1, 0, 1, 3, 2, 1, 1, 1],
        [1, 0, 1, 3, 2, 1, 1],
        [0, 1, 1, 2, 1, 3],
        [0, 1, 1, 1, 1],
        [0, 1, 1, 1],
        [0, 1, 1],
        [0, 1],
    ]

    /// total_zeros for chroma DC 2×2 (Table 9-9a), row `totalCoeff − 1`.
    static let chromaDCTotalZerosLength: [[UInt8]] = [[1, 2, 3, 3], [1, 2, 2], [1, 1]]
    static let chromaDCTotalZerosCode: [[UInt8]] = [[1, 1, 1, 0], [1, 1, 0], [1, 0]]

    /// run_before (Table 9-10), row `min(zerosLeft, 7) − 1`, column run_before.
    static let runBeforeLength: [[UInt8]] = [
        [1, 1],
        [1, 2, 2],
        [2, 2, 2, 2],
        [2, 2, 2, 3, 3],
        [2, 2, 3, 3, 3, 3],
        [2, 3, 3, 3, 3, 3, 3],
        [3, 3, 3, 3, 3, 3, 3, 4, 5, 6, 7, 8, 9, 10, 11],
    ]
    static let runBeforeCode: [[UInt8]] = [
        [1, 0],
        [1, 1, 0],
        [3, 2, 1, 0],
        [3, 2, 1, 1, 0],
        [3, 2, 3, 2, 1, 0],
        [3, 0, 1, 3, 2, 5, 4],
        [7, 6, 5, 4, 3, 2, 1, 1, 1, 1, 1, 1, 1, 1, 1],
    ]

    /// coded_block_pattern → codeNum of me(v) for inter macroblocks (Table 9-4, ChromaArrayType 1).
    static let interCBPCodeNum: [UInt8] = {
        let codeNumToCBP: [UInt8] = [
            0, 16, 1, 2, 4, 8, 32, 3, 5, 10, 12, 15, 47, 7, 11, 13,
            14, 6, 9, 31, 35, 37, 42, 44, 33, 34, 36, 40, 39, 43, 45, 46,
            17, 18, 20, 24, 19, 21, 26, 28, 23, 27, 29, 30, 22, 25, 38, 41,
        ]
        var inverse = [UInt8](repeating: 0, count: 48)
        for (code, cbp) in codeNumToCBP.enumerated() { inverse[Int(cbp)] = UInt8(code) }
        return inverse
    }()

    /// Frame zig-zag scan of a 4×4 block: scan index → raster index (row × 4 + column).
    static let zigzag: [Int] = [0, 1, 4, 8, 5, 2, 3, 6, 9, 12, 13, 10, 7, 11, 14, 15]

    /// Forward quantisation multipliers MF and dequantisation scales v, by `qp % 6` and position class
    /// (0: both coordinates even, 1: both odd, 2: mixed).
    static let quantMF: [[Int32]] = [
        [13107, 5243, 8066], [11916, 4660, 7490], [10082, 4194, 6554],
        [9362, 3647, 5825], [8192, 3355, 5243], [7282, 2893, 4559],
    ]
    static let dequantV: [[Int32]] = [
        [10, 16, 13], [11, 18, 14], [13, 20, 16], [14, 23, 18], [16, 25, 20], [18, 29, 23],
    ]
    /// Position class of each raster index of a 4×4 block.
    static let positionClass: [Int] = (0..<16).map { i in
        let r = i / 4, c = i % 4
        if r % 2 == 0 && c % 2 == 0 { return 0 }
        if r % 2 == 1 && c % 2 == 1 { return 1 }
        return 2
    }

    /// QPc from qPI (Table 8-15).
    static func chromaQP(_ qpi: Int) -> Int {
        let q = max(0, min(51, qpi))
        if q < 30 { return q }
        let table = [29, 30, 31, 32, 32, 33, 34, 34, 35, 35, 36, 36, 37, 37, 37, 38, 38, 38, 39, 39, 39, 39]
        return table[q - 30]
    }

    /// Luma 4×4 block index (coding order) → block x, y (in 4×4 units) inside the macroblock.
    static let lumaBlockX: [Int] = [0, 1, 0, 1, 2, 3, 2, 3, 0, 1, 0, 1, 2, 3, 2, 3]
    static let lumaBlockY: [Int] = [0, 0, 1, 1, 0, 0, 1, 1, 2, 2, 3, 3, 2, 2, 3, 3]
}
