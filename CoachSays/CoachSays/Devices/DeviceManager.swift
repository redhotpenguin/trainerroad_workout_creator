import Foundation
import Network
import Observation
import TrainerKit

/// Finds, connects and remembers the rider's devices, and holds the latest
/// readings for the ride screen.
///
/// - Trainer: DIRCON (Wi-Fi) preferred, Bluetooth as fallback. Read-only for
///   now: power, cadence, speed. ERG control is the next step.
/// - Heart rate: Bluetooth (the TICKR, including when the system already
///   holds the connection).
/// - The chosen devices are remembered and reconnected on launch.
@MainActor
@Observable
final class DeviceManager {
    enum TrainerLink: Hashable {
        case wifi(name: String)
        case bluetooth(UUID)

        var storageValue: String {
            switch self {
            case .wifi(let n): "wifi:" + n
            case .bluetooth(let id): "ble:" + id.uuidString
            }
        }

        init?(storageValue s: String) {
            if s.hasPrefix("wifi:") { self = .wifi(name: String(s.dropFirst(5))) }
            else if s.hasPrefix("ble:"), let id = UUID(uuidString: String(s.dropFirst(4))) { self = .bluetooth(id) }
            else { return nil }
        }
    }

    struct Available: Identifiable, Hashable {
        let id: String
        let name: String
        let detail: String
    }

    // Discovery
    private(set) var wifiTrainers: [DirconBrowser.Found] = []
    private(set) var bluetooth: [UUID: BluetoothCentral.Found] = [:]

    // Chosen devices and their state
    private(set) var trainer: TrainerLink?
    private(set) var trainerName: String?
    private(set) var trainerState: ConnectionState = .disconnected {
        // A trainer forgets who controls it when the link drops.
        didSet { if !trainerState.isConnected { hasControl = false; ergTarget = nil } }
    }
    private(set) var heartRateID: UUID?
    private(set) var heartRateName: String?
    private(set) var heartRateState: ConnectionState = .disconnected
    private(set) var fanID: UUID?
    private(set) var fanName: String?
    private(set) var fanState: ConnectionState = .disconnected
    /// The fan's own report of its speed (0–100 %) and whether it's in
    /// manual mode; nil until its first status.
    private(set) var fanStatus: HeadwindStatus?

    // Latest readings
    private(set) var reading: TrainerReading?
    private(set) var heartRate: HeartRateMeasurement?
    private(set) var heartRateAt: Date?
    /// Beat-to-beat intervals (ms) from a chest strap; total count so far
    /// and the most recent ones. Optical sensors send none.
    private(set) var rrTotal = 0
    private var rrRecent: [Double] = []
    private var rrAt: Date?
    /// Recent raw notifications, newest last (Devices screen).
    private(set) var log: [String] = []

    private let browser = DirconBrowser()
    private let central = BluetoothCentral()
    private var dircon: DirconClient?
    private var decoder = TrainerDecoder()
    private var started = false

    private enum Key {
        static let trainer = "deviceTrainer"
        static let trainerName = "deviceTrainerName"
        static let heartRate = "deviceHeartRate"
        static let heartRateName = "deviceHeartRateName"
        static let fan = "deviceFan"
        static let fanName = "deviceFanName"
    }

    init() {
        let d = UserDefaults.standard
        trainer = d.string(forKey: Key.trainer).flatMap(TrainerLink.init(storageValue:))
        trainerName = d.string(forKey: Key.trainerName)
        heartRateID = d.string(forKey: Key.heartRate).flatMap(UUID.init(uuidString:))
        heartRateName = d.string(forKey: Key.heartRateName)
        fanID = d.string(forKey: Key.fan).flatMap(UUID.init(uuidString:))
        fanName = d.string(forKey: Key.fanName)
    }

    // MARK: Readings for the ride (nil when stale or not connected)

    var hasLiveTrainer: Bool { freshReading != nil }

    var freshReading: TrainerReading? {
        guard trainerState.isConnected, let r = reading, Date.now.timeIntervalSince(r.at) < 3 else { return nil }
        return r
    }

    /// True while the heart-rate sensor is sending RR intervals (e.g. a
    /// Polar H10), which enables DFA α1.
    var hasBeatToBeat: Bool {
        guard heartRateState.isConnected, let at = rrAt else { return false }
        return Date.now.timeIntervalSince(at) < 10
    }

    /// RR intervals that arrived after `total` beats had been seen.
    func beats(since total: Int) -> [Double] {
        let n = min(max(rrTotal - total, 0), rrRecent.count)
        return Array(rrRecent.suffix(n))
    }

    var freshHeartRate: Int? {
        if let hr = heartRate, let at = heartRateAt, heartRateState.isConnected,
           Date.now.timeIntervalSince(at) < 5, hr.contact != false { return hr.bpm }
        return freshReading?.heartRate
    }

