// SPDX-License-Identifier: AGPL-3.0-or-later
// «Sumar una moto» (docs/spec/rutas.md, design «RodadaSumar»): the code of the other rider's card, the bike chosen by
// hand (one that came before, one of the catalogue, or a rough answer), and the rider's own card for the others.

import SwiftUI
import UIKit
import PhotosUI
import OpenCfMotoApple
import OpenCfMotoCore
import OpenCfMotoAppModel

struct PartyAddSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let plan: PlanModel
    let close: () -> Void
    @State private var tab: PartyAddTab
    /// The card the camera, a photo or a link brought.
    @State private var found: BikeCard?
    @State private var picks = PartyPicks()
    @State private var added = 0
    /// The code of the one just added: still in front of the camera.
    @State private var skipped: String?
    @State private var lastRead: String?

    init(plan: PlanModel, tab: PartyAddTab, close: @escaping () -> Void) {
        self.plan = plan
        self.close = close
        _tab = State(initialValue: tab)
    }

    private var party: PartyModel { plan.party }
    private var card: BikeCard? {
        switch tab {
        case .scan: return found
        case .byHand: return picks.card
        case .mine: return nil
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 14) {
                header
                PartyTabs(tab: $tab)
            }
            .padding(.horizontal, HomeStyle.side)
            .padding(.top, 20)
            .padding(.bottom, 12)
            switch tab {
            case .scan: PartyScanPane(found: $found, skipped: $skipped, lastRead: $lastRead)
            case .byHand: PartyHandPane(picks: $picks, recent: model.plans.recentCards)
            case .mine: PartyMinePane(plan: plan, close: close)
            }
        }
        .frame(maxWidth: 600)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Color.black.ignoresSafeArea())
        .safeAreaInset(edge: .bottom, spacing: 0) { dock }
        .presentationDragIndicator(.visible)
        .presentationBackground(.black)
        .tint(Theme.brand)
        .animation(reduceMotion ? nil : .snappy(duration: 0.3), value: card)
        .animation(reduceMotion ? nil : .snappy(duration: 0.3), value: tab)
        .sensoryFeedback(.success, trigger: added)
        .sensoryFeedback(.selection, trigger: tab)
        .onChange(of: model.plans.arrivedCard, initial: true) { _, card in
            guard let card else { return }
            tab = .scan
            found = card
            model.plans.cardTaken()
        }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Add a bike to the group").homeFont(20, .heavy, limit: 1.4).tracking(-0.3).foregroundStyle(Theme.text).accessibilityAddTraits(.isHeader)
                (party.isEmpty ? Text("Nobody else yet") : Text("Group of \(party.bikes.count)")).homeFont(14, limit: 1.4)
                    .foregroundStyle(HomeStyle.muted).contentTransition(.numericText())
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            HomeHeaderButton(action: close) { Image(systemName: "xmark").accessibilityLabel(Text("Close")) }
        }
    }

    // MARK: At the thumb

    @ViewBuilder
    private var dock: some View {
        if let card, !picks.isTyping {
            VStack(spacing: 10) {
                if tab == .byHand {
                    PartyCardRow(card: card, isFound: true).homeTile(22, line: HomeStyle.mint.opacity(0.4))
                    if picks.takesLoad { PartyLoadChips(load: picks.load) { picks.load = $0 } }
                }
                if party.isFull {
                    note(Text("The group is full"))
                } else if party.has(card) {
                    note(Text("There is one just like it in the group"))
                }
                if tab == .scan, !party.isFull {
                    PlanTileButton(symbol: "plus", title: Text("Add and scan another")) { add(card, stays: true) }
                }
                HomePrimaryButton(symbol: "checkmark", title: Text("Add to the group"), height: 66, symbolSize: 20) { add(card, stays: false) }
                    .disabled(party.isFull)
                    .background(.black, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
            }
            .padding(.horizontal, HomeStyle.side)
            .padding(.top, 14)
            .padding(.bottom, 6)
            .frame(maxWidth: 600)
            .frame(maxWidth: .infinity)
            .background {
                LinearGradient(colors: [.black.opacity(0), .black], startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.12)).ignoresSafeArea()
            }
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }

    private func note(_ text: Text) -> some View {
        text.homeFont(13.5, .semibold).foregroundStyle(Theme.brand).fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 2)
    }

    private func add(_ card: BikeCard, stays: Bool) {
        guard party.add(card) else { return }
        added += 1
        guard stays else { return close() }
        skipped = lastRead
        found = nil
    }
}

private struct PartyTabs: View {
    @Binding var tab: PartyAddTab

