// SPDX-License-Identifier: AGPL-3.0-or-later
// «Copia en iCloud» (docs/spec/rutas.md §13). Off until the rider turns it on; while off nothing reads or writes iCloud.
// Each phone keeps a copy of its own, so two iPhones never write over each other; what another one saved is brought when
// the rider asks. It adds what this phone is missing and takes nothing away.

import Foundation
import Observation
import OpenCfMotoCore

@MainActor
@Observable
public final class CloudCopyModel {
    /// A copy that another phone (or this one, before the app was deleted) left in the rider's iCloud.
    public struct Found: Sendable, Equatable, Identifiable {
        public var id: String
        public var savedAt: Date
        public var counts: CloudCopy.Counts
        /// It has something this phone is missing.
        public var isNews: Bool
        /// Written by a newer version of the app: this one cannot read it.
        public var isNewer: Bool
    }

    /// What came with the last «Traer».
    public struct Brought: Sendable, Equatable {
        public var routes = 0
        public var places = 0
        /// Bikes whose consumption and refuels are already in place.
        public var bikes = 0
    }

    public enum Problem: Sendable, Equatable {
        /// It does not fit in what iCloud gives the app.
        case full
    }

    @ObservationIgnored private let core: AppCore
    @ObservationIgnored private let fuel: FuelModel
    @ObservationIgnored private let plans: PlansModel

    public private(set) var isOn: Bool
    /// When this phone's copy was last written.
    public private(set) var lastSaved: Date?
    /// What this phone's copy has, or would have.
    public private(set) var counts = CloudCopy.Counts()
    public private(set) var found: [Found] = []
    public private(set) var problem: Problem?
    public private(set) var brought: Brought?
    /// Brought, but its code has not been scanned on this phone yet: they wait for it.
    public private(set) var waitingBikes: [String] = []

    public var isAvailable: Bool { core.services.cloud.isAvailable }

    /// Apple's limit is 1 MB for the whole app.
    static let room = 1_000_000
    /// More copies than this and the oldest one goes.
    static let maxCopies = 5
    static let prefix = "copy.v1."

    enum Keys {
        static let isOn = "ios_cloud_copy_on_v1"
        /// The name of this phone's copy.
        static let id = "ios_cloud_copy_id_v1"
        static let savedAt = "ios_cloud_copy_saved_v1"
        /// [CloudCopy.Bike] JSON.
        static let waiting = "ios_cloud_copy_waiting_v1"
    }

    @ObservationIgnored private var listening = false
    @ObservationIgnored private var pending: Task<Void, Never>?
    /// Seconds between a change and its copy: several in a row go together.
    @ObservationIgnored var changeDelay = 20.0

    public init(core: AppCore, garage: GarageModel, fuel: FuelModel, plans: PlansModel) {
        self.core = core; self.fuel = fuel; self.plans = plans
        isOn = core.services.keyValueStore.bool(forKey: Keys.isOn) ?? false
        lastSaved = core.services.keyValueStore.double(forKey: Keys.savedAt).map { Date(timeIntervalSince1970: $0) }
        waitingBikes = waiting().map(\.title)
        garage.observeSelection { [weak self] _ in self?.giveToBikes() }
        fuel.onDataChange = { [weak self] in self?.changed() }
        plans.store.onChange { [weak self] in Task { @MainActor in self?.changed() } }
        core.places.addChangeListener { [weak self] _ in Task { @MainActor in self?.changed() } }
    }

    private var kv: KeyValueStore { core.services.keyValueStore }
    private var cloud: CloudStoring { core.services.cloud }

    // MARK: On and off

    func start() {
        giveToBikes()
        guard isOn, isAvailable else { return }
        listen()
        look()
        changed()
    }

    private func listen() {
        guard !listening else { return }
        listening = true
        cloud.onChange = { [weak self] change in
            guard let self, self.isOn else { return }
            if change == .full {
                self.problem = .full
                Log.w(Self.tag, "iCloud is full for this app")
            }
            self.look()
        }
        cloud.start()
    }

    /// Always under a new name: what this phone left before, if anything, is still there to be brought.
    public func turnOn() {
        guard !isOn, isAvailable else { return }
        isOn = true
        kv.set(true, forKey: Keys.isOn)
        Log.i(Self.tag, "copy on")
        listen()
        look()
        save()
    }

