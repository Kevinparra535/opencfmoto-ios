// SPDX-License-Identifier: AGPL-3.0-or-later
// The landscape companion deck (docs/spec/deck.md): a full-screen cover for a phone mounted on the bike,
// like a stream deck. Left: what the rider glances at (link, speed, next turn, range, song). Right: a
// selector for what the DASH shows — «Mapa» · «Ruta» · «Música» — and six big buttons for that view;
// while the dash waits for an answer (a route preview, the confirm card, the arrival card) the buttons
// answer it instead. Black, static, no map, no animations: it must read at a glance and cost little.
// The screen stays awake while the deck is up (RideModel); locking the phone keeps the dash live as
// always. «Bolsillo» switches to pocket mode; «Salir» needs a 1-s hold so a bump never closes the deck.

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

    var body: some View {
        GeometryReader { proxy in
            let panel = min(max(proxy.size.width * 0.3, 220), 300)
            HStack(spacing: 14) {
                DeckInfoPanel()
                    .frame(width: panel)
                DeckControls()
            }
            .padding(.vertical, 10)
            .padding(.horizontal, 6)
        }
        .background(Color.black.ignoresSafeArea())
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

// MARK: - Left: what the rider glances at

private struct DeckInfoPanel: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let connection = model.connection
        let ride = model.ride
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Circle()
                    .fill(MainStrings.statusTint(connection))
                    .frame(width: 12, height: 12)
                Text(MainStrings.statusLabel(connection))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
            }
            .accessibilityElement(children: .combine)

            if !ride.speedText.isEmpty {
                Text(verbatim: ride.speedText)
                    .font(.system(size: 64, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
            } else if !ride.gpsStatus.isEmpty {
                Text(verbatim: ride.gpsStatus)
                    .font(.headline)
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(2)
            }

            DeckCueLine()
            Spacer(minLength: 0)
            DeckRangeLine()
            DeckSongLine()
            if model.navigation.typeOnPhoneRequested {
                Label("Bike search open — leave the deck to type", systemImage: "keyboard")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.brand)
                    .fixedSize(horizontal: false, vertical: true)
            }
            DeckExitRow()
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    }
}

private struct DeckCueLine: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let cue = model.navigation.snapshot.cue {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 10) {
                    Image(systemName: MainStrings.turnSymbol(cue.dir))
                        .font(.system(size: 30, weight: .bold))
                        .foregroundStyle(Theme.brand)
                        .accessibilityHidden(true)
                    Text(verbatim: cue.distanceText)
                        .font(.system(size: 30, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(Theme.text)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                }
                if !cue.text.isEmpty {
                    Text(verbatim: cue.text)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(2)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel(Text("Next: \(cue.distanceText), \(cue.text)"))
        }
    }
}

private struct DeckRangeLine: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let state = model.fuel.current, state.isSetUp {
            let estimate = state.estimate
            let aged = estimate.aged != nil
            Group {
                switch estimate.state {
                case let .ok(km), let .low(km):
                    Label {
                        FuelUIText.rangeHeadline(km, units: model.fuel.units, aged: aged, numberFont: .headline.bold())
                    } icon: {
                        Image(systemName: "fuelpump.fill")
                    }
                    .foregroundStyle(aged ? Theme.textSecondary : (isLow(estimate) ? Theme.busy : Theme.text))
                case .reserve:
                    Label("On reserve", systemImage: "fuelpump.exclamationmark.fill")
                        .foregroundStyle(aged ? Theme.textSecondary : Theme.error)
                case .checkRefuel:
                    Label("Did you refuel?", systemImage: "fuelpump.fill")
                        .foregroundStyle(Theme.textSecondary)
                case .unknown:
                    EmptyView()
                }
            }
            .font(.subheadline.weight(.semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.7)
        }
    }

    private func isLow(_ e: FuelEstimate) -> Bool {
        if case .low = e.state { return true }
        return false
    }
}

private struct DeckSongLine: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let music = model.music
        if music.isEnabled, let track = music.snapshot.track, !track.title.isEmpty {
            Label {
                Text(verbatim: track.artist.isEmpty ? track.title : "\(track.title) · \(track.artist)")
            } icon: {
                Image(systemName: music.snapshot.state == .playing ? "music.note" : "pause.fill")
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Theme.textSecondary)
            .lineLimit(1)
        }
    }
}

/// «Bolsillo» (pocket mode) and «Salir» (hold 1 s).
private struct DeckExitRow: View {
    @Environment(AppModel.self) private var model
    @State private var holding = false

    var body: some View {
        HStack(spacing: 10) {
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

// MARK: - Right: selector (or what the dash asks) + the big buttons

private struct DeckControls: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let deck = model.deck
        let page = deck.page
        VStack(spacing: 12) {
            DeckHeader(page: page)
                .frame(height: 76)
            DeckGrid(tiles: page.tiles, confirmKind: confirmKind(page)) { action in
                DeckHaptics.tap()
                deck.perform(action)
            }
        }
    }

    private func confirmKind(_ page: DeckPage) -> DashConfirmKind? {
        if case let .confirm(kind, _) = page { return kind }
        return nil
    }
}

/// The selector on the main page; what the dash is asking on the others.
private struct DeckHeader: View {
    @Environment(AppModel.self) private var model
    let page: DeckPage

    var body: some View {
        switch page {
        case let .main(view, _):
            HStack(spacing: 10) {
                ForEach(DeckView.allCases, id: \.self) { item in
                    Button {
                        DeckHaptics.select()
                        model.deck.select(item)
                    } label: {
                        Label(DeckLabels.title(item), systemImage: DeckLabels.symbol(item))
                            .font(.title3.weight(.bold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .foregroundStyle(item == view ? Theme.onAccent : Theme.text)
                            .background(item == view ? Theme.brand : Theme.surface,
                                        in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                    }
                    .buttonStyle(DeckPressStyle())
                    .accessibilityAddTraits(item == view ? .isSelected : [])
                }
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
                    DeckTileButton(tile: slot.tile, confirmKind: confirmKind, onTap: onTap)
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
    let onTap: (DeckAction) -> Void

    var body: some View {
        let big = tile.columns > 1 || tile.rows > 1
        Button {
            onTap(tile.action)
        } label: {
            VStack(spacing: big ? 12 : 8) {
                Image(systemName: DeckLabels.symbol(tile))
                    .font(.system(size: big ? 46 : 34, weight: .bold))
                    .accessibilityHidden(true)
                title
                    .font(big ? .title2.weight(.bold) : .headline.weight(.bold))
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.7)
            }
            .padding(10)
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

    private var title: Text {
        if tile.action == .confirmYes, let confirmKind { return DeckLabels.yes(confirmKind) }
        return DeckLabels.title(tile)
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

/// Pressed = slightly darker and smaller, no animation (a glance must never wait for one).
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
