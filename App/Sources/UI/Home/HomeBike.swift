// SPDX-License-Identifier: AGPL-3.0-or-later
// The bike on Home («La moto arriba, tú abajo»): the header with its name and how it is, the live picture of its
// dash, and — on the way there — the thread that climbs from the button to the empty frame: Wi-Fi, dash, map.

import SwiftUI
import OpenCfMotoCore
import OpenCfMotoAppModel

// MARK: - Header

struct HomeHeader: View {
    @Environment(AppModel.self) private var model
    @Environment(\.mainRouter) private var router
    let moment: HomeMoment

    var body: some View {
        HStack(spacing: 8) {
            bikeMenu
            Spacer(minLength: 0)
            if AppPlatform.shared.isDemoMode, moment != .riding {
                Text(verbatim: "DEMO")
                    .homeFont(10.5, .heavy, limit: 1.1)
                    .fixedSize()
                    .foregroundStyle(.black)
                    .lineLimit(1)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(Theme.busy, in: Capsule())
                    .accessibilityLabel(Text("Demo mode"))
                    .accessibilityHint(Text("Running on simulated services: no bike, no real GPS"))
            }
            action
                .fixedSize(horizontal: true, vertical: false)
        }
        .frame(minHeight: 48)
    }

    /// The bike: its name opens the garage in a menu.
    private var bikeMenu: some View {
        let garage = model.garage
        let status = HomeText.status(model, moment: moment)
        return Menu {
            if garage.bikes.count > 1 {
                Picker(selection: Binding(get: { garage.selected?.id ?? "" }, set: { garage.select($0) })) {
                    ForEach(garage.bikes, id: \.id) { bike in
                        Text(verbatim: bike.name).tag(bike.id)
                    }
                } label: {
                    Text("Bike")
                }
                .pickerStyle(.inline)
                // The session belongs to the bike it started with.
                .disabled(model.connection.isSessionActive)
            }
            Button {
                router?.scan(then: .connect)
            } label: {
                Label("Add a bike", systemImage: "qrcode.viewfinder")
            }
            .disabled(model.connection.phase.isBusy)
            Button {
                router?.switchTab(to: .garage)
            } label: {
                Label("Garage", systemImage: "wrench.and.screwdriver")
            }
            Button {
                router?.homeSheet = .help
            } label: {
                Label("It does not connect", systemImage: "questionmark.circle")
            }
            // Always within reach, also on the pages whose header button is about the trip.
            if model.connection.isSessionActive {
                Button(role: .destructive) {
                    model.connection.stop()
                } label: {
                    Label("Stop", systemImage: "stop.fill")
                }
            }
        } label: {
            HStack(spacing: 10) {
                MainBrandMark(height: 30)
                    .foregroundStyle(Theme.brand)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(verbatim: garage.selected?.name ?? "RoadTrip")
                            .homeFont(17, .bold, limit: 1.2)
                            .foregroundStyle(Theme.text)
                        Image(systemName: "chevron.down")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(HomeStyle.muted)
                    }
                    HStack(spacing: 6) {
                        Circle()
                            .fill(status.tint)
                            .frame(width: 7, height: 7)
                        status.words
                            .homeFont(13, limit: 1.2)
                            .foregroundStyle(status.tint)
                    }
                }
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .multilineTextAlignment(.leading)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint(Text("Shows your bikes"))
    }

    @ViewBuilder
    private var action: some View {
        let connection = model.connection
        // Stop follows the session, not only the phase: after a failure the session keeps trying by itself
        // (review finding CL-1), and `toggle()` ends it in that case too.
        let isRunning = connection.isSessionActive || connection.phase.showsStop
        switch moment {
        case .destination:
            HomeHeaderButton { model.navigation.cancelPreview() } content: {
                Image(systemName: "xmark").accessibilityLabel(Text("Cancel"))
            }
        case .today:
            HomeHeaderButton { model.plans.dismissToday() } content: {
                Image(systemName: "xmark").accessibilityLabel(Text("Not today"))
            }
        case .arrived:
            HomeHeaderButton { model.home.closeSummary() } content: {
                Image(systemName: "xmark").accessibilityLabel(Text("Close"))
            }
        case .paused, .guided:
            HomeHeaderButton { model.navigation.endNavigation() } content: { Text("End") }
                .accessibilityHint(Text("Ends the route"))
        case .joining:
            onBikeChip // the big button cancels
        default:
            if isRunning {
                HomeHeaderButton(tint: HomeStyle.coral, line: HomeStyle.coral.opacity(0.5)) { connection.toggle() } content: {
                    Label { Text("Stop") } icon: { Image(systemName: "stop.fill").font(.system(size: 11)) }
                }
                .accessibilityHint(Text("Stops the dash link and everything it projects"))
            } else {
                onBikeChip
            }
        }
    }

