// SPDX-License-Identifier: AGPL-3.0-or-later
// The code of a shared route is read back from its squares with the logo's place left empty, short and at the limit.
#if canImport(CoreImage)
import CoreGraphics
import CoreImage
import XCTest
@testable import OpenCfMotoApple
@testable import OpenCfMotoCore

final class RouteQRCodeTests: XCTestCase {
    /// The code as the app draws it, `unit` pixels a square, with a mark over the free middle.
    private func picture(_ code: RouteQRCode, unit: Int) throws -> CGImage {
        let edge = 4, size = (code.side + 2 * edge) * unit
        let context = try XCTUnwrap(CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                                              space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue))
        context.setFillColor(gray: 0.95, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: size, height: size))
        context.setFillColor(gray: 0.04, alpha: 1)
        for row in 0 ..< code.side {
            for column in 0 ..< code.side where code.isDark(row: row, column: column) {
                context.fill(CGRect(x: (column + edge) * unit, y: size - (row + edge + 1) * unit, width: unit, height: unit))
            }
        }
        let hole = CGFloat(code.hole * unit), middle = CGFloat(size) / 2
        context.fillEllipse(in: CGRect(x: middle - hole * 0.35, y: middle - hole * 0.35, width: hole * 0.7, height: hole * 0.7))
        return try XCTUnwrap(context.makeImage())
    }

    private func read(_ image: CGImage) -> String? {
        let detector = CIDetector(ofType: CIDetectorTypeQRCode, context: nil, options: [CIDetectorAccuracy: CIDetectorAccuracyHigh])
        return detector?.features(in: CIImage(cgImage: image)).compactMap { ($0 as? CIQRCodeFeature)?.messageString }.first
    }

    func testAnyLengthUpToTheLimitIsReadBack() throws {
        for length in [80, 200, 350, 500, 501, 700, 900, SharedRoute.maxQRLength] {
            var text = SharedRoute.page + "#"
            var seed: UInt64 = UInt64(length)
            let letters = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_")
            while text.utf8.count < length {
                seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
                text.append(letters[Int(seed >> 40) % letters.count])
            }
            let code = try XCTUnwrap(RouteQRCode(text), "\(length)")
            XCTAssertEqual((code.side - 17) % 4, 0)
            XCTAssertEqual(code.hole % 2, code.side % 2)
            XCTAssertEqual(read(try picture(code, unit: 8)), text, "\(length) characters, \(code.side) squares")
        }
    }

    func testItsCornersAreWhereACodeHasThem() throws {
        let code = try XCTUnwrap(RouteQRCode("roadtrip"))
        for (row, column) in [(0, 0), (0, code.side - 7), (code.side - 7, 0)] {
            for k in 0 ..< 7 { XCTAssertTrue(code.isDark(row: row, column: column + k) && code.isDark(row: row + k, column: column)) }
        }
        XCTAssertFalse(code.isDark(row: code.side / 2, column: code.side / 2), "the logo's")
    }
}
#endif
