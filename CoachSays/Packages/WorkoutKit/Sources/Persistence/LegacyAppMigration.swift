import Foundation
import WorkoutCore

/// One-time carry-over from the app's previous identity (WorkoutCreator,
/// bundle id `com.phred.WorkoutCreator`) to Coach Says.
///
/// - Copies `~/Library/Application Support/WorkoutCreator/` to
///   `.../CoachSays/` (the old folder is left in place as a backup).
/// - Copies the useful UserDefaults keys from the old defaults domain.
///
/// The saved TrainerRoad keychain login is not carried over: the old item
/// belongs to the old app's signature, and reading it would prompt. Signing
/// in to TrainerRoad again is optional.
public enum LegacyAppMigration {
    public static let legacyDefaultsDomain = "com.phred.WorkoutCreator"
    public static let legacyFolderName = "WorkoutCreator"
    public static let folderName = "CoachSays"
    private static let doneKey = "legacyAppMigrationDone"
    /// Defaults worth keeping. `trainerRoadLoginSaved` is left out on
    /// purpose because the keychain item it refers to isn't carried over.
    public static let carriedDefaultsKeys = ["lastAuthenticatedMember", "syncProcessedIDs", "userFTP"]

    public static func runIfNeeded(
        defaults: UserDefaults = .standard,
        legacyDefaults: UserDefaults? = UserDefaults(suiteName: legacyDefaultsDomain),
        appSupport: URL? = try? FileManager.default.url(
            for: .applicationSupportDirectory, in: .userDomainMask,
            appropriateFor: nil, create: true)
    ) {
        guard !defaults.bool(forKey: doneKey) else { return }
        if let appSupport { copyDataFolder(appSupport: appSupport) }
        if let legacyDefaults {
            for key in carriedDefaultsKeys where defaults.object(forKey: key) == nil {
                if let value = legacyDefaults.object(forKey: key) {
                    defaults.set(value, forKey: key)
                }
            }
        }
        defaults.set(true, forKey: doneKey)
    }

    public static func copyDataFolder(appSupport: URL) {
        let fm = FileManager.default
        let old = appSupport.appendingPathComponent(legacyFolderName, isDirectory: true)
        let new = appSupport.appendingPathComponent(folderName, isDirectory: true)
        guard fm.fileExists(atPath: old.path), !fm.fileExists(atPath: new.path) else { return }
        do {
            try fm.copyItem(at: old, to: new)
        } catch {
            NSLog("Coach Says: could not copy legacy data folder: \(error)")
        }
    }
}