    var body: some View {
        HStack(spacing: 0) {
            ForEach(PartyAddTab.allCases, id: \.self) { t in
                Button { tab = t } label: {
                    title(t).homeFont(15, .bold, limit: 1.35).lineLimit(1).minimumScaleFactor(0.65)
                        .foregroundStyle(t == tab ? Theme.text : HomeStyle.muted)
                        .padding(.horizontal, 6)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background {
                            if t == tab { Color.clear.homeTile(16, fill: HomeStyle.tileHigh, line: Theme.brand.opacity(0.6), lineWidth: 1.5) }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(HomePressStyle())
                .accessibilityAddTraits(t == tab ? .isSelected : [])
            }
        }
        .padding(4)
        .homeTile(20, fill: HomeStyle.field)
    }

    private func title(_ t: PartyAddTab) -> Text {
        switch t {
        case .scan: return Text("Scan")
        case .byHand: return Text("By hand")
        case .mine: return Text("My card")
        }
    }
}

// MARK: - Its code

private struct PartyScanPane: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    @Binding var found: BikeCard?
    @Binding var skipped: String?
    @Binding var lastRead: String?
    @State private var camera: ScanCameraState = .checking
    @State private var maxZoom = 3.0
    @State private var hint: Text?
    @State private var rejected: String?
    @State private var photo: PhotosPickerItem?
    @State private var isReading = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                finder
                if let hint { hint.homeFont(14.5, .semibold).foregroundStyle(HomeStyle.coral).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 2) }
                if let found {
                    HomeCaption(Text("Found")).padding(.leading, 2).padding(.top, 4)
                    PartyCardRow(card: found, isFound: true).homeTile(22, line: HomeStyle.mint.opacity(0.5), lineWidth: 1.5)
                } else {
                    PhotosPicker(selection: $photo, matching: .images) {
                        Label { isReading ? Text("Reading the photo…") : Text("Import QR from photo") } icon: { Image(systemName: "photo") }
                            .homeFont(15, .bold, limit: 1.4)
                            .foregroundStyle(HomeStyle.soft)
                            .frame(maxWidth: .infinity, minHeight: 50)
                            .homeTile(18)
                    }
                    .buttonStyle(HomePressStyle())
                    .disabled(isReading)
                }
                Text("The card says which bike it is, how far it goes and what it carries. No name, no phone and no location.")
                    .homeFont(13.5).foregroundStyle(HomeStyle.muted).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 2)
            }
            .padding(.horizontal, HomeStyle.side)
            .padding(.bottom, 16)
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollIndicators(.hidden)
        .task { camera = await ScanCameraState.resolve() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active, camera == .denied { Task { camera = await ScanCameraState.resolve() } }
        }
        .onChange(of: photo) { _, item in
            guard let item else { return }
            photo = nil
            read(item)
        }
    }

    private var finder: some View {
        let isReady = camera == .dataScanner || camera == .captureSession
        return ZStack {
            Color(hex: 0x0D1117)
            reader
            if isReady {
                PartyCorners().stroke(Theme.brand, style: StrokeStyle(lineWidth: 6, lineCap: .round, lineJoin: .round))
                    .aspectRatio(1, contentMode: .fit).padding(38).accessibilityHidden(true)
                VStack {
                    Spacer()
                    Text("Point at the other rider's card").homeFont(14, .bold, limit: 1.3).foregroundStyle(Theme.text)
                        .multilineTextAlignment(.center).shadow(color: .black, radius: 4).padding(.horizontal, 16).padding(.bottom, 12)
                }
            }
        }
        // A square while it reads; once it has one, room for the card.
        .aspectRatio(found == nil ? 1.05 : 1.5, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 30, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 30, style: .continuous).strokeBorder(HomeStyle.line, lineWidth: 1))
    }

    @ViewBuilder
    private var reader: some View {
        let isOn = found == nil && !isReading && scenePhase == .active
        switch camera {
        case .checking: ProgressView().tint(.white)
        case .dataScanner: QRDataScannerView(zoom: 1, maxZoom: $maxZoom, isActive: isOn) { take($0) }
        case .captureSession: QRCaptureSessionView(zoom: 1, maxZoom: $maxZoom, isActive: isOn) { take($0) }
        case .denied: off(Text("Camera access is off"), Text("Allow it in Settings, open the code from a photo or add the bike by hand."), asks: true)
        case .restricted: off(Text("Camera access is restricted"), Text("Open the code from a photo or add the bike by hand."))
        case .unavailable: off(Text("No camera available"), Text("Open the code from a photo or add the bike by hand."))
        }
    }

    private func off(_ title: Text, _ detail: Text, asks: Bool = false) -> some View {
        VStack(spacing: 10) {
            Image(systemName: "camera.fill").font(.system(size: 26, weight: .bold)).foregroundStyle(HomeStyle.muted).accessibilityHidden(true)
            title.homeFont(17, .bold, limit: 1.3).foregroundStyle(Theme.text)
            if found == nil {
                detail.homeFont(14, limit: 1.3).foregroundStyle(HomeStyle.muted)
                if asks { HomeRowButton(title: Text("Open Settings")) { model.permissions.openAppSettings() } }
            }
        }
        .multilineTextAlignment(.center)
        .minimumScaleFactor(0.7)
        .padding(20)
    }

    /// The camera says the same code many times a second.
    private func take(_ text: String, fromPhoto: Bool = false) {
        guard found == nil, fromPhoto || (text != skipped && text != rejected) else { return }
        guard BikeCard.payload(in: text) != nil else {
            return reject(text, SharedRoute.payload(in: text) != nil ? Text("That is the code of a route, not of a bike") : Text("That code has no bike"))
        }
        guard let card = BikeCard(link: text) else { return reject(text, Text(verbatim: model.plans.words.unreadableCard)) }
        hint = nil
        rejected = nil
        skipped = nil
        lastRead = text
        found = card
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

    private func reject(_ text: String?, _ why: Text) {
        rejected = text
        hint = why
        UINotificationFeedbackGenerator().notificationOccurred(.warning)
    }

    private func read(_ item: PhotosPickerItem) {
        isReading = true
        Task { @MainActor in
            defer { isReading = false }
            guard let data = try? await item.loadTransferable(type: Data.self) else { return reject(nil, Text("QR photo failed")) }
            let text = await Task.detached(priority: .userInitiated) { QRPhotoDecoder.firstQRCode(in: data) }.value
            if let text { take(text, fromPhoto: true) } else { reject(nil, Text("There is no code in that photo")) }
        }
    }
}