    // MARK: Lifecycle

    /// At launch: reconnect only if the rider has chosen devices before.
    func startIfRemembered() {
        if trainer != nil || heartRateID != nil || fanID != nil { start() }
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "devicesAutoPick") { start(); debugAutoPick() }
        #endif
    }

    /// Starts discovery and reconnects remembered devices. Safe to call again.
    func start() {
        guard !started else { return }
        started = true
        browser.onChange = { [weak self] found in
            MainActor.assumeIsolated { self?.wifiTrainersChanged(found) }
        }
        central.onFound = { [weak self] f in
            MainActor.assumeIsolated { self?.bluetoothFound(f) }
        }
        central.onConnection = { [weak self] id, state in
            MainActor.assumeIsolated { self?.bluetoothConnection(id, state) }
        }
        central.onValue = { [weak self] id, char, value in
            MainActor.assumeIsolated { self?.bluetoothValue(id, char, value) }
        }
        browser.start()
        central.startScan()
        if case .bluetooth(let id) = trainer { connectBluetoothTrainer(id) }
        if let id = heartRateID { central.connect(id, subscribe: [GATT.heartRateMeasurement, GATT.batteryLevel]) }
        if let id = fanID { central.connect(id, subscribe: [GATT.headwindControl]) }
    }

    // MARK: Choosing devices

    var availableTrainers: [Available] {
        let wifi = wifiTrainers.map { Available(id: TrainerLink.wifi(name: $0.name).storageValue, name: $0.name, detail: "Wi-Fi") }
        // List Bluetooth too, even for a trainer seen on Wi-Fi: a trainer can
        // refuse Wi-Fi while another app holds that link.
        let ble = bluetooth.values.filter { $0.kind == .trainer }
            .sorted { $0.name < $1.name }
            .map { Available(id: TrainerLink.bluetooth($0.id).storageValue, name: $0.name, detail: "Bluetooth") }
        return wifi + ble
    }

    var availableHeartRate: [Available] {
        bluetooth.values.filter { $0.kind == .heartRate }.sorted { $0.name < $1.name }
            .map { Available(id: $0.id.uuidString, name: $0.name, detail: "Bluetooth") }
    }

    func chooseTrainer(_ a: Available) {
        disconnectTrainer()
        trainer = TrainerLink(storageValue: a.id)
        trainerName = a.name
        UserDefaults.standard.set(a.id, forKey: Key.trainer)
        UserDefaults.standard.set(a.name, forKey: Key.trainerName)
        switch trainer {
        case .wifi(let name): if let f = wifiTrainers.first(where: { $0.name == name }) { connectWifi(f) }
        case .bluetooth(let id): connectBluetoothTrainer(id)
        case nil: break
        }
    }

    func forgetTrainer() {
        disconnectTrainer()
        trainer = nil
        trainerName = nil
        UserDefaults.standard.removeObject(forKey: Key.trainer)
        UserDefaults.standard.removeObject(forKey: Key.trainerName)
    }

    func chooseHeartRate(_ a: Available) {
        if let old = heartRateID { central.disconnect(old) }
        guard let id = UUID(uuidString: a.id) else { return }
        heartRateID = id
        heartRateName = a.name
        UserDefaults.standard.set(a.id, forKey: Key.heartRate)
        UserDefaults.standard.set(a.name, forKey: Key.heartRateName)
        central.connect(id, subscribe: [GATT.heartRateMeasurement, GATT.batteryLevel])
    }

    var availableFans: [Available] {
        bluetooth.values.filter { $0.kind == .fan }.sorted { $0.name < $1.name }
            .map { Available(id: $0.id.uuidString, name: $0.name, detail: "Bluetooth") }
    }

    func chooseFan(_ a: Available) {
        if let old = fanID { central.disconnect(old) }
        guard let id = UUID(uuidString: a.id) else { return }
        fanID = id
        fanName = a.name
        fanStatus = nil
        UserDefaults.standard.set(a.id, forKey: Key.fan)
        UserDefaults.standard.set(a.name, forKey: Key.fanName)
        central.connect(id, subscribe: [GATT.headwindControl])
    }

    func forgetFan() {
        if let id = fanID { central.disconnect(id) }
        fanID = nil
        fanName = nil
        fanStatus = nil
        fanState = .disconnected
        UserDefaults.standard.removeObject(forKey: Key.fan)
        UserDefaults.standard.removeObject(forKey: Key.fanName)
    }

    /// Sets the fan to `percent` (0–100), switching it to manual mode first
    /// if it's following heart rate or speed on its own.
    func setFanSpeed(_ percent: Int) {
        guard let id = fanID, fanState.isConnected else { return }
        let p = min(max(percent, 0), 100)
        if fanStatus?.isManual != true {
            central.write(id, characteristic: GATT.headwindControl, value: HeadwindCommand.manualMode.bytes, withResponse: false)
        }
        central.write(id, characteristic: GATT.headwindControl, value: HeadwindCommand.speed(p).bytes, withResponse: false)
        appendLog("fan → \(p)%")
    }

    func forgetHeartRate() {
        if let id = heartRateID { central.disconnect(id) }
        heartRateID = nil
        heartRateName = nil
        heartRate = nil
        heartRateState = .disconnected
        UserDefaults.standard.removeObject(forKey: Key.heartRate)
        UserDefaults.standard.removeObject(forKey: Key.heartRateName)
    }

    // MARK: Trainer over Wi-Fi

    private func wifiTrainersChanged(_ found: [DirconBrowser.Found]) {
        wifiTrainers = found
        if case .wifi(let name) = trainer, dircon == nil || trainerState == .disconnected,
           let f = found.first(where: { $0.name == name }) {
            connectWifi(f)
        }
    }

    private func connectWifi(_ found: DirconBrowser.Found) {
        dircon?.cancel()
        decoder = TrainerDecoder()
        let client = DirconClient(endpoint: found.endpoint)
        dircon = client
        client.onState = { [weak self, weak client] state in
            MainActor.assumeIsolated {
                guard let self, let client, self.dircon === client else { return }
                self.trainerState = state == .connected ? .connecting : state   // connected after subscribing
                if state == .connected { Task { await self.subscribeWifi(client) } }
                if case .failed = state { self.retryWifiLater(found) }
                if state == .disconnected, self.trainer != nil { self.retryWifiLater(found) }
            }
        }
        client.onNotification = { [weak self] uuid, value in
            MainActor.assumeIsolated { self?.trainerValue(uuid, value) }
        }
        client.start()
    }

    private func subscribeWifi(_ client: DirconClient) async {
        do {
            let services = try await client.discoverServices()
            var chars: [UUID] = []
            for s in services where s == GATT.fitnessMachine || s == GATT.cyclingPower {
                chars += try await client.discoverCharacteristics(of: s).filter(\.canNotify).map(\.uuid)
            }
            for c in chars where c == GATT.indoorBikeData || c == GATT.cyclingPowerMeasurement || c == GATT.ftmsControlPoint {
                try await client.setNotifications(c, enabled: true)
            }
            if dircon === client { trainerState = .connected }
        } catch {
            if dircon === client { trainerState = .failed(error.localizedDescription) }
        }
    }

    private func retryWifiLater(_ found: DirconBrowser.Found) {
        Task {
            try? await Task.sleep(for: .seconds(5))
            guard case .wifi(let name) = trainer, name == found.name, !trainerState.isConnected else { return }
            if let f = wifiTrainers.first(where: { $0.name == name }) { connectWifi(f) }
        }
    }

    // MARK: Trainer over Bluetooth

    private func connectBluetoothTrainer(_ id: UUID) {
        decoder = TrainerDecoder()
        central.connect(id, subscribe: [GATT.indoorBikeData, GATT.cyclingPowerMeasurement, GATT.ftmsControlPoint])
    }

    private func disconnectTrainer() {
        hasControl = false
        ergTarget = nil
        dircon?.cancel()
        dircon = nil
        if case .bluetooth(let id) = trainer { central.disconnect(id) }
        trainerState = .disconnected
        reading = nil
    }

    // MARK: Bluetooth callbacks

    private func bluetoothFound(_ f: BluetoothCentral.Found) {
        bluetooth[f.id] = f
    }

    private func bluetoothConnection(_ id: UUID, _ state: ConnectionState) {
        if case .bluetooth(let t) = trainer, t == id { trainerState = state }
        if heartRateID == id { heartRateState = state }
        if fanID == id { fanState = state }
    }

    private func bluetoothValue(_ id: UUID, _ char: UUID, _ value: Data) {
        if heartRateID == id, char == GATT.heartRateMeasurement, let hr = HeartRateMeasurement(value) {
            heartRate = hr
            heartRateAt = .now
            if !hr.rrIntervals.isEmpty {
                rrRecent += hr.rrIntervals
                if rrRecent.count > 600 { rrRecent.removeFirst(rrRecent.count - 600) }
                rrTotal += hr.rrIntervals.count
                rrAt = .now
            }
            appendLog("HR \(hr.bpm) bpm" + (hr.rrIntervals.isEmpty ? "" : " rr \(hr.rrIntervals.map { Int($0) })"))
        } else if fanID == id, char == GATT.headwindControl {
            if let st = HeadwindStatus(value) { fanStatus = st }
        } else if case .bluetooth(let t) = trainer, t == id {
            trainerValue(char, value)
        }
    }

    private func trainerValue(_ char: UUID, _ value: Data) {
        let short = GATT.shortForm(char).map { String(format: "%04X", $0) } ?? char.uuidString
        appendLog("\(short) " + value.map { String(format: "%02x", $0) }.joined())
        if char == GATT.ftmsControlPoint, let r = FTMSResponse(value) {
            controlResponse(r)
            return
        }
        if let r = decoder.decode(characteristic: char, value: value) { reading = r }
    }

    // MARK: Trainer control (ERG)

    /// Watts last sent to the trainer; nil while the app isn't controlling it.
    private(set) var ergTarget: Int?
    /// The trainer's answer to the last control command.
    private(set) var lastControlResponse: FTMSResponse?
    private var hasControl = false

    /// Holds the trainer at `watts` (ERG). Takes control first if needed.
    func setErgTarget(_ watts: Int) {
        guard trainerState.isConnected else { return }
        let w = max(0, watts)
        ergTarget = w
        Task {
            if !hasControl {
                hasControl = true
                await sendControl(.requestControl)
                await sendControl(.startOrResume)
            }
            await sendControl(.setTargetPower(w))
        }
    }

    /// Stops holding a target. A KICKR keeps its last ERG target after an
    /// FTMS Reset, so this switches it to a flat road (0% grade) instead,
    /// which rides like free resistance.
    func releaseControl() {
        guard hasControl else { return }
        ergTarget = nil
        Task { await sendControl(.simulation(windSpeed: 0, grade: 0, crr: 0.004, cw: 0.51)) }
    }

    private func sendControl(_ command: FTMSCommand) async {
        appendLog("2AD9 ← " + command.bytes.map { String(format: "%02x", $0) }.joined())
        switch trainer {
        case .bluetooth(let id):
            central.write(id, characteristic: GATT.ftmsControlPoint, value: command.bytes)
        case .wifi:
            do { try await dircon?.write(GATT.ftmsControlPoint, command.bytes) }
            catch { appendLog("control write failed: \(error.localizedDescription)") }
        case nil:
            break
        }
    }

    private func controlResponse(_ r: FTMSResponse) {
        lastControlResponse = r
        if r.result == .controlNotPermitted { hasControl = false }
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "devicesAutoPick") {
            print("[Devices] control reply op \(String(format: "%02x", r.opCode)): \(r.result.map { "\($0)" } ?? "unknown")")
        }
        #endif
    }

    #if DEBUG
    /// `-devicesAutoPick YES`: choose the first trainer (Wi-Fi first) and
    /// heart-rate sensor found, and print readings each second (for testing
    /// against real hardware from the command line).
    private func debugAutoPick() {
        Task {
            // Give Bonjour a moment so Wi-Fi wins over Bluetooth.
            try? await Task.sleep(for: .seconds(6))
            for _ in 0..<30 {
                let preferBLE = UserDefaults.standard.bool(forKey: "devicesPreferBluetooth")
                let pick = preferBLE ? availableTrainers.first { $0.detail == "Bluetooth" } : availableTrainers.first
                if trainer == nil, let t = pick { print("[Devices] trainer:", t.name, t.detail); chooseTrainer(t) }
                if heartRateID == nil, let h = availableHeartRate.first { print("[Devices] heart rate:", h.name); chooseHeartRate(h) }
                if fanID == nil, let f = availableFans.first { print("[Devices] fan:", f.name); chooseFan(f) }
                try? await Task.sleep(for: .seconds(1))
            }
        }
        if UserDefaults.standard.bool(forKey: "devicesErgTest") {
            // `-devicesErgTest YES`: 100 W for 30 s, 150 W for 30 s, then release.
            Task {
                while !trainerState.isConnected { try? await Task.sleep(for: .seconds(1)) }
                try? await Task.sleep(for: .seconds(3))
                let steps = UserDefaults.standard.bool(forKey: "devicesErgShort") ? [100] : [100, 150]
                for w in steps {
                    print("[Devices] ERG target \(w) W")
                    setErgTarget(w)
                    try? await Task.sleep(for: .seconds(steps.count == 1 ? 15 : 30))
                }
                print("[Devices] ERG release")
                releaseControl()
            }
        }
        Task {
            while true {
                try? await Task.sleep(for: .seconds(1))
                print("[Devices] trainer \(trainerState)\(ergTarget.map { " ERG \($0)" } ?? "") power \(freshReading?.power.map(String.init) ?? "–") cadence \(freshReading?.cadence.map { String(Int($0)) } ?? "–") · HR \(heartRateState) \(freshHeartRate.map(String.init) ?? "–") · fan \(fanStatus.map { "\($0.speed)%" } ?? "–")")
            }
        }
    }
    #endif

    private func appendLog(_ line: String) {
        log.append(Date.now.formatted(date: .omitted, time: .standard) + "  " + line)
        if log.count > 200 { log.removeFirst(log.count - 200) }
    }
}
