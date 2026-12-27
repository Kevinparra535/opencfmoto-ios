// SPDX-License-Identifier: AGPL-3.0-or-later
// «El nivel de la moto por Bluetooth» (docs/spec/app-features.md §15.13): an ELM327-type Bluetooth LE adapter on the
// diagnostic connector, read with Core's ElmFuelSession.
//
// - Experimental and off until the rider sets it up in the Garage: search, choose the adapter, and compare the level
//   with the bike's own gauge. Only after «Sí, coincide» does the level feed the estimate (`FuelModel.noteBikeFuel`).
// - One adapter per bike, remembered under a scoped key (removing the bike forgets it). It connects while the dash
//   link of that bike is live and while its screen is open, and tries again every `retryAfter` while wanted.
// - Read only: see ElmFuelSession. Logs carry phases and tens of percent, never the adapter's name or identifier.

import Foundation
import Observation
import OpenCfMotoCore

/// The app's Bluetooth side (App/Sources/Services/ObdBluetoothAdapter.swift).
@MainActor
public protocol ObdTransport: AnyObject {
    /// `receive` gets everything from now on; the first event is `.ready` or `.failed`.
    func open(_ receive: @escaping @MainActor (ObdModel.Event) -> Void)
    func search()
    func connect(_ id: UUID)
    func send(_ line: String)
    func close()
}

@MainActor
@Observable
public final class ObdModel {
    public struct Adapter: Sendable, Equatable, Codable, Identifiable {
        public var id: UUID
        public var name: String
        public init(id: UUID, name: String) { self.id = id; self.name = name }
    }

    /// What the bike's key holds.
    public struct Saved: Sendable, Equatable, Codable {
        public var adapter: Adapter
        /// The rider compared the level with the bike's gauge and it matched.
        public var trusted: Bool
        public init(adapter: Adapter, trusted: Bool) { self.adapter = adapter; self.trusted = trusted }
    }

    public enum Failure: Sendable, Equatable { case bluetoothOff, denied, unavailable, notAnAdapter, lost }

    public enum Event: Sendable, Equatable {
        case ready
        case found(Adapter)
        /// The serial characteristics are found and listening: commands may go.
        case connected
        case data(Data)
        case failed(Failure)
    }

    public enum Phase: Sendable, Equatable {
        case off, searching, connecting, preparing, live
        /// The adapter talks but the bike does not: ignition off.
        case noBike
        /// This bike gives no level either way.
        case unsupported
        case failed(Failure)
    }

    // MARK: Observable

    public private(set) var phase: Phase = .off
    /// The adapters nearby, while searching.
    public private(set) var found: [Adapter] = []
    /// 0…100 % as the bike says it.
    public private(set) var level: Double?
    public private(set) var method: ElmFuelSession.Method?
    /// The bike whose screen or ride this is about.
    public private(set) var bikeId: String?
    public private(set) var saved: Saved?

    // MARK: Seams

    /// The app sets it; without one (Linux, previews) there is no Bluetooth.
    @ObservationIgnored public var makeTransport: (() -> ObdTransport?)?
    @ObservationIgnored var onLevel: ((String, Double?) -> Void)?
    @ObservationIgnored var retryAfter: TimeInterval = 30
    /// How long to wait for the adapter to appear.
    @ObservationIgnored var connectWait: TimeInterval = 20
    /// Waits scaled down by the tests.
    @ObservationIgnored var timeScale = 1.0

    @ObservationIgnored private let core: AppCore
    @ObservationIgnored private var transport: ObdTransport?
    @ObservationIgnored private var session = ElmFuelSession()
    @ObservationIgnored private var buffer = ElmBuffer()
    @ObservationIgnored private var timer: Task<Void, Never>?
    @ObservationIgnored private var expecting: Expecting = .nothing
    @ObservationIgnored private var streamed = ""
    @ObservationIgnored private var target: Adapter?
    /// The screen is open / the bike's dash link is live.
    @ObservationIgnored private var onScreen = false
    @ObservationIgnored private var riding = false

    private enum Expecting { case nothing, reply, stream }

    init(core: AppCore) { self.core = core }

    public var isAvailable: Bool { makeTransport != nil }

    // MARK: The screen

    /// The adapter's page of a bike opened: a known adapter connects at once.
    public func open(bikeId: String) {
        onScreen = true
        use(bikeId)
        if let saved, transport == nil { connect(saved.adapter) }
    }

    public func close() {
        onScreen = false
        if !riding { stop() }
    }

    public func search() {
        stop()
        found = []
        phase = .searching
        guard let t = makeTransport?() else { return phase = .failed(.unavailable) }
        transport = t
        t.open { [weak self] in self?.receive($0) }
    }

    public func choose(_ adapter: Adapter) {
        guard let bikeId, core.garage.bike(id: bikeId) != nil else { return }
        saved = Saved(adapter: adapter, trusted: false)
        store()
        Log.i("OBD", "adapter chosen")
        connect(adapter)
    }

    /// «¿Coincide con el tablero?»
    public func confirm(_ matches: Bool) {
        guard var s = saved else { return }
        s.trusted = matches
        saved = s
        store()
        Log.i("OBD", "level confirmed by the rider: \(matches)")
        guard let bikeId else { return }
        onLevel?(bikeId, matches ? level : nil)
    }