    public func turnOff(deletingCopy: Bool) {
        guard isOn else { return }
        pending?.cancel()
        pending = nil
        if deletingCopy, let id = kv.string(forKey: Keys.id) { cloud.set(nil, forKey: Self.prefix + id) }
        isOn = false
        for key in [Keys.isOn, Keys.id, Keys.savedAt] { kv.removeValue(forKey: key) }
        lastSaved = nil
        problem = nil
        brought = nil
        found = []
        Log.i(Self.tag, "copy off\(deletingCopy ? ", and deleted from iCloud" : "")")
    }

    /// The page is on screen.
    public func refresh() {
        counts = contents().counts
        if isOn, isAvailable { look() }
    }

    // MARK: Saving

    private func contents() -> CloudCopy {
        CloudCopy(savedAt: core.services.now().timeIntervalSince1970, routes: plans.store.all(), home: core.places.home(),
                  favorites: core.places.favorites(), markers: core.places.markers(),
                  bikes: core.garage.bikes.map(fuel.contents(of:)) + waiting())
    }

    private func changed() {
        guard isOn, isAvailable, pending == nil else { return }
        pending = Task { [weak self, changeDelay] in
            await sleepSeconds(changeDelay)
            guard !Task.isCancelled, let self else { return }
            self.pending = nil
            self.save(ignoringKm: true)
        }
    }

    func scenePhaseChanged(_ phase: AppScenePhase) {
        if phase == .background { save() }
    }

    /// - Parameter ignoringKm: a counter that only went on is not worth writing for.
    func save(ignoringKm: Bool = false) {
        guard isOn, isAvailable else { return }
        let all = contents()
        counts = all.counts
        // A phone with nothing yet never leaves an empty copy.
        guard !all.counts.isEmpty else { return }
        var id = kv.string(forKey: Keys.id)
        var own = id.flatMap(copy)
        if let o = own, o.savedAt != kv.double(forKey: Keys.savedAt) {
            // Another phone writes under this name: iOS moved this phone's settings to it. This one takes a new name.
            id = nil
            own = nil
        }
        let name = id ?? UUID().uuidString
        let key = Self.prefix + name
        let others = keys().filter { $0 != key }.reduce(0) { $0 + (cloud.data(forKey: $1)?.count ?? 0) }
        let fitting = [all, all.lighter()].lazy.compactMap { c in c.data().map { (c, $0) } }.first { others + $0.1.count <= Self.room }
        guard let (next, data) = fitting else {
            if problem != .full { Log.w(Self.tag, "the copy does not fit in iCloud") }
            problem = .full
            return
        }
        problem = nil
        if let own, own.hasSameContents(as: next) || (ignoringKm && own.withoutKm.hasSameContents(as: next.withoutKm)) { return }
        cloud.set(data, forKey: key)
        kv.set(name, forKey: Keys.id)
        kv.set(next.savedAt, forKey: Keys.savedAt)
        lastSaved = Date(timeIntervalSince1970: next.savedAt)
        dropOldest(keeping: key)
        let n = next.counts
        Log.i(Self.tag, "copy written: \(n.routes) route(s), \(n.places) place(s), \(n.bikes) bike(s), \(n.refuels) refuel(s), \(data.count / 1024) KB")
    }

    private func keys() -> [String] { cloud.keys().filter { $0.hasPrefix(Self.prefix) } }

    private func copy(_ id: String) -> CloudCopy? {
        guard let data = cloud.data(forKey: Self.prefix + id), case .copy(let c) = CloudCopy.read(data) else { return nil }
        return c
    }

    private func dropOldest(keeping own: String) {
        let others = keys().filter { $0 != own }.map { key -> (String, TimeInterval) in
            guard let data = cloud.data(forKey: key), case .copy(let c) = CloudCopy.read(data) else { return (key, .infinity) }
            return (key, c.savedAt)
        }.sorted { $0.1 < $1.1 }
        for (key, at) in others.prefix(max(0, others.count - (Self.maxCopies - 1))) where at.isFinite { cloud.set(nil, forKey: key) }
    }

    // MARK: What other phones left

    private func look() {
        let own = kv.string(forKey: Keys.id).map { Self.prefix + $0 }
        let next = keys().filter { $0 != own }.compactMap { key -> Found? in
            guard let data = cloud.data(forKey: key) else { return nil }
            let id = String(key.dropFirst(Self.prefix.count))
            switch CloudCopy.read(data) {
            case .copy(let c):
                return Found(id: id, savedAt: Date(timeIntervalSince1970: c.savedAt), counts: c.counts, isNews: hasNews(c), isNewer: false)
            case .newer: return Found(id: id, savedAt: .distantPast, counts: .init(), isNews: false, isNewer: true)
            case .unreadable: return nil
            }
        }.sorted { ($0.savedAt, $0.id) > ($1.savedAt, $1.id) }
        if next != found { found = next }
    }