    /// «En la moto: Mapa ▾»: what the bike will show.
    private var onBikeChip: some View {
        Button {
            router?.homeSheet = .onBike
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "display")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(HomeStyle.soft)
                VStack(alignment: .leading, spacing: 1) {
                    Text("On the bike").homeFont(12.5, .bold, limit: 1.15).foregroundStyle(Theme.text)
                    Group {
                        if model.connection.mode == .mirror { Text("Mirror") } else { Text("Map") }
                    }
                    .homeFont(12, limit: 1.15)
                    .foregroundStyle(HomeStyle.soft)
                }
                .lineLimit(1)
                Image(systemName: "chevron.down")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(HomeStyle.muted)
            }
            .padding(.horizontal, 11)
            .frame(minHeight: 48)
            .homeTile(16, fill: HomeStyle.tile.opacity(0.92))
        }
        .buttonStyle(HomePressStyle())
        .accessibilityElement(children: .combine)
        .accessibilityHint(Text("Chooses what the bike shows"))
    }
}

// MARK: - The dash, live

/// The very picture the dash shows, four times a second. A tap opens it large.
struct HomeBikeFrame: View {
    @Environment(AppModel.self) private var model
    @Environment(\.mainRouter) private var router
    @Environment(\.displayScale) private var displayScale
    @State private var feed = DashPreviewFeed()

    var body: some View {
        let isMirror = model.connection.phase == .mirroring
        VStack(alignment: .leading, spacing: 0) {
            Button {
                router?.homeSheet = .onBike
            } label: {
                HStack(spacing: 5) {
                    Text("On the bike").homeFont(10.5, .heavy, limit: 1.2).textCase(.uppercase).tracking(0.6)
                    Image(systemName: "chevron.down").font(.system(size: 9, weight: .heavy))
                }
                .foregroundStyle(.black)
                .padding(.horizontal, 10)
                .frame(minHeight: 25)
                .background(Theme.brand, in: UnevenRoundedRectangle(topLeadingRadius: 8, topTrailingRadius: 8, style: .continuous))
                // The tag is small on purpose; what takes the finger is not.
                .padding(.top, 14)
                .contentShape(Rectangle())
            }
            .buttonStyle(HomePressStyle())
            .padding(.leading, 16)
            .padding(.top, -14)
            .accessibilityHint(Text("Chooses what the bike shows"))

            Button {
                router?.open(isMirror ? .mirror : .dashPreview)
            } label: {
                picture(isMirror: isMirror)
            }
            .buttonStyle(HomePressStyle())
            .accessibilityLabel(isMirror ? Text("Your iPhone's screen is on the dash") : Text("Dash picture"))
            .accessibilityHint(isMirror ? Text("Opens the mirror") : Text("Opens it full size"))
        }
        .task(id: isMirror || !model.home.isVisible) { @MainActor in
            guard !isMirror, model.home.isVisible else { return }
            await feed.run(ride: model.ride, renderer: AppPlatform.shared.dashRenderer, every: .milliseconds(250))
        }
    }

