// SPDX-License-Identifier: AGPL-3.0-or-later
// «¿Qué moto es?» (design «GarajeCatalogo»): the whole catalogue on one page, by brand, with what a full tank gives.
// The pairing QR identifies the dash FAMILY, not the model, so the rider picks the model ONCE per Garage bike: the
// models that dash fits come first (BikeCandidates: QR modelId, learned canvas, CLIENT_INFO), and one is chosen
// beforehand only when it is the only one left: a silently wrong tank is worse than one tap. Also «Copiar de {bike}»
// (a replaced dash is a new Garage bike) and «No está la mía». The amber button pushes the editable summary
// (FuelProfileEditor); nothing is saved on this page. «Luego» only when opened from the Home prompt. While the bike
// moves everything is off (the rider never types while riding).

import SwiftUI
import OpenCfMotoCore
import OpenCfMotoAppModel

/// What the picker pushes.
enum FuelPickerRoute: Hashable {
    case catalog(String)
    case copy(String)
    case manual
}

struct FuelPickerSheet: View {
    let bikeId: String
    let fromPrompt: Bool

    @Environment(AppModel.self) private var model
    @State private var path: [FuelPickerRoute] = []
    @State private var query = ""
    /// The brand chip; nil = all.
    @State private var brand: FuelBrand?
    @State private var chosen: String?
    @State private var showsAll = false
    @FocusState private var isSearching: Bool

