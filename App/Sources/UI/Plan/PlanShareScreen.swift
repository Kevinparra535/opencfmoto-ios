// SPDX-License-Identifier: AGPL-3.0-or-later
// Giving a route away (design «RutaCompartir»): its code for the group to scan, and the link, the file and the GPX to
// send it. The route travels inside the code and inside the link; nothing is uploaded.

import SwiftUI
import UniformTypeIdentifiers
import OpenCfMotoApple
import OpenCfMotoCore
import OpenCfMotoAppModel

struct PlanShareSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let plan: PlanModel
    let close: () -> Void
    @State private var options = SharedRoute.Options()
    @State private var code: RouteQRCode?
    @State private var errors = FeatureShareErrors()

    var body: some View {
        let route = plan.shared(options)
        ScrollView {
            VStack(spacing: 0) {
                header
                if let text = route.code {
                    picture(isFine: text.utf8.count > 200).padding(.top, 20)
                    VStack(spacing: 7) {
                        Text("For your group to scan").homeFont(23, .heavy, limit: 1.4).tracking(-0.5).foregroundStyle(Theme.text)
                        Text("The route travels inside the code. It goes through no server and asks for no account.")
                            .homeFont(14.5).foregroundStyle(HomeStyle.muted)
                    }
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 18)
                } else {
                    tooLong.padding(.top, 20)
                }
                choices.padding(.top, 22)
                send(route).padding(.top, 18)
            }
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, HomeStyle.side)
            .padding(.top, 22)
            .padding(.bottom, 20)
        }
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize)
        .background(Color.black.ignoresSafeArea())
        .presentationDragIndicator(.visible)
        .tint(Theme.brand)
        .task(id: route.code) {
            guard let text = route.code else { code = nil; return }
            let made = await Task.detached(priority: .userInitiated) { RouteQRCode(text) }.value
            guard !Task.isCancelled else { return }
            withAnimation(reduceMotion || code == nil ? nil : .easeInOut(duration: 0.25)) { code = made }
        }
        .alert(Text("It could not be shared"), isPresented: $errors.isPresented) {
            Button("OK", role: .cancel) {}
        } message: {
            if let message = errors.message { Text(verbatim: message) }
        }
        .sensoryFeedback(.selection, trigger: options)
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Share route").homeFont(20, .heavy, limit: 1.4).tracking(-0.3).foregroundStyle(Theme.text).accessibilityAddTraits(.isHeader)
                (plan.plan.title.map { Text(verbatim: $0) } ?? Text("New route")).homeFont(14, limit: 1.4).foregroundStyle(HomeStyle.muted).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            HomeHeaderButton(action: close) { Image(systemName: "xmark").accessibilityLabel(Text("Close")) }
        }
    }

    /// `isFine`: many small squares, drawn larger for the camera of the other phone.
    private func picture(isFine: Bool) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 34, style: .continuous).fill(Color(hex: 0xF4F1EA))
            if let code {
                RouteQRPicture(code: code).padding(isFine ? 20 : 26).transition(.opacity)
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .frame(maxWidth: isFine ? 324 : 300)
        .shadow(color: Theme.brand.opacity(0.22), radius: 34)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Code of the route"))
        .accessibilityAddTraits(.isImage)
    }

    private var tooLong: some View {
        HomeRow(tone: .amber, symbol: "qrcode", title: Text("Too long for a code"), detail: Text("Send it as a file"))
    }

    // MARK: What goes in it

    @ViewBuilder
    private var choices: some View {
        let home = plan.showsHome, notes = plan.noteCount
        if home || notes > 0 {
            VStack(spacing: 0) {
                if home {
                    choice("house.fill", Text("Hide my home"), Text("It begins at the first stop"), isOn: $options.hidesHome)
                }
                if home, notes > 0 { HomeStyle.line.frame(height: 1).padding(.horizontal, 14) }
                if notes > 0 {
                    choice("pencil", Text("Include my notes"), notes == 1 ? Text("1 note on this route") : Text("\(notes) notes on this route"),
                           isOn: $options.includesNotes)
                }
            }
            .homeTile(22)
        }
    }

    private func choice(_ symbol: String, _ title: Text, _ detail: Text, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            HStack(spacing: 12) {
                Image(systemName: symbol)
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(isOn.wrappedValue ? Theme.brand : HomeStyle.soft)
                    .frame(width: 38, height: 38)
                    .background((isOn.wrappedValue ? Theme.brand : HomeStyle.soft).opacity(0.17), in: Circle())
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    title.homeFont(16, .bold).foregroundStyle(Theme.text)
                    detail.homeFont(13.5).foregroundStyle(HomeStyle.muted)
                }
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .tint(Theme.brand)
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .frame(minHeight: 66)
    }

    // MARK: Sending it

    private func send(_ route: SharedRoute) -> some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: typeSize.isAccessibilitySize ? 1 : 3)
        let name = plan.plan.title ?? String(localized: "Route"), plans = model.plans, plan = plan
        return VStack(alignment: .leading, spacing: 9) {
            HomeCaption(Text("Or send it")).padding(.leading, 2)
            LazyVGrid(columns: columns, spacing: 8) {
                if let link = route.sendableLink, let url = URL(string: link) {
                    ShareLink(item: url, subject: Text(verbatim: name), message: Text("A route for your bike: \(name)"),
                              preview: SharePreview(name)) {
                        tile("link", Text("Link"), Text("For the chat"))
                    }
                }
                ShareLink(item: FeatureLazyFile<FeatureRouteKind>(make: errors.guarded { try plans.exportRoute(route) }),
                          preview: SharePreview(name)) {
                    tile("doc", Text("File"), Text("With everything"))
                }
                ShareLink(item: FeatureLazyFile<FeatureGPXKind>(make: errors.guarded { try plans.exportGPX(route, of: plan) }),
                          preview: SharePreview(name)) {
                    tile("point.topleft.down.to.point.bottomright.curvepath", Text("GPX"), Text("Other apps"))
                }
            }
            .buttonStyle(HomePressStyle())
            Text("The link carries the route inside too. Whoever does not have the app sees how to install it.")
                .homeFont(13.5)
                .foregroundStyle(HomeStyle.muted)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 2)
                .padding(.top, 6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func tile(_ symbol: String, _ title: Text, _ detail: Text) -> some View {
        VStack(spacing: 6) {
            Image(systemName: symbol).font(.system(size: 19, weight: .bold)).foregroundStyle(HomeStyle.soft).frame(height: 24).accessibilityHidden(true)
            title.homeFont(15.5, .bold, limit: 1.5).foregroundStyle(Theme.text)
            detail.homeFont(12.5, limit: 1.5).foregroundStyle(HomeStyle.muted)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.75)
        .padding(.horizontal, 6)
        .frame(maxWidth: .infinity, minHeight: 96)
        .homeTile(20)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// The squares of a code, with the app's mark in the middle.
struct RouteQRPicture: View {
    let code: RouteQRCode

    var body: some View {
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height), unit = side / CGFloat(code.side)
            ZStack {
                Canvas { context, _ in
                    var squares = Path()
                    for row in 0 ..< code.side {
                        // The squares that touch are one: no light line between them.
                        var column = 0
                        while column < code.side {
                            guard code.isDark(row: row, column: column) else { column += 1; continue }
                            let from = column
                            while column < code.side, code.isDark(row: row, column: column) { column += 1 }
                            squares.addRect(CGRect(x: CGFloat(from) * unit, y: CGFloat(row) * unit, width: CGFloat(column - from) * unit, height: unit + 0.3))
                        }
                    }
                    context.fill(squares, with: .color(Color(hex: 0x0A0B0D)))
                }
                MainBrandMark(height: CGFloat(code.hole) * unit * 0.82).foregroundStyle(Color(hex: 0x0A0B0D))
            }
            .frame(width: side, height: side)
        }
        .aspectRatio(1, contentMode: .fit)
    }
}

