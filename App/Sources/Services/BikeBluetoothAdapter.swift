// SPDX-License-Identifier: AGPL-3.0-or-later
// App target only. The extension and the normal MotoPlay link never instantiate a BLE central.
import CoreBluetooth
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

    func close() {
        receive = nil
        stopScanning()
        manager?.delegate = nil
        selected?.delegate = nil
        if let selected, manager?.state == .poweredOn { manager?.cancelPeripheralConnection(selected) }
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
        receive?(.failure(.failed))
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        guard central === manager, peripheral === selected else { return }
        receive?(.failure(.disconnected))
    }
}

extension BikeBluetoothAdapter: @preconcurrency CBPeripheralDelegate {
    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard peripheral === selected, services.isEmpty else { return }
        guard error == nil, let found = peripheral.services else {
            receive?(.failure(.failed))
            return
        }
        services = Array(found.prefix(Lab.serviceLimit))
        omitted = found.count - services.count
        if services.isEmpty { receive?(.catalog([], omitted: 0)); return }
        for service in services {
            // Properties only. No subscriptions, writes, descriptors or vendor value reads.
            peripheral.discoverCharacteristics(nil, for: service)
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        let key = ObjectIdentifier(service)
        guard peripheral === selected, services.contains(where: { $0 === service }),
              completed[key] == nil else { return }
        let incomplete = error != nil || service.characteristics == nil
        let all = incomplete ? [] : (service.characteristics ?? [])
        let kind = Lab.Profile.Kind(service: service.uuid.uuidString)
        if kind == .battery {
            let levels = all.filter {
                Lab.permitsBatteryRead(service: service.uuid.uuidString, characteristic: $0.uuid.uuidString,
                                       readable: $0.properties.contains(.read))
            }
            batteryLevel = levels.count == 1 ? levels.first : nil
        }
        completed[key] = Lab.Profile(
            kind: kind, characteristics: all.count,
            readable: all.filter { $0.properties.contains(.read) }.count,
            canNotify: all.filter { $0.properties.contains(.notify) || $0.properties.contains(.indicate) }.count,
            incomplete: incomplete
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
        guard peripheral === selected, characteristic === batteryLevel else { return }
        receive?(.battery(error == nil ? characteristic.value : nil))
    }
}
