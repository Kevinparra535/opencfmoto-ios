// SPDX-License-Identifier: AGPL-3.0-or-later
// The landscape companion deck (docs/spec/deck.md): a full-screen cover for a phone mounted on the bike that works
// with the dash as one thing. The rail picks what the DASH shows — «Mapa» · «Ruta» · «Música» · «Gasolina»; the
// living panel shows the same subject in more depth (the dash's frame on a wider map; the altitude and weather of
// the road ahead; the song's cover and, stopped, its lyrics; the range and where to refuel); the big buttons act on
// it. While the dash asks something (a route preview, the confirm card, the arrival) the buttons answer it; with the
// bike off at a stop the deck turns into the pause screen. Each command runs a spark along the amber thread, here
// and on the dash. Motion is short and has a reason; Reduce Motion turns it into plain fades.
// The screen stays awake while the deck is up (RideModel); locking the phone keeps the dash live as always.
// «Bolsillo» switches to pocket mode; «Salir» needs a 1-s hold so a bump never closes the deck.

import SwiftUI
import UIKit
import OpenCfMotoAppModel
import OpenCfMotoCore

/// Enter / leave the deck without the cover's slide animation.
enum MainDeck {
    @MainActor
    static func enter(_ ride: RideModel) {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) { ride.enterDeck() }
    }

    @MainActor
    static func exit(_ ride: RideModel) {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) { ride.exitDeck() }
    }
}

struct DeckScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let page = model.deck.page
        let showsButtons = !page.tiles.isEmpty
        GeometryReader { proxy in
            // Gloves: the buttons get the larger share; the living panel takes what is left.
            let buttons = min(max(proxy.size.width * 0.44, 300), 460)
            HStack(spacing: 12) {
                DeckRail(page: page)
                    .frame(width: 92)
                DeckLivePanel(page: page)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                if showsButtons {
                    DeckControls(page: page)
                        .frame(width: buttons)
                        .transition(.opacity.combined(with: .move(edge: .trailing)))
                }
            }
            .padding(.vertical, 10)
            .padding(.horizontal, 6)
            .animation(reduceMotion ? nil : .snappy(duration: 0.32), value: showsButtons)
        }
        .overlay(alignment: .top) { DeckThread(pulse: model.deck.eco.pulse) }
        .background(Color.black.ignoresSafeArea())
        // The deck's clock: the stop detector (lyrics), the weather hours, the lyrics' line.
        .task { @MainActor in
            while !Task.isCancelled {
                model.deck.eco.tick()
                try? await Task.sleep(for: .milliseconds(500))
            }
        }
        .onAppear { DeckOrientation.lock(true) }
        .onDisappear { DeckOrientation.lock(false) }
        .statusBarHidden(true)
        .persistentSystemOverlays(.hidden)
        // A mounted phone takes stray edge swipes (gloves, a bump): the first swipe only shows the
        // indicator, so Control Center / the home gesture need a deliberate second swipe.
        .defersSystemGestures(on: .all)
        .accessibilityAction(named: Text("Exit the deck")) { MainDeck.exit(model.ride) }
    }
}

// MARK: - The rail: what the dash shows, and the way out

