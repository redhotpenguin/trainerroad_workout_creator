import Foundation

/// App-owned preferences, stored in UserDefaults (CloudKit sync comes in
/// Phase 4). Views read them with `@AppStorage(AppSettings.Key...)`.
enum AppSettings {
    enum Key {
        static let ftp = "userFTP"
        static let units = "unitSystem"
    }

    static let defaultFTP = 200

    /// Watts. Typed in Settings; later also set from rides (95% of best
    /// 20-minute power) or a ramp test.
    static var ftp: Int {
        get {
            let v = UserDefaults.standard.integer(forKey: Key.ftp)
            return v > 0 ? v : defaultFTP
        }
        set { UserDefaults.standard.set(newValue, forKey: Key.ftp) }
    }

    static var units: UnitSystem {
        get { UnitSystem(rawValue: UserDefaults.standard.string(forKey: Key.units) ?? "") ?? .imperial }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: Key.units) }
    }

    /// First launch: take FTP from the last TrainerRoad profile, if any.
    static func seedDefaults(defaults: UserDefaults = .standard) {
        if defaults.object(forKey: Key.ftp) == nil,
           let trFTP = AuthStore.cachedMember()?.ftp, trFTP > 0 {
            defaults.set(trFTP, forKey: Key.ftp)
        }
    }
}

/// Display units. Values are always stored in SI (m, m/s, kg, °C) and
/// converted only for display and export. Watts, bpm and rpm are unit-free.
enum UnitSystem: String, CaseIterable, Identifiable {
    case imperial, metric
    var id: String { rawValue }
    var label: String { self == .imperial ? "Imperial (mi, mph, lb, °F)" : "Metric (km, km/h, kg, °C)" }

    func speed(metersPerSecond v: Double) -> Measurement<UnitSpeed> {
        Measurement(value: v, unit: UnitSpeed.metersPerSecond)
            .converted(to: self == .imperial ? .milesPerHour : .kilometersPerHour)
    }

    func distance(meters v: Double) -> Measurement<UnitLength> {
        Measurement(value: v, unit: UnitLength.meters)
            .converted(to: self == .imperial ? .miles : .kilometers)
    }

    func elevation(meters v: Double) -> Measurement<UnitLength> {
        Measurement(value: v, unit: UnitLength.meters)
            .converted(to: self == .imperial ? .feet : .meters)
    }

    func weight(kilograms v: Double) -> Measurement<UnitMass> {
        Measurement(value: v, unit: UnitMass.kilograms)
            .converted(to: self == .imperial ? .pounds : .kilograms)
    }

    func temperature(celsius v: Double) -> Measurement<UnitTemperature> {
        Measurement(value: v, unit: UnitTemperature.celsius)
            .converted(to: self == .imperial ? .fahrenheit : .celsius)
    }
}