    private func newRoutes(_ c: CloudCopy) -> [PlannedRoute] {
        let riding = plans.store.ridingNow?.id
        return CloudCopy.newRoutes(c.routes, over: plans.store.all()).filter { $0.id != riding }
    }

    private func newPlaces(_ c: CloudCopy) -> (favorites: [Place], markers: [Place], home: Place?, count: Int, isNews: Bool) {
        let p = core.places, home = p.home() ?? c.home
        let favorites = Array(CloudCopy.joined(c.favorites, with: p.favorites()).prefix(PlacesStore.maxFavorites))
        let markers = Array(CloudCopy.joined(c.markers, with: p.markers()).prefix(PlacesStore.maxMarkers))
        let count = CloudCopy.countPlaces(home: home, favorites: favorites, markers: markers)
            - CloudCopy.countPlaces(home: p.home(), favorites: p.favorites(), markers: p.markers())
        let isNews = home != p.home() || favorites.count > p.favorites().count || markers.count > p.markers().count
        return (favorites, markers, home, count, isNews)
    }

    /// The bikes of the copy this phone could use: the ones here without refuels, and the ones not here.
    private func newBikes(_ c: CloudCopy) -> [CloudCopy.Bike] {
        let already = Set(waiting().map(\.tag))
        return c.bikes.filter { b in
            let here = core.garage.bikes.filter { CloudCopy.tag(ssid: $0.ssid) == b.tag }
            return here.isEmpty ? !already.contains(b.tag) : here.contains { fuel.isMissing(b, for: $0.id) }
        }
    }

    private func hasNews(_ c: CloudCopy) -> Bool { !newRoutes(c).isEmpty || newPlaces(c).isNews || !newBikes(c).isEmpty }

    /// «Traer»: adds to this phone what it is missing.
    public func bring(_ id: String) {
        guard isOn, isAvailable, let c = copy(id) else { return }
        var result = Brought()
        let routes = newRoutes(c)
        if !routes.isEmpty { plans.store.merge(routes) }
        result.routes = routes.count
        let p = core.places, places = newPlaces(c)
        if places.isNews {
            p.replaceAll(favorites: places.favorites, markers: places.markers, history: p.history(), parked: p.parked(), home: places.home)
        }
        result.places = places.count
        let bikes = newBikes(c)
        if !bikes.isEmpty { setWaiting(waiting().filter { w in !bikes.contains { $0.tag == w.tag } } + bikes) }
        result.bikes = giveToBikes()
        brought = result
        plans.refresh()
        Log.i(Self.tag, "brought: \(result.routes) route(s), \(result.places) place(s), \(result.bikes) bike(s), \(waitingBikes.count) waiting")
        save()
        look()
    }

    /// Another phone's copy, taken out of iCloud.
    public func delete(_ id: String) {
        guard isOn, isAvailable, id != kv.string(forKey: Keys.id) else { return }
        cloud.set(nil, forKey: Self.prefix + id)
        look()
    }

    // MARK: Bikes that wait for their code

    private func waiting() -> [CloudCopy.Bike] {
        guard let json = kv.string(forKey: Keys.waiting) else { return [] }
        return (try? JSONDecoder().decode([CloudCopy.Bike].self, from: Data(json.utf8))) ?? []
    }

    private func setWaiting(_ bikes: [CloudCopy.Bike]) {
        if bikes.isEmpty {
            kv.removeValue(forKey: Keys.waiting)
        } else if let data = try? JSONEncoder().encode(bikes) {
            kv.set(String(decoding: data, as: UTF8.self), forKey: Keys.waiting)
        }
        waitingBikes = bikes.map(\.title)
    }

    /// A bike whose code is on this phone takes what was waiting for it. Returns how many did.
    @discardableResult
    private func giveToBikes() -> Int {
        var left = waiting()
        guard !left.isEmpty else { return 0 }
        var given = 0
        for bike in core.garage.bikes {
            guard let i = left.firstIndex(where: { $0.tag == CloudCopy.tag(ssid: bike.ssid) }) else { continue }
            let news = fuel.isMissing(left[i], for: bike.id)
            guard fuel.restore(left[i], to: bike.id) else { continue }
            left.remove(at: i)
            if news { given += 1 }
        }
        setWaiting(left)
        return given
    }

    private static let tag = "icloud"
}

private extension CloudCopy {
    var withoutKm: CloudCopy {
        var c = self
        c.bikes = bikes.map { b in
            var b = b
            b.odometer = FuelOdometerState()
            return b
        }
        return c
    }
}
