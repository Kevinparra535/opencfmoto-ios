// SPDX-License-Identifier: AGPL-3.0-or-later
// The stops of the trip on the deck (docs/spec/deck.md, designs «DeckParadas» and «DeckEnParada»).
// «Tus paradas»: the ones done, where the rider is and the ones ahead, dragged by their handle while the bike is
// stopped; «Añadir parada», «Mejor orden», «Saltar la siguiente», «Terminar aquí»; under them when the trip ends and what
// the fuel says. «En la parada»: the time left in a ring, the note of the plan, what waits on the leg to the next stop,
// «10 min más» and «Seguir ahora». Reduce Motion: the ring does not draw in and the rows do not slide.

import SwiftUI
import OpenCfMotoAppModel
import OpenCfMotoCore

private enum StopStyle {
    static let done = Color(hex: 0x5BD69A)
    static let end = Color(hex: 0xFF8A83)
    static let hereCard = Color(hex: 0x17130A)
    static let track = Color(hex: 0x1A1F26)
    static let rain = Color(hex: 0x7DB8FF)
}

/// The design's own icons (24-unit paths), where SF Symbols has nothing like them.
struct DeckGlyph: View {
    enum Kind: String {
        case climb = "M3 19h18L21 7zM12 8.5V3.5M9.5 5.5L12 3l2.5 2.5"
        case descent = "M3 7v12h18zM15 3.5v6M12.5 7.5L15 10l2.5-2.5"
        case curves = "M6 21v-7c0-6 12-2 12-8V4M14.5 7L18 3.5 21.5 7"
    }

    let kind: Kind
    let size: CGFloat

