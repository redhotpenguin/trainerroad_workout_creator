import CoreBluetooth
import Foundation

/// One CoreBluetooth central for all Coach Says devices. Callbacks arrive on
/// the main queue.
///
/// - Trainers: advertise FTMS (0x1826).
/// - Heart rate: advertise 0x180D, or are already connected to this device
///   (a TICKR held by the system doesn't advertise).
/// - Headwind: found by name; it advertises no services.
public final class BluetoothCentral: NSObject, @unchecked Sendable {
    public enum Kind: String, Sendable { case trainer, heartRate, fan }

    public struct Found: Hashable, Sendable {
        public let id: UUID
        public let name: String
        public let kind: Kind
        public let rssi: Int
    }

    public var onStateChange: ((CBManagerState) -> Void)?
    public var onFound: ((Found) -> Void)?
    public var onConnection: ((UUID, ConnectionState) -> Void)?
    /// (peripheral, characteristic, value)
    public var onValue: ((UUID, UUID, Data) -> Void)?

    private var central: CBCentralManager!
    private var peripherals: [UUID: CBPeripheral] = [:]
    private var subscriptions: [UUID: Set<CBUUID>] = [:]
    private var wantsScan = false

    public override init() {
        super.init()
        central = CBCentralManager(delegate: self, queue: .main)
    }

    public var state: CBManagerState { central.state }

    public func startScan() {
        wantsScan = true
        guard central.state == .poweredOn else { return }
        for p in central.retrieveConnectedPeripherals(withServices: [CBUUID(string: "180D")]) {
            remember(p, kind: .heartRate, rssi: 0)
        }
        for p in central.retrieveConnectedPeripherals(withServices: [CBUUID(string: "1826")]) {
            remember(p, kind: .trainer, rssi: 0)
        }
        central.scanForPeripherals(withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: false])
    }

    public func stopScan() {
        wantsScan = false
        if central.state == .poweredOn { central.stopScan() }
    }

    /// Connects (or reconnects) and subscribes to `characteristics`.
    public func connect(_ id: UUID, subscribe characteristics: [UUID]) {
        subscriptions[id] = Set(characteristics.map { CBUUID(nsuuid: $0) })
        let p = peripherals[id] ?? central.retrievePeripherals(withIdentifiers: [id]).first
        guard let p else { onConnection?(id, .failed("Not found")); return }
        peripherals[id] = p
        p.delegate = self
        onConnection?(id, .connecting)
        central.connect(p)
    }

    public func disconnect(_ id: UUID) {
        subscriptions[id] = nil
        if let p = peripherals[id] { central.cancelPeripheralConnection(p) }
    }

    public func write(_ id: UUID, characteristic: UUID, value: Data, withResponse: Bool = true) {
        guard let p = peripherals[id],
              let c = p.services?.flatMap({ $0.characteristics ?? [] })
                .first(where: { $0.uuid == CBUUID(nsuuid: characteristic) }) else { return }
        p.writeValue(value, for: c, type: withResponse ? .withResponse : .withoutResponse)
    }

    private func remember(_ p: CBPeripheral, kind: Kind, rssi: Int) {
        peripherals[p.identifier] = p
        onFound?(Found(id: p.identifier, name: p.name ?? kind.rawValue, kind: kind, rssi: rssi))
    }
}

extension BluetoothCentral: CBCentralManagerDelegate {
    public func centralManagerDidUpdateState(_ central: CBCentralManager) {
        onStateChange?(central.state)
        if central.state == .poweredOn {
            if wantsScan { startScan() }
            // Reconnect anything we were asked to keep.
            for (id, chars) in subscriptions { connect(id, subscribe: chars.compactMap(fullUUID)) }
        }
    }

    public func centralManager(_ central: CBCentralManager, didDiscover p: CBPeripheral,
                               advertisementData ad: [String: Any], rssi: NSNumber) {
        let services = (ad[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID]) ?? []
        let name = ((ad[CBAdvertisementDataLocalNameKey] as? String) ?? p.name ?? "").uppercased()
        let kind: Kind?
        if services.contains(CBUUID(string: "1826")) { kind = .trainer }
        else if services.contains(CBUUID(string: "180D")) { kind = .heartRate }
        else if name.hasPrefix("HEADWIND") { kind = .fan }
        else { kind = nil }
        if let kind { remember(p, kind: kind, rssi: rssi.intValue) }
    }

    public func centralManager(_ central: CBCentralManager, didConnect p: CBPeripheral) {
        onConnection?(p.identifier, .connected)
        p.discoverServices(nil)
    }

    public func centralManager(_ central: CBCentralManager, didFailToConnect p: CBPeripheral, error: Error?) {
        onConnection?(p.identifier, .failed(error?.localizedDescription ?? "Couldn't connect"))
    }

    public func centralManager(_ central: CBCentralManager, didDisconnectPeripheral p: CBPeripheral, error: Error?) {
        onConnection?(p.identifier, .disconnected)
        // Still wanted: try again (CoreBluetooth connects when it's back in range).
        if subscriptions[p.identifier] != nil {
            onConnection?(p.identifier, .connecting)
            central.connect(p)
        }
    }
}

extension BluetoothCentral: CBPeripheralDelegate {
    public func peripheral(_ p: CBPeripheral, didDiscoverServices error: Error?) {
        p.services?.forEach { p.discoverCharacteristics(nil, for: $0) }
    }

    public func peripheral(_ p: CBPeripheral, didDiscoverCharacteristicsFor s: CBService, error: Error?) {
        let wanted = subscriptions[p.identifier] ?? []
        for c in s.characteristics ?? [] where wanted.contains(c.uuid) {
            if c.properties.contains(.notify) || c.properties.contains(.indicate) {
                p.setNotifyValue(true, for: c)
            } else if c.properties.contains(.read) {
                p.readValue(for: c)
            }
        }
    }

    public func peripheral(_ p: CBPeripheral, didUpdateValueFor c: CBCharacteristic, error: Error?) {
        guard let v = c.value, let uuid = fullUUID(c.uuid) else { return }
        onValue?(p.identifier, uuid, v)
    }
}

/// CBUUID → full 128-bit UUID (16-bit ids expand onto the Bluetooth base).
func fullUUID(_ c: CBUUID) -> UUID? {
    let s = c.uuidString
    if s.count == 4, let short = UInt16(s, radix: 16) { return GATT.uuid(short) }
    return UUID(uuidString: s)
}
