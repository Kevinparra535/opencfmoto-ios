// SPDX-License-Identifier: AGPL-3.0-or-later
// Home's look (docs/spec/app-features.md §16, design «Home»): the deck stood upright. Black, one amber button, large
// figures, the same thread as the deck and the dash. Sizes are the design's for a 430-pt wide phone; text follows
// the rider's text size up to a limit, and what no longer fits side by side stacks.

import SwiftUI
import UIKit
import OpenCfMotoCore

enum HomeStyle {
    static let tile = Color(hex: 0x11151A)
    static let tileHigh = Color(hex: 0x1C2128)
    static let field = Color(hex: 0x12161B)
    static let bar = Color(hex: 0x0B0E12)
    static let soft = Color(hex: 0xC9CED6)
    static let muted = Color(hex: 0x9AA1AC)
    static let dim = Color(hex: 0x8A919C)
    static let line = Color.white.opacity(0.08)
    static let coral = Color(hex: 0xFF6A62)
    static let mint = Color(hex: 0x5BD69A)
    static let blue = Color(hex: 0x7DB8FF)
    static let cold = Color(hex: 0x5FB8FF)
    static let rain = Color(hex: 0x3E8EF7)
    static let side: CGFloat = 16
}

/// The design's sizes, growing with the rider's text size (not past `limit`, so the page still holds together).
private struct HomeFont: ViewModifier {
    let size: CGFloat
    let weight: Font.Weight
    let design: Font.Design
    let limit: CGFloat
    @ScaledMetric(relativeTo: .body) private var scale: CGFloat = 1

    func body(content: Content) -> some View {
        content.font(.system(size: size * min(max(scale, 0.9), limit), weight: weight, design: design))
    }
}

extension View {
    func homeFont(_ size: CGFloat, _ weight: Font.Weight = .semibold, design: Font.Design = .default,
                  limit: CGFloat = 1.7) -> some View {
        modifier(HomeFont(size: size, weight: weight, design: design, limit: limit))
    }

    func homeTile(_ radius: CGFloat, fill: Color = HomeStyle.tile, line: Color = HomeStyle.line,
                  lineWidth: CGFloat = 1) -> some View {
        background(fill, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(line, lineWidth: lineWidth))
    }

    /// Cards rise one after the other (0.5 s); still with Reduce Motion.
    func homeRise(_ delay: Double = 0) -> some View { modifier(HomeRise(delay: delay)) }
}

private struct HomeRise: ViewModifier {
    let delay: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var up = false

    func body(content: Content) -> some View {
        content
            .offset(y: up || reduceMotion ? 0 : 16)
            .opacity(up || reduceMotion ? 1 : 0)
            .onAppear { withAnimation(.easeOut(duration: 0.5).delay(delay)) { up = true } }
    }
}

/// Every Home button sinks a little under the finger.
struct HomePressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        HomePressBody(configuration: configuration)
    }

    private struct HomePressBody: View {
        let configuration: ButtonStyleConfiguration
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            configuration.label
                .brightness(configuration.isPressed ? -0.1 : 0)
                .scaleEffect(configuration.isPressed ? 0.98 : 1)
                .opacity(isEnabled ? 1 : 0.45)
                .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
        }
    }
}

// MARK: - Texts

/// «AUTONOMÍA»: the small caption over a figure or a list.
struct HomeCaption: View {
    let text: Text
    var tint = HomeStyle.muted

    init(_ text: Text, tint: Color = HomeStyle.muted) {
        self.text = text
        self.tint = tint
    }

