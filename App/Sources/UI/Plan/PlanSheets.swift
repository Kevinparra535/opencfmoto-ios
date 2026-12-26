// SPDX-License-Identifier: AGPL-3.0-or-later
// The sheets of «Mis rutas» (MainRouter.homeSheet, presented by RootView): how a new plan begins, how it goes, and
// its day and hour. The search for a place is Home's own (HomeSearchSheet), which hands the place over.

import SwiftUI
import OpenCfMotoCore
import OpenCfMotoAppModel

// MARK: - «¿Cómo empezamos?»

struct PlanNewSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.mainRouter) private var router
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var picksFile = false

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HomeSheetTitle(Text("How do we start?")).padding(.bottom, 8)
            way("magnifyingglass", Theme.brand, Text("Choose a place"), Text("Search or use your favorites")) {
                begin(nil) { router?.show(.planPlace, of: $0) }
            }
            way("hand.tap.fill", HomeStyle.soft, Text("Touch the map"), Text("Mark where you want to pass")) {
                begin(nil) { router?.open(.planTouch($0)) }
            }
            way("square.and.arrow.down", HomeStyle.soft, Text("Bring a route"), Text("A GPX file from another app")) { picksFile = true }
            if let error = model.plans.importError {
                Label { Text(verbatim: error) } icon: { Image(systemName: "exclamationmark.triangle.fill") }
                    .homeFont(14, .semibold)
                    .foregroundStyle(HomeStyle.coral)
                    .padding(.horizontal, 4)
            }
            HomeCaption(Text("Or start from an idea")).padding(.top, 14).padding(.horizontal, 2)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8, alignment: .top), count: typeSize.isAccessibilitySize ? 1 : 2), spacing: 8) {
                idea(.sunday, "sun.max.fill", Text("Sunday ride"), Text("One day, there and back, no motorways"))
                idea(.weekend, "bed.double.fill", Text("Weekend"), Text("Leaves on Saturday and comes back, no motorways"))
                idea(.longTrip, "point.topleft.down.to.point.bottomright.curvepath", Text("Long trip"), Text("One way, by the quickest road"))
                idea(.expedition, "safari.fill", Text("Expedition"), Text("No motorways, an hour at each place"))
            }
            Text("An idea only leaves the preferences ready. You choose the places, and everything can change.")
                .homeFont(13.5)
                .foregroundStyle(HomeStyle.muted)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 2)
                .padding(.top, 6)
        }
        .planFile(isPresented: $picksFile) { plan in
            router?.homeSheet = nil
            router?.open(.planEditor(plan.id))
        }
        .onDisappear { model.plans.dismissImportError() }
    }

    /// The planner opens under the sheet; `then` is what comes over it.
    private func begin(_ idea: PlanIdea?, then: @escaping (UUID) -> Void) {
        let plan = model.plans.new(idea)
        router?.open(.planEditor(plan.id))
        router?.afterSheet = { then(plan.id) }
        router?.homeSheet = nil
    }

    private func way(_ symbol: String, _ tint: Color, _ title: Text, _ detail: Text, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 13) {
                Image(systemName: symbol)
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(tint)
                    .frame(width: 40, height: 40)
                    .background(tint.opacity(0.16), in: Circle())
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    title.homeFont(16.5, .bold).foregroundStyle(Theme.text)
                    detail.homeFont(13.5).foregroundStyle(HomeStyle.muted)
                }
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.system(size: 14, weight: .bold)).foregroundStyle(HomeStyle.soft).accessibilityHidden(true)
            }
            .multilineTextAlignment(.leading)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .frame(minHeight: 68)
            .homeTile(20)
        }
        .buttonStyle(HomePressStyle())
        .accessibilityElement(children: .combine)
    }

    private func idea(_ idea: PlanIdea, _ symbol: String, _ title: Text, _ detail: Text) -> some View {
        Button {
            begin(idea) { router?.show(.planPlace, of: $0) }
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 9) {
                    Image(systemName: symbol).font(.system(size: 16, weight: .bold)).foregroundStyle(Theme.brand).accessibilityHidden(true)
                    title.homeFont(16, .bold).foregroundStyle(Theme.text).lineLimit(1).minimumScaleFactor(0.7)
                }
                detail.homeFont(13).foregroundStyle(HomeStyle.muted).fixedSize(horizontal: false, vertical: true)
            }
            .multilineTextAlignment(.leading)
            .padding(14)
            .frame(maxWidth: .infinity, minHeight: 92, alignment: .topLeading)
            .homeTile(20)
        }
        .buttonStyle(HomePressStyle())
        .accessibilityElement(children: .combine)
    }
}

// MARK: - «Cómo ir»

