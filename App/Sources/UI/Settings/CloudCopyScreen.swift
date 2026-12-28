// SPDX-License-Identifier: AGPL-3.0-or-later
// «Copia en iCloud» (docs/spec/rutas.md §13, design «CopiaNube»): a switch that comes turned off, what goes in the copy
// with its figures, what never leaves the phone, and on a new iPhone the copy of the old one to bring.

import SwiftUI
import OpenCfMotoCore
import OpenCfMotoAppModel

struct CloudCopyScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.mainRouter) private var router
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var asksToTurnOff = false
    @State private var toDelete: CloudCopyModel.Found?

    private var copy: CloudCopyModel { model.cloudCopy }

    var body: some View {
        VStack(spacing: 0) {
            PlanHeader(title: Text("iCloud copy"), subtitle: Text("Settings"), back: { dismiss() }) { EmptyView() }
                .padding(.horizontal, HomeStyle.side)
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    top
                    if copy.isAvailable { page } else { notHere }
                }
                .padding(.horizontal, HomeStyle.side)
                .padding(.bottom, 24)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollIndicators(.hidden)
        }
        .frame(maxWidth: 600)
        .frame(maxWidth: .infinity)
        .background(Color.black.ignoresSafeArea())
        .overlay(alignment: .top) { HomeThread(mode: .off) }
        .toolbar(.hidden, for: .navigationBar)
        .tint(Theme.brand)
        .planSwipeBack()
        .onAppear { copy.refresh() }
        .animation(reduceMotion ? nil : .snappy(duration: 0.3), value: copy.isOn)
        .animation(reduceMotion ? nil : .snappy(duration: 0.3), value: copy.found)
        .animation(reduceMotion ? nil : .snappy(duration: 0.3), value: copy.waitingBikes)
        .sensoryFeedback(.selection, trigger: copy.isOn)
        .sensoryFeedback(.success, trigger: copy.brought) { _, new in new != nil }
        .confirmationDialog(Text("Turn off the copy?"), isPresented: $asksToTurnOff, titleVisibility: .visible) {
            Button(role: .destructive) { copy.turnOff(deletingCopy: true) } label: { Text("Turn off and delete the copy") }
            Button { copy.turnOff(deletingCopy: false) } label: { Text("Turn off and keep the copy") }
            Button(role: .cancel) {} label: { Text("Cancel") }
        } message: {
            Text("What is on this phone stays as it is.")
        }
        .confirmationDialog(Text("Delete this copy from iCloud?"), isPresented: Binding(get: { toDelete != nil }, set: { if !$0 { toDelete = nil } }),
                            titleVisibility: .visible, presenting: toDelete) { found in
            Button(role: .destructive) { copy.delete(found.id) } label: { Text("Delete the copy") }
            Button(role: .cancel) {} label: { Text("Cancel") }
        } message: { _ in
            Text("If another iPhone of yours still keeps it, it will write it again.")
        }
    }

    // MARK: Top

    private var top: some View {
        VStack(spacing: 0) {
            Image(systemName: copy.isAvailable ? "icloud.fill" : "icloud.slash.fill")
                .font(.system(size: 38, weight: .semibold))
                .foregroundStyle(copy.isAvailable ? HomeStyle.mint : HomeStyle.muted)
                .frame(width: 92, height: 92)
                .background((copy.isAvailable ? HomeStyle.mint : HomeStyle.muted).opacity(0.15), in: RoundedRectangle(cornerRadius: 28, style: .continuous))
                .accessibilityHidden(true)
            Text("Your routes, safe")
                .homeFont(27, .heavy)
                .foregroundStyle(Theme.text)
                .padding(.top, 14)
                .accessibilityAddTraits(.isHeader)
            Text("In your own iCloud. No new account, and not even we can see it.")
                .homeFont(15, .medium)
                .foregroundStyle(HomeStyle.muted)
                .padding(.top, 6)
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: 330)
        .frame(maxWidth: .infinity)
        .padding(.top, 20)
        .padding(.bottom, 12)
    }

    /// This installation cannot.
    private var notHere: some View {
        Group {
            if model.flavor == .free {
                Text("This app was installed without TestFlight, and Apple only gives iCloud to the ones that come from there. Your routes stay on this phone; you can share each one with its code or its file.")
            } else {
                Text("This version does not carry Apple's permission for iCloud yet. Your routes stay on this phone.")
            }
        }
        .homeFont(15)
        .foregroundStyle(HomeStyle.soft)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .homeTile(22)
    }

    // MARK: Page

    @ViewBuilder private var page: some View {
        keepSwitch
        if let b = copy.brought { brought(b) }
        if !copy.found.isEmpty {
            HomeCaption(Text("In your iCloud")).padding(.leading, 2).padding(.top, 12)
            VStack(spacing: 0) {
                ForEach(copy.found) { f in
                    if f.id != copy.found.first?.id { divider }
                    CloudFoundRow(found: f, bring: { copy.bring(f.id) }, delete: { toDelete = f })
                }
            }
            .homeTile(22)
        }
        ForEach(copy.waitingBikes, id: \.self) { waiting($0) }

        HomeCaption(Text("What is kept")).padding(.leading, 2).padding(.top, 12)
        VStack(spacing: 0) {
            row("point.topleft.down.to.point.bottomright.curvepath", Text("My routes"), count: copy.counts.routes)
            divider
            row("star.fill", Text("Home and saved places"), count: copy.counts.places)
            divider
            row(nil, Text("Bikes and fuel use"), count: copy.counts.bikes)
            divider
            row("fuelpump.fill", Text("Refuels"), count: copy.counts.refuels)
        }
        .homeTile(22)

        HomeCaption(Text("Never leaves this phone")).padding(.leading, 2).padding(.top, 12)
        VStack(spacing: 0) {
            row("lock.fill", Text("Your bike's keys"), tint: HomeStyle.soft)
            divider
            row("parkingsign", Text("Where you left your bike"), tint: HomeStyle.soft)
            divider
            row("clock", Text("Recorded rides"), detail: Text("Exported on their own"), tint: HomeStyle.soft)
        }
        .homeTile(22)

        Text("It comes turned off. If you change iPhones, turn it on there and bring your routes. When you turn it off you can delete the copy.")
            .homeFont(14)
            .foregroundStyle(HomeStyle.muted)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 2)
            .padding(.top, 8)
    }

    private var divider: some View { HomeStyle.line.frame(height: 1).padding(.horizontal, 14) }

    private var keepSwitch: some View {
        Toggle(isOn: Binding(get: { copy.isOn }, set: { on in
            // Off is answered first: the copy may go or stay.
            if on { copy.turnOn() } else { asksToTurnOff = true }
        })) {
            HStack(spacing: 12) {
                Image(systemName: "icloud.fill")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(copy.isOn ? Theme.brand : HomeStyle.soft)
                    .frame(width: 38, height: 38)
                    .background((copy.isOn ? Theme.brand : HomeStyle.soft).opacity(0.17), in: Circle())
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Keep a copy").homeFont(16, .bold).foregroundStyle(Theme.text)
                    state.homeFont(13.5).foregroundStyle(copy.isOn && copy.problem != nil ? HomeStyle.coral : HomeStyle.muted)
                }
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .frame(minHeight: 70)
        .homeTile(22)
    }

    private var state: Text {
        guard copy.isOn else { return Text("Nothing leaves your phone") }
        if copy.problem == .full { return Text("It does not fit in your iCloud. Delete an old copy.") }
        guard let last = copy.lastSaved else { return Text("As soon as there is something to keep") }
        return Text("Last: \(CloudText.when(last))")
    }

    private func brought(_ b: CloudCopyModel.Brought) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: "checkmark.circle.fill").foregroundStyle(HomeStyle.mint).accessibilityHidden(true)
            Text("Now on this phone: \(CloudText.list(routes: b.routes, places: b.places, bikes: b.bikes))")
                .foregroundStyle(HomeStyle.soft)
                .fixedSize(horizontal: false, vertical: true)
        }
        .homeFont(14.5, .medium)
        .padding(.horizontal, 4)
        .padding(.vertical, 6)
        .transition(.opacity)
    }

    private func waiting(_ name: String) -> some View {
        HomeRow(tone: .amber, symbol: "qrcode.viewfinder",
                title: name.isEmpty ? Text("Scan the code of your bike") : Text("Scan the code of your \(name)"),
                detail: Text("Its fuel use and its refuels are waiting for it")) {
            HomeRowButton(title: Text("Scan")) { router?.scan(then: .none) }
        }
    }

    /// - Parameter symbol: nil: the app's own motorcycle.
    private func row(_ symbol: String?, _ title: Text, count: Int? = nil, detail: Text? = nil, tint: Color = HomeStyle.mint) -> some View {
        HStack(spacing: 12) {
            Group {
                if let symbol {
                    Image(systemName: symbol).font(.system(size: 16, weight: .bold))
                } else {
                    MainRideGlyph().frame(width: 24, height: 22)
                }
            }
            .foregroundStyle(tint)
            .frame(width: 24)
            .accessibilityHidden(true)
            title.homeFont(16, .bold).foregroundStyle(Theme.text)
            Spacer(minLength: 8)
            if let count { Text(verbatim: "\(count)").homeFont(14, .medium).monospacedDigit().foregroundStyle(HomeStyle.muted) }
            if let detail { detail.homeFont(13.5).foregroundStyle(HomeStyle.muted).multilineTextAlignment(.trailing) }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .frame(minHeight: 46)
        .accessibilityElement(children: .combine)
    }
}

