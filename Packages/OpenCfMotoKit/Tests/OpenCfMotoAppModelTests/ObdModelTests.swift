// SPDX-License-Identifier: AGPL-3.0-or-later
// The diagnostic adapter on the phone: search, choose, compare with the gauge, and only then feed the range.
import Foundation
import XCTest
@testable import OpenCfMotoAppModel
@testable import OpenCfMotoCore

@MainActor
private final class FakeAdapter: ObdTransport {
    var receive: (@MainActor (ObdModel.Event) -> Void)?
    var sent: [String] = []
    var closed = false
    var connects: [UUID] = []
    var nearby: [ObdModel.Adapter] = []
    var fuel = "412F99\r"
    /// false: the bike is off.
    var bikeOn = true
    /// Out of reach: iOS says nothing.
    var isFar = false

    func open(_ receive: @escaping @MainActor (ObdModel.Event) -> Void) {
        self.receive = receive
        receive(.ready)
    }
    func search() { for a in nearby { receive?(.found(a)) } }
    func connect(_ id: UUID) {
        connects.append(id)
        if !isFar { receive?(.connected) }
    }
    func send(_ line: String) {
        sent.append(line)
        let reply: String
        switch line {
        case "0100": reply = bikeOn ? "4100BE3EB813\r" : "NO DATA\r"
        case "0120": reply = "412000020000\r"
        case "012F": reply = bikeOn ? fuel : "NO DATA\r"
        case "ATMA": return
        default: reply = "OK\r"
        }
        // Two packets, as a real one sends them.
        Task { @MainActor in
            self.receive?(.data(Data(reply.utf8)))
            self.receive?(.data(Data(">".utf8)))
        }
    }
    func close() { closed = true; receive = nil }
}

@MainActor
final class ObdModelTests: XCTestCase {
    private let one = ObdModel.Adapter(id: UUID(), name: "OBDII")

    private func make(_ env: FuelTestEnv, _ setUp: @escaping (FakeAdapter) -> Void = { _ in }) -> (ObdModel, () -> [FakeAdapter]) {
        let m = env.model.obd
        m.timeScale = 0.002
        var all: [FakeAdapter] = []
        m.makeTransport = {
            let t = FakeAdapter()
            t.nearby = [self.one]
            setUp(t)
            all.append(t)
            return t
        }
        return (m, { all })
    }

    func testTheLevelCountsOnlyOnceTheRiderComparedIt() async throws {
        let env = FuelTestEnv()
        env.setUp450MT()
        let id = env.bike.id
        let (m, all) = make(env)
        m.open(bikeId: id)
        XCTAssertEqual(m.phase, .off, "nothing known yet: the rider searches")
        XCTAssertTrue(all().isEmpty)
        m.search()
        XCTAssertEqual(m.phase, .searching)
        XCTAssertEqual(m.found, [one])
        m.choose(one)
        let live = await eventually { m.phase == .live }
        XCTAssertTrue(live)
        XCTAssertEqual(try XCTUnwrap(m.level), 60, accuracy: 1e-9)
        XCTAssertEqual(m.method, .standard)
        XCTAssertNil(env.fuel.state(for: id).estimate.bikePercent, "not compared yet")
        m.confirm(true)
        XCTAssertEqual(try XCTUnwrap(env.fuel.state(for: id).estimate.bikePercent), 60, accuracy: 1e-9)
        XCTAssertNotNil(env.kv.data(forKey: "fuel_obd_v1#\(id)"))
        m.confirm(false)
        XCTAssertNil(env.fuel.state(for: id).estimate.bikePercent)
        m.forget()
        XCTAssertNil(m.saved)
        XCTAssertNil(env.kv.data(forKey: "fuel_obd_v1#\(id)"))
        XCTAssertEqual(all().last?.closed, true)
    }

    func testARideConnectsOnlyATrustedAdapterAndLetsGoAfter() async {
        let env = FuelTestEnv()
        env.setUp450MT()
        let id = env.bike.id
        let (m, all) = make(env)
        m.open(bikeId: id)
        m.search()
        m.choose(one)
        _ = await eventually { m.phase == .live }
        m.close()
        XCTAssertEqual(m.phase, .off)
        let before = all().count
        m.rideChanged(live: true, bikeId: id)
        XCTAssertEqual(all().count, before, "never compared: a ride does not use it")
        m.rideChanged(live: false, bikeId: nil)
        m.open(bikeId: id)
        _ = await eventually { m.phase == .live }
        m.confirm(true)
        m.close()
        m.rideChanged(live: true, bikeId: id)
        let live = await eventually { m.phase == .live }
        XCTAssertTrue(live)
        XCTAssertEqual(env.fuel.state(for: id).estimate.bikePercent ?? 0, 60, accuracy: 1e-9)
        m.rideChanged(live: false, bikeId: nil)
        XCTAssertEqual(m.phase, .off)
        XCTAssertEqual(all().last?.closed, true)
    }

    func testABikeSwitchedOffAndALostAdapter() async {
        let env = FuelTestEnv()
        env.setUp450MT()
        var on = false
        let (m, all) = make(env) { $0.bikeOn = on }
        m.retryAfter = 5
        m.open(bikeId: env.bike.id)
        m.search()
        m.choose(one)
        let off = await eventually { m.phase == .noBike }
        XCTAssertTrue(off)
        all().last?.bikeOn = true
        let live = await eventually { m.phase == .live }
        XCTAssertTrue(live, "it tries again by itself")
        on = true
        let count = all().count
        all().last?.receive?(.failed(.lost))
        XCTAssertEqual(m.phase, .failed(.lost))
        XCTAssertNil(m.level)
        let again = await eventually { m.phase == .live && all().count == count + 1 }
        XCTAssertTrue(again)
        m.close()
    }

    func testAnAdapterOutOfReachIsSaidSoAndTriedAgain() async {
        let env = FuelTestEnv()
        env.setUp450MT()
        var far = true
        let (m, all) = make(env) { $0.isFar = far }
        m.open(bikeId: env.bike.id)
        m.search()
        m.choose(one)
        XCTAssertEqual(m.phase, .connecting)
        let lost = await eventually { m.phase == .failed(.lost) }
        XCTAssertTrue(lost)
        far = false
        let live = await eventually { m.phase == .live }
        XCTAssertTrue(live)
        XCTAssertEqual(all().count, 3, "the search, the first try and the second")
        m.close()
    }

    func testTheDemosAdapterGivesALevelToCompare() async {
        let env = FuelTestEnv()
        env.setUp450MT()
        let m = env.model.obd
        m.timeScale = 0.002
        m.makeTransport = { DemoObd() }
        m.open(bikeId: env.bike.id)
        m.search()
        XCTAssertEqual(m.found.count, 1)
        m.choose(m.found[0])
        let live = await eventually { m.phase == .live }
        XCTAssertTrue(live)
        XCTAssertEqual(m.level ?? 0, 62, accuracy: 0.5)
        XCTAssertEqual(m.saved?.trusted, false)
        m.close()
    }

    func testWithoutBluetoothAndForAnUnknownBike() async {
        let env = FuelTestEnv()
        let m = env.model.obd
        XCTAssertFalse(m.isAvailable)
        m.search()
        XCTAssertEqual(m.phase, .failed(.unavailable))
        m.choose(one)
        XCTAssertNil(m.saved, "no bike chosen")
    }
}
