// SPDX-License-Identifier: AGPL-3.0-or-later
// The deck's half of the micro-animations (design «Movimiento»), each one telling something and all of them still
// with Reduce Motion:
// 01 «El toque viaja»: the button sinks (120 ms, amber) — `DeckTapFlash`; the spark and its landing are DeckThread's.
// 02 «Canción nueva»: the new cover tints the deck's background (600 ms) — `DeckBackdrop`, `DeckCoverTint`; the dash's
//    song card takes the same colour (EcoModel.setCoverTint → DashEco.songTint).
// 03 «Giro cerca»: from 300 m the deck's left edge beats with the dash's turn card, faster as the turn comes, and
//    sweeps once when it is taken — `DeckTurnEdge` (one clock: EcoModel.turnBeat()).
// 05 «Apagas y enciendes»: «Retomar» breathes (4 s) while the bike is off — `DeckBreath`; the thread dims (DeckThread).
import OpenCfMotoAppModel
import OpenCfMotoCore
import SwiftUI
import UIKit

// MARK: - 02 «Canción nueva»

/// The cover's colour: the most vivid of an 8 × 8 reduction of the image (the plain average of a cover is mud), or the
/// average when nothing in it is vivid. Off the main thread: it decodes the image.
enum DeckCoverTint {
    static func rgb(from data: Data) -> UInt32? {
        guard let image = UIImage(data: data)?.cgImage else { return nil }
        let side = 8
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        let drawn: Bool = pixels.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8,
                                          bytesPerRow: side * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.interpolationQuality = .medium
            context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard drawn else { return nil }
        var best: (score: Double, rgb: (Double, Double, Double))?
        var sum = (0.0, 0.0, 0.0)
        for i in stride(from: 0, to: pixels.count, by: 4) {
            let r = Double(pixels[i]) / 255, g = Double(pixels[i + 1]) / 255, b = Double(pixels[i + 2]) / 255
            sum.0 += r; sum.1 += g; sum.2 += b
            let hi = max(r, g, b), lo = min(r, g, b)
            let saturation = hi > 0 ? (hi - lo) / hi : 0
            let score = saturation * hi
            if hi > 0.25, saturation > 0.3, score > (best?.score ?? 0) { best = (score, (r, g, b)) }
        }
        let n = Double(side * side)
        let (r, g, b) = best?.rgb ?? (sum.0 / n, sum.1 / n, sum.2 / n)
        func byte(_ v: Double) -> UInt32 { UInt32(max(0, min(255, (v * 255).rounded()))) }
        return byte(r) << 16 | byte(g) << 8 | byte(b)
    }
}

/// The deck's background: black, tinted with the cover's colour (about 18 %, as in the design: #FF8A3D → #2B140C).
struct DeckBackdrop: View {
    let tint: UInt32?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            Color.black
            if let tint {
                Color(hex: tint).opacity(0.18)
                    .transition(.opacity)
            }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.6), value: tint)
        .ignoresSafeArea()
    }
}

// MARK: - 03 «Giro cerca»

/// The amber bar on the deck's left edge: from 300 m it beats with the dash's turn card (15 % ↔ 100 %), and a light
/// band runs down it when the turn is taken. Reduce Motion: a steady bar while the turn is near, no sweep.
struct DeckTurnEdge: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let eco = model.deck.eco
        let near = eco.turnNearM != nil
        let sweeping = eco.turnPassedAt != nil
        Group {
            if reduceMotion {
                Rectangle().fill(Theme.brand.opacity(near ? 0.6 : 0))
            } else if near || sweeping {
                TimelineView(.animation(minimumInterval: 1.0 / 30)) { _ in
                    GeometryReader { proxy in
                        let beat = eco.turnBeat()
                        ZStack(alignment: .top) {
                            Rectangle().fill(Theme.brand.opacity(beat.map { 0.15 + 0.85 * $0 } ?? 0))
                            if let t = eco.turnSweep() {
                                let band = proxy.size.height * 0.35
                                LinearGradient(colors: [Color(hex: 0xFFE2A3).opacity(0), Color(hex: 0xFFE2A3),
                                                        Color(hex: 0xFFE2A3).opacity(0)],
                                               startPoint: .top, endPoint: .bottom)
                                    .frame(height: band)
                                    .offset(y: -band + (proxy.size.height + band) * t)
                                    .opacity(1 - t * 0.6)
                            }
                        }
                    }
                }
            }
        }
        .frame(width: 7)
        .frame(maxHeight: .infinity)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

// MARK: - 05 «Apagas y enciendes»

/// «Retomar» breathes while the bike is off: an amber glow that swells over a 4 s breath, dips, swells and goes
/// (design keyframes: nothing to 18 %, 34 px at 34–58 % with a 14-px dip at 46 %, nothing from 74 %).
struct DeckBreath: ViewModifier {
    let active: Bool
    let cornerRadius: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let period = 4.0

    /// (radius, opacity) at `k` (0…1 of the breath).
    static func glow(_ k: Double) -> (radius: Double, opacity: Double) {
        func lerp(_ a: (Double, Double), _ b: (Double, Double), _ t: Double) -> (Double, Double) {
            (a.0 + (b.0 - a.0) * t, a.1 + (b.1 - a.1) * t)
        }
        let none = (0.0, 0.0), full = (34.0, 0.45), dip = (14.0, 0.2)
        let v: (Double, Double)
        switch k {
        case ..<0.18: v = none
        case ..<0.34: v = lerp(none, full, (k - 0.18) / 0.16)
        case ..<0.40: v = full
        case ..<0.46: v = lerp(full, dip, (k - 0.40) / 0.06)
        case ..<0.52: v = lerp(dip, full, (k - 0.46) / 0.06)
        case ..<0.58: v = full
        case ..<0.74: v = lerp(full, none, (k - 0.58) / 0.16)
        default: v = none
        }
        return (v.0, v.1)
    }

    func body(content: Content) -> some View {
        if active, !reduceMotion {
            content.background {
                TimelineView(.animation(minimumInterval: 1.0 / 30)) { context in
                    let t = context.date.timeIntervalSinceReferenceDate
                    let g = Self.glow(t.truncatingRemainder(dividingBy: Self.period) / Self.period)
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(Theme.brand.opacity(0.001))
                        .shadow(color: Theme.brand.opacity(g.opacity), radius: g.radius / 2)
                }
            }
        } else {
            content
        }
    }
}

// MARK: - 01 «El toque viaja»

/// The tap: the button sinks to 88 % and flashes amber in 120 ms, then springs back — even for a tap too quick for
/// the pressed state to show. Reduce Motion: the flash alone.
struct DeckTapFlash: ViewModifier {
    let trigger: Int
    let cornerRadius: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    struct Press {
        var scale = 1.0
        var flash = 0.0
    }

    func body(content: Content) -> some View {
        content.keyframeAnimator(initialValue: Press(), trigger: trigger) { view, press in
            view
                .overlay {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(Theme.brand.opacity(press.flash))
                        .allowsHitTesting(false)
                }
                .scaleEffect(reduceMotion ? 1 : press.scale)
        } keyframes: { _ in
            KeyframeTrack(\.scale) {
                CubicKeyframe(0.88, duration: 0.12)
                SpringKeyframe(1, duration: 0.21, spring: .snappy)
            }
            KeyframeTrack(\.flash) {
                LinearKeyframe(0.55, duration: 0.12)
                LinearKeyframe(0, duration: 0.21)
            }
        }
    }
}
