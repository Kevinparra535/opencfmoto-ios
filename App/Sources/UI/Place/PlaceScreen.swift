// SPDX-License-Identifier: AGPL-3.0-or-later
// A place with its photo (docs/spec/rutas.md §12, design «DestinoFoto»): what it is, when the rider gets there, the
// weather it will have then and whether the fuel is enough. Without a photo, or without anything written about it, the
// same page starts at its name.

import SwiftUI
import UIKit
import OpenCfMotoCore
import OpenCfMotoAppModel

struct PlaceScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.mainRouter) private var router
    @Environment(\.dismiss) private var dismiss
    @Environment(\.verticalSizeClass) private var vertical
    @Environment(\.dynamicTypeSize) private var typeSize
    let place: Place

    /// The way there, when it is the place picked on Home. A stop of a plan has its hours on its own page.
    private var preview: RoutePreview? {
        guard let p = model.navigation.snapshot.preview, p.stop == nil, PlacesStore.same(p.place, place) else { return nil }
        return p
    }

    private var hasPicture: Bool {
        if case .ready(_, true)? = model.stories.state(of: place) { return true }
        return false
    }

    var body: some View {
        GeometryReader { proxy in
            if vertical == .compact {
                HStack(spacing: 0) {
                    if hasPicture {
                        picture
                            .overlay { LinearGradient(colors: [.black.opacity(0), .black], startPoint: .center, endPoint: .trailing) }
                            .frame(width: proxy.size.width * 0.44)
                            .ignoresSafeArea()
                    }
                    ScrollView { words.padding(.top, hasPicture ? 18 : 68) }
                        .scrollIndicators(.hidden)
                        .safeAreaInset(edge: .bottom, spacing: 0) { dock }
                }
            } else {
                ScrollView {
                    VStack(spacing: 0) {
                        if hasPicture {
                            picture
                                .frame(height: min(400, (proxy.size.height + proxy.safeAreaInsets.top) * (typeSize.isAccessibilitySize ? 0.34 : 0.43)))
                                .overlay { fade }
                        } else {
                            Color.clear.frame(height: proxy.safeAreaInsets.top + 74)
                        }
                        // The name stands on the photo's dark foot.
                        words.padding(.top, hasPicture ? -88 : 0)
                    }
                    .frame(maxWidth: 600)
                    .frame(maxWidth: .infinity)
                }
                .scrollBounceBehavior(.basedOnSize)
                .scrollIndicators(.hidden)
                .safeAreaInset(edge: .bottom, spacing: 0) { dock }
                .ignoresSafeArea(.container, edges: .top)
            }
        }
        .background(Color.black.ignoresSafeArea())
        .overlay(alignment: .top) { header }
        .overlay(alignment: .top) { HomeThread(mode: .off) }
        .toolbar(.hidden, for: .navigationBar)
        .tint(Theme.brand)
        .planSwipeBack()
        .animation(.easeOut(duration: 0.4), value: hasPicture)
        .onAppear { model.stories.open(place) }
    }

    // MARK: The photo

    private var picture: some View {
        PlacePicture(place: place)
            .accessibilityElement()
            .accessibilityLabel(Text("Photo of \(place.name)"))
            .accessibilityAddTraits(.isImage)
    }

    private var fade: some View {
        LinearGradient(stops: [.init(color: .black.opacity(0.6), location: 0), .init(color: .black.opacity(0), location: 0.35),
                               .init(color: .black.opacity(0.2), location: 0.55), .init(color: .black, location: 1)], startPoint: .top, endPoint: .bottom)
            .allowsHitTesting(false)
    }

    private var header: some View {
        let isFavorite = model.navigation.isFavorite(place)
        return HStack {
            HomeHeaderButton { dismiss() } content: { Image(systemName: "chevron.left").accessibilityLabel(Text("Back")) }
            Spacer()
            HomeHeaderButton(tint: isFavorite ? Theme.brand : HomeStyle.soft) {
                DeckHaptics.select()
                if isFavorite { model.navigation.removeFavorite(place) } else { model.navigation.saveFavorite(place) }
            } content: {
                Image(systemName: isFavorite ? "star.fill" : "star")
                    .contentTransition(.symbolEffect(.replace))
                    .accessibilityLabel(isFavorite ? Text("Remove from favorites") : Text("Save to favorites"))
            }
        }
        .padding(.horizontal, HomeStyle.side)
        .padding(.top, 6)
    }

    // MARK: The words

    private var words: some View {
        VStack(alignment: .leading, spacing: 22) {
            VStack(alignment: .leading, spacing: 6) {
                Text(verbatim: place.name)
                    .homeFont(38, .heavy, limit: 1.3)
                    .tracking(-1.5)
                    .foregroundStyle(Theme.text)
                    .lineLimit(3)
                    .minimumScaleFactor(0.6)
                    .fixedSize(horizontal: false, vertical: true)
                    .shadow(color: .black.opacity(0.7), radius: 6)
                    .accessibilityAddTraits(.isHeader)
                if let line = PlaceWords.line(place, elevationM: elevation, units: model.fuel.units) {
                    line.homeFont(14.5).foregroundStyle(HomeStyle.soft)
                }
                PlaceStoryText(place: place)
            }
            if let route = preview?.selectedRoute { figures(route) }
            VStack(spacing: 10) {
                if preview != nil {
                    ForEach(model.home.checklist.filter { $0.id == "fuel" }) { HomeNoticeRow(notice: $0) }
                    PlanTileButton(symbol: "point.topleft.down.to.point.bottomright.curvepath.fill", title: Text("Plan it with stops")) { plan() }
                }
            }
            if model.stories.story(of: place) != nil {
                Text("It stays on your phone, to read it without signal.")
                    .homeFont(13)
                    .foregroundStyle(HomeStyle.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, HomeStyle.side)
        .padding(.bottom, 12)
    }

    private var elevation: Double? { preview == nil ? nil : model.home.previewArrival?.elevationM }

    private func figures(_ route: Route) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            PlanFigures {
                let way = HomeFigure(HomeText.distance(route.distanceM, model.fuel.units))
                HomeMetric(label: Text("Road"), value: way.value, unit: way.unit, size: 36) {
                    Text(verbatim: DeckFormat.duration(Int(route.durationSec)))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                TimelineView(.everyMinute) { context in
                    HomeMetric(label: Text("Arrival"),
                               value: DashEcoFormat.clock(context.date.addingTimeInterval(route.durationSec), timeZone: .current), size: 36) {
                        Text("if you leave now")
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                there
            }
            if model.home.previewArrival?.weather != nil { HomeSkyCredit().padding(.horizontal, 2) }
        }
    }

    /// «ALLÁ»: the weather at the place when the rider arrives.
    @ViewBuilder
    private var there: some View {
        if let w = model.home.previewArrival?.weather {
            HomeMetric(label: Text("Over there"), value: DeckFormat.temperature(w.tempC, model.fuel.units),
                       tint: w.tempC <= 10 ? HomeStyle.cold : Theme.text, size: 36) {
                HomeOutlookText(outlook: w.outlook)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else if model.home.isLoadingPreviewSky {
            VStack(alignment: .leading, spacing: 12) {
                HomeCaption(Text("Over there"))
                ProgressView().tint(HomeStyle.soft)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("Checking the weather on the way…"))
        }
    }

    // MARK: What to do

    @ViewBuilder
    private var dock: some View {
        if let preview {
            HomeSetOffButton(preview: preview) { router?.switchTab(to: nil) }
                .padding(.horizontal, HomeStyle.side)
                .padding(.top, HomeDock.fade)
                .padding(.bottom, 6)
                .frame(maxWidth: 600)
                .frame(maxWidth: .infinity)
                .background {
                    VStack(spacing: 0) {
                        LinearGradient(colors: [.black.opacity(0), .black], startPoint: .top, endPoint: .bottom).frame(height: HomeDock.fade + 10)
                        Color.black
                    }
                    .ignoresSafeArea()
                }
        }
    }

    /// The planner with this place in it: from now on the plan is what the rider is making.
    private func plan() {
        let plan = model.plans.new()
        plan.add(place)
        router?.path = [.trips, .planEditor(plan.id)]
        model.navigation.cancelPreview()
    }
}

// MARK: - Pieces

/// What Wikipedia says about it, with whose words and photo they are.
private struct PlaceStoryText: View {
    @Environment(AppModel.self) private var model
    let place: Place

    var body: some View {
        switch model.stories.state(of: place) {
        case let .ready(story, hasPicture)?:
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: story.text)
                    .homeFont(15, .regular)
                    .lineSpacing(5)
                    .foregroundStyle(HomeStyle.soft)
                    .fixedSize(horizontal: false, vertical: true)
                    .environment(\.locale, Locale(identifier: story.language == .es ? "es" : "en"))
                    .textSelection(.enabled)
                    .padding(.bottom, 4)
                credit(Text("Text: Wikipedia, \(PlaceStory.textLicense)"), story.page)
                if hasPicture, let photo = story.photo {
                    credit(photo.author.isEmpty ? Text("Photo: \(photo.license)") : Text("Photo: \(photo.author), \(photo.license)"), photo.page)
                }
            }
        case .loading?:
            HStack(spacing: 9) {
                ProgressView().controlSize(.small).tint(HomeStyle.soft)
                Text("Looking for a photo and a few words…")
            }
            .homeFont(13.5)
            .foregroundStyle(HomeStyle.muted)
            .frame(minHeight: 44)
        case .failed?:
            Text("There is no signal to look for its photo.")
                .homeFont(13.5)
                .foregroundStyle(HomeStyle.muted)
                .fixedSize(horizontal: false, vertical: true)
        case .nothing?, nil:
            EmptyView()
        }
    }

    private func credit(_ text: Text, _ url: URL) -> some View {
        Link(destination: url) {
            text.underline()
                .homeFont(13)
                .foregroundStyle(HomeStyle.muted)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, minHeight: 34, alignment: .leading)
                .contentShape(Rectangle())
        }
        .accessibilityHint(Text("Opens its page on the web"))
    }
}

/// The photo saved on the phone, filling what it is given.
struct PlacePicture: View {
    @Environment(AppModel.self) private var model
    let place: Place
    /// As small as a card's: a small copy is enough.
    var side: CGFloat?
    @State private var image: UIImage?

    var body: some View {
        Color(hex: 0x171C22)
            .overlay {
                if let image {
                    Image(uiImage: image).resizable().scaledToFill().transition(.opacity)
                }
            }
            .clipped()
            .task(id: place) {
                guard let data = await model.stories.picture(of: place), let whole = UIImage(data: data) else { return }
                let ready: UIImage?
                if let side {
                    let scale = side * 3 / max(1, min(whole.size.width, whole.size.height))
                    ready = await whole.byPreparingThumbnail(ofSize: CGSize(width: whole.size.width * scale, height: whole.size.height * scale))
                } else {
                    ready = await whole.byPreparingForDisplay()
                }
                guard !Task.isCancelled else { return }
                withAnimation(.easeOut(duration: 0.35)) { image = ready ?? whole }
            }
    }
}

/// The way into the page: its photo, what it is and the first words. On Home always (the star and the planner are
/// there too); at a plan's stop when there is something to read.
struct PlaceCard: View {
    @Environment(AppModel.self) private var model
    @Environment(\.mainRouter) private var router
    @Environment(\.dynamicTypeSize) private var typeSize
    let place: Place
    var elevationM: Double?
    var lines = 1

    var body: some View {
        let story = model.stories.story(of: place)
        Button { router?.open(.place(place)) } label: { label(story) }
            .buttonStyle(HomePressStyle())
            .accessibilityHint(Text("Opens the page of the place"))
            .animation(.easeOut(duration: 0.3), value: story)
            .task(id: place) { model.stories.open(place) }
    }

    private func label(_ story: PlaceStory?) -> some View {
        HStack(spacing: 12) {
            thumbnail
            VStack(alignment: .leading, spacing: 2) {
                (PlaceWords.line(place, elevationM: elevationM, units: model.fuel.units) ?? Text("About this place"))
                    .homeFont(15.5, .bold)
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                (story.map { Text(verbatim: $0.text) } ?? Text("Weather there, and stops on the way"))
                    .homeFont(13)
                    .foregroundStyle(HomeStyle.muted)
                    .lineLimit(typeSize.isAccessibilitySize ? 2 : lines)
                    .multilineTextAlignment(.leading)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: "chevron.right")
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(HomeStyle.muted)
                .accessibilityHidden(true)
        }
        .padding(.leading, 8)
        .padding(.trailing, 14)
        .padding(.vertical, 8)
        .frame(minHeight: 64)
        .homeTile(20)
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private var thumbnail: some View {
        let shape = RoundedRectangle(cornerRadius: 13, style: .continuous)
        if case .ready(_, true)? = model.stories.state(of: place) {
            PlacePicture(place: place, side: 48).frame(width: 48, height: 48).clipShape(shape).accessibilityHidden(true)
        } else {
            Image(systemName: PlaceWords.symbol(place))
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(Theme.brand)
                .frame(width: 48, height: 48)
                .background(HomeStyle.tileHigh, in: shape)
                .accessibilityHidden(true)
        }
    }
}

/// «Seco hasta las 14:40».
struct HomeOutlookText: View {
    let outlook: HomeWeather.Outlook

    var body: some View {
        switch outlook {
        case let .dryUntil(t): Text("Dry until \(DeckFormat.clock(t))")
        case let .wetUntil(t): Text("Rain until \(DeckFormat.clock(t))").foregroundStyle(HomeStyle.blue)
        case .dry: Text("Dry for hours")
        case .wet: Text("Rain for hours").foregroundStyle(HomeStyle.blue)
        }
    }
}

enum PlaceWords {
    /// «Mirador · 3.120 m», as much of it as is known.
    static func line(_ place: Place, elevationM: Double?, units: MapUnits) -> Text? {
        let high = elevationM.map { Text(verbatim: HomeText.altitudeText($0, units)) }
        guard let kind = kind(place.category) else { return high }
        return high.map { Text("\(kind) · \($0)") } ?? kind
    }

    static func symbol(_ place: Place) -> String { NavigateIcons.place(place.category) }

    /// What it is, for the kinds a rider goes to see. nil: its name has to do.
    static func kind(_ category: String) -> Text? {
        switch category.lowercased() {
        case "viewpoint": return Text("Viewpoint")
        case "peak", "mountain_range", "ridge": return Text("Mountain")
        case "volcano": return Text("Volcano")
        case "saddle", "mountain_pass": return Text("Mountain pass")
        case "lake", "reservoir", "lagoon": return Text("Lake")
        case "waterfall": return Text("Waterfall")
        case "beach": return Text("Beach")
        case "park", "nature_reserve", "national_park", "protected_area": return Text("Natural park")
        case "museum": return Text("Museum")
        case "castle", "monument", "memorial", "ruins", "archaeological_site": return Text("Monument")
        case "racetrack", "raceway": return Text("Racetrack")
        case "city", "town", "village", "municipality", "hamlet": return Text("Town")
        case "restaurant", "food": return Text("Restaurant")
        case "cafe": return Text("Café")
        case "hotel", "hostel", "guest_house": return Text("Hotel")
        default: return nil
        }
    }
}