/// The four corners of the finder.
private struct PartyCorners: Shape {
    func path(in r: CGRect) -> Path {
        let arm = min(r.width, r.height) * 0.17, round = arm * 0.45
        var p = Path()
        let corners: [(CGFloat, CGFloat, CGFloat, CGFloat)] = [
            (r.minX, r.minY, 1, 1), (r.maxX, r.minY, -1, 1), (r.maxX, r.maxY, -1, -1), (r.minX, r.maxY, 1, -1),
        ]
        for (x, y, dx, dy) in corners {
            p.move(to: CGPoint(x: x, y: y + dy * arm))
            p.addLine(to: CGPoint(x: x, y: y + dy * round))
            p.addQuadCurve(to: CGPoint(x: x + dx * round, y: y), control: CGPoint(x: x, y: y))
            p.addLine(to: CGPoint(x: x + dx * arm, y: y))
        }
        return p
    }
}

// MARK: - By hand

/// What is chosen by hand, kept while the rider looks at another tab.
struct PartyPicks: Equatable {
    enum Pick: Equatable { case recent(UUID), model(String), other }
    var pick: Pick?
    var recent: BikeCard?
    var load = RideLoad.solo
    var name = ""
    var roughKm: Int?
    var query = ""
    var isTyping = false

    /// A card of before carries its own, and a rough answer is what it is.
    var takesLoad: Bool { if case .model? = pick { return true } else { return false } }

    var card: BikeCard? {
        switch pick {
        case .recent?: return recent
        case let .model(id)?: return FuelCatalog.entry(id: id).flatMap { BikeCard($0, load: load) }
        case .other?: return roughKm.flatMap { BikeCard(name: name, rangeKm: Double($0)) }
        case nil: return nil
        }
    }
}

private struct PartyHandPane: View {
    @Environment(AppModel.self) private var model
    @Binding var picks: PartyPicks
    /// As they were when the tab opened: the one just added does not jump under the finger.
    @State private var recent: [BikeCard]
    @FocusState private var focus: Field?
    private enum Field { case search, name }

    init(picks: Binding<PartyPicks>, recent: [BikeCard]) {
        _picks = picks
        _recent = State(initialValue: Array(recent.prefix(4)))
    }