    public func forget() {
        stop()
        if let bikeId, saved?.trusted == true { onLevel?(bikeId, nil) }
        saved = nil
        store()
        Log.i("OBD", "adapter forgotten")
    }

    // MARK: The ride

    /// The dash link of `bikeId` went live or ended.
    func rideChanged(live: Bool, bikeId id: String?) {
        guard live, let id else {
            riding = false
            if !onScreen { stop() }
            return
        }
        guard !riding || bikeId != id else { return }
        riding = true
        if bikeId != id { stop(); use(id) }
        if let saved, saved.trusted, transport == nil { connect(saved.adapter) }
    }

    func bikeRemoved(_ id: String) {
        guard id == bikeId else { return }
        stop()
        bikeId = nil
        saved = nil
    }

    // MARK: Private

    private func use(_ id: String) {
        guard bikeId != id else { return }
        stop()
        bikeId = id
        saved = FuelStore.key(FuelStore.Keys.obd, bikeId: id).flatMap { core.services.keyValueStore.data(forKey: $0) }
            .flatMap { try? JSONDecoder().decode(Saved.self, from: $0) }
    }

    private func store() {
        guard let bikeId, let key = FuelStore.key(FuelStore.Keys.obd, bikeId: bikeId) else { return }
        if let saved, let data = try? JSONEncoder().encode(saved) {
            core.services.keyValueStore.set(data, forKey: key)
        } else {
            core.services.keyValueStore.removeValue(forKey: key)
        }
    }

    private func connect(_ adapter: Adapter) {
        stop()
        target = adapter
        phase = .connecting
        guard let t = makeTransport?() else { return phase = .failed(.unavailable) }
        transport = t
        t.open { [weak self] in self?.receive($0) }
    }

    private func stop() {
        timer?.cancel()
        timer = nil
        expecting = .nothing
        transport?.close()
        transport = nil
        target = nil
        buffer.clear()
        level = nil
        method = nil
        if phase != .off { phase = .off }
    }

    private func receive(_ event: Event) {
        guard transport != nil else { return }
        switch event {
        case .ready:
            guard let target else {
                transport?.search()
                return
            }
            // iOS waits for a device for ever.
            after(connectWait) { [weak self] in self?.receive(.failed(.lost)) }
            transport?.connect(target.id)
        case let .found(a):
            guard phase == .searching, !found.contains(where: { $0.id == a.id }), found.count < 12 else { return }
            found.append(a)
        case .connected:
            phase = .preparing
            perform(session.start())
        case let .data(data):
            let replies = buffer.add(data)
            switch expecting {
            case .nothing: break
            case .reply:
                if let first = replies.first { perform(session.answered(first)) }
            case .stream:
                streamed += replies.joined(separator: "\r")
            }
        case let .failed(f):
            Log.i("OBD", "failed: \(f)")
            timer?.cancel()
            expecting = .nothing
            transport?.close()
            transport = nil
            level = nil
            phase = .failed(f)
            retry()
        }
    }

    /// Again after a while, as long as the screen or the ride wants it and the rider did not turn it off.
    private func retry() {
        guard let saved, onScreen || (riding && saved.trusted) else { return }
        after(retryAfter) { [weak self] in
            guard let self, self.transport == nil, let s = self.saved else { return }
            self.connect(s.adapter)
        }
    }

    private func perform(_ step: ElmFuelSession.Step) {
        timer?.cancel()
        expecting = .nothing
        switch step {
        case let .send(line, timeout):
            buffer.clear()
            expecting = .reply
            transport?.send(line)
            after(timeout) { [weak self] in
                guard let self else { return }
                self.perform(self.session.answered(nil))
            }
        case let .listen(line, seconds):
            buffer.clear()
            streamed = ""
            expecting = .stream
            transport?.send(line)
            after(seconds) { [weak self] in
                guard let self else { return }
                self.perform(self.session.listened(self.streamed + self.buffer.pending))
            }
        case let .wait(seconds):
            publish()
            resume(after: seconds)
        case let .noBike(seconds):
            level = nil
            set(.noBike)
            if let bikeId, saved?.trusted == true { onLevel?(bikeId, nil) }
            resume(after: seconds)
        case .unsupported:
            set(.unsupported)
            transport?.close()
            transport = nil
        }
    }

    private func resume(after seconds: TimeInterval) {
        after(seconds) { [weak self] in
            guard let self else { return }
            self.perform(self.session.resume())
        }
    }

    private func publish() {
        guard let l = session.level else { return }
        level = l
        method = session.method
        set(.live)
        if let bikeId, saved?.trusted == true { onLevel?(bikeId, l) }
    }

    private func set(_ p: Phase) {
        guard phase != p else { return }
        phase = p
        Log.i("OBD", "\(p)" + (method.map { " (\($0.rawValue))" } ?? ""))
    }

    private func after(_ seconds: TimeInterval, _ body: @escaping @MainActor () -> Void) {
        timer?.cancel()
        let s = seconds * timeScale
        timer = Task {
            await sleepSeconds(s)
            guard !Task.isCancelled else { return }
            body()
        }
    }
}
