// Headwind probe: connect, switch to manual mode, step the fan speed and
// print every notification. Community-documented commands (unofficial):
//   04 04        manual mode      (ack fe 04 01 04)
//   02 <0..100>  fan speed %      (ack fe 02 01 <speed>)
//   status       fd 01 <speed %> <mode>
// Usage: swift headwind.swift [speed …]   (default 40 20 0)
import CoreBluetooth
import Foundation

let service = CBUUID(string: "A026EE0C-0A7D-4AB3-97FA-F1500F9FEB8B")
let control = CBUUID(string: "A026E038-0A7D-4AB3-97FA-F1500F9FEB8B")
let speeds = CommandLine.arguments.dropFirst().compactMap { UInt8($0) }
let steps: [UInt8] = speeds.isEmpty ? [40, 20, 0] : Array(speeds)

func hex(_ d: Data) -> String { d.map { String(format: "%02x", $0) }.joined(separator: " ") }
func stamp() -> String { Date.now.formatted(date: .omitted, time: .standard) }

final class Probe: NSObject, CBCentralManagerDelegate, CBPeripheralDelegate {
    var central: CBCentralManager!
    var fan: CBPeripheral?
    var char: CBCharacteristic?

    override init() { super.init(); central = CBCentralManager(delegate: self, queue: .main) }

    func centralManagerDidUpdateState(_ c: CBCentralManager) {
        guard c.state == .poweredOn else { print("Bluetooth state \(c.state.rawValue)"); return }
        c.scanForPeripherals(withServices: nil)
    }

    func centralManager(_ c: CBCentralManager, didDiscover p: CBPeripheral, advertisementData: [String: Any], rssi: NSNumber) {
        guard fan == nil, (p.name ?? "").hasPrefix("HEADWIND") else { return }
        print(stamp(), "found", p.name ?? "?")
        fan = p
        c.stopScan()
        c.connect(p)
    }

    func centralManager(_ c: CBCentralManager, didConnect p: CBPeripheral) {
        p.delegate = self
        p.discoverServices([service])
    }

    func peripheral(_ p: CBPeripheral, didDiscoverServices error: Error?) {
        guard let s = p.services?.first(where: { $0.uuid == service }) else { print("no fan service"); exit(1) }
        p.discoverCharacteristics([control], for: s)
    }

    func peripheral(_ p: CBPeripheral, didDiscoverCharacteristicsFor s: CBService, error: Error?) {
        guard let c = s.characteristics?.first(where: { $0.uuid == control }) else { print("no control char"); exit(1) }
        char = c
        p.setNotifyValue(true, for: c)
        p.readValue(for: c)
        Task { @MainActor in await self.run() }
    }

    func peripheral(_ p: CBPeripheral, didUpdateValueFor c: CBCharacteristic, error: Error?) {
        print(stamp(), "  ←", hex(c.value ?? Data()))
    }

    @MainActor func run() async {
        try? await Task.sleep(for: .seconds(1))
        send([0x04, 0x04])
        try? await Task.sleep(for: .seconds(1))
        for s in steps {
            send([0x02, s])
            try? await Task.sleep(for: .seconds(5))
        }
        exit(0)
    }

    func send(_ bytes: [UInt8]) {
        guard let fan, let char else { return }
        print(stamp(), "→", hex(Data(bytes)))
        fan.writeValue(Data(bytes), for: char, type: .withoutResponse)
    }
}

let probe = Probe()
RunLoop.main.run()