    var body: some View {
        let words = picks.query.trimmingCharacters(in: .whitespacesAndNewlines)
        let entries = words.isEmpty ? FuelCatalog.all : FuelCatalog.search(words, brand: nil)
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 10) {
                if !recent.isEmpty, words.isEmpty { before }
                field
                other
                if entries.isEmpty {
                    Text("No models match. Try only the number, like 450.").homeFont(15).foregroundStyle(HomeStyle.muted)
                        .fixedSize(horizontal: false, vertical: true).padding(.vertical, 8)
                }
                ForEach(FuelCatalog.sections(entries), id: \.brand) { section in
                    HomeCaption(Text(verbatim: section.brand.displayName)).padding(.horizontal, 2).padding(.top, 8)
                    VStack(spacing: 0) {
                        ForEach(section.entries) { e in
                            if e.id != section.entries.first?.id { HomeStyle.line.frame(height: 1).padding(.horizontal, 14) }
                            row(e)
                        }
                    }
                    .homeTile(22)
                }
            }
            .padding(.horizontal, HomeStyle.side)
            .padding(.bottom, 16)
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.immediately)
        .onChange(of: focus) { _, f in picks.isTyping = f != nil }
        .sensoryFeedback(.selection, trigger: picks.pick)
    }

    private var before: some View {
        VStack(alignment: .leading, spacing: 8) {
            HomeCaption(Text("They rode with you")).padding(.horizontal, 2)
            VStack(spacing: 0) {
                ForEach(recent) { c in
                    if c.id != recent.first?.id { HomeStyle.line.frame(height: 1).padding(.horizontal, 14) }
                    Button {
                        focus = nil
                        picks.recent = c
                        picks.pick = .recent(c.id)
                    } label: {
                        PartyCardRow(card: c, isOn: picks.pick == .recent(c.id))
                    }
                    .buttonStyle(HomePressStyle())
                }
            }
            .homeTile(22)
        }
        .padding(.bottom, 8)
    }

    private var field: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").font(.system(size: 18, weight: .bold)).foregroundStyle(HomeStyle.muted).accessibilityHidden(true)
            TextField(text: $picks.query, prompt: Text("Brand or model").foregroundStyle(HomeStyle.dim)) { Text("Search model") }
                .homeFont(16.5, limit: 1.4)
                .foregroundStyle(Theme.text)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .submitLabel(.search)
                .focused($focus, equals: .search)
            if !picks.query.isEmpty {
                Button { picks.query = "" } label: {
                    Image(systemName: "xmark.circle.fill").font(.system(size: 18)).foregroundStyle(HomeStyle.dim).frame(width: 44, height: 44)
                }
                .buttonStyle(HomePressStyle())
                .accessibilityLabel(Text("Clear"))
                .padding(.trailing, -12)
            }
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 52)
        .homeTile(18, fill: HomeStyle.field, line: focus == .search ? Theme.brand.opacity(0.7) : HomeStyle.line, lineWidth: focus == .search ? 1.5 : 1)
    }

    /// Not in the catalogue: its name and, more or less, how far it goes. No figure is made up for it.
    @ViewBuilder
    private var other: some View {
        let isOn = picks.pick == .other
        VStack(alignment: .leading, spacing: 12) {
            Button {
                focus = nil
                picks.pick = isOn ? nil : .other
            } label: {
                HStack(spacing: 12) {
                    Text("It is not in the list").homeFont(16, .bold).foregroundStyle(isOn ? Theme.brand : Theme.text)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: isOn ? "chevron.up" : "chevron.down").font(.system(size: 14, weight: .bold)).foregroundStyle(HomeStyle.dim)
                        .accessibilityHidden(true)
                }
                .frame(minHeight: 52)
                .contentShape(Rectangle())
            }
            .buttonStyle(HomePressStyle())
            if isOn {
                TextField(text: $picks.name, prompt: Text("Which bike is it? (optional)").foregroundStyle(HomeStyle.dim)) { Text("Which bike is it?") }
                    .homeFont(16, limit: 1.4)
                    .foregroundStyle(Theme.text)
                    .autocorrectionDisabled()
                    .submitLabel(.done)
                    .focused($focus, equals: .name)
                    .padding(.horizontal, 14)
                    .frame(minHeight: 50)
                    .homeTile(16, fill: HomeStyle.field)
                Text("How far does it go on a full tank?").homeFont(14.5, .semibold).foregroundStyle(HomeStyle.soft)
                HStack(spacing: 8) {
                    ForEach(BikeCard.roughRanges, id: \.self) { km in rough(km) }
                }
                Text("If you are not sure, choose the shorter one.").homeFont(13).foregroundStyle(HomeStyle.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, 14)
        .padding(.bottom, isOn ? 14 : 0)
        .homeTile(20, line: isOn ? Theme.brand.opacity(0.6) : HomeStyle.line)
    }

    private func rough(_ km: Int) -> some View {
        let isOn = picks.roughKm == km
        return Button {
            focus = nil
            picks.roughKm = km
        } label: {
            Text(verbatim: "~" + PartyText.km(Double(km), model.fuel.units))
                .homeFont(15, .bold, limit: 1.4)
                .lineLimit(1)
                .minimumScaleFactor(0.65)
                .foregroundStyle(isOn ? Theme.brand : HomeStyle.soft)
                .padding(.horizontal, 6)
                .frame(maxWidth: .infinity, minHeight: 50)
                .homeTile(16, fill: isOn ? Color(hex: 0x17130A) : HomeStyle.tileHigh, line: isOn ? Theme.brand : HomeStyle.line, lineWidth: isOn ? 1.5 : 1)
                .contentShape(Rectangle())
        }
        .buttonStyle(HomePressStyle())
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private func row(_ e: FuelCatalogEntry) -> some View {
        let isOn = picks.pick == .model(e.id), range = PartyText.km(e.fullRangeKm, model.fuel.units)
        return Button {
            focus = nil
            picks.pick = .model(e.id)
        } label: {
            HStack(spacing: 12) {
                Text(verbatim: e.model).homeFont(16, .bold).foregroundStyle(isOn ? Theme.brand : Theme.text)
                    .multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
                Text(verbatim: "~" + range).homeFont(15, .bold, limit: 1.4).monospacedDigit().lineLimit(1)
                    .foregroundStyle(isOn ? Theme.brand : HomeStyle.soft).accessibilityLabel(Text("About \(range)"))
                if isOn {
                    Image(systemName: "checkmark").font(.system(size: 16, weight: .heavy)).foregroundStyle(Theme.brand).accessibilityHidden(true)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .frame(minHeight: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(HomePressStyle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

// MARK: - The rider's own

private struct PartyMinePane: View {
    @Environment(AppModel.self) private var model
    @Environment(\.mainRouter) private var router
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let plan: PlanModel
    let close: () -> Void
    @State private var code: RouteQRCode?

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                if let card = plan.party.mine { mine(card) } else { missing }
            }
            .padding(.horizontal, HomeStyle.side)
            .padding(.bottom, 16)
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollIndicators(.hidden)
    }

    @ViewBuilder
    private func mine(_ card: BikeCard) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 34, style: .continuous).fill(Color(hex: 0xF4F1EA))
            if let code { RouteQRPicture(code: code).padding(26).transition(.opacity) }
        }
        .aspectRatio(1, contentMode: .fit)
        .frame(maxWidth: 270)
        .shadow(color: Theme.brand.opacity(0.22), radius: 34)
        .padding(.top, 6)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Code of your bike's card"))
        .accessibilityAddTraits(.isImage)
        .task(id: card.link) {
            let text = card.link
            let made = await Task.detached(priority: .userInitiated) { RouteQRCode(text) }.value
            guard !Task.isCancelled else { return }
            withAnimation(reduceMotion || code == nil ? nil : .easeInOut(duration: 0.25)) { code = made }
        }
        VStack(spacing: 5) {
            PartyText.name(card).homeFont(23, .heavy, limit: 1.4).tracking(-0.5).foregroundStyle(Theme.text)
            PartyText.goes(card.rangeKm, card.load, model.fuel.units).homeFont(14.5).foregroundStyle(HomeStyle.muted).contentTransition(.numericText())
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        VStack(alignment: .leading, spacing: 8) {
            HomeCaption(Text("How you go this time")).padding(.leading, 2)
            PartyLoadChips(load: plan.load) { plan.setLoad(passenger: $0.passenger, luggage: $0.luggage) }
        }
        .padding(.top, 4)
        if let url = URL(string: card.link) {
            ShareLink(item: url, subject: Text("My bike's card"), message: Text("My bike for the group ride: \(card.name)"),
                      preview: SharePreview(card.name.isEmpty ? String(localized: "My bike's card") : card.name)) {
                Label("Send it as a link", systemImage: "square.and.arrow.up")
                    .homeFont(15, .bold, limit: 1.4)
                    .foregroundStyle(Theme.text)
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .homeTile(18)
            }
            .buttonStyle(HomePressStyle())
        }
        Text("The card says which bike it is, how far it goes and what it carries. No name, no phone and no location.")
            .homeFont(13.5).foregroundStyle(HomeStyle.muted).fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 2)
    }

    private var missing: some View {
        HomeRow(tone: .amber, symbol: "fuelpump.fill", title: Text("Say first which bike you have"), detail: Text("Its card needs the range of a full tank")) {
            HomeRowButton(title: Text("Set it up")) {
                router?.afterSheet = { [model, router] in PartySetUp.open(model, router) }
                close()
            }
        }
        .padding(.top, 6)
    }
}
