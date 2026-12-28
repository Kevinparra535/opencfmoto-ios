// SPDX-License-Identifier: AGPL-3.0-or-later
// «Copia en iCloud» with two phones of the same rider (docs/spec/rutas.md §13): off by default, changing phones, and what
// never leaves this one.
import Foundation
import XCTest
@testable import OpenCfMotoAppModel
@testable import OpenCfMotoCore

@MainActor
final class CloudCopyModelTests: XCTestCase {
    private var kept: [FuelTestEnv] = []
    private let lagoon = Place(name: "Laguna Verde", lat: 4.98, lon: -73.77, category: "water")
    private let cafe = Place(name: "Café La Curva", lat: 4.90, lon: -73.90, category: "cafe")

    private func phone(_ cloud: PreviewCloud, kv: KeyValueStore? = nil, bike: Bool = true) -> (FuelTestEnv, CloudCopyModel) {
        let env = FuelTestEnv(kv: kv, seedBike: bike) { $0.cloud = cloud }
        kept.append(env)
        env.model.cloudCopy.changeDelay = 0.02
        return (env, env.model.cloudCopy)
    }

    private func fill(_ env: FuelTestEnv) {
        env.core.places.setHome(cafe)
        env.core.places.addFavorite(lagoon)
        env.core.places.setParked(Place(name: "Moto", lat: 4.5, lon: -74.1))
        env.model.plans.store.save(PlannedRoute(name: "Laguna", stops: [PlannedStop(place: lagoon)], isDraft: false, createdAt: 1, updatedAt: 1))
        var profile = env.fuel.draftManual()
        profile.name = "Mi 450MT"; profile.tankL = 17.5; profile.seedKmPerL = 24
        XCTAssertEqual(env.fuel.saveProfile(profile, for: env.bike.id), .saved)
        env.fuel.logRefuel(RefuelInput(kind: .full, litres: 10), for: env.bike.id)
    }

    func testOffByDefaultAndNothingIsTouched() async {
        let cloud = PreviewCloud()
        let (env, copy) = phone(cloud)
        fill(env)
        copy.start(); copy.scenePhaseChanged(.background); copy.refresh()
        try? await Task.sleep(nanoseconds: 80_000_000)
        XCTAssertFalse(copy.isOn)
        XCTAssertFalse(cloud.isStarted)
        XCTAssertEqual(cloud.writes, 0)
        XCTAssertEqual(copy.counts, .init(routes: 1, places: 2, bikes: 1, refuels: 1), "the page says what would go")
    }

    func testChangingPhones() async throws {
        let cloud = PreviewCloud()
        let (old, a) = phone(cloud)
        fill(old)
        a.turnOn()
        XCTAssertEqual(cloud.values.count, 1)
        XCTAssertNotNil(a.lastSaved)

        // The new phone has not seen the bike yet.
        let (new, b) = phone(cloud, bike: false)
        b.turnOn()
        XCTAssertEqual(cloud.values.count, 1, "an empty phone leaves no copy")
        let found = try XCTUnwrap(b.found.first)
        XCTAssertTrue(found.isNews)
        XCTAssertEqual(found.counts, .init(routes: 1, places: 2, bikes: 1, refuels: 1))
        b.bring(found.id)
        XCTAssertEqual(b.brought, .init(routes: 1, places: 2, bikes: 0))
        XCTAssertEqual(b.waitingBikes.count, 1)
        XCTAssertEqual(new.model.plans.routes.map(\.name), ["Laguna"])
        XCTAssertEqual(new.core.places.home()?.name, "Café La Curva")
        XCTAssertNil(new.core.places.parked(), "where the bike is parked never leaves the phone")
        XCTAssertFalse(try XCTUnwrap(b.found.first).isNews)

        // Its code is scanned: its consumption and refuels are already there.
        guard case .paired(let bike) = new.model.garage.pair(rawQR: AppTestHarness.sampleRaw) else { return XCTFail("not paired") }
        XCTAssertEqual(b.waitingBikes, [])
        let state = new.fuel.state(for: bike.id)
        XCTAssertEqual(state.profile?.tankL, 17.5)
        XCTAssertEqual(state.log.count, 1)
        XCTAssertTrue(state.isSetUp)
        XCTAssertNil(new.fuel.sheet)
    }

    func testNoKeysNoNetworkNoParkedBike() async throws {
        let cloud = PreviewCloud()
        let (env, copy) = phone(cloud)
        fill(env)
        copy.turnOn()
        let text = String(decoding: try XCTUnwrap(cloud.values.values.first), as: UTF8.self)
        let qr = try XCTUnwrap(env.core.garage.qr(for: env.bike.id))
        for secret in [qr.ssid, qr.raw, env.bike.id, qr.mac ?? "-no-", "Moto\"", "74.1"] + [qr.password].compactMap({ $0 }) {
            XCTAssertFalse(text.contains(secret))
        }
        XCTAssertTrue(text.contains("Laguna Verde"))
    }