    var body: some View {
        let fuel = model.fuel
        let canLog = fuel.canLogNow
        NavigationStack(path: $path) {
            VStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 12) {
                    header
                    field.disabled(!canLog)
                }
                .padding(.horizontal, HomeStyle.side)
                .padding(.top, 14)
                chips.disabled(!canLog)
                list(canLog: canLog)
            }
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
            .background(Color.black.ignoresSafeArea())
            .safeAreaInset(edge: .bottom, spacing: 0) { dock(canLog: canLog) }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: FuelPickerRoute.self) { destination($0) }
        }
        .tint(Theme.brand)
        .presentationBackground(.black)
        .onAppear {
            if chosen == nil { chosen = fuel.state(for: bikeId).profile?.catalogId ?? fuel.candidates(for: bikeId).preselectedId }
        }
        .onChange(of: canLog) { _, can in
            if !can { isSearching = false }
        }
    }

    // MARK: On top

    private var header: some View {
        HStack(spacing: 12) {
            HomeHeaderButton {
                if fromPrompt { model.fuel.deferSetup(for: bikeId) }
                model.fuel.dismissSheet()
            } content: {
                if fromPrompt { Text("Later") } else { Image(systemName: "xmark").accessibilityLabel(Text("Cancel")) }
            }
            .fixedSize(horizontal: true, vertical: false)
            VStack(alignment: .leading, spacing: 1) {
                Text("Which bike is it?").homeFont(20, .heavy, limit: 1.3).tracking(-0.3).foregroundStyle(Theme.text)
                    .accessibilityAddTraits(.isHeader)
                Text("\(FuelCatalog.all.count) models from \(FuelCatalog.brands.count) brands").homeFont(13.5, limit: 1.3).foregroundStyle(HomeStyle.muted)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            Spacer(minLength: 0)
        }
    }

    private var field: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").font(.system(size: 18, weight: .bold)).foregroundStyle(HomeStyle.muted).accessibilityHidden(true)
            TextField(text: $query, prompt: Text("Brand or model").foregroundStyle(HomeStyle.dim)) { Text("Search model") }
                .homeFont(16.5, limit: 1.4)
                .foregroundStyle(Theme.text)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .submitLabel(.search)
                .focused($isSearching)
            if !query.isEmpty {
                Button { query = "" } label: {
                    Image(systemName: "xmark.circle.fill").font(.system(size: 18)).foregroundStyle(HomeStyle.dim).frame(width: 44, height: 44)
                }
                .buttonStyle(HomePressStyle())
                .accessibilityLabel(Text("Clear"))
                .padding(.trailing, -12)
            }
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 52)
        .homeTile(18, fill: HomeStyle.field, line: isSearching ? Theme.brand.opacity(0.7) : HomeStyle.line, lineWidth: isSearching ? 1.5 : 1)
    }

    private var chips: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                chip(Text("All of them"), nil)
                ForEach(brands, id: \.self) { b in chip(Text(verbatim: b.displayName), b) }
            }
            .padding(.horizontal, HomeStyle.side)
        }
        .scrollIndicators(.hidden)
        .padding(.vertical, 12)
    }

    /// The dash's own brand first.
    private var brands: [FuelBrand] {
        guard let own = model.fuel.candidates(for: bikeId).brand else { return FuelCatalog.brands }
        return [own] + FuelCatalog.brands.filter { $0 != own }
    }

    private func chip(_ title: Text, _ b: FuelBrand?) -> some View {
        let isOn = brand == b
        return Button { brand = b } label: {
            title
                .homeFont(14.5, .bold, limit: 1.35)
                .foregroundStyle(isOn ? Theme.brand : HomeStyle.soft)
                .lineLimit(1)
                .padding(.horizontal, 15)
                .frame(minHeight: 44)
                .homeTile(15, fill: isOn ? Color(hex: 0x17130A) : HomeStyle.tile, line: isOn ? Theme.brand : HomeStyle.line, lineWidth: isOn ? 1.5 : 1)
        }
        .buttonStyle(HomePressStyle())
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    // MARK: The models

    private func list(canLog: Bool) -> some View {
        let fuel = model.fuel
        let words = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let found = words.isEmpty ? FuelCatalog.all.filter { brand == nil || $0.brand == brand } : fuel.search(words, brand: brand)
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 10) {
                if !canLog { FuelMovingLine("Stop to choose your bike") }
                if words.isEmpty, brand == nil {
                    fits(canLog: canLog)
                    copies(canLog: canLog)
                }
                if found.isEmpty {
                    Text("No models match. Try only the number, like 450.")
                        .homeFont(15.5)
                        .foregroundStyle(HomeStyle.muted)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.vertical, 14)
                }
                ForEach(sections(found), id: \.brand) { section in
                    card(Text(verbatim: section.brand.displayName), section.entries, canLog: canLog)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("Published figures, or an estimate where it says so: nobody measured them on your bike. Yours is corrected with your refuels.")
                        .homeFont(13.5)
                        .foregroundStyle(HomeStyle.muted)
                        .fixedSize(horizontal: false, vertical: true)
                    Button { path.append(.manual) } label: {
                        Text("Mine is not here. I will type it")
                            .homeFont(15.5, .bold)
                            .foregroundStyle(Theme.brand)
                            .multilineTextAlignment(.leading)
                            .frame(minHeight: 48)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(HomePressStyle())
                    .disabled(!canLog)
                }
                .padding(.horizontal, 2)
                .padding(.top, 6)
            }
            .padding(.horizontal, HomeStyle.side)
            .padding(.bottom, 16)
        }
        .scrollDismissesKeyboard(.immediately)
    }

    private func sections(_ entries: [FuelCatalogEntry]) -> [(brand: FuelBrand, entries: [FuelCatalogEntry])] {
        let all = FuelCatalog.sections(entries)
        guard let own = model.fuel.candidates(for: bikeId).brand else { return all }
        return all.filter { $0.brand == own } + all.filter { $0.brand != own }
    }

    /// What the dash says it can be.
    @ViewBuilder
    private func fits(canLog: Bool) -> some View {
        let entries = model.fuel.catalogEntries(model.fuel.candidates(for: bikeId).ids)
        if !entries.isEmpty {
            let limit = BikeCandidates.visibleBeforeMore
            let visible = showsAll || entries.count <= limit + 1 ? entries : Array(entries.prefix(limit))
            card(Text("Fits your dash"), visible, canLog: canLog)
            if visible.count < entries.count {
                Button { withAnimation(.snappy(duration: 0.3)) { showsAll = true } } label: {
                    Label("Show more", systemImage: "chevron.down").homeFont(14.5, .bold).foregroundStyle(Theme.brand).frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(HomePressStyle())
            }
            (entries.count == 1 ? Text("Your bike's dash matches this model. Check it and save.")
                : Text("Your bike's dash fits these models. Pick yours: the tank changes between models."))
                .homeFont(13.5)
                .foregroundStyle(HomeStyle.muted)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 2)
                .padding(.bottom, 8)
        }
    }

    @ViewBuilder
    private func copies(canLog: Bool) -> some View {
        ForEach(model.fuel.copySources(excluding: bikeId)) { source in
            FuelCopyRow(source: source) { path.append(.copy(source.bikeId)) }.disabled(!canLog)
        }
    }

    private func card(_ title: Text, _ entries: [FuelCatalogEntry], canLog: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HomeCaption(title).padding(.horizontal, 2).padding(.top, 8)
            VStack(spacing: 0) {
                ForEach(entries) { entry in
                    if entry.id != entries.first?.id { HomeStyle.line.frame(height: 1).padding(.horizontal, 14) }
                    FuelCatalogRow(entry: entry, isOn: entry.id == chosen) {
                        isSearching = false
                        chosen = entry.id
                    }
                }
            }
            .homeTile(22)
        }
        .disabled(!canLog)
    }

    // MARK: At the thumb

    @ViewBuilder
    private func dock(canLog: Bool) -> some View {
        if !isSearching {
            let entry = chosen.flatMap(FuelCatalog.entry(id:))
            HomePrimaryButton(symbol: "checkmark", title: entry.map { Text("Mine is the \($0.model)") } ?? Text("Choose yours"), height: 66, symbolSize: 20) {
                if let entry { path.append(.catalog(entry.id)) }
            }
            .disabled(entry == nil || !canLog)
            .background(.black, in: RoundedRectangle(cornerRadius: 28, style: .continuous)) // turned off, it lets nothing through
            .padding(.horizontal, HomeStyle.side)
            .padding(.top, 10)
            .padding(.bottom, 6)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
            .background {
                LinearGradient(colors: [.black.opacity(0), .black], startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.3)).ignoresSafeArea()
            }
        }
    }

    @ViewBuilder
    private func destination(_ route: FuelPickerRoute) -> some View {
        let fuel = model.fuel
        switch route {
        case let .catalog(id):
            if let entry = FuelCatalog.entry(id: id) {
                FuelProfileEditor(bikeId: bikeId, draft: fuel.draft(from: entry), volumeUnit: fuel.volumeUnit, units: fuel.units)
            }
        case let .copy(source):
            if let draft = fuel.draftCopy(from: source) {
                FuelProfileEditor(bikeId: bikeId, draft: draft, volumeUnit: fuel.volumeUnit, units: fuel.units)
            }
        case .manual:
            FuelProfileEditor(bikeId: bikeId, draft: fuel.draftManual(), volumeUnit: fuel.volumeUnit, units: fuel.units)
        }
    }
}

