// SPDX-License-Identifier: AGPL-3.0-or-later
// The Bluetooth LE side of ObdModel: finds ELM327-type adapters, opens their serial characteristics and carries text both
// ways. It understands none of it (ElmFuelSession does). A central exists only while ObdModel has it open, so iOS asks
// for Bluetooth the first time the rider looks for an adapter, never at launch.
import CoreBluetooth
import Foundation
import OpenCfMotoAppModel
import OpenCfMotoCore

@MainActor
final class ObdBluetoothAdapter: NSObject, ObdTransport {
    private var manager: CBCentralManager?
    private var receive: (@MainActor (ObdModel.Event) -> Void)?
    private var nearby: [UUID: CBPeripheral] = [:]
    private var peripheral: CBPeripheral?
    private var writer: CBCharacteristic?
    private var reader: CBCharacteristic?
    /// Services whose characteristics are still to come.
    private var waiting = 0
    private var isOpen = false

    private static let serviceIDs = ElmBluetooth.links.map { CBUUID(string: $0.service) }

    func open(_ receive: @escaping @MainActor (ObdModel.Event) -> Void) {
        close()
        self.receive = receive
        manager = CBCentralManager(delegate: self, queue: .main, options: [CBCentralManagerOptionShowPowerAlertKey: false])
    }

    func search() {
        guard let manager, manager.state == .poweredOn else { return }
        // Many adapters do not announce their services: names are looked at too.
        manager.scanForPeripherals(withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: false])
    }

    func connect(_ id: UUID) {
        guard let manager, manager.state == .poweredOn else { return }
        guard let p = nearby[id] ?? manager.retrievePeripherals(withIdentifiers: [id]).first else {
            receive?(.failed(.lost))
            return
        }
        manager.stopScan()
        nearby.removeAll()
        peripheral = p
        p.delegate = self
        // iOS keeps trying until it is near; ObdModel shows «Talking to the adapter» meanwhile.
        manager.connect(p, options: nil)
    }

    func send(_ line: String) {
        guard let peripheral, peripheral.state == .connected, let writer else { return }
        let bytes = Data((line + "\r").utf8)
        let kind: CBCharacteristicWriteType = writer.properties.contains(.writeWithoutResponse) ? .withoutResponse : .withResponse
        var from = 0
        while from < bytes.count {
            let to = min(from + ElmBluetooth.chunk, bytes.count)
            peripheral.writeValue(bytes.subdata(in: from ..< to), for: writer, type: kind)
            from = to
        }
    }

    func close() {
        receive = nil
        manager?.delegate = nil
        peripheral?.delegate = nil
        if let manager, manager.state == .poweredOn {
            manager.stopScan()
            if let peripheral {
                if peripheral.state == .connected, let reader { peripheral.setNotifyValue(false, for: reader) }
                manager.cancelPeripheralConnection(peripheral)
            }
        }
        nearby.removeAll()
        peripheral = nil
        writer = nil
        reader = nil
        waiting = 0
        isOpen = false
        manager = nil
    }
}

// Core Bluetooth dispatches delegate methods on the queue passed to CBCentralManager.
extension ObdBluetoothAdapter: @preconcurrency CBCentralManagerDelegate {
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        guard central === manager else { return }
        switch central.state {
        case .poweredOn:
            guard !isOpen else { return }
            isOpen = true
            receive?(.ready)
        case .unsupported: receive?(.failed(.unavailable))
        case .unauthorized: receive?(.failed(.denied))
        case .poweredOff: receive?(.failed(.bluetoothOff))
        case .unknown, .resetting:
            if isOpen { receive?(.failed(.lost)) }
        @unknown default: receive?(.failed(.unavailable))
        }
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any], rssi RSSI: NSNumber) {
        guard central === manager, self.peripheral == nil, nearby[peripheral.identifier] == nil else { return }
        let name = advertisementData[CBAdvertisementDataLocalNameKey] as? String ?? peripheral.name
        let services = (advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID] ?? []).map(\.uuidString)
        guard ElmBluetooth.looksLikeAdapter(name: name, services: services) else { return }
        nearby[peripheral.identifier] = peripheral
        receive?(.found(.init(id: peripheral.identifier, name: name ?? "OBD")))
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        guard central === manager, peripheral === self.peripheral else { return }
        peripheral.discoverServices(Self.serviceIDs)
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        guard central === manager, peripheral === self.peripheral else { return }
        receive?(.failed(.lost))
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        guard central === manager, peripheral === self.peripheral else { return }
        receive?(.failed(.lost))
    }
}

extension ObdBluetoothAdapter: @preconcurrency CBPeripheralDelegate {
    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard peripheral === self.peripheral else { return }
        let found = peripheral.services ?? []
        guard error == nil, !found.isEmpty else {
            receive?(.failed(.notAnAdapter))
            return
        }
        waiting = found.count
        for s in found { peripheral.discoverCharacteristics(nil, for: s) }
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard peripheral === self.peripheral else { return }
        waiting -= 1
        if reader == nil, error == nil, let link = ElmBluetooth.links.first(where: { CBUUID(string: $0.service) == service.uuid }) {
            let all = service.characteristics ?? []
            let notify = all.first { $0.uuid == CBUUID(string: link.notify) && !$0.properties.isDisjoint(with: [.notify, .indicate]) }
            let write = all.first { $0.uuid == CBUUID(string: link.write) && !$0.properties.isDisjoint(with: [.write, .writeWithoutResponse]) }
            if let notify, let write {
                reader = notify
                writer = write
                peripheral.setNotifyValue(true, for: notify)
                return
            }
        }
        if waiting <= 0, reader == nil { receive?(.failed(.notAnAdapter)) }
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: Error?) {
        guard peripheral === self.peripheral, characteristic === reader else { return }
        receive?(error == nil && characteristic.isNotifying ? .connected : .failed(.notAnAdapter))
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard peripheral === self.peripheral, characteristic === reader, error == nil, let data = characteristic.value else { return }
        receive?(.data(data))
    }
}
