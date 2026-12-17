import CoreBluetooth
import Foundation
final class T: NSObject, CBCentralManagerDelegate, CBPeripheralDelegate {
    var c: CBCentralManager!; var p: CBPeripheral?
    override init() { super.init(); c = CBCentralManager(delegate: self, queue: .main) }
    func centralManagerDidUpdateState(_ m: CBCentralManager) {
        guard m.state == .poweredOn, let t = m.retrieveConnectedPeripherals(withServices: [CBUUID(string: "180D")]).first else { return }
        p = t; t.delegate = self; m.connect(t)
    }
    func centralManager(_ m: CBCentralManager, didConnect p: CBPeripheral) { print("connected \(p.name ?? "?")"); p.discoverServices(nil) }
    func peripheral(_ p: CBPeripheral, didDiscoverServices e: Error?) { p.services?.forEach { p.discoverCharacteristics(nil, for: $0) } }
    func peripheral(_ p: CBPeripheral, didDiscoverCharacteristicsFor s: CBService, error: Error?) {
        print("service \(s.uuid.uuidString) \(s.uuid)")
        for ch in s.characteristics ?? [] {
            print("  char \(ch.uuid.uuidString) \(ch.uuid) props=\(ch.properties.rawValue)")
            if ch.uuid == CBUUID(string: "2A37") { p.setNotifyValue(true, for: ch) }
            if ch.uuid == CBUUID(string: "2A19") || ch.uuid == CBUUID(string: "2A26") || ch.uuid == CBUUID(string: "2A38") { p.readValue(for: ch) }
        }
    }
    func peripheral(_ p: CBPeripheral, didUpdateValueFor ch: CBCharacteristic, error: Error?) {
        guard let v = ch.value, !v.isEmpty else { return }
        if ch.uuid == CBUUID(string: "2A37") {
            let f = v[0]; let hr = f & 1 == 0 ? Int(v[1]) : Int(v[1]) | Int(v[2]) << 8
            var i = f & 1 == 0 ? 2 : 3
            if f & 0x08 != 0 { i += 2 }
            var rr: [Int] = []
            if f & 0x10 != 0 { while i + 1 < v.count { rr.append((Int(v[i]) | Int(v[i+1]) << 8) * 1000 / 1024); i += 2 } }
            print("HR \(hr) bpm  flags=0x\(String(f, radix: 16)) contact=\(f & 0x06)  rr(ms)=\(rr)")
        } else if ch.uuid == CBUUID(string: "2A26") { print("firmware \(String(decoding: v, as: UTF8.self))")
        } else { print("read \(ch.uuid) = \(v.map { String($0) }.joined(separator: ","))") }
    }
}
let t = T(); RunLoop.main.run(until: Date().addingTimeInterval(12)); print("done")
