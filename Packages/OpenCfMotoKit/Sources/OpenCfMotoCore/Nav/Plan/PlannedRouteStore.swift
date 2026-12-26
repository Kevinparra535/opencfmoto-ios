// SPDX-License-Identifier: AGPL-3.0-or-later
// The rider's plans: one JSON file in the app's support folder, replaced atomically on every change.
// Never logged and never exported: it holds places and notes.
//
// Losing a plan is worse than keeping an odd file: a plan that cannot be read is skipped and the rest are kept; a
// file that cannot be read at all, or written by a newer version, is moved aside before the first save.

import Foundation

public final class PlannedRouteStore: @unchecked Sendable {
    public static let schemaVersion = 1
    /// More than this many plans: the oldest changed ones go (drafts first).
    public static let maxRoutes = 200

    public let fileURL: URL
    private let lock = NSLock()
    private var routes: [PlannedRoute] = []
    private var riding: Riding?
    private var needsBackup = false
    private var listeners: [UUID: @Sendable () -> Void] = [:]

    /// The plan being ridden, kept across an ignition cycle and the app being ended by iOS.
    public struct Riding: Sendable, Equatable, Codable {
        public var id: UUID
        public var startedAt: TimeInterval
        /// Where the trip ends: a trip to somewhere else is not this plan any more.
        public var end: GeoPoint?
        public init(id: UUID, startedAt: TimeInterval, end: GeoPoint? = nil) {
            self.id = id; self.startedAt = startedAt; self.end = end
        }
    }

    private struct Header: Decodable { var schema: Int }
    /// Reads each plan on its own: one bad entry does not take the others with it.
    private struct Lenient: Decodable {
        var route: PlannedRoute?
        init(from decoder: Decoder) throws { route = try? PlannedRoute(from: decoder) }
    }
    private struct FileIn: Decodable { var routes: [Lenient]; var riding: Riding? }
    private struct FileOut: Encodable { var schema: Int; var routes: [PlannedRoute]; var riding: Riding? }

    public init(directory: URL) {
        fileURL = directory.appendingPathComponent("planned-routes.json", isDirectory: false)
        guard let data = try? Data(contentsOf: fileURL) else { return }
        let decoder = JSONDecoder()
        guard let header = try? decoder.decode(Header.self, from: data), header.schema <= Self.schemaVersion,
              let file = try? decoder.decode(FileIn.self, from: data) else {
            needsBackup = true
            return
        }
        routes = file.routes.compactMap(\.route)
        riding = file.riding
        needsBackup = routes.count != file.routes.count
    }

    public var backupURL: URL { fileURL.deletingPathExtension().appendingPathExtension("unreadable.json") }

    public func all() -> [PlannedRoute] {
        lock.lock(); defer { lock.unlock() }
        return routes
    }

    public func route(_ id: UUID) -> PlannedRoute? {
        lock.lock(); defer { lock.unlock() }
        return routes.first { $0.id == id }
    }

    public var ridingNow: Riding? {
        lock.lock(); defer { lock.unlock() }
        return riding
    }

    // MARK: Changes

    /// Adds the plan or replaces the one with its id.
    @discardableResult
    public func save(_ route: PlannedRoute) -> Bool {
        change { routes, _ in
            if let i = routes.firstIndex(where: { $0.id == route.id }) { routes[i] = route } else { routes.append(route) }
            while routes.count > Self.maxRoutes {
                let oldest = routes.indices.filter { routes[$0].id != route.id }
                    .min { (routes[$0].isDraft ? 0 : 1, routes[$0].updatedAt) < (routes[$1].isDraft ? 0 : 1, routes[$1].updatedAt) }
                guard let oldest else { break }
                routes.remove(at: oldest)
            }
        }
    }

    @discardableResult
    public func delete(_ id: UUID) -> Bool {
        change { routes, riding in
            routes.removeAll { $0.id == id }
            if riding?.id == id { riding = nil }
        }
    }

    /// The figures and the small picture of the last road drawn; nothing else changes (nor the order of the list).
    @discardableResult
    public func setOutline(_ outline: PlanOutline, for id: UUID) -> Bool {
        change { routes, _ in
            if let i = routes.firstIndex(where: { $0.id == id }) { routes[i].outline = outline }
        }
    }

    @discardableResult
    public func startRiding(_ id: UUID, at now: TimeInterval, end: GeoPoint? = nil) -> Bool {
        change { routes, riding in
            riding = routes.contains { $0.id == id } ? Riding(id: id, startedAt: now, end: end) : nil
        }
    }

    /// The trip ended: arrived counts it as done and clears its date; otherwise it stays as it was.
    @discardableResult
    public func endRiding(arrived: Bool, at now: TimeInterval) -> Bool {
        change { routes, riding in
            if arrived, let r = riding, let i = routes.firstIndex(where: { $0.id == r.id }) {
                routes[i].timesRidden += 1
                routes[i].lastRiddenAt = now
                routes[i].departAt = nil
            }
            riding = nil
        }
    }

    /// Called after every change, on the thread that made it.
    @discardableResult
    public func onChange(_ handler: @escaping @Sendable () -> Void) -> UUID {
        lock.lock(); defer { lock.unlock() }
        let id = UUID()
        listeners[id] = handler
        return id
    }

    public func removeListener(_ id: UUID) {
        lock.lock(); defer { lock.unlock() }
        listeners[id] = nil
    }

    // MARK: File

    /// Applies `body` and writes the file when something changed. False: it could not be written (the change stays
    /// in memory and goes with the next save).
    private func change(_ body: (inout [PlannedRoute], inout Riding?) -> Void) -> Bool {
        lock.lock()
        let before = (routes, riding)
        body(&routes, &riding)
        guard before.0 != routes || before.1 != riding else { lock.unlock(); return true }
        let ok = writeLocked()
        let toCall = Array(listeners.values)
        lock.unlock()
        for l in toCall { l() }
        return ok
    }

    private func writeLocked() -> Bool {
        let fm = FileManager.default
        do {
            try fm.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            if needsBackup {
                if fm.fileExists(atPath: fileURL.path) {
                    try? fm.removeItem(at: backupURL)
                    try fm.copyItem(at: fileURL, to: backupURL)
                }
                needsBackup = false
            }
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            try encoder.encode(FileOut(schema: Self.schemaVersion, routes: routes, riding: riding)).write(to: fileURL, options: [.atomic])
            return true
        } catch {
            return false
        }
    }
}
