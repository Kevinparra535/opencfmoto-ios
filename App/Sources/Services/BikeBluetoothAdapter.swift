// SPDX-License-Identifier: AGPL-3.0-or-later
// App target only. The extension and the normal MotoPlay link never instantiate a BLE central.
import CoreBluetooth
import CryptoKit
import Foundation
import OpenCfMotoAppModel

@MainActor
final class BikeBluetoothAdapter: NSObject, BikeBluetoothTransport {
    private typealias Lab = BikeBluetoothLab
    private var manager: CBCentralManager?
    private var receive: (@MainActor (Lab.Event) -> Void)?
    private var nearby: [UUID: CBPeripheral] = [:]
    private var selected: CBPeripheral?
    private var scanning = false
    private var started = false
    private var services: [CBService] = []
    private var completed: [ObjectIdentifier: Lab.Profile] = [:]
    private var omitted = 0
    private var batteryLevel: CBCharacteristic?
    private var channels: [Lab.Path: CBCharacteristic] = [:]
    private var paths: [ObjectIdentifier: Lab.Path] = [:]
    private var listening: Set<Lab.Path> = []

    // Only GATT type codes enter this function. A random installation-local salt keeps the
    // same types comparable across launches without sharing UUIDs or tagging a peripheral.
    private static let typeKey: SymmetricKey = {
        let storage = UserDefaults.standard
        let key = "roadtrip.ble.typeSalt.v1"
        if let data = storage.data(forKey: key), data.count == 32 { return SymmetricKey(data: data) }
        let fresh = SymmetricKey(size: .bits256)
        storage.set(fresh.withUnsafeBytes { Data($0) }, forKey: key)
        return fresh
    }()

    private static func typeTag(_ type: String) -> UInt32 {
        let mac = HMAC<SHA256>.authenticationCode(for: Data(type.utf8), using: typeKey)
        return mac.prefix(4).reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
    }

    func start(_ receive: @escaping @MainActor (BikeBluetoothLab.Event) -> Void) {
        close()
        self.receive = receive
        // This is the only point at which iOS may first ask for Bluetooth permission.
        manager = CBCentralManager(delegate: self, queue: .main,
                                   options: [CBCentralManagerOptionShowPowerAlertKey: false])
    }

    func stopScanning() {
        if scanning, manager?.state == .poweredOn { manager?.stopScan() }
        scanning = false
    }

    func inspect(_ id: UUID) {
        guard let manager, manager.state == .poweredOn, !scanning, selected == nil,
              let peripheral = nearby[id] else {
            receive?(.failure(.unavailable))
            return
        }
        nearby.removeAll()
        selected = peripheral
        peripheral.delegate = self
        manager.connect(peripheral, options: nil)
    }

    func readBatteryLevel() {
        guard let selected, let batteryLevel else {
            receive?(.batteryUnavailable)
            return
        }
        selected.readValue(for: batteryLevel)
    }

    func readSample(_ path: BikeBluetoothLab.Path) {
        guard let selected, selected.state == .connected, let item = channels[path],
              item.properties.contains(.read), !item.properties.contains(.notify),
              !item.properties.contains(.indicate), !item.isNotifying, !listening.contains(path) else {
            receive?(.sample(path, nil, issue: .init(.read, error: nil)))
            return
        }
        selected.readValue(for: item)
    }

    func listen(_ path: BikeBluetoothLab.Path) {
        guard let selected, selected.state == .connected, let item = channels[path],
              item.properties.contains(.notify) || item.properties.contains(.indicate),
              !item.isNotifying, listening.insert(path).inserted else {
            receive?(.subscription(path, false))
            return
        }
        selected.setNotifyValue(true, for: item)
    }

    func close() {
        receive = nil
        stopScanning()
        manager?.delegate = nil
        selected?.delegate = nil
        if let selected, manager?.state == .poweredOn {
            if selected.state == .connected {
                for path in listening {
                    if let item = channels[path] { selected.setNotifyValue(false, for: item) }
                }
            }
            manager?.cancelPeripheralConnection(selected)
        }
        channels.removeAll()
        paths.removeAll()
        listening.removeAll()
        selected = nil
        batteryLevel = nil
        services.removeAll()
        completed.removeAll()
        nearby.removeAll()
        manager = nil
        started = false
        omitted = 0
    }
}

