// SPDX-License-Identifier: AGPL-3.0-or-later
// The stories already read (`PlaceStory`), with their photos, so a place opens at once and without signal: one JSON
// file and one picture for each. Also remembers the places Wikipedia has nothing about, so they are not asked again
// every time. Holds places: never logged and never exported.

import Foundation

public final class PlaceStoryStore: @unchecked Sendable {
    /// The least recently opened go first; those of a saved route or a favourite, last.
    public static let maxStories = 120
    /// «Nothing about this place» is asked again after a month; a story, after half a year.
    static let nothingAge: TimeInterval = 30 * 86_400
    static let storyAge: TimeInterval = 180 * 86_400

    private struct Entry: Codable {
        var key: String
        var story: PlaceStory?
        var savedAt: TimeInterval
        var openedAt: TimeInterval
        /// The picture's file name.
        var picture: String?
    }
    private struct File: Codable { var schema = 1; var entries: [Entry] }

    public enum Saved: Equatable, Sendable {
        /// Never asked, or too long ago.
        case unknown
        case nothing
        case story(PlaceStory)
    }

    let directory: URL
    private let lock = NSLock()
    private var entries: [Entry] = []

    public init(directory: URL) {
        self.directory = directory
        if let data = try? Data(contentsOf: index), let file = try? JSONDecoder().decode(File.self, from: data), file.schema == 1 {
            entries = file.entries
        }
    }

    private var index: URL { directory.appendingPathComponent("stories.json", isDirectory: false) }
    private func file(_ name: String) -> URL { directory.appendingPathComponent(name, isDirectory: false) }

    /// The same place, a few steps around (~100 m), in the same words and the same language.
    public static func key(_ place: Place, _ language: NavLanguage) -> String {
        let at = [place.lat, place.lon].map { NavNumberFormat.fixed($0, decimals: 3) }.joined(separator: ",")
        return "\(language.rawValue)|\(at)|\(PlaceText.words(place.name).joined(separator: " "))"
    }

    public func saved(_ place: Place, language: NavLanguage, now: TimeInterval) -> Saved {
        let key = Self.key(place, language)
        lock.lock(); defer { lock.unlock() }
        guard let i = entries.firstIndex(where: { $0.key == key }) else { return .unknown }
        let age = now - entries[i].savedAt
        guard let story = entries[i].story else { return age < Self.nothingAge ? .nothing : .unknown }
        entries[i].openedAt = now
        return .story(story)
    }

    /// The story is old: worth asking again, while the saved one is shown.
    public func isOld(_ place: Place, language: NavLanguage, now: TimeInterval) -> Bool {
        let key = Self.key(place, language)
        lock.lock(); defer { lock.unlock() }
        guard let e = entries.first(where: { $0.key == key }), let story = e.story else { return true }
        return now - e.savedAt > Self.storyAge || (story.photo != nil && e.picture == nil)
    }

    /// The photo's bytes, when they were kept.
    public func picture(_ place: Place, language: NavLanguage) -> Data? {
        let key = Self.key(place, language)
        lock.lock()
        let name = entries.first { $0.key == key }?.picture
        lock.unlock()
        return name.flatMap { try? Data(contentsOf: file($0)) }
    }

    /// - Parameters:
    ///   - story: nil when there is nothing about it.
    ///   - keep: the places of saved routes and the favourites: theirs are the last to go.
    public func save(_ story: PlaceStory?, picture: Data?, for place: Place, language: NavLanguage, now: TimeInterval, keep: [Place] = []) {
        let key = Self.key(place, language)
        let kept = Set(keep.map { Self.key($0, language) })
        lock.lock(); defer { lock.unlock() }
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let old = entries.first { $0.key == key }
            entries.removeAll { $0.key == key }
            var name: String?
            if story != nil, let picture {
                let fresh = UUID().uuidString + ".jpg"
                try picture.write(to: file(fresh), options: .atomic)
                name = fresh
            } else if story?.photo != nil, story?.photo == old?.story?.photo {
                // The same photo, not downloaded this time.
                name = old?.picture
            }
            if let gone = old?.picture, gone != name { try? FileManager.default.removeItem(at: file(gone)) }
            entries.append(Entry(key: key, story: story, savedAt: now, openedAt: now, picture: name))
            while entries.count > Self.maxStories {
                let order = entries.indices.sorted { a, b in
                    let x = kept.contains(entries[a].key), y = kept.contains(entries[b].key)
                    return x != y ? y : entries[a].openedAt < entries[b].openedAt
                }
                let gone = entries.remove(at: order[0])
                if let picture = gone.picture { try? FileManager.default.removeItem(at: file(picture)) }
            }
            try JSONEncoder().encode(File(entries: entries)).write(to: index, options: .atomic)
        } catch {
            Log.w("PLACES", "a place's story was not saved: \(type(of: error))")
        }
    }

    public var count: Int { lock.lock(); defer { lock.unlock() }; return entries.count }
}