    private func picture(isMirror: Bool) -> some View {
        let canvas = feed.frame?.canvas ?? model.ride.canvasSize
        let aspect = canvas.height > 0 ? canvas.width / canvas.height : 800.0 / 384.0
        return GeometryReader { proxy in
            ZStack {
                Color(hex: 0x0A0C0F)
                if isMirror {
                    VStack(spacing: 10) {
                        Image(systemName: "iphone.gen3.radiowaves.left.and.right")
                            .font(.system(size: 30, weight: .semibold))
                            .foregroundStyle(Theme.brand)
                        Text("Your iPhone's screen is on the dash")
                            .homeFont(14)
                            .foregroundStyle(HomeStyle.soft)
                    }
                } else if let frame = feed.frame {
                    Image(decorative: frame.image, scale: 1)
                        .resizable()
                        .interpolation(.medium)
                } else {
                    ProgressView().tint(Theme.brand)
                }
            }
            .onAppear { feed.renderScale = Double(proxy.size.width * displayScale) / max(model.ride.canvasSize.width, 1) }
        }
        .aspectRatio(aspect, contentMode: .fit)
        // A tall dash (800×951) does not take the page; the frame is always the picture's shape.
        .frame(maxWidth: aspect < 1.2 ? 330 * aspect : .infinity)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Theme.brand, lineWidth: 2))
        .overlay(alignment: .trailing) {
            if !isMirror {
                Image(systemName: "arrow.up.left.and.arrow.down.right")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(Theme.text)
                    .frame(width: 36, height: 36)
                    .background(.black.opacity(0.72), in: Circle())
                    .padding(10)
            }
        }
        .shadow(color: Theme.brand.opacity(0.2), radius: 22, y: 8)
    }
}

// MARK: - On the way to the dash

/// The empty frame where the map will be, and the thread climbing to it with a bead per step.
struct HomeJoining: View {
    /// The thread's middle, from the cards' left edge: HomeDock ties it to the button.
    static let threadX: CGFloat = 38

    @Environment(AppModel.self) private var model
    let moment: HomeMoment

    var body: some View {
        let failed = moment == .failed
        VStack(spacing: 0) {
            HomeEmptyFrame(moment: moment)
            VStack(alignment: .leading, spacing: 0) {
                HomeThreadPiece(state: beforeMap)
                HomeStepRow(state: model.home.step(.map), title: title(.map), detail: detail(.map))
                HomeThreadPiece(state: failed ? .next : model.home.step(.dash) == .done ? .now : .next)
                HomeStepRow(state: model.home.step(.dash), title: title(.dash), detail: detail(.dash))
                HomeThreadPiece(state: model.home.step(.wifi) == .done ? .now : .next)
                HomeStepRow(state: model.home.step(.wifi), title: title(.wifi), detail: detail(.wifi))
                HomeThreadPiece(state: failed && model.home.step(.wifi) == .failed ? .failed : .now)
            }
            .padding(.leading, HomeJoining.threadX - 14)
            .frame(maxHeight: .infinity)
        }
        .frame(maxHeight: .infinity)
        .accessibilityElement(children: .contain)
    }

    private var beforeMap: HomeStepState { model.home.step(.map) == .now ? .now : .next }

    private func title(_ step: HomeLinkStep) -> Text {
        let state = model.home.step(step)
        switch step {
        case .wifi:
            switch state {
            case .now: return Text("Joining the bike's Wi-Fi")
            case .failed: return Text("The bike's Wi-Fi did not answer")
            case .done, .next: return Text("Bike Wi-Fi")
            }
        case .dash:
            switch state {
            case .now, .next: return state == .now ? Text("Looking for the dash") : Text("Dash")
            case .done: return Text("Dash found")
            case .failed: return Text("The dash does not answer")
            }
        case .map:
            return state == .failed ? Text("The map did not get to the dash") : Text("Map on the bike")
        }
    }

    /// Only the step at work explains itself: what the link says, or what to do on the bike.
    private func detail(_ step: HomeLinkStep) -> Text? {
        let state = model.home.step(step)
        guard state == .now || state == .failed else { return nil }
        let said = model.connection.detail.trimmingCharacters(in: .whitespacesAndNewlines)
        if !said.isEmpty, said != model.garage.selected?.name { return Text(verbatim: said) }
        switch step {
        case .wifi: return state == .failed ? Text("Turn the bike on and get closer") : Text("Turn the bike on")
        case .dash, .map: return Text("Open MotoPlay on the bike")
        }
    }
}