    var body: some View {
        text
            .homeFont(11, .medium, design: .monospaced)
            .tracking(1.6)
            .textCase(.uppercase)
            .foregroundStyle(tint)
            .lineLimit(2)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// A caption, a large figure with its unit, and a line under it.
struct HomeMetric<Sub: View>: View {
    let label: Text
    let value: String
    var unit = ""
    var prefix = ""
    var symbol: String?
    var tint: Color = Theme.text
    var size: CGFloat = 44
    @ViewBuilder var sub: () -> Sub

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HomeCaption(label)
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                if let symbol {
                    Image(systemName: symbol)
                        .homeFont(size * 0.62, .semibold, limit: 1.3)
                        .foregroundStyle(HomeStyle.soft)
                        .accessibilityHidden(true)
                }
                if !prefix.isEmpty {
                    small(prefix)
                        .padding(.trailing, -3)
                        // Never «tilde 250».
                        .accessibilityLabel(prefix == "<" ? Text("less than") : Text("about"))
                }
                Text(verbatim: value)
                    .homeFont(size, .heavy, limit: 1.3)
                    .tracking(-size * 0.04)
                    .contentTransition(.numericText())
                    .foregroundStyle(tint)
                if !unit.isEmpty { small(unit) }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            sub()
                .homeFont(13.5)
                .foregroundStyle(HomeStyle.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    private func small(_ s: String) -> some View {
        Text(verbatim: s)
            .homeFont(size * 0.42, .semibold, limit: 1.3)
            .foregroundStyle(tint == Theme.text ? HomeStyle.muted : tint)
    }
}

/// Splits «300 km» or «3.120 m» into the figure and its unit.
struct HomeFigure {
    var value: String
    var unit: String

    init(_ text: String) {
        if let i = text.lastIndex(where: { $0 == " " || $0 == "\u{00A0}" }) {
            value = String(text[..<i])
            unit = String(text[text.index(after: i)...])
        } else {
            value = text
            unit = ""
        }
    }
}

// MARK: - Rows

/// One line worth knowing: an icon in a disc, a title, a line under it, and maybe a button.
struct HomeRow<Trailing: View>: View {
    enum Tone { case blue, amber, mint, coral, plain }

    let tone: Tone
    let symbol: String
    var symbolTint: Color?
    let title: Text
    var detail: Text?
    var busy = false
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle().fill(tint.opacity(0.17))
                if busy {
                    ProgressView().tint(tint)
                } else {
                    Image(systemName: symbol)
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(symbolTint ?? tint)
                }
            }
            .frame(width: 38, height: 38)
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                title
                    .homeFont(15.5, .bold)
                    .foregroundStyle(Theme.text)
                detail?
                    .homeFont(13)
                    .foregroundStyle(HomeStyle.muted)
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            trailing()
        }
        .padding(.leading, 12)
        .padding(.trailing, 14)
        .padding(.vertical, 9)
        .frame(minHeight: 60)
        .homeTile(20, fill: fill, line: tone == .plain ? HomeStyle.line : tint.opacity(tone == .coral ? 0.4 : 0.28))
    }

    private var tint: Color {
        switch tone {
        case .blue: return HomeStyle.blue
        case .amber: return Theme.brand
        case .mint: return HomeStyle.mint
        case .coral: return HomeStyle.coral
        case .plain: return HomeStyle.soft
        }
    }

    private var fill: Color {
        switch tone {
        case .blue: return Color(hex: 0x0B1420)
        case .amber: return Color(hex: 0x17130A)
        case .mint: return Color(hex: 0x0B1712)
        case .coral: return Color(hex: 0x1C0F0E)
        case .plain: return HomeStyle.tile
        }
    }
}

extension HomeRow where Trailing == EmptyView {
    init(tone: Tone, symbol: String, symbolTint: Color? = nil, title: Text, detail: Text? = nil, busy: Bool = false) {
        self.init(tone: tone, symbol: symbol, symbolTint: symbolTint, title: title, detail: detail, busy: busy) { EmptyView() }
    }
}

/// The small button at the end of a row.
struct HomeRowButton: View {
    let title: Text
    var tint: Color = Theme.brand
    var filled = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            title
                .homeFont(14, filled ? .heavy : .bold)
                .foregroundStyle(filled ? Color.black : tint)
                .lineLimit(1)
                .padding(.horizontal, 14)
                .frame(minHeight: 44)
                .background(filled ? tint : tint.opacity(0.16), in: RoundedRectangle(cornerRadius: 15, style: .continuous))
        }
        .buttonStyle(HomePressStyle())
    }
}

// MARK: - The one amber button

struct HomePrimaryButton: View {
    let symbol: String
    let title: Text
    var detail: Text?
    var height: CGFloat = 72
    var symbolSize: CGFloat = 24
    /// The deck, the trip to resume and the first scan breathe: the button is waiting for the rider.
    var glows = false
    var busy = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                if busy {
                    ProgressView().tint(.black)
                } else {
                    Image(systemName: symbol)
                        .font(.system(size: symbolSize, weight: .bold))
                        .accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: 3) {
                    title
                        .homeFont(21, .heavy, limit: 1.4)
                        .tracking(-0.4)
                    detail?
                        .homeFont(13, limit: 1.4)
                        .opacity(0.7)
                }
                .lineLimit(2)
                .minimumScaleFactor(0.7)
            }
            .foregroundStyle(.black)
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, minHeight: height)
            .background(Theme.brand, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
        }
        .buttonStyle(HomePressStyle())
        .modifier(HomeGlow(active: glows))
    }
}