// MARK: - A route somebody shared

/// Design «RutaRecibir»: the route on the map, what it is with this bike today, and keeping it or setting off.
struct PlanReceivedScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.mainRouter) private var router
    @Environment(\.dismiss) private var dismiss
    let plan: PlanModel
    @State private var asksReplacing = false

    var body: some View {
        PlanPage(share: 0.34) {
            PlanMap(plan: plan, marksDay: true, framesDay: true).overlay { PlanCodeDissolve(route: plan.received) }
        } header: {
            HStack(spacing: 12) {
                Label { Text("A route for you").lineLimit(1).minimumScaleFactor(0.7) } icon: { Image(systemName: "qrcode.viewfinder") }
                    .homeFont(14, .bold, limit: 1.3)
                    .foregroundStyle(Theme.brand)
                    .padding(.horizontal, 13)
                    .frame(minHeight: 36)
                    .background(Color(hex: 0x2A1F08), in: Capsule())
                Spacer(minLength: 0)
                HomeHeaderButton { dismiss() } content: { Image(systemName: "xmark").accessibilityLabel(Text("Close")) }
            }
            .padding(.top, 6)
        } content: {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 5) {
                        (plan.plan.title.map { Text(verbatim: $0) } ?? Text("Route"))
                            .homeFont(29, .heavy, limit: 1.3).tracking(-0.9).foregroundStyle(Theme.text).accessibilityAddTraits(.isHeader)
                        summary.homeFont(14.5).foregroundStyle(HomeStyle.muted)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 2)
                    PlanDayChips(plan: plan)
                    PlanNotices(plan: plan, isReceived: true)
                    notes
                }
                .padding(.horizontal, HomeStyle.side)
                .padding(.bottom, 12)
            }
            .scrollIndicators(.hidden)
        } dock: {
            VStack(spacing: 4) {
                Button { if model.plans.replacesTrip { asksReplacing = true } else { ride() } } label: {
                    Text("Set off now").homeFont(16, .bold, limit: 1.4).foregroundStyle(Theme.text).frame(maxWidth: .infinity, minHeight: 48).contentShape(Rectangle())
                }
                .buttonStyle(HomePressStyle())
                .disabled(!plan.isWhole)
                HomePrimaryButton(symbol: "checkmark", title: Text("Save to My routes")) { keep() }
            }
            .confirmationDialog(Text("Change to this route?"), isPresented: $asksReplacing, titleVisibility: .visible) {
                Button("Ride this route") { ride() }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("The trip on its way ends and this one takes its place.")
            }
        }
        .planSwipeBack()
        .planOnScreen(plan, sky: true)
    }

    /// «4 paradas · 238 km · Divertida, sin autopistas».
    private var summary: Text {
        var line = PlanText.stops(plan.plan.stops.count)
        if let m = plan.ownDistanceM { line = line + Text(verbatim: " · " + HomeText.distance(m, model.fuel.units)) }
        let how = PlanRoadText.howToGo(plan.plan)
        return how.isEmpty ? line : line + Text(verbatim: " · " + how)
    }

    @ViewBuilder
    private var notes: some View {
        let all = plan.focusedStops.map(\.stop).filter { !$0.note.isEmpty }
        if !all.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                HomeCaption(Text("Notes on the route")).accessibilityAddTraits(.isHeader)
                ForEach(all) { stop in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(verbatim: stop.place.name).homeFont(13.5, .bold).foregroundStyle(HomeStyle.muted)
                        Text(verbatim: "«\(stop.note)»").homeFont(15).foregroundStyle(HomeStyle.soft)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 15)
                    .padding(.vertical, 12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .homeTile(20)
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    private func keep() {
        model.plans.keep(plan)
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        router?.kept(plan.id)
    }

    private func ride() {
        model.plans.keep(plan)
        if model.plans.ride(plan) { router?.switchTab(to: nil) } else { router?.kept(plan.id) }
    }
}

/// «El código se vuelve camino»: the squares of the code let go, and the road is under them. Once.
private struct PlanCodeDissolve: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let route: SharedRoute?
    @State private var code: RouteQRCode?
    @State private var began: Date?
    @State private var isDone = false

    private static let length = 1.1

    var body: some View {
        if !reduceMotion, !isDone {
            ZStack {
                Color.clear
                if let code, let began {
                    TimelineView(.animation) { time in
                        let t = min(1, time.date.timeIntervalSince(began) / Self.length)
                        Canvas { context, size in draw(code, t, context, size) }
                    }
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .task {
                guard let text = route?.code else { isDone = true; return }
                code = await Task.detached(priority: .userInitiated) { RouteQRCode(text) }.value
                began = Date()
                try? await Task.sleep(for: .seconds(Self.length + 0.1))
                isDone = true
            }
        }
    }

    private func draw(_ code: RouteQRCode, _ t: Double, _ context: GraphicsContext, _ size: CGSize) {
        let side = min(size.width, size.height) * 0.62, unit = side / CGFloat(code.side)
        let origin = CGPoint(x: (size.width - side) / 2, y: (size.height - side) / 2)
        for row in 0 ..< code.side {
            for column in 0 ..< code.side where code.isDark(row: row, column: column) {
                // Each one leaves at its own time, always the same.
                let k = UInt32(truncatingIfNeeded: row &* 7919 &+ column &* 104_729) &* 2_654_435_761
                let late = Double(k >> 24) / 255 * 0.55
                let gone = min(1, max(0, (t - late) / 0.45))
                guard gone < 1 else { continue }
                let s = unit * (1 - gone * 0.7), drift = CGFloat(gone * gone) * 26
                let at = CGPoint(x: origin.x + (CGFloat(column) + 0.5) * unit, y: origin.y + (CGFloat(row) + 0.5) * unit + drift)
                context.fill(Path(CGRect(x: at.x - s / 2, y: at.y - s / 2, width: s, height: s)), with: .color(Theme.brand.opacity(1 - gone)))
            }
        }
    }
}