// Core Bluetooth dispatches delegate methods on the queue passed to CBCentralManager.
extension BikeBluetoothAdapter: @preconcurrency CBCentralManagerDelegate {
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        guard central === manager else { return }
        switch central.state {
        case .poweredOn:
            guard !started else { return }
            started = true
            scanning = true
            // The advertised service list can be empty. Filter the local name immediately,
            // before retaining anything, and do not collect manufacturer or service data.
            central.scanForPeripherals(withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: false])
            receive?(.started)
        case .unsupported: receive?(.failure(.unsupported))
        case .unauthorized: receive?(.failure(.denied))
        case .poweredOff: receive?(.failure(.poweredOff))
        case .unknown, .resetting:
            if started { receive?(.failure(.unavailable)) }
        @unknown default: receive?(.failure(.unavailable))
        }
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any], rssi RSSI: NSNumber) {
        guard central === manager, scanning,
              let name = advertisementData[CBAdvertisementDataLocalNameKey] as? String,
              let device = Lab.Device(id: peripheral.identifier, name: name,
                                      connectable: (advertisementData[CBAdvertisementDataIsConnectable] as? NSNumber)?.boolValue == true),
              nearby[device.id] != nil || nearby.count < Lab.deviceLimit else { return }
        nearby[device.id] = peripheral
        receive?(.found(device))
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        guard central === manager, peripheral === selected else { return }
        receive?(.connected)
        peripheral.discoverServices(nil)
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        guard central === manager, peripheral === selected else { return }
        receive?(.diagnostic(.init(.connect, error: error)))
        receive?(.failure(.failed))
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        guard central === manager, peripheral === selected else { return }
        receive?(.diagnostic(.init(.disconnect, error: error)))
        receive?(.failure(.disconnected))
    }
}

extension BikeBluetoothAdapter: @preconcurrency CBPeripheralDelegate {
    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard peripheral === selected, services.isEmpty else { return }
        guard error == nil, let found = peripheral.services else {
            receive?(.diagnostic(.init(.services, error: error)))
            receive?(.failure(.failed))
            return
        }
        services = Array(found.prefix(Lab.serviceLimit))
        omitted = found.count - services.count
        if services.isEmpty { receive?(.catalog([], omitted: 0)); return }
        for service in services {
            // No reads or subscriptions until discovery is complete and the lab opts in.
            peripheral.discoverCharacteristics(nil, for: service)
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        let key = ObjectIdentifier(service)
        guard peripheral === selected, let index = services.firstIndex(where: { $0 === service }),
              completed[key] == nil else { return }
        let incomplete = error != nil || service.characteristics == nil
        if incomplete { receive?(.diagnostic(.init(.characteristics, error: error))) }
        let all = incomplete ? [] : (service.characteristics ?? [])
        let kind = Lab.Profile.Kind(service: service.uuid.uuidString)
        if kind == .battery {
            let levels = all.filter {
                Lab.permitsBatteryRead(service: service.uuid.uuidString, characteristic: $0.uuid.uuidString,
                                       readable: $0.properties.contains(.read))
            }
            batteryLevel = levels.count == 1 ? levels.first : nil
        }
        let type = service.uuid.uuidString
        let entries = all.prefix(Lab.channelLimit).enumerated().map { offset, item in
            let code = item.uuid.uuidString
            let channel = Lab.Channel(tag: Self.typeTag(type + "/" + code), service: type, characteristic: code,
                                      readable: item.properties.contains(.read),
                                      notify: item.properties.contains(.notify),
                                      indicate: item.properties.contains(.indicate))
            if channel.eligible {
                let path = Lab.Path(service: index, entry: offset)
                channels[path] = item
                paths[ObjectIdentifier(item)] = path
            }
            return channel
        }
        completed[key] = Lab.Profile(
            kind: kind, characteristics: all.count,
            readable: all.filter { $0.properties.contains(.read) }.count,
            canNotify: all.filter { $0.properties.contains(.notify) || $0.properties.contains(.indicate) }.count,
            incomplete: incomplete || all.count > entries.count,
            tag: Self.typeTag(type), channels: entries
        )
        // The same service type may appear twice. Preserve each instance and the original order.
        if completed.count == services.count {
            let profiles = services.compactMap { completed[ObjectIdentifier($0)] }
            receive?(.catalog(profiles, omitted: omitted))
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didModifyServices invalidatedServices: [CBService]) {
        guard peripheral === selected, !invalidatedServices.isEmpty else { return }
        receive?(.failure(.unavailable))
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard peripheral === selected else { return }
        let value = error == nil ? characteristic.value : nil
        if characteristic === batteryLevel {
            if let error { receive?(.diagnostic(.init(.battery, error: error))) }
            receive?(.battery(value))
        } else if let path = paths[ObjectIdentifier(characteristic)] {
            let operation: Lab.Diagnostic.Operation = listening.contains(path) ? .update : .read
            let issue = error.map { Lab.Diagnostic(operation, error: $0) }
            receive?(.sample(path, value, issue: issue))
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic,
                    error: Error?) {
        guard peripheral === selected, let path = paths[ObjectIdentifier(characteristic)],
              listening.contains(path) else { return }
        let enabled = error == nil && characteristic.isNotifying
        if !enabled { listening.remove(path) }
        let issue = error.map { Lab.Diagnostic(.subscribe, error: $0) }
        receive?(.subscription(path, enabled, issue: issue))
    }
}