/// What the road keeps off. The figures follow while the sheet is open.
struct PlanRoadSheet: View {
    @Environment(AppModel.self) private var model
    let plan: PlanModel
    let done: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HomeSheetTitle(Text("How to go")).padding(.bottom, 4)
            PlanFigures {
                let time = plan.timeline.map { HomeText.time($0.ridingSec) }
                HomeMetric(label: Text("Riding"), value: time?.value ?? "—", unit: time?.unit ?? "", size: 38) { EmptyView() }
                    .frame(maxWidth: .infinity, alignment: .leading)
                PlanRoadFigure(plan: plan, showsTime: false)
            }
            HomeCaption(Text("Avoid")).padding(.top, 8)
            option("road.lanes", Text("Motorways"), Text("Smaller roads, usually with more curves"), on: plan.plan.avoidHighways) {
                plan.setAvoids(highways: !plan.plan.avoidHighways)
            }
            option("banknote", Text("Tolls"), Text("It may take longer"), on: plan.plan.avoidTolls) {
                plan.setAvoids(tolls: !plan.plan.avoidTolls)
            }
            Group {
                if plan.isMeasuring {
                    Label { Text("Measuring the road…") } icon: { ProgressView().controlSize(.small).tint(HomeStyle.muted) }
                } else if plan.avoidsIgnored {
                    Text("There is no other way: part of it is on a motorway or toll road")
                } else {
                    Text("If there is no other way, the route says so.")
                }
            }
            .homeFont(13.5)
            .foregroundStyle(HomeStyle.muted)
            .fixedSize(horizontal: false, vertical: true)
            HomeSheetDone(action: done).padding(.top, 6)
        }
    }

    private func option(_ symbol: String, _ title: Text, _ detail: Text, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 13) {
                Image(systemName: symbol).font(.system(size: 18, weight: .bold)).foregroundStyle(on ? Theme.brand : HomeStyle.soft).frame(width: 28).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    title.homeFont(16.5, .bold).foregroundStyle(Theme.text)
                    detail.homeFont(13.5).foregroundStyle(HomeStyle.muted)
                }
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(on ? Theme.brand : HomeStyle.dim).accessibilityHidden(true)
            }
            .multilineTextAlignment(.leading)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .frame(minHeight: 70)
            .homeTile(20, fill: on ? Color(hex: 0x17130A) : HomeStyle.tile, line: on ? Theme.brand : HomeStyle.line, lineWidth: on ? 1.5 : 1)
        }
        .buttonStyle(HomePressStyle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(on ? [.isToggle, .isSelected] : .isToggle)
    }
}

// MARK: - The day and the hour

struct PlanDateSheet: View {
    let plan: PlanModel
    let done: () -> Void
    @State private var date = Date()

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HomeSheetTitle(Text("When do you leave?"))
            DatePicker(selection: $date, in: Date()..., displayedComponents: [.date, .hourAndMinute]) { Text("When do you leave?") }
                .datePickerStyle(.graphical)
                .labelsHidden()
                .tint(Theme.brand)
            HomeSheetDone {
                plan.setDeparture((date.timeIntervalSince1970 / 60).rounded(.down) * 60)
                done()
            }
        }
        .onAppear {
            let next = PlanIdea.next(weekday: 1, hour: 7, after: Date(), calendar: .current)
            date = Date(timeIntervalSince1970: plan.hasDepartureAhead ? plan.departAt : next ?? plan.departAt)
        }
    }
}

// MARK: - A file

extension View {
    /// The system's file picker for a GPX; it comes in as a draft to change.
    func planFile(isPresented: Binding<Bool>, brought: @escaping @MainActor (PlanModel) -> Void) -> some View {
        modifier(PlanFilePicker(isPresented: isPresented, brought: brought))
    }
}

private struct PlanFilePicker: ViewModifier {
    @Environment(AppModel.self) private var model
    @Binding var isPresented: Bool
    let brought: @MainActor (PlanModel) -> Void

    func body(content: Content) -> some View {
        content.fileImporter(isPresented: $isPresented, allowedContentTypes: FeatureFileTypes.gpxImport, allowsMultipleSelection: false) { result in
            switch result {
            case let .success(urls):
                guard let url = urls.first else { return }
                Task { @MainActor in
                    guard let data = try? await FeatureFileReader.read(url, maxBytes: 64 * 1024 * 1024) else {
                        model.plans.bringFailed()
                        return
                    }
                    if let plan = model.plans.bring(data, fileName: url.lastPathComponent) { brought(plan) }
                }
            case let .failure(error):
                if (error as? CocoaError)?.code != .userCancelled { model.plans.bringFailed() }
            }
        }
    }
}
