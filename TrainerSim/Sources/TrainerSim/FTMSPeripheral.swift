import CoreBluetooth
import Foundation

/// CoreBluetooth peripheral that presents an FTMS smart trainer and follows ERG
/// target-power commands from a central (TrainerRoad). Phase 1: FTMS only.
final class FTMSPeripheral: NSObject, CBPeripheralManagerDelegate {
    private let config: TrainerConfig
    private let rider: Rider
    private let queue = DispatchQueue(label: "trainersim.ble")

    private var manager: CBPeripheralManager!
    private var bikeData: CBMutableCharacteristic!
    private var controlPoint: CBMutableCharacteristic!
    private var status: CBMutableCharacteristic!
    private var powerMeasurement: CBMutableCharacteristic!

    private var telemetryTimer: DispatchSourceTimer?
    private var hasControl = false
    private var subscriberCount = 0
    private var servicesRemaining = 0
    private var tickCount = 0
    private var sentThisWindow = 0
    private var failThisWindow = 0

    /// Ordered must-deliver messages (control-point responses, status), retried when
    /// CoreBluetooth's transmit queue drains.
    private var criticalQueue: [(CBMutableCharacteristic, Data)] = []
    /// Latest-value-wins telemetry per characteristic — resending a stale frame is pointless.
    private var telemetryOutbox: [ObjectIdentifier: (CBMutableCharacteristic, Data)] = [:]

    init(config: TrainerConfig) {
        self.config = config
        self.rider = Rider(ftp: config.ftp, cadence: config.cadence, baseline: config.baseline)
        super.init()
    }

    func start() {
        manager = CBPeripheralManager(delegate: self, queue: queue)
    }

    // MARK: - GATT setup

    private func buildFitnessMachineService() -> CBMutableService {
        let service = CBMutableService(type: FTMS.serviceUUID, primary: true)

        let feature = CBMutableCharacteristic(
            type: FTMS.featureUUID, properties: .read,
            value: FTMS.featureValue(), permissions: .readable)

        let powerRange = CBMutableCharacteristic(
            type: FTMS.powerRangeUUID, properties: .read,
            value: FTMS.powerRangeValue(), permissions: .readable)

        bikeData = CBMutableCharacteristic(
            type: FTMS.indoorBikeDataUUID, properties: .notify,
            value: nil, permissions: .readable)

        controlPoint = CBMutableCharacteristic(
            type: FTMS.controlPointUUID, properties: [.write, .indicate],
            value: nil, permissions: .writeable)

        status = CBMutableCharacteristic(
            type: FTMS.statusUUID, properties: .notify,
            value: nil, permissions: .readable)

        service.characteristics = [feature, powerRange, bikeData, controlPoint, status]
        return service
    }

    private func buildPowerService() -> CBMutableService {
        let service = CBMutableService(type: CPS.serviceUUID, primary: true)

        let feature = CBMutableCharacteristic(
            type: CPS.featureUUID, properties: .read,
            value: CPS.featureValue(), permissions: .readable)

        let sensorLocation = CBMutableCharacteristic(
            type: CPS.sensorLocationUUID, properties: .read,
            value: CPS.sensorLocationValue(), permissions: .readable)

        powerMeasurement = CBMutableCharacteristic(
            type: CPS.measurementUUID, properties: .notify,
            value: nil, permissions: .readable)

        service.characteristics = [feature, sensorLocation, powerMeasurement]
        return service
    }

    // MARK: - CBPeripheralManagerDelegate

    func peripheralManagerDidUpdateState(_ peripheral: CBPeripheralManager) {
        switch peripheral.state {
        case .poweredOn:
            var services = [buildFitnessMachineService()]
            if config.enableCPS { services.append(buildPowerService()) }
            print("Bluetooth powered on — registering "
                + (config.enableCPS ? "FTMS + Cycling Power services" : "FTMS service"))
            servicesRemaining = services.count
            services.forEach { peripheral.add($0) }
        case .poweredOff:
            print("Bluetooth is powered off")
        case .unauthorized:
            print("""
            Bluetooth permission denied. Grant it to your terminal app under
            System Settings → Privacy & Security → Bluetooth, then re-run.
            """)
        case .unsupported:
            print("This Mac reports no BLE peripheral support")
        default:
            print("Bluetooth state: \(peripheral.state.rawValue)")
        }
    }

    func peripheralManager(_ peripheral: CBPeripheralManager,
                           didAdd service: CBService, error: Error?) {
        if let error {
            print("Failed to add service \(service.uuid): \(error.localizedDescription)")
            return
        }
        servicesRemaining -= 1
        guard servicesRemaining == 0 else { return }
        let uuids = config.enableCPS ? [FTMS.serviceUUID, CPS.serviceUUID] : [FTMS.serviceUUID]
        peripheral.startAdvertising([
            CBAdvertisementDataLocalNameKey: config.name,
            CBAdvertisementDataServiceUUIDsKey: uuids,
        ])
    }

    func peripheralManagerDidStartAdvertising(_ peripheral: CBPeripheralManager, error: Error?) {
        if let error {
            print("Failed to advertise: \(error.localizedDescription)")
            return
        }
        print("Advertising as '\(config.name)'. Connect from TrainerRoad. Ctrl-C to stop.")
        startTelemetry()
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, central: CBCentral,
                           didSubscribeTo characteristic: CBCharacteristic) {
        subscriberCount += 1
        print("Central subscribed to \(characteristic.uuid) (\(subscriberCount) total)")
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, central: CBCentral,
                           didUnsubscribeFrom characteristic: CBCharacteristic) {
        subscriberCount = max(0, subscriberCount - 1)
        print("Central unsubscribed from \(characteristic.uuid)")
    }