/// A copy that was already in the rider's iCloud: from when it is, what it has, and the button that brings it.
private struct CloudFoundRow: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let found: CloudCopyModel.Found
    let bring: () -> Void
    let delete: () -> Void

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10)) : AnyLayout(HStackLayout(spacing: 12))
        layout {
            VStack(alignment: .leading, spacing: 2) {
                (found.isNewer ? Text("Copy of a newer version") : Text(verbatim: CloudText.when(found.savedAt, opening: true)))
                    .homeFont(16, .bold).foregroundStyle(Theme.text)
                detail.homeFont(13.5).foregroundStyle(HomeStyle.muted)
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 4) {
                if found.isNews {
                    Button(action: bring) {
                        Text("Restore")
                            .homeFont(15, .bold, limit: 1.4)
                            .foregroundStyle(Theme.brand)
                            .padding(.horizontal, 14)
                            .frame(minHeight: 44)
                            .homeTile(16, fill: HomeStyle.tileHigh)
                    }
                    .buttonStyle(HomePressStyle())
                }
                Menu {
                    Button(role: .destructive, action: delete) { Label("Delete the copy", systemImage: "trash") }
                } label: {
                    Image(systemName: "ellipsis").font(.system(size: 16, weight: .bold)).foregroundStyle(HomeStyle.soft)
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .accessibilityLabel(Text("More"))
            }
        }
        .padding(.leading, 16)
        .padding(.trailing, 6)
        .padding(.vertical, 10)
        .frame(minHeight: 66)
    }

    private var detail: Text {
        if found.isNewer { return Text("Update the app to bring it.") }
        guard found.isNews else { return Text("This phone already has all of it") }
        let c = found.counts
        return Text(verbatim: CloudText.list(routes: c.routes, places: c.places, bikes: c.bikes, refuels: c.refuels))
    }
}

enum CloudText {
    /// «hoy, 6:12»; `opening` a line: «Hoy, 6:12».
    static func when(_ date: Date, opening: Bool = false) -> String {
        let f = DateFormatter()
        f.formattingContext = opening ? .beginningOfSentence : .middleOfSentence
        f.dateStyle = .medium
        f.timeStyle = .short
        f.doesRelativeDateFormatting = true
        return f.string(from: date)
    }

    /// «3 rutas · 12 lugares · 31 cargas».
    static func list(routes: Int = 0, places: Int = 0, bikes: Int = 0, refuels: Int = 0) -> String {
        var parts: [String] = []
        if routes > 0 { parts.append(routes == 1 ? String(localized: "1 route") : String(localized: "\(routes) routes")) }
        if places > 0 { parts.append(places == 1 ? String(localized: "1 place") : String(localized: "\(places) places")) }
        if bikes > 0 { parts.append(bikes == 1 ? String(localized: "1 bike") : String(localized: "\(bikes) bikes")) }
        if refuels > 0 { parts.append(refuels == 1 ? String(localized: "1 refuel") : String(localized: "\(refuels) refuels")) }
        return parts.isEmpty ? String(localized: "nothing was missing") : parts.joined(separator: " \u{00B7} ")
    }
}
