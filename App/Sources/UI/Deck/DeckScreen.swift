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
        let isPlaces: Bool = { if case .places = page { return true } else { return false } }()
        let isStopChoice: Bool = { if case .stopChoice = page { return true } else { return false } }()
        let isStops: Bool = { switch page { case .stops, .atStop: return true; default: return false } }()
        // «Ruta» while navigating: the profile takes the whole width and carries its own two buttons.
        let showsButtons = !page.tiles.isEmpty && !model.deck.panelOnly && !isPlaces && !isStops
        GeometryReader { proxy in
            // Gloves: the buttons get the larger share; the living panel takes what is left. Stop or destination:
            // the panel's names and arrival times come first, «Añadir parada» stays a large target.
            let buttons = isStopChoice
                ? min(max(proxy.size.width * 0.34, 300), 380)
                : min(max(proxy.size.width * 0.44, 300), 460)
            HStack(spacing: 12) {
                DeckRail(page: page)
                    .frame(width: 92)
                if case let .places(places, _) = page {
                    DeckPlacesView(places: places, listWidth: buttons)
                        .transition(.opacity.combined(with: .offset(x: 24)))
                } else if case let .stops(stops, _) = page {
                    DeckTripStopsView(stops: stops)
                        .transition(.opacity.combined(with: .offset(x: 24)))
                } else if case let .atStop(info, _) = page {
                    DeckStayView(info: info)
                        .transition(.opacity)
                } else {
                    DeckLivePanel(page: page)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    if showsButtons {
                        DeckControls(page: page)
                            .frame(width: buttons)
                            .transition(.opacity.combined(with: .move(edge: .trailing)))
                    }
                }
            }
            .padding(.vertical, 10)
            .padding(.horizontal, 6)
            .animation(reduceMotion ? nil : .snappy(duration: 0.32), value: showsButtons)
            .animation(reduceMotion ? nil : .snappy(duration: 0.32), value: isPlaces)
            .animation(reduceMotion ? nil : .snappy(duration: 0.32), value: isStops)
        }
        .overlay(alignment: .top) { DeckThread(pulse: model.deck.eco.pulse, dimmed: model.deck.eco.pauseInfo != nil) }
        .overlay(alignment: .leading) { DeckTurnEdge().ignoresSafeArea() }
        .background(DeckBackdrop(tint: model.deck.eco.coverTint))
        // «Canción nueva»: the cover's colour, for the deck's background and the dash's song card.
        .task(id: "\(model.music.snapshot.track?.id ?? "")|\(model.music.cover?.trackID ?? "")") { @MainActor in
            guard let id = model.music.snapshot.track?.id else { return }
            guard let cover = model.music.cover, cover.trackID == id else {
                model.deck.eco.setCoverTint(nil, trackID: id)
                return
            }
            let data = cover.data
            let rgb = await Task.detached(priority: .utility) { DeckCoverTint.rgb(from: data) }.value
            model.deck.eco.setCoverTint(rgb, trackID: id)
        }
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
                    // The refuel flow has something new for the rider: a dot on «Gasolina» (red when urgent).
                    .overlay(alignment: .topTrailing) {
                        if item == .fuel, item != active, model.refuelFlow.badge {
                            Circle()
                                .fill(model.refuelFlow.stage.isUrgent ? Theme.error : Theme.brand)
                                .frame(width: 12, height: 12)
                                .overlay(Circle().stroke(Theme.background, lineWidth: 2))
                                .padding(8)
                                .transition(.scale.combined(with: .opacity))
                                .accessibilityLabel(Text("New"))
                        }
                    }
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

    /// The view on the dash; nil while the dash asks something or the trip is paused (the tabs wait). Over
    /// «Lugares» the view under it stays lit, and a tab leaves «Lugares».
    private var activeView: DeckView? {
        if case let .main(view, _) = page { return view }
        switch page {
        case .places, .missedStop: return model.deck.view
        case .stops, .atStop: return .route
        default: break
        }
        if case .refuel = page { return .fuel }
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
/// spark along it in 260 ms that lands at the end in 320 ms (a bloom on a spring) — design «Movimiento» 01. While
/// the bike is off it all but goes out (6 %). Reduce Motion: the thread glows for a moment instead.
private struct DeckThread: View {
    let pulse: Int
    let dimmed: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    struct Spark {
        var x: CGFloat = 0
        var opacity: Double = 0
    }

    struct Landing {
        var scale: CGFloat = 0.3
        var opacity: Double = 0
    }

    /// The still line breathes (0.3 ↔ 0.95, 4 s ease-in-out), as in the design.
    @State private var breathing = false

    /// The line of the design: amber that fades out at both ends.
    private static let lineGradient = LinearGradient(
        stops: [.init(color: Theme.brand.opacity(0), location: 0), .init(color: Theme.brand, location: 0.3),
                .init(color: Color(hex: 0xFFD27A), location: 0.5), .init(color: Theme.brand, location: 0.7),
                .init(color: Theme.brand.opacity(0), location: 1)],
        startPoint: .leading, endPoint: .trailing)

    var body: some View {
        GeometryReader { proxy in
            // The design's 932-pt canvas keeps 150 pt free at each side.
            let inset = proxy.size.width * 150 / 932
            let w = max(proxy.size.width - 2 * inset, 1)
            ZStack(alignment: .leading) {
                Rectangle()
                    .fill(Self.lineGradient)
                    .frame(height: 2)
                    .opacity(dimmed ? 1 : reduceMotion ? 0.6 : breathing ? 0.95 : 0.3)
                    .keyframeAnimator(initialValue: 0.0, trigger: reduceMotion ? pulse : 0) { line, glow in
                        line.brightness(glow)
                    } keyframes: { _ in
                        KeyframeTrack {
                            LinearKeyframe(0.6, duration: 0.12)
                            LinearKeyframe(0.0, duration: 0.5)
                        }
                    }
                if !reduceMotion {
                    // The spark leaves the faded left end and runs the line (260 ms).
                    Capsule()
                        .fill(LinearGradient(colors: [Theme.brand.opacity(0), Theme.brand, Color(hex: 0xFFE2A3)],
                                             startPoint: .leading, endPoint: .trailing))
                        .frame(width: 160, height: 4)
                        .shadow(color: Theme.brand, radius: 6)
                        .keyframeAnimator(initialValue: Spark(), trigger: pulse) { spark, value in
                            spark
                                .offset(x: value.x * w - 160)
                                .opacity(value.opacity)
                        } keyframes: { _ in
                            KeyframeTrack(\.x) {
                                MoveKeyframe(0)
                                // cubic-bezier(.5, 0, .2, 1), about.
                                CubicKeyframe(1, duration: 0.26)
                            }
                            KeyframeTrack(\.opacity) {
                                MoveKeyframe(1)
                                LinearKeyframe(1, duration: 0.26)
                                LinearKeyframe(0, duration: 0.12)
                            }
                        }
                        .frame(width: w, height: 12, alignment: .leading)
                        .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.25),
                                                     .init(color: .black, location: 1)],
                                             startPoint: .leading, endPoint: .trailing))
                    // The landing: at the right end of the line, where the dash is (320 ms spring).
                    Circle()
                        .fill(Color(hex: 0xFFE2A3))
                        .frame(width: 12, height: 12)
                        .shadow(color: Theme.brand.opacity(0.8), radius: 9)
                        .keyframeAnimator(initialValue: Landing(), trigger: pulse) { dot, value in
                            dot
                                .scaleEffect(value.scale)
                                .opacity(value.opacity)
                        } keyframes: { _ in
                            KeyframeTrack(\.scale) {
                                MoveKeyframe(0.3)
                                LinearKeyframe(0.3, duration: 0.24)
                                SpringKeyframe(1.6, duration: 0.16, spring: .bouncy)
                                SpringKeyframe(1, duration: 0.16)
                            }
                            KeyframeTrack(\.opacity) {
                                MoveKeyframe(0)
                                LinearKeyframe(0, duration: 0.24)
                                LinearKeyframe(1, duration: 0.06)
                                LinearKeyframe(0, duration: 0.26)
                            }
                        }
                        .offset(x: w - 6)
                }
            }
            .frame(width: w, alignment: .leading)
            .offset(x: inset)
        }
        .frame(height: 12)
        .opacity(dimmed ? 0.06 : 1)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.6), value: dimmed)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 2).repeatForever(autoreverses: true)) { breathing = true }
        }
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
            // The stop choice's two options are rows on the living panel, not buttons here.
            DeckGrid(tiles: page.tiles.filter { if case .stopOption = $0.action { false } else { true } },
                     confirmKind: confirmKind(page)) { action in
                DeckHaptics.tap()
                deck.perform(action)
            }
        }
    }

    private var hasBanner: Bool {
        switch page {
        case .preview, .confirm, .arrival, .missedStop: return true
        case .main, .paused, .places, .stopChoice, .refuel, .stops, .atStop: return false
        }
    }

    private func confirmKind(_ page: DeckPage) -> DashConfirmKind? {
        if case let .confirm(kind, _) = page { return kind }
        return nil
    }
}

