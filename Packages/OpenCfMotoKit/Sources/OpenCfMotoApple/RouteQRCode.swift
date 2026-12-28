// SPDX-License-Identifier: AGPL-3.0-or-later
// The code of a shared route as its squares, so the app draws it with its own look and keeps the middle for the logo.
// What the logo covers is made up by the code's own error correction (RouteQRCodeTests reads it back).

#if canImport(CoreImage)
import CoreGraphics
import CoreImage

public struct RouteQRCode: Sendable, Equatable {
    /// Squares per side, without the quiet edge.
    public let side: Int
    /// Row by row from the top left; the ones under the logo are off.
    public let isDark: [Bool]
    /// Squares per side kept free in the middle.
    public let hole: Int

    /// Part of the side the logo takes.
    static let holeShare = 0.17

    /// nil: too long for a code.
    public init?(_ text: String) {
        // Short ones can lose a quarter of themselves; the long ones would become too fine for a phone's camera.
        let level = text.utf8.count <= 500 ? "Q" : "M"
        guard let filter = CIFilter(name: "CIQRCodeGenerator") else { return nil }
        filter.setValue(Data(text.utf8), forKey: "inputMessage")
        filter.setValue(level, forKey: "inputCorrectionLevel")
        guard let image = filter.outputImage else { return nil }
        let whole = Int(image.extent.width.rounded())
        guard whole > 20, whole == Int(image.extent.height.rounded()) else { return nil }
        var grey = [UInt8](repeating: 255, count: whole * whole)
        let context = CIContext(options: [.workingColorSpace: NSNull(), .outputColorSpace: NSNull()])
        var pixels = [UInt8](repeating: 255, count: whole * whole * 4)
        pixels.withUnsafeMutableBytes { raw in
            context.render(image, toBitmap: raw.baseAddress!, rowBytes: whole * 4, bounds: image.extent, format: .RGBA8, colorSpace: nil)
        }
        for i in grey.indices { grey[i] = pixels[i * 4] }
        // The generator leaves a light edge around the squares.
        guard let first = grey.firstIndex(where: { $0 < 128 }) else { return nil }
        let edge = first / whole, n = whole - 2 * edge
        guard n >= 21, (n - 17) % 4 == 0 else { return nil }
        side = n
        var h = Int((Double(n) * Self.holeShare).rounded(.up))
        if h % 2 != n % 2 { h += 1 }
        hole = h
        let free = (n - h) / 2 ..< (n + h) / 2
        isDark = (0 ..< n * n).map { k in
            let (row, column) = (k / n, k % n)
            return !(free.contains(row) && free.contains(column)) && grey[(row + edge) * whole + column + edge] < 128
        }
    }

    public func isDark(row: Int, column: Int) -> Bool { isDark[row * side + column] }
}
#endif