/// The amber halo that swells over 4 s.
private struct HomeGlow: ViewModifier {
    let active: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var up = false

    func body(content: Content) -> some View {
        content
            .shadow(color: Theme.brand.opacity(active ? (up ? 0.42 : 0.16) : 0), radius: up ? 26 : 16, y: 8)
            .onAppear {
                guard active, !reduceMotion else { return }
                withAnimation(.easeInOut(duration: 2).repeatForever(autoreverses: true)) { up = true }
            }
    }
}

/// «Deck», «Bolsillo», «Ayuda»: the quiet button beside the amber one.
struct HomeSideButton: View {
    let symbol: String
    let title: Text
    var height: CGFloat = 72
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: symbol)
                    .font(.system(size: 21, weight: .bold))
                    .accessibilityHidden(true)
                title
                    .homeFont(12, .bold, limit: 1.3)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .foregroundStyle(Theme.text)
            .frame(width: 76)
            .frame(minHeight: height)
            .homeTile(28, fill: HomeStyle.tileHigh)
        }
        .buttonStyle(HomePressStyle())
    }
}

/// The outlined button while something runs: what it does, and the word that stops it.
struct HomeWaitingButton: View {
    let symbol: String
    let title: Text
    let cancel: Text
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: symbol)
                    .font(.system(size: 22, weight: .bold))
                    .accessibilityHidden(true)
                title
                    .homeFont(20, .heavy, limit: 1.4)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Spacer(minLength: 8)
                cancel
                    .homeFont(15, .bold, limit: 1.4)
                    .foregroundStyle(HomeStyle.soft)
            }
            .foregroundStyle(Theme.brand)
            .padding(.horizontal, 24)
            .frame(maxWidth: .infinity, minHeight: 72)
            .homeTile(28, fill: Color(hex: 0x17130A), line: Theme.brand.opacity(0.55), lineWidth: 1.5)
        }
        .buttonStyle(HomePressStyle())
    }
}

/// The rounded chip at the header's right: «Detener», «Terminar», ✕.
struct HomeHeaderButton<Content: View>: View {
    var tint: Color = HomeStyle.soft
    var line: Color = HomeStyle.line
    let action: () -> Void
    @ViewBuilder var content: () -> Content

    var body: some View {
        Button(action: action) {
            content()
                .homeFont(15, .bold, limit: 1.15)
                .foregroundStyle(tint)
                .lineLimit(1)
                .padding(.horizontal, 14)
                .frame(minWidth: 48, minHeight: 48)
                .homeTile(16, fill: HomeStyle.tile.opacity(0.92), line: line, lineWidth: 1.5)
        }
        .buttonStyle(HomePressStyle())
    }
}

// MARK: - Drawings

/// One of the design's line drawings, from its SVG path on a 24-point square.
struct LineGlyph: View {
    let lines: String
    /// Centre and radius of its solid dots.
    var dots: [(x: Double, y: Double, r: Double)] = []
    let size: CGFloat