private struct DeckRail: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var selection
    let page: DeckPage

    var body: some View {
        let deck = model.deck
        let active = activeView
        VStack(spacing: 8) {
            ForEach(DeckView.allCases, id: \.self) { item in
                Button {
                    DeckHaptics.select()
                    withAnimation(reduceMotion ? nil : .snappy(duration: 0.3)) { deck.select(item) }
                } label: {
                    VStack(spacing: 4) {
                        Image(systemName: DeckLabels.symbol(item))
                            .font(.system(size: 24, weight: .bold))
                            .accessibilityHidden(true)
                        Text(DeckLabels.title(item))
                            .font(.caption.weight(.bold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .foregroundStyle(item == active ? Theme.onAccent : Theme.text)
                    .background {
                        ZStack {
                            RoundedRectangle(cornerRadius: 18, style: .continuous)
                                .fill(Theme.surface)
                            if item == active {
                                RoundedRectangle(cornerRadius: 18, style: .continuous)
                                    .fill(Theme.brand)
                                    .matchedGeometryEffect(id: "tab", in: selection)
                            }
                        }
                    }
                }
                .buttonStyle(DeckPressStyle())
                .disabled(active == nil)
                .opacity(active == nil ? 0.45 : 1)
                .accessibilityAddTraits(item == active ? .isSelected : [])
            }
            DeckExitColumn()
        }
    }

    /// The view on the dash; nil while the dash asks something or the trip is paused (the tabs wait).
    private var activeView: DeckView? {
        if case let .main(view, _) = page { return view }
        return nil
    }
}

/// «Bolsillo» (pocket mode) and «Salir» (hold 1 s).
private struct DeckExitColumn: View {
    @Environment(AppModel.self) private var model
    @State private var holding = false

    var body: some View {
        VStack(spacing: 8) {
            Button {
                DeckHaptics.tap()
                MainRideMode.enter(model.ride)
            } label: {
                Label("Pocket", systemImage: "moon.zzz.fill")
                    .labelStyle(DeckSmallLabelStyle())
            }
            .buttonStyle(DeckSmallButtonStyle(highlighted: false))
            .accessibilityHint(Text("Black screen that keeps the dash live. Press and hold to exit."))

            Label("Hold to exit", systemImage: "xmark")
                .labelStyle(DeckSmallLabelStyle())
                .frame(maxWidth: .infinity, minHeight: 56)
                .background(holding ? Theme.error.opacity(0.35) : Theme.surfaceHigh,
                            in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .foregroundStyle(Theme.text)
                .contentShape(Rectangle())
                .onLongPressGesture(minimumDuration: 1.0) {
                    DeckHaptics.tap()
                    MainDeck.exit(model.ride)
                } onPressingChanged: { pressing in
                    holding = pressing
                }
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { MainDeck.exit(model.ride) }
        }
    }
}

private struct DeckSmallLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        VStack(spacing: 4) {
            configuration.icon.font(.system(size: 18, weight: .semibold))
            configuration.title.font(.caption.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
        }
    }
}

private struct DeckSmallButtonStyle: ButtonStyle {
    let highlighted: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .frame(maxWidth: .infinity, minHeight: 56)
            .background(configuration.isPressed ? Theme.outline : Theme.surfaceHigh,
                        in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .foregroundStyle(highlighted ? Theme.brand : Theme.text)
    }
}

// MARK: - The thread

/// The amber thread along the top edge, the same one the dash draws while the deck is up: each command runs a
/// spark along it (Reduce Motion: the thread glows for a moment instead).
private struct DeckThread: View {
    let pulse: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    struct Spark {
        var x: CGFloat = 0
        var opacity: Double = 0
    }

    var body: some View {
        GeometryReader { proxy in
            let w = proxy.size.width
            ZStack(alignment: .leading) {
                Rectangle()
                    .fill(Theme.brand.opacity(0.3))
                    .frame(height: 2)
                    .keyframeAnimator(initialValue: 0.0, trigger: reduceMotion ? pulse : 0) { line, glow in
                        line.brightness(glow)
                    } keyframes: { _ in
                        KeyframeTrack {
                            LinearKeyframe(0.6, duration: 0.12)
                            LinearKeyframe(0.0, duration: 0.5)
                        }
                    }
                if !reduceMotion {
                    Capsule()
                        .fill(LinearGradient(colors: [Theme.brand.opacity(0), Theme.brand, .white],
                                             startPoint: .leading, endPoint: .trailing))
                        .frame(width: 160, height: 4)
                        .shadow(color: Theme.brand, radius: 6)
                        .keyframeAnimator(initialValue: Spark(), trigger: pulse) { spark, value in
                            spark
                                .offset(x: value.x * (w + 160) - 160)
                                .opacity(value.opacity)
                        } keyframes: { _ in
                            KeyframeTrack(\.x) {
                                MoveKeyframe(0)
                                CubicKeyframe(1, duration: 0.42)
                            }
                            KeyframeTrack(\.opacity) {
                                MoveKeyframe(1)
                                LinearKeyframe(1, duration: 0.36)
                                LinearKeyframe(0, duration: 0.06)
                            }
                        }
                }
            }
        }
        .frame(height: 6)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

// MARK: - Right: what the dash asks + the big buttons

private struct DeckControls: View {
    @Environment(AppModel.self) private var model
    let page: DeckPage

    var body: some View {
        let deck = model.deck
        VStack(spacing: 12) {
            if hasBanner {
                DeckHeader(page: page)
                    .frame(height: 76)
                    .transition(.opacity)
            }
            DeckGrid(tiles: page.tiles, confirmKind: confirmKind(page)) { action in
                DeckHaptics.tap()
                deck.perform(action)
            }
        }
    }

    private var hasBanner: Bool {
        switch page {
        case .preview, .confirm, .arrival: return true
        case .main, .paused: return false
        }
    }

    private func confirmKind(_ page: DeckPage) -> DashConfirmKind? {
        if case let .confirm(kind, _) = page { return kind }
        return nil
    }
}

/// What the dash is asking (a route preview, the confirm card, the arrival).
private struct DeckHeader: View {
    let page: DeckPage

    var body: some View {
        switch page {
        case .main, .paused:
            EmptyView()
        case let .preview(place, meta, _):
            DeckBanner(symbol: "mappin.circle.fill", tint: Theme.brand) {
                Text(verbatim: place)
            } detail: {
                Text(verbatim: meta)
            }
        case let .confirm(kind, _):
            DeckBanner(symbol: "questionmark.circle.fill", tint: Theme.busy) {
                DeckLabels.question(kind)
            } detail: {
                Text("Answer here or on the handlebar")
            }
        case let .arrival(title, _):
            DeckBanner(symbol: "flag.checkered", tint: Theme.live) {
                Text(verbatim: title)
            } detail: {
                Text("You have arrived")
            }
        }
    }
}

private struct DeckBanner<Title: View, Detail: View>: View {
    let symbol: String
    let tint: Color
    @ViewBuilder let title: () -> Title
    @ViewBuilder let detail: () -> Detail

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: symbol)
                .font(.system(size: 34, weight: .bold))
                .foregroundStyle(tint)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                title()
                    .font(.title3.weight(.bold))
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                detail()
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 18)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

/// The 3 × 2 grid: each button takes its columns × rows, placed in reading order in the first free spot.
private struct DeckGrid: View {
    let tiles: [DeckTile]
    let confirmKind: DashConfirmKind?
    let onTap: (DeckAction) -> Void

    static let columns = 3
    static let rows = 2
    static let spacing: CGFloat = 12

    var body: some View {
        GeometryReader { proxy in
            let cellW = (proxy.size.width - Self.spacing * CGFloat(Self.columns - 1)) / CGFloat(Self.columns)
            let cellH = (proxy.size.height - Self.spacing * CGFloat(Self.rows - 1)) / CGFloat(Self.rows)
            ZStack(alignment: .topLeading) {
                ForEach(Self.place(tiles), id: \.tile.id) { slot in
                    let w = cellW * CGFloat(slot.tile.columns) + Self.spacing * CGFloat(slot.tile.columns - 1)
                    let h = cellH * CGFloat(slot.tile.rows) + Self.spacing * CGFloat(slot.tile.rows - 1)
                    DeckTileButton(tile: slot.tile, confirmKind: confirmKind, width: w, onTap: onTap)
                        .frame(width: w, height: h)
                        .offset(x: CGFloat(slot.column) * (cellW + Self.spacing),
                                y: CGFloat(slot.row) * (cellH + Self.spacing))
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
        }
    }

    struct Slot {
        let tile: DeckTile
        let column: Int
        let row: Int
    }

    /// First-fit packing in reading order; a button that no longer fits is left out (never overlaps).
    static func place(_ tiles: [DeckTile]) -> [Slot] {
        var used = Array(repeating: Array(repeating: false, count: columns), count: rows)
        var slots: [Slot] = []
        for tile in tiles {
            let w = min(max(tile.columns, 1), columns), h = min(max(tile.rows, 1), rows)
            search: for r in 0 ... (rows - h) {
                for c in 0 ... (columns - w) {
                    let free = (r ..< r + h).allSatisfy { rr in (c ..< c + w).allSatisfy { !used[rr][$0] } }
                    guard free else { continue }
                    for rr in r ..< r + h { for cc in c ..< c + w { used[rr][cc] = true } }
                    slots.append(Slot(tile: tile, column: c, row: r))
                    break search
                }
            }
        }
        return slots
    }
}

private struct DeckTileButton: View {
    let tile: DeckTile
    let confirmKind: DashConfirmKind?
    /// The button's width: its words get the largest font (up to the usual one) that keeps each word whole.
    let width: CGFloat
    let onTap: (DeckAction) -> Void
    @ScaledMetric(relativeTo: .headline) private var smallFont: CGFloat = 17
    @ScaledMetric(relativeTo: .title2) private var bigFont: CGFloat = 22
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Taps on this button: its symbol answers each with a short bounce.
    @State private var taps = 0

    var body: some View {
        let big = tile.columns > 1 || tile.rows > 1
        Button {
            taps += 1
            onTap(tile.action)
        } label: {
            VStack(spacing: big ? 12 : 8) {
                Image(systemName: DeckLabels.symbol(tile))
                    .font(.system(size: big ? 46 : 34, weight: .bold))
                    .contentTransition(.symbolEffect(.replace))
                    .symbolEffect(.bounce, value: reduceMotion ? 0 : taps)
                    .accessibilityHidden(true)
                Text(verbatim: title)
                    .font(.system(size: Self.fitting(title, base: big ? bigFont : smallFont, width: width - 16),
                                  weight: .bold))
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
            }
            .padding(8)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .foregroundStyle(foreground)
            .background(background, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay {
                if tile.isOn == true, tile.style == .normal {
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .strokeBorder(Theme.brand, lineWidth: 3)
                }
            }
        }
        .buttonStyle(DeckPressStyle())
        .disabled(!tile.isEnabled)
        .opacity(tile.isEnabled ? 1 : 0.35)
    }

    private var title: String {
        if tile.action == .confirmYes, let confirmKind { return DeckLabels.yes(confirmKind) }
        return DeckLabels.titleString(tile)
    }

    /// The largest size ≤ `base` (down to 60 %) at which the widest word fits `width`: «Acercar» or «Siguiente»
    /// shrink a little instead of breaking into «Acer-car».
    static func fitting(_ text: String, base: CGFloat, width: CGFloat) -> CGFloat {
        let words = text.split(whereSeparator: \.isWhitespace).map(String.init)
        guard width > 0, !words.isEmpty else { return base }
        func widest(_ size: CGFloat) -> CGFloat {
            let font = UIFont.systemFont(ofSize: size, weight: .bold)
            return words.map { ($0 as NSString).size(withAttributes: [.font: font]).width }.max() ?? 0
        }
        let atBase = widest(base)
        guard atBase > width else { return base }
        return max(base * 0.6, (base * width / atBase).rounded(.down))
    }

    private var foreground: Color {
        switch tile.style {
        case .primary: return Theme.onAccent
        case .caution: return Theme.error
        case .normal: return tile.isOn == true ? Theme.brand : Theme.text
        }
    }

    private var background: Color {
        switch tile.style {
        case .primary: return Theme.brand
        case .caution: return Theme.error.opacity(0.16)
        case .normal: return Theme.surface
        }
    }
}

/// Pressed = slightly darker and smaller at once (a glance must never wait for an animation).
private struct DeckPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .brightness(configuration.isPressed ? -0.12 : 0)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
    }
}

@MainActor
enum DeckHaptics {
    static func tap() { UIImpactFeedbackGenerator(style: .medium).impactOccurred() }
    static func select() { UISelectionFeedbackGenerator().selectionChanged() }
}

#Preview(traits: .landscapeRight) {
    DeckScreen()
        .environment(AppModel.preview())
}
