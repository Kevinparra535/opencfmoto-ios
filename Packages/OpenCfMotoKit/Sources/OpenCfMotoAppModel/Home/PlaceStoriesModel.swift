// SPDX-License-Identifier: AGPL-3.0-or-later
// The photo and the few lines about a place (docs/spec/rutas.md §12): what was read before opens at once and without
// signal; the rest is asked one place at a time, the one on screen first. The stops of a saved route are read when it
// is saved, to have them on the road.
//
// Never asked: home and what is next to it, where the bike is parked, and what `PlaceStoryRules` leaves out.
// Logs carry counts, never names.

import Foundation
import Observation
import OpenCfMotoCore

@MainActor
@Observable
public final class PlaceStoriesModel {
    public enum State: Sendable, Equatable {
        case loading
        /// Wikipedia has nothing that is surely about it, or it is not asked about.
        case nothing
        /// It could not be asked (no signal, or it is busy).
        case failed
        /// `hasPicture`: the photo is on the phone (`picture`).
        case ready(PlaceStory, hasPicture: Bool)
    }

    private var states: [String: State] = [:]

    // MARK: Seams (tests, demo)

    @ObservationIgnored var storyQuery: @Sendable (Place, NavLanguage) async throws -> PlaceStory?
    @ObservationIgnored var pictureQuery: @Sendable (PlaceStory.Photo) async throws -> Data
    @ObservationIgnored var retryAfter: TimeInterval = 60
    /// The places of the saved routes and the favourites: theirs are the last to go.
    @ObservationIgnored var keepers: () -> [Place] = { [] }

    // MARK: Private

    @ObservationIgnored private let core: AppCore
    @ObservationIgnored private let store: PlaceStoryStore
    @ObservationIgnored private var waiting: [Place] = []
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var failedAt: [String: TimeInterval] = [:]

    /// This close to home is home: its zone is not told to anybody.
    static let homeRadiusM = 300.0

    init(core: AppCore) {
        self.core = core
        store = PlaceStoryStore(directory: Self.directory(core.services.files.tripsDirectory))
        let client = PlaceStoryClient(http: core.http)
        storyQuery = { try await client.story(of: $0, language: $1) }
        pictureQuery = { try await client.picture($0) }
    }

    /// `<support>/place-stories/`, next to the trips folder.
    nonisolated static func directory(_ trips: URL) -> URL {
        trips.deletingLastPathComponent().appendingPathComponent("place-stories", isDirectory: true)
    }

    /// The language they are looked for first, and kept under.
    public var shownLanguage: NavLanguage { core.language }
    private var language: NavLanguage { core.language }
    private var wall: TimeInterval { core.services.now().timeIntervalSince1970 }
    private var mono: TimeInterval { core.services.clock.now() }
    private func key(_ place: Place) -> String { PlaceStoryStore.key(place, language) }

    // MARK: - Read by the screens

    /// nil: nobody opened it yet.
    public func state(of place: Place) -> State? { states[key(place)] }

    public func story(of place: Place) -> PlaceStory? {
        if case let .ready(story, _)? = state(of: place) { return story }
        return nil
    }

    /// The photo's bytes, read away from the screen's thread.
    public func picture(of place: Place) async -> Data? {
        let store = store, language = language
        return await Task.detached(priority: .userInitiated) { store.picture(place, language: language) }.value
    }

    /// The place is on screen: what is saved now, the rest as soon as it can be asked.
    public func open(_ place: Place) {
        let key = key(place)
        if case .loading? = states[key] {
            // First in the queue: it is the one being looked at.
            if let i = waiting.firstIndex(where: { self.key($0) == key }), i > 0 { waiting.insert(waiting.remove(at: i), at: 0) }
            return
        }
        if case .failed? = states[key], let at = failedAt[key], mono - at < retryAfter { return }
        let saved = store.saved(place, language: language, now: wall)
        switch saved {
        case _ where isOwn(place), .nothing:
            if states[key] != .nothing { states[key] = .nothing }
        case let .story(story):
            let hasPicture = store.picture(place, language: language) != nil
            if states[key] != .ready(story, hasPicture: hasPicture) { states[key] = .ready(story, hasPicture: hasPicture) }
            if mayAsk(place), !hasPicture && story.photo != nil || store.isOld(place, language: language, now: wall), failedAt[key].map({ mono - $0 >= retryAfter }) ?? true { ask(place, first: true) }
        case .unknown where !mayAsk(place):
            if states[key] != .nothing { states[key] = .nothing }
        case .unknown:
            states[key] = .loading
            ask(place, first: true)
        }
    }

    /// The stops of a route just saved, to read them without signal.
    public func keep(_ places: [Place]) {
        for p in places where mayAsk(p) && store.saved(p, language: language, now: wall) == .unknown { ask(p, first: false) }
    }

    private func mayAsk(_ place: Place) -> Bool { PlaceStoryRules.isWorthAsking(place) && !isOwn(place) }

    /// Home and where the bike stays, and what is next to them.
    private func isOwn(_ place: Place) -> Bool {
        [core.places.home(), core.places.parked()].compactMap { $0 }.contains { GeoMath.haversineM($0.point, place.point) < Self.homeRadiusM }
    }

    // MARK: - One at a time

    private func ask(_ place: Place, first: Bool) {
        let key = key(place)
        guard !waiting.contains(where: { self.key($0) == key }) else { return }
        first ? waiting.insert(place, at: 0) : waiting.append(place)
        guard task == nil else { return }
        task = Task { [weak self] in
            while let next = self?.takeNext() {
                guard await self?.read(next) == true else { break }
            }
            self?.finished()
        }
    }

    private func takeNext() -> Place? { waiting.isEmpty ? nil : waiting.removeFirst() }

    private func finished() {
        task = nil
        // One was opened while the last answer was coming in.
        if let next = waiting.first {
            waiting.removeFirst()
            ask(next, first: true)
        }
    }

    /// - Returns: false when nobody answers: the rest would not be answered either.
    private func read(_ place: Place) async -> Bool {
        let key = key(place), language = language
        do {
            let story = try await storyQuery(place, language)
            // Written at once: the photo is the heavy part and may not come.
            save(story, nil, place)
            failedAt[key] = nil
            let had = store.picture(place, language: language) != nil
            states[key] = story.map { .ready($0, hasPicture: had) } ?? .nothing
            Log.i("PLACES", "a place's story: \(story == nil ? "none" : story?.photo == nil ? "text" : "text and photo")")
            guard let story, let photo = story.photo, !had else { return true }
            if let data = try? await pictureQuery(photo) {
                save(story, data, place)
                states[key] = .ready(story, hasPicture: true)
            } else {
                failedAt[key] = mono
            }
            return true
        } catch {
            failedAt[key] = mono
            // A saved one that could not be asked again stays as it was.
            if states[key] == .loading { states[key] = .failed }
            for p in waiting where states[self.key(p)] == .loading {
                states[self.key(p)] = .failed
                failedAt[self.key(p)] = mono
            }
            waiting = []
            Log.i("PLACES", "a place's story could not be read")
            return false
        }
    }

    private func save(_ story: PlaceStory?, _ picture: Data?, _ place: Place) {
        store.save(story, picture: picture, for: place, language: language, now: wall, keep: keepers())
    }

    // MARK: - Demo

    /// `-demoSeed`: the demo's places tell their made-up story; nobody else is asked.
    public func useDemo(_ stories: [(Place, PlaceStory, Data?)]) {
        storyQuery = { _, _ in nil }
        for (place, story, picture) in stories { save(story, picture, place) }
    }
}