    var body: some View {
        GlyphShape(elements: (try? DashPath(svg: kind.rawValue))?.elements ?? [])
            .stroke(style: StrokeStyle(lineWidth: 2.3 * size / 24, lineCap: .round, lineJoin: .round))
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

// MARK: - «Tus paradas»

struct DeckTripStopsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let stops: DeckTripStops

    /// The row under the finger: where it was, how far it moved, where it would land.
    private struct Drag: Equatable {
        var id: String
        var from: Int
        var to: Int
        var dy: CGFloat
        var isDropped = false
    }
    @State private var drag: Drag?

    var body: some View {
        GeometryReader { proxy in
            let u = DeckRouteStyle.unit(proxy.size)
            VStack(alignment: .leading, spacing: 0) {
                header(u).frame(height: 40 * u)
                HStack(alignment: .top, spacing: 16 * u) {
                    list(u)
                    buttons(u).frame(width: 228 * u)
                }
                .frame(maxHeight: .infinity)
                .padding(.top, 10 * u)
                footer(u).frame(height: 44 * u)
            }
        }
    }

    // MARK: Header

    private func header(_ u: CGFloat) -> some View {
        HStack(spacing: 10 * u) {
            Button { act(.closeStops) } label: {
                HStack(spacing: 10 * u) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 19 * u, weight: .bold))
                        .foregroundStyle(DeckRouteStyle.sub)
                    Text("Your stops")
                        .font(.system(size: 27 * u, weight: .heavy))
                        .tracking(-0.9 * u)
                        .foregroundStyle(Theme.text)
                }
                .frame(maxHeight: .infinity)
                .padding(.trailing, 20 * u)
                .contentShape(Rectangle())
            }
            .buttonStyle(DeckRoutePressStyle())
            .accessibilityAddTraits(.isHeader)
            .accessibilityHint(Text("Back"))
            Spacer(minLength: 0)
            Label {
                stops.isLocked ? Text("Stop to change the order") : Text("The order locks when you ride off")
            } icon: {
                Image(systemName: stops.isLocked ? "lock.fill" : "lock")
            }
            .font(.system(size: 13.5 * u, weight: .semibold))
            .foregroundStyle(stops.isLocked ? Theme.brand : DeckRouteStyle.sub)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
    }

    // MARK: The list

    private func list(_ u: CGFloat) -> some View {
        let rowH = 62 * u, gap = 8 * u
        return ScrollViewReader { reader in
            ScrollView(showsIndicators: false) {
                VStack(spacing: gap) {
                    ForEach(stops.rows) { row in
                        self.row(row, u: u, pitch: rowH + gap)
                            .frame(height: rowH)
                            .offset(y: shift(row, pitch: rowH + gap))
                            .zIndex(drag?.id == row.id ? 1 : 0)
                            .id(row.id)
                    }
                }
                .animation(reduceMotion ? nil : .snappy(duration: 0.3), value: stops.rows.map(\.id))
            }
            .scrollBounceBehavior(.basedOnSize)
            .onAppear {
                // Many stops: the list opens where the trip is.
                guard stops.rows.count > 4, let now = stops.rows.first(where: { $0.state == .here || $0.state == .ahead }) else { return }
                reader.scrollTo(now.id, anchor: .top)
            }
        }
        .onChange(of: stops.rows.map(\.id)) { withAnimation(reduceMotion ? nil : .snappy(duration: 0.3)) { drag = nil } }
        .onChange(of: stops.canReorder) { if !stops.canReorder { drag = nil } }
    }

    @ViewBuilder private func row(_ row: DeckTripStops.Row, u: CGFloat, pitch: CGFloat) -> some View {
        let isHere = row.state == .here, isAhead = row.state == .ahead
        let tint = isHere ? Theme.brand : row.state == .done ? StopStyle.done : DeckRouteStyle.soft
        let shape = RoundedRectangle(cornerRadius: 19 * u, style: .continuous)
        HStack(spacing: 10 * u) {
            lead(row, tint: tint, u: u, pitch: pitch)
            Image(systemName: PlanText.symbol(row.kind))
                .font(.system(size: 16 * u, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 36 * u, height: 36 * u)
                .background(Color.white.opacity(0.07), in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3 * u) {
                Text(verbatim: row.name)
                    .font(.system(size: 15.5 * u, weight: .bold))
                    .foregroundStyle(Theme.text)
                let line = [row.at.map { DashEcoFormat.clock($0, timeZone: .current) }, row.stayMin.map { PlanText.stay($0) }].compactMap { $0 }
                if !line.isEmpty {
                    Text(verbatim: line.joined(separator: " · "))
                        .font(.system(size: 13 * u, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(DeckRouteStyle.sub)
                }
            }
            Spacer(minLength: 8 * u)
            trailing(row)
                .font(.system(size: 14 * u, weight: .bold))
                .monospacedDigit()
                .foregroundStyle(tint)
                .layoutPriority(1)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.75)
        .padding(.leading, 6 * u)
        .padding(.trailing, 14 * u)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(isHere ? StopStyle.hereCard : DeckRouteStyle.button, in: shape)
        .overlay(shape.strokeBorder(isHere || drag?.id == row.id ? Theme.brand.opacity(0.4) : Color.white.opacity(0.07), lineWidth: 1))
        .opacity(isHere || isAhead ? 1 : 0.62)
        .shadow(color: .black.opacity(drag?.id == row.id ? 0.6 : 0), radius: 14 * u, y: 6 * u)
        .contentShape(shape)
        .onTapGesture {
            // Where the rider is: back to «En la parada».
            guard isHere else { return }
            DeckHaptics.tap()
            model.deck.select(.route)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isHere ? .isButton : [])
        .accessibilityActions {
            if stops.canReorder, let i = row.index {
                if i > 0 { Button("Move up") { model.deck.moveStop(from: i, to: i - 1) } }
                if i < aheadCount - 1 { Button("Move down") { model.deck.moveStop(from: i, to: i + 1) } }
            }
        }
    }

    /// The first column: done, here, or the handle that moves the stop.
    @ViewBuilder private func lead(_ row: DeckTripStops.Row, tint: Color, u: CGFloat, pitch: CGFloat) -> some View {
        let width = 44 * u
        switch row.state {
        case .done:
            Image(systemName: "checkmark").font(.system(size: 16 * u, weight: .heavy)).foregroundStyle(tint).frame(width: width)
        case .passed, .skipped:
            Image(systemName: "arrow.uturn.up").font(.system(size: 14 * u, weight: .bold)).foregroundStyle(DeckRouteStyle.label).frame(width: width)
        case .here:
            Image(systemName: "mappin").font(.system(size: 18 * u, weight: .heavy)).foregroundStyle(tint).frame(width: width)
        case .ahead:
            Handle(u: u)
                .opacity(stops.canReorder ? 1 : 0.25)
                .frame(width: width)
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .highPriorityGesture(move(row, pitch: pitch), including: stops.canReorder ? .all : .subviews)
        }
    }

    /// Six dots, as in the design.
    private struct Handle: View {
        let u: CGFloat
        var body: some View {
            HStack(spacing: 4 * u) {
                ForEach(0 ..< 2, id: \.self) { _ in
                    VStack(spacing: 4 * u) {
                        ForEach(0 ..< 3, id: \.self) { _ in Circle().fill(DeckRouteStyle.label).frame(width: 3.6 * u, height: 3.6 * u) }
                    }
                }
            }
        }
    }

    @ViewBuilder private func trailing(_ row: DeckTripStops.Row) -> some View {
        switch row.state {
        case .done: Text("Visited")
        case .passed: Text("Passed")
        case .skipped: Text("Skipped")
        case .here: Text("Here")
        case .ahead:
            if let m = row.inM { Text(verbatim: HomeText.distance(m, model.fuel.units)) }
        }
    }

    // MARK: Moving a stop

    private var aheadCount: Int { stops.rows.filter { $0.index != nil }.count }

    /// A row's offset while one is dragged: the finger's for that one, one place for those it goes past.
    private func shift(_ row: DeckTripStops.Row, pitch: CGFloat) -> CGFloat {
        guard let d = drag, let i = row.index else { return 0 }
        if row.id == d.id { return d.isDropped ? CGFloat(d.to - d.from) * pitch : d.dy }
        if d.from < i, i <= d.to { return -pitch }
        if d.to <= i, i < d.from { return pitch }
        return 0
    }

    private func move(_ row: DeckTripStops.Row, pitch: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 3, coordinateSpace: .global)
            .onChanged { g in
                guard stops.canReorder, let from = row.index, drag?.isDropped != true else { return }
                let to = min(max(from + Int((g.translation.height / pitch).rounded()), 0), aheadCount - 1)
                if let d = drag, d.id == row.id, d.to != to { DeckHaptics.select() }
                withAnimation(reduceMotion || drag?.to == to ? nil : .snappy(duration: 0.22)) {
                    drag = Drag(id: row.id, from: from, to: to, dy: g.translation.height)
                }
            }
            .onEnded { _ in
                guard var d = drag, d.id == row.id else { return }
                guard d.to != d.from else {
                    withAnimation(reduceMotion ? nil : .snappy(duration: 0.25)) { drag = nil }
                    return
                }
                DeckHaptics.tap()
                d.isDropped = true
                withAnimation(reduceMotion ? nil : .snappy(duration: 0.2)) { drag = d }
                model.deck.moveStop(from: d.from, to: d.to)
                // The rows come in their new order in a moment; if they do not, the row goes back.
                Task { @MainActor in
                    try? await Task.sleep(for: .seconds(1.5))
                    if drag == d { withAnimation(.snappy(duration: 0.25)) { drag = nil } }
                }
            }
    }

    // MARK: The buttons

    private func buttons(_ u: CGFloat) -> some View {
        VStack(spacing: 8 * u) {
            StopButton(symbol: "plus", tint: Theme.brand, title: Text("Add stop"), u: u) { act(.places) }
            orderButton(u)
            StopButton(symbol: "forward.end.fill", tint: DeckRouteStyle.soft, title: Text("Skip the next one"), isEnabled: isEnabled(.skipNextStop), u: u) {
                act(.skipNextStop)
            }
            StopButton(symbol: "xmark", tint: StopStyle.end, title: Text("End here"), ink: StopStyle.end, u: u) { act(.endRoute) }
        }
    }

    @ViewBuilder private func orderButton(_ u: CGFloat) -> some View {
        let on = isEnabled(.bestOrder)
        switch stops.order {
        case .idle:
            StopButton(symbol: "arrow.up.arrow.down", tint: DeckRouteStyle.soft, title: Text("Best order"), isEnabled: on, u: u) { act(.bestOrder) }
        case .checking:
            StopButton(symbol: nil, tint: DeckRouteStyle.soft, title: Text("Looking for the best order…"), isEnabled: true, u: u) {}
        case .best:
            StopButton(symbol: "checkmark", tint: StopStyle.done, title: Text("It is the best order"), ink: StopStyle.done, isEnabled: on, u: u) { act(.bestOrder) }
        case let .applied(saved):
            StopButton(symbol: "checkmark", tint: StopStyle.done,
                       title: saved >= 60 ? Text("\(DeckFormat.duration(Int(saved))) less") : Text("Order changed"), ink: StopStyle.done, isEnabled: on, u: u) {
                act(.bestOrder)
            }
        case .unknown:
            StopButton(symbol: "wifi.slash", tint: DeckRouteStyle.sub, title: Text("No signal to compare"), isEnabled: on, u: u) { act(.bestOrder) }
        }
    }

    private struct StopButton: View {
        let symbol: String?
        let tint: Color
        let title: Text
        var ink: Color = Theme.text
        var isEnabled = true
        let u: CGFloat
        let action: () -> Void

        var body: some View {
            Button(action: action) {
                HStack(spacing: 10 * u) {
                    if let symbol {
                        Image(systemName: symbol)
                            .font(.system(size: 17 * u, weight: .bold))
                            .foregroundStyle(tint)
                            .contentTransition(.symbolEffect(.replace))
                    } else {
                        ProgressView().tint(tint)
                    }
                    title
                        .font(.system(size: 15 * u, weight: .bold))
                        .foregroundStyle(ink)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                        .minimumScaleFactor(0.75)
                }
                .padding(.horizontal, 12 * u)
                .frame(maxWidth: .infinity)
                .frame(height: 62 * u)
                .background(DeckRouteStyle.button, in: RoundedRectangle(cornerRadius: 20 * u, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 20 * u, style: .continuous).strokeBorder(Color.white.opacity(0.08), lineWidth: 1))
            }
            .buttonStyle(DeckRoutePressStyle())
            .disabled(!isEnabled)
            .opacity(isEnabled ? 1 : 0.4)
        }
    }

    // MARK: Under them

    private func footer(_ u: CGFloat) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 28 * u) {
            if let end = stops.endAt {
                pair(stops.endIsHome ? Text("You get home at") : Text("You get to \(stops.destination) at"), DashEcoFormat.clock(end, timeZone: .current), u)
            }
            if let m = stops.remainM { pair(Text("To go"), HomeText.distance(m, model.fuel.units), u) }
            if let fuel = stops.fuel {
                let isFine: Bool = { if case .needed = fuel { return false } else { return true } }()
                Label {
                    fuelText(fuel)
                } icon: {
                    Image(systemName: "fuelpump.fill").font(.system(size: 14 * u, weight: .bold))
                }
                .foregroundStyle(isFine ? StopStyle.done : Theme.brand)
            }
            Spacer(minLength: 0)
        }
        .font(.system(size: 14.5 * u, weight: .semibold))
        .foregroundStyle(DeckRouteStyle.sub)
        .lineLimit(1)
        .minimumScaleFactor(0.65)
    }

    private func pair(_ label: Text, _ value: String, _ u: CGFloat) -> Text {
        label + Text(verbatim: " ") + Text(verbatim: value).font(.system(size: 17 * u, weight: .bold)).foregroundStyle(Theme.text)
    }

    private func fuelText(_ fuel: DeckTripStops.Fuel) -> Text {
        switch fuel {
        case let .spare(m, isFull):
            let left = HomeText.distance(m, model.fuel.units)
            return isFull ? Text("Full tank, \(left) to spare") : Text("You have \(left) to spare")
        case let .refuelAt(name): return Text("You refuel at \(name)")
        case .needed: return Text("You will need to refuel")
        }
    }

    // MARK: Acting

    private func isEnabled(_ action: DeckAction) -> Bool { model.deck.page.tiles.first { $0.action == action }?.isEnabled ?? false }

    private func act(_ action: DeckAction) {
        DeckHaptics.tap()
        model.deck.perform(action)
    }
}