    func peripheralManager(_ peripheral: CBPeripheralManager,
                           didReceiveWrite requests: [CBATTRequest]) {
        for request in requests {
            guard request.characteristic.uuid == FTMS.controlPointUUID,
                  let data = request.value, let op = data.first else {
                peripheral.respond(to: request, withResult: .writeNotPermitted)
                continue
            }
            let result = handleControlPoint(data)
            // ATT write response first, then the FTMS response indication.
            peripheral.respond(to: request, withResult: .success)
            sendCritical(controlPoint, FTMS.controlResponse(op: op, result: result))
        }
    }

    func peripheralManagerIsReady(toUpdateSubscribers peripheral: CBPeripheralManager) {
        pump()
    }

    // MARK: - Control point

    private func handleControlPoint(_ data: Data) -> UInt8 {
        guard let op = data.first else { return FTMS.resultInvalidParameter }
        let params = data.dropFirst()

        switch op {
        case FTMS.opRequestControl:
            hasControl = true
            return FTMS.resultSuccess
        case FTMS.opReset:
            hasControl = false
            rider.stop()
            return FTMS.resultSuccess
        default:
            break
        }

        guard hasControl else { return FTMS.resultControlNotPermitted }

        switch op {
        case FTMS.opSetTargetPower:
            guard params.count >= 2 else { return FTMS.resultInvalidParameter }
            let watts = readInt16LE(params)
            rider.setTargetPower(Double(watts))
            var p = Data(); p.appendLE(watts)
            sendCritical(status, FTMS.status(op: 0x08, params: p)) // Target Power Changed
            print("[ctrl] set target power = \(watts) W")
            return FTMS.resultSuccess
        case FTMS.opStartResume:
            rider.start()
            sendCritical(status, FTMS.status(op: 0x04)) // Started or Resumed
            print("[ctrl] start/resume")
            return FTMS.resultSuccess
        case FTMS.opStopPause:
            rider.stop()
            sendCritical(status, FTMS.status(op: 0x02)) // Stopped or Paused
            print("[ctrl] stop/pause")
            return FTMS.resultSuccess
        case FTMS.opSetSimParams:
            return FTMS.resultSuccess // accepted but ignored (TR uses ERG)
        default:
            return FTMS.resultOpNotSupported
        }
    }

    private func readInt16LE(_ d: Data) -> Int16 {
        let lo = UInt16(d[d.startIndex])
        let hi = UInt16(d[d.startIndex + 1])
        return Int16(bitPattern: lo | (hi << 8))
    }

    // MARK: - Telemetry

    private func startTelemetry() {
        let dt = 1.0 / config.telemetryHz
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + dt, repeating: dt)
        timer.setEventHandler { [weak self] in self?.tick(dt: dt) }
        timer.resume()
        telemetryTimer = timer
    }

    private func tick(dt: Double) {
        let t = rider.update(dt: dt)
        sendTelemetry(bikeData, FTMS.indoorBikeData(
            speedKmh: t.speedKmh, cadenceRpm: t.cadenceRpm, powerW: t.powerW))
        // Optional separate power source (off by default — TR reads power from FTMS Indoor Bike Data).
        if config.enableCPS, powerMeasurement != nil {
            sendTelemetry(powerMeasurement, CPS.measurement(powerW: t.powerW))
        }

        tickCount += 1
        if tickCount % 4 == 0 {
            let cpmSubs = powerMeasurement?.subscribedCentrals?.count ?? 0
            let bikeSubs = bikeData.subscribedCentrals?.count ?? 0
            print("[telem] power=\(t.powerW)W cad=\(Int(t.cadenceRpm)) "
                + "running=\(rider.isRunning) hasControl=\(hasControl) "
                + "cpmSubs=\(cpmSubs) bikeSubs=\(bikeSubs) "
                + "sent/s=\(sentThisWindow) fail/s=\(failThisWindow)")
            sentThisWindow = 0
            failThisWindow = 0
        }
    }

    // MARK: - Outbound delivery (respects CoreBluetooth backpressure)

    private func hasSubscribers(_ char: CBMutableCharacteristic) -> Bool {
        !(char.subscribedCentrals?.isEmpty ?? true)
    }

    /// Ordered must-deliver message (control responses, status).
    private func sendCritical(_ char: CBMutableCharacteristic, _ data: Data) {
        criticalQueue.append((char, data))
        pump()
    }

    /// Telemetry — only the most recent value per characteristic is worth sending.
    private func sendTelemetry(_ char: CBMutableCharacteristic, _ data: Data) {
        telemetryOutbox[ObjectIdentifier(char)] = (char, data)
        pump()
    }

    /// Flush as much as CoreBluetooth will accept. `updateValue` returns false when the
    /// transmit queue is full; what's left is retried from `peripheralManagerIsReady`.
    private func pump() {
        // Critical first, strictly in order.
        while let (char, data) = criticalQueue.first {
            guard hasSubscribers(char) else { criticalQueue.removeFirst(); continue }
            if manager.updateValue(data, for: char, onSubscribedCentrals: nil) {
                sentThisWindow += 1
                criticalQueue.removeFirst()
            } else {
                failThisWindow += 1
                return // queue full — wait for isReadyToUpdate
            }
        }
        // Then latest telemetry per characteristic.
        for key in Array(telemetryOutbox.keys) {
            guard let (char, data) = telemetryOutbox[key] else { continue }
            guard hasSubscribers(char) else { telemetryOutbox[key] = nil; continue }
            if manager.updateValue(data, for: char, onSubscribedCentrals: nil) {
                sentThisWindow += 1
                telemetryOutbox[key] = nil
            } else {
                failThisWindow += 1
            }
            // else keep the latest value; isReadyToUpdate will retry
        }
    }
}