    func testOnlyWritesWhenSomethingChanged() async throws {
        let cloud = PreviewCloud()
        let (env, copy) = phone(cloud)
        fill(env)
        copy.turnOn()
        try await Task.sleep(nanoseconds: 80_000_000)
        let before = cloud.writes
        copy.scenePhaseChanged(.background)
        XCTAssertEqual(cloud.writes, before)
        env.wall.withLock { $0 += 60 }
        env.core.places.addFavorite(cafe)
        for _ in 0..<100 where cloud.writes == before { try await Task.sleep(nanoseconds: 20_000_000) }
        XCTAssertEqual(cloud.writes, before + 1)
        XCTAssertEqual(cloud.values.count, 1, "the same copy, written again")
        XCTAssertEqual(copy.lastSaved, env.wall.current)
    }

    func testTurningOffKeepsOrDeletesTheCopy() async throws {
        let cloud = PreviewCloud()
        let (env, copy) = phone(cloud)
        fill(env)
        copy.turnOn()
        copy.turnOff(deletingCopy: true)
        XCTAssertEqual(cloud.values.count, 0)
        XCTAssertNil(copy.lastSaved)
        copy.turnOn()
        copy.turnOff(deletingCopy: false)
        XCTAssertEqual(cloud.values.count, 1)
        // On again: the one left behind is offered, never written over.
        let left = cloud.values
        copy.turnOn()
        XCTAssertEqual(cloud.values.count, 2)
        for (k, v) in left { XCTAssertEqual(cloud.values[k], v) }
        XCTAssertEqual(copy.found.map(\.isNews), [false])
        copy.delete(copy.found[0].id)
        XCTAssertEqual(cloud.values.count, 1)
        XCTAssertEqual(copy.found, [])
    }

    func testTwoPhonesWithTheSameSettingsDoNotWriteOverEachOther() async throws {
        let cloud = PreviewCloud()
        let kv = InMemoryKeyValueStore()
        let (one, a) = phone(cloud, kv: kv)
        fill(one)
        a.turnOn()
        // iOS moved the settings to a new iPhone, name of the copy included.
        let moved = InMemoryKeyValueStore()
        for key in kv.allKeys() {
            if let v = kv.string(forKey: key) { moved.set(v, forKey: key) } else if let v = kv.double(forKey: key) { moved.set(v, forKey: key) }
        }
        moved.set(true, forKey: CloudCopyModel.Keys.isOn)
        let (two, b) = phone(cloud, kv: moved)
        XCTAssertTrue(b.isOn)
        two.wall.withLock { $0 += 600 }
        two.core.places.addFavorite(cafe)
        b.save()
        XCTAssertEqual(cloud.values.count, 1)
        one.wall.withLock { $0 += 900 }
        one.core.places.addFavorite(Place(name: "Alto del Cóndor", lat: 5.2, lon: -73.5))
        a.save()
        XCTAssertEqual(cloud.values.count, 2, "the older one steps aside")
    }

    func testItsOwnRefuelsWinOverTheCopy() async throws {
        let cloud = PreviewCloud()
        let (old, a) = phone(cloud)
        fill(old)
        a.turnOn()
        let (new, b) = phone(cloud)
        var profile = new.fuel.draftManual()
        profile.name = "Mi 450MT"; profile.tankL = 16; profile.seedKmPerL = 22
        XCTAssertEqual(new.fuel.saveProfile(profile, for: new.bike.id), .saved)
        new.fuel.logRefuel(RefuelInput(kind: .full, litres: 4), for: new.bike.id)
        b.turnOn()
        b.bring(try XCTUnwrap(b.found.first).id)
        XCTAssertEqual(b.brought?.bikes, 0)
        XCTAssertEqual(new.fuel.state(for: new.bike.id).log.map(\.litres), [4])
        XCTAssertEqual(new.fuel.state(for: new.bike.id).profile?.tankL, 16)
        XCTAssertEqual(b.waitingBikes, [])
    }

    func testFullAndTooManyCopies() async throws {
        let cloud = PreviewCloud()
        let (env, copy) = phone(cloud)
        fill(env)
        cloud.values[CloudCopyModel.prefix + "enorme"] = Data(count: CloudCopyModel.room)
        copy.turnOn()
        XCTAssertEqual(copy.problem, .full)
        XCTAssertNil(copy.lastSaved)
        cloud.values = [:]
        for i in 0..<6 {
            let c = CloudCopy(savedAt: Double(i), routes: [], home: cafe, favorites: [], markers: [], bikes: [])
            cloud.values[CloudCopyModel.prefix + "viejo\(i)"] = c.data()
        }
        copy.save()
        XCTAssertNil(copy.problem)
        XCTAssertEqual(cloud.values.count, CloudCopyModel.maxCopies)
        XCTAssertNil(cloud.values[CloudCopyModel.prefix + "viejo0"])
        XCTAssertNotNil(cloud.values[CloudCopyModel.prefix + "viejo5"])
        cloud.onChange?(.full)
        XCTAssertEqual(copy.problem, .full)
    }

    func testWithoutApplesPermissionItCannotBeTurnedOn() async {
        let cloud = PreviewCloud(isAvailable: false)
        let (env, copy) = phone(cloud)
        fill(env)
        copy.turnOn()
        XCTAssertFalse(copy.isAvailable)
        XCTAssertFalse(copy.isOn)
        XCTAssertEqual(cloud.writes, 0)
    }
}
