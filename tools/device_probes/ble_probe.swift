// Read-only BLE probe: scan, then connect to KICKR/TICKR/HEADWIND devices and
// list services, characteristics and readable values. No writes.
import CoreBluetooth
import Foundation

let wanted = ["KICKR", "TICKR", "HEADWIND", "WAHOO"]
let scanSeconds = 12.0

final class Probe: NSObject, CBCentralManagerDelegate, CBPeripheralDelegate {
    var central: CBCentralManager!
    var found: [UUID: CBPeripheral] = [:]
    var pendingReads = 0
    var queue: [CBPeripheral] = []

    override init() { super.init(); central = CBCentralManager(delegate: self, queue: .main) }

    func centralManagerDidUpdateState(_ c: CBCentralManager) {
        print("Bluetooth state: \(c.state.rawValue) (5 = on, 3 = unauthorized)")
        guard c.state == .poweredOn else { if c.state == .unauthorized { exit(2) }; return }
        c.scanForPeripherals(withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: false])
        DispatchQueue.main.asyncAfter(deadline: .now() + scanSeconds) { self.finishScan() }
    }

    func centralManager(_ c: CBCentralManager, didDiscover p: CBPeripheral,
                        advertisementData ad: [String: Any], rssi: NSNumber) {
        let name = (ad[CBAdvertisementDataLocalNameKey] as? String) ?? p.name ?? ""
        guard wanted.contains(where: { name.uppercased().contains($0) }), found[p.identifier] == nil else { return }
        found[p.identifier] = p
        let svcs = (ad[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID])?.map(\.uuidString) ?? []
        print("found \(name)  rssi \(rssi)  advertised services: \(svcs)")
    }

    func finishScan() {
        central.stopScan()
        queue = Array(found.values)
        print("\n\(queue.count) Wahoo device(s); connecting one at a time\n")
        next()
    }

    func next() {
        guard let p = queue.first else { print("\ndone"); exit(0) }
        p.delegate = self
        central.connect(p)
        DispatchQueue.main.asyncAfter(deadline: .now() + 15) { [weak self] in
            guard let self, self.queue.first === p else { return }
            print("  (timed out on \(p.name ?? "?"))"); self.central.cancelPeripheralConnection(p); self.advance()
        }
    }

    func advance() { if !queue.isEmpty { queue.removeFirst() }; next() }

    func centralManager(_ c: CBCentralManager, didConnect p: CBPeripheral) {
        print("== \(p.name ?? "?") connected"); p.discoverServices(nil)
    }
    func centralManager(_ c: CBCentralManager, didFailToConnect p: CBPeripheral, error: Error?) {
        print("== \(p.name ?? "?") failed: \(error?.localizedDescription ?? "")"); advance()
    }

    func peripheral(_ p: CBPeripheral, didDiscoverServices error: Error?) {
        let s = p.services ?? []
        pendingReads = s.count
        if s.isEmpty { finish(p) }
        s.forEach { p.discoverCharacteristics(nil, for: $0) }
    }

    func peripheral(_ p: CBPeripheral, didDiscoverCharacteristicsFor s: CBService, error: Error?) {
        print("  service \(s.uuid.uuidString) \(s.uuid)")
        for c in s.characteristics ?? [] {
            var f: [String] = []
            if c.properties.contains(.read) { f.append("read") }
            if c.properties.contains(.write) { f.append("write") }
            if c.properties.contains(.writeWithoutResponse) { f.append("writeNoResp") }
            if c.properties.contains(.notify) { f.append("notify") }
            if c.properties.contains(.indicate) { f.append("indicate") }
            print("    char \(c.uuid.uuidString)  \(c.uuid)  [\(f.joined(separator: ","))]")
            if c.properties.contains(.read) { pendingReads += 1; p.readValue(for: c) }
        }
        pendingReads -= 1
        if pendingReads == 0 { finish(p) }
    }

    func peripheral(_ p: CBPeripheral, didUpdateValueFor c: CBCharacteristic, error: Error?) {
        if let v = c.value {
            let txt = v.allSatisfy({ (32..<127).contains($0) }) && !v.isEmpty
                ? String(decoding: v, as: UTF8.self) : v.map { String(format: "%02x", $0) }.joined()
            print("    read \(c.uuid) = \(txt)")
        }
        pendingReads -= 1
        if pendingReads == 0 { finish(p) }
    }

    func finish(_ p: CBPeripheral) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            self.central.cancelPeripheralConnection(p); self.advance()
        }
    }
}

let probe = Probe()
RunLoop.main.run(until: Date().addingTimeInterval(120))
print("overall timeout")