private struct HomeEmptyFrame: View {
    let moment: HomeMoment

    var body: some View {
        let failed = moment == .failed
        VStack(spacing: 12) {
            Image(systemName: moment == .waiting ? "moon.zzz.fill" : "display")
                .font(.system(size: 30, weight: .semibold))
                .foregroundStyle(HomeStyle.dim)
            Group {
                switch moment {
                case .failed: Text("The bike shows nothing yet")
                case .waiting: Text("The map comes back when you turn the bike on")
                default: Text("Your map will show up here")
                }
            }
            .homeFont(14)
            .foregroundStyle(HomeStyle.muted)
            .multilineTextAlignment(.center)
        }
        .padding(16)
        .frame(maxWidth: .infinity)
        .frame(minHeight: 150, idealHeight: 191, maxHeight: 191)
        .background(Color(hex: 0x0A0C0F).opacity(0.6), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous)
            .strokeBorder((failed ? HomeStyle.coral : moment == .waiting ? HomeStyle.dim : Theme.brand).opacity(0.5),
                          style: StrokeStyle(lineWidth: 2, dash: [8, 6])))
        .accessibilityElement(children: .combine)
    }
}

/// The bike went off and the link waits for it: nothing to do, nothing alarming.
struct HomeWaiting: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HomeEmptyFrame(moment: .waiting)
            HomeTopMetrics()
        }
    }
}

/// A stretch of the thread between two beads.
private struct HomeThreadPiece: View {
    let state: HomeStepState

    var body: some View {
        Group {
            if state == .next {
                HomeLine(vertical: true)
                    .stroke(Color(hex: 0x4A515C), style: StrokeStyle(lineWidth: 2, dash: [6, 6]))
            } else {
                Rectangle().fill(state == .failed ? HomeStyle.coral : Theme.brand)
            }
        }
        .frame(width: 2)
        .frame(minHeight: 14, maxHeight: .infinity)
        .padding(.leading, 13)
        .accessibilityHidden(true)
    }
}

/// A bead with its words.
private struct HomeStepRow: View {
    let state: HomeStepState
    let title: Text
    let detail: Text?

    var body: some View {
        HStack(alignment: .center, spacing: 18) {
            bead
                .frame(width: 28, height: 28)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                title
                    .homeFont(17, .bold)
                    .foregroundStyle(state == .next ? HomeStyle.muted : Theme.text)
                detail?
                    .homeFont(13.5)
                    .foregroundStyle(HomeStyle.muted)
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
        .accessibilityValue(spoken)
    }

    @ViewBuilder
    private var bead: some View {
        switch state {
        case .done:
            Image(systemName: "checkmark")
                .font(.system(size: 13, weight: .heavy))
                .foregroundStyle(.black)
                .frame(width: 28, height: 28)
                .background(HomeStyle.mint, in: Circle())
        case .failed:
            Image(systemName: "xmark")
                .font(.system(size: 12, weight: .heavy))
                .foregroundStyle(.black)
                .frame(width: 28, height: 28)
                .background(HomeStyle.coral, in: Circle())
        case .now:
            HomePulse()
        case .next:
            Circle()
                .fill(.black)
                .overlay(Circle().strokeBorder(Color(hex: 0x6B727D), lineWidth: 2))
                .frame(width: 14, height: 14)
        }
    }

    private var spoken: Text {
        switch state {
        case .done: return Text("done")
        case .now: return Text("in progress")
        case .next: return Text("pending")
        case .failed: return Text("failed")
        }
    }
}

/// The step at work: an amber bead with a ring that swells.
private struct HomePulse: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var out = false

    var body: some View {
        ZStack {
            Circle()
                .strokeBorder(Theme.brand.opacity(out ? 0 : 0.6), lineWidth: 3)
                .frame(width: 28, height: 28)
                .scaleEffect(out ? 1.9 : 0.9)
            Circle().fill(Theme.brand).frame(width: 20, height: 20)
        }
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeOut(duration: 1.6).repeatForever(autoreverses: false)) { out = true }
        }
    }
}