    var body: some View {
        ZStack(alignment: .topLeading) {
            GlyphShape(elements: (try? DashPath(svg: lines))?.elements ?? [])
                .stroke(style: StrokeStyle(lineWidth: 2.3 * size / 24, lineCap: .round, lineJoin: .round))
            ForEach(dots.indices, id: \.self) { i in
                let d = dots[i], k = size / 24
                Circle().frame(width: d.r * 2 * k, height: d.r * 2 * k).offset(x: (d.x - d.r) * k, y: (d.y - d.r) * k)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    private struct GlyphShape: Shape {
        let elements: [DashPathElement]
        func path(in rect: CGRect) -> Path {
            let k = rect.width / 24
            func p(_ q: DashPoint) -> CGPoint { CGPoint(x: rect.minX + q.x * k, y: rect.minY + q.y * k) }
            var out = Path()
            for e in elements {
                switch e {
                case let .move(a): out.move(to: p(a))
                case let .line(a): out.addLine(to: p(a))
                case let .quad(c, a): out.addQuadCurve(to: p(a), control: p(c))
                case let .cubic(c1, c2, a): out.addCurve(to: p(a), control1: p(c1), control2: p(c2))
                case .close: out.closeSubpath()
                }
            }
            return out
        }
    }
}

// MARK: - The thread

/// The line at the top edge, as on the deck and the dash: amber and breathing while the bike is linked, dashed grey
/// without it, broken in coral when it does not answer.
struct HomeThread: View {
    enum Mode { case off, on, broken }
    let mode: Mode
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var bright = false

    var body: some View {
        GeometryReader { proxy in
            let inset = proxy.size.width * 0.16
            Group {
                switch mode {
                case .off:
                    HomeLine()
                        .stroke(Color(hex: 0x3A3F47), style: StrokeStyle(lineWidth: 2, dash: [8, 8]))
                case .on:
                    LinearGradient(colors: [Theme.brand.opacity(0), Theme.brand, Color(hex: 0xFFD27A), Theme.brand, Theme.brand.opacity(0)],
                                   startPoint: .leading, endPoint: .trailing)
                        .opacity(reduceMotion || bright ? 1 : 0.35)
                        .onAppear {
                            guard !reduceMotion else { return }
                            withAnimation(.easeInOut(duration: 2).repeatForever(autoreverses: true)) { bright = true }
                        }
                case .broken:
                    HStack(spacing: proxy.size.width * 0.08) {
                        LinearGradient(colors: [HomeStyle.coral.opacity(0), HomeStyle.coral], startPoint: .leading, endPoint: .trailing)
                        LinearGradient(colors: [Color(hex: 0x5A2A28), Color(hex: 0x5A2A28).opacity(0)], startPoint: .leading, endPoint: .trailing)
                    }
                }
            }
            .frame(height: 2)
            .padding(.horizontal, inset)
        }
        .frame(height: 2)
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// A line through the middle of its frame, across or down.
struct HomeLine: Shape {
    var vertical = false

    func path(in rect: CGRect) -> Path {
        var p = Path()
        if vertical {
            p.move(to: CGPoint(x: rect.midX, y: rect.minY))
            p.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
        } else {
            p.move(to: CGPoint(x: rect.minX, y: rect.midY))
            p.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        }
        return p
    }
}

// MARK: - The bar

/// «Inicio · Viajes · Garaje · Ajustes». On Home and on each of the three first pages; deeper pages are full screen.
struct HomeTabBar: View {
    @Environment(\.mainRouter) private var router
    /// nil: Home.
    let current: MainRoute?

    var body: some View {
        HStack(spacing: 4) {
            item(nil, "Start") { MainBrandMark(height: 22) }
            item(.trips, "Trips") { Image(systemName: "clock").font(.system(size: 19, weight: .semibold)) }
            item(.garage, "Garage") { MainRideGlyph().frame(width: 25, height: 23) }
            item(.settings, "Settings") { Image(systemName: "gearshape").font(.system(size: 19, weight: .semibold)) }
        }
        .padding(4)
        .homeTile(26, fill: HomeStyle.bar)
        .accessibilityElement(children: .contain)
    }

    private func item<Icon: View>(_ route: MainRoute?, _ title: LocalizedStringKey, @ViewBuilder icon: () -> Icon) -> some View {
        let isOn = route == current
        return Button {
            guard !isOn else { return }
            router?.switchTab(to: route)
        } label: {
            VStack(spacing: 3) {
                icon()
                    .frame(height: 23)
                    .foregroundStyle(isOn ? Theme.brand : HomeStyle.muted)
                    .accessibilityHidden(true)
                Text(title)
                    .homeFont(11.5, .bold, limit: 1.25)
                    .foregroundStyle(isOn ? Theme.text : HomeStyle.muted)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity, minHeight: 56)
            .background(isOn ? HomeStyle.tileHigh : .clear, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(HomePressStyle())
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

#Preview {
    VStack(spacing: 12) {
        HomeThread(mode: .on)
        HomePrimaryButton(symbol: "power", title: Text(verbatim: "Conectar"), glows: true) {}
        HomeRow(tone: .blue, symbol: "drop.fill", title: Text(verbatim: "Lluvia ligera"), detail: Text(verbatim: "15 min"))
        HomeTabBar(current: nil)
    }
    .padding()
    .background(.black)
    .preferredColorScheme(.dark)
}