// MARK: - Rows

/// One model: its years and tank, what a full tank gives riding alone, and a tick on the chosen one.
private struct FuelCatalogRow: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    let entry: FuelCatalogEntry
    let isOn: Bool
    let choose: () -> Void

    var body: some View {
        let fuel = model.fuel
        let range = FuelUIText.distance(entry.fullRangeKm, fuel.units)
        Button(action: choose) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: entry.model).homeFont(16, .bold).foregroundStyle(isOn ? Theme.brand : Theme.text)
                    detail(FuelUIText.volume(entry.tankL, fuel.volumeUnit)).homeFont(13.5).foregroundStyle(HomeStyle.muted)
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                Text(verbatim: "~" + range)
                    .homeFont(15, .bold, limit: 1.4)
                    .monospacedDigit()
                    .foregroundStyle(isOn ? Theme.brand : HomeStyle.soft)
                    .lineLimit(1)
                    .accessibilityLabel(Text("About \(range)"))
                if isOn {
                    Image(systemName: "checkmark").font(.system(size: 16, weight: .heavy)).foregroundStyle(Theme.brand).accessibilityHidden(true)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .frame(minHeight: 58)
            .contentShape(Rectangle())
        }
        .buttonStyle(HomePressStyle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    /// «2024 en adelante · 17,5 L», and that its consumption is only an estimate.
    private func detail(_ tank: String) -> Text {
        let years: Text
        switch (entry.fromYear, entry.toYear) {
        case let (from?, to?): years = Text("\(String(from)) to \(String(to))")
        case let (from?, nil): years = Text("\(String(from)) onwards")
        default: years = Text(verbatim: entry.marketNote.components(separatedBy: " (").first ?? "")
        }
        let line = years + Text(verbatim: " \u{00B7} " + tank)
        return entry.consumptionKind == .estimate ? line + Text(verbatim: " \u{00B7} ") + Text("estimated range") : line
    }
}

/// «Copiar de {bike}»: another bike of the garage with its tank and km/L.
private struct FuelCopyRow: View {
    @Environment(AppModel.self) private var model
    let source: FuelCopySource
    let copy: () -> Void

    var body: some View {
        let fuel = model.fuel
        let profile = source.profile
        let tank = FuelUIText.volume(profile.tankL, fuel.volumeUnit)
        let economy = FuelUIText.economy(profile.seedKmPerL, fuel.units)
        Button(action: copy) {
            HStack(spacing: 12) {
                PlanDisc(symbol: "doc.on.doc")
                VStack(alignment: .leading, spacing: 2) {
                    Text("Copy from \(source.bikeName)").homeFont(16, .bold).foregroundStyle(Theme.text)
                    Text("Tank \(tank) · ~\(economy)").homeFont(13.5).monospacedDigit().foregroundStyle(HomeStyle.muted)
                        .accessibilityLabel(Text("Tank \(tank), about \(economy)"))
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.right").font(.system(size: 14, weight: .bold)).foregroundStyle(HomeStyle.soft).accessibilityHidden(true)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .frame(minHeight: 60)
            .homeTile(20)
        }
        .buttonStyle(HomePressStyle())
        .accessibilityElement(children: .combine)
    }
}
