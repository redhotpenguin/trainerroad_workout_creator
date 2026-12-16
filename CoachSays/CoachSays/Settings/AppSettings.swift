import WorkoutCore
import Foundation

/// App-owned preferences, stored in UserDefaults (CloudKit sync comes in
/// Phase 4). Views read them with `@AppStorage(AppSettings.Key...)`.
enum AppSettings {
    enum Key {
        static let ftp = "userFTP"
        static let units = "unitSystem"
        static let wPrime = "wPrimeJoules"
    }

    static let defaultFTP = 200
    /// Joules; a typical trained rider is 15–25 kJ.
    static let defaultWPrime = 20_000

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

    /// First launch on the Mac: take FTP from the last TrainerRoad profile, if any.
    static func seedDefaults(defaults: UserDefaults = .standard) {
        #if os(macOS)
        if defaults.object(forKey: Key.ftp) == nil,
           let trFTP = AuthStore.cachedMember()?.ftp, trFTP > 0 {
            defaults.set(trFTP, forKey: Key.ftp)
        }
        #endif
    }
}
