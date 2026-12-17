import CoreBluetooth
import Foundation
final class S: NSObject, CBCentralManagerDelegate {
    var c: CBCentralManager!; var seen = Set<UUID>()
    override init() { super.init(); c = CBCentralManager(delegate: self, queue: .main) }
    func centralManagerDidUpdateState(_ m: CBCentralManager) {
        guard m.state == .poweredOn else { return }
        let hr = CBUUID(string: "180D")
        print("already connected HR devices:", m.retrieveConnectedPeripherals(withServices: [hr]).map { $0.name ?? "?" })
        m.scanForPeripherals(withServices: nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + 15) { exit(0) }
    }
    func centralManager(_ m: CBCentralManager, didDiscover p: CBPeripheral, advertisementData ad: [String: Any], rssi: NSNumber) {
        guard !seen.contains(p.identifier) else { return }
        let name = (ad[CBAdvertisementDataLocalNameKey] as? String) ?? p.name
        let svcs = (ad[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID]) ?? []
        guard name != nil || svcs.contains(CBUUID(string: "180D")) else { return }
        seen.insert(p.identifier)
        print("\(name ?? "(no name)")  rssi \(rssi)  services \(svcs.map(\.uuidString))")
    }
}
let s = S(); RunLoop.main.run(until: Date().addingTimeInterval(20))