// MARK: - «En la parada»

struct DeckStayView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let info: DeckStay
    /// The ring draws in on entry.
    @State private var drawn = false

    var body: some View {
        GeometryReader { proxy in
            let u = DeckRouteStyle.unit(proxy.size)
            HStack(spacing: 28 * u) {
                TimelineView(.periodic(from: .now, by: 1)) { time in ring(time.date, u) }
                    .frame(width: 232 * u, height: 232 * u)
                VStack(alignment: .leading, spacing: 0) {
                    title(u)
                    Spacer(minLength: 10 * u)
                    next(u)
                    HStack(spacing: 12 * u) {
                        Button { act(.stayMore) } label: {
                            HStack(spacing: 9 * u) {
                                Image(systemName: "plus").font(.system(size: 17 * u, weight: .heavy)).foregroundStyle(DeckRouteStyle.soft)
                                Text("\(DeckModel.stayStepMin) more min").font(.system(size: 15 * u, weight: .bold)).foregroundStyle(Theme.text)
                            }
                            .frame(width: 150 * u, height: 84 * u)
                            .background(DeckRouteStyle.button, in: RoundedRectangle(cornerRadius: 22 * u, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 22 * u, style: .continuous).strokeBorder(Color.white.opacity(0.08), lineWidth: 1))
                        }
                        Button { act(.leaveStop) } label: {
                            HStack(spacing: 12 * u) {
                                Image(systemName: "location.north.fill").font(.system(size: 21 * u, weight: .bold))
                                Text("Go on now").font(.system(size: 21 * u, weight: .heavy)).tracking(-0.4 * u)
                            }
                            .foregroundStyle(.black)
                            .frame(maxWidth: .infinity)
                            .frame(height: 84 * u)
                            .background(Theme.brand, in: RoundedRectangle(cornerRadius: 26 * u, style: .continuous))
                        }
                    }
                    .buttonStyle(DeckRoutePressStyle())
                    .padding(.top, 18 * u)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            }
            .padding(.vertical, 10 * u)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .onAppear {
            guard !drawn else { return }
            withAnimation(reduceMotion ? nil : .timingCurve(0.3, 0, 0.2, 1, duration: 1.4)) { drawn = true }
        }
    }

    // MARK: The ring

    private func ring(_ now: Date, _ u: CGFloat) -> some View {
        let stay = info.stay
        let left = stay.leftSec(now: now)
        let isOver = (left ?? 0) < 0
        let here = max(0, now.timeIntervalSince1970 - Double(stay.sinceMs) / 1000)
        // Nobody said how long: the time spent here.
        let minutes = left.map { Int((abs($0) / 60).rounded(.up)) } ?? Int(here / 60)
        let isShort = minutes < 100
        let number = (isOver ? "+" : "") + (isShort ? "\(minutes)" : DeckFormat.duration(minutes * 60))
        let part = stay.fractionLeft(now: now) ?? 0
        return ZStack {
            Circle().stroke(StopStyle.track, lineWidth: 11 * u)
            Circle()
                .trim(from: 0, to: drawn ? part : 1)
                .stroke(Theme.brand, style: StrokeStyle(lineWidth: 11 * u, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .opacity(part > 0 ? 1 : 0)
                .animation(reduceMotion || !drawn ? nil : .linear(duration: 1), value: part)
            VStack(spacing: 3 * u) {
                (left == nil ? Text("Here for") : isOver ? Text("Extra time") : Text("You have left"))
                    .font(.system(size: 14.5 * u, weight: .semibold))
                Text(verbatim: number)
                    .font(.system(size: (isShort ? 76 : 44) * u, weight: .heavy))
                    .tracking((isShort ? -3 : -1) * u)
                    .monospacedDigit()
                    .contentTransition(.numericText(countsDown: !isOver && left != nil))
                    .foregroundStyle(isOver ? Theme.brand : Theme.text)
                    .animation(reduceMotion ? nil : .snappy(duration: 0.3), value: number)
                caption(isShort, isOver)
                    .font(.system(size: 15 * u, weight: .semibold))
                    .padding(.horizontal, 8 * u)
            }
            .foregroundStyle(DeckRouteStyle.sub)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .padding(.horizontal, 26 * u)
        }
        .padding(6 * u)
        .accessibilityElement(children: .combine)
    }

    /// «min · sales 08:11», «min · desde las 07:41».
    private func caption(_ isShort: Bool, _ isOver: Bool) -> Text {
        let unit = Text(verbatim: isShort ? "min · " : "")
        if let leave = info.stay.leaveAt {
            let clock = DashEcoFormat.clock(leave, timeZone: .current)
            return unit + (isOver ? Text("due out \(clock)") : Text("leave at \(clock)"))
        }
        return unit + Text("since \(DeckFormat.clock(Double(info.stay.sinceMs) / 1000))")
    }

    // MARK: The stop and what comes next

    private func title(_ u: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 7 * u) {
            HStack(spacing: 9 * u) {
                Image(systemName: PlanText.symbol(info.kind)).font(.system(size: 15 * u, weight: .bold))
                Text("Stop \(info.number) of \(info.count)").font(.system(size: 14 * u, weight: .bold))
            }
            .foregroundStyle(Theme.brand)
            Text(verbatim: info.name)
                .font(.system(size: 38 * u, weight: .heavy))
                .tracking(-1.5 * u)
                .foregroundStyle(Theme.text)
                .minimumScaleFactor(0.55)
            if !info.note.isEmpty {
                Text("“\(info.note)”")
                    .font(.system(size: 15.5 * u, weight: .semibold))
                    .foregroundStyle(DeckRouteStyle.soft)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
            }
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func next(_ u: CGFloat) -> some View {
        if let next = info.next {
            let units = model.fuel.units
            Button { act(.stops) } label: {
                VStack(alignment: .leading, spacing: 9 * u) {
                    HStack {
                        Text("What comes next")
                            .font(.system(size: 11.5 * u, weight: .medium, design: .monospaced))
                            .tracking(1.6 * u)
                            .textCase(.uppercase)
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right").font(.system(size: 13 * u, weight: .bold)).accessibilityHidden(true)
                    }
                    .foregroundStyle(DeckRouteStyle.label)
                    HStack(alignment: .firstTextBaseline, spacing: 12 * u) {
                        Text(verbatim: next.name)
                            .font(.system(size: 24 * u, weight: .heavy))
                            .tracking(-0.6 * u)
                            .foregroundStyle(Theme.text)
                        Spacer(minLength: 0)
                        Text(verbatim: [next.legM.map { HomeText.distance($0, units) }, next.legSec.map { DeckFormat.duration(Int($0)) }]
                            .compactMap { $0 }.joined(separator: " · "))
                            .font(.system(size: 18 * u, weight: .bold))
                            .monospacedDigit()
                            .foregroundStyle(DeckRouteStyle.soft)
                            .layoutPriority(1)
                    }
                    facts(next, units, u)
                }
                .padding(.vertical, 15 * u)
                .padding(.horizontal, 20 * u)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(DeckRouteStyle.button, in: RoundedRectangle(cornerRadius: 24 * u, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 24 * u, style: .continuous).strokeBorder(Color.white.opacity(0.08), lineWidth: 1))
            }
            .buttonStyle(DeckRoutePressStyle())
            .accessibilityHint(Text("Your stops"))
        }
    }

    @ViewBuilder private func facts(_ next: DeckStay.Next, _ units: MapUnits, _ u: CGFloat) -> some View {
        let leg = next.leg
        if leg.isDry != nil || leg.heightM != nil || next.refuels {
            HStack(spacing: 20 * u) {
                if leg.isDry == true {
                    fact(Text("Dry"), StopStyle.done, u) { Image(systemName: "checkmark") }
                } else if leg.isDry == false {
                    fact(leg.rainAt.map { Text("Rain at \(DashEcoFormat.clock($0, timeZone: .current))") } ?? Text("Raining"), StopStyle.rain, u) {
                        Image(systemName: "drop.fill")
                    }
                }
                if let h = leg.heightM {
                    let v = DashEcoFormat.altitude((abs(h) / 10).rounded() * 10, imperial: units == .imperial, language: DeckFormat.language)
                    let text = "\(v.value) \(v.unit)"
                    fact(h > 0 ? Text("Climbs \(text)") : Text("Drops \(text)"), Theme.brand, u) {
                        DeckGlyph(kind: h > 0 ? .climb : .descent, size: 17 * u)
                    }
                }
                if next.refuels { fact(Text("You refuel there"), Theme.brand, u) { Image(systemName: "fuelpump.fill") } }
            }
        }
    }

    private func fact<Icon: View>(_ text: Text, _ tint: Color, _ u: CGFloat, @ViewBuilder icon: () -> Icon) -> some View {
        HStack(spacing: 7 * u) {
            icon().font(.system(size: 14 * u, weight: .bold)).foregroundStyle(tint)
            text.font(.system(size: 14 * u, weight: .semibold)).foregroundStyle(DeckRouteStyle.sub)
        }
    }

    private func act(_ action: DeckAction) {
        DeckHaptics.tap()
        model.deck.perform(action)
    }
}