/// What the dash is asking (a route preview, the confirm card, the arrival).
private struct DeckHeader: View {
    @Environment(AppModel.self) private var model
    let page: DeckPage

    var body: some View {
        switch page {
        case .main, .paused, .places, .stopChoice, .refuel, .stops, .atStop:
            EmptyView()
        case let .missedStop(missed, _):
            DeckBanner(symbol: PlanText.symbol(missed.kind), tint: Theme.brand) {
                Text("Go back to \(missed.name)?")
            } detail: {
                if let m = missed.behindM { Text("It is \(DeckFormat.distance(m, model.fuel.units)) behind you") }
            }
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

/// The 3 × 2 grid (DeckGridLayout): 6 half columns with the same 12-pt gap between each, so two half columns and
/// their gap are exactly one column.
private struct DeckGrid: View {
    let tiles: [DeckTile]
    let confirmKind: DashConfirmKind?
    let onTap: (DeckAction) -> Void

    static let spacing: CGFloat = 12

    var body: some View {
        GeometryReader { proxy in
            let halves = DeckGridLayout.halfColumns, rows = DeckGridLayout.rows
            let unitW = (proxy.size.width - Self.spacing * CGFloat(halves - 1)) / CGFloat(halves)
            let cellH = (proxy.size.height - Self.spacing * CGFloat(rows - 1)) / CGFloat(rows)
            let slots = DeckGridLayout.place(tiles)
            ZStack(alignment: .topLeading) {
                // Grouped buttons (Zoom − | +) share one frame, a title and a divider.
                ForEach(Self.groups(slots), id: \.id) { group in
                    let x0 = CGFloat(group.firstHalf) * (unitW + Self.spacing)
                    let x1 = CGFloat(group.lastHalf + 1) * (unitW + Self.spacing) - Self.spacing
                    DeckGroupFrame(group: group.kind, dividers: group.dividers.map { CGFloat($0) * (unitW + Self.spacing) - x0 - Self.spacing / 2 })
                        .frame(width: x1 - x0, height: cellH)
                        .offset(x: x0, y: CGFloat(group.row) * (cellH + Self.spacing))
                }
                ForEach(slots, id: \.tile.id) { slot in
                    let w = unitW * CGFloat(slot.tile.halfColumns) + Self.spacing * CGFloat(slot.tile.halfColumns - 1)
                    let h = cellH * CGFloat(slot.tile.rows) + Self.spacing * CGFloat(slot.tile.rows - 1)
                    DeckTileButton(tile: slot.tile, confirmKind: confirmKind, width: w, onTap: onTap)
                        .frame(width: w, height: h)
                        .offset(x: CGFloat(slot.halfColumn) * (unitW + Self.spacing),
                                y: CGFloat(slot.row) * (cellH + Self.spacing))
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
        }
    }
}

extension DeckGrid {
    struct GroupRun {
        var id: String { "\(kind.rawValue)-\(row)-\(firstHalf)" }
        let kind: DeckTileGroup
        let row: Int
        let firstHalf: Int
        let lastHalf: Int
        /// Half columns where one button ends and the next starts.
        let dividers: [Int]
    }

    /// Runs of one-row buttons of the same group, side by side on a row.
    static func groups(_ slots: [DeckGridLayout.Slot]) -> [GroupRun] {
        var out: [GroupRun] = []
        for slot in slots.sorted(by: { ($0.row, $0.halfColumn) < ($1.row, $1.halfColumn) }) {
            guard let kind = slot.tile.group, slot.tile.rows == 1 else { continue }
            let last = slot.halfColumn + slot.tile.halfColumns - 1
            if let prev = out.last, prev.kind == kind, prev.row == slot.row, prev.lastHalf + 1 == slot.halfColumn {
                out[out.count - 1] = GroupRun(kind: kind, row: slot.row, firstHalf: prev.firstHalf, lastHalf: last,
                                           dividers: prev.dividers + [slot.halfColumn])
            } else {
                out.append(GroupRun(kind: kind, row: slot.row, firstHalf: slot.halfColumn, lastHalf: last, dividers: []))
            }
        }
        return out.filter { !$0.dividers.isEmpty }
    }
}

/// One frame behind grouped buttons: a small title on top, a hairline between them.
private struct DeckGroupFrame: View {
    let group: DeckTileGroup
    let dividers: [CGFloat]

    var body: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(Theme.surface)
            Text(title)
                .font(.system(size: 12, weight: .bold, design: .monospaced))
                .tracking(1.8)
                .textCase(.uppercase)
                .foregroundStyle(Theme.textSecondary)
                .frame(maxWidth: .infinity)
                .padding(.top, 10)
            ForEach(dividers, id: \.self) { x in
                Rectangle()
                    .fill(Theme.outline)
                    .frame(width: 1)
                    .padding(.vertical, 30)
                    .offset(x: x)
            }
        }
        .accessibilityHidden(true)
    }

    private var title: LocalizedStringKey {
        switch group {
        case .zoom: return "Zoom"
        }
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
        let big = tile.halfColumns > 2 || tile.rows > 1
        // A full-width button (Play / Pause) gets the largest symbol.
        let hero = tile.halfColumns >= DeckGridLayout.halfColumns
        let grouped = tile.group != nil
        Button {
            taps += 1
            onTap(tile.action)
        } label: {
            // Wide and one row tall (Play / Pause): symbol and word side by side, both larger.
            let stack = hero ? AnyLayout(HStackLayout(spacing: 20)) : AnyLayout(VStackLayout(spacing: big ? 12 : 8))
            stack {
                Image(systemName: grouped ? Self.groupedSymbol(tile) : DeckLabels.symbol(tile))
                    .font(.system(size: hero ? 58 : big ? 46 : 34, weight: .bold))
                    .contentTransition(.symbolEffect(.replace))
                    .symbolEffect(.bounce, value: reduceMotion ? 0 : taps)
                    .accessibilityHidden(true)
                Text(verbatim: title)
                    .font(.system(size: Self.fitting(title, base: hero ? bigFont * 1.4 : big ? bigFont : smallFont,
                                                     width: hero ? width / 2 : width - 16),
                                  weight: .bold))
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                if let detail = DeckLabels.detail(tile) {
                    Text(verbatim: detail)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Theme.textSecondary)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .minimumScaleFactor(0.8)
                }
            }
            .padding(.top, grouped ? 18 : 0)
            .padding(8)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .foregroundStyle(foreground)
            .background(grouped ? Color.clear : background, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay {
                // «Lugares» is the way to change the trip: a quiet amber edge sets it apart.
                if tile.action == .places {
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .strokeBorder(Theme.brand.opacity(0.35), lineWidth: 2)
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay {
                if tile.isOn == true, tile.style == .normal {
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .strokeBorder(Theme.brand, lineWidth: 3)
                }
            }
            // «El toque viaja»: sink and flash amber on every tap; «Retomar» breathes while the bike is off.
            .modifier(DeckTapFlash(trigger: taps, cornerRadius: 22))
            // «Ir a cargar» breathes too while a station is offered (a soft ring, as in the design).
            .modifier(DeckBreath(active: tile.action == .resumeTrip || (tile.action == .refuelGo && tile.style == .primary),
                                 cornerRadius: 22))
        }
        .buttonStyle(DeckPressStyle())
        .disabled(!tile.isEnabled)
        .opacity(tile.isEnabled ? 1 : 0.35)
    }

    /// Inside a group the frame names the control: the button shows only its sign.
    static func groupedSymbol(_ tile: DeckTile) -> String {
        switch tile.action {
        case .zoomOut: return "minus"
        case .zoomIn: return "plus"
        default: return DeckLabels.symbol(tile)
        }
    }

    private var title: String {
        if tile.group == .zoom {
            return tile.action == .zoomOut ? String(localized: "Out") : String(localized: "In")
        }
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

/// Held = slightly darker at once (a glance must never wait for an animation); the tap itself sinks and flashes
/// (DeckTapFlash).
private struct DeckPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .brightness(configuration.isPressed ? -0.12 : 0)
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
